import CoreTransferable
import Foundation
import UniformTypeIdentifiers

nonisolated extension UTType {
    /// A reference to an entry folder, understood by the collections in the sidebar.
    static let hikariEntry = UTType(exportedAs: "dev.hikari.entry-reference")
}

/// What a dragged entry carries: its folder name for collections inside Hikari, and its
/// preview file (or the whole folder) for Finder and other apps.
nonisolated struct EntryDragItem: Codable, Transferable, Identifiable, Sendable {
    let id: String
    let fileURL: URL

    init(entry: InspirationEntry) {
        id = entry.id
        if let preview = entry.previewFile, preview.isAvailable {
            fileURL = preview.url
        } else {
            fileURL = entry.folderURL
        }
    }

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .hikariEntry)
        ProxyRepresentation(exporting: \.fileURL)
    }
}
