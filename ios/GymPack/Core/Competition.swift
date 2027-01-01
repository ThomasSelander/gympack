import Foundation

struct Season: Equatable, Sendable {
    var start = "2026-12-28", end = "2027-06-20"
    var goal = 125, minMin = 20, maxDay = 2, maxWeek = 5, need = 3
    init(_ data: Fields = [:]) {
        if let s = data["start"]?.string, Day.valid(s) { start = s }
        if let s = data["end"]?.string, Day.valid(s) { end = s }
        if let v = data["goal"]?.int, v > 0 { goal = max(10, v) }
        if let v = data["minMin"]?.int { minMin = min(2880, max(0, v)) }
        if let v = data["maxDay"]?.int, v > 0 { maxDay = v }
        if let v = data["maxWeek"]?.int, v > 0 { maxWeek = min(14, v) }
        if let v = data["need"]?.int, v > 0 { need = min(14, v) }
    }
    var data: Fields {
        [
            "start": .string(start), "end": .string(end), "goal": .number(Double(goal)),
            "minMin": .number(Double(minMin)), "maxDay": .number(Double(maxDay)),
            "maxWeek": .number(Double(maxWeek)), "need": .number(Double(need)),
        ]
    }
    var week: String { Day.monday(max(start, Day.key())) }
}

struct Score: Sendable {
    var points = 0, sessions = 0, seconds = 0, bonus = 0
    var km = 0.0
    var why = [String: String]()
    var daily = [String: Int]()
    var weeks = [String: Int]()
    var weeklyBonus = [String: String]()
    var records = [String: Double]()
    var free = [String]()

    func completed(_ week: String, season: Season) -> Bool {
        weeks[week, default: 0] >= season.need || free.contains(week)
    }

    // Mirror scoring.js. Only public measurements are passed to this calculation.
    init(_ season: Season = Season(), player: Doc? = nil, workouts: [Doc] = [], measures: [Doc] = [], replay: Bool = false) {
        let first = Day.monday(season.start)
        for day in player?.free ?? [] where day >= first && day <= season.end && !free.contains(day) {
            free.append(day)
            if free.count == 2 { break }
        }
        let breaks = free
        func weekly(_ key: String, _ count: Int) -> Int {
            max(count + (count >= season.need ? 1 : 0), breaks.contains(key) ? 3 : 0)
        }
        if replay {
            for key in breaks { daily[key] = weekly(key, 0) }
        }
        var day = ""
        var week = ""
        var nextWeek = ""
        var dayCount = 0
        let ordered = workouts.map { ($0.day + ($0["time"].string.isEmpty ? "12:00" : $0["time"].string) + $0.id, $0) }
            .sorted { $0.0 < $1.0 }
        for (_, w) in ordered {
            let sec = w["sec"].int
            guard sec > 0, sec <= 172800 else {
                why[w.id] = "Ugyldig varighet"
                continue
            }
            if day != w.day {
                day = w.day
                // Øktene er sortert. Beregn bare kalendergrensene ved ukeskifte.
                if day >= nextWeek {
                    week = Day.monday(day)
                    nextWeek = Day.plus(week, 7)
                }
                dayCount = 0
            }
            if day < season.start || day > season.end {
                why[w.id] = "Utenfor sesongen"
            } else if sec < season.minMin * 60 {
                why[w.id] = "Under \(season.minMin) minutter"
            } else if dayCount >= season.maxDay {
                why[w.id] = "Maks \(season.maxDay) per dag"
            } else if weeks[week, default: 0] >= season.maxWeek {
                why[w.id] = "Maks \(season.maxWeek) per uke"
            } else {
                dayCount += 1
                weeks[week, default: 0] += 1
                let count = weeks[week, default: 0]
                if count >= season.need && weeklyBonus[week] == nil && weekly(week, count) > weekly(week, 0) {
                    weeklyBonus[week] = w.id
                }
                if replay {
                    let gain = weekly(week, count) - weekly(week, count - 1)
                    if gain > 0 { daily[day, default: 0] += gain }
                }
                sessions += 1
                seconds += sec
                km += w["km"].double
            }
        }
        for week in Set(weeks.keys).union(free) {
            let n = weeks[week, default: 0]
            points += weekly(week, n)
        }
        for kind in ["k5", "push", "sq"] {
            let improves: (Double, Double) -> Bool = kind == "k5" ? (<) : (>)
            var best = [String: Double]()
            var results = [String: [Doc]]()
            for m in measures where m["m"].string == kind && m.day <= season.end && Day.valid(m.day) {
                guard case .number(let value) = m["v"] else { continue }
                let month = String(m.day.prefix(7))
                if replay { results[month, default: []].append(m) }
                if best[month].map({ improves(value, $0) }) ?? true { best[month] = value }
            }
            for month in best.keys.sorted() {
                guard let result = best[month] else { continue }
                if let top = records[kind] {
                    guard improves(result, top) else { continue }
                    if month >= String(season.start.prefix(7)) {
                        records[month + kind] = 1
                        bonus += 1
                        if replay, let first = results[month]?.filter({ improves($0["v"].double, top) }).map(\.day).min() {
                            daily[first, default: 0] += 1
                        }
                    }
                }
                records[kind] = result
            }
        }
        points += bonus
    }
}
