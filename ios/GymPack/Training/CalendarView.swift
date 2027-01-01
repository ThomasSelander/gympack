import SwiftUI

private func chronological(_ lhs: Doc, _ rhs: Doc) -> Bool {
    (lhs.day, lhs["time"].string, lhs["created"].double, lhs.id)
        < (rhs.day, rhs["time"].string, rhs["created"].double, rhs.id)
}

enum WorkoutRecords {
    static func labels(_ workouts: [Doc]) -> [String: String] {
        var best = [[String]: Double]()
        var labels = [String: String]()
        for row in workouts.sorted(by: chronological) {
            let distance = row["km"].double > 0
            let metric = distance ? "km" : "sec"
            let value = row[metric].double
            guard value > 0 else { continue }
            let sport = row["sport"].string
            let key = [row.uid, sport, sport == "annet" ? row["own"].string : "", metric]
            if let old = best[key] {
                guard value > old else { continue }
                labels[row.path] = distance ? "Ny rekord · lengste distanse" : "Ny rekord · lengste varighet"
            }
            best[key] = value
        }
        return labels
    }
}

struct TrainingPlans {
    let plans: [Doc]
    private let rows: [String: Doc]
    let members: [String]

    init(_ documents: [Doc], members: [String]) {
        self.members = members
        rows = Dictionary(documents.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        plans = documents.filter { row in
            members.contains(row.uid) && !row.id.hasPrefix("r-")
                && row.id.wholeMatch(of: #/[a-zA-Z0-9_-]{1,64}/#) != nil
                && Day.valid(row.day) && Sport.keys.contains(row["sport"].string)
                && row["time"].string.wholeMatch(of: #/([01][0-9]|2[0-3]):[0-5][0-9]/#) != nil
        }.sorted(by: chronological)
    }

    func people(_ plan: Doc) -> [String] {
        let invited = Set(plan["invited"].array.map(\.string))
        return [plan.uid] + members.filter { $0 != plan.uid && invited.contains($0) }
    }

    func responsePath(_ plan: Doc, _ uid: String) -> String {
        "plans/\(uid)/items/r-\(plan.uid)-\(plan.id)"
    }

    func response(_ plan: Doc, _ uid: String) -> Doc? {
        if uid == plan.uid { return plan }
        guard people(plan).contains(uid), let doc = rows[responsePath(plan, uid)], doc["plan"].string == plan.path,
            ["yes", "no"].contains(doc["status"].string)
        else { return nil }
        return doc
    }
}

private func workoutCount(_ number: Int) -> String { number == 1 ? "1 økt" : "\(number) økter" }

private func sportColor(_ key: String) -> Color {
    let colors: [Color] = [.orange, .purple, .teal, .green, .cyan, .blue, .pink, .indigo, .gray]
    guard let index = Sport.keys.firstIndex(of: key), index < colors.count else { return .gray }
    return colors[index]
}

struct TrainingCalendarView: View {
    @Environment(AppStore.self) private var store
    @State private var page: String
    @State private var day = Day.key()
    @State private var group = false
    @State private var adding = false

    init(activity: Bool = false) {
        _page = State(initialValue: activity ? "Aktivitet" : "Kalender")
    }

    var body: some View {
        let schedule = TrainingPlans(store.records("plans"), members: store.players.map(\.id))
        let mine = schedule.plans.filter { schedule.people($0).contains(store.uid) }
        VStack {
            Picker("Visning", selection: $page) {
                ForEach(["Kalender", "Planer", "Aktivitet"], id: \.self) { Text($0) }
            }.pickerStyle(.segmented).padding(.horizontal, GP.gutter)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    switch page {
                    case "Aktivitet": GroupActivity()
                    case "Planer":
                        let today = Day.key()
                        let upcoming = mine.filter { $0.day >= today }
                        let previous = mine.filter { $0.day < today }.reversed()
                        Button("Planlegg økt", systemImage: "plus") { adding = true }
                            .buttonStyle(PrimaryButtonStyle())
                        Text("Mine planer og invitasjoner").font(.headline)
                        if upcoming.isEmpty { Text("Du har ingen kommende planer.").foregroundStyle(.secondary) }
                        ForEach(upcoming, id: \.path) { PlanCard(plan: $0, schedule: schedule) }
                        if !previous.isEmpty {
                            Text("Tidligere planer").font(.headline)
                            ForEach(previous, id: \.path) { PlanCard(plan: $0, schedule: schedule) }
                        }
                    default:
                        let events = group ? schedule.plans : mine
                        let sessions = store.workouts.filter { group || $0.uid == store.uid }
                        let byDay = Dictionary(grouping: sessions, by: \.day)
                        Picker("Vis økter for", selection: $group) {
                            Text("Mine").tag(false)
                            Text("Gruppa").tag(true)
                        }.pickerStyle(.segmented)
                        MonthGrid(day: $day, byDay: byDay, plans: Set(events.map(\.day)), group: group)
                        HStack {
                            Text(Day.label(day)).font(.headline)
                            Spacer()
                            Button("I dag") { day = Day.key() }.frame(minHeight: 44)
                            Button("Planlegg", systemImage: "plus") { adding = true }.buttonStyle(.bordered)
                        }
                        ForEach(events.filter { $0.day == day }, id: \.path) { PlanCard(plan: $0, schedule: schedule) }
                        let labels = WorkoutRecords.labels(sessions)
                        let selected = byDay[day] ?? []
                        if selected.isEmpty {
                            Text("Ingen økter registrert denne dagen.").font(.subheadline).foregroundStyle(.secondary)
                        }
                        ForEach(selected.sorted(by: chronological), id: \.path) { workout in
                            Panel { WorkoutPost(workout: workout, record: labels[workout.path]) }
                        }
                        WorkoutHeatmap(byDay: byDay)
                    }
                }
                .padding(GP.gutter)
            }
            .id(page)
            .refreshable { await store.refresh() }
        }
        .navigationTitle("Treningskalender")
        .background(GP.background)
        .sheet(isPresented: $adding) {
            PlanEditor(day: day) { key in
                day = key
                page = "Planer"
            }
        }
    }
}

private struct MonthGrid: View {
    @Environment(AppStore.self) private var store
    @Binding var day: String
    let byDay: [String: [Doc]]
    let plans: Set<String>
    let group: Bool

