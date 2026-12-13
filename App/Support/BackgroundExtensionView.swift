import AppKit
import SwiftUI

/// Hosts opaque content inside `NSBackgroundExtensionView` so it can stretch
/// beneath the sidebar, toolbar, and inspector chrome without placing glass on
/// a content surface.
struct BackgroundExtensionView<Content: View>: NSViewRepresentable {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    func makeNSView(context: Context) -> NSBackgroundExtensionView {
        let container = NSBackgroundExtensionView(frame: .zero)
        let hosting = NSHostingView(rootView: content)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        container.automaticallyPlacesContentView = false
        container.contentView = hosting
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: container.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }

    func updateNSView(_ nsView: NSBackgroundExtensionView, context: Context) {
        guard let hosting = nsView.contentView as? NSHostingView<Content> else { return }
        hosting.rootView = content
    }
}
