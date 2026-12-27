import Charts
import SwiftUI

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @State private var workout = false
    @State private var dinner = false
    @State private var race = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let me = store.me {
                    Button {
                        race = true
                    } label: {
                        FlightBanner(player: me, points: store.score(me.uid).points, goal: store.season.goal)
                    }
                    .buttonStyle(.plain).accessibilityHint("Vis rakettløpet").accessibilityIdentifier("race")
                }
                let row =
                    type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                row {
                    Button {
                        workout = true
                    } label: {
                        Label("Logg økt", systemImage: "plus").fixedSize(horizontal: false, vertical: true)
                    }.buttonStyle(PrimaryButtonStyle())
                    Button {
                        dinner = true
                    } label: {
                        Label("Middag", systemImage: "camera.fill").font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .foregroundStyle(GP.accent).background(
                                GP.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
                    }.buttonStyle(.plain)
                }
                HealthSummary()
                WeekPanel()
                HStack {
                    Text("Stillingen").font(.title2.bold())
                    Spacer()
                    NavigationLink {
                        SeasonStats()
                    } label: {
                        Text("Se utvikling").font(.subheadline.bold())
                    }
                }.frame(minHeight: 44)
                Ranking()
                if store.players.count == 1 && !store.code.isEmpty {
                    NavigationLink {
                        Invitations()
                    } label: {
                        Label("Inviter en venn", systemImage: "person.badge.plus")
                    }
                }
                NavigationLink {
                    RulesView()
                } label: {
                    Label("Slik får du poeng", systemImage: "questionmark.circle").frame(minHeight: 44)
                }
            }.padding(.horizontal, GP.gutter).padding(.vertical, 12).frame(maxWidth: 630)
        }
        .refreshable { await store.refresh() }
        .background(GP.background)
        .navigationTitle("GymPack")
        .toolbar {
            NavigationLink {
                SettingsView()
            } label: {
                Avatar(player: store.me, size: 32)
            }.accessibilityLabel("Innstillinger")
        }
        .sheet(isPresented: $workout) { WorkoutEditor() }
        .sheet(isPresented: $dinner) { MealEditor() }
        .sheet(isPresented: $race) { RaceView() }
    }
}

extension AppStore {
    var ranking: [Doc] {
        players.sorted { a, b in
            let x = score(a.uid)
            let y = score(b.uid)
            if x.points != y.points { return x.points > y.points }
            if x.seconds != y.seconds { return x.seconds > y.seconds }
            return a["joined"].double < b["joined"].double
        }
    }
    var report: String {
        let lines = ranking.map { p in
            let s = score(p.uid)
            return "\(p.name) · \(s.points) poeng · \(s.weeks[season.week,default:0]) økter denne uka"
        }
        return (["GymPack · Uke \(weekNumber)"] + lines).joined(separator: "\n")
    }
    var weekNumber: Int { Day.calendar.component(.weekOfYear, from: Day.date(season.week)) }

    func streak(group id: String? = nil) -> Int {
        var count = 0
        var key = min(season.week, Day.monday(season.end))
        func allDone() -> Bool {
            let active = players.filter { player in
                if let id { return id == player.uid }
                let joined = Date(timeIntervalSince1970: player["joined"].double / 1000)
                return Day.key(joined) <= Day.plus(key, 6)
            }
            return active.count >= (id == nil ? 2 : 1)
                && active.allSatisfy { score($0.uid).completed(key, season: season) }
        }
        if !allDone() && key == season.week { key = Day.plus(key, -7) }
        while key >= Day.monday(season.start) && allDone() && count < 520 {
            count += 1
            key = Day.plus(key, -7)
        }
        return count
    }
}

