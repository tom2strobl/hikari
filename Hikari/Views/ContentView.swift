import QuickLook
import SwiftUI

struct ContentView: View {
    @Environment(Library.self) private var library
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
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                inspectorToggle
            }
        }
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
        .onChange(of: browser.searchText) {
            if !browser.searchText.isEmpty { browser.path = [] }
        }
        .onChange(of: browser.tokens) {
            browser.path = []
        }
        .quickLookPreview($browser.quickLookURL, in: browser.quickLookURLs)
        .focusedSceneValue(browser)
        .task {
            library.startIfNeeded()
        }
    }

    private var inspectorToggle: some View {
        Button {
            browser.isInspectorPresented.toggle()
        } label: {
            Label("Informationen", systemImage: "info.circle")
        }
        .help("Informationen ein- oder ausblenden (⌥⌘I)")
    }
}
