import SwiftUI

extension Doc {
    static let rocketMilestones = [0.0, 0.2, 0.4, 0.75]
    static func unlocked(_ points: Int, goal: Int) -> Int {
        rocketMilestones.filter { Double(points) >= ceil(Double(goal) * $0) }.count - 1
    }
    var selectedRocket: Int {
        guard case .number(let level) = self["rocketLevel"], (0...3).contains(level), level.rounded() == level
        else { return -1 }
        return Int(level)
    }
    func rocketLevel(points: Int, goal: Int) -> Int {
        let unlocked = Self.unlocked(points, goal: goal)
        return selectedRocket < 0 || selectedRocket > unlocked ? unlocked : selectedRocket
    }
}

// Beregn poeng én gang per spiller. Avspillingen trenger bare dager der noe endret seg.
struct RivalRace {
    struct Runner: Identifiable {
        let player: Doc
        let total: Score
        var id: String { player.uid }
        var rank = 0
    }
    struct Frame {
        let day: String
        let points: [Int]
    }
    let season: Season
    let runners: [Runner]
    let frames: [Frame]

    @MainActor init(store: AppStore, season: Season, replay: Bool = true) {
        self.season = season
        let workouts = Dictionary(grouping: store.workouts, by: \.uid)
        let measures = Dictionary(grouping: store.records("measures"), by: \.uid)
        let first = Day.monday(season.start)
        var entries = store.players.map { player in
            var member = player
            member.data["fri"] = .array(player.free.filter { $0 >= first && $0 <= season.end }.map(JSON.string))
            let score = Score(
                season, player: member, workouts: workouts[player.uid] ?? [],
                measures: measures[player.uid] ?? [], replay: replay)
            return Runner(player: player, total: score)
        }
        entries.sort { a, b in
            if a.total.points != b.total.points { return a.total.points > b.total.points }
            return a.total.seconds > b.total.seconds
        }
        var days = Set([season.start, max(season.start, min(season.end, Day.key()))])
        for i in entries.indices {
            let tied = i > 0 && entries[i - 1].total.points == entries[i].total.points
            entries[i].rank = tied ? entries[i - 1].rank : i + 1
            days.formUnion(entries[i].total.daily.keys)
        }
        runners = entries
        var running = entries.map { _ in 0 }
        frames = days.sorted().map { day in
            for i in entries.indices { running[i] += entries[i].total.daily[day] ?? 0 }
            return Frame(day: day, points: running)
        }
    }

    static func overtakes(_ frames: [Frame], index: Int) -> Int {
        var behind = Set<Int>()
        var count = 0
        for frame in frames {
            let mine = frame.points[index]
            for (i, points) in frame.points.enumerated() {
                if points > mine { behind.insert(i) }
                if points < mine, behind.remove(i) != nil { count += 1 }
            }
        }
        return count
    }
}

struct RivalStats {
    let sport: String
    let month: String
    let sessions: Int
    var streak = 0
    var gain = 0.0
    var improved: BodyMetric?
    var records = [BodyMetric: Double]()

    init(for runner: RivalRace.Runner, season: Season, workouts: [Doc], shared: [Doc]) {
        let eligible = workouts.filter { $0.uid == runner.id && runner.total.why[$0.id] == nil }.sorted {
            $0.day < $1.day
        }
        func favorite(_ items: [String]) -> (String, Int) {
            let counts = Dictionary(grouping: items, by: { $0 }).mapValues(\.count)
            let count = counts.values.max() ?? 0
            return (items.first { counts[$0] == count } ?? "", count)
        }
        sport =
            favorite(
                eligible.map {
                    let key = $0["sport"].string
                    let own = $0["own"].string
                    return key == "annet" && !own.isEmpty ? own : Sport.name(key)
                }
            ).0
        let (key, count) = favorite(eligible.map { String($0.day.prefix(7)) })
        month =
            key.isEmpty
            ? "Ingen økter ennå"
            : Day.date(key + "-01").formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "nb_NO")))
        sessions = count
        var run = 0
        var next = ""
        for week in runner.total.weeks.keys.sorted() where runner.total.weeks[week, default: 0] >= season.need {
            run = next == week ? run + 1 : 1
            streak = max(streak, run)
            next = Day.plus(week, 7)
        }
        for kind in BodyMetric.allCases where kind.isTest {
            let results = shared.filter {
                $0.uid == runner.id && $0["m"].string == kind.rawValue && $0.day >= season.start && $0.day <= season.end
            }.sorted { $0.day < $1.day }.compactMap { row -> Double? in
                if case .number(let n) = row["v"] { return n }
                return nil
            }
            guard let first = results.first, let best = kind == .k5 ? results.min() : results.max() else { continue }
            records[kind] = best
            let percent = first > 0 ? abs(best - first) * 100 / first : 0
            if percent > gain {
                gain = percent
                improved = kind
            }
        }
    }
}