struct Ranking: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let list = store.ranking
        VStack(spacing: 16) {
            ForEach(list) { player in
                let s = store.score(player.uid)
                let rank = (list.firstIndex { store.score($0.uid).points == s.points } ?? 0) + 1
                HStack(spacing: 12) {
                    Text("\(rank)").font(.subheadline.bold().monospacedDigit()).foregroundStyle(.secondary)
                    Avatar(player: player, size: 40)
                    VStack(alignment: .leading, spacing: 6) {
                        let line =
                            type.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                        line {
                            Text(player.name).font(.headline)
                            if !type.isAccessibilitySize { Spacer() }
                            Text("\(s.points) p").font(.headline.monospacedDigit()).foregroundStyle(GP.accent)
                        }
                        FlightGauge(
                            value: min(1, Double(s.points) / Double(store.season.goal)), color: player.color,
                            track: Color.secondary.opacity(0.14))
                        Text(
                            s.sessions == 0
                                ? "Ingen tellende økter"
                                : "\(s.sessions) \(s.sessions == 1 ? "økt" : "økter") · \(Feed.duration(s.seconds))"
                        ).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            ShareLink(item: store.report) {
                Label("Del stillingen", systemImage: "square.and.arrow.up").font(.subheadline.bold()).frame(
                    minHeight: 44)
            }
        }
    }
}

struct WeekPanel: View {
    @Environment(AppStore.self) private var store
    @State private var error: String?
    @State private var busy = false
    @State private var confirm = false
    var body: some View {
        let season = store.season
        let week = season.week
        let score = store.score(store.uid)
        let n = score.weeks[week, default: 0]
        let free = score.free.contains(week)
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Uke \(store.weekNumber)").font(.headline)
                    Spacer()
                    Text("\(n) av \(season.maxWeek) økter").font(.subheadline).foregroundStyle(.secondary)
                }
                HStack(spacing: 5) {
                    ForEach(0..<season.maxWeek, id: \.self) { i in
                        Capsule().fill(i < n ? GP.accent : GP.accent.opacity(0.13)).frame(height: 9)
                    }
                }.accessibilityHidden(true)
                if Day.key() > season.end {
                    Text("Sesongen er avsluttet.").font(.subheadline)
                } else if Day.key() < season.start {
                    Text("Start \(Day.label(season.start))").font(.subheadline)
                } else {
                    let delta = season.need - n
                    let label =
                        free
                        ? "Friuke · minst 3 poeng"
                        : delta <= 0
                            ? "Ukebonus sikret · +1"
                            : delta == 1 ? "Én økt til ukebonus" : "\(delta) økter til ukebonus"
                    HStack {
                        Label(label, systemImage: free ? "leaf.fill" : "bolt.fill")
                            .font(.subheadline.bold()).foregroundStyle(GP.accent)
                        Spacer()
                        if free || (score.free.count < 2 && n < season.need) {
                            Button(free ? "Angre" : "Ta friuke") { confirm = true }.font(.subheadline).disabled(busy)
                        }
                    }
                }
            }
        }
        .alert(free ? "Angre friuka?" : "Ta fri denne uka?", isPresented: $confirm) {
            Button("Avbryt", role: .cancel) {}
            Button(free ? "Angre friuke" : "Ta friuke") { change(week: week, free: free) }
        } message: {
            Text("Du har \(2-score.free.count) friuker igjen. En friuke gir minst tre poeng.")
        }
        .feedError($error)
    }

    private func change(week: String, free: Bool) {
        guard var player = store.me else { return }
        let keys = free ? player.free.filter { $0 != week } : player.free + [week]
        player.data["fri"] = .array(keys.map(JSON.string))
        busy = true
        Task {
            defer { busy = false }
            do { try await store.put(player.path, player.data) } catch { self.error = error.localizedDescription }
        }
    }
}

struct RaceView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Først til \(store.season.goal) poeng").font(.headline)
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(store.ranking) { p in
                                RaceLane(player: p, points: store.score(p.id).points, goal: store.season.goal)
                            }
                        }.padding(18)
                    }.foregroundStyle(.white).background(NightSky()).clipShape(RoundedRectangle(cornerRadius: 24))
                    Ranking()
                    Text("Høyde over bakken").font(.title2.bold())
                    ForEach(store.ranking) { p in
                        LabeledContent(
                            p.name, value: FlightAltitude.label(store.score(p.id).points, goal: store.season.goal))
                    }
                }.padding(18)
            }.background(GP.background).navigationTitle("Kappløpet")
                .toolbar { Button("Ferdig") { dismiss() } }
        }
    }
}

