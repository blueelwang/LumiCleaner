import SwiftUI

@main
struct LumiCleanerApp: App {
    @State private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup("LumiCleaner") {
            MainWindowView(environment: environment)
                .frame(minWidth: 960, minHeight: 640)
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1120, height: 720)
    }
}
