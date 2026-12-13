import SwiftUI

@main
struct RouteLensApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("RouteLens", id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: 980, minHeight: 620)
        }
        .defaultSize(width: 1_320, height: 820)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            SidebarCommands()
            RouteLensCommands(model: model)
        }
    }
}
