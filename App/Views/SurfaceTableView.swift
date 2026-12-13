import RouteLensPresentation
import SwiftUI

struct SurfaceTableView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.content {
        case .routes(let definition, let rows):
            table(
                rows: rows,
                surface: definition,
                selection: model.selectionBinding(
                    get: { $0.routeID },
                    set: { .route($0) }
                )
            )
        case .interfaces(let definition, let rows):
            table(
                rows: rows,
                surface: definition,
                selection: model.selectionBinding(
                    get: { $0.interfaceID },
                    set: { .interface($0) }
                )
            )
        case .neighbors(let definition, let rows):
            table(
                rows: rows,
                surface: definition,
                selection: model.selectionBinding(
                    get: { $0.neighborID },
                    set: { .neighbor($0) }
                )
            )
        case .sockets(let definition, let rows):
            table(
                rows: rows,
                surface: definition,
                selection: model.selectionBinding(
                    get: { $0.socketID },
                    set: { .socket($0) }
                )
            )
        case .events(let definition, let rows):
            table(
                rows: rows,
                surface: definition,
                selection: model.selectionBinding(
                    get: { $0.eventID },
                    set: { .event($0) }
                )
            )
        }
    }

    private func table<S: SurfaceDefinition>(
        rows: [S.Row],
        surface: S,
        selection: Binding<S.Row.ID?>
    ) -> some View {
        _ = model.selection
        _ = model.sort(for: surface.surface)
        return ZStack {
            DataTable(
                rows: rows,
                columns: surface.columns,
                selection: selection,
                sort: model.sortBinding(for: surface.surface),
                contextActions: surface.contextActions,
                accessibilityLabel: surface.surface.accessibilityLabel,
                autosaveName: surface.surface.autosaveName,
                onActivate: { id in
                    selection.wrappedValue = id
                    model.isInspectorPresented = true
                },
                onContextAction: { id, action in
                    guard let row = rows.first(where: { $0.id == id }) else { return }
                    model.handleContext(action, row: row, surface: surface)
                },
                onSpace: { model.toggleInspector() }
            )

            if rows.isEmpty {
                let empty = surface.emptyState(for: model.filterQuery)
                TableEmptyState(
                    symbol: empty.symbol,
                    title: empty.title,
                    message: empty.message,
                    showsAction: model.filterQuery.isActive
                ) {
                    if !model.filterText.isEmpty {
                        model.filterText = ""
                    }
                }
            }
        }
    }
}
