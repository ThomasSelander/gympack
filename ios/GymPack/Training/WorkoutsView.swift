import SwiftUI

struct WorkoutsView: View {
    @Environment(AppStore.self) private var store
    @State private var filter = ""
    @State private var sport = ""
    @State private var period = LogPeriod.all
    @State private var adding = false
    @State private var health = false
    @State private var focus: Doc?

    private var workouts: [Doc] {
        let today = Day.key()
        return store.workouts.filter {
            (filter.isEmpty || $0.uid == filter) && (sport.isEmpty || $0["sport"].string == sport)
                && period.includes($0.day, season: store.season, today: today)
        }.sorted(by: mostRecent)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                QuickLog()
                HStack {
                    NavigationLink(destination: TrainingCalendarView()) {
                        Label("Kalender", systemImage: "calendar").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    NavigationLink(destination: TrainingCalendarView(activity: true)) {
                        Label("Aktivitet", systemImage: "person.2").frame(maxWidth: .infinity, minHeight: 44)
                    }
                }.font(.subheadline.bold()).background(GP.surface, in: RoundedRectangle(cornerRadius: 16))
                filters
                let records = WorkoutRecords.labels(store.workouts)
                let list = workouts
                if list.isEmpty && (!sport.isEmpty || !filter.isEmpty || period != .all) {
                    ContentUnavailableView {
                        Label("Ingen treff", systemImage: "line.3.horizontal.decrease.circle")
                    } actions: {
                        Button("Vis alle økter") {
                            sport = ""
                            filter = ""
                            period = .all
                        }
                    }
                } else if list.isEmpty {
                    ContentUnavailableView(
                        "Ingen økter ennå", systemImage: "figure.run",
                        description: Text("Den første økta løfter raketten fra bakken."))
                }
                ForEach(list, id: \.path) { activity in
                    WorkoutPost(workout: activity, record: records[activity.path])
                        .padding(16).background(GP.surface, in: RoundedRectangle(cornerRadius: 20))
                }
            }
            .padding(.horizontal, GP.gutter).padding(.vertical, 16)
        }
        .background(GP.background)
        .navigationTitle("Økter")
        .refreshable { await store.refresh() }
        .toolbar {
            Button("Garmin og helse", systemImage: "applewatch") { health = true }
            Button("Legg til økt", systemImage: "plus") { adding = true }
        }
        .sheet(isPresented: $adding) { WorkoutEditor() }
        .sheet(isPresented: $health) { HealthSettings() }
        .sheet(item: $focus) { WorkoutDetail(workout: $0) }
        .onChange(of: store.workoutID, initial: true) { _, id in
            if let id, store.tab == .training {
                focus = store.workouts.first { $0.id == id }
                store.workoutID = nil
            }
        }
    }

    @ViewBuilder private var filters: some View {
        HStack {
            Text("Treningslogg").font(.title2.bold())
            Spacer()
            Menu {
                Picker("Vis økter for", selection: $filter) {
                    Text("Alle").tag("")
                    ForEach(store.players) { member in Text(member.name).tag(member.id) }
                }
            } label: {
                Label(store.player(filter)?.name ?? "Alle", systemImage: "line.3.horizontal.decrease.circle")
                    .font(.subheadline.bold()).frame(minHeight: 44)
            }
            .accessibilityLabel("Filtrer økter")
        }
        ViewThatFits(in: .horizontal) {
            HStack { filterPickers }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading) { filterPickers }
        }
        .font(.subheadline.weight(.medium))
    }

    @ViewBuilder private var filterPickers: some View {
        Picker("Aktivitetstype", selection: $sport) {
            Text("Alle aktiviteter").tag("")
            ForEach(Sport.keys, id: \.self) { key in Text(Sport.name(key)).tag(key) }
        }.pickerStyle(.menu).labelsHidden().frame(minHeight: 44)
        Picker("Periode", selection: $period) {
            ForEach(LogPeriod.allCases) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.menu).labelsHidden().frame(minHeight: 44)
    }
}

private func mostRecent(_ lhs: Doc, _ rhs: Doc) -> Bool {
    let a = lhs.day + lhs["time"].string
    let b = rhs.day + rhs["time"].string
    return a == b ? lhs["created"].double > rhs["created"].double : a > b
}

struct QuickLog: View {
    @Environment(AppStore.self) private var store
    @State private var saving = false
    @State private var error: String?
    @State private var undoPath: String?
    @State private var lastSaved = Date.distantPast

    private struct Shortcut: Hashable {
        var key: String
        var minutes: Int
        var own = ""
        var title: String { own.isEmpty ? Sport.name(key) : own }
    }