enum RivalPage: String, CaseIterable {
    case profile = "Profil"
    case race = "Kappløp"
    case wrapped = "Wrapped"
}

struct RivalView: View {
    @Environment(AppStore.self) private var store
    let uid: String
    @State var mode: RivalPage = .profile
    var season: Season? = nil
    @State private var selected: String?

    var body: some View {
        let race = RivalRace(store: store, season: season ?? store.season)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Visning", selection: $mode) {
                    ForEach(RivalPage.allCases, id: \.self) { page in Text(page.rawValue).tag(page) }
                }.pickerStyle(.segmented)
                if let i = race.runners.firstIndex(where: { $0.id == (selected ?? uid) }) {
                    let runner = race.runners[i]
                    let stats = RivalStats(
                        for: runner, season: race.season, workouts: store.workouts,
                        shared: store.records("measures"))
                    if mode == .profile {
                        if race.runners.count > 1 {
                            Picker("Deltaker", selection: Binding(get: { runner.id }, set: { selected = $0 })) {
                                ForEach(race.runners) { r in Text(r.player.name).tag(r.id) }
                            }.pickerStyle(.menu)
                        }
                        RivalProfile(race: race, runner: runner, stats: stats)
                    } else {
                        RacePlayback(race: race, index: i, stats: stats, wrapped: mode == .wrapped)
                            .id(mode)
                        if mode == .race {
                            podium(race, index: i)
                        }
                    }
                } else {
                    Text("Deltakeren er ikke lenger i gruppa.")
                }
            }.padding(GP.gutter).frame(maxWidth: 630)
        }
        .background(GP.background)
        .navigationTitle(mode == .wrapped ? "GymPack Wrapped" : mode.rawValue)
    }

    private func podium(_ race: RivalRace, index: Int) -> some View {
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                Text("Pallen og nærmeste rivaler").font(.headline)
                let target = race.runners[index]
                let days =
                    Day.calendar.dateComponents([.day], from: Day.date(Day.key()), to: Day.date(race.season.end)).day
                    ?? 0
                Text(days < 0 ? "Sesongen er ferdig" : days == 0 ? "Siste dag" : "\(days) dager igjen")
                    .font(.subheadline).foregroundStyle(GP.muted)
                Text("Forskjell i poeng mot \(target.player.name)").font(.subheadline)
                ForEach(race.runners.indices, id: \.self) { i in
                    let r = race.runners[i]
                    if r.rank <= 3 || abs(index - i) <= 1 {
                        Button {
                            selected = r.id
                            mode = .profile
                        } label: {
                            HStack {
                                Text("\(r.rank). \(r.player.name)").font(.headline)
                                Spacer()
                                let gap = r.total.points - target.total.points
                                Text("\(r.total.points) p" + (i == index ? "" : " (\(gap > 0 ? "+" : "")\(gap))"))
                                Image(systemName: "chevron.right")
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private struct RivalProfile: View {
    @Environment(AppStore.self) private var store
    let race: RivalRace
    let runner: RivalRace.Runner
    let stats: RivalStats
    private var total: Score { runner.total }

    var body: some View {
        HStack(spacing: 14) {
            Avatar(player: runner.player, size: 54)
            VStack(alignment: .leading) {
                Text(runner.player.name).font(.title2.bold())
                Text("\(runner.rank). plass · \(total.points) poeng")
            }
            Spacer()
            Rocket(
                color: runner.player.color,
                level: runner.player.rocketLevel(points: total.points, goal: race.season.goal)
            )
            .frame(height: 68)
        }.foregroundStyle(.white).padding().background(NightSky(stage: .moon, showsMoon: false)).clipShape(
            RoundedRectangle(cornerRadius: 20))
        if runner.id == store.uid && !store.offline {
            NavigationLink {
                ProfileForm(first: false)
            } label: {
                Label("Rediger profil og bilde", systemImage: "person.crop.circle").frame(minHeight: 44)
            }
        }
        comparison
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                Text("Medaljer").font(.headline)
                if total.sessions > 0 { Label("Første økt", systemImage: "medal.fill") }
                if stats.streak >= 4 { Label("Fire uker på rad", systemImage: "flame.fill") }
                if total.bonus > 0 { Label("Rekordjeger", systemImage: "trophy.fill") }
                if total.points >= race.season.goal { Label("Månelanding", systemImage: "moon.stars.fill") }
                if total.sessions == 0 && total.bonus == 0 && total.points < race.season.goal {
                    Text("Logg en tellende økt for første medalje.")
                }
                Divider()
                Text("Delte sesongrekorder").font(.headline)
                if stats.records.isEmpty { Text("Ingen delte formtester.").foregroundStyle(GP.muted) }
                ForEach(BodyMetric.allCases) { metric in
                    if let value = stats.records[metric] {
                        LabeledContent(metric.label, value: metric.withUnit(value))
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        if runner.id == store.uid && race.season == store.season {
            RocketPicker(player: runner.player, points: total.points)
        }
        let past = store.pastSeasons.filter { $0.end < race.season.start }
        if !past.isEmpty {
            Text("Tidligere sesonger").font(.headline)
            ForEach(past, id: \.start) { season in
                let old = RivalRace(store: store, season: season, replay: false)
                if let entry = old.runners.first(where: { $0.id == runner.id }) {
                    NavigationLink {
                        RivalView(uid: runner.id, mode: .wrapped, season: season)
                    } label: {
                        HStack {
                            Text("\(Day.label(season.start)) \(String(season.start.prefix(4)))")
                            Spacer()
                            Text("\(entry.rank). plass · \(entry.total.points) p")
                            Image(systemName: "chevron.right")
                        }.frame(minHeight: 44)
                    }
                }
            }
        }
    }

    private var comparison: some View {
        let mine = race.runners.first { $0.id == store.uid && runner.id != $0.id }
        let metrics = [
            "Plassering", "Poeng", "Tellende økter", "Treningstid", "Distanse", "Rekordpoeng", "Favorittaktivitet",
        ]
        func values(_ r: RivalRace.Runner) -> [String] {
            let t = r.total
            let sport =
                r.id == runner.id
                ? stats.sport : RivalStats(for: r, season: race.season, workouts: store.workouts, shared: []).sport
            return [
                "\(r.rank). plass", "\(t.points)", "\(t.sessions)", Feed.duration(t.seconds),
                Feed.decimal(t.km, precision: 1) + " km", "\(t.bonus)", sport.isEmpty ? "–" : sport,
            ]
        }
        let own = mine.map(values)
        let other = values(runner)
        return Panel {
            VStack(alignment: .leading, spacing: 12) {
                Text(mine == nil ? "Sesongen" : "Meg mot \(runner.player.name)").font(.headline)
                Grid(alignment: .trailing, verticalSpacing: 12) {
                    if own != nil {
                        GridRow {
                            Color.clear.gridCellUnsizedAxes(.vertical)
                            Text("Meg")
                            Text(runner.player.name)
                        }.font(.subheadline.bold())
                    }
                    ForEach(metrics.indices, id: \.self) { i in
                        GridRow {
                            Text(metrics[i]).frame(maxWidth: .infinity, alignment: .leading)
                            if let own { Text(own[i]).bold() }
                            Text(other[i]).bold()
                        }.accessibilityElement(children: .combine)
                    }
                }
            }.font(.subheadline)
        }
    }
}

private struct RocketPicker: View {
    @Environment(AppStore.self) private var store
    let player: Doc
    let points: Int
    @State private var saving = false
    @State private var message = ""
    private let names = ["Klassisk", "Sideraketter", "Gullringer", "Stjernespiss"]
    private var unlocked: Int { Doc.unlocked(points, goal: store.season.goal) }
    private var selected: Int { player.selectedRocket <= unlocked ? player.selectedRocket : -1 }

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                Text("Min rakett").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 125))]) {
                    ForEach(names.indices, id: \.self) { i in
                        Button {
                            save(i)
                        } label: {
                            VStack {
                                Rocket(color: player.color, level: i).frame(height: 60)
                                Text(names[i]).font(.subheadline.bold())
                                if i > unlocked {
                                    let goal = Int(ceil(Doc.rocketMilestones[i] * Double(store.season.goal)))
                                    Label("\(goal) p", systemImage: "lock").font(.footnote)
                                }
                            }
                            .padding(8).frame(maxWidth: .infinity, minHeight: 130)
                            .background(
                                GP.accent.opacity(selected == i ? 0.2 : 0.04), in: RoundedRectangle(cornerRadius: 14)
                            )
                            .overlay(alignment: .topTrailing) {
                                if i == selected { Image(systemName: "checkmark.circle.fill").padding(8) }
                            }
                        }.disabled(i > unlocked)
                    }
                }
                Button {
                    save(-1)
                } label: {
                    Label(
                        "Velg høyeste nivå automatisk", systemImage: selected == -1 ? "checkmark.circle.fill" : "circle"
                    )
                    .frame(minHeight: 44)
                }
                if !message.isEmpty { Text(message).font(.subheadline) }
            }.disabled(saving || store.offline)
        }
    }

    private func save(_ level: Int) {
        guard var me = store.me, me.uid == player.uid, !saving else { return }
        saving = true
        message = "Lagrer …"
        me.data["rocketLevel"] = .number(Double(level))
        Task {
            defer { saving = false }
            do {
                try await store.put(me.path, me.data)
                message = "Raketten er lagret."
            } catch {
                message = "Kunne ikke lagre raketten. Prøv igjen."
            }
        }
    }
}

