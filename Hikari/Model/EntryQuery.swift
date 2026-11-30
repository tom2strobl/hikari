import Foundation

nonisolated enum LibraryScope: Hashable, Sendable {
    case all
    case kind(EntryKind)
    case platform(Platform)
    case brand(String)
    case collection(InspirationCollection.ID)
    case saving

    var title: String {
        switch self {
        case .all: "Alle Einträge"
        case .kind(let kind): kind.pluralTitle
        case .platform(let platform): platform.title
        case .brand(let brand): brand
        case .collection: "Collection"
        case .saving: "Wird gespeichert"
        }
    }
}

nonisolated enum SearchToken: Hashable, Identifiable, Sendable {
    case tag(String)
    case color(ColorFamily)

    var id: String {
        switch self {
        case .tag(let tag): "tag:\(tag.lowercased())"
        case .color(let color): "color:\(color.rawValue)"
        }
    }

    var title: String {
        switch self {
        case .tag(let tag): tag
        case .color(let color): color.title
        }
    }

    var systemImage: String {
        switch self {
        case .tag: "tag"
        case .color: "circle.fill"
        }
    }
}

/// Scope, free text and tokens combined. All words and all tokens must match.
nonisolated struct EntryQuery: Sendable {
    var scope: LibraryScope = .all
    var text: String = ""
    var tokens: [SearchToken] = []
    /// The entry folder names of the selected collection, when `scope` is a collection.
    var collectionItems: Set<String> = []

    var isFiltering: Bool {
        !words.isEmpty || !tokens.isEmpty
    }

    var words: [String] {
        SearchFolding.fold(text)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
    }

    func matches(_ entry: InspirationEntry) -> Bool {
        matches(entry, needles: needles)
    }

    func filter(_ entries: [InspirationEntry]) -> [InspirationEntry] {
        let needles = needles
        return entries.filter { matches($0, needles: needles) }
    }

    /// The folded search words as UTF-8, searched byte-wise in the folded search text. Both sides
    /// are folded the same way, so this finds what `String.contains` finds, about 25 times faster.
    private var needles: [[UInt8]] { words.map { Array($0.utf8) } }

    private func matches(_ entry: InspirationEntry, needles: [[UInt8]]) -> Bool {
        switch scope {
        case .all:
            // Folders that are still being written only show up while nothing is filtered.
            if !entry.isReady && (!needles.isEmpty || !tokens.isEmpty) { return false }
        case .kind(let kind):
            guard entry.isReady, entry.kind == kind else { return false }
        case .platform(let platform):
            guard entry.isReady, entry.platform == platform else { return false }
        case .brand(let brand):
            guard entry.isReady, entry.brand?.caseInsensitiveCompare(brand) == .orderedSame else { return false }
        case .collection:
            guard entry.isReady, collectionItems.contains(entry.id) else { return false }
        case .saving:
            return !entry.isReady
        }

        for token in tokens {
            switch token {
            case .tag(let tag):
                guard entry.tagSet.contains(tag.lowercased()) else { return false }
            case .color(let color):
                guard entry.colorFamilies.contains(color) else { return false }
            }
        }
        guard !needles.isEmpty else { return true }
        var haystack = entry.searchText
        return haystack.withUTF8 { text in
            needles.allSatisfy { needle in
                needle.withUnsafeBufferPointer { memmem(text.baseAddress, text.count, $0.baseAddress, $0.count) != nil }
            }
        }
    }
}

nonisolated enum SortField: String, CaseIterable, Identifiable, Sendable {
    case saved, created, title, kind, platform, author, brand, color

    var id: String { rawValue }

    var title: String {
        switch self {
        case .saved: "Gespeichert"
        case .created: "Erstellt"
        case .title: "Titel"
        case .kind: "Art"
        case .platform: "Plattform"
        case .author: "Autor"
        case .brand: "Brand"
        case .color: "Farbe"
        }
    }

    /// Fields offered in the toolbar sort menu; the table can sort by every field.
    static let menuFields: [SortField] = [.saved, .created, .title, .color]

    var comparator: (InspirationEntry, InspirationEntry) -> ComparisonResult {
        switch self {
        case .saved: { compare($0.savedAt, $1.savedAt) }
        case .created: { compare($0.createdSortDate, $1.createdSortDate) }
        case .title: { $0.displayTitle.localizedStandardCompare($1.displayTitle) }
        case .kind: { $0.kindTitle.localizedStandardCompare($1.kindTitle) }
        case .platform: { $0.platformTitle.localizedStandardCompare($1.platformTitle) }
        case .author: { $0.authorTitle.localizedStandardCompare($1.authorTitle) }
        case .brand: { $0.brandTitle.localizedStandardCompare($1.brandTitle) }
        case .color: { compare($0.colorSortKey, $1.colorSortKey) }
        }
    }

    func sort(_ entries: [InspirationEntry], ascending: Bool) -> [InspirationEntry] {
        let comparator = comparator
        return entries.sorted { lhs, rhs in
            var result = comparator(lhs, rhs)
            if result == .orderedSame { result = compare(lhs.savedAt, rhs.savedAt) }
            if result == .orderedSame { result = compare(lhs.id, rhs.id) }
            return ascending ? result == .orderedAscending : result == .orderedDescending
        }
    }
}

nonisolated private func compare<T: Comparable>(_ lhs: T, _ rhs: T) -> ComparisonResult {
    lhs < rhs ? .orderedAscending : (lhs > rhs ? .orderedDescending : .orderedSame)
}
