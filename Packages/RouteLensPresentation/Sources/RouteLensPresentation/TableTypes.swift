/// AppKit-independent cell content.
public enum TableCell: Hashable, Sendable {
    case text(String)
    case monospaced(String)
    case secondary(String)
    case monospacedSecondary(String)
    case badge(String, BadgeTone)

    public var plainText: String {
        switch self {
        case .text(let value), .monospaced(let value), .secondary(let value), .monospacedSecondary(let value):
            value
        case .badge(let value, _):
            value
        }
    }
}

/// Semantic color for a badge, mapped to a platform color by the app.
public enum BadgeTone: Hashable, Sendable {
    case neutral
    case accent
    case success
    case warning
    case danger
    case info
}

/// Logical column alignment, mapped to a platform alignment by the app.
public enum ColumnAlignment: Hashable, Sendable {
    case leading
    case center
    case trailing
}

/// A column identifier and direction.
public struct TableSort: Hashable, Sendable {
    public let columnID: String
    public let ascending: Bool

    public init(columnID: String, ascending: Bool = true) {
        self.columnID = columnID
        self.ascending = ascending
    }
}

/// Row context-menu and copy capabilities.
public enum TableContextAction: String, CaseIterable, Identifiable, Hashable, Sendable {
    case copyTSV
    case copyCIDR
    case copyJSON
    case revealProcess
    case filterInterface
    case filterProcess

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .copyTSV: "Copy Summary (TSV)"
        case .copyCIDR: "Copy as CIDR"
        case .copyJSON: "Copy as JSON"
        case .revealProcess: "Reveal Process in Finder"
        case .filterInterface: "Filter by Interface"
        case .filterProcess: "Filter by Process"
        }
    }

    public var symbolName: String {
        switch self {
        case .copyTSV, .copyCIDR, .copyJSON: "doc.on.doc"
        case .revealProcess: "folder"
        case .filterInterface, .filterProcess: "line.3.horizontal.decrease.circle"
        }
    }

    public var isCopyAction: Bool {
        switch self {
        case .copyTSV, .copyCIDR, .copyJSON: true
        case .revealProcess, .filterInterface, .filterProcess: false
        }
    }
}
