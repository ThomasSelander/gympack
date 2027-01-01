import Foundation

@MainActor func clubChecks() {
    let day = "2027-01-05"
    let event = Doc(path: "contests/a/items/x", data: ["start": "2027-01-01", "end": "2027-01-30"])
    let row = Doc(path: "workouts/a/items/a", data: ["day": .string(day), "km": 5, "elev": 30, "sec": 1800])
    let health = Doc(path: "health/a/items/a", data: ["day": .string(day), "steps": 3800])
    let rules = Season(["need": 1])
    for (type, expected) in [(Contest.steps,3800),(.km,5),(.stable,1),(.climb,30),(.team,1),(.earth,5)] {
        let value = type.value(event, season: rules, workouts: [row], health: [health], today: day)
        precondition(value == Double(expected))
    }
    precondition(Contest.steps.value(event, season: rules, workouts: [], health: [], today: day) == nil)
    precondition(Contest.km.value(event, season: rules, workouts: [row], health: [], today: "2027-01-03") == 0)
    var originalRules = event
    originalRules.data["minMin"] = 45
    precondition(Contest.team.value(originalRules, season: rules, workouts: [row], health: [], today: day) == 0)
    let user = Doc(path: "players/a", data: ["fri": .array(["2026-01-05", "2027-01-04", "2027-01-11", "2027-01-18"])])
    precondition(Score(rules, player: user).free == ["2027-01-04", "2027-01-11"])
    var opts = AlertOptions()
    precondition(opts.quiet(22) && opts.quiet(6) && !opts.quiet(7))
    opts.from = 7
    precondition(!opts.quiet(7))
    let store = AppStore()
    let members = [Doc(path: "players/a", data: ["name": "Ada"]), Doc(path: "players/b", data: ["name": "Bo"])]
    let plan = Doc(path: "plans/b/items/tur", data: [
        "invited": .array(["a"]), "day": "2027-01-10", "time": "15:00", "sport": "tur",
    ])
    let answer = Doc(path: "plans/a/items/r-b-tur", data: ["plan": .string(plan.path), "status": "no"])
    let archive = Doc(path: "seasons/2025-01-01", data: ["start": "2025-01-01", "end": "2025-06-30", "need": 2])
    let now = Day.date("2027-01-10")
    store.fixture(members + [row,plan,archive], id: "a")
    precondition(store.pastSeasons.count == 1 && store.pastSeasons.first?.need == 2)
    precondition(opts.messages(store, now: now).isEmpty)
    opts.active = ["invite","sunday"]
    precondition(opts.messages(store, now: now) == [
        "Invitasjon i kalenderen · 2027-01-10 kl. 15:00",
        "Søndagsrapport · 1 av 3 økter denne uka. 1 sesongpoeng.",
    ])
    store.fixture(members + [row,plan,answer], id: "a")
    opts.active = ["invite"]
    precondition(opts.messages(store, now: now).isEmpty)
}
