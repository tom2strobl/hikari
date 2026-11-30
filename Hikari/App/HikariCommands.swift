import SwiftUI

struct HikariCommands: Commands {
    @FocusedValue(BrowserModel.self) private var browser
    @AppStorage("browserLayout") private var layout = BrowserLayout.grid
    @AppStorage("thumbnailSize") private var thumbnailSize = ThumbnailSize.default

    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Importieren …") { browser?.showImport(focusDropZone: true) }
                .keyboardShortcut("n")
                .disabled(browser == nil)
            Button("Neue Collection …") {
                browser?.collectionPrompt = .create(items: Array(browser?.selection ?? []))
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(browser == nil)
            Button("Neues Fenster") { openWindow(id: "browser") }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Divider()
            Button("Neu laden") { browser?.library.reload() }
                .keyboardShortcut("r")
                .disabled(browser == nil)
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Suchen") { browser?.searchFocusRequest += 1 }
                .keyboardShortcut("f")
                .disabled(browser == nil)
            Button("Filter zurücksetzen") { browser?.clearFilters() }
                .keyboardShortcut(.delete, modifiers: [.command, .option])
                .disabled(browser?.query.isFiltering != true)
        }

        CommandGroup(before: .toolbar) {
            Picker("Darstellung", selection: $layout) {
                Text("Als Raster").tag(BrowserLayout.grid)
                    .keyboardShortcut("1")
                Text("Als Liste").tag(BrowserLayout.list)
                    .keyboardShortcut("2")
            }
            .pickerStyle(.inline)
            Button("Größere Vorschaubilder") { thumbnailSize = ThumbnailSize.larger(than: thumbnailSize) }
                .keyboardShortcut("+")
                .disabled(layout != .grid || thumbnailSize >= ThumbnailSize.range.upperBound)
            Button("Kleinere Vorschaubilder") { thumbnailSize = ThumbnailSize.smaller(than: thumbnailSize) }
                .keyboardShortcut("-")
                .disabled(layout != .grid || thumbnailSize <= ThumbnailSize.range.lowerBound)
            Divider()
            // InspectorCommands reads "Informationen Show" in German (macOS 26 and 27), so the app provides its own item.
            Button(browser?.isInspectorPresented == true ? "Informationen ausblenden" : "Informationen einblenden") {
                browser?.isInspectorPresented.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .disabled(browser == nil)
            Divider()
        }

        CommandMenu("Eintrag") {
            let hasEntry = browser?.selectedEntries.isEmpty == false
            Button("Öffnen") { browser?.openSelection() }
                .keyboardShortcut("o")
                .disabled(!hasEntry || browser?.isShowingDetail == true)
            Button("Zurück zur Übersicht") { browser?.back() }
                .keyboardShortcut("[")
                .disabled(browser?.isShowingDetail != true)
            Divider()
            Button("Vorheriger Eintrag") { browser?.step(by: -1) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .disabled(browser == nil)
            Button("Nächster Eintrag") { browser?.step(by: 1) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .disabled(browser == nil)
            Divider()
            Button("Quick Look") { browser?.toggleQuickLook() }
                .keyboardShortcut("y")
                .disabled(!hasEntry)
            Button("Quelle im Browser öffnen") { browser?.openSource() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(browser?.selectedEntries.contains { $0.sourceURL != nil } != true)
            Button("Im Finder zeigen") { browser?.revealInFinder() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!hasEntry)
            Button("Link kopieren") { browser?.copyLinks() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(browser?.selectedEntries.contains { $0.sourceURL != nil } != true)
        }
    }
}

enum ThumbnailSize {
    static let `default`: Double = 240
    static let range: ClosedRange<Double> = 160...420
    private static let steps: [Double] = [160, 200, 240, 300, 360, 420]

    static func larger(than value: Double) -> Double {
        steps.first { $0 > value + 1 } ?? range.upperBound
    }

    static func smaller(than value: Double) -> Double {
        steps.last { $0 < value - 1 } ?? range.lowerBound
    }
}
