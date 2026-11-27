import Darwin
import Foundation

/// How much the unattended Claude Code run may do without asking.
nonisolated enum ImportPermissionMode: String, CaseIterable, Identifiable, Sendable {
    /// `dontAsk` with an allowlist of exactly what the skill runs; anything else is denied.
    case allowlist
    /// Claude Code's auto mode: a classifier approves safe actions.
    case auto
    /// Every tool is allowed (`bypassPermissions`).
    case bypass

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allowlist: "Nur Skill-Befehle"
        case .auto: "Auto-Modus"
        case .bypass: "Alles erlauben"
        }
    }

    var explanation: String {
        switch self {
        case .allowlist: "Erlaubt das Skript, uv, yt-dlp, ffmpeg, Dateien lesen und schreiben sowie Löschen im Bibliotheksordner. Alles andere wird abgelehnt und im Protokoll gezeigt."
        case .auto: "Claude Code entscheidet mit seinem Sicherheitsprüfer selbst, was ohne Rückfrage laufen darf."
        case .bypass: "Claude darf jeden Befehl ausführen. Nur nutzen, wenn ein Import an fehlenden Freigaben scheitert."
        }
    }
}

nonisolated enum ImportModel: String, CaseIterable, Identifiable, Sendable {
    case standard = ""
    case opus, sonnet, haiku

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: "Standard aus Claude Code"
        case .opus: "Opus"
        case .sonnet: "Sonnet"
        case .haiku: "Haiku"
        }
    }
}

/// Everything a run needs, captured on the main actor before the process starts.
nonisolated struct ImportConfiguration: Sendable {
    var executable: URL
    var model: ImportModel
    var permissionMode: ImportPermissionMode
    var libraryRoot: URL
    var workspace: URL
}

