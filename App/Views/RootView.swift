import RouteLensPresentation
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        NavigationSplitView(columnVisibility: $model.columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 188, ideal: 218, max: 280)
        } detail: {
            ContentView()
        }
        .inspector(isPresented: $model.isInspectorPresented) {
            InspectorView()
                .inspectorColumnWidth(min: 292, ideal: 332, max: 460)
        }
        .toolbar {
            RouteLensToolbar()
        }
        .navigationSplitViewStyle(.balanced)
        .task {
            // The hosted test bundle and Xcode previews must not open kernel capture.
            let environment = ProcessInfo.processInfo.environment
            guard environment["XCTestConfigurationFilePath"] == nil,
                  environment["XCODE_RUNNING_FOR_PREVIEWS"] == nil else {
                return
            }
            model.installMenuBarIfNeeded()
            model.start()
        }
    }
}

struct RouteLensToolbar: ToolbarContent {
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                ForEach(Cadence.allCases) { cadence in
                    Button {
                        model.setCadence(cadence)
                    } label: {
                        if model.cadence == cadence {
                            Label(cadence.rawValue, systemImage: "checkmark")
                        } else {
                            Text(cadence.rawValue)
                        }
                    }
                }
                Divider()
                Button("Refresh Now") {
                    model.refreshNow()
                }
            } label: {
                Label("Refresh Rate", systemImage: "clock.arrow.circlepath")
            }
            .help("Snapshot refresh rate")
            .accessibilityLabel("Snapshot refresh rate")

            Button {
                model.toggleInspector()
            } label: {
                Label("Inspector", systemImage: "sidebar.right")
            }
            .help("Show or hide the inspector (⌘⌥I)")
            .accessibilityLabel("Show or hide the inspector")

            Button {
                model.refreshNow()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .help("Refresh now (⌘R)")
            .accessibilityLabel("Refresh now")
        }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        List(selection: $model.surface) {
            ForEach(Surface.sidebarGroups) { group in
                Section(group.title) {
                    ForEach(group.surfaces) { surface in
                        row(surface)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("RouteLens")
        .safeAreaInset(edge: .bottom) {
            sidebarFooter
        }
    }

    private func row(_ surface: Surface) -> some View {
        HStack(spacing: 8) {
            Label(surface.title, systemImage: surface.symbolName)
            Spacer(minLength: 8)
            Text(Format.count(model.count(for: surface)))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .tag(surface)
        .accessibilityLabel("\(surface.title), \(model.count(for: surface)) rows")
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(model.isPaused ? Color.orange : Color.green)
                    .frame(width: 6, height: 6)
                Text(model.isPaused ? "Capture paused" : "Live capture")
                    .font(.caption)
                Spacer(minLength: 0)
            }
            if let restriction = model.socketRestrictionText {
                Text(restriction)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else if !model.sidebarProcessLine.isEmpty {
                Text(model.sidebarProcessLine)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityElement(children: .combine)
    }
}
