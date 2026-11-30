import SwiftUI

struct EntryDetailView: View {
    @Environment(Library.self) private var library
    @Bindable var browser: BrowserModel
    let entryID: InspirationEntry.ID

    @FocusState private var isFocused: Bool

    var body: some View {
        if let entry = library.entry(id: entryID) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header(entry)
                    media(entry)
                }
                .frame(maxWidth: 1400, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(entry.displayTitle)
            .navigationSubtitle(entry.byline)
            .toolbar { toolbar(entry) }
            .focusable(interactions: .edit)
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(.space) {
                browser.toggleQuickLook()
                return .handled
            }
            .onExitCommand { browser.back() }
            .onCopyCommand { browser.itemProviders([entry]) }
            .onAppear { if !browser.isSearchFieldFocused { isFocused = true } }
        } else {
            ContentUnavailableView(
                "Eintrag nicht mehr vorhanden",
                systemImage: "questionmark.folder",
                description: Text("Der Ordner \(entryID) wurde verschoben oder gelöscht.")
            )
        }
    }

    // MARK: Header

    private func header(_ entry: InspirationEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let kind = entry.kind {
                    Label(kind.title, systemImage: kind.systemImage)
                }
                if let platform = entry.platform {
                    PlatformLabel(platform: platform)
                }
                if let created = entry.createdAt {
                    Label(created.formatted(date: .long, time: .shortened), systemImage: "calendar")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)

            Text(entry.displayTitle)
                .font(.largeTitle.weight(.semibold))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            if let summary = entry.summary {
                Text(summary)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if entry.status == .saving {
                Label("Dieser Eintrag wird gerade gespeichert. Die Ansicht aktualisiert sich von selbst.", systemImage: "arrow.down.circle.dotted")
                    .foregroundStyle(.secondary)
            } else if case .unreadable(let message) = entry.status {
                Label("metadata.json ist nicht lesbar: \(message)", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: Media

    @ViewBuilder
    private func media(_ entry: InspirationEntry) -> some View {
        switch entry.kind {
        case .website:
            websiteMedia(entry)
        case .socialPost:
            socialMedia(entry)
        default:
            fileMedia(entry, files: entry.contentFiles)
        }
    }

    @ViewBuilder
    private func websiteMedia(_ entry: InspirationEntry) -> some View {
        ForEach(entry.screencasts) { file in
            section("Screencast", detail: [file.durationText, file.dimensionsText].compactMap(\.self).joined(separator: " · ")) {
                VideoPlayerView(
                    file: file,
                    maxHeight: 900,
                    menuActions: { MediaAction.actions(for: file, in: entry, browser: browser) }
                ) { browser.quickLook(file, in: entry) }
            }
        }
        let screenshots = entry.screenshots
        if !screenshots.isEmpty {
            section(screenshots.count == 1 ? "Screenshot" : "Screenshots", detail: screenshotDetail(entry)) {
                if screenshots.count > 1, !isViewportTiles(entry) {
                    // Full-page captures are cut into segments; show them seamlessly as one page.
                    LazyVStack(spacing: 0) {
                        ForEach(screenshots) { file in
                            FullImageView(file: file, pixelScale: 2, cornerRadius: 0) { browser.quickLook(file, in: entry) }
                                .contextMenu { MediaContextMenu(file: file, entry: entry, browser: browser) }
                        }
                    }
                    .frame(maxWidth: screenshots.first?.width.map { CGFloat($0) / 2 } ?? .infinity)
                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
                } else {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(Array(screenshots.enumerated()), id: \.element.id) { index, file in
                            VStack(alignment: .leading, spacing: 6) {
                                if screenshots.count > 1 {
                                    Text("Kachel \(index + 1) von \(screenshots.count)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                FullImageView(file: file, pixelScale: 2) { browser.quickLook(file, in: entry) }
                                    .contextMenu { MediaContextMenu(file: file, entry: entry, browser: browser) }
                            }
                        }
                    }
                }
            }
        }
        let others = entry.contentFiles.filter { ![.screenshot, .screencast].contains($0.role) }
        if !others.isEmpty {
            fileMedia(entry, files: others)
        }
    }

    private func isViewportTiles(_ entry: InspirationEntry) -> Bool {
        entry.metadata?.capture["screenshot_mode"]?.displayText == "viewport-tiles"
    }

    private func screenshotDetail(_ entry: InspirationEntry) -> String {
        let mode = entry.metadata?.capture["screenshot_mode"]?.displayText
        let label: String? = switch mode {
        case "viewport-tiles": "Viewport-Kacheln"
        case "full-page": "ganze Seite"
        default: mode
        }
        let segments = entry.screenshots.count > 1 && !isViewportTiles(entry)
            ? "\(entry.screenshots.count) Segmente nahtlos zusammengesetzt" : nil
        return [label, segments, "Klicken für Quick Look"].compactMap(\.self).joined(separator: " · ")
    }

    @ViewBuilder
    private func socialMedia(_ entry: InspirationEntry) -> some View {
        let posts = entry.metadata?.posts ?? []
        if posts.count > 1 {
            let assigned = Set(posts.flatMap(\.files))
            ForEach(Array(posts.enumerated()), id: \.offset) { index, post in
                section("Teil \(index + 1) von \(posts.count)", detail: post.createdAt?.formatted(date: .abbreviated, time: .shortened) ?? "") {
                    VStack(alignment: .leading, spacing: 14) {
                        if let text = post.text {
                            PostTextView(text: text)
                        }
                        fileStack(entry, files: post.files.compactMap(entry.file(named:)))
                        if let url = post.url {
                            Link(destination: url) {
                                Label(url.host() ?? url.absoluteString, systemImage: "arrow.up.right.square")
                            }
                            .font(.callout)
                        }
                    }
                }
            }
            let unassigned = entry.contentFiles.filter { !assigned.contains($0.name) }
            if !unassigned.isEmpty {
                fileMedia(entry, files: unassigned)
            }
        } else {
            if let text = entry.metadata?.text ?? posts.first?.text {
                PostTextView(text: text)
            }
            fileStack(entry, files: entry.contentFiles)
        }
    }

    @ViewBuilder
    private func fileMedia(_ entry: InspirationEntry, files: [EntryFile]) -> some View {
        if !files.isEmpty {
            section(files.count == 1 ? "Datei" : "Dateien", detail: "") {
                fileStack(entry, files: files)
            }
        }
    }

    private func fileStack(_ entry: InspirationEntry, files: [EntryFile]) -> some View {
        LazyVStack(alignment: .leading, spacing: 18) {
            ForEach(files) { file in
                VStack(alignment: .leading, spacing: 6) {
                    switch file.mediaType {
                    case .image:
                        FullImageView(file: file, pixelScale: file.role == .screenshot ? 2 : 1) {
                            browser.quickLook(file, in: entry)
                        }
                        .frame(maxHeight: file.role == .linkCard ? 320 : nil)
                        .contextMenu { MediaContextMenu(file: file, entry: entry, browser: browser) }
                    case .video:
                        VideoPlayerView(
                            file: file,
                            menuActions: { MediaAction.actions(for: file, in: entry, browser: browser) }
                        ) { browser.quickLook(file, in: entry) }
                    case .other:
                        OtherFileView(entry: entry, file: file) { browser.quickLook(file, in: entry) }
                            .contextMenu { MediaContextMenu(file: file, entry: entry, browser: browser) }
                    }
                    caption(for: file)
                }
            }
        }
    }

    private func caption(for file: EntryFile) -> some View {
        let parts = [
            file.role == .media ? nil : file.role.title,
            file.dimensionsText,
            file.durationText,
            file.hasAudio == true ? "mit Ton" : nil,
            file.bytes.map { $0.formatted(.byteCount(style: .file)) },
        ].compactMap(\.self)
        return Text(([file.name] + parts).joined(separator: " · "))
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func section(_ title: String, detail: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            content()
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private func toolbar(_ entry: InspirationEntry) -> some ToolbarContent {
        ToolbarItemGroup {
            Button {
                browser.step(by: -1)
            } label: {
                Label("Vorheriger Eintrag", systemImage: "chevron.up")
            }
            .help("Vorheriger Eintrag (⌥⌘←)")
            Button {
                browser.step(by: 1)
            } label: {
                Label("Nächster Eintrag", systemImage: "chevron.down")
            }
            .help("Nächster Eintrag (⌥⌘→)")
        }

        ToolbarItemGroup {
            Button {
                browser.toggleQuickLook()
            } label: {
                Label("Quick Look", systemImage: "eye")
            }
            .help("Quick Look (Leertaste)")
            .disabled(entry.quickLookFiles.isEmpty)

            if let url = entry.sourceURL {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label("Quelle öffnen", systemImage: "safari")
                }
                .help("Quelle im Browser öffnen (⇧⌘O)")
                ShareButton(items: [url])
            }

            Button {
                browser.revealInFinder([entry])
            } label: {
                Label("Im Finder zeigen", systemImage: "folder")
            }
            .help("Im Finder zeigen (⇧⌘R)")
        }

        ToolbarItem {
            InspectorToggle(browser: browser)
        }
    }
}

struct PostTextView: View {
    let text: String

    var body: some View {
        Text(attributed)
            .font(.body)
            .textSelection(.enabled)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 720, alignment: .leading)
            .padding(14)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10, style: .continuous))
    }

    /// Plain text with web links made clickable.
    private var attributed: AttributedString {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        var result = AttributedString(normalized)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return result }
        let nsString = normalized as NSString
        for match in detector.matches(in: normalized, range: NSRange(location: 0, length: nsString.length)) {
            guard let url = match.url,
                  let range = Range(match.range, in: normalized),
                  let attributedRange = Range(range, in: result)
            else { continue }
            result[attributedRange].link = url
        }
        return result
    }
}
