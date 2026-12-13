import AppKit

@MainActor
final class LensTableDataSource<Row: Identifiable & Hashable>: NSTableViewDiffableDataSource<Int, Row.ID>
where Row.ID: Hashable {
    var sortDescriptorsDidChange: (([NSSortDescriptor]) -> Void)?

    @objc func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        sortDescriptorsDidChange?(tableView.sortDescriptors)
    }
}

@MainActor
final class LensTableView: NSTableView, NSMenuDelegate {
    var onSpace: (() -> Void)?
    var contextMenuProvider: ((Int) -> NSMenu?)?
    var onContextMenuClose: (() -> Void)?

    private var selectionBeforeContextMenu: IndexSet?
    private weak var contextFocusedRowView: LensRowView?

    private let windowNotificationNames: [Notification.Name] = [
        NSWindow.didBecomeKeyNotification,
        NSWindow.didResignKeyNotification,
        NSWindow.didBecomeMainNotification,
        NSWindow.didResignMainNotification
    ]

    // MARK: - Input

    override func keyDown(with event: NSEvent) {
        guard !event.isARepeat else {
            super.keyDown(with: event)
            return
        }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers.isEmpty, event.charactersIgnoringModifiers == " ", currentEditor() == nil {
            onSpace?()
            return
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }

    // MARK: - Context menu

    override func rightMouseDown(with event: NSEvent) {
        // AppKit may move the selection to the right-clicked row while opening
        // the menu. Save it here so menuWillOpen can restore the user's actual
        // selection; the clicked row is tracked separately by setContextFocus.
        selectionBeforeContextMenu = selectedRowIndexes
        super.rightMouseDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        guard row >= 0, let menu = contextMenuProvider?(row), !menu.items.isEmpty else {
            selectionBeforeContextMenu = nil
            setContextFocus(row: -1)
            onContextMenuClose?()
            return nil
        }
        menu.delegate = self
        setContextFocus(row: row)
        return menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard let saved = selectionBeforeContextMenu else { return }
        if selectedRowIndexes != saved {
            selectRowIndexes(saved, byExtendingSelection: false)
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        selectionBeforeContextMenu = nil
        setContextFocus(row: -1)
        onContextMenuClose?()
    }

    func setContextFocus(row: Int) {
        contextFocusedRowView?.isContextFocused = false
        contextFocusedRowView = nil
        guard row >= 0, let target = rowView(atRow: row, makeIfNecessary: false) as? LensRowView else { return }
        target.isContextFocused = true
        contextFocusedRowView = target
    }

    // MARK: - Emphasis and dimming

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { refreshRowAppearance(firstResponderOverride: true) }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { refreshRowAppearance(firstResponderOverride: false) }
        return resigned
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for name in windowNotificationNames {
            NotificationCenter.default.removeObserver(self, name: name, object: nil)
        }
        guard let window else { return }
        for name in windowNotificationNames {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(windowStateDidChange(_:)),
                name: name,
                object: window
            )
        }
        refreshRowAppearance()
    }

    @objc private func windowStateDidChange(_ notification: Notification) {
        refreshRowAppearance()
    }

    func refreshRowAppearance(firstResponderOverride: Bool? = nil) {
        let isWindowKey = window?.isKeyWindow ?? true
        let isFirstResponder = firstResponderOverride ?? (window?.firstResponder === self)
        let visible = rows(in: visibleRect)
        guard visible.length > 0 else { return }
        for row in visible.location..<(visible.location + visible.length) {
            guard let rowView = rowView(atRow: row, makeIfNecessary: false) as? LensRowView else { continue }
            rowView.applyEmphasis(isWindowKey: isWindowKey, tableIsFirstResponder: isFirstResponder)
        }
    }

    func invalidate() {
        onSpace = nil
        contextMenuProvider = nil
        onContextMenuClose = nil
        selectionBeforeContextMenu = nil
        NotificationCenter.default.removeObserver(self)
    }
}
