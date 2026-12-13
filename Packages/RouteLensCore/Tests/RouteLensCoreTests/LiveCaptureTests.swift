import Foundation
import RouteLensCore
import Testing

@Test func liveRoutingSnapshot() throws {
    let snapshot = try RoutingSnapshotter().capture()
    #expect(!snapshot.routes.isEmpty)
    #expect(snapshot.defaultRoute != nil)
    #expect(snapshot.defaultInterfaceName != nil)
}

@Test func liveRouteIdentifiersAreUnique() throws {
    let snapshot = try RoutingSnapshotter().capture()
    let identifiers = snapshot.routes.map(\.id)
    #expect(Set(identifiers).count == identifiers.count)
}

@Test func liveInterfaceSample() throws {
    let monitor = InterfaceMonitor()
    let first = try monitor.sample(at: 0)
    let second = try monitor.sample(at: 1_000_000_000)
    #expect(!first.isEmpty)
    #expect(!second.isEmpty)
    #expect(second.contains { $0.name == "lo0" })
}

@Test func liveSocketInventoryIsBounded() {
    let inventory = SocketInspector(maximumSockets: 2_000).scan()
    #expect(inventory.stats.processesTotal > 0)
    #expect(inventory.stats.processesReadable > 0)
    #expect(inventory.sockets.count <= 2_000)
    #expect(inventory.stats.duration < 30)
    #expect(inventory.stats.systemError == nil)
    // A process is read or denied, never both, so the two counters
    // cannot exceed the pid total.
    #expect(inventory.stats.processesReadable + inventory.stats.processesDenied <= inventory.stats.processesTotal)
}

@Test func pathMonitorPublishesSnapshot() async throws {
    let monitor = NetworkPathMonitor()
    monitor.start()
    defer { monitor.stop() }
    try await Task.sleep(for: .milliseconds(150))
    let snapshot = monitor.current
    #expect(snapshot.status != .unknown)
    #expect(snapshot.capturedAt != nil)
}
