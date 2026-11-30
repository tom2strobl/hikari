import Foundation
import UniformTypeIdentifiers

nonisolated enum EntryKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case socialPost = "social_post"
    case website
    case file

    var id: String { rawValue }

    var title: String {
        switch self {
        case .socialPost: "Social Post"
        case .website: "Website"
        case .file: "Datei"
        }
    }

    var pluralTitle: String {
        switch self {
        case .socialPost: "Social Posts"
        case .website: "Websites"
        case .file: "Dateien"
        }
    }

    var systemImage: String {
        switch self {
        case .socialPost: "text.bubble"
        case .website: "globe"
        case .file: "doc"
        }
    }
}

nonisolated enum Platform: String, CaseIterable, Identifiable, Hashable, Sendable {
    case x, instagram, threads, linkedin

    var id: String { rawValue }

    init?(metadataValue: String?) {
        guard let value = metadataValue?.lowercased() else { return nil }
        switch value {
        case "x", "twitter": self = .x
        case "instagram": self = .instagram
        case "threads": self = .threads
        case "linkedin": self = .linkedin
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .x: "X"
        case .instagram: "Instagram"
        case .threads: "Threads"
        case .linkedin: "LinkedIn"
        }
    }
}

nonisolated enum FileRole: String, Hashable, Sendable {
    case media, screenshot, screencast, linkCard = "link-card", original, favicon, other

    var title: String {
        switch self {
        case .media: "Medium"
        case .screenshot: "Screenshot"
        case .screencast: "Screencast"
        case .linkCard: "Link-Vorschau"
        case .original: "Original"
        case .favicon: "Favicon"
        case .other: "Datei"
        }
    }
}

nonisolated enum MediaType: String, Hashable, Sendable {
    case image, video, other

    init(metadataValue: String?, fileName: String) {
        switch metadataValue {
        case "image": self = .image
        case "video": self = .video
        default:
            let type = UTType(filenameExtension: (fileName as NSString).pathExtension)
            if type?.conforms(to: .image) == true {
                self = .image
            } else if type?.conforms(to: .movie) == true || type?.conforms(to: .video) == true {
                self = .video
            } else {
                self = .other
            }
        }
    }
}

/// What the scanner found on disk for one file.
nonisolated struct DiskFile: Hashable, Sendable {
    var name: String
    var size: Int
    var modificationDate: Date?
}

