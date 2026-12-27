import SwiftUI
import UniformTypeIdentifiers

struct Lift: Identifiable {
    let id = UUID()
    var name: String, sets: String, reps: String, kg: String
    init(_ data: Fields = [:]) {
        func number(_ key: String) -> String {
            guard let n = data[key]?.double, n > 0 else { return "" }
            return Feed.decimal(n)
        }
        name = data["n"]?.string ?? ""
        sets = number("s")
        reps = number("r")
        kg = number("k")
    }

    var value: JSON? {
        guard let s = Feed.decimalInput(sets), let r = Feed.decimalInput(reps), let k = Feed.decimalInput(kg),
            s == s.rounded(), r == r.rounded(), !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return .object(["n": .string(String(name.prefix(40))), "s": .number(s), "r": .number(r), "k": .number(k)])
    }
}

struct WorkoutDraft {
    var sport = "lop", custom = "", title = "", note = ""
    var km = "", elevation = "", route = ""
    var hours = "", minutes = "30", seconds = ""
    var start: Date?
    var effort = 5.0
    var lifts: [Lift] = []
    var photoID = ""

    init(_ workout: Doc?) {
        guard let w = workout else { return }
        sport = w["sport"].string
        custom = w["own"].string
        title = w["title"].string
        note = w["note"].string
        assignDuration(w["sec"].int)
        km = w["km"].double > 0 ? Feed.decimal(w["km"].double, precision: 3) : ""
        elevation = w["elev"].int > 0 ? String(w["elev"].int) : ""
        route = w["route"].string
        let parts = w["time"].string.split(separator: ":").compactMap { Int($0) }
        let date = Day.date(w.day)
        if parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) {
            start = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: date)
        } else {
            start = date
        }
        if (1...10).contains(w["eff"].double) { effort = w["eff"].double }
        lifts = w["ex"].array.map { Lift($0.object) }
        photoID = w["photo"].string
    }

    mutating func assignDuration(_ value: Int) {
        hours = value >= 3600 ? String(value / 3600) : ""
        minutes = value % 3600 >= 60 ? String(value % 3600 / 60) : ""
        seconds = value % 60 != 0 ? String(value % 60) : ""
    }

    var duration: Int {
        guard let h = Int(hours.isEmpty ? "0" : hours), let m = Int(minutes.isEmpty ? "0" : minutes),
            let s = Int(seconds.isEmpty ? "0" : seconds), (0...48).contains(h), (0...2880).contains(m),
            (0...59).contains(s)
        else { return 0 }
        return h * 3600 + m * 60 + s
    }
    var date: Date { start ?? Date().addingTimeInterval(-Double(duration)) }
    var autoTitle: String { Sport.title(sport, own: custom, date: date) }

    var problem: String? {
        if duration < 1 || duration > 172800 { return "Velg en varighet mellom ett sekund og 48 timer." }
        if Day.key(date) > Day.key() { return "Velg en startdato senest i dag." }
        if Sport.hasDistance(sport) {
            guard let distance = Feed.decimalInput(km), distance < 2000 else {
                return "Oppgi en distanse under 2 000 km."
            }
            if Feed.decimalInput(elevation) == nil { return "Skriv inn høydemeter som et positivt tall." }
        }
        if sport == "styrke" && lifts.contains(where: { $0.value == nil }) {
            return "Gi hver øvelse et navn. Sett og repetisjoner må være hele tall."
        }
        return nil
    }

    func record(original: Doc?, photo: String) -> Fields {
        var data = original?.data ?? [:]
        data["created"] = data["created"] ?? .number(Date.millis)
        data["sport"] = .string(sport)
        data["sec"] = .number(Double(duration))
        data["eff"] = .number(effort)
        let at = date
        data["day"] = .string(Day.key(at))
        data["time"] = .string(Day.time(at))
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        data["title"] = .string(text.isEmpty ? autoTitle : String(text.prefix(80)))
        data["own"] = sport == "annet" && !custom.isEmpty ? .string(String(custom.prefix(30))) : nil
        data["note"] = note.isEmpty ? nil : .string(String(note.prefix(1500)))
        data["photo"] = photo.isEmpty ? nil : .string(photo)
        let distance = Feed.decimalInput(km) ?? 0
        let gain = Feed.decimalInput(elevation) ?? 0
        let hasDistance = Sport.hasDistance(sport)
        data["km"] = hasDistance && distance > 0 ? .number((distance * 1000).rounded() / 1000) : nil
        data["elev"] = hasDistance && gain > 0 ? .number(gain.rounded()) : nil
        data["route"] = hasDistance && !route.isEmpty ? .string(route) : nil
        data["ex"] = sport == "styrke" && !lifts.isEmpty ? .array(lifts.compactMap(\.value)) : nil
        return data
    }
}