    private var suggestions: [Shortcut] {
        let recent = store.workouts.filter { $0.uid == store.uid }.sorted(by: mostRecent).prefix(30).map {
            Shortcut(
                key: $0["sport"].string, minutes: 5 * Int((min(172800, max(300, $0["sec"].double)) / 300).rounded()),
                own: $0["own"].string)
        }
        let defaults = [
            Shortcut(key: "tur", minutes: 30), Shortcut(key: "lop", minutes: 30),
            Shortcut(key: "styrke", minutes: 45), Shortcut(key: "yoga", minutes: 20),
        ]
        var seen = Set<Shortcut>()
        return Array((recent + defaults).filter { seen.insert($0).inserted }.prefix(6))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Hurtiglogg").font(.headline)
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button {
                            Task { await log(suggestion) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: Sport.icon(suggestion.key)).font(.title2).foregroundStyle(GP.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(suggestion.title).font(.subheadline.bold())
                                    Text("\(suggestion.minutes) min").font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            .padding(14).background(GP.surface, in: RoundedRectangle(cornerRadius: 16))
                        }.accessibilityHint("Lagrer økta med en gang")
                    }
                }
                .buttonStyle(.plain)
            }
            .scrollIndicators(.hidden)
            if let path = undoPath {
                HStack {
                    Label("Økta er lagret", systemImage: "checkmark.circle.fill")
                    Spacer()
                    Button("Angre") { Task { await undo(path) } }.frame(minHeight: 44)
                }.font(.subheadline)
            } else if saving {
                ProgressView("Lagrer …")
            }
        }
        .disabled(saving)
        .feedError($error)
        .task(id: undoPath) {
            if undoPath != nil {
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled { undoPath = nil }
            }
        }
        .sensoryFeedback(.success, trigger: undoPath) { _, new in new != nil }
    }

    private func log(_ shortcut: Shortcut) async {
        guard !saving, Date().timeIntervalSince(lastSaved) >= 1.5 else { return }
        saving = true
        defer { saving = false }
        let seconds = Double(shortcut.minutes * 60)
        let date = Date().addingTimeInterval(-seconds)
        var fields: Fields = [
            "sport": .string(shortcut.key), "sec": .number(seconds),
            "day": .string(Day.key(date)), "time": .string(Day.time(date)), "created": .number(Date.millis),
            "title": .string(Sport.title(shortcut.key, own: shortcut.own, date: date)),
        ]
        if !shortcut.own.isEmpty { fields["own"] = .string(shortcut.own) }
        let path = "workouts/\(store.uid)/items/\(UUID().uuidString.lowercased())"
        do {
            try await store.put(path, fields)
            lastSaved = Date()
            undoPath = path
        } catch { self.error = error.localizedDescription }
    }

    private func undo(_ path: String) async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            try await store.delete(path)
            undoPath = nil
        } catch { self.error = error.localizedDescription }
    }
}

struct WorkoutDetail: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let workout: Doc

    var body: some View {
        NavigationStack {
            ScrollView {
                if let current = store.workouts.first(where: { $0.path == workout.path }) {
                    WorkoutPost(workout: current, record: WorkoutRecords.labels(store.workouts)[current.path], close: { dismiss() }).padding(20)
                } else {
                    ContentUnavailableView("Økta er slettet", systemImage: "figure.run")
                }
            }
            .navigationTitle("Økt")
            .background(GP.background)
            .toolbar { Button("Ferdig") { dismiss() } }
        }
    }
}

struct WorkoutPost: View {
    @Environment(AppStore.self) private var store
    let workout: Doc
    var record: String?
    var close: (() -> Void)?
    @State private var editing = false

