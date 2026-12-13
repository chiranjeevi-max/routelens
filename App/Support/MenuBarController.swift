import AppKit
import Observation
import RouteLensPresentation
import SwiftUI

@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private weak var model: AppModel?

    init(model: AppModel) {
        self.model = model
        self.statusItem = NSStatusBar.system.statusItem(withLength: 92)
        super.init()

        popover.contentSize = NSSize(width: 320, height: 340)
        popover.behavior = .transient
        popover.delegate = self

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        }
        update()
        observeModel()
    }

    private func update() {
        guard let model, let button = statusItem.button else { return }
        button.title = "↓\(Format.compactRate(model.snapshot.activeInterface?.rates.receiveBytesPerSecond ?? 0)) ↑\(Format.compactRate(model.snapshot.activeInterface?.rates.transmitBytesPerSecond ?? 0))"
        if model.snapshot.activeInterface == nil {
            button.title = "offline"
        }
        let symbol: String
        switch model.defaultRouteHealth {
        case .healthy: symbol = "point.3.connected.trianglepath.dotted"
        case .noGateway, .unknownInterface: symbol = "exclamationmark.triangle"
        case .missing, .down: symbol = "exclamationmark.triangle.fill"
        }
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Default route \(model.defaultRouteHealth.rawValue)")
        button.image?.isTemplate = true
        button.toolTip = "RouteLens — \(model.menuBarRates) · \(model.defaultRouteHealth.rawValue)"
        button.setAccessibilityLabel("RouteLens, \(model.menuBarRates), default route \(model.defaultRouteHealth.rawValue)")
    }

    private func observeModel() {
        guard let model else { return }
        // withObservationTracking is one-shot. onChange may run on the mutating
        // thread, so hop to the main actor, refresh the AppKit item, and re-arm.
        withObservationTracking {
            _ = model.snapshot
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.update()
                self?.observeModel()
            }
        }
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            if popover.contentViewController == nil, let model {
                popover.contentViewController = NSHostingController(rootView: MenuBarStatusView(model: model))
            }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
    }
}