private struct RacePlayback: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    let race: RivalRace
    let index: Int
    let stats: RivalStats
    let wrapped: Bool
    @State private var step = 0
    @State private var playing = false
    private var count: Int { wrapped ? 8 : race.frames.count }
    private var current: Int { min(step, count - 1) }

    var body: some View {
        Group {
            if wrapped { story } else { replay }
        }.padding(18).frame(maxWidth: .infinity).foregroundStyle(.white)
            .background(NightSky(stage: .moon, showsMoon: false)).clipShape(RoundedRectangle(cornerRadius: 20))
        if count > 1 {
            VStack {
                Slider(
                    value: Binding(
                        get: { Double(current) },
                        set: {
                            playing = false
                            step = Int($0)
                        }),
                    in: 0...Double(count - 1), step: 1
                )
                .accessibilityLabel("Velg tidspunkt")
                .accessibilityValue(wrapped ? "\(current + 1) av \(count)" : Day.label(race.frames[current].day))
                HStack(spacing: 16) {
                    Button("Forrige") {
                        playing = false
                        step = current - 1
                    }.disabled(current == 0)
                    Spacer()
                    Button(playing ? "Pause" : current == count - 1 ? "På nytt" : "Spill av") {
                        if current == count - 1 { step = 0 }
                        playing.toggle()
                    }.buttonStyle(.borderedProminent)
                    Spacer()
                    Button("Neste") {
                        playing = false
                        step = current + 1
                    }.disabled(current == count - 1)
                }.frame(minHeight: 44)
            }
            .onAppear { playing = !reduceMotion && !voiceOver }
            .task(id: playing) {
                let delay = wrapped ? 5000 : max(300, min(1400, 18000 / count))
                while playing && current < count - 1 {
                    do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                    step = min(current + 1, count - 1)
                }
                playing = false
            }
        }
    }

    private var replay: some View {
        let frame = race.frames[current]
        return VStack(alignment: .leading, spacing: 12) {
            Text("\(Day.label(frame.day)) \(String(frame.day.prefix(4)))").font(.headline)
            ForEach(race.runners.indices, id: \.self) { i in
                let player = race.runners[i].player
                let points = frame.points[i]
                HStack {
                    Text(player.name)
                    Spacer()
                    Text("\(points) p").monospacedDigit()
                }
                GeometryReader { geo in
                    let progress = Double(points) / Double(max(1, race.runners[0].total.points))
                    Capsule().fill(.white.opacity(0.35)).frame(height: 3).offset(y: 16)
                    Rocket(color: player.color, level: player.rocketLevel(points: points, goal: race.season.goal))
                        .frame(width: 22, height: 34).rotationEffect(.degrees(90))
                        .offset(x: max(0, geo.size.width - 22) * progress)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.28), value: points)
                }.frame(height: 34).padding(.horizontal, 5)
            }
        }
    }

    private var story: some View {
        let runner = race.runners[current == 7 ? 0 : index]
        let landing = current >= 6 && runner.total.points >= race.season.goal
        let card = slide
        return VStack(spacing: 12) {
            Text("GYMPACK WRAPPED · \(current + 1)/\(count)").font(.caption.bold()).tracking(1.2)
            ZStack(alignment: .bottom) {
                if wrapped {
                    Image(systemName: "moon.fill").font(.title).foregroundStyle(.yellow)
                        .offset(x: 76, y: -64).accessibilityHidden(true)
                }
                if landing { Ellipse().fill(.white.opacity(0.8)).frame(width: 88, height: 16) }
                let level = runner.player.rocketLevel(points: runner.total.points, goal: race.season.goal)
                Rocket(color: runner.player.color, level: level).frame(height: 86).padding(.bottom, 6)
                    .transition(landing ? .move(edge: .top) : .opacity)
                    .id(current)
            }
            Text(card.0).font(.headline)
            Text(card.1).font(.system(.largeTitle, design: .rounded, weight: .bold)).id(current)
            Text(card.2).font(.subheadline)
        }.multilineTextAlignment(.center).frame(minHeight: 300)
            .animation(reduceMotion ? nil : .easeOut(duration: landing ? 1.2 : 0.45), value: current)
    }

    private var slide: (String, String, String) {
        let runner = race.runners[index]
        let total = runner.total
        let season = race.season
        let ended = Day.key() > season.end
        switch current {
        case 0:
            return (
                runner.player.name, total.sessions == 1 ? "1 tellende økt" : "\(total.sessions) tellende økter",
                "\(Day.label(season.start)) – \(Day.label(season.end)) \(String(season.end.prefix(4)))"
            )
        case 1:
            return (
                "Tid i aktivitet", Feed.duration(total.seconds), "\(Feed.decimal(total.km, precision: 1)) km til sammen"
            )
        case 2:
            return (
                "Beste måned", stats.month,
                stats.sessions == 0
                    ? ""
                    : (stats.sessions == 1 ? "1 økt" : "\(stats.sessions) økter")
                        + " · Favorittaktivitet i sesongen: \(stats.sport)"
            )
        case 3:
            return (
                "Lengste rekke", stats.streak == 1 ? "1 uke" : "\(stats.streak) uker",
                season.need == 1
                    ? "Med minst én tellende økt hver uke" : "Med minst \(season.need) tellende økter hver uke"
            )
        case 4:
            return (
                "Forbikjøringer", String(RivalRace.overtakes(race.frames, index: index)),
                "Målt ved slutten av hver dag"
            )
        case 5:
            guard let metric = stats.improved else {
                return ("Største fremgang", "Ingen forbedring ennå", "Basert på delte formtester")
            }
            return (
                "Største fremgang", Feed.decimal(stats.gain, precision: 1) + " %",
                metric.label + " · Fra første til beste delte resultat"
            )
        case 6:
            let destination =
                total.points >= season.goal ? "Månelanding!" : "\(season.goal - total.points) poeng til månen"
            return (
                ended ? "Sluttplassering" : "Plassering så langt", "\(runner.rank). plass",
                "\(total.points) poeng · \(destination)"
            )
        default:
            let leaders = race.runners.filter { $0.rank == 1 && $0.total.points > 0 }.map { $0.player.name }
            return (
                ended ? "Vinner av sesongen" : "I ledelsen",
                leaders.isEmpty ? "Ingen poeng ennå" : leaders.joined(separator: " og "),
                "\(race.runners[0].total.points) poeng"
            )
        }
    }
}
