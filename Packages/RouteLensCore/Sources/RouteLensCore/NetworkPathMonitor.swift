import Foundation
import Network
import Synchronization

public struct NetworkPathSnapshot: Hashable, Sendable {
    public enum Status: String, Hashable, Sendable {
        case satisfied = "Satisfied"
        case unsatisfied = "Unsatisfied"
        case requiresConnection = "Requires Connection"
        case unknown = "Unknown"
    }

    public let status: Status
    public let isSatisfied: Bool
    public let isExpensive: Bool
    public let isConstrained: Bool
    public let supportsDNS: Bool
    public let supportsIPv4: Bool
    public let supportsIPv6: Bool
    public let availableInterfaces: [String]
    public let capturedAt: Date?

    public init(
        status: Status,
        isSatisfied: Bool,
        isExpensive: Bool,
        isConstrained: Bool,
        supportsDNS: Bool,
        supportsIPv4: Bool,
        supportsIPv6: Bool,
        availableInterfaces: [String],
        capturedAt: Date?
    ) {
        self.status = status
        self.isSatisfied = isSatisfied
        self.isExpensive = isExpensive
        self.isConstrained = isConstrained
        self.supportsDNS = supportsDNS
        self.supportsIPv4 = supportsIPv4
        self.supportsIPv6 = supportsIPv6
        self.availableInterfaces = availableInterfaces
        self.capturedAt = capturedAt
    }

    public static let unknown = NetworkPathSnapshot(
        status: .unknown,
        isSatisfied: false,
        isExpensive: false,
        isConstrained: false,
        supportsDNS: false,
        supportsIPv4: false,
        supportsIPv6: false,
        availableInterfaces: [],
        capturedAt: nil
    )

    public var summary: String {
        guard let capturedAt else { return "Path monitor starting" }
        let timestamp = capturedAt.formatted(date: .omitted, time: .standard)
        return "\(status.rawValue) at \(timestamp)"
    }
}

/// Bridges `NWPathMonitor` into an immutable snapshot. `NWPath` exposes path
/// status, DNS capability, interface availability, and the expensive and
/// constrained hints, but not gateway or resolver addresses; the routing
/// snapshot supplies those separately.
public final class NetworkPathMonitor: @unchecked Sendable {
    // NWPathMonitor cannot be restarted after cancellation, so stop() clears it.
    private let monitor = Mutex<NWPathMonitor?>(nil)
    private let queue = DispatchQueue(label: "dev.routelens.path-monitor", qos: .utility)
    private let state = Mutex(NetworkPathSnapshot.unknown)
    private let started = Mutex(false)

    public init() {}

    public var current: NetworkPathSnapshot {
        state.withLock { $0 }
    }

    public func start() {
        let shouldStart = started.withLock { started -> Bool in
            guard !started else { return false }
            started = true
            return true
        }
        guard shouldStart else { return }

        let pathMonitor = NWPathMonitor()
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let snapshot = NetworkPathSnapshot(
                status: Self.map(path.status),
                isSatisfied: path.status == .satisfied,
                isExpensive: path.isExpensive,
                isConstrained: path.isConstrained,
                supportsDNS: path.supportsDNS,
                supportsIPv4: path.supportsIPv4,
                supportsIPv6: path.supportsIPv6,
                availableInterfaces: path.availableInterfaces.map(\.name).sorted(),
                capturedAt: Date()
            )
            state.withLock { $0 = snapshot }
        }
        monitor.withLock { $0 = pathMonitor }
        pathMonitor.start(queue: queue)
    }

    public func stop() {
        started.withLock { $0 = false }
        let pathMonitor = monitor.withLock { monitor -> NWPathMonitor? in
            defer { monitor = nil }
            return monitor
        }
        pathMonitor?.cancel()
    }

    deinit {
        monitor.withLock { monitor in
            monitor?.cancel()
            monitor = nil
        }
    }

    private static func map(_ status: NWPath.Status) -> NetworkPathSnapshot.Status {
        switch status {
        case .satisfied: .satisfied
        case .unsatisfied: .unsatisfied
        case .requiresConnection: .requiresConnection
        @unknown default: .unknown
        }
    }
}
