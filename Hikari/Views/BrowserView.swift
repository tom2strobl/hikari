import SwiftUI

struct BrowserView: View {
    @Environment(Library.self) private var library
    @Bindable var browser: BrowserModel
    @AppStorage("browserLayout") private var layout = BrowserLayout.grid
    @AppStorage("thumbnailSize") private var thumbnailSize = ThumbnailSize.default
    @State private var isTagPickerPresented = false

    var body: some View {
        let results = browser.results

        content(results)
            .navigationTitle(browser.title)
            .navigationSubtitle(subtitle(for: results))
            .toolbar { toolbar(results) }
            .onChange(of: results.map(\.id)) { _, ids in
                let visible = Set(ids)
                if !browser.selection.isSubset(of: visible) {
                    browser.selection.formIntersection(visible)
                }
            }
    }

    @ViewBuilder
    private func content(_ results: [InspirationEntry]) -> some View {
        switch library.state {
        case .missingFolder:
            ContentUnavailableView {
                Label("Ordner nicht gefunden", systemImage: "folder.badge.questionmark")
            } description: {
                Text("Unter \(library.rootURL.path(percentEncoded: false)) liegt kein lesbarer Ordner. Wähle in den Einstellungen einen anderen Bibliotheksordner.")
            } actions: {
                SettingsLink { Text("Einstellungen öffnen …") }
            }
        case .idle:
            loadingView
        case .loading where library.entries.isEmpty:
            loadingView
        default:
            if results.isEmpty {
                emptyState
            } else if layout == .grid {
                EntryGridView(browser: browser, entries: results, thumbnailSize: thumbnailSize)
            } else {
                EntryTableView(browser: browser, entries: results)
            }
        }
    }

    private var loadingView: some View {
        ProgressView("Bibliothek wird geladen …")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var emptyState: some View {
        if browser.query.isFiltering {
            ContentUnavailableView {
                Label("Keine Treffer", systemImage: "magnifyingglass")
            } description: {
                Text("Kein Eintrag passt zu Suche und Filtern.")
            } actions: {
                Button("Filter zurücksetzen") { browser.clearFilters() }
            }
        } else if let collection = browser.currentCollection {
            ContentUnavailableView(
                "„\(collection.name)“ ist leer",
                systemImage: "rectangle.stack",
                description: Text("Ziehe Einträge auf die Collection in der Seitenleiste oder wähle im Rechtsklickmenü „Zu Collection hinzufügen“.")
            )
        } else {
            ContentUnavailableView(
                "Noch keine Inspiration",
                systemImage: "sparkles",
                description: Text("Gespeicherte Einträge aus \(library.rootURL.lastPathComponent) erscheinen hier, sobald sie da sind.")
            )
        }
    }

    private func subtitle(for results: [InspirationEntry]) -> String {
        let ready = results.count(where: \.isReady)
        let saving = results.count - ready
        var text = ready == 1 ? "1 Eintrag" : "\(ready) Einträge"
        if saving > 0 { text += ", \(saving) wird gespeichert" }
        return text
    }

    @ToolbarContentBuilder
    private func toolbar(_ results: [InspirationEntry]) -> some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Picker("Darstellung", selection: $layout) {
                Label("Raster", systemImage: "square.grid.2x2").tag(BrowserLayout.grid)
                Label("Liste", systemImage: "list.bullet").tag(BrowserLayout.list)
            }
            .pickerStyle(.segmented)
            .help("Als Raster oder Liste zeigen (⌘1, ⌘2)")
        }

        ToolbarItem {
            ImportToolbarButton(browser: browser)
        }

        ToolbarItemGroup {
            Menu {
                Picker("Sortieren nach", selection: $browser.sortField) {
                    ForEach(SortField.menuFields) { field in
                        Text(field.title).tag(field)
                    }
                }
                .pickerStyle(.inline)
                Picker("Reihenfolge", selection: $browser.sortAscending) {
                    Text("Absteigend").tag(false)
                    Text("Aufsteigend").tag(true)
                }
                .pickerStyle(.inline)
            } label: {
                Label("Sortieren", systemImage: "arrow.up.arrow.down")
            }
            .help("Sortierung")

            ColorFilterMenu(browser: browser)

            Button {
                isTagPickerPresented.toggle()
            } label: {
                Label("Tags", systemImage: browser.tokens.contains { if case .tag = $0 { true } else { false } } ? "tag.fill" : "tag")
            }
            .help("Nach Tags filtern")
            .popover(isPresented: $isTagPickerPresented, arrowEdge: .bottom) {
                TagFilterView(browser: browser, facets: browser.tagFacets(in: results))
            }
        }

        ToolbarItem {
            InspectorToggle(browser: browser)
        }

    }
}

struct ColorFilterMenu: View {
    @Bindable var browser: BrowserModel

    var body: some View {
        let active = browser.tokens.contains { if case .color = $0 { true } else { false } }
        Menu {
            ForEach(ColorFamily.allCases) { color in
                Toggle(isOn: Binding(
                    get: { browser.contains(.color(color)) },
                    set: { _ in browser.toggle(.color(color)) }
                )) {
                    Label {
                        Text(color.title)
                    } icon: {
                        Image(nsImage: color.menuSwatch)
                    }
                }
            }
            if active {
                Divider()
                Button("Farbfilter entfernen") {
                    browser.tokens.removeAll { if case .color = $0 { true } else { false } }
                }
            }
        } label: {
            Label("Farbe", systemImage: active ? "paintpalette.fill" : "paintpalette")
        }
        .accessibilityLabel("Farbe")
        .help("Nach Farben filtern")
    }
}
