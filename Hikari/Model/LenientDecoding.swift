import Foundation

/// Decodes a value without failing the surrounding container when the value has an unexpected shape.
nonisolated struct Lenient<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

/// Any JSON value, used for fields whose shape the writer does not guarantee (for example `warnings`).
nonisolated enum JSONValue: Decodable, Hashable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    var displayText: String {
        switch self {
        case .string(let value): value
        case .number(let value): value.formatted()
        case .bool(let value): value ? "ja" : "nein"
        case .array(let values): values.map(\.displayText).joined(separator: ", ")
        case .object(let values):
            values.sorted { $0.key < $1.key }
                .map { "\($0.key): \($0.value.displayText)" }
                .joined(separator: ", ")
        case .null: ""
        }
    }
}

nonisolated enum ISODate {
    static func parse(_ string: String) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [
            [.withInternetDateTime],
            [.withInternetDateTime, .withFractionalSeconds],
            [.withFullDate],
        ] {
            formatter.formatOptions = options
            if let date = formatter.date(from: trimmed) { return date }
        }
        return nil
    }
}

nonisolated extension KeyedDecodingContainer {
    func lenient<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        guard contains(key), let wrapped = try? decodeIfPresent(Lenient<T>.self, forKey: key) else {
            return nil
        }
        return wrapped.value
    }

    func lenientArray<T: Decodable>(_ type: T.Type, forKey key: Key) -> [T] {
        guard contains(key), let items = try? decodeIfPresent([Lenient<T>].self, forKey: key) else {
            return []
        }
        return items.compactMap(\.value)
    }

    func lenientString(forKey key: Key) -> String? {
        if let value = lenient(String.self, forKey: key) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : value
        }
        if let value = lenient(Double.self, forKey: key) { return value.formatted() }
        return nil
    }

    func lenientStrings(forKey key: Key) -> [String] {
        let values = lenientArray(String.self, forKey: key)
        if !values.isEmpty { return values.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
        guard let single = lenient(String.self, forKey: key) else { return [] }
        return single.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    func lenientInt(forKey key: Key) -> Int? {
        if let value = lenient(Int.self, forKey: key) { return value }
        if let value = lenient(Double.self, forKey: key), value.isFinite { return Int(value) }
        if let value = lenient(String.self, forKey: key) { return Int(value) }
        return nil
    }

    func lenientDouble(forKey key: Key) -> Double? {
        if let value = lenient(Double.self, forKey: key) { return value }
        if let value = lenient(String.self, forKey: key) { return Double(value) }
        return nil
    }

    func lenientBool(forKey key: Key) -> Bool? {
        if let value = lenient(Bool.self, forKey: key) { return value }
        if let value = lenient(Int.self, forKey: key) { return value != 0 }
        return nil
    }

    func lenientDate(forKey key: Key) -> Date? {
        lenientString(forKey: key).flatMap(ISODate.parse)
    }

    func lenientURL(forKey key: Key) -> URL? {
        guard let string = lenientString(forKey: key)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: string), url.scheme != nil
        else { return nil }
        return url
    }
}
