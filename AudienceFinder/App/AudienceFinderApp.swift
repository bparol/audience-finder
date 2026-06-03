import SwiftUI
import SwiftData

@main
struct AudienceFinderApp: App {
    @StateObject private var container = AppContainer()

    init() {
        AppLog.app.info("AudienceFinder starting")
    }

    var body: some Scene {
        mainWindowScene
        settingsScene
    }

    private var mainWindowScene: some Scene {
        WindowGroup {
            MainWindowView()
                .frame(minWidth: 900, minHeight: 640)
                .environment(\.appContainer, container)
        }
        .modelContainer(container.modelContainer)
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) { } // disable File > New (we'll add a custom command later)
        }
    }

    private var settingsScene: some Scene {
        Settings {
            SettingsView()
                .environment(\.appContainer, container)
        }
    }
}
