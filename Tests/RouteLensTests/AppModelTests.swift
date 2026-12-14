import AppKit
import Foundation
@testable import RouteLens
import RouteLensCore
import RouteLensPresentation
import Testing

@Suite
@MainActor
struct AppModelTests {
    @Test func surfaceChangeNormalizesUnsupportedFilterScope() {
        let model = AppModel()
        model.surface = .sockets
        #expect(model.availableFilterScopes.contains(.process))
        #expect(!model.availableFilterScopes.contains(.interface))

        model.filterScope = .process
        model.surface = .routesV4
        #expect(model.filterScope == .all)
        #expect(model.availableFilterScopes.contains(.interface))
        #expect(!model.availableFilterScopes.contains(.process))
    }

    @Test func selectionBindingRoundTripsRouteIdentity() throws {
        let model = AppModel()
        let route = try RouteFixtures.route("10.0.0.0", prefix: 24)
        let binding = model.selectionBinding(
            get: { $0.routeID },
            set: { .route($0) }
        )

        binding.wrappedValue = route.id
        #expect(model.selection == .route(route.id))
        #expect(binding.wrappedValue == route.id)

        binding.wrappedValue = nil
        #expect(model.selection == nil)
    }

    @Test func interfaceFilterReconcilesSelectionAgainstTheCompleteQuery() throws {
        let model = AppModel()
        let route = try RouteFixtures.route("10.0.0.0", prefix: 24)
        model.apply(TelemetrySnapshot(
            routes: [route], neighbors: [], interfaces: [], path: .unknown,
            sockets: .empty, capturedAt: .distantPast, captureDuration: 0, issues: []
        ))
        model.filterScope = .address
        model.filterText = "10.0"
        model.selection = .route(route.id)

        model.handleContext(.filterInterface, row: route, surface: RouteSurface(family: .v4))
        #expect(model.filterScope == .interface)
        #expect(model.filterText == "en0")
        #expect(model.selection == .route(route.id))
        #expect(model.selectedRow?.summary == "10.0.0.0/24")

        model.filterText = " en0 "
        #expect(model.filterText == " en0 ")
        #expect(model.hasSelection)
        model.filterText = "en1"
        #expect(model.selection == nil)
    }

    @Test func switchingFromProcessToAllFieldsPreservesSelectionForPIDSearch() {
        let socket = SocketEntry(
            process: ProcessIdentity(pid: 73129, name: "example", executablePath: nil),
            fileDescriptor: 3, addressFamily: .ipv4, transport: .udp, state: nil,
            local: .any, remote: nil, receiveBufferBytes: 0, sendBufferBytes: 0
        )
        let model = AppModel()
        model.surface = .sockets
        model.apply(TelemetrySnapshot(
            routes: [], neighbors: [], interfaces: [], path: .unknown,
            sockets: SocketInventory(sockets: [socket], restrictedProcesses: [], stats: .empty, capturedAt: .now),
            capturedAt: .now, captureDuration: 0, issues: []
        ))
        model.filterScope = .process
        model.filterText = "73129"
        model.selection = .socket(socket.id)
        #expect(model.hasSelection)

        model.filterScope = .all
        #expect(model.selection == .socket(socket.id))
        #expect(model.hasSelection)
    }

    @Test func copyActionsDependOnTheSelectedRoute() throws {
        let model = AppModel()
        let network = try RouteFixtures.route("10.0.0.0", prefix: 24)
        let host = try RouteFixtures.route("10.1.0.1", prefix: nil)
        model.apply(TelemetrySnapshot(
            routes: [network, host], neighbors: [], interfaces: [], path: .unknown,
            sockets: .empty, capturedAt: .distantPast, captureDuration: 0, issues: []
        ))

        #expect(model.copyActions.isEmpty)
        model.selection = .route(network.id)
        #expect(model.copyActions == [.copyTSV, .copyCIDR, .copyJSON])
        model.selection = .route(host.id)
        #expect(model.copyActions == [.copyTSV, .copyJSON])
        #expect(model.selectedRow?.resolve(.copyCIDR) == nil)
    }

    @Test func columnAlignmentMapsToAppKit() {
        #expect(ColumnAlignment.leading.textAlignment == .left)
        #expect(ColumnAlignment.center.textAlignment == .center)
        #expect(ColumnAlignment.trailing.textAlignment == .right)
    }

    @Test func pausingKeepsTheLastActiveCadence() {
        let model = AppModel()
        model.setCadence(.twoSeconds)
        model.setCadence(.paused)
        model.togglePause()
        #expect(model.cadence == .twoSeconds)
    }
}
