import AppKit
import Observation

/// A named list of references to entry folders. Entries are never copied.
nonisolated struct InspirationCollection: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var name: String
    var notes: String
    /// Entry folder names (`YYYY-MM-DD_HH-MM-SS`), in the order they were added.
    var items: [String]
    var createdAt: Date
    var updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case id, name, notes, items
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(id: UUID = UUID(), name: String, notes: String = "", items: [String] = [], createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.notes = notes
        self.items = items
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let name = c.lenientString(forKey: .name) else {
            throw DecodingError.keyNotFound(CodingKeys.name, .init(codingPath: c.codingPath, debugDescription: "Collection without name"))
        }
        id = c.lenientString(forKey: .id).flatMap(UUID.init(uuidString:)) ?? UUID()
        self.name = name
        notes = c.lenient(String.self, forKey: .notes) ?? ""
        var seen = Set<String>()
        items = c.lenientStrings(forKey: .items).filter { seen.insert($0).inserted }
        createdAt = c.lenientDate(forKey: .createdAt) ?? .now
        updatedAt = c.lenientDate(forKey: .updatedAt) ?? createdAt
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id.uuidString.lowercased(), forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(notes, forKey: .notes)
        try c.encode(items, forKey: .items)
        let style = Date.ISO8601FormatStyle(timeZone: .current)
        try c.encode(createdAt.formatted(style), forKey: .createdAt)
        try c.encode(updatedAt.formatted(style), forKey: .updatedAt)
    }
}

/// The contents of `collections.json` in the library root.
nonisolated struct CollectionsFile: Codable, Sendable {
    var schemaVersion = 1
    var collections: [InspirationCollection] = []

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case collections
    }

    init(collections: [InspirationCollection] = []) {
        self.collections = collections
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = c.lenientInt(forKey: .schemaVersion) ?? 1
        var seen = Set<UUID>()
        collections = c.lenientArray(InspirationCollection.self, forKey: .collections).filter { seen.insert($0.id).inserted }
    }

    static func decode(_ data: Data) throws -> CollectionsFile {
        try JSONDecoder().decode(CollectionsFile.self, from: data)
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self) + Data("\n".utf8)
    }
}

/// Reads and writes `collections.json`. A file that cannot be read is never overwritten,
/// so a half-synced Dropbox copy cannot wipe the collections.
@Observable
final class CollectionStore {
    nonisolated static let fileName = "collections.json"

    private(set) var collections: [InspirationCollection] = []
    /// Set when the file exists but could not be decoded; changes are not saved then.
    private(set) var loadError: String?

    @ObservationIgnored private var fileURL: URL?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var lastWritten: Data?
    @ObservationIgnored private var terminationObserver: NSObjectProtocol?

    init() {
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.flush() }
        }
    }

    func load(root: URL) {
        saveTask?.cancel()
        fileURL = root.appending(path: Self.fileName, directoryHint: .notDirectory)
        reloadFromDisk()
    }

    /// Picks up changes made elsewhere (another Mac via Dropbox, a text editor).
    func reloadFromDisk() {
        guard let fileURL, saveTask == nil else { return }
        guard let data = try? Data(contentsOf: fileURL) else {
            if !FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) {
                collections = []
                loadError = nil
            }
            return
        }
        guard data != lastWritten else { return }
        do {
            collections = try CollectionsFile.decode(data).collections
            loadError = nil
            lastWritten = data
        } catch {
            loadError = "\(Self.fileName) ist nicht lesbar und wird nicht überschrieben: \(error.localizedDescription)"
        }
    }

    func collection(id: InspirationCollection.ID) -> InspirationCollection? {
        collections.first { $0.id == id }
    }

    // MARK: Changes

    @discardableResult
    func create(name: String, items: [String] = []) -> InspirationCollection.ID {
        var collection = InspirationCollection(name: Self.cleaned(name))
        collection.items = Self.unique(items)
        collections.append(collection)
        save()
        return collection.id
    }

    func rename(_ id: InspirationCollection.ID, to name: String) {
        let name = Self.cleaned(name)
        update(id) { $0.name = name }
    }

    func delete(_ id: InspirationCollection.ID) {
        collections.removeAll { $0.id == id }
        save()
    }

    func add(_ items: [String], to id: InspirationCollection.ID) {
        update(id) { collection in
            for item in items where !collection.items.contains(item) {
                collection.items.append(item)
            }
        }
    }

    func remove(_ items: [String], from id: InspirationCollection.ID) {
        let removed = Set(items)
        update(id) { $0.items.removeAll { removed.contains($0) } }
    }

    func setNotes(_ notes: String, for id: InspirationCollection.ID) {
        update(id, saveDelay: .milliseconds(600)) { $0.notes = notes }
    }

    private func update(_ id: InspirationCollection.ID, saveDelay: Duration = .zero, _ change: (inout InspirationCollection) -> Void) {
        guard let index = collections.firstIndex(where: { $0.id == id }) else { return }
        let before = collections[index]
        change(&collections[index])
        guard collections[index] != before else { return }
        collections[index].updatedAt = .now
        save(after: saveDelay)
    }

    // MARK: Saving

    private func save(after delay: Duration = .zero) {
        guard loadError == nil else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
            }
            self?.writeNow()
        }
    }

    /// Writes pending changes immediately, for example before the app quits.
    func flush() {
        guard saveTask != nil else { return }
        saveTask?.cancel()
        writeNow()
    }

    private func writeNow() {
        defer { saveTask = nil }
        guard let fileURL, loadError == nil, let data = try? CollectionsFile(collections: collections).encoded() else { return }
        do {
            try data.write(to: fileURL, options: .atomic)
            lastWritten = data
        } catch {
            loadError = "\(Self.fileName) konnte nicht gespeichert werden: \(error.localizedDescription)"
        }
    }

    private static func cleaned(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Neue Collection" : trimmed
    }

    private static func unique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }
}
