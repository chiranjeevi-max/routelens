import AppKit
import RouteLensPresentation

@MainActor
final class LensCellView: NSTableCellView {
    private let horizontalInset: CGFloat = 6

    private let label = NSTextField(labelWithString: "")
    private var badgeTone: BadgeTone?
    private var isSecondaryText = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureSubviews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureSubviews()
    }

    private func configureSubviews() {
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.cell?.usesSingleLineMode = true
        label.cell?.truncatesLastVisibleLine = true
        label.setAccessibilityElement(false)
        addSubview(label)
        textField = label
    }

    func configure(_ content: TableCell, alignment: NSTextAlignment, columnTitle: String) {

        switch content {
        case .text(let value):
            badgeTone = nil
            isSecondaryText = false
            label.font = .systemFont(ofSize: NSFont.systemFontSize)
            label.stringValue = value
        case .monospaced(let value):
            badgeTone = nil
            isSecondaryText = false
            label.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            label.stringValue = value
        case .secondary(let value):
            badgeTone = nil
            isSecondaryText = true
            label.font = .systemFont(ofSize: NSFont.systemFontSize)
            label.stringValue = value
        case .monospacedSecondary(let value):
            badgeTone = nil
            isSecondaryText = true
            label.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            label.stringValue = value
        case .badge(let value, let tone):
            badgeTone = tone
            isSecondaryText = false
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
            label.stringValue = value
        }

        label.alignment = alignment
        toolTip = content.plainText
        applyColors()
        setAccessibilityElement(true)
        setAccessibilityRole(.cell)
        setAccessibilityLabel("\(columnTitle): \(content.plainText)")
        needsLayout = true
        needsDisplay = true
    }

    func reset() {
        label.stringValue = ""
        toolTip = nil
        setAccessibilityLabel(nil)
        badgeTone = nil
        isSecondaryText = false
        applyColors()
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { applyColors() }
    }

    private func applyColors() {
        if backgroundStyle == .emphasized {
            label.textColor = .alternateSelectedControlTextColor
        } else if let badgeTone {
            label.textColor = badgeTone.color
        } else if isSecondaryText {
            label.textColor = .secondaryLabelColor
        } else {
            label.textColor = .labelColor
        }
    }

    override func layout() {
        super.layout()
        let font = label.font ?? .systemFont(ofSize: NSFont.smallSystemFontSize)
        let measured = (label.stringValue as NSString).size(withAttributes: [.font: font])
        let height = min(max(ceil(measured.height), 0), bounds.height)
        let y = (bounds.height - height) / 2
        label.frame = NSRect(
            x: horizontalInset,
            y: y,
            width: max(0, bounds.width - 2 * horizontalInset),
            height: height
        )
    }
}
