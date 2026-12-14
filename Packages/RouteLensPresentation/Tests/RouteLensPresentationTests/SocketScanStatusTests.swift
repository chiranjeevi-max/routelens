import Foundation
import RouteLensCore
import RouteLensPresentation
import Testing

@Suite
struct SocketScanStatusTests {
    @Test func firstScanDistinguishesWaitingFailureAndEmptySuccess() throws {
        let failed = snapshot(.empty, issue: .sockets)
        let recovered = snapshot(inventory())
        #expect(try emptyTitle(.empty) == "Waiting for socket scan")
        #expect(try emptyTitle(snapshot(.empty, issue: .routing)) == "Waiting for socket scan")
        #expect(try emptyTitle(failed) == "Socket scan failed")
        #expect(try emptyTitle(recovered) == "No sockets found")
        #expect(try emptyTitle(snapshot(inventory(readable: 0))) == "No sockets found")
    }

    @Test func filtersExplainEmptyResultsOnlyWhenThereAreRowsToHide() throws {
        let filtered = snapshot(inventory(sockets: [listener]))
        #expect(try emptyTitle(.empty, filter: "missing") == "Waiting for socket scan")
        #expect(try emptyTitle(snapshot(inventory()), filter: "missing") == "No sockets found")
        #expect(try emptyTitle(filtered, filter: "missing") == "No matching sockets")
    }

    @Test func incompleteCoverageDoesNotClaimThereAreNoSockets() throws {
        let denied = snapshot(inventory(readable: 0, denied: 1))
        let limited = snapshot(inventory(limited: true), issue: .sockets)
        #expect(try emptyTitle(denied) == "No visible sockets")
        #expect(try emptyTitle(snapshot(inventory(readFailures: 1))) == "No visible sockets")
        #expect(try emptyTitle(limited) == "Socket limit reached")
    }

    @Test func retainedInventoryKeepsItsSummary() throws {
        let previous = inventory(sockets: [listener])
        let good = SocketScanStatus(snapshot: snapshot(previous))
        let retained = SocketScanStatus(snapshot: snapshot(previous, issue: .sockets))
        #expect(retained.statusLine == good.statusLine)
        #expect(retained.sidebarLine == good.sidebarLine)
        #expect(try emptyTitle(snapshot(inventory(), issue: .sockets)) == "No sockets found")
        #expect(SocketScanStatus(snapshot: snapshot(.empty, issue: .sockets)).sidebarLine == "Socket scan failed")
        #expect(SocketScanStatus(snapshot: snapshot(inventory(readable: 0))).statusLine.contains("0 processes"))
    }

    @Test func restrictionsUseTheDeniedCountAndBoundTheVisibleSample() {
        let processes = (1...7).map { RestrictedProcess(pid: Int32($0), name: $0 == 1 ? nil : "app\($0)") }
        let scan = SocketScanStatus(snapshot: snapshot(inventory(denied: 12, sample: processes)))
        #expect(scan.statusLine == "12 unreadable processes")
        #expect(scan.sidebarLine == scan.statusLine)
        #expect(scan.restrictionSummary?.contains("PID 1, PID 2 app2") == true)
        #expect(scan.restrictionSummary?.contains("app7") == false)
        #expect(scan.restrictionTooltip.hasSuffix("PID 7 app7"))

        let noSample = SocketScanStatus(snapshot: snapshot(inventory(denied: 1)))
        #expect(noSample.restrictionSummary == "1 unreadable process")
        #expect(noSample.restrictionTooltip.isEmpty)
    }

    private func emptyTitle(_ snapshot: TelemetrySnapshot, filter: String = "") throws -> String {
        let query = SurfaceQuery(text: filter, scope: .all)
        let content = SurfaceContent.make(
            surface: .sockets, snapshot: snapshot, events: [], query: query, sort: { $0.defaultSort }
        )
        guard case .sockets(let surface, let rows) = content else {
            Issue.record("Expected the socket table")
            return ""
        }
        try #require(rows.isEmpty)
        return surface.emptyState(for: query).title
    }

    private let listener = SocketEntry(
        process: ProcessIdentity(pid: 17, name: "example", executablePath: nil),
        fileDescriptor: 3, addressFamily: .ipv4, transport: .tcp, state: .listen,
        local: .any, remote: nil, receiveBufferBytes: 0, sendBufferBytes: 0
    )

    private func inventory(
        sockets: [SocketEntry] = [], readable: Int = 1, denied: Int = 0,
        sample: [RestrictedProcess] = [], limited: Bool = false, readFailures: Int = 0
    ) -> SocketInventory {
        let stats = SocketScanStats(
            processesTotal: readable + denied, processesReadable: readable, processesDenied: denied,
            fileDescriptorsExamined: sockets.count + readFailures, socketsFound: sockets.count + readFailures,
            socketReadFailures: readFailures,
            pidListFailures: 0, duration: 0.02, hitSocketLimit: limited, systemError: nil
        )
        return SocketInventory(
            sockets: sockets, restrictedProcesses: sample, stats: stats, capturedAt: Date(timeIntervalSince1970: 1)
        )
    }

    private func snapshot(_ inventory: SocketInventory, issue: CaptureIssue.Source? = nil) -> TelemetrySnapshot {
        TelemetrySnapshot(
            routes: [], neighbors: [], interfaces: [], path: .unknown, sockets: inventory,
            capturedAt: Date(timeIntervalSince1970: 5), captureDuration: 0,
            issues: issue.map { [CaptureIssue(source: $0, message: "Unavailable")] } ?? []
        )
    }
}
