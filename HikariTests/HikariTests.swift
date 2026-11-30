import Foundation
import Testing
@testable import Hikari

@Suite("Metadata decoding")
struct MetadataDecodingTests {
    @Test func decodesSocialPost() throws {
        let json = """
        {
          "schema_version": 1,
          "saved_at": "2026-11-27T10:13:08+01:00",
          "created_at": "2026-11-09T14:09:07+01:00",
          "kind": "social_post",
          "platform": "x",
          "source_url": "https://x.com/example/status/1",
          "title": "Kinetische Typografie",
          "author": {"name": "Ana", "handle": "@ana_motion", "url": "https://x.com/ana"},
          "text": "Motion inspo",
          "classification": {"short": "Kurz", "long": "Lang", "tags": ["motion-design", "Typografie", "motion-design"]},
          "dominant_colors": [{"hex": "#fefcfe", "rgb": [254, 252, 254], "share": 0.286}],
          "files": [{"name": "01-01.mp4", "role": "media", "type": "video", "width": 720, "height": 1280, "duration_s": 4.16, "has_audio": true}],
          "posts": [{"url": "https://x.com/example/status/1", "text": "Motion inspo", "files": ["01-01.mp4"]}]
        }
        """
        let metadata = try JSONDecoder().decode(InspirationMetadata.self, from: Data(json.utf8))
        #expect(metadata.kind == "social_post")
        #expect(metadata.platform == "x")
        #expect(metadata.author?.handle == "ana_motion")
        #expect(metadata.author?.displayName == "Ana (@ana_motion)")
        #expect(metadata.classification?.tags == ["motion-design", "Typografie"])
        #expect(metadata.files.first?.durationSeconds == 4.16)
        #expect(metadata.files.first?.hasAudio == true)
        #expect(metadata.posts.first?.files == ["01-01.mp4"])
        #expect(metadata.savedAt == ISODate.parse("2026-11-27T09:13:08Z"))
    }

    @Test func toleratesUnexpectedShapes() throws {
        let json = """
        {
          "saved_at": "not a date",
          "kind": "WEBSITE",
          "source_url": 42,
          "author": "Jemand",
          "classification": {"tags": "a, b ,c"},
          "dominant_colors": [{"hex": "zzz"}, {"rgb": [255, 0, 0]}, "nonsense"],
          "files": ["screenshot-01.png", {"role": "media"}, {"name": "x.jpg", "width": "800", "height": 419.0}],
          "warnings": ["eins", {"code": "zwei"}],
          "capture": {"screenshot_mode": "full-page", "page_height": 6688},
          "page": {"webfonts": ["Suisse"], "lang": null}
        }
        """
        let metadata = try JSONDecoder().decode(InspirationMetadata.self, from: Data(json.utf8))
        #expect(metadata.savedAt == nil)
        #expect(metadata.kind == "website")
        #expect(metadata.sourceURL == nil)
        #expect(metadata.author?.name == "Jemand")
        #expect(metadata.classification?.tags == ["a", "b", "c"])
        #expect(metadata.dominantColors.count == 1)
        #expect(metadata.dominantColors.first?.family == .red)
        #expect(metadata.files.map(\.name) == ["screenshot-01.png", "x.jpg"])
        #expect(metadata.files.last?.width == 800)
        #expect(metadata.files.last?.height == 419)
        #expect(metadata.warnings == ["eins", "code: zwei"])
        #expect(metadata.capture["screenshot_mode"]?.displayText == "full-page")
        #expect(metadata.page?.webfonts == ["Suisse"])
    }

    @Test func decodesEmptyObject() throws {
        let metadata = try JSONDecoder().decode(InspirationMetadata.self, from: Data("{}".utf8))
        #expect(metadata.title == nil)
        #expect(metadata.files.isEmpty)
    }
}

@Suite("Folder names")
struct FolderNameTests {
    @Test(arguments: ["2026-11-27_10-13-08", "2026-11-27_10-13-08_2", "2025-01-01_00-00-00_12"])
    func acceptsEntryFolders(_ name: String) {
        #expect(LibraryScanner.isEntryFolderName(name))
    }

