import CoreGraphics
import Foundation
import RouteLensCore

/// A field group that a surface can search.
public enum FilterScope: String, CaseIterable, Identifiable, Sendable {
    case all = "All Fields"
    case address = "Address"
    case interface = "Interface"
    case process = "Process"

    public var id: String {
        switch self {
        case .all: "all"
        case .address: "address"
        case .interface: "interface"
        case .process: "process"
        }
    }
}

/// The searchable text for one row, grouped by filter scope.
public struct FilterFields: Sendable {
    private let additional: [String]
    public let address: [String]
    public let interface: [String]
    public let process: [String]

    public var all: [String] {
        var fields: [String] = []
        fields.reserveCapacity(additional.count + address.count + interface.count + process.count)
        fields.append(contentsOf: additional)
        fields.append(contentsOf: address)
        fields.append(contentsOf: interface)
        fields.append(contentsOf: process)
        return fields
    }

    /// All Fields includes every scoped value. Supply only additional terms in `all`.
    public init(
        all: [String] = [],
        address: [String] = [],
        interface: [String] = [],
        process: [String] = []
    ) {
        additional = all
        self.address = address
        self.interface = interface
        self.process = process
    }

    static func interfaceValues(name: String?, index: UInt16) -> [String] {
        if let name, !name.isEmpty { return [name] }
        return index == 0 ? [] : ["#\(index)"]
    }

    public func values(for scope: FilterScope) -> [String] {
        switch scope {
        case .all: all
        case .address: address
        case .interface: interface
        case .process: process
        }
    }

    /// The scoped values joined by a NUL, a control character that is
    /// always its own grapheme cluster, so a joined search cannot match
    /// across a field boundary.
    func searchableText(for scope: FilterScope) -> String {
        values(for: scope).joined(separator: Self.separator)
    }

    static let separator = "\u{0}"
}

/// A trimmed filter query and the scope it applies to.
///
/// The scope is normalized against the surface in `preparedRows`; callers may
/// pass a surface-agnostic scope without accidentally filtering every row out.
public struct SurfaceQuery: Equatable, Sendable {
    public let scope: FilterScope
    public let text: String
    let hasSeparator: Bool

    public init(text: String, scope: FilterScope) {
        self.scope = scope
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        hasSeparator = self.text.contains(FilterFields.separator)
    }

    public var isActive: Bool { !text.isEmpty }

    public func matches(_ fields: FilterFields) -> Bool {
        guard isActive else { return true }
        if hasSeparator {
            return fields.values(for: scope).contains { $0.localizedCaseInsensitiveContains(text) }
        }
        return fields.searchableText(for: scope).localizedCaseInsensitiveContains(text)
    }
}

/// A table column: identity, presentation, and the ordering it applies.
public struct Column<Row: Identifiable> where Row.ID: Hashable {
    public let id: String
    public let title: String
    public let width: CGFloat
    public let minWidth: CGFloat
    public let alignment: ColumnAlignment
    public let cell: (Row) -> TableCell
    let sortRows: ([Row], _ ascending: Bool) -> [Row]

    init(
        id: String,
        title: String,
        width: CGFloat,
        minWidth: CGFloat = 48,
        alignment: ColumnAlignment = .leading,
        sortRows: @escaping ([Row], _ ascending: Bool) -> [Row],
        cell: @escaping (Row) -> TableCell
    ) {
        self.id = id
        self.title = title
        self.width = width
        self.minWidth = minWidth
        self.alignment = alignment
        self.sortRows = sortRows
        self.cell = cell
    }
}

/// Precomputes one key per row so the key closure runs once, then orders
/// indices by key with `tieBreak` as the secondary ordering. A final input-index
/// comparison guarantees determinism for rows that remain equal. `Array.sorted`
/// makes no stability guarantee, so this fallback is required, not optional.
func sortedByKey<Row, Key>(
    _ rows: [Row],
    ascending: Bool,
    key: (Row) -> Key,
    compareKeys: (Key, Key) -> ComparisonResult,
    tieBreak: (Row, Row) -> ComparisonResult
) -> [Row] {
    let keys = rows.map(key)
    let indices = rows.indices.sorted { lhs, rhs in
        var result = compareKeys(keys[lhs], keys[rhs])
        if result == .orderedSame {
            result = tieBreak(rows[lhs], rows[rhs])
        }
        guard result != .orderedSame else { return lhs < rhs }
        return ascending ? result == .orderedAscending : result == .orderedDescending
    }
    return indices.map { rows[$0] }
}