    private var owner: Doc? { store.player(workout.uid) }
    private var sport: String { workout["sport"].string }
    private var subtitle: String {
        let title = workout["own"].string.isEmpty ? Sport.name(sport) : workout["own"].string
        return "\(Feed.date(workout.day)) \(workout["time"].string) · \(title)"
    }
    private var stats: [(String, String)] {
        let km = workout["km"].double
        let seconds = workout["sec"].double
        var values = [("Tid", Feed.duration(workout["sec"].int))]
        if km > 0 {
            values.insert(("Distanse", Feed.decimal(km) + " km"), at: 0)
            if ["sykkel", "ski"].contains(sport), seconds > 0 {
                values.append(("Snitt", Feed.decimal(km / seconds * 3600, precision: 1) + " km/t"))
            } else if ["lop", "tur", "svom"].contains(sport) {
                let tempo = seconds / km / (sport == "svom" ? 10 : 1)
                if tempo > 0 && tempo < 1_000_000 {
                    let t = Int(tempo.rounded())
                    let value = String(format: "%d:%02d", t / 60, t % 60) + (sport == "svom" ? " /100 m" : " /km")
                    values.append(("Tempo", value))
                }
            }
        }
        if workout["elev"].int > 0 { values.append(("Stigning", "\(workout["elev"].int) m")) }
        let volume = workout["ex"].array.reduce(0.0) { total, item in
            let e = item.object
            return total + (e["s"]?.double ?? 0) * (e["r"]?.double ?? 0) * (e["k"]?.double ?? 0)
        }
        if volume > 0 { values.append(("Løftet", Feed.decimal(volume, precision: 0) + " kg")) }
        if workout["eff"].int > 0 { values.append(("Anstrengelse", Sport.effort(workout["eff"].int))) }
        return values
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                FeedHeader(player: owner, subtitle: subtitle)
                Spacer()
                if workout.uid == store.uid {
                    Button("Rediger økt", systemImage: "pencil") { editing = true }
                        .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                } else {
                    Image(systemName: Sport.icon(sport)).font(.title2).foregroundStyle(owner?.color ?? GP.accent)
                }
            }
            if let record {
                Label(record, systemImage: "trophy.fill").font(.subheadline.bold()).foregroundStyle(GP.flame)
            }
            if store.score(workout.uid).weeklyBonus[Day.monday(workout.day)] == workout.id {
                Label("Ukebonus opptjent", systemImage: "star.fill").font(.subheadline.bold()).foregroundStyle(GP.accent)
            }
            if workout["src"].string == "garmin" {
                Label("Garmin", systemImage: "applewatch").font(.footnote.bold())
                    .foregroundStyle(GP.accent).padding(.horizontal, 10).padding(.vertical, 5)
                    .background(GP.accent.opacity(0.10), in: Capsule())
            }
            Text(workout["title"].string).font(.title2.bold())
            if !workout["note"].string.isEmpty { Text(workout["note"].string).font(.subheadline) }
            metrics
            if !workout["route"].string.isEmpty {
                RouteLine(route: workout["route"].string).stroke(
                    owner?.color ?? GP.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
                )
                .frame(height: 185).padding(14).background(GP.background, in: RoundedRectangle(cornerRadius: 16))
                .accessibilityLabel("Løype fra økta")
            }
            if !workout["photo"].string.isEmpty {
                RemotePhoto(id: workout["photo"].string).frame(height: 260).clipShape(
                    RoundedRectangle(cornerRadius: 16))
            }
            if let why = store.score(workout.uid).why[workout.id], !why.isEmpty {
                Label("Teller ikke · " + why, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
            } else {
                let free = store.score(workout.uid).free.contains(Day.monday(workout.day))
                Label(free ? "Tellende økt · friuke" : "+1 poeng", systemImage: "bolt.fill")
                    .font(.subheadline.bold()).foregroundStyle(GP.accent)
            }
            Divider()
            Reactions(item: workout, count: 0) {
                close?()
                store.replyID = workout.id
                store.tab = .chat
            }
        }
        .sheet(isPresented: $editing) { WorkoutEditor(workout: workout) }
    }

    private var metrics: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 92), alignment: .leading)], alignment: .leading, spacing: 12
            ) {
                ForEach(stats, id: \.0) { pair in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(pair.0).font(.footnote).foregroundStyle(.secondary)
                        Text(pair.1).font(.headline.bold().monospacedDigit())
                    }.accessibilityElement(children: .combine)
                }
            }
            GarminWorkoutDetails(workout: workout)
            let sets = workout["ex"].array
            ForEach(sets.indices, id: \.self) { i in
                let set = sets[i].object
                let volume = ["s", "r", "k"].map { set[$0]?.double ?? 0 }
                HStack {
                    Text(set["n"]?.string ?? "Øvelse")
                    Spacer()
                    Text("\(Feed.decimal(volume[0])) × \(Feed.decimal(volume[1]))")
                    if volume[2] > 0 { Text("\(Feed.decimal(volume[2])) kg").bold() }
                }.font(.subheadline)
            }
        }
    }
}

private struct RouteLine: Shape {
    let route: String
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 100
        var path = Path()
        for pair in route.prefix(6000).split(separator: " ") {
            let parts = pair.split(separator: ",")
            guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]),
                (0...100).contains(x), (0...100).contains(y)
            else { continue }
            let p = CGPoint(x: rect.midX + (x - 50) * scale, y: rect.midY + (y - 50) * scale)
            if path.isEmpty { path.move(to: p) } else { path.addLine(to: p) }
        }
        return path
    }
}