    @Test(arguments: ["Inspiration", "2026-11-27", "2026-11-27_10-13", "2026-13-40_10-13-08", "2026-11-27_10-13-08_x", ".hidden"])
    func rejectsOtherFolders(_ name: String) {
        #expect(!LibraryScanner.isEntryFolderName(name))
    }

    @Test func parsesLocalDate() throws {
        let date = try #require(LibraryScanner.folderDate(from: "2026-11-27_10-13-08_2"))
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        #expect(components.year == 2026 && components.month == 11 && components.day == 27)
        #expect(components.hour == 10 && components.minute == 13 && components.second == 8)
    }
}

@Suite("Colour families")
struct ColorFamilyTests {
    @Test(arguments: [
        ("#000000", ColorFamily.black),
        ("#fefcfe", .white),
        ("#868686", .gray),
        ("#e3e2dc", .white),
        ("#db2c22", .red),
        ("#db9545", .orange),
        ("#f2d33a", .yellow),
        ("#3fae4a", .green),
        ("#20b2b0", .teal),
        ("#2f6bea", .blue),
        ("#7c4ad0", .purple),
        ("#e35ea2", .pink),
        ("#562407", .brown),
    ])
    func classifies(_ hex: String, _ expected: ColorFamily) throws {
        let (red, green, blue) = try #require(InspirationMetadata.PaletteColor.parseHex(hex))
        #expect(ColorFamily.classify(red: red, green: green, blue: blue) == expected)
    }
}

@Suite("Entries and search")
struct EntryQueryTests {
    private func entry(_ id: String, json: String, files: [DiskFile] = []) throws -> InspirationEntry {
        let metadata = try JSONDecoder().decode(InspirationMetadata.self, from: Data(json.utf8))
        return InspirationEntry(
            id: id,
            folderURL: URL(filePath: "/tmp/\(id)", directoryHint: .isDirectory),
            status: .ready,
            metadata: metadata,
            diskFiles: files,
            signature: id
        )
    }

    private func sample() throws -> [InspirationEntry] {
        [
            try entry("2026-11-27_10-00-00", json: """
            {"kind": "social_post", "platform": "instagram", "title": "Fließtext in Bewegung",
             "author": {"name": "Mamun", "handle": "mamunrabbe"},
             "classification": {"short": "Typo-Animation", "tags": ["kinetic-typography", "monochrome"]},
             "text": "Motion inspo 009",
             "dominant_colors": [{"hex": "#000000", "share": 0.5}, {"hex": "#ffffff", "share": 0.5}]}
            """),
            try entry("2026-11-27_11-00-00", json: """
            {"kind": "website", "title": "Stripe Press", "brand": "Stripe Press", "source_url": "https://stripe.press",
             "classification": {"long": "Bücher als 3D-Objekte", "tags": ["webgl", "3d-books"]},
             "dominant_colors": [{"hex": "#e3e2dc", "share": 0.3}], "accent_colors": [{"hex": "#db9545", "share": 0.006}]}
            """),
        ]
    }

    @Test func fullTextSearchCoversFieldsAndFoldsDiacritics() throws {
        let entries = try sample()
        func ids(_ text: String) -> [String] {
            EntryQuery(text: text).filter(entries).map(\.id)
        }
        #expect(ids("FLIESSTEXT") == ["2026-11-27_10-00-00"])
        #expect(ids("fließtext") == ["2026-11-27_10-00-00"])
        #expect(ids("bucher") == ["2026-11-27_11-00-00"])
        #expect(ids("@mamunrabbe") == ["2026-11-27_10-00-00"])
        #expect(ids("kinetic typography") == ["2026-11-27_10-00-00"])
        #expect(ids("stripe.press") == ["2026-11-27_11-00-00"])
        #expect(ids("motion 009") == ["2026-11-27_10-00-00"])
        #expect(ids("motion stripe").isEmpty)
        #expect(ids("").count == 2)
    }

