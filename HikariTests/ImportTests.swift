import Foundation
import Testing
@testable import Hikari

@Suite("Import input parsing")
struct ImportInputTests {
    @Test func splitsLinksAndKeepsOrder() {
        let inputs = ImportInput.parse("""
        https://x.com/a/status/1
        stripe.press  https://x.com/a/status/1
        <https://www.instagram.com/p/abc/>
        nonsense
        """)
        #expect(inputs.map(\.displayString) == [
            "https://x.com/a/status/1",
            "https://stripe.press",
            "https://www.instagram.com/p/abc/",
        ])
    }

    @Test func acceptsExistingFilesOnly() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "Hikari Test \(UUID().uuidString).png")
        try Data([0]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let inputs = ImportInput.parse("\"\(file.path(percentEncoded: false))\" /does/not/exist.png")
        #expect(inputs == [.file(file.standardizedFileURL)])
        #expect(ImportInput.make(from: URL(string: "ftp://example.com")!) == nil)
    }
}

@Suite("Claude stream decoding")
struct ImportEventDecoderTests {
    @Test func decodesInitStepsAndResult() {
        let lines = [
            #"{"type":"system","subtype":"init","session_id":"f38e1877-0695-4d1e-8518-93e0f6b863fc","model":"claude-opus-5-5","skills":["inspiration","review"],"apiKeySource":"none"}"#,
            #"{"type":"system","subtype":"task_summary","detail":"Website erfassen"}"#,
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"uv run -q /Users/me/.claude/skills/inspiration/scripts/inspo.py new","description":"x"}}]}}"#,
            #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"{\"ok\": true, \"dir\": \"/Users/me/Dropbox/Inspiration/2026-11-27_15-00-00\", \"saved_at\": \"2026-11-27T15:00:00+01:00\"}","is_error":false}]}}"#,
            #"{"type":"rate_limit_event","rate_limit_info":{"status":"allowed","resetsAt":1795802400}}"#,
            #"{"type":"result","subtype":"success","is_error":false,"duration_ms":6378,"total_cost_usd":0.5,"result":"Gespeichert.\nHIKARI_ENTRY: /Users/me/Dropbox/Inspiration/2026-11-27_15-00-00","permission_denials":[{"tool_name":"Bash","tool_input":{"command":"curl x"}}]}"#,
            "not json",
        ]
        let events = lines.flatMap(ImportEventDecoder.decode)
        #expect(events.first == .started(sessionID: "f38e1877-0695-4d1e-8518-93e0f6b863fc", model: "claude-opus-5-5", hasInspirationSkill: true, apiKeySource: "none"))
        #expect(events.contains(.step("Website erfassen")))
        #expect(events.contains(.toolUse(id: "t1", name: "Bash", summary: "Legt den Eintragsordner an")))
        #expect(events.filter { if case .entryFolder = $0 { true } else { false } }.count == 2)
        guard case .finished(let outcome) = events.last else {
            Issue.record("missing result")
            return
        }
        #expect(outcome.isSuccess)
        #expect(outcome.durationSeconds == 6.378)
        #expect(outcome.deniedTools == ["Bash: curl x"])
    }

    @Test func reportsFailures() {
        let events = ImportEventDecoder.decode(#"{"type":"result","subtype":"error_during_execution","is_error":true}"#)
        guard case .finished(let outcome) = events.last else {
            Issue.record("missing result")
            return
        }
        #expect(!outcome.isSuccess)
        #expect(outcome.subtype == "error_during_execution")
    }

    @Test func readsEntryMarkerInFormattedReports() {
        #expect(ImportEventDecoder.entryFolder(inReport: "Fertig.\n`HIKARI_ENTRY: /a/b`") == "/a/b")

        #expect(ImportEventDecoder.entryFolder(inReport: "nichts") == nil)
    }
}

@Suite("Claude arguments")
struct ClaudeArgumentTests {
    private let configuration = ImportConfiguration(
        executable: URL(filePath: "/usr/bin/true"),
        model: .opus,
        permissionMode: .allowlist,
        libraryRoot: URL(filePath: "/Users/me/Dropbox/Inspiration", directoryHint: .isDirectory),
        workspace: URL(filePath: "/tmp/hikari", directoryHint: .isDirectory)
    )

    @Test func buildsUnattendedSkillRun() {
        let session = UUID()
        let arguments = ClaudeCLI.arguments(
            for: .url(URL(string: "https://stripe.press")!),
            sessionID: session,
            configuration: configuration,
            scratch: URL(filePath: "/tmp/hikari/scratch/x", directoryHint: .isDirectory)
        )
        #expect(arguments.starts(with: ["-p", "/inspiration https://stripe.press"]))
        #expect(arguments.contains("stream-json"))
        #expect(arguments.contains(session.uuidString.lowercased()))
        #expect(arguments.contains("dontAsk"))
        #expect(arguments.contains("Bash(uv run *)"))
        #expect(arguments.contains("Bash(rm -rf /Users/me/Dropbox/Inspiration/*)"))
        #expect(!arguments.contains("Bash(rm *)"))
        #expect(arguments.suffix(2) == ["--model", "opus"])
    }

    @Test func stripsCredentialOverrides() {
        let environment = ClaudeCLI.environment()
        for key in ClaudeCLI.strippedEnvironment { #expect(environment[key] == nil) }
        #expect(environment["PATH"]?.contains("/opt/homebrew/bin") == true)
    }

    @Test func terminatesWholeProcessTree() async throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "sleep 30 & sleep 30 & wait"]
        try process.run()
        try await Task.sleep(for: .milliseconds(300))
        ClaudeCLI.terminateTree(process.processIdentifier)
        try await Task.sleep(for: .milliseconds(500))
        #expect(!process.isRunning)
        let check = try ClaudeCLI.runAndCapture(URL(filePath: "/usr/bin/pgrep"), arguments: ["-P", "\(process.processIdentifier)"], timeout: 5)
        #expect(check.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

@Suite("Pipe line splitting")
struct LineBufferTests {
    @Test func splitsOnlyAtNewlinesAcrossChunks() {
        let buffer = ImportRunner.LineBuffer()
        let big = String(repeating: "a", count: 2_000_000)
        var lines = buffer.append(Data("{\"t\":\"x\u{2028}y\"}\n{\"big\":\"".utf8))
        lines += buffer.append(Data(big.utf8))
        lines += buffer.append(Data("\"}\npartial".utf8))
        #expect(lines.count == 2)
        #expect(lines[0] == "{\"t\":\"x\u{2028}y\"}")
        #expect(lines[1].count == big.count + 10)
        #expect(buffer.flush() == "partial")
    }

    @Test func readsLargeOutputFromAProcess() async throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "head -c 3000000 /dev/zero | tr '\\\\0' 'a'; echo; echo done"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        var lines: [String] = []
        for await line in ImportRunner.lines(from: pipe.fileHandleForReading) { lines.append(line) }
        #expect(lines.count == 2)
        #expect(lines.first?.count == 3_000_000)
        #expect(lines.last == "done")
    }
}

@Suite("Claude login status")
struct ClaudeAuthTests {
    @Test func readsExpiryFromParentheses() throws {
        let date = try #require(ClaudeCLI.expiryDate("between 2026-12-20 and 2026-12-23 (2026-12-23T01:50:58.187Z)"))
        #expect(date == ISODate.parse("2026-12-23T01:50:58.187Z"))
        #expect(ClaudeCLI.expiryDate("unbekannt") == nil)
    }
}
