import AppKit
@testable import RouteLens
import RouteLensCore
import RouteLensPresentation
import SwiftUI
import Testing

@Suite
@MainActor
struct DataTableCoordinatorTests {
    @Test func partialRowChangeKeepsRowViewsAndUpdatesCells() throws {
        let rows = [
            try RouteFixtures.route("10.0.0.0", prefix: 24, refCount: 1),
            try RouteFixtures.route("10.1.0.0", prefix: 24, refCount: 1)
        ]
        let (coordinator, tableView) = try makeTable(rows)

        let originalRowView = try #require(tableView.rowView(atRow: 0, makeIfNecessary: true))

        var changed = rows
        changed[0] = try RouteFixtures.route("10.0.0.0", prefix: 24, refCount: 2)
        coordinator.update(makeParent(changed))

        let rowView = try #require(tableView.rowView(atRow: 0, makeIfNecessary: false))
        #expect(rowView === originalRowView)

        let refsColumn = try #require(tableView.tableColumns.firstIndex { $0.identifier.rawValue == "refs" })
        let cell = try #require(rowView.view(atColumn: refsColumn) as? LensCellView)
        #expect(cell.textField?.stringValue == "2")
    }

    @Test func rowIdentityChangeRebuildsRows() throws {
        let rows = [try RouteFixtures.route("10.0.0.0", prefix: 24, refCount: 1)]
        let (coordinator, tableView) = try makeTable(rows)
        #expect(tableView.numberOfRows == 1)

        coordinator.update(makeParent([try RouteFixtures.route("10.2.0.0", prefix: 24)]))
        #expect(tableView.numberOfRows == 1)
        let rebuiltRow = try #require(tableView.rowView(atRow: 0, makeIfNecessary: true))
        let destinationCell = try #require(rebuiltRow.view(atColumn: 0) as? LensCellView)
        #expect(destinationCell.textField?.stringValue == "10.2.0.0/24")

        coordinator.update(makeParent(rows + [try RouteFixtures.route("10.3.0.0", prefix: 24, refCount: 1)]))
        #expect(tableView.numberOfRows == 2)
    }

    @Test func duplicateRowIdentifiersAreDropped() throws {
        let route = try RouteFixtures.route("10.0.0.0", prefix: 24, refCount: 1)
        let (_, tableView) = try makeTable([route, route])
        #expect(tableView.numberOfRows == 1)
    }

    @Test func emptyRowsClearTheTable() throws {
        let (_, tableView) = try makeTable([])
        #expect(tableView.numberOfRows == 0)
    }

    private func makeTable(_ rows: [RouteEntry]) throws -> (DataTableCoordinator<RouteEntry>, NSTableView) {
        // Runs without a window so the test needs no display; makeIfNecessary:
        // true is required because no layout pass occurs. Row-view identity is
        // an AppKit implementation detail, not a contract.
        let coordinator = DataTableCoordinator(makeParent(rows))
        let scrollView = coordinator.makeScrollView()
        coordinator.update(makeParent(rows))
        let tableView = try #require(scrollView.documentView as? NSTableView)
        return (coordinator, tableView)
    }

    private func makeParent(_ rows: [RouteEntry]) -> DataTable<RouteEntry> {
        DataTable(
            rows: rows,
            columns: RouteSurface(family: .v4).columns,
            selection: .constant(nil),
            sort: .constant(RouteSurface(family: .v4).defaultSort)
        )
    }

}
