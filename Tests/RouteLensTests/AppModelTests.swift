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
