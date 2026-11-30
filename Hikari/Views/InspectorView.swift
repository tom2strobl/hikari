import SwiftUI

struct InspectorView: View {
    @Bindable var browser: BrowserModel
    @Environment(ImportQueue.self) private var queue

    var body: some View {
        VStack(spacing: 0) {
            Picker("Seitenleiste", selection: $browser.inspectorTab) {
                Text(InspectorTab.info.title).tag(InspectorTab.info)
                Text(queue.activeCount > 0 ? "Import (\(queue.activeCount))" : InspectorTab.importer.title)
                    .tag(InspectorTab.importer)
            }
            .pickerStyle(.tabs)
            .labelsHidden()
            .controlSize(.extraLarge)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            switch browser.inspectorTab {
            case .info:
                info
                    .frame(maxHeight: .infinity)
            case .importer:
                ImportPanel(browser: browser)
            }
        }
    }

    @ViewBuilder
    private var info: some View {
        if let entry = browser.currentEntry {
            EntryInfoView(browser: browser, entry: entry, collection: browser.currentCollection)
                .id(entry.id)
        } else if let collection = browser.currentCollection {
            Form {
                CollectionNotesSection(browser: browser, collectionID: collection.id)
                Section {
                } footer: {
                    Text(browser.selection.count > 1
                         ? "\(browser.selection.count) Einträge ausgewählt. Wähle einen einzelnen Eintrag, um seine Infos zu sehen."
                         : "Wähle einen Eintrag, um Quelle, Farben und Tags zu sehen.")
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        } else if browser.selection.count > 1 {
            SidebarEmptyState(
                title: "\(browser.selection.count) Einträge ausgewählt",
                systemImage: "square.stack",
                message: "Wähle einen einzelnen Eintrag, um seine Infos zu sehen."
            )
        } else {
            SidebarEmptyState(
                title: "Kein Eintrag ausgewählt",
                systemImage: "info.circle",
                message: "Wähle einen Eintrag, um Quelle, Farben und Tags zu sehen."
            )
        }
    }
}

private struct EntryInfoView: View {
    @Bindable var browser: BrowserModel
    let entry: InspirationEntry
    var collection: InspirationCollection?

    var body: some View {
        Form {
            if let collection {
                CollectionNotesSection(browser: browser, collectionID: collection.id)
            }

            Section("Quelle") {
                if let kind = entry.kind { LabeledContent("Art", value: kind.title) }
                if let platform = entry.platform { LabeledContent("Plattform", value: platform.title) }
                if let author = entry.author, let name = author.displayName {
                    LabeledContent("Autor") {
                        if let url = author.url {
                            Link(name, destination: url)
                                .contextMenu {
                                    Button("Name kopieren") { Clipboard.copy(text: name) }
                                    Button("Link kopieren") { Clipboard.copy(urls: [url]) }
                                }
                        } else {
                            Text(name).textSelection(.enabled)
                        }
                    }
                }
                if let brand = entry.brand { LabeledContent("Brand", value: brand) }
                if let language = entry.metadata?.language {
                    LabeledContent("Sprache", value: Locale.current.localizedString(forLanguageCode: language) ?? language)
                }
                if let created = entry.createdAt {
                    LabeledContent("Erstellt", value: created.formatted(date: .long, time: .shortened))
                }
                if entry.savedAt != .distantPast {
                    LabeledContent("Gespeichert", value: entry.savedAt.formatted(date: .long, time: .shortened))
                }
                if let source = entry.metadata?.sourceURL {
                    LinkRow(title: "Quelle", url: source)
                }
                if let final = entry.metadata?.finalURL, final.absoluteString.trimmingSlash != entry.metadata?.sourceURL?.absoluteString.trimmingSlash {
                    LinkRow(title: "Ziel", url: final)
                }
                LabeledContent("Ordner") {
                    Button(entry.id) { browser.revealInFinder([entry]) }
                        .buttonStyle(.link)
                        .help("Im Finder zeigen")
                }
            }

            if !entry.dominantColors.isEmpty || !entry.accentColors.isEmpty {
                Section("Farben") {
                    if !entry.dominantColors.isEmpty {
                        PaletteStrip(colors: entry.dominantColors)
                            .frame(height: 18)
                            .clipShape(.rect(cornerRadius: 4))
                        SwatchGrid(colors: entry.dominantColors)
                    }
                    if !entry.accentColors.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Akzente").font(.caption).foregroundStyle(.secondary)
                            SwatchGrid(colors: entry.accentColors)
                        }
                    }
                }
            }

            if !entry.tags.isEmpty {
                Section("Tags") {
                    FlowLayout(spacing: 6) {
                        ForEach(entry.tags, id: \.self) { tag in
                            Button {
                                browser.filter(byTag: tag)
                            } label: {
                                Text(tag)
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(.quaternary, in: .capsule)
                            }
                            .buttonStyle(.plain)
                            .help("Alle Einträge mit „\(tag)“ zeigen")
                            .contextMenu {
                                Button("Nach diesem Tag filtern") { browser.filter(byTag: tag) }
                                Button("Kopieren") { Clipboard.copy(text: tag) }
                                Button("Alle Tags kopieren") { Clipboard.copy(text: entry.tags.joined(separator: ", ")) }
                            }
                            .accessibilityLabel("Tag \(tag)")
                            .accessibilityHint("Filtert nach diesem Tag")
                        }
                    }
                }
            }

            if !entry.files.isEmpty {
                Section("Dateien") {
                    ForEach(entry.files) { file in
                        FileRow(file: file) { browser.quickLook(file, in: entry) }
                            .contextMenu { MediaContextMenu(file: file, entry: entry, browser: browser) }
                    }
                }
            }

            if let page = entry.metadata?.page {
                Section("Website") {
                    if let title = page.title { LabeledContent("Seitentitel", value: title) }
                    if let description = page.description {
                        LabeledContent("Beschreibung") { Text(description).textSelection(.enabled) }
                    }
                    if !page.webfonts.isEmpty {
                        LabeledContent("Webfonts") { Text(page.webfonts.joined(separator: ", ")).textSelection(.enabled) }
                    }
                    if !page.fontStacks.isEmpty {
                        LabeledContent("Font-Stacks") {
                            Text(page.fontStacks.joined(separator: "\n"))
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                    if let image = page.ogImage { LinkRow(title: "Vorschaubild", url: image) }
                    if let height = entry.metadata?.capture["page_height"]?.displayText {
                        LabeledContent("Seitenhöhe", value: "\(height) px")
                    }
                }
            }

            if let warnings = entry.metadata?.warnings, !warnings.isEmpty {
                Section("Warnungen") {
                    ForEach(warnings, id: \.self) { warning in
                        Label(warning, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            }

            if let long = entry.longDescription ?? entry.summary {
                Section("Beschreibung") {
                    ExpandableText(text: long, lineLimit: 3)
                }
            }

            if let notes = entry.metadata?.notes {
                Section("Notizen") {
                    Text(notes)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct LinkRow: View {
    let title: String
    let url: URL

    var body: some View {
        LabeledContent(title) {
            Link(destination: url) {
                Text(url.absoluteString)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.trailing)
            }
            .help(url.absoluteString)
            .contextMenu {
                Button("Link kopieren") { Clipboard.copy(urls: [url]) }
            }
        }
    }
}

private struct FileRow: View {
    let file: EntryFile
    let onQuickLook: () -> Void

    var body: some View {
        Button(action: onQuickLook) {
            HStack {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(file.name)
                    Text(details)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !file.isAvailable {
                    Image(systemName: "icloud.and.arrow.down")
                        .foregroundStyle(.secondary)
                        .help("Wird noch von Dropbox geladen")
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!file.isAvailable)
        .onDrag { FileDrag.itemProvider(for: file) }
        .accessibilityLabel("\(file.name), \(details)")
        .accessibilityHint(file.isAvailable ? "Quick Look" : "Wird noch von Dropbox geladen")
    }

    private var symbol: String {
        switch file.mediaType {
        case .image: file.role == .screenshot ? "rectangle.on.rectangle" : "photo"
        case .video: file.role == .screencast ? "record.circle" : "film"
        case .other: "doc"
        }
    }

    private var details: String {
        [
            file.role.title,
            file.dimensionsText,
            file.durationText,
            file.bytes.map { $0.formatted(.byteCount(style: .file)) },
        ]
        .compactMap(\.self)
        .joined(separator: " · ")
    }
}

private struct SwatchGrid: View {
    let colors: [InspirationMetadata.PaletteColor]
    @State private var copiedHex: String?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], alignment: .leading, spacing: 10) {
            ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                Button {
                    Clipboard.copy(text: color.hex)
                    copiedHex = color.hex
                } label: {
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(color.color)
                            .frame(height: 30)
                            .overlay {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(.separator, lineWidth: 0.5)
                            }
                        Text(copiedHex == color.hex ? "Kopiert" : color.hex.uppercased())
                            .font(.caption2.monospaced())
                        if let share = color.share {
                            Text(share.formatted(.percent.precision(.fractionLength(0...1))))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help("\(color.family.title): Hex-Wert kopieren")
                .contextMenu {
                    Button("Hex kopieren") { Clipboard.copy(text: color.hex) }
                    Button("RGB kopieren") {
                        Clipboard.copy(text: "rgb(\(Int((color.red * 255).rounded())), \(Int((color.green * 255).rounded())), \(Int((color.blue * 255).rounded())))")
                    }
                    Button("Ganze Palette kopieren") { Clipboard.copy(text: colors.map(\.hex).joined(separator: ", ")) }
                }
                .accessibilityLabel(color.accessibilityDescription)
                .accessibilityHint("Kopiert den Hex-Wert")
            }
        }
        .task(id: copiedHex) {
            guard copiedHex != nil else { return }
            try? await Task.sleep(for: .seconds(1.2))
            copiedHex = nil
        }
    }
}

private extension String {
    var trimmingSlash: String { hasSuffix("/") ? String(dropLast()) : self }
}

/// Text limited to a few lines; "Mehr" or a click on the text shows the rest.
private struct ExpandableText: View {
    let text: String
    let lineLimit: Int

    @State private var isExpanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var limitedHeight: CGFloat = 0

    private var isTruncated: Bool { fullHeight > limitedHeight + 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .lineLimit(isExpanded ? nil : lineLimit)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .contentShape(.rect)
                .onTapGesture {
                    guard isTruncated, !isExpanded else { return }
                    withAnimation(.snappy) { isExpanded = true }
                }
                .background(alignment: .topLeading) {
                    // Invisible copies measure whether the limited text cuts anything off.
                    ZStack(alignment: .topLeading) {
                        Text(text)
                            .lineLimit(lineLimit)
                            .fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { limitedHeight = $0 }
                        Text(text)
                            .fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                    }
                    .hidden()
                    .accessibilityHidden(true)
                }

            if isTruncated || isExpanded {
                Button(isExpanded ? "Weniger" : "Mehr") {
                    withAnimation(.snappy) { isExpanded.toggle() }
                }
                .buttonStyle(.link)
                .font(.callout)
                .accessibilityHint(isExpanded ? "Kürzt die Beschreibung auf \(lineLimit) Zeilen" : "Zeigt die ganze Beschreibung")
            }
        }
    }
}

/// The quiet empty state used by both sidebar tabs.
struct SidebarEmptyState: View {
    let title: String
    let systemImage: String
    let message: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: 220)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Name, size and free-form notes of the collection shown in the browser.
private struct CollectionNotesSection: View {
    @Bindable var browser: BrowserModel
    let collectionID: InspirationCollection.ID

    var body: some View {
        if let collection = browser.library.collections.collection(id: collectionID) {
            Section {
                TextField(
                    "Notizen",
                    text: Binding(
                        get: { browser.library.collections.collection(id: collectionID)?.notes ?? "" },
                        set: { browser.library.collections.setNotes($0, for: collectionID) }
                    ),
                    prompt: Text("Notizen zur Collection"),
                    axis: .vertical
                )
                .labelsHidden()
                .lineLimit(3...14)
                .accessibilityLabel("Notizen zur Collection \(collection.name)")
            } header: {
                HStack {
                    Text("Collection „\(collection.name)“")
                    Spacer()
                    let count = browser.entryCount(of: collection)
                    Text(count == 1 ? "1 Eintrag" : "\(count) Einträge")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