/// Copy shown when a surface has no rows.
public struct SurfaceEmptyState: Sendable {
    public let symbol: String
    public let title: String
    public let message: String

    public init(symbol: String, title: String, message: String) {
        self.symbol = symbol
        self.title = title
        self.message = message
    }
}

/// Builds columns that share one secondary ordering. It runs only when two
/// keys compare equal, and it is not guaranteed unique: routes can repeat
/// destination, interface, gateway, and flags across kernel rows.
struct ColumnBuilder<Row> {
    let tieBreak: (Row, Row) -> ComparisonResult

    init(tieBreak: @escaping (Row, Row) -> ComparisonResult) {
        self.tieBreak = tieBreak
    }

    func column<K: Comparable>(
        id: String,
        title: String,
        width: CGFloat,
        minWidth: CGFloat = 48,
        alignment: ColumnAlignment = .leading,
        key: @escaping (Row) -> K,
        cell: @escaping (Row) -> TableCell
    ) -> Column<Row> {
        Column(
            id: id, title: title, width: width, minWidth: minWidth, alignment: alignment,
            sortRows: { rows, ascending in
                sortedByKey(rows, ascending: ascending, key: key, compareKeys: order, tieBreak: tieBreak)
            },
            cell: cell
        )
    }

    func column<K: Comparable>(
        id: String,
        title: String,
        width: CGFloat,
        minWidth: CGFloat = 48,
        alignment: ColumnAlignment = .leading,
        key: @escaping (Row) -> K?,
        cell: @escaping (Row) -> TableCell
    ) -> Column<Row> {
        Column(
            id: id, title: title, width: width, minWidth: minWidth, alignment: alignment,
            sortRows: { rows, ascending in
                sortedByKey(rows, ascending: ascending, key: key, compareKeys: orderOptional, tieBreak: tieBreak)
            },
            cell: cell
        )
    }
}

public enum RowAction: Equatable, Sendable {
    case copy(String)
    case filter(SurfaceQuery)
    case reveal(URL)
}

/// The schema for one inspected surface: row source, columns, filtering, and
/// the copy/export projections shown in the inspector.
///
/// This protocol is intentionally closed to the built-in surfaces: `Column`'s
/// initializer is internal, so external conformances are not supported.
public protocol SurfaceDefinition {
    associatedtype Row: Identifiable & Hashable where Row.ID: Hashable

    static var supportedFilterScopes: Set<FilterScope> { get }

    var surface: Surface { get }
    var columns: [Column<Row>] { get }
    var contextActions: [TableContextAction] { get }

    func rows(from snapshot: TelemetrySnapshot, events: [RouteEvent]) -> [Row]
    func filterFields(for row: Row) -> FilterFields

    /// A compact, headerless TSV summary for the selected row. This is not a
    /// full table export; use `json(for:)` for structured data.
    func copyTSV(_ row: Row) -> String
    func copyCIDR(_ row: Row) -> String?
    func json(for row: Row) -> [String: Any]
    func emptyState(for query: SurfaceQuery) -> SurfaceEmptyState
    func revealURL(for action: TableContextAction, row: Row) -> URL?
}

public extension SurfaceDefinition {
    var contextActions: [TableContextAction] {
        [.copyTSV, .copyCIDR, .copyJSON]
    }

    var copyActions: [TableContextAction] {
        contextActions.filter(\.isCopyAction)
    }

    func availableActions(for row: Row) -> [TableContextAction] {
        contextActions.filter { isAvailable($0, for: row) }
    }

    internal func copyActions(for row: Row) -> [TableContextAction] {
        contextActions.filter { $0.isCopyAction && isAvailable($0, for: row) }
    }

    private func isAvailable(_ action: TableContextAction, for row: Row) -> Bool {
        switch action {
        case .copyTSV, .copyJSON:
            // Every row supports these exports. Encode only on demand.
            true
        case .copyCIDR, .revealProcess, .filterInterface, .filterProcess:
            resolve(action, for: row) != nil
        }
    }

