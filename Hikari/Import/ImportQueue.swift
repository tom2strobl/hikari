import AppKit
import Foundation
import Observation

nonisolated enum ImportInput: Hashable, Sendable {
    case url(URL)
    case file(URL)

    var title: String {
        switch self {
        case .url(let url):
            let host = url.host()?.replacingOccurrences(of: "www.", with: "") ?? url.absoluteString
            let path = url.path(percentEncoded: false)
            return path.count > 1 ? host + path : host
        case .file(let url):
            return url.lastPathComponent
        }
    }

    var displayString: String {
        switch self {
        case .url(let url): url.absoluteString
        case .file(let url): url.path(percentEncoded: false)
        }
    }

    /// Splits pasted text into web links and existing files, one import per item.
    static func parse(_ text: String) -> [ImportInput] {
        var seen = Set<ImportInput>()
        var result: [ImportInput] = []
        for token in tokens(in: text) {
            guard let input = make(from: token), seen.insert(input).inserted else { continue }
            result.append(input)
        }
        return result
    }

    static func make(from url: URL) -> ImportInput? {
        if url.isFileURL {
            return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? .file(url.standardizedFileURL) : nil
        }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host() != nil else { return nil }
        return .url(url)
    }

    private static func make(from token: String) -> ImportInput? {
        let trimmed = token.trimmingCharacters(in: CharacterSet(charactersIn: "<>\"'()[],"))
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            let path = (trimmed as NSString).expandingTildeInPath
            return make(from: URL(filePath: path))
        }
        if trimmed.hasPrefix("file://"), let url = URL(string: trimmed) { return make(from: url) }
        var candidate = trimmed
        if !candidate.contains("://"), candidate.contains("."), !candidate.contains(" "), candidate.first?.isLetter == true {
            candidate = "https://" + candidate
        }
        guard let url = URL(string: candidate) else { return nil }
        return make(from: url)
    }

    /// Whitespace separates items, except inside a quoted file path.
    private static func tokens(in text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        for character in text {
            if let open = quote {
                if character == open { quote = nil; tokens.append(current); current = "" } else { current.append(character) }
            } else if character == "\"" || character == "'" {
                if !current.isEmpty { tokens.append(current); current = "" }
                quote = character
            } else if character.isWhitespace {
                if !current.isEmpty { tokens.append(current); current = "" }
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }
}

/// One `/inspiration` run.
@Observable
final class ImportJob: Identifiable {
    enum Status: Equatable {
        case queued
        case running(since: Date)
        case succeeded
        case failed(String)
        case cancelled

        var isActive: Bool {
            switch self {
            case .queued, .running: true
            default: false
            }
        }
    }

    struct LogLine: Identifiable, Equatable {
        enum Kind { case step, text, tool, output, warning, error }
        let id = UUID()
        let date: Date
        let kind: Kind
        let text: String
    }

    let id = UUID()
    let input: ImportInput
    let createdAt = Date.now
    var status: Status = .queued
    var activity = "Wartet"
    var log: [LogLine] = []
    var sessionID: UUID = UUID()
    var entryFolder: URL?
    var report: String?
    var finishedAt: Date?
    var deniedTools: [String] = []

    init(input: ImportInput) {
        self.input = input
    }

    var entryID: String? { entryFolder?.lastPathComponent }

    var resumeCommand: String { "claude --resume \(sessionID.uuidString.lowercased())" }

    func append(_ kind: LogLine.Kind, _ text: String) {
        log.append(LogLine(date: .now, kind: kind, text: text))
        if log.count > 400 { log.removeFirst(log.count - 400) }
    }

    func reset() {
        status = .queued
        activity = "Wartet"
        log = []
        sessionID = UUID()
        entryFolder = nil
        report = nil
        finishedAt = nil
        deniedTools = []
    }
}

/// Runs imports one after another (or a few in parallel) through Claude Code.
@Observable
final class ImportQueue {
    static let executableDefaultsKey = "importClaudePath"
    static let modelDefaultsKey = "importModel"
    static let permissionDefaultsKey = "importPermissionMode"
    static let concurrencyDefaultsKey = "importConcurrency"

    private(set) var jobs: [ImportJob] = []
    private(set) var authStatus: ClaudeCLI.AuthStatus?
    private(set) var cliVersion: String?
    private(set) var isCheckingCLI = false

    @ObservationIgnored private let library: Library
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var terminationObserver: NSObjectProtocol?

    init(library: Library) {
        self.library = library
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.cancelAll() }
        }
    }

    /// Something that keeps imports from working, shown above the drop zone. `nil` when all is fine.
    var problem: String? {
        if executable == nil { return "Claude Code wurde nicht gefunden. In den Einstellungen unter Import den Pfad angeben." }
        if !ClaudeCLI.isSkillInstalled { return "Der Skill /inspiration fehlt unter ~/.claude/skills/inspiration." }
        guard let authStatus else { return nil }
        if !authStatus.isLoggedIn { return authStatus.message }
        if let expires = authStatus.expiresAt, expires.timeIntervalSinceNow < 7 * 86_400 {
            let when = expires.formatted(.relative(presentation: .named))
            return "Die Claude-Anmeldung läuft \(when) ab. Im Terminal „claude“ starten und /login ausführen."
        }
        return nil
    }

    var runningCount: Int { jobs.count { if case .running = $0.status { true } else { false } } }
    var activeCount: Int { jobs.count(where: \.status.isActive) }
    var hasFinishedJobs: Bool { jobs.contains { !$0.status.isActive } }

    // MARK: Settings

    var executable: URL? {
        if let path = UserDefaults.standard.string(forKey: Self.executableDefaultsKey), !path.isEmpty {
            return URL(filePath: (path as NSString).expandingTildeInPath)
        }
        return Self.detectedExecutable
    }

    static let detectedExecutable: URL? = ClaudeCLI.defaultExecutable()

    private var configuration: ImportConfiguration? {
        guard let executable else { return nil }
        let defaults = UserDefaults.standard
        let workspace = Self.workspace
        return ImportConfiguration(
            executable: executable,
            model: ImportModel(rawValue: defaults.string(forKey: Self.modelDefaultsKey) ?? "") ?? .standard,
            permissionMode: ImportPermissionMode(rawValue: defaults.string(forKey: Self.permissionDefaultsKey) ?? "") ?? .allowlist,
            libraryRoot: library.rootURL,
            workspace: workspace
        )
    }

    private var concurrency: Int {
        min(max(UserDefaults.standard.integer(forKey: Self.concurrencyDefaultsKey), 1), 3)
    }

    static let workspace: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = base.appending(path: "Hikari/Import", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    // MARK: Queue

    @discardableResult
    func enqueue(_ inputs: [ImportInput]) -> Int {
        let libraryPath = library.rootURL.standardizedFileURL.path(percentEncoded: false)
        let fresh = inputs.filter { input in
            if case .file(let url) = input, url.standardizedFileURL.path(percentEncoded: false).hasPrefix(libraryPath) { return false }
            return !jobs.contains { $0.input == input && $0.status.isActive }
        }
        jobs.append(contentsOf: fresh.map(ImportJob.init))
        startNext()
        return fresh.count
    }

    func cancel(_ job: ImportJob) {
        if let task = tasks[job.id] {
            task.cancel()
        } else if job.status == .queued {
            job.status = .cancelled
            job.activity = "Abgebrochen"
        }
    }

    func cancelAll() {
        for job in jobs where job.status.isActive { cancel(job) }
    }

    func retry(_ job: ImportJob) {
        guard !job.status.isActive else { return }
        job.reset()
        startNext()
    }

    func remove(_ job: ImportJob) {
        guard !job.status.isActive else { return }
        removeScratch(of: job)
        jobs.removeAll { $0.id == job.id }
    }

    func removeFinished() {
        for job in jobs where !job.status.isActive { removeScratch(of: job) }
        jobs.removeAll { !$0.status.isActive }
    }

    /// Previews and analysis drafts stay after a failure for inspection and go when the job is removed.
    private func removeScratch(of job: ImportJob) {
        let scratch = Self.workspace.appending(path: "scratch/\(job.sessionID.uuidString.lowercased())", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: scratch)
        try? FileManager.default.removeItem(at: ImportRunner.rawLogURL(for: job.sessionID, in: Self.workspace))
    }

    /// Moves the folder of a failed or cancelled import to the Trash, so it can be restored.
    func trashIncompleteFolder(of job: ImportJob) {
        guard let folder = job.entryFolder, !job.status.isActive, job.status != .succeeded else { return }
        NSWorkspace.shared.recycle([folder]) { _, error in
            Task { @MainActor in
                if let error {
                    job.append(.error, "Ordner konnte nicht in den Papierkorb: \(error.localizedDescription)")
                } else {
                    job.append(.step, "Ordner \(folder.lastPathComponent) liegt im Papierkorb")
                    job.entryFolder = nil
                }
            }
        }
    }

    func refreshCLIStatus() {
        guard !isCheckingCLI else { return }
        guard let executable else {
            authStatus = ClaudeCLI.AuthStatus(isLoggedIn: false, message: "Claude Code wurde nicht gefunden. Pfad in den Einstellungen angeben.")
            cliVersion = nil
            return
        }
        isCheckingCLI = true
        Task {
            let (status, version) = await Self.checkCLI(executable)
            authStatus = status
            cliVersion = version
            isCheckingCLI = false
        }
    }

    @concurrent
    nonisolated private static func checkCLI(_ executable: URL) async -> (ClaudeCLI.AuthStatus, String?) {
        (ClaudeCLI.authStatus(executable: executable), ClaudeCLI.version(executable: executable))
    }

    private func startNext() {
        updateDockBadge()
        while runningCount < concurrency, let job = jobs.first(where: { $0.status == .queued }) {
            start(job)
        }
    }

    private func start(_ job: ImportJob) {
        guard let configuration else {
            job.status = .failed("Claude Code wurde nicht gefunden.")
            job.activity = "Claude Code fehlt"
            job.append(.error, "Kein Claude-Programm gefunden. In den Einstellungen den Pfad angeben.")
            return
        }
        guard ClaudeCLI.isSkillInstalled else {
            job.status = .failed("Der Skill /inspiration fehlt.")
            job.activity = "Skill fehlt"
            job.append(.error, "~/.claude/skills/inspiration/SKILL.md wurde nicht gefunden.")
            return
        }
        job.status = .running(since: .now)
        job.activity = "Startet Claude Code"
        job.append(.step, "Startet: \(ClaudeCLI.prompt(for: job.input))")
        let input = job.input
        let sessionID = job.sessionID

        tasks[job.id] = Task { [weak self] in
            let exit = await ImportRunner.run(input: input, sessionID: sessionID, configuration: configuration) { event in
                job.apply(event)
            }
            self?.finish(job, exit: exit)
        }
        updateDockBadge()
    }

    private func finish(_ job: ImportJob, exit: ImportRunner.Exit) {
        tasks[job.id] = nil
        job.finishedAt = .now
        switch exit {
        case .cancelled:
            job.status = .cancelled
            job.activity = "Abgebrochen"
            job.append(.warning, "Abgebrochen")
        case .failedToLaunch(let message):
            job.status = .failed(message)
            job.activity = "Start fehlgeschlagen"
            job.append(.error, message)
        case .exited(let status, let stderr):
            if job.status.isActive, status == 0, let folder = job.entryFolder,
               FileManager.default.fileExists(atPath: folder.appending(path: LibraryScanner.metadataFileName).path(percentEncoded: false)) {
                job.status = .succeeded
                job.activity = "Fertig"
                job.append(.warning, "Claude Code endete ohne Abschlussmeldung, der Eintrag ist aber vollständig gespeichert.")
            } else if job.status.isActive {
                let message = stderr.isEmpty ? "Claude Code endete mit Status \(status) ohne Ergebnis." : stderr
                job.status = .failed(message)
                job.activity = "Fehlgeschlagen"
                job.append(.error, message)
            }
        }
        if job.status == .succeeded, let entryID = job.entryID {
            library.reload()
            job.append(.step, "Eintrag \(entryID) ist gespeichert")
        }
        startNext()
    }

    private func updateDockBadge() {
        let active = activeCount
        NSApp?.dockTile.badgeLabel = active > 0 ? "\(active)" : nil
    }
}

