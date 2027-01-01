import SwiftUI

@main struct Verify {
    @MainActor static func main() async throws {
        try await networkChecks()
        try trackChecks()
        checkHighlights()
        clubChecks()
        checkCalendar()
        checkRivals()
        precondition(Invitation.parse("https://example.test/#bli-AbC123") == "abc123")
        precondition(Invitation.parse("abc?123") == nil)
        precondition(BodyMetric.k5.parse("25,30") == 1530 && BodyMetric.k5.parse("25:60") == nil)
        precondition(BodyMetric.vekt.parse("78,4") == 78.4 && BodyMetric.vekt.parse("-1") == nil)
        precondition(BodyMetric.push.parse("4,5") == nil)
        precondition(Day.monday("2027-01-03") == "2026-12-28")
        precondition(Day.monday("2027-03-28") == "2027-03-22")
        precondition(!Day.valid("2027-02-29") && Day.valid("2028-02-29"))
        let day = "2027-03-29"
        precondition(LogPeriod.week.includes("2027-03-23", season: Season(), today: day))
        precondition(!LogPeriod.week.includes("2027-03-22", season: Season(), today: day))
        precondition(!LogPeriod.month.includes("2027-03-30", season: Season(), today: day))
        precondition(LogPeriod.season.includes("2027-06-20", season: Season(), today: day))
        let values = [Doc(path: "measures/ada/items/1", data: ["v": 10]),
                      Doc(path: "data/users/ada/2", data: ["v": 20])]
        precondition(BodyMetric.k5.best(in: values)?.id == "1")
        precondition(BodyMetric.push.best(in: values)?.id == "2")
        precondition(BodyMetric.vekt.best(in: values) == nil)
        let now = ISO8601DateFormatter().date(from: "2027-03-27T19:01:00Z")!
        let dates = Reminder.dates(Season(), done: ["2027-03-29"], now: now)
        precondition(dates.count == 28 && dates.first?.day == 28 && dates[1].day == 30)
        precondition(HealthText.oslo.date(from: dates[0]) == ISO8601DateFormatter().date(from: "2027-03-28T18:00:00Z"))
        precondition(Reminder.dates(Season(), done: [], now: Day.date("2027-06-21")).isEmpty)
        let payload: Fields = ["score": 1, "ready": true, "unknown": .array([.null, .object(["p": "ok"])])]
        let roundTrip = try JSONDecoder().decode(Fields.self, from: JSONEncoder().encode(payload))
        precondition(payload == roundTrip)
        let store = AppStore()
        Demo.load(store)
        precondition(store.records("health").contains {
            $0.uid == store.uid && $0.day == HealthText.serverDay() && $0["steps"].int == 6832
        })
        precondition(store.ranking.first?.name == "Ada" && store.records("meals").count == 1)
        let previous = store.score("ada").points
        try await store.put("workouts/ada/items/short", ["day": .string(Day.key()), "sec": 20])
        precondition(store.score("ada").why["short"] != nil && store.score("ada").points == previous)
        try await store.delete("workouts/ada/items/short")
        precondition(store.unread == 2)
        store.markRead()
        precondition(store.unread == 0)
        await store.logout()
        precondition(store.docs.isEmpty && store.me == nil && store.phase == .login)
        let cases = try JSONDecoder().decode(
            [Fields].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
        for row in cases {
            let season = Season(row["season"]!.object)
            let member = Doc(path: "players/test", data: ["fri": row["free"]!])
            let workouts = row["workouts"]!.array.map {
                Doc(path: "workouts/test/items/" + $0.object["id"]!.string, data: $0.object)
            }
            let measures = row["measures"]!.array.map { Doc(path: "measures/test/items/m", data: $0.object) }
            let result = Score(season, player: member, workouts: workouts, measures: measures, replay: true)
            let expected = row["expected"]!.object
            precondition(result.points == expected["n"]!.int && result.sessions == expected["ses"]!.int)
            precondition(result.bonus == expected["tp"]!.int && result.seconds == expected["sec"]!.int)
            precondition(result.daily == expected["daily"]!.object.mapValues(\.int))
            precondition(result.daily.values.reduce(0, +) == result.points)
            precondition(result.weeks == expected["wk"]!.object.mapValues(\.int))
            precondition(result.weeklyBonus == expected["weeklyBonus"]!.object.mapValues(\.string))
            precondition(Set(result.why.keys) == Set(expected["why"]!.object.filter { !$0.value.string.isEmpty }.keys))
        }
        print(
            "OK · Nettverk, lokal lagring, GPX/TCX, økter, helse, profil og \(cases.count) sammenligninger mot scoring.js"
        )
    }
}

@MainActor private func checkRivals() {
    let frames = [[0, 0], [0, 1], [1, 1], [2, 1], [2, 2], [2, 3]].map {
        RivalRace.Frame(day: "2027-01-01", points: $0)
    }
    precondition(RivalRace.overtakes(frames, index: 0) == 1)
    precondition(RivalRace.overtakes(frames, index: 1) == 1)
    let player = Doc(path: "players/a", data: ["rocketLevel": 2])
    precondition(player.rocketLevel(points: 24, goal: 125) == 0)
    precondition(player.rocketLevel(points: 25, goal: 125) == 1)
    precondition(player.rocketLevel(points: 125, goal: 125) == 2)
    let season = Season(["need": 1])
    let workouts = ["2027-01-01", "2027-01-04", "2027-01-18"].map {
        Doc(path: "workouts/a/items/" + $0, data: ["day": .string($0), "sec": 1800, "sport": "lop"])
    }
    let tests = [
        Doc(path: "measures/a/items/1", data: ["day": "2027-01-01", "m": "k5", "v": 1500]),
        Doc(path: "measures/a/items/2", data: ["day": "2027-02-01", "m": "k5", "v": 1350]),
        Doc(path: "measures/a/items/3", data: ["day": "2027-02-01", "m": "vekt", "v": 80]),
    ]
    let score = Score(season, player: player, workouts: workouts, measures: tests, replay: true)
    let runner = RivalRace.Runner(player: player, total: score)
    let stats = RivalStats(for: runner, season: season, workouts: workouts, shared: tests)
    precondition(stats.gain == 10 && stats.records == [.k5: 1350])
    precondition(stats.streak == 2 && stats.sessions == 3 && score.points == 7)
}

@MainActor private func checkHighlights() {
    let store = AppStore()
    var docs = [Doc(path: "players/a", data: ["name": "Ada"]), Doc(path: "players/b", data: ["name": "Liv"])]
    let days = ["2026-12-31", "2027-01-01", "2027-01-01", "2027-01-01", "2027-01-03"]
    for key in ["a", "b"] {
        for (i, day) in days.enumerated() {
            let fields: Fields = ["day": .string(day), "time": "09:30", "sec": 3600, "sport": .string(String(i))]
            docs.append(Doc(path: "workouts/\(key)/items/\(i)", data: fields))
        }
    }
    store.fixture(docs, id: "a")
    let highlights = Highlights(store: store, today: "2027-01-02")
    precondition(highlights.totals.map(\.count) == [3, 2, 3])
    precondition(highlights.challenges.map(\.value) == [2, 6, 6, 1, 3])
    precondition(store.score("a").points == 5)
    precondition(FlightStage.allCases.map { $0.threshold(125) } == [0, 10, 25, 50, 75, 100, 125])
    precondition(FlightStage.current(19, goal: 100) == .clouds && FlightStage.current(20, goal: 100) == .aurora)
    precondition(store.place == 1 && store.rivalGap == nil)
    let first = FlightResult(store: store)
    let revised = docs.filter { !$0.path.hasPrefix("workouts/a/") }
    store.fixture(revised, id: "a")
    let behind = FlightResult(store: store)
    precondition(store.place == 2 && store.rivalGap == "Du er 5 poeng bak Liv.")
    precondition(first.celebration(after: behind) != nil && behind.celebration(after: first) == nil)
}

private func checkCalendar() {
    let plan = Doc(path: "plans/ada/items/group", data: [
        "day": "2028-02-29", "time": "12:00", "sport": "lop", "invited": .array(["bob", "missing", "ada", "bob"])
    ])
    let yes: Fields = ["status": "yes", "plan": .string(plan.path)]
    let response = Doc(path: "plans/bob/items/r-ada-group", data: yes)
    let forged = Doc(path: "plans/tina/items/r-ada-group", data: yes)
    let schedule = TrainingPlans([plan, response, forged], members: ["ada", "bob", "tina"])
    precondition(schedule.plans == [plan])
    precondition(schedule.people(plan) == ["ada", "bob"])
    precondition(schedule.response(plan, "bob") == response)
    precondition(schedule.response(plan, "tina") == nil)
    let base = Doc(path: "workouts/ada/items/a", data: ["day": "2027-01-01", "sport": "lop", "km": 5])
    let record = Doc(path: "workouts/ada/items/b", data: ["day": "2027-01-02", "sport": "lop", "km": 7])
    let tie = Doc(path: "workouts/ada/items/c", data: ["day": "2027-01-03", "sport": "lop", "km": 7])
    let other = Doc(path: "workouts/bob/items/a", data: ["day": "2027-01-04", "sport": "lop", "km": 8])
    let labels = WorkoutRecords.labels([record, base, other, tie])
    precondition(labels == [record.path: "Ny rekord · lengste distanse"])
}