    @Test func scopesAndTokensNarrowResults() throws {
        let entries = try sample()
        #expect(EntryQuery(scope: .kind(.website)).filter(entries).count == 1)
        #expect(EntryQuery(scope: .platform(.instagram)).filter(entries).count == 1)
        #expect(EntryQuery(scope: .brand("stripe press")).filter(entries).count == 1)
        #expect(EntryQuery(tokens: [.tag("WebGL")]).filter(entries).count == 1)
        #expect(EntryQuery(tokens: [.color(.orange)]).filter(entries).count == 1)
        #expect(EntryQuery(tokens: [.color(.black), .tag("monochrome")]).filter(entries).count == 1)
        #expect(EntryQuery(tokens: [.color(.black), .tag("webgl")]).filter(entries).isEmpty)
    }

    @Test func savingEntriesOnlyShowWithoutFilters() {
        let saving = InspirationEntry(
            id: "2026-11-27_12-00-00", folderURL: URL(filePath: "/tmp/x"), status: .saving,
            metadata: nil, diskFiles: [], signature: ""
        )
        #expect(EntryQuery().matches(saving))
        #expect(!EntryQuery(text: "x").matches(saving))
        #expect(EntryQuery(scope: .saving).matches(saving))
        #expect(!EntryQuery(scope: .kind(.website)).matches(saving))
        #expect(saving.displayTitle == "Wird gespeichert …")
    }

    @Test func previewPrefersFirstAvailableMediaThenScreenshots() throws {
        let post = try entry("2026-11-27_10-00-00", json: """
        {"kind": "social_post", "files": [
          {"name": "01-01.mp4", "role": "media", "type": "video"},
          {"name": "02-01.jpg", "role": "link-card", "type": "image"}]}
        """, files: [DiskFile(name: "01-01.mp4", size: 10), DiskFile(name: "02-01.jpg", size: 10)])
        #expect(post.previewFile?.name == "01-01.mp4")

        let syncing = try entry("2026-11-27_10-00-01", json: """
        {"kind": "social_post", "files": [
          {"name": "01-01.mp4", "role": "media", "type": "video"},
          {"name": "02-01.jpg", "role": "link-card", "type": "image"}]}
        """, files: [DiskFile(name: "02-01.jpg", size: 10)])
        #expect(syncing.previewFile?.name == "02-01.jpg")
        #expect(syncing.file(named: "01-01.mp4")?.isAvailable == false)

        let website = try entry("2026-11-27_10-00-02", json: """
        {"kind": "website", "files": [
          {"name": "screencast.mp4", "role": "screencast", "type": "video"},
          {"name": "screenshot-01.png", "role": "screenshot", "type": "image"}]}
        """, files: [DiskFile(name: "screencast.mp4", size: 10), DiskFile(name: "screenshot-01.png", size: 10)])
        #expect(website.previewFile?.name == "screenshot-01.png")
    }

    @Test func mergesFilesFromDiskAndIgnoresUnsafeNames() throws {
        let entry = try entry("2026-11-27_10-00-00", json: """
        {"kind": "file", "files": [{"name": "../secret.txt"}, {"name": "metadata.json"}]}
        """, files: [
            DiskFile(name: "metadata.json", size: 10),
            DiskFile(name: "Moodboard.pdf", size: 10),
            DiskFile(name: "screenshot-02.png", size: 10),
        ])
        #expect(entry.files.map(\.name) == ["Moodboard.pdf", "screenshot-02.png"])
        #expect(entry.files.first?.role == .original)
        #expect(entry.files.first?.mediaType == .other)
        #expect(entry.files.last?.role == .screenshot)
        #expect(entry.files.last?.mediaType == .image)
    }

    @Test func sortsByTitleAndColor() throws {
        let entries = try sample()
        #expect(SortField.title.sort(entries, ascending: true).map(\.displayTitle) == ["Fließtext in Bewegung", "Stripe Press"])
        #expect(SortField.saved.sort(entries, ascending: false).first?.id == "2026-11-27_11-00-00")
    }
}

