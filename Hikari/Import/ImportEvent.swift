import Foundation

/// One thing that happened during a Claude Code run, decoded from a `stream-json` line.
nonisolated enum ImportEvent: Equatable, Sendable {
    case started(sessionID: String?, model: String?, hasInspirationSkill: Bool, apiKeySource: String?)
    case step(String)
    case text(String)
    case toolUse(id: String, name: String, summary: String)
    case toolResult(id: String, output: String, isError: Bool)
    case entryFolder(String)
    case rateLimit(status: String, resetsAt: Date?)
    case retry(attempt: Int, reason: String?)
    case finished(ImportOutcome)
}

nonisolated struct ImportOutcome: Equatable, Sendable {
    var isSuccess: Bool
    var subtype: String
    var message: String?
    var durationSeconds: Double?
    var costUSD: Double?
    var deniedTools: [String]
}

nonisolated enum ImportEventDecoder {
    static let entryMarker = "HIKARI_ENTRY:"

    static func decode(_ line: String) -> [ImportEvent] {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String
        else { return [] }

        switch type {
        case "system":
            return decodeSystem(object)
        case "assistant":
            return contentBlocks(object).flatMap(decodeAssistantBlock)
        case "user":
            return contentBlocks(object).compactMap(decodeToolResult).flatMap { $0 }
        case "rate_limit_event":
            guard let info = object["rate_limit_info"] as? [String: Any], let status = info["status"] as? String else { return [] }
            let resetsAt = (info["resetsAt"] as? Double).map { Date(timeIntervalSince1970: $0) }
            return [.rateLimit(status: status, resetsAt: resetsAt)]
        case "result":
            return decodeResult(object)
        default:
            return []
        }
    }

    // MARK: Parts

    private static func decodeSystem(_ object: [String: Any]) -> [ImportEvent] {
        switch object["subtype"] as? String {
        case "init":
            let skills = (object["skills"] as? [Any])?.compactMap { $0 as? String } ?? []
            return [.started(
                sessionID: object["session_id"] as? String,
                model: object["model"] as? String,
                hasInspirationSkill: skills.contains("inspiration"),
                apiKeySource: object["apiKeySource"] as? String
            )]
        case "task_summary":
            guard let detail = object["detail"] as? String, !detail.isEmpty else { return [] }
            return [.step(detail)]
        case "api_retry":
            let attempt = object["attempt"] as? Int ?? 0
            return [.retry(attempt: attempt, reason: object["error"] as? String)]
        default:
            return []
        }
    }

    private static func contentBlocks(_ object: [String: Any]) -> [[String: Any]] {
        guard let message = object["message"] as? [String: Any] else { return [] }
        return message["content"] as? [[String: Any]] ?? []
    }

    private static func decodeAssistantBlock(_ block: [String: Any]) -> [ImportEvent] {
        switch block["type"] as? String {
        case "text":
            guard let text = block["text"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
            var events: [ImportEvent] = [.text(text)]
            if let folder = entryFolder(inReport: text) { events.append(.entryFolder(folder)) }
            return events
        case "tool_use":
            let name = block["name"] as? String ?? "Werkzeug"
            let input = block["input"] as? [String: Any] ?? [:]
            return [.toolUse(id: block["id"] as? String ?? UUID().uuidString, name: name, summary: summary(tool: name, input: input))]
        default:
            return []
        }
    }

    private static func decodeToolResult(_ block: [String: Any]) -> [ImportEvent]? {
        guard block["type"] as? String == "tool_result" else { return nil }
        let output: String
        if let string = block["content"] as? String {
            output = string
        } else if let parts = block["content"] as? [[String: Any]] {
            output = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
        } else {
            output = ""
        }
        var events: [ImportEvent] = [.toolResult(
            id: block["tool_use_id"] as? String ?? "",
            output: output,
            isError: block["is_error"] as? Bool ?? false
        )]
        if let folder = createdFolder(inScriptOutput: output) { events.append(.entryFolder(folder)) }
        return events
    }

    private static func decodeResult(_ object: [String: Any]) -> [ImportEvent] {
        let subtype = object["subtype"] as? String ?? "unknown"
        let isError = object["is_error"] as? Bool ?? (subtype != "success")
        let denials = (object["permission_denials"] as? [[String: Any]] ?? []).map { denial -> String in
            let tool = denial["tool_name"] as? String ?? "?"
            if let input = denial["tool_input"] as? [String: Any], let command = input["command"] as? String {
                return "\(tool): \(command)"
            }
            return tool
        }
        let message = object["result"] as? String
        var events: [ImportEvent] = []
        if let message, let folder = entryFolder(inReport: message) { events.append(.entryFolder(folder)) }
        events.append(.finished(ImportOutcome(
            isSuccess: !isError && subtype == "success",
            subtype: subtype,
            message: message,
            durationSeconds: (object["duration_ms"] as? Double).map { $0 / 1000 },
            costUSD: object["total_cost_usd"] as? Double,
            deniedTools: denials
        )))
        return events
    }

    // MARK: Helpers

    /// The `HIKARI_ENTRY: <path>` line the import prompt asks for at the end of the report.
    static func entryFolder(inReport text: String) -> String? {
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "`*"))
            guard trimmed.hasPrefix(entryMarker) else { continue }
            let path = trimmed.dropFirst(entryMarker.count).trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "`")))
            return path.isEmpty ? nil : path
        }
        return nil
    }

    /// `inspo.py new` prints `{"ok": true, "dir": "...", "saved_at": "..."}`.
    static func createdFolder(inScriptOutput output: String) -> String? {
        guard output.contains("\"saved_at\""),
              let data = output.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dir = object["dir"] as? String
        else { return nil }
        return dir
    }

    /// A short, readable description of a tool call for the progress line.
    static func summary(tool: String, input: [String: Any]) -> String {
        switch tool {
        case "Bash":
            let command = input["command"] as? String ?? ""
            if let step = inspoStep(in: command) { return step }
            if command.hasPrefix("yt-dlp") { return "Video mit yt-dlp laden" }
            if command.contains("gallery-dl") { return "Bilder mit gallery-dl laden" }
            if let description = input["description"] as? String, !description.isEmpty { return description }
            return "Befehl: \(command.prefix(80))"
        case "Read":
            let name = (input["file_path"] as? String).map { ($0 as NSString).lastPathComponent } ?? "Datei"
            return "Sieht sich \(name) an"
        case "Write", "Edit":
            let name = (input["file_path"] as? String).map { ($0 as NSString).lastPathComponent } ?? "Datei"
            return "Schreibt \(name)"
        case "Skill":
            return "Lädt den Skill \(input["skill"] as? String ?? "")"
        default:
            return tool
        }
    }

    private static func inspoStep(in command: String) -> String? {
        guard command.contains("inspo.py") else { return nil }
        let words = command.split(separator: " ").map(String.init)
        guard let index = words.firstIndex(where: { $0.hasSuffix("inspo.py") }), index + 1 < words.count else { return nil }
        switch words[index + 1] {
        case "new": return "Legt den Eintragsordner an"
        case "social": return "Lädt die Medien des Posts"
        case "website": return "Erfasst die Website (Screenshots und Screencast, 2 bis 6 Minuten)"
        case "file": return "Übernimmt die Datei"
        case "fetch": return "Lädt eine Mediendatei"
        case "frames": return "Erzeugt Vorschaubilder"
        case "colors": return "Bestimmt Farben"
        case "meta": return "Schreibt metadata.json"
        default: return "Skript: \(words[index + 1])"
        }
    }
}
