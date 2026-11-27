import Foundation

/// The `metadata.json` written by the `/inspiration` skill (schema version 1).
/// Every field is optional: older entries, manual edits and partial writes must still load.
nonisolated struct InspirationMetadata: Decodable, Hashable, Sendable {
    var schemaVersion: Int?
    var savedAt: Date?
    var createdAt: Date?
    var createdAtSource: String?
    var kind: String?
    var platform: String?
    var sourceURL: URL?
    var finalURL: URL?
    var title: String?
    var author: Author?
    var brand: String?
    var text: String?
    var language: String?
    var classification: Classification?
    var dominantColors: [PaletteColor] = []
    var accentColors: [PaletteColor] = []
    var files: [FileInfo] = []
    var posts: [Post] = []
    var page: Page?
    var capture: [String: JSONValue] = [:]
    var notes: String?
    var warnings: [String] = []

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case savedAt = "saved_at"
        case createdAt = "created_at"
        case createdAtSource = "created_at_source"
        case kind, platform
        case sourceURL = "source_url"
        case finalURL = "final_url"
        case title, author, brand, text, language, classification
        case dominantColors = "dominant_colors"
        case accentColors = "accent_colors"
        case files, posts, page, capture, notes, warnings
    }

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = c.lenientInt(forKey: .schemaVersion)
        savedAt = c.lenientDate(forKey: .savedAt)
        createdAt = c.lenientDate(forKey: .createdAt)
        createdAtSource = c.lenientString(forKey: .createdAtSource)
        kind = c.lenientString(forKey: .kind)?.lowercased()
        platform = c.lenientString(forKey: .platform)?.lowercased()
        sourceURL = c.lenientURL(forKey: .sourceURL)
        finalURL = c.lenientURL(forKey: .finalURL)
        title = c.lenientString(forKey: .title)
        author = c.lenient(Author.self, forKey: .author).flatMap { $0.isEmpty ? nil : $0 }
        brand = c.lenientString(forKey: .brand)
        text = c.lenientString(forKey: .text)
        language = c.lenientString(forKey: .language)
        classification = c.lenient(Classification.self, forKey: .classification)
        dominantColors = c.lenientArray(PaletteColor.self, forKey: .dominantColors)
        accentColors = c.lenientArray(PaletteColor.self, forKey: .accentColors)
        files = c.lenientArray(FileInfo.self, forKey: .files)
        posts = c.lenientArray(Post.self, forKey: .posts)
        page = c.lenient(Page.self, forKey: .page)
        capture = c.lenient([String: JSONValue].self, forKey: .capture) ?? [:]
        notes = c.lenientString(forKey: .notes)
            ?? c.lenient(JSONValue.self, forKey: .notes).map(\.displayText).flatMap { $0.isEmpty ? nil : $0 }
        warnings = c.lenientArray(JSONValue.self, forKey: .warnings)
            .map(\.displayText)
            .filter { !$0.isEmpty }
        if warnings.isEmpty, let single = c.lenientString(forKey: .warnings) {
            warnings = [single]
        }
    }
}

