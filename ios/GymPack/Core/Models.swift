import Foundation

typealias Fields = [String: JSON]

// Preserve unknown keys when editing documents written by other clients.
enum JSON: Codable, Hashable, Sendable, ExpressibleByStringLiteral, ExpressibleByBooleanLiteral,
    ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral
{
    case string(String)
    case number(Double)
    case bool(Bool)
    case object(Fields)
    case array([JSON])
    case null

    init(stringLiteral value: String) { self = .string(value) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(floatLiteral value: Double) { self = .number(value) }

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let b = try? value.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? value.decode(Double.self) {
            self = .number(n)
        } else if let s = try? value.decode(String.self) {
            self = .string(s)
        } else if let a = try? value.decode([JSON].self) {
            self = .array(a)
        } else {
            self = .object(try value.decode(Fields.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .string(let s): try container.encode(s)
        case .bool(let b): try container.encode(b)
        case .number(let n): try container.encode(n)
        case .array(let a): try container.encode(a)
        case .object(let d): try container.encode(d)
        }
    }

    var string: String {
        if case .string(let s) = self { return s }
        return ""
    }
    var bool: Bool { self == .bool(true) }
    var double: Double {
        if case .number(let n) = self { return n.isFinite ? n : 0 }
        if let n = Double(string), n.isFinite { return n }
        return 0
    }
    var int: Int { Int(exactly: double.rounded(.towardZero)) ?? 0 }
    var object: Fields {
        if case .object(let d) = self { return d }
        return [:]
    }
    var array: [JSON] {
        if case .array(let a) = self { return a }
        return []
    }
}

struct Doc: Codable, Hashable, Identifiable, Sendable {
    let path: String
    var data: Fields
    subscript(key: String) -> JSON { data[key] ?? .null }
    var id: String {
        guard let slash = path.lastIndex(of: "/") else { return path }
        return String(path[path.index(after: slash)...])
    }
    var uid: String {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        let index = parts.first == "data" ? 2 : 1
        return parts.count > index ? String(parts[index]) : ""
    }
    var day: String { self["day"].string }
    var name: String { String(self["name"].string.prefix(14)) }
    var free: [String] { Array(self["fri"].array.map(\.string).filter(Day.valid).prefix(2)) }
}

extension Date {
    static var millis: Double { (Date().timeIntervalSince1970 * 1000).rounded(.down) }
}

enum Day {
    static var calendar: Calendar { Calendar(identifier: .iso8601) }
    static func key(_ date: Date = Date()) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func time(_ date: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour!, c.minute!)
    }
    static func parsed(_ key: String) -> Date? {
        guard key.utf8.count == 10 else { return nil }
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...9999).contains(parts[0]), (1...12).contains(parts[1]),
            (1...31).contains(parts[2]),
            let d = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)),
            Self.key(d) == key
        else { return nil }
        return d
    }
    static func valid(_ key: String) -> Bool { parsed(key) != nil }
    static func date(_ key: String) -> Date { parsed(key) ?? Date() }
    static func monday(_ key: String) -> String {
        let d = date(key)
        let delta = (calendar.component(.weekday, from: d) + 5) % 7
        return Self.key(calendar.date(byAdding: .day, value: -delta, to: d) ?? d)
    }
    static func plus(_ key: String, _ count: Int) -> String {
        Self.key(calendar.date(byAdding: .day, value: count, to: date(key)) ?? date(key))
    }
    static func label(_ key: String) -> String {
        date(key).formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "nb_NO")))
    }
}
