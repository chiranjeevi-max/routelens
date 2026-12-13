import Darwin
import Foundation
import Synchronization

/// Streams `PF_ROUTE` kernel messages from a non-blocking raw socket.
///
/// The socket and its 64 KiB buffer are owned by one serial utility queue.
/// Handlers run synchronously on that queue; a slow handler blocks draining.
/// `stop()` cancels the source, and the cancel handler closes the descriptor
/// and frees the buffer. Callers that need a polling fallback use
/// `RoutingSnapshotter` on their own cadence.
public final class RouteEventMonitor: @unchecked Sendable {
    private struct State: @unchecked Sendable {
        var fileDescriptor: Int32?
        var source: DispatchSourceRead?
        var buffer: UnsafeMutablePointer<UInt8>?
        var pendingByteCount = 0
        var sequence: UInt64 = 0
        var handler: (@Sendable (RouteEvent) -> Void)?
        var errorHandler: (@Sendable (RouteLensError) -> Void)?
        var lastError: String?
    }

    private static let readCapacity = 64 * 1024

    private let state = Mutex(State())
    private let lifecycle = Mutex(())
    private let queue = DispatchQueue(label: "dev.routelens.route-events", qos: .utility)
    private let interfaceNames = Mutex<[UInt16: String]>([:])
    private let eventDecoder = RouteEventDecoder()

    public init() {}

    public var isRunning: Bool {
        state.withLock { $0.source != nil }
    }

    public var lastErrorDescription: String? {
        state.withLock { $0.lastError }
    }

    public func setHandler(_ handler: @escaping @Sendable (RouteEvent) -> Void) {
        state.withLock { $0.handler = handler }
    }

    public func setErrorHandler(_ handler: @escaping @Sendable (RouteLensError) -> Void) {
        state.withLock { $0.errorHandler = handler }
    }

    public func start() throws {
        try lifecycle.withLock { _ in
            let shouldStart = state.withLock { $0.source == nil }
            guard shouldStart else { return }

            let descriptor = socket(PF_ROUTE, SOCK_RAW, 0)
            guard descriptor >= 0 else {
                throw RouteLensError.routeSocket(code: errno)
            }

            guard fcntl(descriptor, F_SETFL, O_NONBLOCK) != -1 else {
                let code = errno
                close(descriptor)
                throw RouteLensError.routeSocket(code: code)
            }
            _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
            var receiveBufferSize: Int32 = 1 << 20
            _ = setsockopt(
                descriptor,
                SOL_SOCKET,
                SO_RCVBUF,
                &receiveBufferSize,
                socklen_t(MemoryLayout<Int32>.size)
            )

            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: Self.readCapacity)

            let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
            source.setEventHandler { [weak self] in
                self?.drain()
            }
            source.setCancelHandler {
                close(descriptor)
                buffer.deallocate()
            }

            state.withLock {
                $0.fileDescriptor = descriptor
                $0.source = source
                $0.buffer = buffer
                $0.pendingByteCount = 0
                $0.lastError = nil
            }
            interfaceNames.withLock { $0 = RoutingSnapshotter.interfaceNames() }
            source.resume()
        }
    }

    public func stop() {
        lifecycle.withLock { _ in
            let source = state.withLock { state -> DispatchSourceRead? in
                let existing = state.source
                state.source = nil
                state.fileDescriptor = nil
                state.buffer = nil
                state.pendingByteCount = 0
                return existing
            }
            source?.cancel()
        }
    }

    deinit {
        stop()
    }

    private func drain() {
        guard state.withLock({ $0.source != nil }) else { return }
        let snapshot = state.withLock { ($0.fileDescriptor, $0.buffer, $0.pendingByteCount) }
        guard let descriptor = snapshot.0, let buffer = snapshot.1 else { return }
        var pending = snapshot.2

        while true {
            guard state.withLock({ $0.source != nil }) else { return }
            guard pending < Self.readCapacity else {
                stop()
                report(.captureFailed(
                    source: "PF_ROUTE",
                    message: "Route message exceeded the read buffer"
                ))
                return
            }

            let count = read(descriptor, buffer.advanced(by: pending), Self.readCapacity - pending)
            if count > 0 {
                let total = pending + count
                do {
                    let result = try decodeEvents(buffer: buffer, count: total)
                    if result.consumed < total {
                        let remaining = total - result.consumed
                        memmove(buffer, buffer.advanced(by: result.consumed), remaining)
                        pending = remaining
                    } else {
                        pending = 0
                    }
                    state.withLock { $0.pendingByteCount = pending }
                    if !result.events.isEmpty {
                        let handler = state.withLock { $0.handler }
                        for event in result.events {
                            handler?(event)
                        }
                    }
                } catch let error as RouteLensError {
                    state.withLock { $0.pendingByteCount = pending }
                    stop()
                    report(error)
                    return
                } catch {
                    state.withLock { $0.pendingByteCount = pending }
                    stop()
                    report(.captureFailed(source: "PF_ROUTE", message: error.localizedDescription))
                    return
                }
                continue
            }

            if count == 0 {
                stop()
                return
            }

            switch errno {
            case EINTR:
                continue
            case EAGAIN, EWOULDBLOCK:
                return
            default:
                stop()
                report(.routeSocket(code: errno))
                return
            }
        }
    }

    private func report(_ error: RouteLensError) {
        let handler = state.withLock { state -> (@Sendable (RouteLensError) -> Void)? in
            state.lastError = error.errorDescription
            return state.errorHandler
        }
        handler?(error)
    }

    private func decodeEvents(buffer: UnsafeMutablePointer<UInt8>, count: Int) throws -> RouteEventDecoder.Result {
        let span = RawSpan(_unsafeBytes: UnsafeRawBufferPointer(start: buffer, count: count))
        let wallClock = ContinuousClockValue.wallClock()
        let monotonic = ContinuousClockValue.nanoseconds()
        return try eventDecoder.decode(
            span,
            wallClock: wallClock,
            monotonic: monotonic,
            interfaceName: { [weak self] index in self?.name(for: index) },
            nextID: {
                state.withLock { state in
                    state.sequence &+= 1
                    return RouteEvent.ID(sequence: state.sequence)
                }
            }
        )
    }

    private func name(for index: UInt16) -> String? {
        guard index != 0 else { return nil }
        if let cached = interfaceNames.withLock({ $0[index] }) { return cached }

        var buffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        let resolved = buffer.withUnsafeMutableBufferPointer { pointer in
            if_indextoname(UInt32(index), pointer.baseAddress)
        }
        guard resolved != nil else { return nil }
        let name = CStringText.buffer(buffer)
        interfaceNames.withLock { $0[index] = name }
        return name
    }
}
