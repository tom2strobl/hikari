import Foundation
import Synchronization

/// Reads entry folders from disk. Everything here is synchronous and runs off the main actor.
nonisolated enum LibraryScanner {
    static let metadataFileName = "metadata.json"
    static let savingMarkerFileName = ".inspo.json"
    /// A broken `metadata.json` younger than this is treated as still being written.
    static let partialWriteGracePeriod: TimeInterval = 120

    /// Parses `YYYY-MM-DD_HH-MM-SS` with an optional `_N` suffix, in the local time zone.
    static func folderDate(from name: String) -> Date? {
        let parts = name.split(separator: "_", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        if parts.count == 3, !isDigits(parts[2]) { return nil }
        let date = parts[0].split(separator: "-", omittingEmptySubsequences: false)
        let time = parts[1].split(separator: "-", omittingEmptySubsequences: false)
        guard date.count == 3, time.count == 3,
              date[0].count == 4, date[1].count == 2, date[2].count == 2,
              time.allSatisfy({ $0.count == 2 }),
              (date + time).allSatisfy(isDigits)
        else { return nil }
        let numbers = (date + time).compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let components = DateComponents(
            year: numbers[0], month: numbers[1], day: numbers[2],
            hour: numbers[3], minute: numbers[4], second: numbers[5]
        )
        guard components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components)
    }

    static func isEntryFolderName(_ name: String) -> Bool { folderDate(from: name) != nil }

    /// Names of all entry folders directly inside `root`, or `nil` if `root` is not a readable folder.
    static func entryFolderNames(in root: URL) -> [String]? {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        return contents.compactMap { url in
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return nil }
            let name = url.lastPathComponent
            return isEntryFolderName(name) ? name : nil
        }
    }

    struct FolderListing: Sendable {
        var files: [DiskFile]
        var hasMetadata: Bool
        var hasSavingMarker: Bool
        var signature: String
    }

    static func listing(of folder: URL) -> FolderListing? {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey],
            options: []
        ) else { return nil }

        var files: [DiskFile] = []
        var hasMetadata = false
        var hasSavingMarker = false
        for url in contents {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            let name = url.lastPathComponent
            if name == savingMarkerFileName { hasSavingMarker = true }
            if name == metadataFileName { hasMetadata = true }
            if name == ".DS_Store" { continue }
            files.append(DiskFile(name: name, size: values?.fileSize ?? 0, modificationDate: values?.contentModificationDate))
        }
        files.sort { $0.name < $1.name }
        let signature = files
            .map { "\($0.name):\($0.size):\($0.modificationDate?.timeIntervalSince1970 ?? 0)" }
            .joined(separator: "|")
        return FolderListing(
            files: files.filter { !$0.name.hasPrefix(".") },
            hasMetadata: hasMetadata,
            hasSavingMarker: hasSavingMarker,
            signature: signature
        )
    }

    static func loadEntry(named name: String, in root: URL, listing: FolderListing, now: Date = .now) -> InspirationEntry {
        let folder = root.appending(path: name, directoryHint: .isDirectory)
        guard listing.hasMetadata else {
            return InspirationEntry(id: name, folderURL: folder, status: .saving, metadata: nil,
                                    diskFiles: listing.files, signature: listing.signature)
        }

        let metadataURL = folder.appending(path: metadataFileName, directoryHint: .notDirectory)
        do {
            let data = try Data(contentsOf: metadataURL)
            let metadata = try JSONDecoder().decode(InspirationMetadata.self, from: data)
            return InspirationEntry(id: name, folderURL: folder, status: .ready, metadata: metadata,
                                    diskFiles: listing.files, signature: listing.signature)
        } catch {
            let modified = listing.files.first { $0.name == metadataFileName }?.modificationDate ?? .distantPast
            let stillWriting = listing.hasSavingMarker || now.timeIntervalSince(modified) < partialWriteGracePeriod
            return InspirationEntry(
                id: name, folderURL: folder,
                status: stillWriting ? .saving : .unreadable(error.localizedDescription),
                metadata: nil, diskFiles: listing.files, signature: listing.signature
            )
        }
    }

    /// Rescans `root`. Only folders in `changed` (all when `nil`) or new folders are read again;
    /// unchanged folders keep their previous entry.
    static func scan(root: URL, previous: [String: InspirationEntry], changed: Set<String>?) -> [String: InspirationEntry]? {
        guard let names = entryFolderNames(in: root) else { return nil }
        var result: [String: InspirationEntry] = [:]
        result.reserveCapacity(names.count)
        var toRead: [String] = []
        for name in names {
            if let changed, !changed.contains(name), let existing = previous[name], existing.status != .saving {
                result[name] = existing
            } else {
                toRead.append(name)
            }
        }
        // Listing a folder and decoding its metadata is independent per folder, so a cold start
        // with many entries reads them on all cores.
        let pending = toRead
        let read = Mutex([InspirationEntry?](repeating: nil, count: pending.count))
        DispatchQueue.concurrentPerform(iterations: pending.count) { index in
            let name = pending[index]
            let folder = root.appending(path: name, directoryHint: .isDirectory)
            guard let listing = listing(of: folder) else { return }
            let entry: InspirationEntry
            if let existing = previous[name], existing.signature == listing.signature, existing.status != .saving {
                entry = existing
            } else {
                entry = loadEntry(named: name, in: root, listing: listing)
            }
            read.withLock { $0[index] = entry }
        }
        for entry in read.withLock({ $0 }) {
            if let entry { result[entry.id] = entry }
        }
        return result
    }

    private static func isDigits(_ string: Substring) -> Bool {
        !string.isEmpty && string.allSatisfy { $0.isASCII && $0.isNumber }
    }
}
