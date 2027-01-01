import SwiftUI

struct AlertOptions: Codable {
    var active: Set<String> = []
    var from = 22, to = 7
    func quiet(_ hour: Int) -> Bool {
        from <= to ? hour >= from && hour < to : hour >= from || hour < to
    }
    static func read(_ data: Data) -> Self {
        (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    @MainActor func messages(_ store: AppStore, now: Date) -> [String] {
        guard !active.isEmpty, !quiet(Day.calendar.component(.hour, from: now)) else { return [] }
        let today = Day.key(now), week = Day.monday(today)
        let uid = store.uid, season = store.season, own = store.score(uid)
        var lines = [String]()
        if active.contains("invite") {
            let plans = TrainingPlans(store.records("plans"), members: store.players.map(\.id))
            for plan in plans.plans where plan.day >= today && plan.uid != uid && plans.people(plan).contains(uid)
                && plans.response(plan, uid) == nil {
                lines.append("Invitasjon i kalenderen · \(plan.day) kl. \(plan["time"].string)")
            }
        }
        guard today >= season.start && today <= season.end else { return lines }
        let count = own.weeks[week] ?? 0
        if active.contains("race") {
            let previous = store.players.map { player in
                var row = player
                row.data["fri"] = .array(row.free.filter { $0 < today }.map(JSON.string))
                return Score(season, player: row, workouts: store.workouts.filter { $0.uid == player.id && $0.day < today },
                             measures: store.records("measures").filter { $0.uid == player.id && $0.day < today }).points
            }
            if let i = store.players.firstIndex(where: { $0.id == uid }) {
                let rank = 1 + previous.filter { $0 > previous[i] }.count
                if rank != store.place { lines.append("Fra \(rank). til \(store.place). plass i dag.") }
            }
        }
        if active.contains("bonus"), count == season.need - 1, !own.free.contains(week), season.need <= season.maxWeek {
            lines.append("Én tellende økt igjen til ukebonus.")
        }
        if active.contains("record") {
            let own = store.workouts.filter { $0.uid == uid }
            let labels = WorkoutRecords.labels(own)
            if own.contains(where: { $0.day == today && labels[$0.path] != nil }) {
                lines.append("Ny personlig treningsrekord i dag!")
            }
        }
        if active.contains("group"), store.players.count > 1,
            store.players.allSatisfy({ (store.score($0.id).weeks[week] ?? 0) >= season.need }) {
            lines.append("Alle har nådd ukemålet!")
        }
        if active.contains("sunday"), Day.plus(week, 6) == today {
            lines.append("Søndagsrapport · \(count) av \(season.need) økter denne uka. \(own.points) sesongpoeng.")
        }
        return lines
    }
}

struct SmartNotices: View {
    @Environment(AppStore.self) private var store
    var body: some View { LocalAlerts(uid: store.uid, editing: false, preview: store.preview) }
}

struct AlertsView: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        LocalAlerts(uid: store.uid, editing: true, preview: store.preview).navigationTitle("Smarte varsler")
    }
}

private struct LocalAlerts: View {
    @Environment(AppStore.self) private var store
    @AppStorage private var data: Data
    let editing: Bool

    init(uid: String, editing: Bool, preview: Bool) {
        self.editing = editing
        _data = AppStorage(wrappedValue: Data(), (preview ? "demo." : "") + "alerts." + uid)
    }
    private var options: AlertOptions { AlertOptions.read(data) }
    private func update(_ change: (inout AlertOptions) -> Void) {
        var next = options
        change(&next)
        if let encoded = try? JSONEncoder().encode(next) { data = encoded }
    }
    private func hour(_ title: String, _ path: WritableKeyPath<AlertOptions, Int>) -> some View {
        Picker(title, selection: Binding(get: { options[keyPath: path] }, set: { value in
            update { $0[keyPath: path] = value }
        })) {
            ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
        }
    }
    private func option(_ id: String, _ title: String) -> some View {
        Toggle(title, isOn: Binding(get: { options.active.contains(id) }, set: { value in
            update { if value { $0.active.insert(id) } else { $0.active.remove(id) } }
        }))
    }
    var body: some View {
        if editing {
            Form {
                Section {
                    option("invite", "Invitasjoner til fellesøkter")
                    option("race", "Endret plassering")
                    option("bonus", "Én økt til ukebonus")
                    option("record", "Personlig rekord")
                    option("group", "Alle har nådd ukemålet")
                    option("sunday", "Søndagsrapport")
                } footer: {
                    Text("Velg hva du vil se på forsiden når appen er åpen på denne enheten.")
                }
                Section {
                    hour("Fra", \.from)
                    hour("Til", \.to)
                } header: { Text("Stilletid") } footer: {
                    Text("Velg samme klokkeslett for å slå av stilletid.")
                }
            }
        } else if !options.active.isEmpty {
            TimelineView(.everyMinute) { time in
                let lines = options.messages(store, now: time.date)
                if !lines.isEmpty {
                    Panel {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(lines.indices, id: \.self) { Label(lines[$0], systemImage: "bell") }
                        }.font(.subheadline)
                    }
                }
            }
        }
    }
}
