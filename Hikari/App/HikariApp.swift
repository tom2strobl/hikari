import SwiftUI

@main
struct HikariApp: App {
    @State private var library = Library()
    @AppStorage("appearance") private var appearance = AppAppearance.system

    var body: some Scene {
        WindowGroup("Hikari", id: "browser") {
            ContentView(library: library)
                .environment(library)
                .frame(minWidth: 820, minHeight: 520)
                .preferredColorScheme(appearance.colorScheme)
        }
        .defaultSize(width: 1440, height: 900)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            HikariCommands()
        }

        Settings {
            SettingsView()
                .environment(library)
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
