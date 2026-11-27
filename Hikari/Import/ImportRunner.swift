import Foundation

/// Starts `claude -p "/inspiration …"` for one input and streams its events.
nonisolated enum ImportRunner {
    enum Exit: Sendable, Equatable {
        case exited(status: Int32, stderr: String)
        case cancelled
        case failedToLaunch(String)
    }

    /// Holds the process so the cancellation handler can reach it from any thread.
    private final class ProcessBox: @unchecked Sendable {
        let process = Process()
        private let lock = NSLock()
        private var cancelled = false

        var isCancelled: Bool { lock.withLock { cancelled } }

        func cancel() {
            lock.withLock { cancelled = true }
            guard process.isRunning else { return }
            ClaudeCLI.terminateTree(process.processIdentifier)
        }
    }

    /// Splits a pipe into lines at `\n` only. Stream JSON lines can be several megabytes
    /// (images read by the model) and may contain other Unicode line separators inside strings.
    static func lines(from handle: FileHandle) -> AsyncStream<String> {
        AsyncStream(bufferingPolicy: .unbounded) { continuation in
            let buffer = LineBuffer()
            handle.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    if let rest = buffer.flush() { continuation.yield(rest) }
                    continuation.finish()
                    return
                }
                for line in buffer.append(data) { continuation.yield(line) }
            }
        }
    }

    /// The raw stream of each run, kept for diagnosis in `<workspace>/logs/<session>.jsonl`.
    static func rawLogURL(for sessionID: UUID, in workspace: URL) -> URL {
        workspace.appending(path: "logs/\(sessionID.uuidString.lowercased()).jsonl", directoryHint: .notDirectory)
    }

    private static func rawLogHandle(for sessionID: UUID, in workspace: URL) -> FileHandle? {
        let url = rawLogURL(for: sessionID, in: workspace)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil) else { return nil }
        return try? FileHandle(forWritingTo: url)
    }

    final class LineBuffer: @unchecked Sendable {
        private var pending = Data()

        func append(_ data: Data) -> [String] {
            pending.append(data)
            var lines: [String] = []
            while let newline = pending.firstIndex(of: 0x0A) {
                let line = pending[pending.startIndex..<newline]
                lines.append(String(decoding: line, as: UTF8.self))
                pending.removeSubrange(pending.startIndex...newline)
            }
            return lines
        }

        func flush() -> String? {
            guard !pending.isEmpty else { return nil }
            defer { pending.removeAll() }
            return String(decoding: pending, as: UTF8.self)
        }
    }

    @concurrent
    static func run(
        input: ImportInput,
        sessionID: UUID,
        configuration: ImportConfiguration,
        onEvent: @escaping @MainActor (ImportEvent) -> Void
    ) async -> Exit {
        let scratch = configuration.workspace.appending(path: "scratch/\(sessionID.uuidString.lowercased())", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)

        let box = ProcessBox()
        let process = box.process
        process.executableURL = configuration.executable
        process.arguments = ClaudeCLI.arguments(for: input, sessionID: sessionID, configuration: configuration, scratch: scratch)
        process.environment = ClaudeCLI.environment()
        process.currentDirectoryURL = configuration.workspace
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors

        let exited = AsyncStream<Int32> { continuation in
            process.terminationHandler = { process in
                continuation.yield(process.terminationStatus)
                continuation.finish()
            }
        }

        do {
            try process.run()
        } catch {
            return .failedToLaunch("Claude Code ließ sich nicht starten: \(error.localizedDescription)")
        }

        let stderrTask = Task.detached {
            String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        }

        let rawLog = rawLogHandle(for: sessionID, in: configuration.workspace)
        defer { try? rawLog?.close() }

        await withTaskCancellationHandler {
            for await line in lines(from: output.fileHandleForReading) {
                rawLog?.write(Data((line + "\n").utf8))
                for event in ImportEventDecoder.decode(line) {
                    await onEvent(event)
                }
            }
        } onCancel: {
            box.cancel()
        }

        var status: Int32 = -1
        for await code in exited { status = code }
        let stderr = await stderrTask.value.trimmingCharacters(in: .whitespacesAndNewlines)

        if box.isCancelled { return .cancelled }
        if status == 0 { try? FileManager.default.removeItem(at: scratch) }
        return .exited(status: status, stderr: String(stderr.suffix(2000)))
    }
}