struct SeasonStats: View {
    @Environment(AppStore.self) private var store
    @State private var selected = ""
    var body: some View {
        let season = store.season
        let weeks = (0..<10).reversed().map { Day.plus(min(season.week, Day.monday(season.end)), -7 * $0) }
            .filter { $0 >= Day.monday(season.start) }
        let who = store.player(selected) ?? store.me
        let stats = store.score(who?.uid ?? store.uid)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Deltaker", selection: Binding(get: { who?.uid ?? "" }, set: { selected = $0 })) {
                    ForEach(store.players) { p in Text(p.name).tag(p.uid) }
                }.pickerStyle(.menu)
                Panel {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Økter per uke").font(.headline)
                        Chart(weeks, id: \.self) { monday in
                            BarMark(
                                x: .value("Uke", String(Day.calendar.component(.weekOfYear, from: Day.date(monday)))),
                                y: .value("Økter", stats.weeks[monday, default: 0])
                            )
                            .cornerRadius(5).foregroundStyle(GP.accent)
                        }.chartYScale(domain: 0...season.maxWeek).frame(height: 160)
                        Text(
                            "\(stats.sessions) økter · \(Feed.duration(stats.seconds)) · \(Feed.decimal(stats.km,precision:1)) km"
                        ).font(.subheadline)
                        Text("\(stats.bonus) poeng fra formtester").font(.subheadline)
                        Text("\(store.streak(group:who?.uid)) uker på rad").font(.subheadline)
                    }
                }
                Text("Uka vår").font(.title2.bold())
                ForEach(store.ranking) { p in
                    let s = store.score(p.uid)
                    HStack {
                        Avatar(player: p)
                        Text(p.name)
                        Spacer()
                        if s.free.contains(season.week) {
                            Text("Friuke")
                        } else {
                            Text("\(s.weeks[season.week,default:0]) økter")
                        }
                        if s.completed(season.week, season: season) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(GP.accent).accessibilityLabel(
                                "Ukebonus sikret")
                        }
                    }
                }
                let streak = store.streak()
                Text(
                    streak > 0
                        ? "Alle har klart målet \(streak) uker på rad."
                        : "Når alle når ukemålet, starter en felles rekke."
                )
                .foregroundStyle(.secondary)
                NavigationLink("Se formtester") { MetricDetail(metric: .k5) }
            }.padding(18)
        }.navigationTitle("Utvikling").background(GP.background)

    }
}

struct RulesView: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let s = store.season
        List {
            Section("Fra \(Day.label(s.start)) til \(Day.label(s.end))") {
                Label("Første rakett til \(s.goal) poeng når månen.", systemImage: "moon.stars")
                Text(
                    "1 poeng for hver økt på minst \(s.minMin) minutter. De første \(s.maxDay) per dag og \(s.maxWeek) per uke teller."
                )
                Text("1 bonuspoeng når du når \(s.need) økter i uka. Uka starter på mandag.")
                Text("To friuker gir minst tre poeng hver.")
                Text(
                    "1 poeng per ny månedsrekord i 5 km, push-ups eller knebøy på ett minutt. Den første måneden gir grunnlaget. Bare delte tester teller."
                )
            }
        }.navigationTitle("Poengregler")
    }
}

private struct RaceLane: View {
    let player: Doc
    let points: Int
    let goal: Int
    private var gain: Double { min(1.0, Double(points) / Double(goal)) }
    private var level: Int { [0.2, 0.4, 0.75].filter { gain >= $0 }.count }
    var body: some View {
        VStack {
            Spacer(minLength: 0)
            Rocket(color: player.color, level: level).frame(height: 84)
            Text("\(points) p").font(.headline.monospacedDigit())
            Capsule().fill(Color.white.opacity(0.45)).frame(width: 2, height: CGFloat(gain * 184 + 10))
            Text(player.name).font(.subheadline.bold()).lineLimit(2)
        }.frame(minWidth: 76, minHeight: 360)
            .accessibilityElement(children: .combine)
    }
}
