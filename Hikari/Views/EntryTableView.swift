import SwiftUI

struct EntryTableView: View {
    @Bindable var browser: BrowserModel
    let entries: [InspirationEntry]

    var body: some View {
        Table(of: InspirationEntry.self, selection: $browser.selection, sortOrder: sortOrder) {
            TableColumn("Titel", value: \.displayTitle) { entry in
                HStack(spacing: 10) {
                    EntryThumbnail(entry: entry, cornerRadius: 5)
                        .frame(width: 56, height: 42)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.displayTitle)
                            .lineLimit(1)
                        if let summary = entry.summary {
                            Text(summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            }
            .width(min: 260, ideal: 420)

            TableColumn("Art", value: \.kindTitle) { entry in
                Text(entry.status == .saving ? "Wird gespeichert" : entry.kindTitle)
            }
            .width(min: 70, ideal: 90)

            TableColumn("Plattform", value: \.platformTitle)
                .width(min: 60, ideal: 80)

            TableColumn("Autor", value: \.authorTitle)
                .width(min: 80, ideal: 150)

            TableColumn("Brand", value: \.brandTitle)
                .width(min: 60, ideal: 110)

            TableColumn("Farben", value: \.colorSortKey) { entry in
                PaletteStrip(colors: entry.dominantColors)
                    .frame(height: 10)
                    .clipShape(.capsule)
            }
            .width(min: 50, ideal: 80)

            TableColumn("Erstellt", value: \.createdSortDate) { entry in
                if let created = entry.createdAt {
                    Text(created.formatted(date: .abbreviated, time: .omitted))
                }
            }
            .width(min: 80, ideal: 100)

            TableColumn("Gespeichert", value: \.savedAt) { entry in
                Text(entry.savedAt.formatted(date: .abbreviated, time: .shortened))
            }
            .width(min: 100, ideal: 140)
        } rows: {
            ForEach(entries) { entry in
                TableRow(entry)
                    .draggable(EntryDragItem(entry: entry))
            }
        }
        .contextMenu(forSelectionType: InspirationEntry.ID.self) { ids in
            EntryContextMenu(browser: browser, entries: entries.filter { ids.contains($0.id) })
        } primaryAction: { ids in
            if let id = entries.first(where: { ids.contains($0.id) })?.id { browser.open(id) }
        }
        .onKeyPress(.space) {
            browser.toggleQuickLook()
            return .handled
        }
        .onCopyCommand { browser.itemProviders() }
    }

    private var sortOrder: Binding<[KeyPathComparator<InspirationEntry>]> {
        Binding {
            let order: SortOrder = browser.sortAscending ? .forward : .reverse
            return [Self.comparator(for: browser.sortField, order: order)]
        } set: { newValue in
            guard let first = newValue.first else { return }
            browser.sortField = Self.field(for: first.keyPath) ?? .saved
            browser.sortAscending = first.order == .forward
        }
    }

    private static func comparator(for field: SortField, order: SortOrder) -> KeyPathComparator<InspirationEntry> {
        switch field {
        case .saved: KeyPathComparator(\.savedAt, order: order)
        case .created: KeyPathComparator(\.createdSortDate, order: order)
        case .title: KeyPathComparator(\.displayTitle, order: order)
        case .kind: KeyPathComparator(\.kindTitle, order: order)
        case .platform: KeyPathComparator(\.platformTitle, order: order)
        case .author: KeyPathComparator(\.authorTitle, order: order)
        case .brand: KeyPathComparator(\.brandTitle, order: order)
        case .color: KeyPathComparator(\.colorSortKey, order: order)
        }
    }

    private static func field(for keyPath: PartialKeyPath<InspirationEntry>) -> SortField? {
        switch keyPath {
        case \InspirationEntry.savedAt: .saved
        case \InspirationEntry.createdSortDate: .created
        case \InspirationEntry.displayTitle: .title
        case \InspirationEntry.kindTitle: .kind
        case \InspirationEntry.platformTitle: .platform
        case \InspirationEntry.authorTitle: .author
        case \InspirationEntry.brandTitle: .brand
        case \InspirationEntry.colorSortKey: .color
        default: nil
        }
    }
}
