import Foundation
@testable import RouteLensCore
import Testing

@Suite
struct TelemetrySnapshotTests {
    @Test func failedScanRetainsInventoryAndIssueUntilRecovery() {
        let good = scan(at: 1, sockets: [listener])
        let failure = scan(at: 5, error: "Process listing failed")
        let first = tick(.empty, scan: good)
        let failed = tick(first, scan: failure)
        let issue = CaptureIssue(source: .sockets, message: "Process listing failed", capturedAt: failure.capturedAt)
        #expect(failed.sockets == good)
        #expect(failed.issues == [issue])

        let skipped = tick(failed, scan: nil)
        #expect(skipped.sockets == good)
        #expect(skipped.issues == [issue])

        let empty = scan(at: 10)
        let recovered = tick(skipped, scan: empty)
        #expect(recovered.sockets == empty)
        #expect(recovered.issues.isEmpty)
    }

    @Test func firstFailureAndRepeatedFailuresDoNotInventAnInventory() {
        let first = tick(.empty, scan: scan(at: 1, error: "First failure"))
        let second = tick(first, scan: scan(at: 2, error: "Second failure"))
        #expect(second.sockets == .empty)
        #expect(second.issues.map(\.message) == ["Second failure"])
        let good = scan(at: 3, sockets: [listener])
        let recovered = tick(second, scan: good)
        #expect(recovered.sockets == good)
        #expect(recovered.issues.isEmpty)
    }

    @Test func limitedAndRestrictedInventoriesRemainUsable() {
        let capped = scan(at: 1, sockets: [listener], limited: true)
        let first = tick(.empty, scan: capped)
        #expect(first.sockets == capped)
        #expect(first.issues.map(\.source) == [.sockets])
        #expect(tick(first, scan: nil).issues == first.issues)

        let failed = tick(first, scan: scan(at: 2, error: "Process listing failed"))
        #expect(failed.sockets == capped)
        #expect(failed.issues.count == 2)
        #expect(failed.issues.last == first.issues.first)

        let restricted = scan(at: 3, denied: [RestrictedProcess(pid: 42, name: nil)])
        let recovered = tick(failed, scan: restricted)
        #expect(recovered.sockets == restricted)
        #expect(recovered.issues.isEmpty)
    }

    @Test func skippedScanCarriesOnlySocketIssuesIntoNextTick() {
        let failedScan = scan(at: 1, error: "Process listing failed")
        let previous = tick(.empty, scan: failedScan)
        let failedReaders = previous.merging(
            routes: .failure(.captureFailed(source: "Routing", message: "Unavailable")),
            neighbors: .failure(.captureFailed(source: "Neighbors", message: "Unavailable")),
            interfaces: .success([]),
            path: .unknown,
            socketScan: nil,
            capturedAt: Date(timeIntervalSince1970: 2),
            captureDuration: 0
        )
        #expect(failedReaders.interfaces == previous.interfaces)
        #expect(failedReaders.issues.map(\.source) == [.routing, .neighbors, .interfaces, .sockets])
        #expect(tick(failedReaders, scan: nil).issues == previous.issues)
    }

    private func tick(_ previous: TelemetrySnapshot, scan: SocketInventory?) -> TelemetrySnapshot {
        previous.merging(
            routes: .success([]),
            neighbors: .success([]),
            interfaces: .success([interface]),
            path: .unknown,
            socketScan: scan,
            capturedAt: scan?.capturedAt ?? previous.capturedAt.addingTimeInterval(1),
            captureDuration: 0
        )
    }

    private let listener = SocketEntry(
        process: ProcessIdentity(pid: 17, name: "example", executablePath: nil),
        fileDescriptor: 3, addressFamily: .ipv4, transport: .tcp, state: .listen,
        local: .any, remote: nil, receiveBufferBytes: 0, sendBufferBytes: 0
    )

    private let interface = InterfaceSnapshot(
        name: "en0", index: 1, kind: .ethernet, flags: [.up], mtu: 1500, baudRate: 0,
        macAddress: nil, addresses: [],
        counters: InterfaceCounters(
            receivedBytes: 0, sentBytes: 0, receivedPackets: 0, sentPackets: 0,
            receiveErrors: 0, sendErrors: 0, inputDrops: 0, collisions: 0
        ),
        rates: .zero, history: InterfaceHistory(), lastChange: nil
    )

    private func scan(
        at time: TimeInterval,
        sockets: [SocketEntry] = [],
        error: String? = nil,
        limited: Bool = false,
        denied: [RestrictedProcess] = []
    ) -> SocketInventory {
        let stats = SocketScanStats(
            processesTotal: sockets.count + denied.count,
            processesReadable: sockets.count,
            processesDenied: denied.count,
            fileDescriptorsExamined: sockets.count,
            socketsFound: sockets.count,
            socketReadFailures: 0,
            pidListFailures: error == nil ? 0 : 1,
            duration: 0,
            hitSocketLimit: limited,
            systemError: error
        )
        return SocketInventory(
            sockets: sockets, restrictedProcesses: denied, stats: stats,
            capturedAt: Date(timeIntervalSince1970: time)
        )
    }
}
