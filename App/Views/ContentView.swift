import AppKit
import RouteLensPresentation
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SurfaceTableView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                BackgroundExtensionView {
                    Color(nsColor: .controlBackgroundColor)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if !model.issues.isEmpty {
                        IssueBanner(issues: model.issues)
                    }
                    if model.surface == .sockets, let sample = model.restrictedProcessSample {
                        SocketRestrictionBanner(summary: sample, tooltip: model.restrictedProcessTooltip)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                StatusBar()
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: FloatingControls.reservedHeight)
            }
            .overlay(alignment: .bottom) {
                FloatingControls()
                    .padding(.bottom, 40)
            }
            .navigationTitle(model.surface.title)
            .navigationSubtitle(model.statusLine)
    }
}

struct TableEmptyState: View {
    let symbol: String
    let title: String
    let message: String
    let showsAction: Bool
    let action: () -> Void

    init(symbol: String, title: String, message: String, showsAction: Bool = true, action: @escaping () -> Void) {
        self.symbol = symbol
        self.title = title
        self.message = message
        self.showsAction = showsAction
        self.action = action
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            if showsAction {
                Button("Clear Filter", action: action)
                    .buttonStyle(.link)
            }
        }
        .padding(24)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
    }
}

struct SocketRestrictionBanner: View {
    let summary: String
    let tooltip: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(summary)
                .font(.caption)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: 1)
        }
        .help(tooltip)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(summary)
        .accessibilityValue(tooltip)
    }
}
