import QuickLook
import SwiftUI

struct ContentView: View {
    @Environment(Library.self) private var library
    @Environment(ImportQueue.self) private var importQueue
    @State private var browser: BrowserModel
    @FocusState private var isSearchFocused: Bool

    init(library: Library) {
        _browser = State(initialValue: BrowserModel(library: library))
    }

    var body: some View {
        @Bindable var browser = browser

        NavigationSplitView {
            SidebarView(browser: browser)
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 320)
        } detail: {
            NavigationStack(path: $browser.path) {
                BrowserView(browser: browser)
                    .navigationDestination(for: EntryRoute.self) { route in
                        EntryDetailView(browser: browser, entryID: route.id)
                    }
            }
        }
        .inspector(isPresented: $browser.isInspectorPresented) {
            InspectorView(browser: browser)
                .inspectorColumnWidth(min: 280, ideal: 340, max: 520)
        }
        // Several dragged cards shrink toward their bottom-left corner and drift away from the
        // pointer as soon as they leave the grid (macOS 27.2). A drop target that forbids the
        // drop and keeps the formation makes AppKit lay them out under the pointer again.
        // Collection rows still accept the drop.
        .dropDestination(for: EntryDragItem.self) { _, _ in }
        .dropConfiguration { _ in DropConfiguration(operation: .forbidden) }
        .dropPreviewsFormation(.none)
        .searchable(
            text: $browser.searchText,
            tokens: $browser.tokens,
            placement: .toolbar,
            prompt: Text("Titel, Tags, Autor, Text, Link")
        ) { token in
            switch token {
            case .tag(let tag):
                Label(tag, systemImage: "tag")
            case .color(let color):
                Label(color.title, systemImage: "circle.fill")
            }
        }
        .searchSuggestions {
            ForEach(browser.suggestedTokens()) { token in
                switch token {
                case .tag(let tag):
                    Label("Tag: \(tag)", systemImage: "tag")
                        .searchCompletion(token)
                case .color(let color):
                    Label {
                        Text("Farbe: \(color.title)")
                    } icon: {
                        Image(nsImage: color.menuSwatch)
                    }
                    .searchCompletion(token)
                }
            }
        }
        .searchFocused($isSearchFocused)
        .onChange(of: browser.searchFocusRequest) {
            isSearchFocused = true
        }
        .onChange(of: isSearchFocused, initial: true) {
            browser.isSearchFieldFocused = isSearchFocused
        }
        .onChange(of: browser.searchText) {
            if !browser.searchText.isEmpty { browser.path = [] }
        }
        .onChange(of: browser.tokens) {
            browser.path = []
        }
        .dropDestination(for: URL.self) { urls, _ in
            let inputs = urls.compactMap(ImportInput.make(from:))
            guard importQueue.enqueue(inputs) > 0 else { return false }
            browser.showImport()
            return true
        }
        .onOpenURL { url in
            // `open -a Hikari <link>`, Shortcuts or a file dropped on the Dock icon starts an import.
            guard let input = ImportInput.make(from: url) else { return }
            importQueue.enqueue([input])
            browser.showImport()
        }
        .onChange(of: library.requestedEntryID) {
            if let id = library.consumeShowRequest() { browser.open(id) }
        }
        .modifier(CollectionPrompts(browser: browser))
        .quickLookPreview($browser.quickLookURL, in: browser.quickLookURLs)
        .focusedSceneValue(browser)
        .task {
            library.startIfNeeded()
        }
    }
}

struct InspectorToggle: View {
    @Bindable var browser: BrowserModel

    var body: some View {
        Button {
            withAnimation { browser.isInspectorPresented.toggle() }
        } label: {
            Label(
                browser.isInspectorPresented ? "Informationen ausblenden" : "Informationen einblenden",
                systemImage: "sidebar.trailing"
            )
        }
        .help(browser.isInspectorPresented ? "Informationen ausblenden (⌥⌘I)" : "Informationen einblenden (⌥⌘I)")
    }
}
