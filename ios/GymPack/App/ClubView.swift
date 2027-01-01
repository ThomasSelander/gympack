import SwiftUI

extension AppStore {
    var pastSeasons: [Season] {
        docs.filter { $0.path == "seasons/" + $0.id && Day.valid($0["start"].string) && Day.valid($0["end"].string) }
            .map { Season($0.data) }.filter { $0.start <= $0.end }.sorted { $0.start > $1.start }
    }
}

enum Contest: String, CaseIterable {
    case steps, km, stable, climb, team, earth

    var details: (title: String, rule: String, unit: String, days: Int) {
        switch self {
        case .steps: ("Skrittkampen", "Flest delte skritt.", "skritt", 7)
        case .km: ("Kilometerjakten", "Flest kilometer fra registrerte økter.", "km", 7)
        case .stable: ("Stabilitet", "Flest kalenderuker med nådd øktmål.", "uker", 30)
        case .climb: ("Everest", "Nå 8 849 høydemeter.", "m", 90)
        case .team: ("Lagkamp", "Minst to per lag. Flest tellende økter vinner.", "økter", 7)
        case .earth: ("Jorda rundt", "Samle 40 075 km sammen.", "km", 365)
        }
    }

    func value(_ event: Doc, season: Season, workouts: [Doc], health: [Doc], today: String) -> Double? {
        var stored = season.data
        for key in ["minMin", "maxDay", "maxWeek", "need"] where event.data[key] != nil {
            stored[key] = event[key]
        }
        var rules = Season(stored)
        rules.start = event["start"].string
        rules.end = min(today, event["end"].string)
        func inside(_ row: Doc) -> Bool { row.day >= rules.start && row.day <= rules.end }
        if self == .steps {
            let days = health.filter(inside).compactMap { row -> Double? in
                guard case let .number(n) = row["steps"], (0...150000).contains(n) else { return nil }
                return n
            }
            return days.isEmpty ? nil : days.reduce(0, +)
        }
        if self == .team || self == .stable {
            let score = Score(rules, workouts: workouts)
            return Double(self == .team ? score.sessions : score.weeks.values.filter { $0 >= rules.need }.count)
        }
        return workouts.filter(inside).reduce(0) { $0 + max(0, $1[self == .climb ? "elev" : "km"].double) }
    }

    func label(_ n: Double?) -> String {
        guard let n else { return "Ingen delte tall" }
        return n.formatted(.number.precision(.fractionLength(0...2))) + " " + details.unit
    }
}

struct ClubView: View {
    @Environment(AppStore.self) private var store
    @State private var kind = Contest.steps
    @State private var duration = 7
    @State private var expanded = false
    @State private var busy = false
    private var events: [Doc] {
        store.records("contests").filter {
            Day.valid($0["start"].string) && Day.valid($0["end"].string) && $0["start"].string <= $0["end"].string
        }.sorted { $0["created"].double > $1["created"].double }
    }

    var body: some View {
        List {
            Section {
                Button {
                    expanded.toggle()
                } label: {
                    Label(expanded ? "Avbryt" : "Ny konkurranse", systemImage: expanded ? "xmark" : "plus.circle")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                if expanded {
                    Picker("Konkurranse", selection: $kind) {
                        ForEach(Contest.allCases, id: \.self) { item in Text(item.details.title).tag(item) }
                    }.onChange(of: kind) { _, new in duration = new.details.days }
                    Picker("Varighet", selection: $duration) {
                        ForEach([7, 30, 90, 365], id: \.self) { Text("\($0) dager").tag($0) }
                    }
                    Text(kind.details.rule + " Starter i dag. Alle melder seg på selv.").font(.footnote)
                    Button("Opprett konkurranse") { create() }.disabled(busy || store.offline)
                }
            } footer: {
                Text("Delta når du vil. Resultatene gir ingen ekstra sesongpoeng.")
            }
            ForEach(events, id: \.path) { event in
                if let type = Contest(rawValue: event["kind"].string) {
                    Section { ContestCard(event: event, kind: type) }
                }
            }
            Section {
                if store.pastSeasons.isEmpty {
                    Text("Avsluttede sesonger vises her når neste sesong starter.").foregroundStyle(.secondary)
                }
                ForEach(store.pastSeasons, id: \.start) { season in
                    let results = RivalRace(store: store, season: season, replay: false).runners
                    NavigationLink {
                        RivalView(uid: store.uid, mode: .wrapped, season: season)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(season.start) – \(season.end)").bold()
                            ForEach(results.filter { $0.rank <= 3 && $0.total.points > 0 }) { row in
                                Text("\(row.rank). \(row.player.name) · \(row.total.points) poeng")
                            }
                            if let best = results.map(\.total.km).max(), best > 0 {
                                let names = results.filter { $0.total.km == best }.map(\.player.name).joined(separator: ", ")
                                Text("Lengst distanse · \(names) · \(Contest.km.label(best))").font(.footnote)
                            }
                        }
                    }
                }
            } header: { Text("Sesonghistorikk") } footer: { Text("Basert på resultatene som fortsatt er delt.") }
        }
        .navigationTitle("Konkurranser")
    }

