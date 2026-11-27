import CoreServices
import Foundation

/// Watches a folder tree with FSEvents and reports changed paths in batches.
nonisolated final class FolderWatcher: @unchecked Sendable {
    struct Batch: Sendable {
        var paths: [String]
        /// FSEvents dropped events or the root moved, so callers must rescan everything.
        var requiresFullRescan: Bool
    }

    private let handler: @Sendable (Batch) -> Void
    private let queue = DispatchQueue(label: "dev.hikari.FolderWatcher", qos: .utility)
    private var stream: FSEventStreamRef?

    init?(path: String, latency: TimeInterval = 0.25, handler: @escaping @Sendable (Batch) -> Void) {
        self.handler = handler

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, count, eventPaths, eventFlags, _ in
            guard let info else { return }
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let paths = (unsafeBitCast(eventPaths, to: NSArray.self) as? [String]) ?? []
            let rescanFlags = UInt32(
                kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged
                    | kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped
            )
            var requiresFullRescan = false
            for index in 0..<count where eventFlags[index] & rescanFlags != 0 {
                requiresFullRescan = true
            }
            watcher.handler(Batch(paths: paths, requiresFullRescan: requiresFullRescan))
        }

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer
        )
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            [path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            latency,
            flags
        ) else { return nil }

        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
            return nil
        }
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    deinit {
        stop()
    }
}
