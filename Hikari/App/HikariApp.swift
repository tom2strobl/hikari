import SwiftUI

@main
struct HikariApp: App {
    @State private var library: Library
    @State private var importQueue: ImportQueue
    @AppStorage("appearance") private var appearance = AppAppearance.system

    init() {
        let library = Library()
        _library = State(initialValue: library)
        _importQueue = State(initialValue: ImportQueue(library: library))
    }

    var body: some Scene {
        WindowGroup("Hikari", id: "browser") {
            ContentView(library: library)
                .environment(library)
                .environment(importQueue)
                .frame(minWidth: 820, minHeight: 520)
                .preferredColorScheme(appearance.colorScheme)
        }
        .defaultSize(width: 1440, height: 900)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            HikariCommands()
        }

        Window("Import", id: ImportWindow.id) {
            ImportView()
                .environment(library)
                .environment(importQueue)
                .preferredColorScheme(appearance.colorScheme)
        }
        .defaultSize(width: 620, height: 680)

        Settings {
            SettingsView()
                .environment(library)
                .environment(importQueue)
                .preferredColorScheme(appearance.colorScheme)
        }
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "Wie System"
        case .light: "Hell"
        case .dark: "Dunkel"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum ImportWindow {
    static let id = "import"
}