    private func create() {
        busy = true
        let today = Day.key()
        var data = store.season.data.filter { ["minMin", "maxDay", "maxWeek", "need"].contains($0.key) }
        data["kind"] = .string(kind.rawValue)
        data["start"] = .string(today)
        data["end"] = .string(Day.plus(today, duration - 1))
        data["created"] = .number(Date.millis)
        Task {
            defer { busy = false }
            do {
                try await store.put("contests/\(store.uid)/items/\(UUID().uuidString)", data)
                expanded = false
            } catch { store.toast(error.localizedDescription) }
        }
    }
}

private struct ContestCard: View {
    @Environment(AppStore.self) private var store
    let event: Doc
    let kind: Contest
    @State private var busy = false
    @State private var confirm = false
    private struct Result: Identifiable {
        let player: Doc
        let team: String
        let value: Double?
        var id: String { player.id }
    }
    private var sharing: Bool { store.healthStatus["share"]?.bool == true }
    private var results: [Result] {
        let entries = store.records("entries").filter { $0["contest"].string == event.path }
        return store.players.compactMap { p -> Result? in
            guard let entry = entries.first(where: { $0.uid == p.id }) else { return nil }
            let team = entry["team"].string
            guard kind != .team || ["A","B"].contains(team) else { return nil }
            let health = store.records("health").filter { $0.uid == p.id && ($0.uid != store.uid || sharing) }
            let value = kind.value(event, season: store.season, workouts: store.workouts.filter { $0.uid == p.id },
                                   health: health, today: Day.key())
            return Result(player: p, team: team, value: value)
        }.sorted { ($0.value ?? -1) > ($1.value ?? -1) }
    }
    private func sum(_ list: [Result]) -> String { kind.label(list.reduce(0) { $0 + ($1.value ?? 0) }) }

    var body: some View {
        let rows = results
        let ended = event["end"].string < Day.key()
        VStack(alignment: .leading, spacing: 12) {
            Text(kind.details.title + (ended ? " · avsluttet" : "")).font(.headline)
            Text("\(event["start"].string) – \(event["end"].string) · \(store.player(event.uid)?.name ?? "")")
                .font(.caption).foregroundStyle(.secondary)
            if kind == .earth { Text("Felles mål · \(sum(rows)) av 40 075 km").bold() }
            if kind == .team {
                ForEach(["A", "B"], id: \.self) { team in
                    let members = rows.filter { $0.team == team }
                    LabeledContent("Lag \(team) · \(members.count)", value: sum(members)).bold()
                }
                Text(kind.details.rule).font(.footnote)
            }
            if rows.isEmpty { Text("Ingen påmeldte ennå.").foregroundStyle(.secondary) }
            ForEach(rows) { row in
                let prefix = kind == .team ? "Lag \(row.team) · " : ""
                let goal = kind == .climb && (row.value ?? 0) >= 8849
                LabeledContent(prefix + row.player.name, value: kind.label(row.value) + (goal ? " · I mål" : ""))
            }
            if kind == .steps && !sharing {
                Text("For å delta må du dele skritt med gruppa i helseinnstillingene.").font(.footnote)
            }
            if rows.contains(where: { $0.id == store.uid }) {
                Button("Meld meg av") { update(nil) }
            } else if !ended && (kind != .steps || sharing) {
                if kind == .team {
                    Button("Bli med på lag A") { update("A") }
                    Button("Bli med på lag B") { update("B") }
                } else { Button("Bli med") { update("") } }
            }
            if event.uid == store.uid {
                Button("Slett konkurranse", role: .destructive) { confirm = true }
                    .confirmationDialog("Slette konkurransen for alle? Øktene blir stående.", isPresented: $confirm) {
                        Button("Slett", role: .destructive) { update(nil, remove: true) }
                    }
            }
        }.buttonStyle(.borderless).disabled(busy || store.offline)
    }

    private func update(_ team: String?, remove: Bool = false) {
        busy = true
        let path = "entries/\(store.uid)/items/\(event.uid)-\(event.id)"
        Task {
            defer { busy = false }
            do {
                if let team {
                    try await store.put(path, ["contest": .string(event.path), "team": .string(team)])
                } else { try await store.delete(remove ? event.path : path) }
            } catch { store.toast(error.localizedDescription) }
        }
    }
}
