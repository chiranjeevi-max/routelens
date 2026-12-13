import Darwin
import Foundation
@testable import RouteLensCore
import Testing

private final class SnapshotRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [TelemetrySnapshot] = []

    func append(_ snapshot: TelemetrySnapshot) {
        lock.lock()
        values.append(snapshot)
        lock.unlock()
    }

    var snapshots: [TelemetrySnapshot] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

@Test func telemetryEnginePublishesSnapshots() async throws {
    let engine = TelemetryEngine()
    let recorder = SnapshotRecorder()
    await engine.start { snapshot in
        recorder.append(snapshot)
    }
    await engine.update(options: TelemetryOptions(tickInterval: .milliseconds(100), scanSocketsEveryTick: false))
    defer { Task { await engine.stop() } }

    try await Task.sleep(for: .milliseconds(450))
    let snapshots = recorder.snapshots
    #expect(!snapshots.isEmpty)
    let last = try #require(snapshots.last)
    #expect(!last.routes.isEmpty)
    #expect(!last.interfaces.isEmpty)
    #expect(last.capturedAt > Date.distantPast)
}

@Test func socketInspectorFindsOwnListener() throws {
    let descriptor = socket(AF_INET, SOCK_STREAM, 0)
    #expect(descriptor >= 0)
    guard descriptor >= 0 else { return }
    defer { close(descriptor) }

    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = UInt8(AF_INET)
    address.sin_port = 0
    address.sin_addr.s_addr = inet_addr("127.0.0.1")

    let bindResult = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
            bind(descriptor, socketAddress, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    #expect(bindResult == 0)
    #expect(listen(descriptor, 1) == 0)
    guard bindResult == 0 else { return }

    var boundAddress = sockaddr_in()
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let nameResult = withUnsafeMutablePointer(to: &boundAddress) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
            getsockname(descriptor, socketAddress, &length)
        }
    }
    #expect(nameResult == 0)
    guard nameResult == 0 else { return }
    let port = UInt16(bigEndian: boundAddress.sin_port)

    let inventory = SocketInspector(maximumSockets: 20_000).scan()
    let match = inventory.sockets.first {
        $0.process.pid == getpid()
            && $0.transport == .tcp
            && $0.state == .listen
            && $0.local.port == port
    }
    #expect(match != nil)
    #expect(match?.local.description.hasPrefix("127.0.0.1") == true)
}

@Test func socketInspectorFindsDescriptorBeyondTheInitialListingBuffer() throws {
    // Eight descriptors smaller than this process's table forces the
    // truncation retry; a listener opened behind the filler descriptors is
    // only visible if the retry keeps every entry.
    let scratch = open("/dev/null", O_RDONLY)
    #expect(scratch >= 0)
    guard scratch >= 0 else { return }
    var duplicates: [Int32] = []
    defer {
        for descriptor in duplicates { close(descriptor) }
        close(scratch)
    }
    for _ in 0..<32 {
        let duplicate = dup(scratch)
        #expect(duplicate >= 0)
        if duplicate < 0 { return }
        duplicates.append(duplicate)
    }

    let listener = socket(AF_INET, SOCK_STREAM, 0)
    #expect(listener >= 0)
    guard listener >= 0 else { return }
    defer { close(listener) }

    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = UInt8(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    let bindResult = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
            bind(listener, socketAddress, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    #expect(bindResult == 0)
    guard bindResult == 0, listen(listener, 1) == 0 else { return }

    let inventory = SocketInspector(maximumSockets: 20_000, initialDescriptorCapacity: 8).scan()
    let match = inventory.sockets.first {
        $0.process.pid == getpid() && $0.fileDescriptor == listener
    }
    #expect(match != nil)
}

@Test func routeEventMonitorStartsAndStops() throws {
    let monitor = RouteEventMonitor()
    try monitor.start()
    #expect(monitor.isRunning)
    try #require(monitor.lastErrorDescription == nil)
    monitor.stop()
    #expect(!monitor.isRunning)
}

@Test func routeEventMonitorDoubleStartAndStopIsSafe() throws {
    let monitor = RouteEventMonitor()
    try monitor.start()
    try monitor.start()
    #expect(monitor.isRunning)
    monitor.stop()
    monitor.stop()
    #expect(!monitor.isRunning)
}

@Test func pathMonitorCanRestartAfterStop() {
    let monitor = NetworkPathMonitor()
    monitor.start()
    monitor.stop()
    monitor.start()
    monitor.stop()
}

@Test func socketScanWithZeroLimitReturnsNoSockets() {
    let inventory = SocketInspector(maximumSockets: 0).scan()
    #expect(inventory.sockets.isEmpty)
    #expect(inventory.stats.hitSocketLimit)
}