    func resolve(_ action: TableContextAction, for row: Row) -> RowAction? {
        guard contextActions.contains(action) else { return nil }
        switch action {
        case .copyTSV:
            return .copy(copyTSV(row))
        case .copyCIDR:
            return copyCIDR(row).map(RowAction.copy)
        case .copyJSON:
            guard let data = try? JSONSerialization.data(
                withJSONObject: json(for: row),
                options: [.prettyPrinted, .sortedKeys]
            ) else { return nil }
            return .copy(String(decoding: data, as: UTF8.self))
        case .revealProcess:
            return revealURL(for: action, row: row).map(RowAction.reveal)
        case .filterInterface, .filterProcess:
            guard let value = filterValue(for: action, row: row) else { return nil }
            let query = SurfaceQuery(text: value.text, scope: value.scope)
            return query.isActive ? .filter(query) : nil
        }
    }

    var defaultSort: TableSort {
        surface.defaultSort
    }

    /// The first term is the scope’s menu value, followed by any other searchable terms.
    func filterValue(for action: TableContextAction, row: Row) -> (scope: FilterScope, text: String)? {
        switch action {
        case .filterInterface:
            filterFields(for: row).interface.first.map { (.interface, $0) }
        case .filterProcess:
            filterFields(for: row).process.first.map { (.process, $0) }
        default:
            nil
        }
    }

    func revealURL(for action: TableContextAction, row: Row) -> URL? {
        nil
    }

    func copyCIDR(_ row: Row) -> String? {
        nil
    }

    func preparedRows(
        from snapshot: TelemetrySnapshot,
        events: [RouteEvent],
        query: SurfaceQuery,
        sort: TableSort
    ) -> [Row] {
        let effectiveQuery = SurfaceQuery(
            text: query.text,
            scope: surface.normalizedFilterScope(query.scope)
        )
        let source = rows(from: snapshot, events: events)
        let filtered = effectiveQuery.isActive
            ? source.filter { effectiveQuery.matches(filterFields(for: $0)) }
            : source
        return sortedRows(filtered, by: sort)
    }

    func sortedRows(_ rows: [Row], by sort: TableSort) -> [Row] {
        let specs = columns
        let resolved = specs.contains(where: { $0.id == sort.columnID })
            ? sort
            : surface.defaultSort
        guard let column = specs.first(where: { $0.id == resolved.columnID }) else {
            assertionFailure("Default sort references missing column \(resolved.columnID) on \(surface)")
            return rows
        }
        return column.sortRows(rows, resolved.ascending)
    }
}

func order<T: Comparable>(_ lhs: T, _ rhs: T) -> ComparisonResult {
    if lhs < rhs { return .orderedAscending }
    if lhs > rhs { return .orderedDescending }
    return .orderedSame
}

/// Missing values compare as greater than present values. Ascending sorts them
/// last; descending sorts them first because the column direction reverses the
/// whole comparison.
func orderOptional<T: Comparable>(_ lhs: T?, _ rhs: T?) -> ComparisonResult {
    switch (lhs, rhs) {
    case (nil, nil): .orderedSame
    case (nil, _): .orderedDescending
    case (_, nil): .orderedAscending
    case let (lhs?, rhs?): order(lhs, rhs)
    }
}

/// Renders a compact badge of at most two flags. `UP` is dropped because it is
/// present on almost every row; it is kept only when it is the sole flag.
/// Danger flags are shown first, and a `+n` suffix reports the hidden remainder.
func decodedBadgeText(_ names: [String], rawValue: UInt32) -> String {
    let meaningful = names.filter { $0 != "UP" }
    guard !meaningful.isEmpty else {
        return names.first ?? "0x\(String(rawValue, radix: 16))"
    }

    let danger = meaningful.filter { $0 == "REJECT" || $0 == "BLACKHOLE" }
    let ordered = danger + meaningful.filter { !danger.contains($0) }
    let shown = Array(ordered.prefix(2))
    let hidden = meaningful.count - shown.count
    let suffix = hidden > 0 ? " +\(hidden)" : ""
    return shown.joined(separator: " ") + suffix
}
