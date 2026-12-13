import AppKit
import RouteLensCore
import RouteLensPresentation
import SwiftUI

struct EventInspector: View {
    let event: RouteEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                StatusBadge(text: event.kind.rawValue, tone: EventSurface.kindTone(event.kind))
                Text(Format.timestamp(event.timestamp))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
            }

            InspectorSection("Message") {
                DetailGrid(items: [
                    .init("Raw Type", "\(event.rawType)", mono: true),
                    .init("Interface", event.interfaceText, mono: false),
                    .init("Destination", event.destinationText, mono: true),
                    .init("Gateway", event.gateway?.description ?? "—", mono: true),
                    .init("Length", "\(event.messageLength) bytes", mono: true),
                    .init("Monotonic", "\(event.monotonicNanos) ns", mono: true)
                ])
            }

            InspectorSection("Flags") {
                FlagChips(names: event.eventFlags.decodedNames, rawValue: event.eventFlags.rawValue)
            }

            InspectorSection("Raw Struct") {
                HexDumpView(bytes: event.rawMessage)
            }

            InspectorCopyActions()
        }
    }
}

struct HexDumpView: View {
    let bytes: [UInt8]
    @State private var text: String

    init(bytes: [UInt8]) {
        self.bytes = bytes
        _text = State(initialValue: Self.format(bytes))
    }

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            Text(text)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .padding(8)
        }
        .frame(maxHeight: 220)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor))
        }
        .accessibilityLabel("Raw message, \(bytes.count) bytes")
        .onChange(of: bytes) { _, newBytes in
            text = Self.format(newBytes)
        }
    }

    private static func format(_ bytes: [UInt8]) -> String {
        guard !bytes.isEmpty else { return "No bytes retained" }
        var lines: [String] = []
        lines.reserveCapacity((bytes.count + 15) / 16)
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + 16, bytes.count)
            var hex = ""
            var ascii = ""
            for index in offset..<end {
                hex += String(format: "%02x ", bytes[index])
                let scalar = bytes[index]
                ascii.append(scalar >= 32 && scalar < 127 ? Character(UnicodeScalar(scalar)) : ".")
            }
            let padding = String(repeating: "   ", count: 16 - (end - offset))
            lines.append(String(format: "%04x  ", offset) + hex + padding + " " + ascii)
            offset = end
        }
        return lines.joined(separator: "\n")
    }
}
