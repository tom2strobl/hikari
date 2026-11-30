import AppKit
import Observation

nonisolated enum BrowserLayout: String, CaseIterable, Identifiable, Sendable {
    case grid, list

    var id: String { rawValue }
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case info, importer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .info: "Info"
        case .importer: "Import"
        }
    }
}

struct EntryRoute: Hashable {
    var id: InspirationEntry.ID
}

/// State of one browser window: scope, search, selection, navigation and Quick Look.
@Observable
final class BrowserModel {
    let library: Library

    var scope: LibraryScope? = .all
    var searchText = ""
    var tokens: [SearchToken] = []
    var sortField: SortField = .saved
    var sortAscending = false
    var selection: Set<InspirationEntry.ID> = []
    var path: [EntryRoute] = []
    var isInspectorPresented = true
    var inspectorTab: InspectorTab = .info
    /// Incremented to move keyboard focus to the import drop zone.
    var importFocusRequest = 0
    var quickLookURL: URL?
    var quickLookURLs: [URL] = []
    /// Incremented to ask the window to focus its search field.
    var searchFocusRequest = 0
    /// Mirrors the search field focus so other views do not take the keyboard away while typing.
    var isSearchFieldFocused = false

    init(library: Library) {
        self.library = library
    }

    var query: EntryQuery {
        var query = EntryQuery(scope: scope ?? .all, text: searchText, tokens: tokens)
        if let collection = currentCollection { query.collectionItems = Set(collection.items) }
        return query
    }

    /// The collection selected in the sidebar, if any.
    var currentCollection: InspirationCollection? {
        guard case .collection(let id) = scope else { return nil }
        return library.collections.collection(id: id)
    }

    var results: [InspirationEntry] {
        let filtered = query.filter(library.entries)
        if sortField == .saved && !sortAscending { return filtered }
        return sortField.sort(filtered, ascending: sortAscending)
    }

    var title: String { currentCollection?.name ?? (scope ?? .all).title }

    // MARK: Collections

    enum CollectionPrompt: Identifiable, Equatable {
        case create(items: [String])
        case rename(InspirationCollection.ID)

        var id: String {
            switch self {
            case .create: "create"
            case .rename(let id): "rename-\(id)"
            }
        }
    }

    /// Drives the name prompt for creating or renaming a collection.
    var collectionPrompt: CollectionPrompt?
    /// Drives the confirmation before a collection is deleted.
    var collectionPendingDeletion: InspirationCollection?

    func createCollection(named name: String, items: [String]) {
        let id = library.collections.create(name: name, items: items)
        if items.isEmpty { scope = .collection(id) }
    }

    func deleteCollection(_ collection: InspirationCollection) {
        if case .collection(collection.id) = scope { scope = .all }
        library.collections.delete(collection.id)
    }

    /// Entries in a collection that still exist in the library.
    func entryCount(of collection: InspirationCollection) -> Int {
        collection.items.count { library.entry(id: $0)?.isReady == true }
    }

    /// The entry the detail view or the inspector is about.
    var currentEntry: InspirationEntry? {
        if let route = path.last { return library.entry(id: route.id) }
        guard selection.count == 1, let id = selection.first else { return nil }
        return library.entry(id: id)
    }

    var selectedEntries: [InspirationEntry] {
        if let current = path.last.flatMap({ library.entry(id: $0.id) }) { return [current] }
        guard !selection.isEmpty else { return [] }
        return results.filter { selection.contains($0.id) }
    }

    var isShowingDetail: Bool { !path.isEmpty }

    // MARK: Navigation

    func open(_ id: InspirationEntry.ID) {
        guard library.entry(id: id) != nil else { return }
        selection = [id]
        path = [EntryRoute(id: id)]
    }

    func openSelection() {
        guard let id = results.first(where: { selection.contains($0.id) })?.id else { return }
        open(id)
    }