    private func move(_ count: Int) {
        let first = Day.date(String(day.prefix(7)) + "-01")
        if let changed = Day.calendar.date(byAdding: .month, value: count, to: first) { day = Day.key(changed) }
    }

    var body: some View {
        let month = day.prefix(7)
        let first = String(month) + "-01"
        let start = Day.monday(first)
        let length = Day.calendar.range(of: .day, in: .month, for: Day.date(day))?.count ?? 30
        let offset = (Day.calendar.component(.weekday, from: Day.date(first)) + 5) % 7
        let players = store.players.filter { group || $0.id == store.uid }
        let free = Set(players.flatMap(\.free))
        let monthly = byDay.filter { $0.key.hasPrefix(month) }.values.flatMap { $0 }
        let kinds = Set(monthly.map { $0["sport"].string })
        Panel {
            VStack(spacing: 12) {
                HStack {
                    Button("Forrige måned", systemImage: "chevron.left") { move(-1) }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                    Spacer()
                    Text(Day.date(day).formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "nb_NO"))).capitalized)
                        .font(.headline)
                    Spacer()
                    Button("Neste måned", systemImage: "chevron.right") { move(1) }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: 7), spacing: 2) {
                    ForEach(["Ma", "Ti", "On", "To", "Fr", "Lø", "Sø"], id: \.self) {
                        Text($0).font(.caption.bold()).foregroundStyle(.secondary)
                    }
                    ForEach(0..<(length + offset), id: \.self) { index in
                        if index < offset { Color.clear }
                        else {
                            let key = Day.plus(start, index)
                            cell(key, leave: free.contains(Day.monday(key)))
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), alignment: .leading)]) {
                    ForEach(Sport.keys.filter(kinds.contains), id: \.self) { key in
                        HStack(spacing: 4) {
                            Circle().fill(sportColor(key)).frame(width: 8, height: 8)
                            Text(Sport.name(key))
                        }
                    }
                    Label("Plan", systemImage: "circle")
                    Label("Friuke", systemImage: "sun.max")
                }.font(.caption)
                Divider()
                let km = monthly.reduce(0) { $0 + $1["km"].double }
                let duration = Feed.duration(monthly.reduce(0) { $0 + $1["sec"].int })
                let bonuses = players.flatMap { store.score($0.id).weeklyBonus.keys }.filter {
                    $0.hasPrefix(month)
                }.count
                Text([workoutCount(monthly.count), duration, Feed.decimal(km, precision: 1) + " km"]
                    .filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline.bold())
                Text("\(bonuses) \(bonuses == 1 ? "ukebonus" : "ukebonuser") for uker som starter i måneden")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func cell(_ key: String, leave: Bool) -> some View {
        let rows = byDay[key] ?? []
        let kinds = Set(rows.map { $0["sport"].string })
        let planned = plans.contains(key)
        let selected = key == day
        return Button { day = key } label: {
            VStack(spacing: 3) {
                Text(String(Int(key.suffix(2)) ?? 0)).font(.subheadline.weight(.medium))
                HStack(spacing: 2) {
                    ForEach(Sport.keys.filter(kinds.contains).prefix(3), id: \.self) { sport in
                        Circle().fill(sportColor(sport)).frame(width: 7, height: 7).overlay(Circle().stroke(.white.opacity(0.6)))
                    }
                    if planned { Circle().stroke().frame(width: 7, height: 7) }
                }.frame(height: 7)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay(alignment: .topTrailing) {
                if leave { Image(systemName: "sun.max").font(.caption2) }
            }
            .foregroundStyle(selected ? GP.onAccent : GP.ink)
            .background(selected ? GP.accent : leave ? GP.background : Color.clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay { if key == Day.key() { RoundedRectangle(cornerRadius: 10).stroke(GP.accent) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Day.label(key) + ", " + workoutCount(rows.count) + (planned ? ", planlagt" : "") + (leave ? ", friuke" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct WorkoutHeatmap: View {
    let byDay: [String: [Doc]]
    var body: some View {
        let start = Day.plus(Day.monday(Day.key()), -175)
        let counts = (0..<182).map { byDay[Day.plus(start, $0)]?.count ?? 0 }
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                Text("Siste 26 uker").font(.headline)
                Canvas { context, size in
                    let width = size.width / 26
                    for (index, count) in counts.enumerated() {
                        let rect = CGRect(x: CGFloat(index / 7) * width, y: CGFloat(index % 7) * width,
                                          width: width - 2, height: width - 2)
                        let color = GP.accent.opacity(count == 0 ? 0.08 : min(1, Double(count) * 0.34))
                        context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
                    }
                }
                .aspectRatio(26.0 / 7, contentMode: .fit)
                .accessibilityLabel(workoutCount(counts.reduce(0, +)) + " de siste 26 ukene")
                Text("Mørkere ruter betyr flere økter. Hver kolonne er én uke.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct GroupActivity: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let labels = WorkoutRecords.labels(store.workouts)
        let meals = store.records("meals").filter { Day.valid($0.day) && !$0["photo"].string.isEmpty }
        let items = (store.workouts + meals).sorted {
            ($0.day, $0["created"].double, $0.path) > ($1.day, $1["created"].double, $1.path)
        }
        let comments = Dictionary(grouping: store.records("comments")) { $0["meal"].string }
        let today = Day.key()
        let start = Day.monday(today)
        let qualifying = store.workouts.filter {
            $0.day >= start && $0.day <= today && store.score($0.uid).why[$0.id] == nil
        }
        let counts = Dictionary(grouping: qualifying, by: \.uid).mapValues(\.count)
        if let top = counts.values.max() {
            Panel {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Ukas mest aktive", systemImage: "trophy.fill").foregroundStyle(GP.flame)
                    Text(store.players.filter { counts[$0.id] == top }.map(\.name).joined(separator: " · "))
                        .font(.title2.bold())
                    Text(workoutCount(top) + " som teller").foregroundStyle(.secondary)
                }
            }
        }
        Text("Siste fra gjengen").font(.headline)
        if items.isEmpty { Text("Ingen aktiviteter ennå.").foregroundStyle(.secondary) }
        ForEach(items, id: \.path) { item in
            Panel {
                if item.path.hasPrefix("meals/") {
                    MealPost(meal: item, comments: (comments[item.id] ?? []).sorted { $0["t"].double < $1["t"].double })
                } else {
                    WorkoutPost(workout: item, record: labels[item.path])
                }
            }
        }
    }
}

private struct PlanEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var title = ""
    @State private var sport = "lop"
    @State private var invited = Set<String>()
    @State private var workout = ""
    @State private var saving = false
    @State private var error: String?
    let saved: (String) -> Void

    init(day: String, saved: @escaping (String) -> Void) {
        let base = Day.date(day)
        _date = State(initialValue: Day.calendar.date(bySettingHour: 18, minute: 0, second: 0, of: base) ?? base)
        self.saved = saved
    }

    private var name: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var workouts: [Doc] {
        store.workouts.filter { $0.uid == store.uid && $0.day == Day.key(date) && $0.day <= Day.key() }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Planlegg økt") {
                    TextField("Navn på økta", text: $title)
                    Picker("Aktivitet", selection: $sport) {
                        ForEach(Sport.keys, id: \.self) { Text(Sport.name($0)).tag($0) }
                    }
                    DatePicker("Tidspunkt", selection: $date).onChange(of: Day.key(date)) { workout = "" }
                    if !workouts.isEmpty {
                        Picker("Koble til egen økt", selection: $workout) {
                            Text("Ingen økt valgt").tag("")
                            ForEach(workouts) { row in
                                Text(row["time"].string + " · " + row["title"].string).tag(row.id)
                            }
                        }
                    }
                    if name.utf16.count > 80 { Text("Bruk maks 80 tegn.").foregroundStyle(GP.flame) }
                }
                Section {
                    ForEach(store.players.filter { $0.id != store.uid }) { player in
                        Toggle(player.name, isOn: Binding(
                            get: { invited.contains(player.id) },
                            set: { yes in
                                if yes { invited.insert(player.id) }
                                else { invited.remove(player.id) }
                            }))
                    }
                } header: {
                    Text("Inviter eller tagg")
                } footer: {
                    Text("Hele gruppa kan se planen. Hver deltaker svarer selv og logger sin egen økt. Planer gir ingen poeng.")
                }
            }
            .navigationTitle("Ny plan")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lagre") { Task { await save() } }
                        .disabled(name.isEmpty || name.utf16.count > 80)
                }
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .feedError($error)
        }
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        let key = Day.key(date)
        var values: Fields = [
            "day": .string(key), "time": .string(Day.time(date)), "sport": .string(sport),
            "title": .string(name), "created": .number(Date.millis),
            "invited": .array(store.players.filter { invited.contains($0.id) }.map { .string($0.id) })
        ]
        if workouts.contains(where: { $0.id == workout }) { values["workout"] = .string(workout) }
        do {
            try await store.put("plans/\(store.uid)/items/\(UUID().uuidString)", values)
            saved(key)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

private struct PlanCard: View {
    @Environment(AppStore.self) private var store
    let plan: Doc
    let schedule: TrainingPlans
    @State private var busy = false
    @State private var confirm = false
    @State private var error: String?

    private var mine: Bool { plan.uid == store.uid }
    private func status(_ id: String) -> String {
        if id == plan.uid { return "yes" }
        return schedule.response(plan, id)?["status"].string ?? ""
    }
    private func linked(_ id: String) -> String {
        guard status(id) == "yes", let key = schedule.response(plan, id)?["workout"].string,
            store.workouts.contains(where: { $0.uid == id && $0.day == plan.day && $0.id == key })
        else { return "" }
        return key
    }
    private func label(_ id: String) -> String {
        if !linked(id).isEmpty { return "Gjennomført" }
        switch status(id) {
        case "yes": return "Blir med"
        case "no": return "Kan ikke"
        default: return "Invitert"
        }
    }

    var body: some View {
        let members = schedule.people(plan)
        let choices = store.workouts.filter { $0.uid == store.uid && $0.day == plan.day }
        let answer = status(store.uid)
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                Text(Feed.date(plan.day) + " kl. " + plan["time"].string + " · " + (store.player(plan.uid)?.name ?? ""))
                    .font(.subheadline).foregroundStyle(.secondary)
                Label(String(plan["title"].string.prefix(80)), systemImage: Sport.icon(plan["sport"].string))
                    .font(.headline)
                ForEach(members, id: \.self) { id in
                    HStack {
                        Text(store.player(id)?.name ?? "Medlem")
                        Spacer()
                        Text(label(id)).foregroundStyle(GP.accent).fontWeight(.medium)
                    }.font(.subheadline)
                }
                if !mine && members.contains(store.uid) {
                    HStack {
                        Button("Blir med") { Task { await write("yes") } }.disabled(answer == "yes")
                        Button("Kan ikke") { Task { await write("no") } }.disabled(answer == "no")
                    }.buttonStyle(.bordered).frame(minHeight: 44)
                }
                if answer == "yes" && !choices.isEmpty {
                    Menu {
                        ForEach(choices) { row in
                            Button(row["time"].string + " · " + row["title"].string) {
                                Task { await write("yes", workout: row.id) }
                            }
                        }
                        if !linked(store.uid).isEmpty {
                            Button("Fjern kobling") { Task { await write("yes") } }
                        }
                    } label: {
                        Label(linked(store.uid).isEmpty ? "Koble til egen økt" : "Endre kobling", systemImage: "link")
                            .frame(minHeight: 44)
                    }
                }
                if mine {
                    Button("Slett plan", role: .destructive) { confirm = true }.frame(minHeight: 44)
                        .confirmationDialog("Slette planen? Registrerte økter blir stående.", isPresented: $confirm,
                                            titleVisibility: .visible) {
                            Button("Slett plan", role: .destructive) { Task { await write("delete") } }
                            Button("Avbryt", role: .cancel) {}
                        }
                }
            }
        }
        .disabled(busy)
        .feedError($error)
    }

    private func write(_ action: String, workout: String = "") async {
        guard !busy && schedule.people(plan).contains(store.uid) else { return }
        busy = true
        defer { busy = false }
        do {
            if mine && action == "delete" {
                try await store.delete(plan.path)
                return
            }
            var row: Fields = mine ? plan.data : [
                "plan": .string(plan.path), "status": .string(action), "created": .number(Date.millis)
            ]
            if workout.isEmpty { row["workout"] = nil } else { row["workout"] = .string(workout) }
            try await store.put(mine ? plan.path : schedule.responsePath(plan, store.uid), row)
        } catch { self.error = error.localizedDescription }
    }
}
