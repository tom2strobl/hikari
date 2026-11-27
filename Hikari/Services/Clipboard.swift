import AppKit

/// Everything Hikari puts on the pasteboard. Entries are copied as their media files plus a
/// Markdown summary with absolute paths, so Finder and Slack get files while text fields and
/// agents get the description, source and paths.
enum Clipboard {
    static func copy(entries: [InspirationEntry]) {
        let files = entries.flatMap(\.quickLookFiles).map(\.url)
        write(text: summary(for: entries), files: files)
    }

    static func copy(file: EntryFile) {
        guard file.isAvailable else { return }
        write(text: file.url.path(percentEncoded: false), files: [file.url])
    }

    /// The decoded bitmap, for apps that accept pasted images but not files.
    static func copyImage(of file: EntryFile) {
        guard file.isAvailable, let image = NSImage(contentsOf: file.url) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }

    static func copy(text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    static func copy(urls: [URL]) {
        guard !urls.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(urls.map { $0 as NSURL })
        pasteboard.setString(urls.map(\.absoluteString).joined(separator: "\n"), forType: .string)
    }

    /// The same content for `onCopyCommand` (⌘C), which writes item providers.
    static func itemProviders(for entries: [InspirationEntry]) -> [NSItemProvider] {
        guard !entries.isEmpty else { return [] }
        let files = entries.flatMap(\.quickLookFiles).map(\.url)
        let first = NSItemProvider(object: summary(for: entries) as NSString)
        if let url = files.first { first.registerObject(url as NSURL, visibility: .all) }
        return [first] + files.dropFirst().map { NSItemProvider(object: $0 as NSURL) }
    }

    private static func write(text: String, files: [URL]) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard !files.isEmpty else {
            pasteboard.setString(text, forType: .string)
            return
        }
        let items = files.enumerated().map { index, url in
            let item = NSPasteboardItem()
            item.setString(url.absoluteString, forType: .fileURL)
            if index == 0 { item.setString(text, forType: .string) }
            return item
        }
        pasteboard.writeObjects(items)
    }

    // MARK: Text

    static func summary(for entries: [InspirationEntry]) -> String {
        entries.map(summary(for:)).joined(separator: "\n\n---\n\n")
    }

    static func summary(for entry: InspirationEntry) -> String {
        var lines = ["# \(entry.displayTitle)", ""]
        func add(_ label: String, _ value: String?) {
            guard let value, !value.isEmpty else { return }
            lines.append("- \(label): \(value)")
        }
        add("Art", entry.kind?.title)
        add("Plattform", entry.platform?.title)
        add("Quelle", entry.sourceURL?.absoluteString)
        if let author = entry.author {
            add("Autor", [author.displayName, author.url?.absoluteString].compactMap(\.self).joined(separator: ", "))
        }
        add("Marke", entry.brand)
        let dateStyle = Date.ISO8601FormatStyle(timeZone: .current)
        add("Erstellt", entry.createdAt?.formatted(dateStyle))
        if entry.savedAt != .distantPast { add("Gespeichert", entry.savedAt.formatted(dateStyle)) }
        add("Tags", entry.tags.joined(separator: ", "))
        add("Farben", entry.dominantColors.map(colorText).joined(separator: ", "))
        add("Akzentfarben", entry.accentColors.map(colorText).joined(separator: ", "))
        add("Ordner", entry.folderURL.path(percentEncoded: false))

        if let summary = entry.summary { lines += ["", summary] }
        if let long = entry.longDescription { lines += ["", long] }
        if let text = entry.metadata?.text {
            lines += ["", "## Post-Text", "", text.replacingOccurrences(of: "\r\n", with: "\n")]
        }
        if let notes = entry.metadata?.notes { lines += ["", "## Notizen", "", notes] }

        let files = entry.files.filter(\.isAvailable)
        if !files.isEmpty {
            lines += ["", "## Dateien", ""]
            for file in files {
                let details = [file.role.title, file.dimensionsText, file.durationText].compactMap(\.self).joined(separator: ", ")
                lines.append("- \(file.url.path(percentEncoded: false)) (\(details))")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func colorText(_ color: InspirationMetadata.PaletteColor) -> String {
        guard let share = color.share else { return color.hex }
        return "\(color.hex) (\(share.formatted(.percent.precision(.fractionLength(0)))))"
    }
}
