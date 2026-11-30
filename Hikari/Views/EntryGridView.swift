import SwiftUI

struct EntryGridView: View {
    @Bindable var browser: BrowserModel
    let entries: [InspirationEntry]
    let thumbnailSize: Double

    @State private var width: CGFloat = 900
    @State private var position = ScrollPosition(idType: InspirationEntry.ID.self)
    @State private var anchorID: InspirationEntry.ID?
    @FocusState private var isFocused: Bool

    private let spacing: CGFloat = 18
    private let padding: CGFloat = 20

    private var columnCount: Int {
        max(1, Int((width - padding * 2 + spacing) / (thumbnailSize + spacing)))
    }

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: columnCount)

        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: spacing + 6) {
                ForEach(entries) { entry in
                    EntryCard(entry: entry, isSelected: browser.selection.contains(entry.id))
                        .id(entry.id)
                        .draggable(containerItemID: entry.id)
                        .onTapGesture(count: 2) { browser.open(entry.id) }
                        .simultaneousGesture(TapGesture().onEnded { select(entry.id) })
                        .contextMenu { EntryContextMenu(browser: browser, entries: contextEntries(for: entry)) }
                        .accessibilityAction { browser.open(entry.id) }
                        .accessibilityAction(named: "Quick Look") {
                            browser.selection = [entry.id]
                            browser.toggleQuickLook()
                        }
                }
            }
            .scrollTargetLayout()
            // Dragging a selected card takes the whole selection along (into a collection,
            // or as files into Finder and other apps).
            .dragContainer(for: EntryDragItem.self, itemID: \.id) { ids in
                ids.compactMap { browser.library.entry(id: $0).map(EntryDragItem.init) }
            }
            .dragContainerSelection(entries.map(\.id).filter { browser.selection.contains($0) })
            // Gather several dragged cards into a stack under the pointer instead of keeping
            // their grid offsets, which made them drift while scaling down.
            .dragPreviewsFormation(.stack)
            .padding(padding)
        }
        .scrollPosition($position)
        .background {
            Color.clear
                .contentShape(.rect)
                .onTapGesture {
                    browser.selection = []
                    isFocused = true
                }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .focusable(interactions: .edit)
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            guard press.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .ignored }
            let direction: MoveCommandDirection = switch press.key {
            case .leftArrow: .left
            case .rightArrow: .right
            case .upArrow: .up
            default: .down
            }
            move(direction, extending: press.modifiers.contains(.shift))
            return .handled
        }
        .onKeyPress(.space) {
            browser.toggleQuickLook()
            return .handled
        }
        .onKeyPress(.return) {
            browser.openSelection()
            return .handled
        }
        .onKeyPress(keys: ["a"]) { press in
            guard press.modifiers == .command else { return .ignored }
            browser.selection = Set(entries.map(\.id))
            return .handled
        }
        .onCopyCommand { browser.itemProviders() }
        .onAppear {
            if !browser.isSearchFieldFocused { isFocused = true }
            if let id = browser.selection.first { position.scrollTo(id: id) }
        }
        .accessibilityLabel("Einträge")
    }

    private func contextEntries(for entry: InspirationEntry) -> [InspirationEntry] {
        browser.selection.contains(entry.id) ? entries.filter { browser.selection.contains($0.id) } : [entry]
    }

    private func select(_ id: InspirationEntry.ID) {
        isFocused = true
        let modifiers = NSEvent.modifierFlags
        if modifiers.contains(.command) {
            if browser.selection.contains(id) {
                browser.selection.remove(id)
            } else {
                browser.selection.insert(id)
            }
            anchorID = id
        } else if modifiers.contains(.shift), let anchorID,
                  let from = entries.firstIndex(where: { $0.id == anchorID }),
                  let to = entries.firstIndex(where: { $0.id == id }) {
            browser.selection = Set(entries[min(from, to)...max(from, to)].map(\.id))
        } else {
            browser.selection = [id]
            anchorID = id
        }
    }

    private func move(_ direction: MoveCommandDirection, extending: Bool = false) {
        guard !entries.isEmpty else { return }
        let currentIndex = anchorID.flatMap { id in entries.firstIndex { $0.id == id } }
            ?? entries.firstIndex { browser.selection.contains($0.id) }
        let next: Int
        if let currentIndex {
            switch direction {
            case .left: next = currentIndex - 1
            case .right: next = currentIndex + 1
            case .up: next = currentIndex - columnCount
            case .down: next = currentIndex + columnCount
            @unknown default: next = currentIndex
            }
        } else {
            next = 0
        }
        let clamped = min(max(next, 0), entries.count - 1)
        let id = entries[clamped].id
        if extending {
            browser.selection.insert(id)
        } else {
            browser.selection = [id]
        }
        anchorID = id
        withAnimation(.easeOut(duration: 0.15)) { position.scrollTo(id: id) }
    }
}