    func back() {
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    /// Moves to the neighbouring entry in the current result order, in the detail view or the browser.
    func step(by offset: Int) {
        let results = results
        guard !results.isEmpty else { return }
        let currentID = path.last?.id ?? selection.first
        let index = currentID.flatMap { id in results.firstIndex { $0.id == id } } ?? (offset > 0 ? -1 : results.count)
        let next = min(max(index + offset, 0), results.count - 1)
        let id = results[next].id
        selection = [id]
        if !path.isEmpty { path = [EntryRoute(id: id)] }
    }

    /// Shows the import tab. Only the keyboard path (⌘N) focuses the drop zone, so ⌘V works right away.
    func showImport(focusDropZone: Bool = false) {
        isInspectorPresented = true
        inspectorTab = .importer
        if focusDropZone { importFocusRequest += 1 }
    }

    // MARK: Filters

    func toggle(_ token: SearchToken) {
        if let index = tokens.firstIndex(of: token) {
            tokens.remove(at: index)
        } else {
            tokens.append(token)
        }
    }

    func contains(_ token: SearchToken) -> Bool { tokens.contains(token) }

    /// Shows all entries with this tag, leaving the detail view.
    func filter(byTag tag: String) {
        if !tokens.contains(.tag(tag)) { tokens.append(.tag(tag)) }
        path = []
    }

    func clearFilters() {
        searchText = ""
        tokens = []
    }

    func suggestedTokens() -> [SearchToken] {
        let needle = SearchFolding.fold(searchText.trimmingCharacters(in: .whitespaces))
        guard !needle.isEmpty else { return [] }
        let colors = ColorFamily.allCases
            .filter { SearchFolding.fold($0.title).hasPrefix(needle) }
            .map(SearchToken.color)
        let matchingTags = library.tags
            .map { (tag: $0.value, folded: SearchFolding.fold($0.value)) }
            .filter { $0.folded.contains(needle) }
        let prefixTags = matchingTags.filter { $0.folded.hasPrefix(needle) }
        let otherTags = matchingTags.filter { !$0.folded.hasPrefix(needle) }
        let tags = (prefixTags + otherTags).prefix(8).map { SearchToken.tag($0.tag) }
        return (colors + tags).filter { !tokens.contains($0) }
    }

    /// Tag counts within the current results, so the tag filter narrows step by step.
    func tagFacets(in results: [InspirationEntry]) -> [Library.Facet<String>] {
        var counts: [String: (name: String, count: Int)] = [:]
        for entry in results where entry.isReady {
            for tag in entry.tags {
                counts[tag.lowercased(), default: (tag, 0)].count += 1
            }
        }
        return counts.values
            .map { Library.Facet(value: $0.name, count: $0.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.value.localizedStandardCompare($1.value) == .orderedAscending }
    }

    // MARK: Actions

    func toggleQuickLook() {
        if quickLookURL != nil {
            quickLookURL = nil
            return
        }
        let entries = selectedEntries
        let files: [EntryFile] = entries.count == 1
            ? entries[0].quickLookFiles
            : entries.compactMap { $0.previewFile }.filter(\.isAvailable)
        guard let first = files.first else {
            NSSound.beep()
            return
        }
        quickLookURLs = files.map(\.url)
        quickLookURL = first.url
    }

    func quickLook(_ file: EntryFile, in entry: InspirationEntry) {
        guard file.isAvailable else { return }
        let files = entry.quickLookFiles
        quickLookURLs = files.contains(file) ? files.map(\.url) : [file.url]
        quickLookURL = file.url
    }

    func openSource(of entries: [InspirationEntry]? = nil) {
        for url in (entries ?? selectedEntries).compactMap(\.sourceURL) {
            NSWorkspace.shared.open(url)
        }
    }

    func revealInFinder(_ entries: [InspirationEntry]? = nil) {
        let urls = (entries ?? selectedEntries).map(\.folderURL)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func copyLinks(_ entries: [InspirationEntry]? = nil) {
        let urls = (entries ?? selectedEntries).compactMap(\.sourceURL)
        guard !urls.isEmpty else { return }
        Clipboard.copy(urls: urls)
    }

    func itemProviders(_ entries: [InspirationEntry]? = nil) -> [NSItemProvider] {
        Clipboard.itemProviders(for: entries ?? selectedEntries)
    }
}
