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

            collectionsSection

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
        .onChange(of: library.collections.collections) {
            // The selected collection was deleted, possibly on another Mac.
            if case .collection(let id) = browser.scope, library.collections.collection(id: id) == nil {
                browser.scope = .all
            }
        }
    }

    private var collectionsSection: some View {
        Section {
            ForEach(library.collections.collections) { collection in
                row(.collection(collection.id), title: collection.name, systemImage: "rectangle.stack",
                    count: browser.entryCount(of: collection))
                    .dropDestination(for: EntryDragItem.self) { items, _ in
                        library.collections.add(items.map(\.id), to: collection.id)
                    }
                    .dropConfiguration { _ in DropConfiguration(operation: .copy) }
                    .contextMenu {
                        Button("Umbenennen …") { browser.collectionPrompt = .rename(collection.id) }
                        Button("Löschen …", role: .destructive) { browser.collectionPendingDeletion = collection }
                    }
            }
            if let error = library.collections.loadError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(3)
            }
        } header: {
            CollectionsHeader { browser.collectionPrompt = .create(items: []) }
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

/// Section header with a plus that lines up with the counts of the rows below.
/// `.sectionActions` places its button at the far edge and cannot be moved.
private struct CollectionsHeader: View {
    let onAdd: () -> Void

    /// Distance from the header's trailing edge to the trailing edge of the row badges.
    private let badgeInset: CGFloat = 16

    var body: some View {
        HStack {
            Text("Collections")
            Spacer()
            Button(action: onAdd) {
                Image(systemName: "plus")
            }
            .buttonStyle(.borderless)
            .help("Neue Collection (⇧⌘N)")
            .accessibilityLabel("Neue Collection")
        }
        .padding(.trailing, badgeInset)
    }
}