struct EntryCard: View {
    let entry: InspirationEntry
    let isSelected: Bool

    @State private var scrubFraction: Double?
    @State private var thumbnailWidth: CGFloat = 1

    /// The video behind the card: the preview itself, or a website's screencast.
    private var scrubbableVideo: EntryFile? {
        if let file = entry.previewFile, file.mediaType == .video, file.isAvailable { return file }
        return entry.screencasts.first { $0.isAvailable && $0.mediaType == .video }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            EntryThumbnail(entry: entry)
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay {
                    if let file = scrubbableVideo, let scrubFraction {
                        HoverScrubOverlay(file: file, fraction: scrubFraction)
                            .clipShape(.rect(cornerRadius: 10, style: .continuous))
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { thumbnailWidth = max($0, 1) }
                .onContinuousHover { phase in
                    guard scrubbableVideo != nil else { return }
                    switch phase {
                    case .active(let location):
                        scrubFraction = min(max(location.x / thumbnailWidth, 0), 1)
                    case .ended:
                        scrubFraction = nil
                    }
                }
                .overlay(alignment: .bottomLeading) { kindBadge.padding(7) }
                .overlay(alignment: .bottomTrailing) { mediaBadge.padding(7) }
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 3)
                    }
                }

            if !entry.dominantColors.isEmpty {
                PaletteStrip(colors: entry.dominantColors)
                    .frame(height: 4)
                    .clipShape(.capsule)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.displayTitle)
                    .font(.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(secondaryLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .padding(6)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.accentColor.opacity(0.12))
            }
        }
        .contentShape(.rect(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("Doppelklicken zum Öffnen, Leertaste für Quick Look")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var secondaryLine: String {
        let date = entry.savedAt == .distantPast ? nil : entry.savedAt.formatted(date: .abbreviated, time: .omitted)
        return [entry.byline.isEmpty ? nil : entry.byline, date].compactMap(\.self).joined(separator: " · ")
    }

    private var accessibilityLabel: String {
        var parts = [entry.displayTitle]
        if let kind = entry.kind { parts.append(kind.title) }
        if let platform = entry.platform { parts.append(platform.title) }
        if !entry.byline.isEmpty { parts.append(entry.byline) }
        if entry.status == .saving { parts.append("wird gespeichert") }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder
    private var kindBadge: some View {
        switch entry.status {
        case .saving:
            Label("Wird gespeichert", systemImage: "arrow.down.circle.dotted")
                .badgeStyle()
        case .unreadable:
            Label("Unlesbar", systemImage: "exclamationmark.triangle")
                .badgeStyle()
        case .ready:
            if let platform = entry.platform {
                PlatformLabel(platform: platform).badgeStyle()
            } else if let kind = entry.kind {
                Label(kind.title, systemImage: kind.systemImage).badgeStyle()
            }
        }
    }

    @ViewBuilder
    private var mediaBadge: some View {
        if let preview = entry.previewFile, preview.mediaType == .video, let duration = preview.durationText {
            Label(duration, systemImage: "play.fill").badgeStyle()
        } else if let count = entry.mediaCountText {
            Label(count, systemImage: "square.stack").badgeStyle()
        }
    }
}

private extension View {
    func badgeStyle() -> some View {
        self
            .labelStyle(.titleAndIcon)
            .font(.caption.weight(.semibold))
            .imageScale(.small)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .glassEffect(.regular, in: .capsule)
    }
}

struct EntryContextMenu: View {
    let browser: BrowserModel
    let entries: [InspirationEntry]

    var body: some View {
        if entries.count == 1, let entry = entries.first {
            Button("Öffnen") { browser.open(entry.id) }
            Button("Quick Look") {
                browser.selection = [entry.id]
                browser.toggleQuickLook()
            }
            Divider()
        }
        if entries.contains(where: { $0.sourceURL != nil }) {
            Button("Quelle im Browser öffnen") { browser.openSource(of: entries) }
        }
        Button("Im Finder zeigen") { browser.revealInFinder(entries) }
        Divider()
        CollectionMenuItems(browser: browser, entries: entries)
        Divider()
        Button("Kopieren") { Clipboard.copy(entries: entries) }
        Button("Als Text kopieren") { Clipboard.copy(text: Clipboard.summary(for: entries)) }
        if entries.contains(where: { $0.sourceURL != nil }) {
            Button("Link kopieren") { browser.copyLinks(entries) }
        }
        Button(entries.count == 1 ? "Ordnerpfad kopieren" : "Ordnerpfade kopieren") {
            Clipboard.copy(text: entries.map { $0.folderURL.path(percentEncoded: false) }.joined(separator: "\n"))
        }
    }
}
