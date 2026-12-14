import AppKit
import RouteLensPresentation
import SwiftUI

struct InspectorSection<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

struct DetailItem: Identifiable {
    let label: String
    let value: String
    let mono: Bool

    var id: String { label }

    init(_ label: String, _ value: String, mono: Bool) {
        self.label = label
        self.value = value
        self.mono = mono
    }
}

struct DetailGrid: View {
    let items: [DetailItem]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                GridRow(alignment: .firstTextBaseline) {
                    Text(item.label)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)
                    Text(item.value)
                        .font(item.mono ? .callout.monospaced() : .callout)
                        .textSelection(.enabled)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct StatusBadge: View {
    let text: String
    let tone: BadgeTone

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tone.swiftUIColor.opacity(0.12), in: Capsule())
            .overlay(Capsule().strokeBorder(tone.swiftUIColor.opacity(0.22)))
    }
}

struct FlagChips: View {
    let names: [String]
    let rawValue: UInt32

    private var displayed: [String] {
        names.isEmpty ? ["0x\(String(rawValue, radix: 16))"] : names
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 66), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(displayed, id: \.self) { name in
                Text(name)
                    .font(.caption2.weight(.medium).monospaced())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(nsColor: .quaternaryLabelColor).opacity(0.55), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor)))
            }
        }
    }
}

struct InspectorCopyActions: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let actions = model.copyActions
        HStack(spacing: 8) {
            if actions.contains(.copyTSV) {
                Button("Copy Summary") { model.copy(.copyTSV) }
                    .accessibilityLabel("Copy summary as TSV")
            }
            if actions.contains(.copyCIDR) {
                Button("Copy CIDR") { model.copy(.copyCIDR) }
                    .accessibilityLabel("Copy as CIDR")
            }
            if actions.contains(.copyJSON) {
                Button("Copy JSON") { model.copy(.copyJSON) }
                    .accessibilityLabel("Copy as JSON")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}
