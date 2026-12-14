import AppKit
import RouteLensCore
import RouteLensPresentation
import SwiftUI

struct SocketInspectorView: View {
    let socket: SocketEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                StatusBadge(text: socket.stateText, tone: SocketSurface.stateTone(socket.state))
                Text(socket.transport.name)
                    .font(.callout.monospaced())
                Spacer()
                Text("fd \(socket.fileDescriptor)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            InspectorSection("Process") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(socket.process.displayName)
                            .font(.callout)
                            .textSelection(.enabled)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        if let url = SocketSurface().revealURL(for: .revealProcess, row: socket) {
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            } label: {
                                Image(systemName: "folder")
                            }
                            .buttonStyle(.borderless)
                            .help("Reveal the process in Finder")
                            .accessibilityLabel("Reveal process in Finder")
                        }
                    }
                    Text("PID \(String(socket.process.pid))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            InspectorSection("Endpoints") {
                DetailGrid(items: [
                    .init("Family", socket.addressFamily.name, mono: false),
                    .init("Local", socket.local.description, mono: true),
                    .init("Remote", socket.remoteText, mono: true),
                    .init("RX Buffer", Format.bytes(UInt64(socket.receiveBufferBytes)), mono: true),
                    .init("TX Buffer", Format.bytes(UInt64(socket.sendBufferBytes)), mono: true)
                ])
            }

            InspectorCopyActions()
        }
    }
}
