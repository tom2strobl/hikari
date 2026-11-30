import AppKit
import Observation

/// The inspiration collection on disk, kept up to date while the folder changes.
@Observable
final class Library {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case missingFolder
    }

    struct Facet<Value: Hashable>: Hashable {
        var value: Value
        var count: Int
    }

    static let defaultRootPath = "~/Dropbox/Inspiration"
    static let rootPathDefaultsKey = "libraryPath"

    private(set) var rootURL: URL
    private(set) var state: LoadState = .idle
    private(set) var entries: [InspirationEntry] = []
    private(set) var lastChange: Date?
    private(set) var kindCounts: [EntryKind: Int] = [:]
    private(set) var platformCounts: [Platform: Int] = [:]
    private(set) var brands: [Facet<String>] = []
    private(set) var tags: [Facet<String>] = []
    /// The newest favicon of each brand, keyed by the lowercased brand name.
    private(set) var brandFavicons: [String: EntryFile] = [:]
    private(set) var savingCount = 0
    /// Set by other windows (the import window) to ask a browser window to open an entry.
    private(set) var requestedEntryID: String?

    private var entriesByID: [String: InspirationEntry] = [:]
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var pending: PendingWork = .none
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false

    private enum PendingWork {
        case none
        case folders(Set<String>)
        case everything

        mutating func add(_ names: Set<String>?) {
            switch (self, names) {
            case (.everything, _), (_, nil): self = .everything
            case (.none, let names?): self = .folders(names)
            case (.folders(let existing), let names?): self = .folders(existing.union(names))
            }
        }
    }

    /// Named collections, stored as `collections.json` in the library root.
    let collections = CollectionStore()

    init(rootURL: URL = Library.storedRootURL) {
        self.rootURL = rootURL
        collections.load(root: rootURL)
    }

    static var storedRootURL: URL {
        let path = UserDefaults.standard.string(forKey: rootPathDefaultsKey) ?? defaultRootPath
        return URL(filePath: (path as NSString).expandingTildeInPath, directoryHint: .isDirectory)
    }

    var totalCount: Int { entries.count(where: \.isReady) }

    func entry(id: InspirationEntry.ID) -> InspirationEntry? { entriesByID[id] }

    func favicon(forBrand brand: String) -> EntryFile? { brandFavicons[brand.lowercased()] }

    func requestShow(entryID: String) {
        requestedEntryID = entryID
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("browser") == true }) {
            window.makeKeyAndOrderFront(nil)
        }
    }

    func consumeShowRequest() -> String? {
        defer { requestedEntryID = nil }
        return requestedEntryID
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        startWatching()
        requestRefresh(nil, immediately: true)
    }

    func reload() {
        startWatching()
        requestRefresh(nil, immediately: true)
    }

    func setRoot(_ url: URL) {
        let path = (url.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
        UserDefaults.standard.set(path, forKey: Self.rootPathDefaultsKey)
        rootURL = url
        collections.load(root: url)
        entriesByID = [:]
        entries = []
        state = .idle
        recomputeFacets()
        reload()
    }

    // MARK: Watching

    private func startWatching() {
        watcher?.stop()
        let resolvedRoot = Self.canonicalPath(of: rootURL)
        let prefix = resolvedRoot.hasSuffix("/") ? resolvedRoot : resolvedRoot + "/"
        watcher = FolderWatcher(path: resolvedRoot) { [weak self] batch in
            let names = batch.requiresFullRescan ? nil : Self.entryNames(for: batch.paths, under: prefix)
            let touchesCollections = batch.requiresFullRescan
                || batch.paths.contains { $0.hasSuffix("/" + CollectionStore.fileName) }
            Task { @MainActor in
                if touchesCollections { self?.collections.reloadFromDisk() }
                self?.requestRefresh(names, immediately: false)
            }
        }
    }

    /// FSEvents reports real paths (`/private/tmp/…`), which `resolvingSymlinksInPath` would shorten.
    nonisolated static func canonicalPath(of url: URL) -> String {
        let path = url.path(percentEncoded: false)
        guard let resolved = realpath(path, nil) else { return url.standardizedFileURL.path(percentEncoded: false) }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Maps changed paths to the entry folders they belong to. Changes to the root itself
    /// (folders added or removed) are covered because every scan lists the root again.
    nonisolated static func entryNames(for paths: [String], under rootPrefix: String) -> Set<String> {
        var names = Set<String>()
        for path in paths where path.hasPrefix(rootPrefix) {
            let relative = path.dropFirst(rootPrefix.count)
            if let first = relative.split(separator: "/", maxSplits: 1).first {
                names.insert(String(first))
            }
        }
        return names
    }

    // MARK: Refreshing

    private func requestRefresh(_ names: Set<String>?, immediately: Bool) {
        pending.add(names)
        debounceTask?.cancel()
        debounceTask = Task {
            if !immediately {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
            }
            await drainPendingWork()
        }
    }

    private func drainPendingWork() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        while true {
            let work = pending
            pending = .none
            let changed: Set<String>?
            switch work {
            case .none: return
            case .folders(let names): changed = names
            case .everything: changed = nil
            }
            if state == .idle || state == .missingFolder { state = .loading }
            let root = rootURL
            let scanned = await Self.scan(root: root, previous: entriesByID, changed: changed)
            guard root == rootURL else { continue }
            apply(scanned)
        }
    }

    @concurrent
    nonisolated private static func scan(root: URL, previous: [String: InspirationEntry], changed: Set<String>?) async -> [String: InspirationEntry]? {
        LibraryScanner.scan(root: root, previous: previous, changed: changed)
    }

    private func apply(_ scanned: [String: InspirationEntry]?) {
        guard let scanned else {
            entriesByID = [:]
            entries = []
            state = .missingFolder
            recomputeFacets()
            return
        }
        let changed = scanned.count != entriesByID.count
            || scanned.contains { entriesByID[$0.key] != $0.value }
        state = .loaded
        guard changed else { return }
        entriesByID = scanned
        entries = SortField.saved.sort(Array(scanned.values), ascending: false)
        lastChange = .now
        recomputeFacets()
    }

    private func recomputeFacets() {
        var kinds: [EntryKind: Int] = [:]
        var platforms: [Platform: Int] = [:]
        var brandCounts: [String: (name: String, count: Int)] = [:]
        var tagCounts: [String: (name: String, count: Int)] = [:]
        var saving = 0
        var favicons: [String: EntryFile] = [:]

        for entry in entries {
            guard entry.isReady else {
                saving += 1
                continue
            }
            if let kind = entry.kind { kinds[kind, default: 0] += 1 }
            if let platform = entry.platform { platforms[platform, default: 0] += 1 }
            if let brand = entry.brand {
                brandCounts[brand.lowercased(), default: (brand, 0)].count += 1
                // Entries are sorted newest first, so the first favicon wins.
                if favicons[brand.lowercased()] == nil, let favicon = entry.favicon {
                    favicons[brand.lowercased()] = favicon
                }
            }
            for tag in entry.tags {
                tagCounts[tag.lowercased(), default: (tag, 0)].count += 1
            }
        }

        kindCounts = kinds
        platformCounts = platforms
        savingCount = saving
        brandFavicons = favicons
        brands = Self.sortedFacets(brandCounts)
        tags = Self.sortedFacets(tagCounts)
    }

    private static func sortedFacets(_ counts: [String: (name: String, count: Int)]) -> [Facet<String>] {
        counts.values
            .map { Facet(value: $0.name, count: $0.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.value.localizedStandardCompare($1.value) == .orderedAscending }
    }
}
