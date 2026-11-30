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
                        row(.platform(platform), title: platform.title, count: library.platformCounts[platform] ?? 0) {
                            PlatformIcon(platform: platform)
                        }
                    }
                }
            }

            if !library.brands.isEmpty {
                Section("Brands", isExpanded: $brandsExpanded) {
                    ForEach(library.brands, id: \.value) { brand in
                        row(.brand(brand.value), title: brand.value, count: brand.count) {
                            BrandIcon(brand: brand.value, favicon: library.favicon(forBrand: brand.value))
                        }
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
        row(scope, title: title, count: count) { Image(systemName: systemImage) }
    }

    private func row(_ scope: LibraryScope, title: String, count: Int, @ViewBuilder icon: () -> some View) -> some View {
        Label { Text(title) } icon: { icon() }
            .badge(count)
            .tag(scope)
            .accessibilityLabel("\(title), \(count) Einträge")
    }
}