nonisolated struct EntryFile: Identifiable, Hashable, Sendable {
    var name: String
    var url: URL
    var role: FileRole
    var mediaType: MediaType
    var bytes: Int?
    var width: Int?
    var height: Int?
    var duration: Double?
    var codec: String?
    var hasAudio: Bool?
    /// False while Dropbox has not delivered the file yet.
    var isAvailable: Bool
    var modificationDate: Date?

    var id: String { name }

    var aspectRatio: Double? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        return Double(width) / Double(height)
    }

    /// Changes whenever the file on disk changes, so caches and view tasks refresh.
    var cacheKey: String {
        "\(url.path)|\(isAvailable)|\(bytes ?? 0)|\(modificationDate?.timeIntervalSince1970 ?? 0)"
    }

    var dimensionsText: String? {
        guard let width, let height else { return nil }
        return "\(width) × \(height)"
    }

    var durationText: String? {
        guard let duration, duration > 0 else { return nil }
        return Duration.seconds(duration).formatted(.time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

nonisolated struct InspirationEntry: Identifiable, Sendable {
    nonisolated enum Status: Hashable, Sendable {
        case ready
        /// The skill is still writing the folder (no or incomplete `metadata.json`).
        case saving
        case unreadable(String)
    }

    let id: String
    let folderURL: URL
    let status: Status
    let metadata: InspirationMetadata?
    let files: [EntryFile]
    let folderDate: Date?
    /// Fingerprint of the folder contents; equal fingerprints mean nothing changed.
    let signature: String
    let searchText: String
    let tagSet: Set<String>
    let colorFamilies: Set<ColorFamily>

    init(id: String, folderURL: URL, status: Status, metadata: InspirationMetadata?, diskFiles: [DiskFile], signature: String) {
        self.id = id
        self.folderURL = folderURL
        self.status = status
        self.metadata = metadata
        self.folderDate = LibraryScanner.folderDate(from: id)
        self.signature = signature
        self.files = Self.mergeFiles(metadata: metadata, diskFiles: diskFiles, folderURL: folderURL)
        self.tagSet = Set((metadata?.classification?.tags ?? []).map { $0.lowercased() })
        self.colorFamilies = Self.colorFamilies(for: metadata)
        self.searchText = Self.searchText(for: metadata, id: id)
    }

    // MARK: Derived values

    var kind: EntryKind? {
        if let kind = metadata?.kind.flatMap(EntryKind.init(rawValue:)) { return kind }
        if platform != nil { return .socialPost }
        return nil
    }

    var platform: Platform? { Platform(metadataValue: metadata?.platform) }

    var isReady: Bool { status == .ready }

    var displayTitle: String {
        if let title = metadata?.title { return title }
        if let title = metadata?.page?.title { return title }
        if let host = sourceURL?.host() { return host }
        switch status {
        case .saving: return "Wird gespeichert …"
        case .unreadable: return "Unlesbarer Eintrag"
        case .ready: return files.first?.name ?? id
        }
    }

    var summary: String? { metadata?.classification?.short }
    var longDescription: String? { metadata?.classification?.long }
    var tags: [String] { metadata?.classification?.tags ?? [] }
    var author: InspirationMetadata.Author? { metadata?.author }
    var brand: String? { metadata?.brand }
    var sourceURL: URL? { metadata?.sourceURL ?? metadata?.finalURL }
    var dominantColors: [InspirationMetadata.PaletteColor] { metadata?.dominantColors ?? [] }
    var accentColors: [InspirationMetadata.PaletteColor] { metadata?.accentColors ?? [] }

    var savedAt: Date { metadata?.savedAt ?? folderDate ?? .distantPast }
    var createdAt: Date? { metadata?.createdAt }

    // Non-optional sort keys for `Table` columns.
    var createdSortDate: Date { createdAt ?? savedAt }
    var kindTitle: String { kind?.title ?? "" }
    var platformTitle: String { platform?.title ?? "" }
    var authorTitle: String { author?.displayName ?? "" }
    var brandTitle: String { brand ?? "" }
    var colorSortKey: Double {
        let chromatic = dominantColors.first { ![.black, .gray, .white].contains($0.family) }
        guard let color = chromatic else { return 400 }
        return Double(ColorFamily.allCases.firstIndex(of: color.family) ?? 0)
    }

    var byline: String {
        var parts: [String] = []
        if let name = author?.name ?? author?.handle.map({ "@\($0)" }) { parts.append(name) }
        if let brand, brand != author?.name { parts.append(brand) }
        if parts.isEmpty, let host = sourceURL?.host() { parts.append(host.replacingOccurrences(of: "www.", with: "")) }
        return parts.joined(separator: " · ")
    }

    var mediaFiles: [EntryFile] { files.filter { $0.role == .media || $0.role == .original || $0.role == .other } }
    var screenshots: [EntryFile] { files.filter { $0.role == .screenshot } }
    var screencasts: [EntryFile] { files.filter { $0.role == .screencast } }
    var linkCards: [EntryFile] { files.filter { $0.role == .linkCard } }

    /// The file the grid uses for its preview: the first image or video frame of the post,
    /// the first screenshot of a website, then link previews and screencasts.
    var previewFile: EntryFile? {
        let visual = contentFiles.filter { $0.mediaType != .other || $0.role == .original }
        let order: [(EntryFile) -> Bool] = [
            { ($0.role == .media || $0.role == .original) && $0.mediaType != .other },
            { $0.role == .screenshot },
            { $0.role == .linkCard },
            { $0.role == .screencast },
            { $0.role == .original },
            { _ in true },
        ]
        for predicate in order {
            if let match = visual.first(where: { $0.isAvailable && predicate($0) }) { return match }
        }
        for predicate in order {
            if let match = visual.first(where: predicate) { return match }
        }
        return contentFiles.first
    }

    /// Files in the order Quick Look should page through them.
    var quickLookFiles: [EntryFile] {
        let ordered = mediaFiles + screenshots + screencasts + linkCards
        return ordered.filter(\.isAvailable)
    }

    var mediaCountText: String? {
        let count = mediaFiles.count + screenshots.count
        return count > 1 ? "\(count)" : nil
    }

    func file(named name: String) -> EntryFile? { files.first { $0.name == name } }

    /// Everything except the site icon, which belongs to the brand rather than to the content.
    var contentFiles: [EntryFile] { files.filter { $0.role != .favicon } }

    /// The website's icon, saved by the skill as `favicon.png` or `favicon.svg`.
    var favicon: EntryFile? { files.first { $0.role == .favicon && $0.isAvailable } }

    // MARK: Building

    private static func mergeFiles(metadata: InspirationMetadata?, diskFiles: [DiskFile], folderURL: URL) -> [EntryFile] {
        let disk = Dictionary(diskFiles.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var result: [EntryFile] = []

        for info in metadata?.files ?? [] {
            let name = info.name
            guard isSafeFileName(name), seen.insert(name).inserted else { continue }
            let onDisk = disk[name]
            result.append(EntryFile(
                name: name,
                url: folderURL.appending(path: name, directoryHint: .notDirectory),
                role: info.role.flatMap(FileRole.init(rawValue:)) ?? inferredRole(for: name, kind: metadata?.kind),
                mediaType: MediaType(metadataValue: info.type, fileName: name),
                bytes: info.bytes ?? onDisk?.size,
                width: info.width,
                height: info.height,
                duration: info.durationSeconds,
                codec: info.codec,
                hasAudio: info.hasAudio,
                isAvailable: (onDisk?.size ?? 0) > 0,
                modificationDate: onDisk?.modificationDate
            ))
        }

        for file in diskFiles.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
        where !seen.contains(file.name) && file.name != LibraryScanner.metadataFileName && !file.name.hasPrefix(".") {
            result.append(EntryFile(
                name: file.name,
                url: folderURL.appending(path: file.name, directoryHint: .notDirectory),
                role: inferredRole(for: file.name, kind: metadata?.kind),
                mediaType: MediaType(metadataValue: nil, fileName: file.name),
                bytes: file.size,
                isAvailable: file.size > 0,
                modificationDate: file.modificationDate
            ))
        }
        return result
    }

    private static func isSafeFileName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && name != "." && name != ".." && name != LibraryScanner.metadataFileName
    }

    private static func inferredRole(for name: String, kind: String?) -> FileRole {
        let lowered = name.lowercased()
        if lowered == "favicon.png" || lowered == "favicon.svg" { return .favicon }
        if lowered.hasPrefix("screenshot") { return .screenshot }
        if lowered.hasPrefix("screencast") { return .screencast }
        if kind == EntryKind.file.rawValue { return .original }
        return .media
    }

    private static func colorFamilies(for metadata: InspirationMetadata?) -> Set<ColorFamily> {
        guard let metadata else { return [] }
        var families = Set(metadata.accentColors.map(\.family))
        for color in metadata.dominantColors where (color.share ?? 1) >= 0.04 {
            families.insert(color.family)
        }
        return families
    }

    private static func searchText(for metadata: InspirationMetadata?, id: String) -> String {
        guard let metadata else { return SearchFolding.fold(id) }
        var parts: [String?] = [
            metadata.title,
            metadata.classification?.short,
            metadata.classification?.long,
            metadata.author?.name,
            metadata.author?.handle,
            metadata.author?.handle.map { "@\($0)" },
            metadata.brand,
            metadata.text,
            metadata.sourceURL?.absoluteString,
            metadata.finalURL?.absoluteString,
            metadata.page?.title,
            metadata.page?.description,
            metadata.notes,
            id,
        ]
        for tag in metadata.classification?.tags ?? [] {
            parts.append(tag)
            parts.append(tag.replacingOccurrences(of: "-", with: " "))
        }
        for post in metadata.posts {
            parts.append(post.text)
            parts.append(post.url?.absoluteString)
        }
        parts.append(contentsOf: metadata.page?.webfonts ?? [])
        return SearchFolding.fold(parts.compactMap(\.self).joined(separator: "\n"))
    }
}

nonisolated extension InspirationEntry: Hashable {
    static func == (lhs: InspirationEntry, rhs: InspirationEntry) -> Bool {
        lhs.id == rhs.id && lhs.signature == rhs.signature && lhs.status == rhs.status
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(signature)
    }
}

nonisolated enum SearchFolding {
    static func fold(_ string: String) -> String {
        string.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "ß", with: "ss")
    }
}
