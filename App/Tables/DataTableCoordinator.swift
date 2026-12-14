import AppKit
import OSLog
import RouteLensPresentation

private let tableLogger = Logger(subsystem: "dev.routelens.RouteLens", category: "DataTable")

@MainActor
final class DataTableCoordinator<Row: Identifiable & Hashable>: NSObject, @MainActor NSTableViewDelegate
where Row.ID: Hashable {
    private enum ContextActionGroup: Equatable {
        case clipboard
        case reveal
        case filter

        init(_ action: TableContextAction) {
            switch action {
            case .copyTSV, .copyCIDR, .copyJSON:
                self = .clipboard
            case .revealProcess:
                self = .reveal
            case .filterInterface, .filterProcess:
                self = .filter
            }
        }
    }

    // AppKit can close the menu before it dispatches the chosen item.
    private struct ContextMenuTarget {
        let rowID: Row.ID
        let action: TableContextAction
    }

    private struct ScrollAnchor {
        let rowID: Row.ID
        let rowIndex: Int
        let offset: CGFloat
    }

    var parent: DataTable<Row>

    private let tableView: LensTableView
    private let cellIdentifier = NSUserInterfaceItemIdentifier("LensCell")
    private let rowIdentifier = NSUserInterfaceItemIdentifier("LensRow")

    private var dataSource: LensTableDataSource<Row>!
    private var columnIDs: [String] = []
    private var columnsByID: [String: Column<Row>] = [:]
    private var rowIDs: [Row.ID] = []
    private var rowsByID: [Row.ID: Row] = [:]
    private var lastKnownSelectionID: Row.ID?
    private var isSyncingSortDescriptors = false
    private var isRestoringSelection = false
    private var isApplyingSnapshot = false

    init(_ parent: DataTable<Row>) {
        self.parent = parent
        self.tableView = LensTableView(frame: .zero)
        super.init()
    }

    // MARK: - Construction

    func makeScrollView() -> NSScrollView {
        let scrollView = NSScrollView(frame: .zero)
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .controlBackgroundColor
        scrollView.documentView = tableView

        tableView.style = .fullWidth
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.rowHeight = 24
        tableView.intercellSpacing = NSSize(width: 8, height: 2)
        tableView.allowsMultipleSelection = false
        tableView.allowsEmptySelection = true
        tableView.allowsColumnSelection = false
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.selectionHighlightStyle = .regular
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(handleDoubleClick(_:))

        tableView.onSpace = { [weak self] in
            self?.parent.onSpace()
        }
        tableView.contextMenuProvider = { [weak self] row in
            self?.makeContextMenu(row: row)
        }

        let dataSource = LensTableDataSource<Row>(tableView: tableView) { [weak self] tableView, tableColumn, _, identifier in
            guard let self else { return NSTableCellView(frame: .zero) }
            return self.makeCellView(tableView: tableView, tableColumn: tableColumn, identifier: identifier)
        }
        dataSource.sortDescriptorsDidChange = { [weak self] descriptors in
            self?.handleSortDescriptorsChange(descriptors)
        }
        self.dataSource = dataSource
        tableView.dataSource = dataSource

        return scrollView
    }

    func dismantle() {
        tableView.delegate = nil
        tableView.dataSource = nil
        tableView.invalidate()
    }

    // MARK: - Updates

    func update(_ parent: DataTable<Row>) {
        self.parent = parent
        updateColumns(parent.columns)
        updateChrome()
        updateRows(parent.rows)
        refreshTimeSensitiveCells()
        syncSortDescriptors()
        syncSelection(scrollIfNeeded: true)
        tableView.refreshRowAppearance()
    }

    private func refreshTimeSensitiveCells() {
        let columnIndexes = tableView.tableColumns.enumerated().compactMap { index, column in
            column.identifier.rawValue == "expires" ? index : nil
        }
        guard !columnIndexes.isEmpty else { return }

        let visible = tableView.rows(in: tableView.visibleRect)
        guard visible.location >= 0, visible.length > 0 else { return }
        // Expiry is relative to the wall clock, not the row payload. Reload the
        // visible time-sensitive cells even when the snapshot values are equal.
        tableView.reloadData(
            forRowIndexes: IndexSet(integersIn: visible.location..<(visible.location + visible.length)),
            columnIndexes: IndexSet(columnIndexes)
        )
    }

    private func updateChrome() {
        tableView.setAccessibilityLabel(parent.accessibilityLabel)
        if let autosaveName = parent.autosaveName {
            // Enable persistence before assigning the name so AppKit restores
            // the saved state for this autosave key.
            tableView.autosaveTableColumns = true
            if tableView.autosaveName != autosaveName {
                isSyncingSortDescriptors = true
                tableView.autosaveName = autosaveName
                isSyncingSortDescriptors = false
            }
        } else {
            if tableView.autosaveName != nil {
                tableView.autosaveName = nil
            }
            tableView.autosaveTableColumns = false
        }
    }

    private func updateColumns(_ specs: [Column<Row>]) {
        var seen = Set<String>()
        let uniqueSpecs = specs.filter { seen.insert($0.id).inserted }
        if uniqueSpecs.count != specs.count {
            tableLogger.warning(
                "Dropped \(specs.count - uniqueSpecs.count, privacy: .public) duplicate column identifiers for \(String(describing: Row.self), privacy: .public)"
            )
        }
        columnsByID = Dictionary(uniqueKeysWithValues: uniqueSpecs.map { ($0.id, $0) })
        let ids = uniqueSpecs.map(\.id)
        guard ids != columnIDs else { return }

        var savedWidths: [String: CGFloat] = [:]
        var savedVisibility: [String: Bool] = [:]
        for column in tableView.tableColumns {
            savedWidths[column.identifier.rawValue] = column.width
            savedVisibility[column.identifier.rawValue] = column.isHidden
        }

        isSyncingSortDescriptors = true
        for column in tableView.tableColumns {
            tableView.removeTableColumn(column)
        }
        for spec in uniqueSpecs {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(spec.id))
            column.title = spec.title
            column.minWidth = spec.minWidth
            column.width = savedWidths[spec.id] ?? spec.width
            column.isHidden = savedVisibility[spec.id] ?? false
            column.sortDescriptorPrototype = NSSortDescriptor(key: spec.id, ascending: true)
            tableView.addTableColumn(column)
        }
        isSyncingSortDescriptors = false
        columnIDs = ids

        reloadAllItems()
    }

    private func reloadAllItems() {
        let snapshot = dataSource.snapshot()
        let items = snapshot.itemIdentifiers
        guard !items.isEmpty else { return }
        var updated = snapshot
        updated.reloadItems(items)
        isApplyingSnapshot = true
        dataSource.apply(updated, animatingDifferences: false) { [weak self] in
            self?.isApplyingSnapshot = false
        }
    }

    private func updateRows(_ incomingRows: [Row]) {
        // Diffable identifiers must be unique. Drop exact identifier repeats
        // before they reach the snapshot or the row dictionaries.
        var seen = Set<Row.ID>()
        let rows = incomingRows.filter { seen.insert($0.id).inserted }
        if rows.count != incomingRows.count {
            tableLogger.warning(
                "Dropped \(incomingRows.count - rows.count, privacy: .public) duplicate row identifiers for \(String(describing: Row.self), privacy: .public)"
            )
        }
        let newIDs = rows.map(\.id)
        let idsChanged = newIDs != rowIDs
        var changedIndexes = IndexSet()
        if !idsChanged {
            // Deliberately compare against the previous payloads before
            // overwriting rowsByID; moving the assignment earlier makes every
            // row look changed and disables the selective reload below.
            for (index, row) in rows.enumerated() where rowsByID[row.id] != row {
                changedIndexes.insert(index)
            }
            guard !changedIndexes.isEmpty else { return }
        }

        let anchor = idsChanged ? captureScrollAnchor() : nil

        rowsByID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        rowIDs = newIDs

        if idsChanged {
            isApplyingSnapshot = true
            var snapshot = NSDiffableDataSourceSnapshot<Int, Row.ID>()
            snapshot.appendSections([0])
            snapshot.appendItems(newIDs, toSection: 0)
            dataSource.apply(snapshot, animatingDifferences: false) { [weak self] in
                self?.finishSnapshotApply(anchor: anchor)
            }
        } else {
            // A diffable reloadItems apply rebuilds every visible row, so
            // a single changed value would redraw the whole table. Refresh
            // only the rows whose values changed; the row views stay.
            tableView.reloadData(
                forRowIndexes: changedIndexes,
                columnIndexes: IndexSet(integersIn: 0..<tableView.numberOfColumns)
            )
        }
    }

    private func finishSnapshotApply(anchor: ScrollAnchor?) {
        isApplyingSnapshot = false
        restoreScrollAnchor(anchor)
        syncSelection(scrollIfNeeded: false)
    }

    // MARK: - Scroll preservation

    private func captureScrollAnchor() -> ScrollAnchor? {
        guard let scrollView = tableView.enclosingScrollView else { return nil }
        let visible = scrollView.contentView.bounds
        let range = tableView.rows(in: visible)
        guard range.length > 0, range.location >= 0, range.location < rowIDs.count else { return nil }
        let rowID = rowIDs[range.location]
        let rowRect = tableView.rect(ofRow: range.location)
        return ScrollAnchor(rowID: rowID, rowIndex: range.location, offset: visible.minY - rowRect.minY)
    }

    private func restoreScrollAnchor(_ anchor: ScrollAnchor?) {
        guard let anchor, let scrollView = tableView.enclosingScrollView else { return }
        let row: Int
        if let found = dataSource.row(forItemIdentifier: anchor.rowID) {
            row = found
        } else if !rowIDs.isEmpty {
            // The old identifier disappears when a route's flags change.
            // Falling back to its old index is approximate: after a re-sort it
            // can point at a different row. Prefer a real identifier match.
            row = min(max(anchor.rowIndex, 0), rowIDs.count - 1)
        } else {
            return
        }
        let rowRect = tableView.rect(ofRow: row)
        let viewportHeight = scrollView.contentView.bounds.height
        let headerHeight = tableView.headerView?.bounds.height ?? 0
        let minimumY = -headerHeight
        let maxY = max(minimumY, tableView.bounds.height - viewportHeight)
        let y = min(max(minimumY, rowRect.minY + anchor.offset), maxY)
        scrollView.contentView.scroll(to: NSPoint(x: scrollView.contentView.bounds.minX, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    // MARK: - Selection

    private func syncSelection(scrollIfNeeded: Bool) {
        let desired = parent.selection.wrappedValue
        let currentRow = tableView.selectedRow
        let currentID = currentRow >= 0 ? dataSource.itemIdentifier(forRow: currentRow) : nil
        guard desired != currentID else {
            lastKnownSelectionID = desired
            return
        }

        let isExternalChange = desired != lastKnownSelectionID
        isRestoringSelection = true
        if let desired, let row = dataSource.row(forItemIdentifier: desired) {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            if scrollIfNeeded, isExternalChange, !isRowVisible(row) {
                tableView.scrollRowToVisible(row)
            }
            lastKnownSelectionID = desired
        } else {
            tableView.deselectAll(nil)
            lastKnownSelectionID = nil
        }
        isRestoringSelection = false
    }

    private func isRowVisible(_ row: Int) -> Bool {
        let headerHeight = tableView.headerView?.bounds.height ?? 0
        let visible = tableView.visibleRect
        let rowRect = tableView.rect(ofRow: row)
        let safeTop = visible.minY + headerHeight
        return rowRect.minY >= safeTop && rowRect.maxY <= visible.maxY
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isRestoringSelection, !isApplyingSnapshot else { return }
        let row = tableView.selectedRow
        if row >= 0 {
            guard let identifier = dataSource.itemIdentifier(forRow: row) else { return }
            lastKnownSelectionID = identifier
            if parent.selection.wrappedValue != identifier {
                parent.selection.wrappedValue = identifier
            }
        } else {
            lastKnownSelectionID = nil
            if parent.selection.wrappedValue != nil {
                parent.selection.wrappedValue = nil
            }
        }
        tableView.refreshRowAppearance()
    }

    // MARK: - Sorting

    private func syncSortDescriptors() {
        let desired = parent.sort.wrappedValue
        let current: TableSort? = tableView.sortDescriptors.first.flatMap { descriptor in
            guard let key = descriptor.key else { return nil }
            return TableSort(columnID: key, ascending: descriptor.ascending)
        }
        guard desired != current else { return }

        isSyncingSortDescriptors = true
        if let desired, columnsByID[desired.columnID] != nil {
            tableView.sortDescriptors = [NSSortDescriptor(key: desired.columnID, ascending: desired.ascending)]
        } else {
            tableView.sortDescriptors = []
        }
        isSyncingSortDescriptors = false
    }

    private func handleSortDescriptorsChange(_ descriptors: [NSSortDescriptor]) {
        guard !isSyncingSortDescriptors else { return }
        guard let descriptor = descriptors.first, let key = descriptor.key else { return }
        if descriptors.count > 1 {
            // The model sorts by one key; collapse shift-click additions so the
            // header never advertises an ordering the rows do not use.
            isSyncingSortDescriptors = true
            tableView.sortDescriptors = [descriptor]
            isSyncingSortDescriptors = false
        }
        let value = TableSort(columnID: key, ascending: descriptor.ascending)
        guard parent.sort.wrappedValue != value else { return }
        parent.sort.wrappedValue = value
    }

    // MARK: - Table delegate

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = tableView.makeView(withIdentifier: rowIdentifier, owner: nil) as? LensRowView
            ?? LensRowView(frame: .zero)
        rowView.identifier = rowIdentifier
        applyEmphasis(to: rowView)
        return rowView
    }

    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        guard let rowView = rowView as? LensRowView else { return }
        applyEmphasis(to: rowView)
    }

    func tableView(_ tableView: NSTableView, userCanChangeVisibilityOf column: NSTableColumn) -> Bool {
        true
    }

    private func applyEmphasis(to rowView: LensRowView) {
        rowView.applyEmphasis(
            isWindowKey: tableView.window?.isKeyWindow ?? true,
            tableIsFirstResponder: tableView.window?.firstResponder === tableView
        )
    }

    // MARK: - Cells

    private func makeCellView(tableView: NSTableView, tableColumn: NSTableColumn, identifier: Row.ID) -> NSView {
        let cell: LensCellView
        if let reused = tableView.makeView(withIdentifier: cellIdentifier, owner: nil) as? LensCellView {
            cell = reused
        } else {
            cell = LensCellView(frame: .zero)
            cell.identifier = cellIdentifier
        }
        guard let spec = columnsByID[tableColumn.identifier.rawValue],
              let row = rowsByID[identifier] else {
            cell.reset()
            return cell
        }
        cell.configure(
            spec.cell(row),
            alignment: spec.alignment.textAlignment,
            columnTitle: spec.title
        )
        return cell
    }

    // MARK: - Activation and context menu

    @objc private func handleDoubleClick(_ sender: Any?) {
        let row = tableView.clickedRow
        guard row >= 0, row < rowIDs.count else { return }
        parent.onActivate(rowIDs[row])
    }

    private func makeContextMenu(row: Int) -> NSMenu? {
        guard row >= 0, row < rowIDs.count else { return nil }
        let identifier = rowIDs[row]
        guard let target = rowsByID[identifier] else { return nil }
        let actions = parent.contextActions(target)
        guard !actions.isEmpty else { return nil }

        let menu = NSMenu()
        var previousGroup: ContextActionGroup?
        for action in actions {
            let group = ContextActionGroup(action)
            if previousGroup != nil, previousGroup != group {
                menu.addItem(.separator())
            }
            let item = NSMenuItem(
                title: action.title,
                action: #selector(handleContextAction(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = ContextMenuTarget(rowID: identifier, action: action)
            item.image = NSImage(systemSymbolName: action.symbolName, accessibilityDescription: nil)
            menu.addItem(item)
            previousGroup = group
        }
        return menu
    }

    @objc private func handleContextAction(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? ContextMenuTarget,
              let row = rowsByID[target.rowID] else { return }
        parent.onContextAction(row, target.action)
    }
}
