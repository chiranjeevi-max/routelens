import Foundation

public struct TelemetryOptions: Hashable, Sendable {
    public static let minimumTickInterval: Duration = .milliseconds(100)

    public var tickInterval: Duration
    public var scanSocketsEveryTick: Bool
    public var socketScanEveryNTicks: Int
    public var isPaused: Bool

    public init(
        tickInterval: Duration = .seconds(1),
        scanSocketsEveryTick: Bool = false,
        socketScanEveryNTicks: Int = 5,
        isPaused: Bool = false
    ) {
        self.tickInterval = max(tickInterval, Self.minimumTickInterval)
        self.scanSocketsEveryTick = scanSocketsEveryTick
        self.socketScanEveryNTicks = max(1, socketScanEveryNTicks)
        self.isPaused = isPaused
    }
}

/// Coordinates the blocking kernel readers and publishes immutable snapshots.
/// Reads run on dedicated utility queues so the cooperative pool is never held
/// by a syscall or a process-table sweep.
public actor TelemetryEngine {
    private let routingSnapshotter = RoutingSnapshotter()
    private let interfaceMonitor = InterfaceMonitor()
    private let socketInspector = SocketInspector()
    private let pathMonitor = NetworkPathMonitor()

    private let routingQueue = DispatchQueue(label: "dev.routelens.capture.routing", qos: .utility)
    private let interfaceQueue = DispatchQueue(label: "dev.routelens.capture.interfaces", qos: .utility)
    private let socketQueue = DispatchQueue(label: "dev.routelens.capture.sockets", qos: .utility)

    private var options = TelemetryOptions()
    private var loop: Task<Void, Never>?
    private var publish: (@MainActor @Sendable (TelemetrySnapshot) -> Void)?
    private var latest = TelemetrySnapshot.empty
    private var tickCount: UInt64 = 0
    private var started = false
    private var isCapturing = false
    private var refreshRequested = false

    public init() {}

    public var currentOptions: TelemetryOptions {
        options
    }

    public func start(publish: @escaping @MainActor @Sendable (TelemetrySnapshot) -> Void) {
        self.publish = publish
        guard !started else { return }
        started = true
        pathMonitor.start()
        restartLoop()
    }

    public func stop() {
        loop?.cancel()
        loop = nil
        pathMonitor.stop()
        started = false
        refreshRequested = false
    }

    public func update(options newOptions: TelemetryOptions) {
        let intervalChanged = newOptions.tickInterval != options.tickInterval
        options = newOptions
        if intervalChanged, started {
            restartLoop()
        }
    }

    /// Requests an immediate capture. If a capture is already running, one
    /// follow-up capture is coalesced; captures never run concurrently.
    public func refreshNow() {
        guard started else { return }
        Task { [weak self] in
            await self?.captureAndPublish()
        }
    }

    private func restartLoop() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let interval = await self.performTick()
                do {
                    try await Task.sleep(for: interval)
                } catch {
                    return
                }
            }
        }
    }

    private func performTick() async -> Duration {
        if !options.isPaused {
            await captureAndPublish()
        }
        return max(options.tickInterval, TelemetryOptions.minimumTickInterval)
    }

    private func captureAndPublish() async {
        guard started else { return }
        // Actor reentrancy lets a manual refresh overlap the timer tick. Coalesce
        // the request instead of running two captures against shared state.
        guard !isCapturing else {
            refreshRequested = true
            return
        }
        isCapturing = true
        defer {
            isCapturing = false
            if refreshRequested {
                refreshRequested = false
                Task { await self.captureAndPublish() }
            }
        }
        guard let publish else { return }
        tickCount &+= 1

        let shouldScanSockets = tickCount == 1
            || options.scanSocketsEveryTick
            || tickCount % UInt64(max(1, options.socketScanEveryNTicks)) == 0

        let routingSnapshotter = self.routingSnapshotter
        let interfaceMonitor = self.interfaceMonitor
        let socketInspector = self.socketInspector
        let pathMonitor = self.pathMonitor
        let interfaceNames = RoutingSnapshotter.interfaceNames()
        let captureStarted = ContinuousClockValue.nanoseconds()

        async let routesResult = Self.run(on: routingQueue) { () -> Result<[RouteEntry], RouteLensError> in
            do {
                return .success(try routingSnapshotter.captureRoutes(interfaceNames: interfaceNames))
            } catch let error as RouteLensError {
                return .failure(error)
            } catch {
                return .failure(.captureFailed(source: "Routing", message: error.localizedDescription))
            }
        }

        async let neighborsResult = Self.run(on: routingQueue) { () -> Result<[NeighborEntry], RouteLensError> in
            do {
                return .success(try routingSnapshotter.captureNeighbors(interfaceNames: interfaceNames))
            } catch let error as RouteLensError {
                return .failure(error)
            } catch {
                return .failure(.captureFailed(source: "Neighbors", message: error.localizedDescription))
            }
        }

        async let interfacesResult = Self.run(on: interfaceQueue) { () -> Result<[InterfaceSnapshot], RouteLensError> in
            do {
                return .success(try interfaceMonitor.sample())
            } catch let error as RouteLensError {
                return .failure(error)
            } catch {
                return .failure(.captureFailed(source: "Interfaces", message: error.localizedDescription))
            }
        }

        let socketScan: SocketInventory?
        if shouldScanSockets {
            socketScan = await Self.run(on: socketQueue) { socketInspector.scan() }
        } else {
            socketScan = nil
        }

        let routes = await routesResult
        let neighbors = await neighborsResult
        let interfaces = await interfacesResult
        guard started else { return }

        let finished = ContinuousClockValue.nanoseconds()
        let duration = finished > captureStarted ? Double(finished - captureStarted) / 1_000_000_000 : 0
        latest = latest.merging(
            routes: routes,
            neighbors: neighbors,
            interfaces: interfaces,
            path: pathMonitor.current,
            socketScan: socketScan,
            capturedAt: Date(),
            captureDuration: duration
        )
        await publish(latest)

        if tickCount.isMultiple(of: 30) {
            Self.relieveMemory()
        }
    }

    private nonisolated static func relieveMemory() {
        DispatchQueue.global(qos: .utility).async {
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    private static func run<T: Sendable>(
        on queue: DispatchQueue,
        _ work: @escaping @Sendable () -> T
    ) async -> T {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: work())
            }
        }
    }
}

