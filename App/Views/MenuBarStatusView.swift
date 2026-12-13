import AppKit
import RouteLensPresentation
import SwiftUI

struct MenuBarStatusView: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("RouteLens")
                    .font(.headline)
                Spacer()
                Circle()
                    .fill(healthColor)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(model.defaultRouteHealth.rawValue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(model.menuBarRates)
                    .font(.title3.monospacedDigit())
                Text("\(model.menuBarInterfaceName) · \(model.statusLine)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                detailRow("Default route", model.snapshot.defaultRoute?.destinationText ?? "None")
                detailRow("Gateway", model.snapshot.defaultGateway?.description ?? "—")
                detailRow("Sockets", Format.count(model.snapshot.sockets.sockets.count))
                detailRow("Routes", Format.count(model.snapshot.routes.count))
            }

            Divider()

            HStack {
                Button("Open RouteLens") {
                    openMainWindow()
                }
                Button(model.isPaused ? "Resume" : "Pause") {
                    model.togglePause()
                }
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(width: 320)
    }

    private var healthColor: Color {
        switch model.defaultRouteHealth {
        case .healthy: .green
        case .noGateway, .unknownInterface: .orange
        case .missing, .down: .red
        }
    }

    private func openMainWindow() {
        NSApp.activate()
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && $0.level == .normal }) {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        } else {
            NSWorkspace.shared.openApplication(
                at: Bundle.main.bundleURL,
                configuration: NSWorkspace.OpenConfiguration()
            )
        }
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.caption.monospacedDigit())
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}