nonisolated extension InspirationMetadata {
    struct Author: Decodable, Hashable, Sendable {
        var name: String?
        var handle: String?
        var url: URL?

        private enum CodingKeys: String, CodingKey { case name, handle, url }

        init(name: String? = nil, handle: String? = nil, url: URL? = nil) {
            self.name = name
            self.handle = handle
            self.url = url
        }

        init(from decoder: any Decoder) throws {
            if let single = try? decoder.singleValueContainer().decode(String.self) {
                name = single
                return
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = c.lenientString(forKey: .name)
            handle = c.lenientString(forKey: .handle).map { $0.hasPrefix("@") ? String($0.dropFirst()) : $0 }
            url = c.lenientURL(forKey: .url)
        }

        var isEmpty: Bool { name == nil && handle == nil && url == nil }

        var displayName: String? {
            switch (name, handle) {
            case let (name?, handle?) where name.caseInsensitiveCompare(handle) != .orderedSame:
                "\(name) (@\(handle))"
            case let (name?, _): name
            case let (nil, handle?): "@\(handle)"
            case (nil, nil): nil
            }
        }
    }

    struct Classification: Decodable, Hashable, Sendable {
        var short: String?
        var long: String?
        var tags: [String] = []

        private enum CodingKeys: String, CodingKey { case short, long, tags }

        init(short: String? = nil, long: String? = nil, tags: [String] = []) {
            self.short = short
            self.long = long
            self.tags = tags
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            short = c.lenientString(forKey: .short)
            long = c.lenientString(forKey: .long)
            var seen = Set<String>()
            tags = c.lenientStrings(forKey: .tags)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { seen.insert($0.lowercased()).inserted }
        }
    }

    struct PaletteColor: Decodable, Hashable, Sendable {
        var red: Double
        var green: Double
        var blue: Double
        var share: Double?

        private enum CodingKeys: String, CodingKey { case hex, rgb, share }

        init(red: Double, green: Double, blue: Double, share: Double? = nil) {
            self.red = red
            self.green = green
            self.blue = blue
            self.share = share
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            share = c.lenientDouble(forKey: .share)
            let rgb = c.lenientArray(Double.self, forKey: .rgb)
            if let hex = c.lenientString(forKey: .hex), let parsed = Self.parseHex(hex) {
                (red, green, blue) = parsed
            } else if rgb.count >= 3 {
                red = Self.clamp(rgb[0] / 255)
                green = Self.clamp(rgb[1] / 255)
                blue = Self.clamp(rgb[2] / 255)
            } else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "Color without rgb or hex"))
            }
        }

        var hex: String {
            String(format: "#%02x%02x%02x", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
        }

        var family: ColorFamily { ColorFamily.classify(red: red, green: green, blue: blue) }

        static func parseHex(_ string: String) -> (Double, Double, Double)? {
            var hex = string.trimmingCharacters(in: .whitespaces)
            if hex.hasPrefix("#") { hex.removeFirst() }
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
            return (
                Double((value >> 16) & 0xFF) / 255,
                Double((value >> 8) & 0xFF) / 255,
                Double(value & 0xFF) / 255
            )
        }

        private static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }
    }

    struct FileInfo: Decodable, Hashable, Sendable {
        var name: String
        var role: String?
        var type: String?
        var bytes: Int?
        var width: Int?
        var height: Int?
        var durationSeconds: Double?
        var codec: String?
        var hasAudio: Bool?

        private enum CodingKeys: String, CodingKey {
            case name, role, type, bytes, width, height, codec
            case durationSeconds = "duration_s"
            case hasAudio = "has_audio"
        }

        init(name: String, role: String? = nil, type: String? = nil, bytes: Int? = nil, width: Int? = nil,
             height: Int? = nil, durationSeconds: Double? = nil, codec: String? = nil, hasAudio: Bool? = nil) {
            self.name = name
            self.role = role
            self.type = type
            self.bytes = bytes
            self.width = width
            self.height = height
            self.durationSeconds = durationSeconds
            self.codec = codec
            self.hasAudio = hasAudio
        }

        init(from decoder: any Decoder) throws {
            if let single = try? decoder.singleValueContainer().decode(String.self) {
                self.init(name: single)
                return
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let name = c.lenientString(forKey: .name) else {
                throw DecodingError.keyNotFound(CodingKeys.name, .init(codingPath: c.codingPath, debugDescription: "File without name"))
            }
            self.init(
                name: name,
                role: c.lenientString(forKey: .role)?.lowercased(),
                type: c.lenientString(forKey: .type)?.lowercased(),
                bytes: c.lenientInt(forKey: .bytes),
                width: c.lenientInt(forKey: .width),
                height: c.lenientInt(forKey: .height),
                durationSeconds: c.lenientDouble(forKey: .durationSeconds),
                codec: c.lenientString(forKey: .codec),
                hasAudio: c.lenientBool(forKey: .hasAudio)
            )
        }
    }

    struct Post: Decodable, Hashable, Sendable {
        var url: URL?
        var id: String?
        var createdAt: Date?
        var author: Author?
        var text: String?
        var files: [String] = []

        private enum CodingKeys: String, CodingKey {
            case url, id, author, text, files
            case createdAt = "created_at"
        }

        init(url: URL? = nil, text: String? = nil, files: [String] = []) {
            self.url = url
            self.text = text
            self.files = files
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            url = c.lenientURL(forKey: .url)
            id = c.lenientString(forKey: .id)
            createdAt = c.lenientDate(forKey: .createdAt)
            author = c.lenient(Author.self, forKey: .author).flatMap { $0.isEmpty ? nil : $0 }
            text = c.lenientString(forKey: .text)
            files = c.lenientArray(FileInfo.self, forKey: .files).map(\.name)
        }
    }

    struct Page: Decodable, Hashable, Sendable {
        var title: String?
        var description: String?
        var siteName: String?
        var ogTitle: String?
        var ogImage: URL?
        var canonical: URL?
        var language: String?
        var themeColor: String?
        var generator: String?
        var published: String?
        var author: String?
        var fontStacks: [String] = []
        var webfonts: [String] = []

        private enum CodingKeys: String, CodingKey {
            case title, description, canonical, generator, published, author, webfonts
            case siteName = "site_name"
            case ogTitle = "og_title"
            case ogImage = "og_image"
            case language = "lang"
            case themeColor = "theme_color"
            case fontStacks = "font_stacks"
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = c.lenientString(forKey: .title)
            description = c.lenientString(forKey: .description)
            siteName = c.lenientString(forKey: .siteName)
            ogTitle = c.lenientString(forKey: .ogTitle)
            ogImage = c.lenientURL(forKey: .ogImage)
            canonical = c.lenientURL(forKey: .canonical)
            language = c.lenientString(forKey: .language)
            themeColor = c.lenientString(forKey: .themeColor)
            generator = c.lenientString(forKey: .generator)
            published = c.lenientString(forKey: .published)
            author = c.lenientString(forKey: .author)
            fontStacks = c.lenientStrings(forKey: .fontStacks)
            webfonts = c.lenientStrings(forKey: .webfonts)
        }
    }
}
