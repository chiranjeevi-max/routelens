import AppKit
import RouteLensPresentation
import SwiftUI

extension BadgeTone {
    var color: NSColor {
        switch self {
        case .neutral: .secondaryLabelColor
        case .accent: .controlAccentColor
        case .success: .systemGreen
        case .warning: .systemOrange
        case .danger: .systemRed
        case .info: .systemBlue
        }
    }

    var swiftUIColor: Color {
        Color(nsColor: color)
    }
}

extension ColumnAlignment {
    var textAlignment: NSTextAlignment {
        switch self {
        case .leading: .left
        case .center: .center
        case .trailing: .right
        }
    }
}
