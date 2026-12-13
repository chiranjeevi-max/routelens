import AppKit
import RouteLensCore
import RouteLensPresentation
import SwiftUI

struct LensGlassModifier: ViewModifier {
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(Capsule().fill(Color(nsColor: .controlBackgroundColor)))
                .overlay {
                    Capsule()
                        .strokeBorder(
                            Color(nsColor: contrast == .increased ? .labelColor : .separatorColor),
                            lineWidth: contrast == .increased ? 1.5 : 1
                        )
                }
        } else {
            content
                .glassEffect(.regular.interactive(interactive), in: Capsule())
                .overlay {
                    if contrast == .increased {
                        Capsule().strokeBorder(Color(nsColor: .labelColor), lineWidth: 1)
                    }
                }
        }
    }
}

extension View {
    func lensGlassCapsule(interactive: Bool = false) -> some View {
        modifier(LensGlassModifier(interactive: interactive))
    }
}

struct FloatingControls: View {
    static let reservedHeight: CGFloat = 56

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var filterFocused: Bool
    @Namespace private var glassNamespace

    var body: some View {
        @Bindable var model = model

        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 8) {
                pauseControl
                filterControl
                clearControl
            }
            .padding(6)
        }
        .transaction { transaction in
            if reduceMotion {
                transaction.animation = nil
            }
        }
        .onChange(of: model.filterFocusRequest) { _, _ in
            filterFocused = true
        }
    }

    private var pauseControl: some View {
        Button {
            if reduceMotion {
                model.togglePause()
            } else {
                withAnimation(.snappy(duration: 0.22)) {
                    model.togglePause()
                }
            }
        } label: {
            Label(model.isPaused ? "Resume" : "Pause", systemImage: model.isPaused ? "play.fill" : "pause.fill")
                .labelStyle(.titleAndIcon)
                .font(.callout.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .lensGlassCapsule(interactive: true)
        .glassEffectID("capture-state", in: glassNamespace)
        .help(model.isPaused ? "Resume snapshot capture (⌘.)" : "Pause snapshot capture (⌘.)")
        .accessibilityLabel(model.isPaused ? "Resume capture" : "Pause capture")
        .accessibilityValue(model.isPaused ? "Paused" : "Live")
    }

    private var filterControl: some View {
        @Bindable var model = model

        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField(model.filterPlaceholder, text: $model.filterText)
                .textFieldStyle(.plain)
                .font(.callout)
                .focused($filterFocused)
                .frame(width: 186)
                .onExitCommand {
                    filterFocused = false
                }
                .accessibilityLabel("Filter rows")

            if !model.filterText.isEmpty {
                Button {
                    model.filterText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear filter")
            }

            Divider()
                .frame(height: 16)

            Menu {
                ForEach(model.availableFilterScopes) { scope in
                    Button {
                        model.filterScope = scope
                    } label: {
                        if model.filterScope == scope {
                            Label(scope.rawValue, systemImage: "checkmark")
                        } else {
                            Text(scope.rawValue)
                        }
                    }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Filter scope: \(model.filterScope.rawValue)")
            .accessibilityLabel("Filter scope, \(model.filterScope.rawValue)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .lensGlassCapsule()
        .glassEffectID("filter-pill", in: glassNamespace)
    }

    private var clearControl: some View {
        Button {
            model.clearEvents()
        } label: {
            Image(systemName: "trash")
                .font(.callout.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .lensGlassCapsule(interactive: true)
        .glassEffectID("clear-events", in: glassNamespace)
        .disabled(model.events.isEmpty)
        .opacity(model.events.isEmpty ? 0.45 : 1)
        .help("Clear the kernel event stream (⌘K)")
        .accessibilityLabel("Clear kernel event stream")
    }
}

struct StatusBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Circle()
                    .fill(model.isPaused ? Color.orange : Color.green)
                    .frame(width: 6, height: 6)
                Text(model.statusLine)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            if let restriction = model.socketRestrictionText {
                Label(restriction, systemImage: "lock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(restriction)
            } else if !model.socketStatsLine.isEmpty {
                Text(model.socketStatsLine)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 26)
        .background {
            BackgroundExtensionView {
                Color(nsColor: .controlBackgroundColor)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(Color(nsColor: .separatorColor))
                            .frame(height: 1)
                    }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(model.statusLine)
        .accessibilityValue(model.socketStatsLine)
    }
}

struct IssueBanner: View {
    @Environment(AppModel.self) private var model
    let issues: [CaptureIssue]

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                ForEach(issues.prefix(2)) { issue in
                    Text("\(issue.source.rawValue): \(issue.message)")
                        .font(.caption)
                        .lineLimit(2)
                }
                if issues.count > 2 {
                    Text("\(issues.count - 2) more capture issues")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 8)

            Button {
                model.copyToPasteboard(issues.map { "\($0.source.rawValue): \($0.message)" }.joined(separator: "\n"))
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .help("Copy capture diagnostics")
            .accessibilityLabel("Copy capture diagnostics")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: 1)
        }
    }
}
