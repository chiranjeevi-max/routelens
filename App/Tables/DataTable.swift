import AppKit
import RouteLensPresentation
import SwiftUI

@MainActor
struct DataTable<Row: Identifiable & Hashable>: NSViewRepresentable where Row.ID: Hashable {
    typealias NSViewType = NSScrollView
    typealias Coordinator = DataTableCoordinator<Row>

    let rows: [Row]
    let columns: [Column<Row>]
    let selection: Binding<Row.ID?>
    let sort: Binding<TableSort?>
    let contextActions: (Row) -> [TableContextAction]
    let accessibilityLabel: String
    let autosaveName: String?
    let onActivate: (Row.ID) -> Void
    let onContextAction: (Row, TableContextAction) -> Void
    let onSpace: () -> Void

    init(
        rows: [Row],
        columns: [Column<Row>],
        selection: Binding<Row.ID?>,
        sort: Binding<TableSort?>,
        contextActions: @escaping (Row) -> [TableContextAction] = { _ in [] },
        accessibilityLabel: String = "Data table",
        autosaveName: String? = nil,
        onActivate: @escaping (Row.ID) -> Void = { _ in },
        onContextAction: @escaping (Row, TableContextAction) -> Void = { _, _ in },
        onSpace: @escaping () -> Void = {}
    ) {
        self.rows = rows
        self.columns = columns
        self.selection = selection
        self.sort = sort
        self.contextActions = contextActions
        self.accessibilityLabel = accessibilityLabel
        self.autosaveName = autosaveName
        self.onActivate = onActivate
        self.onContextAction = onContextAction
        self.onSpace = onSpace
    }

    func makeCoordinator() -> Coordinator {
        DataTableCoordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.makeScrollView()
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.update(self)
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.dismantle()
    }
}
