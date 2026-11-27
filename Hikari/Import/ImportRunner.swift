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

        await withTaskCancellationHandler {
            do {
                for try await line in output.fileHandleForReading.bytes.lines {
                    for event in ImportEventDecoder.decode(line) {
                        await onEvent(event)
                    }
                }
            } catch {
                // The pipe closes when the process ends or is terminated.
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
