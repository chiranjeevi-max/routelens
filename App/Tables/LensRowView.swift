import AppKit

@MainActor
final class LensRowView: NSTableRowView {
    var isContextFocused = false {
        didSet {
            guard isContextFocused != oldValue else { return }
            needsDisplay = true
        }
    }

    func applyEmphasis(isWindowKey: Bool, tableIsFirstResponder: Bool) {
        isEmphasized = isWindowKey && tableIsFirstResponder
        for column in 0..<numberOfColumns {
            guard let cell = view(atColumn: column) as? LensCellView else { continue }
            cell.backgroundStyle = interiorBackgroundStyle
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isContextFocused else { return }
        let ringRect = bounds.insetBy(dx: 1.5, dy: 1.5)
        guard ringRect.width > 0, ringRect.height > 0 else { return }
        let path = NSBezierPath(roundedRect: ringRect, xRadius: 5, yRadius: 5)
        path.lineWidth = 2
        NSColor.keyboardFocusIndicatorColor.setStroke()
        path.stroke()
    }
}
