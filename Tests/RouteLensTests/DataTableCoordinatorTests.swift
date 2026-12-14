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

    @Test func contextMenuFollowsTheClickedRowAcrossRefreshes() throws {
        let selected = try RouteFixtures.route("10.0.0.0", prefix: 24)
        let clicked = try RouteFixtures.route("10.1.0.1", prefix: nil)
        let updated = try RouteFixtures.route("10.1.0.1", prefix: nil, refCount: 2)
        let surface = RouteSurface(family: .v4)
        var targets: [RouteEntry] = []

        func parent(_ rows: [RouteEntry]) -> DataTable<RouteEntry> {
            DataTable(
                rows: rows,
                columns: surface.columns,
                selection: .constant(selected.id),
                sort: .constant(surface.defaultSort),
                contextActions: surface.availableActions(for:),
                onContextAction: { row, action in
                    #expect(action == .copyTSV)
                    targets.append(row)
                }
            )
        }

        let initial = parent([selected, clicked])
        let coordinator = DataTableCoordinator(initial)
        let scrollView = coordinator.makeScrollView()
        coordinator.update(initial)
        let table = try #require(scrollView.documentView as? LensTableView)

        func chooseSummary(from menu: NSMenu) throws {
            let index = try #require(menu.items.firstIndex { $0.title == TableContextAction.copyTSV.title })
            table.menuDidClose(menu)
            menu.performActionForItem(at: index)
        }

        let menu = try #require(table.contextMenuProvider?(1))
        #expect(menu.item(withTitle: TableContextAction.copyCIDR.title) == nil)
        #expect(table.selectedRow == 0)

        coordinator.update(parent([updated, selected]))
        #expect(table.selectedRow == 1)
        try chooseSummary(from: menu)
        #expect(targets == [updated])

        let stale = try #require(table.contextMenuProvider?(0))
        coordinator.update(parent([selected]))
        try chooseSummary(from: stale)
        #expect(targets == [updated])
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