extension ImportJob {
    func apply(_ event: ImportEvent) {
        switch event {
        case .started(let session, let model, let hasSkill, let apiKeySource):
            var parts = ["Claude Code läuft"]
            if let model { parts.append("Modell \(model)") }
            if let apiKeySource, apiKeySource != "none" { parts.append("Anmeldung über \(apiKeySource)") }
            append(.step, parts.joined(separator: ", "))
            if let session, let uuid = UUID(uuidString: session) { sessionID = uuid }
            if !hasSkill { append(.warning, "Claude Code meldet den Skill /inspiration nicht.") }
            activity = "Liest den Skill"
        case .step(let detail):
            activity = detail
            append(.step, detail)
        case .text(let text):
            append(.text, text)
        case .toolUse(_, _, let summary):
            activity = summary
            append(.tool, summary)
        case .toolResult(_, let output, let isError):
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            if isError {
                append(.warning, trimmed.isEmpty ? "Werkzeugfehler" : String(trimmed.prefix(600)))
            } else if !trimmed.isEmpty {
                append(.output, String(trimmed.prefix(600)))
            }
        case .entryFolder(let path):
            let url = URL(filePath: path, directoryHint: .isDirectory)
            if entryFolder != url {
                entryFolder = url
                append(.step, "Eintragsordner: \(url.lastPathComponent)")
            }
        case .rateLimit(let status, let resetsAt):
            guard status != "allowed" else { return }
            let reset = resetsAt.map { " bis \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
            activity = "Nutzungslimit erreicht\(reset)"
            append(.warning, "Nutzungslimit: \(status)\(reset)")
        case .retry(let attempt, let reason):
            append(.warning, "Neuer Versuch \(attempt)\(reason.map { ": \($0)" } ?? "")")
        case .finished(let outcome):
            report = outcome.message
            deniedTools = outcome.deniedTools
            for denial in outcome.deniedTools { append(.warning, "Abgelehnt: \(denial)") }
            var details: [String] = []
            if let seconds = outcome.durationSeconds {
                details.append(Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))
            }
            if outcome.isSuccess {
                status = .succeeded
                activity = (["Fertig"] + details).joined(separator: " · ")
            } else {
                let message = outcome.message ?? "Claude Code meldet: \(outcome.subtype)"
                status = .failed(message)
                activity = "Fehlgeschlagen (\(outcome.subtype))"
                append(.error, message)
            }
        }
    }
}