struct WorkoutEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    private let workout: Doc?
    @State private var draft: WorkoutDraft
    @State private var photo: Data?
    @State private var processing = false
    @State private var saving = false
    @State private var choosing = false
    @State private var confirmDelete = false
    @State private var error: String?
    @State private var newID = UUID().uuidString.lowercased()

    init(workout: Doc? = nil) {
        self.workout = workout
        _draft = State(initialValue: WorkoutDraft(workout))
    }

    private var hint: String {
        if let issue = draft.problem { return issue }
        let season = store.season
        let day = Day.key(draft.date)
        if day < season.start || day > season.end { return "Utenfor sesongen. Økta lagres uten poeng." }
        if draft.duration < season.minMin * 60 { return "Økter under \(season.minMin) minutter gir ingen poeng." }
        if workout != nil { return "Poengene oppdateres når du lagrer." }
        let score = store.score(store.uid)
        let count = store.workouts.filter { $0.uid == store.uid && $0.day == day && (score.why[$0.id] ?? "").isEmpty }
            .count
        let week = Day.monday(day)
        let current = score.weeks[week] ?? 0
        if count >= season.maxDay || current >= season.maxWeek {
            return "Poenggrensen er nådd. Du kan fortsatt lagre økta."
        }
        if store.me?.free.contains(week) == true { return "Friuke. Du får minst tre poeng denne uka." }
        return current + 1 == season.need ? "1 poeng og ukebonus" : "1 poeng"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Aktivitet", selection: $draft.sport) {
                        ForEach(Sport.keys, id: \.self) { key in
                            Label(Sport.name(key), systemImage: Sport.icon(key)).tag(key)
                        }
                    }
                    if draft.sport == "annet" { TextField("Hva trente du?", text: $draft.custom) }
                    Button("Importer GPX eller TCX", systemImage: "square.and.arrow.down") { choosing = true }
                }
                duration
                if Sport.hasDistance(draft.sport) {
                    Section {
                        LabeledContent("Distanse (km)") { numeric("0,0", $draft.km, decimal: true) }
                        LabeledContent("Høydemeter") { numeric("0", $draft.elevation) }
                        if !draft.route.isEmpty {
                            Button("Fjern løype", role: .destructive) { draft.route = "" }
                        }
                    }
                }
                if draft.sport == "styrke" { strength }
                Section("Detaljer") {
                    TextField("Tittel", text: $draft.title, prompt: Text(draft.autoTitle))
                    DatePicker(
                        "Start", selection: Binding(get: { draft.date }, set: { draft.start = $0 }), in: ...Date())
                    TextField("Hvordan gikk det?", text: $draft.note, axis: .vertical).lineLimit(2...6)
                    VStack(alignment: .leading) {
                        Text("Anstrengelse · \(Int(draft.effort))/10").font(.subheadline.weight(.medium))
                        Text(Sport.effort(Int(draft.effort))).font(.subheadline).foregroundStyle(.secondary)
                        Slider(value: $draft.effort, in: 1...10, step: 1)
                            .accessibilityLabel("Anstrengelse")
                            .accessibilityValue(Sport.effort(Int(draft.effort)))
                    }
                }
                Section("Bilde") {
                    PhotoAttachment(data: $photo, existingID: $draft.photoID, loading: $processing, error: $error)
                }
                if workout != nil {
                    Button("Slett økta", role: .destructive) { confirmDelete = true }
                } else {
                    Button("Tøm skjemaet") {
                        draft = WorkoutDraft(nil)
                        photo = nil
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDismissesKeyboard(.interactively)
            .disabled(saving || processing)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    Text(hint).font(.footnote).foregroundStyle(.secondary)
                    Button(saving ? "Lagrer …" : workout == nil ? "Lagre økt" : "Lagre endringer") {
                        Task { await save() }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(saving || processing || draft.problem != nil)
                }.padding().frame(maxWidth: .infinity).background(.regularMaterial)
            }
            .navigationTitle(workout == nil ? "Ny økt" : "Rediger økt")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() }.disabled(saving) }
            }
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.data]) { result in
                Task { await read(result) }
            }
            .confirmationDialog("Slette denne økta?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Slett økt", role: .destructive) { Task { await remove() } }
            }
            .feedError($error)
        }
        .interactiveDismissDisabled(saving)
    }

    private func numeric(_ title: String, _ value: Binding<String>, decimal: Bool = false) -> some View {
        TextField(title, text: value).numberEntry(decimal: decimal).multilineTextAlignment(.trailing)
    }

    private var duration: some View {
        Section("Varighet") {
            HStack {
                ForEach([("Timer", $draft.hours), ("Minutter", $draft.minutes), ("Sekunder", $draft.seconds)], id: \.0)
                { unit, value in
                    VStack {
                        Text(unit).font(.caption).foregroundStyle(.secondary)
                        TextField("0", text: value).numberEntry().multilineTextAlignment(.center)
                            .font(.title2.bold().monospacedDigit()).accessibilityLabel(unit)
                    }.frame(maxWidth: .infinity)
                }
            }
            ScrollView(.horizontal) {
                HStack {
                    ForEach([30, 45, 60, 75, 90, 120], id: \.self) { n in
                        Button("\(n) min") { draft.assignDuration(n * 60) }
                            .buttonStyle(.bordered).tint(draft.duration == n * 60 ? GP.accent : .secondary)
                    }
                }
            }.scrollIndicators(.hidden)
        }
    }

    private var suggestedLifts: [Lift] {
        var seen = Set(draft.lifts.map(\.name))
        let previous = store.workouts.filter { $0.uid == store.uid && $0["sport"].string == "styrke" }
            .sorted { $0.day > $1.day }.flatMap { $0["ex"].array }.map { Lift($0.object) }
        let defaults = [
            "Benkpress", "Knebøy", "Markløft", "Militærpress", "Pull-ups", "Nedtrekk", "Roing", "Beinpress",
            "Bicepscurl", "Dips",
        ]
        .map { Lift(["n": .string($0)]) }
        return Array((previous + defaults).filter { !$0.name.isEmpty && seen.insert($0.name).inserted }.prefix(14))
    }

    private var strength: some View {
        Section("Øvelser") {
            ForEach($draft.lifts) { $lift in
                VStack {
                    HStack {
                        TextField("Øvelse", text: $lift.name)
                        Button("Fjern øvelse", systemImage: "minus.circle") {
                            draft.lifts.removeAll { $0.id == lift.id }
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.red)
                    }
                    HStack {
                        TextField("Sett", text: $lift.sets).numberEntry()
                        TextField("Reps", text: $lift.reps).numberEntry()
                        TextField("Kg", text: $lift.kg).numberEntry(decimal: true)
                    }.textFieldStyle(.roundedBorder)
                }
            }
            Menu("Legg til øvelse", systemImage: "plus") {
                Button("Egen øvelse") { draft.lifts.append(Lift()) }
                ForEach(suggestedLifts, id: \.name) { lift in
                    Button(lift.name) { draft.lifts.append(Lift(lift.value?.object ?? [:])) }
                }
            }
        }
    }

    private func read(_ file: Result<URL, Error>) async {
        processing = true
        defer { processing = false }
        do {
            let t = try await TrackImport.read(file.get())
            draft.sport = t.sport.isEmpty ? "lop" : t.sport
            draft.assignDuration(t.seconds)
            draft.km = Feed.decimal(t.kilometers, precision: 3)
            draft.elevation = String(t.elevation)
            draft.route = t.route ?? ""
            draft.start = t.start
            if !t.title.isEmpty { draft.title = t.title }
        } catch { self.error = error.localizedDescription }
    }

    private func save() async {
        guard !saving, draft.problem == nil else { return }
        saving = true
        defer { saving = false }
        let path = workout?.path ?? "workouts/\(store.uid)/items/\(newID)"
        let previous = store.score(store.uid).points
        do {
            if let photo {
                draft.photoID = try await store.upload(photo)
                self.photo = nil
            }
            try await store.put(path, draft.record(original: workout, photo: draft.photoID))
            let delta = store.score(store.uid).points - previous
            dismiss()
            store.toast(delta > 0 ? "Økt lagret · +\(delta) poeng" : "Økta er lagret")
            if let id = workout?["photo"].string, !id.isEmpty, id != draft.photoID { await store.deletePhoto(id) }
        } catch { self.error = error.localizedDescription }
    }

    private func remove() async {
        guard let workout, !saving else { return }
        saving = true
        defer { saving = false }
        do {
            try await store.delete(workout.path)
            dismiss()
            store.toast("Økta er slettet")
            if !workout["photo"].string.isEmpty { await store.deletePhoto(workout["photo"].string) }
        } catch { self.error = error.localizedDescription }
    }
}
