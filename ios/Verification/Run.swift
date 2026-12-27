import SwiftUI

@main struct Verify {
    @MainActor static func main() async throws {
        try await networkChecks()
        try trackChecks()
        precondition(Invitation.parse("https://example.test/#bli-AbC123") == "abc123")
        precondition(Invitation.parse("abc?123") == nil)
        precondition(BodyMetric.k5.parse("25,30") == 1530 && BodyMetric.k5.parse("25:60") == nil)
        precondition(BodyMetric.vekt.parse("78,4") == 78.4 && BodyMetric.vekt.parse("-1") == nil)
        precondition(BodyMetric.push.parse("4,5") == nil)
        precondition(Day.monday("2027-01-03") == "2026-12-28")
        precondition(Day.monday("2027-03-28") == "2027-03-22")
        precondition(!Day.valid("2027-02-29") && Day.valid("2028-02-29"))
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
            let result = Score(season, player: member, workouts: workouts, measures: measures)
            let expected = row["expected"]!.object
            precondition(result.points == expected["n"]!.int && result.sessions == expected["ses"]!.int)
            precondition(result.bonus == expected["tp"]!.int && result.seconds == expected["sec"]!.int)
            precondition(result.weeks == expected["wk"]!.object.mapValues(\.int))
            precondition(Set(result.why.keys) == Set(expected["why"]!.object.filter { !$0.value.string.isEmpty }.keys))
        }
        print(
            "OK · Nettverk, lokal lagring, GPX/TCX, økter, helse, profil og \(cases.count) sammenligninger mot scoring.js"
        )
    }
}