nonisolated enum ClaudeCLI {
    static let skillDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: ".claude/skills/inspiration", directoryHint: .isDirectory)
    static var skillScript: URL { skillDirectory.appending(path: "scripts/inspo.py", directoryHint: .notDirectory) }
    static var isSkillInstalled: Bool {
        FileManager.default.fileExists(atPath: skillDirectory.appending(path: "SKILL.md").path(percentEncoded: false))
    }

    /// Variables that would make the CLI bill an API key or another provider instead of the subscription.
    static let strippedEnvironment = [
        "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN",
        "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY",
        "CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT",
    ]

    // MARK: Locating the CLI

    static func defaultExecutable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        let candidates = [
            "\(home)/.local/bin/claude",
            "\(home)/.claude/local/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
        ]
        if let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return URL(filePath: path)
        }
        guard let found = try? runAndCapture(URL(filePath: "/bin/zsh"), arguments: ["-l", "-c", "command -v claude"], timeout: 5),
              found.status == 0
        else { return nil }
        let path = found.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return FileManager.default.isExecutableFile(atPath: path) ? URL(filePath: path) : nil
    }

    // MARK: Environment

    /// The PATH a login shell would have, so `uv`, `yt-dlp` and `ffmpeg` resolve like in Terminal.
    static let loginPath: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        var parts: [String] = []
        if let result = try? runAndCapture(URL(filePath: "/bin/zsh"), arguments: ["-l", "-c", "printf %s \"$PATH\""], timeout: 5),
           result.status == 0 {
            parts = result.output.split(separator: ":").map(String.init)
        }
        for required in ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        where !parts.contains(required) {
            parts.append(required)
        }
        return parts.joined(separator: ":")
    }()

    static func environment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        for key in strippedEnvironment { environment.removeValue(forKey: key) }
        environment["PATH"] = loginPath
        return environment
    }

    // MARK: Arguments

    static func prompt(for input: ImportInput) -> String {
        switch input {
        case .url(let url): "/inspiration \(url.absoluteString)"
        case .file(let url): "/inspiration \"\(url.path(percentEncoded: false))\""
        }
    }

    static func systemPrompt(scratch: URL) -> String {
        """
        Du läufst unbeaufsichtigt als Import in der Mac-App Hikari. Niemand kann Rückfragen beantworten: \
        triff sinnvolle Entscheidungen selbst, und wenn etwas nicht geht, brich ab und erkläre es im Abschlussbericht.
        Rufe das Skript immer mit vollem Pfad auf (uv run -q \(skillScript.path(percentEncoded: false)) <befehl> …), \
        ohne Shell-Variablen und ohne mit && oder ; verkettete Befehle, damit die Freigaben greifen.
        Nutze für Vorschauen und Zwischenstände den Ordner \(scratch.path(percentEncoded: false)).
        Browser-Werkzeuge stehen nicht zur Verfügung. Bräuchte ein Fallback den Browser, speichere, was ohne ihn geht, \
        und vermerke die Lücke in den Notizen.
        Beende den Bericht mit einer eigenen Zeile `\(ImportEventDecoder.entryMarker) <absoluter Pfad des Eintragsordners>`.
        """
    }

    static func allowedTools(libraryRoot: URL, scratch: URL) -> [String] {
        let root = libraryRoot.path(percentEncoded: false).trimmingSuffix("/")
        let scratchPath = scratch.path(percentEncoded: false).trimmingSuffix("/")
        var tools = [
            "Read", "Write", "Edit", "Glob", "Grep",
            "Bash(uv run *)", "Bash(uvx *)", "Bash(yt-dlp *)", "Bash(ffmpeg *)", "Bash(ffprobe *)",
            "Bash(ls *)", "Bash(mkdir *)", "Bash(mv *)", "Bash(cp *)", "Bash(file *)",
        ]
        for prefix in [root, scratchPath] {
            for rm in ["rm", "rm -f", "rm -r", "rm -rf"] {
                tools.append("Bash(\(rm) \(prefix)/*)")
                tools.append("Bash(\(rm) \"\(prefix)/*)")
                tools.append("Bash(\(rm) '\(prefix)/*)")
            }
        }
        return tools
    }

    static func arguments(for input: ImportInput, sessionID: UUID, configuration: ImportConfiguration, scratch: URL) -> [String] {
        var arguments = [
            "-p", prompt(for: input),
            "--output-format", "stream-json",
            "--verbose",
            "--session-id", sessionID.uuidString.lowercased(),
            "--append-system-prompt", systemPrompt(scratch: scratch),
            "--add-dir", configuration.libraryRoot.path(percentEncoded: false),
            "--add-dir", skillDirectory.path(percentEncoded: false),
            "--add-dir", scratch.path(percentEncoded: false),
            "--permission-prompts", "none",
        ]
        if case .file(let url) = input {
            arguments += ["--add-dir", url.deletingLastPathComponent().path(percentEncoded: false)]
        }
        switch configuration.permissionMode {
        case .allowlist:
            arguments += ["--permission-mode", "dontAsk", "--allowedTools"]
            arguments += allowedTools(libraryRoot: configuration.libraryRoot, scratch: scratch)
        case .auto:
            arguments += ["--permission-mode", "auto", "--allowedTools"]
            arguments += allowedTools(libraryRoot: configuration.libraryRoot, scratch: scratch)
        case .bypass:
            arguments += ["--permission-mode", "bypassPermissions"]
        }
        if configuration.model != .standard {
            arguments += ["--model", configuration.model.rawValue]
        }
        return arguments
    }

    // MARK: Login status

    struct AuthStatus: Sendable, Equatable {
        var isLoggedIn: Bool
        var method: String?
        var signInEnds: String?
        var expiresAt: Date?
        var message: String
    }

    static func authStatus(executable: URL) -> AuthStatus {
        guard let result = try? runAndCapture(executable, arguments: ["auth", "status", "--text"], timeout: 15) else {
            return AuthStatus(isLoggedIn: false, message: "Claude Code ließ sich nicht starten.")
        }
        var fields: [String: String] = [:]
        for line in result.output.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 { fields[parts[0]] = parts[1] }
        }
        let method = fields["Login method"]
        let loggedIn = result.status == 0 && method != nil
        let ends = fields["Sign-in ends"]
        return AuthStatus(
            isLoggedIn: loggedIn,
            method: method,
            signInEnds: ends,
            expiresAt: ends.flatMap(expiryDate),
            message: loggedIn ? (method ?? "Angemeldet") : "Nicht angemeldet. Im Terminal „claude“ starten und mit /login anmelden."
        )
    }

    /// "between 2026-12-20 and 2026-12-23 (2026-12-23T01:50:58.187Z)" → the date in parentheses.
    static func expiryDate(_ text: String) -> Date? {
        guard let open = text.lastIndex(of: "("), let close = text.lastIndex(of: ")"), open < close else {
            return ISODate.parse(text)
        }
        return ISODate.parse(String(text[text.index(after: open)..<close]))
    }

    static func version(executable: URL) -> String? {
        guard let result = try? runAndCapture(executable, arguments: ["--version"], timeout: 10), result.status == 0 else { return nil }
        return result.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Processes

    struct Captured: Sendable {
        var status: Int32
        var output: String
    }

    /// Runs a short command synchronously. Only for quick checks, never for imports.
    static func runAndCapture(_ executable: URL, arguments: [String], timeout: TimeInterval) throws -> Captured {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environmentWithoutLoginPath()
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let deadline = Date.now.addingTimeInterval(timeout)
        while process.isRunning, Date.now < deadline { usleep(20_000) }
        if process.isRunning { process.terminate() }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Captured(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }

    private static func environmentWithoutLoginPath() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        for key in strippedEnvironment { environment.removeValue(forKey: key) }
        return environment
    }

    /// Terminates a process and everything it started (uv, Chromium, ffmpeg …).
    static func terminateTree(_ pid: pid_t) {
        let tree = descendants(of: pid) + [pid]
        for child in tree { kill(child, SIGTERM) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            for child in tree where kill(child, 0) == 0 { kill(child, SIGKILL) }
        }
    }

    private static func descendants(of pid: pid_t) -> [pid_t] {
        var buffer = [pid_t](repeating: 0, count: 256)
        let count = proc_listchildpids(pid, &buffer, Int32(buffer.count * MemoryLayout<pid_t>.size))
        guard count > 0 else { return [] }
        let children = Array(buffer.prefix(Int(count)))
        return children.flatMap { descendants(of: $0) + [$0] }
    }
}

private extension String {
    nonisolated func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}