@Suite("Library folder scanning")
struct LibraryScannerTests {
    @Test func scansFoldersAndReusesUnchangedEntries() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "HikariTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let ready = root.appending(path: "2026-11-27_10-00-00")
        let saving = root.appending(path: "2026-11-27_10-05-00")
        try FileManager.default.createDirectory(at: ready, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: saving, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appending(path: "Not an entry"), withIntermediateDirectories: true)
        try Data(#"{"kind":"website","title":"Eins"}"#.utf8).write(to: ready.appending(path: "metadata.json"))
        try Data("{}".utf8).write(to: saving.appending(path: ".inspo.json"))

        let first = try #require(LibraryScanner.scan(root: root, previous: [:], changed: nil))
        #expect(first.count == 2)
        #expect(first["2026-11-27_10-00-00"]?.displayTitle == "Eins")
        #expect(first["2026-11-27_10-05-00"]?.status == .saving)

        let second = try #require(LibraryScanner.scan(root: root, previous: first, changed: []))
        #expect(second["2026-11-27_10-00-00"]?.signature == first["2026-11-27_10-00-00"]?.signature)

        try Data(#"{"kind":"website","title":"Zwei"}"#.utf8).write(to: saving.appending(path: "metadata.json"))
        let third = try #require(LibraryScanner.scan(root: root, previous: second, changed: ["2026-11-27_10-05-00"]))
        #expect(third["2026-11-27_10-05-00"]?.status == .ready)
        #expect(third["2026-11-27_10-05-00"]?.displayTitle == "Zwei")

        #expect(LibraryScanner.scan(root: root.appending(path: "missing"), previous: [:], changed: nil) == nil)
    }

    @Test func brokenRecentMetadataCountsAsSaving() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "HikariTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appending(path: "2026-11-27_10-00-00")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"kind":"web"#.utf8).write(to: folder.appending(path: "metadata.json"))
        let listing = try #require(LibraryScanner.listing(of: folder))
        #expect(LibraryScanner.loadEntry(named: folder.lastPathComponent, in: root, listing: listing).status == .saving)
        let later = LibraryScanner.loadEntry(named: folder.lastPathComponent, in: root, listing: listing, now: .now.addingTimeInterval(3600))
        if case .unreadable = later.status {} else { Issue.record("expected unreadable, got \(later.status)") }
    }

    @Test func mapsEventPathsToEntryNames() {
        let names = Library.entryNames(
            for: ["/r/2026-11-27_10-00-00/metadata.json", "/r/2026-11-27_10-05-00", "/other/x", "/r/"],
            under: "/r/"
        )
        #expect(names == ["2026-11-27_10-00-00", "2026-11-27_10-05-00"])
    }
}

@Suite("Favicons")
struct FaviconTests {
    private func entry(json: String, files: [DiskFile]) throws -> InspirationEntry {
        InspirationEntry(
            id: "2026-11-27_10-15-15",
            folderURL: URL(filePath: "/tmp/2026-11-27_10-15-15", directoryHint: .isDirectory),
            status: .ready,
            metadata: try JSONDecoder().decode(InspirationMetadata.self, from: Data(json.utf8)),
            diskFiles: files,
            signature: "x"
        )
    }

    @Test func faviconIsNeverContentOrPreview() throws {
        let website = try entry(json: """
        {"kind": "website", "brand": "Stripe Press", "files": [
          {"name": "screenshot-01.png", "role": "screenshot", "type": "image"},
          {"name": "favicon.png", "role": "favicon", "type": "image"}]}
        """, files: [DiskFile(name: "screenshot-01.png", size: 10), DiskFile(name: "favicon.png", size: 10)])
        #expect(website.favicon?.name == "favicon.png")
        #expect(website.previewFile?.name == "screenshot-01.png")
        #expect(!website.contentFiles.contains { $0.name == "favicon.png" })
        #expect(!website.quickLookFiles.contains { $0.name == "favicon.png" })
    }

    @Test func recognisesFaviconWithoutMetadataRole() throws {
        let saving = try entry(json: #"{"kind": "website"}"#, files: [DiskFile(name: "favicon.svg", size: 10)])
        #expect(saving.favicon?.name == "favicon.svg")
        #expect(saving.favicon?.mediaType == .image)
        #expect(saving.previewFile == nil)
    }
}
