import SwiftUI

struct SidebarView: View {
    @Environment(Library.self) private var library
    @Bindable var browser: BrowserModel
    @AppStorage("sidebarBrandsExpanded") private var brandsExpanded = true

    var body: some View {
        List(selection: $browser.scope) {
            Section("Bibliothek") {
                row(.all, title: "Alle Einträge", systemImage: "square.grid.2x2", count: library.totalCount)
                ForEach(EntryKind.allCases) { kind in
                    row(.kind(kind), title: kind.pluralTitle, systemImage: kind.systemImage, count: library.kindCounts[kind] ?? 0)
                }
                if library.savingCount > 0 {
                    row(.saving, title: "Wird gespeichert", systemImage: "arrow.down.circle.dotted", count: library.savingCount)
                }
            }

            let platforms = Platform.allCases.filter { (library.platformCounts[$0] ?? 0) > 0 }
            if !platforms.isEmpty {
                Section("Plattformen") {
                    ForEach(platforms) { platform in
                        row(.platform(platform), title: platform.title, systemImage: platform.systemImage,
                            count: library.platformCounts[platform] ?? 0)
                    }
                }
            }

            if !library.brands.isEmpty {
                Section("Marken", isExpanded: $brandsExpanded) {
                    ForEach(library.brands, id: \.value) { brand in
                        row(.brand(brand.value), title: brand.value, systemImage: "building.2", count: brand.count)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .onChange(of: browser.scope) {
            browser.path = []
            if browser.scope == nil { browser.scope = .all }
        }
    }

    private func row(_ scope: LibraryScope, title: String, systemImage: String, count: Int) -> some View {
        Label(title, systemImage: systemImage)
            .badge(count)
            .tag(scope)
            .accessibilityLabel("\(title), \(count) Einträge")
    }
}
