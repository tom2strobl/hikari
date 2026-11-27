import AppKit
import SwiftUI

/// Actions for a single media file, shared by SwiftUI context menus and the video surface's `NSMenu`.
struct MediaAction: Identifiable {
    let id: String
    let title: String
    var startsGroup = false
    let perform: () -> Void

    static func actions(for file: EntryFile, in entry: InspirationEntry, browser: BrowserModel) -> [MediaAction] {
        guard file.isAvailable else {
            return [MediaAction(id: "finder", title: "Ordner im Finder zeigen") { browser.revealInFinder([entry]) }]
        }
        var actions = [
            MediaAction(id: "quicklook", title: "Quick Look") { browser.quickLook(file, in: entry) },
            MediaAction(id: "open", title: "Mit Standard-App öffnen") { NSWorkspace.shared.open(file.url) },
            MediaAction(id: "copy", title: "Kopieren", startsGroup: true) { Clipboard.copy(file: file) },
        ]
        if file.mediaType == .image {
            actions.append(MediaAction(id: "copy-image", title: "Bild kopieren") { Clipboard.copyImage(of: file) })
        }
        actions += [
            MediaAction(id: "copy-path", title: "Pfad kopieren") { Clipboard.copy(text: file.url.path(percentEncoded: false)) },
            MediaAction(id: "copy-entry", title: "Eintrag als Text kopieren") { Clipboard.copy(text: Clipboard.summary(for: entry)) },
            MediaAction(id: "finder", title: "Im Finder zeigen", startsGroup: true) {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            },
        ]
        return actions
    }

    static func menu(for actions: [MediaAction]) -> NSMenu {
        let menu = NSMenu()
        for action in actions {
            if action.startsGroup, !menu.items.isEmpty { menu.addItem(.separator()) }
            let target = MenuActionTarget(action.perform)
            let item = NSMenuItem(title: action.title, action: #selector(MenuActionTarget.run), keyEquivalent: "")
            item.target = target
            item.representedObject = target
            menu.addItem(item)
        }
        return menu
    }
}

struct MediaContextMenu: View {
    let file: EntryFile
    let entry: InspirationEntry
    let browser: BrowserModel

    var body: some View {
        let actions = MediaAction.actions(for: file, in: entry, browser: browser)
        ForEach(actions) { action in
            if action.startsGroup, action.id != actions.first?.id { Divider() }
            Button(action.title, action: action.perform)
        }
    }
}

/// Keeps a closure alive as the target of an `NSMenuItem` (held via `representedObject`).
final class MenuActionTarget: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func run() { handler() }
}
