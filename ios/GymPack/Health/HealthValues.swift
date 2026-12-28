import Foundation

enum BodyMetric: String, CaseIterable, Identifiable {
    case k5, push, sq, vekt, midje, puls, benk, kneb
    var id: String { rawValue }

    private var definition: (label: String, unit: String, symbol: String, range: ClosedRange<Double>) {
        switch self {
        case .k5: ("5 km", "min:sek", "stopwatch", 600...7200)
        case .push: ("Push-ups", "på rad", "figure.strengthtraining.functional", 0...500)
        case .sq: ("Knebøy på ett minutt", "reps", "figure.strengthtraining.traditional", 0...150)
        case .vekt: ("Vekt", "kg", "scalemass", 25...300)
        case .midje: ("Midje", "cm", "ruler", 30...250)
        case .puls: ("Hvilepuls", "slag/min", "heart", 25...150)
        case .benk: ("Benkpress maks", "kg", "dumbbell", 10...400)
        case .kneb: ("Knebøy maks", "kg", "figure.strengthtraining.traditional", 10...600)
        }
    }

    var label: String { definition.label }
    var symbol: String { definition.symbol }
    var unit: String { definition.unit }
    var isTest: Bool { self == .k5 || self == .push || self == .sq }
    var integerOnly: Bool { self == .push || self == .sq || self == .puls }
    var guidance: String {
        if self == .k5 { return "Skriv en tid fra 10:00 til 120:00, for eksempel 25:30." }
        return
            "Skriv \(integerOnly ? "et heltall" : "et tall") fra \(format(definition.range.lowerBound)) til \(format(definition.range.upperBound))."
    }

    func parse(_ input: String) -> Double? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        let value: Double
        if self == .k5 {
            let parts = text.split(omittingEmptySubsequences: false) { $0 == ":" || $0 == "." }
            guard parts.count == 2, parts[1].count == 2, let minutes = Int(parts[0]), (0...120).contains(minutes),
                let seconds = Int(parts[1]), (0...59).contains(seconds)
            else { return nil }
            value = Double(minutes * 60 + seconds)
        } else {
            guard text.allSatisfy({ $0.isNumber || $0 == "." }), let number = Double(text),
                !integerOnly || number.rounded() == number
            else { return nil }
            value = number
        }
        guard definition.range.contains(value) else { return nil }
        return (value * 100).rounded() / 100
    }

    func format(_ value: Double) -> String {
        guard value.isFinite, abs(value) < 1_000_000 else { return "–" }
        if self == .k5 {
            let seconds = Int(value.rounded())
            return String(format: "%d:%02d", seconds / 60, seconds % 60)
        }
        return HealthText.number(value, decimals: integerOnly ? 0 : 2)
    }

    func withUnit(_ value: Double) -> String {
        self == .k5 ? format(value) : "\(format(value)) \(unit)"
    }
}

enum HealthText {
    static let norwegian = Locale(identifier: "nb_NO")
    // De daglige helsetallene følger samme tidssone som health_put på serveren.
    static let oslo: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
        return calendar
    }()

    static func serverDay(_ date: Date = Date()) -> String {
        let fields = oslo.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", fields.year!, fields.month!, fields.day!)
    }

    static func number(_ value: Double, decimals: Int = 0) -> String {
        value.formatted(.number.locale(norwegian).precision(.fractionLength(0...decimals)))
    }

    static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, (0...86400).contains(seconds) else { return "–" }
        let minutes = Int((seconds / 60).rounded())
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) t \(minutes % 60) min"
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(norwegian))
    }

    static func parseTimestamp(_ iso: String) -> Date? {
        let parser = ISO8601DateFormatter()
        parser.formatOptions.insert(.withFractionalSeconds)
        return parser.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
    }

    static func timestamp(_ iso: String) -> String? {
        guard let date = parseTimestamp(iso) else { return nil }
        return date.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(norwegian))
    }
}

// Samme datogrenser i treningsloggen, helsestatistikken og målingene.
enum LogPeriod: String, CaseIterable, Identifiable {
    case all = "Hele historikken", week = "Siste 7 dager", month = "Siste 30 dager"
    case quarter = "Siste 90 dager", season = "Hele sesongen"

    var id: Self { self }

    func includes(_ day: String, season: Season, today: String) -> Bool {
        switch self {
        case .all: return true
        case .season: return day >= season.start && day <= season.end
        case .week, .month, .quarter:
            let length = self == .week ? 7 : self == .month ? 30 : 90
            return day >= Day.plus(today, 1 - length) && day <= today
        }
    }
}
