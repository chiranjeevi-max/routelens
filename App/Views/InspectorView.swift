import AppKit
import RouteLensPresentation
import SwiftUI

struct InspectorView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                content
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(model.selection)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .background(Color.clear)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: model.surface.symbolName)
                .font(.title3.weight(.regular))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(model.surface.inspectorTitle)
                    .font(.headline)
                Text(model.selectionSummary)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 8)

            Menu {
                ForEach(model.copyActions) { action in
                    Button(action.title) { model.copy(action) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(!model.hasSelection)
            .help("Copy the selected row")
            .accessibilityLabel("Copy selected row")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        if let selected = model.selectedRow {
            switch selected {
            case .route(_, let route):
                RouteInspector(route: route)
            case .interface(_, let interface):
                InterfaceInspector(interface: interface)
            case .neighbor(_, let neighbor):
                NeighborInspector(neighbor: neighbor)
            case .socket(_, let socket):
                SocketInspectorView(socket: socket)
            case .event(_, let event):
                EventInspector(event: event)
            }
        } else {
            inspectorEmpty
        }
    }

    private var inspectorEmpty: some View {
        VStack(spacing: 10) {
            Image(systemName: "sidebar.right")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.tertiary)
            Text("Select a row")
                .font(.headline)
            Text("Decoded fields, CIDR math, throughput history, and copy actions appear here.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 280)
        .padding(20)
        .background(Color(nsColor: .controlBackgroundColor))
        .accessibilityElement(children: .combine)
    }
}
