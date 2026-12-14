import AppKit
import SwiftUI

struct RouteLensCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Refresh Now") {
                model.refreshNow()
            }
            .keyboardShortcut("r", modifiers: .command)
        }

        CommandMenu("Capture") {
            Button(model.isPaused ? "Resume Capture" : "Pause Capture") {
                model.togglePause()
            }
            .keyboardShortcut(".", modifiers: .command)

            Button("Clear Event Stream") {
                model.clearEvents()
            }
            .keyboardShortcut("k", modifiers: .command)
            .disabled(model.events.isEmpty)

            Divider()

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
        }

        CommandGroup(after: .sidebar) {
            Button("Toggle Inspector") {
                model.toggleInspector()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])

            Divider()

            Button("Focus Filter") {
                model.focusFilter()
            }
            .keyboardShortcut("f", modifiers: .command)
        }

        CommandGroup(replacing: .pasteboard) {
            let actions = model.copyActions
            let editing = model.isEditingText

            Button("Cut") {
                NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
            }
            .keyboardShortcut("x", modifiers: .command)

            Button("Copy Summary") {
                model.copyFromCommand(.copyTSV)
            }
            .keyboardShortcut("c", modifiers: .command)
            .disabled(!editing && !actions.contains(.copyTSV))

            Button("Paste") {
                NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
            }
            .keyboardShortcut("v", modifiers: .command)

            Button("Select All") {
                NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
            }
            .keyboardShortcut("a", modifiers: .command)

            Divider()

            Button("Copy as CIDR") {
                model.copyFromCommand(.copyCIDR)
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(!actions.contains(.copyCIDR))

            Button("Copy as JSON") {
                model.copyFromCommand(.copyJSON)
            }
            .keyboardShortcut("c", modifiers: [.command, .option])
            .disabled(!editing && !actions.contains(.copyJSON))
        }
    }
}
