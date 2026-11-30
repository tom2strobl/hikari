import Foundation
import Testing
@testable import Hikari

@Suite("Collections file")
struct CollectionsFileTests {
    @Test func roundTripsAndToleratesBadEntries() throws {
        let json = """
        {"schema_version": 1, "collections": [
          {"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "name": "Typo", "notes": "Für das Rebranding",
           "items": ["2026-11-27_10-13-08", "2026-11-27_10-13-08", "2026-11-27_10-15-15"],
           "created_at": "2026-11-30T10:00:00+01:00"},
          {"notes": "ohne Namen"},
          "kaputt"
        ]}
        """
        let file = try CollectionsFile.decode(Data(json.utf8))
        #expect(file.collections.count == 1)
        let typo = try #require(file.collections.first)
        #expect(typo.name == "Typo")
        #expect(typo.items == ["2026-11-27_10-13-08", "2026-11-27_10-15-15"])
        #expect(typo.createdAt == ISODate.parse("2026-11-30T09:00:00Z"))

        let again = try CollectionsFile.decode(try file.encoded())
        #expect(again.collections.map(\.id) == file.collections.map(\.id))
        #expect(again.collections.first?.notes == "Für das Rebranding")
    }

    @Test func collectionScopeOnlyMatchesItsItems() throws {
        func entry(_ id: String) throws -> InspirationEntry {
            InspirationEntry(
                id: id, folderURL: URL(filePath: "/tmp/\(id)"), status: .ready,
                metadata: try JSONDecoder().decode(InspirationMetadata.self, from: Data(#"{"kind":"website","title":"x"}"#.utf8)),
                diskFiles: [], signature: id
            )
        }
        let entries = [try entry("2026-11-27_10-00-00"), try entry("2026-11-27_11-00-00")]
        var query = EntryQuery(scope: .collection(UUID()))
        query.collectionItems = ["2026-11-27_11-00-00"]
        #expect(query.filter(entries).map(\.id) == ["2026-11-27_11-00-00"])
    }
}

@MainActor
@Suite("Collection store")
struct CollectionStoreTests {
    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "HikariCollections-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @Test func createsAddsRemovesAndDeletesWithoutTouchingEntries() async throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CollectionStore()
        store.load(root: root)

        let id = store.create(name: "  Motion  ", items: ["a", "b", "a"])
        store.add(["c", "b"], to: id)
        store.remove(["a"], from: id)
        store.setNotes("Notiz", for: id)
        store.flush()

        let saved = try CollectionsFile.decode(Data(contentsOf: root.appending(path: CollectionStore.fileName)))
        #expect(saved.collections.first?.name == "Motion")
        #expect(saved.collections.first?.items == ["b", "c"])
        #expect(saved.collections.first?.notes == "Notiz")

        store.delete(id)
        store.flush()
        let afterDelete = try CollectionsFile.decode(Data(contentsOf: root.appending(path: CollectionStore.fileName)))
        #expect(afterDelete.collections.isEmpty)
    }

    @Test func neverOverwritesAnUnreadableFile() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: CollectionStore.fileName)
        try Data("{ kaputt".utf8).write(to: url)
        let store = CollectionStore()
        store.load(root: root)
        #expect(store.loadError != nil)
        store.create(name: "Neu")
        store.flush()
        #expect(try String(contentsOf: url, encoding: .utf8) == "{ kaputt")
    }
}
