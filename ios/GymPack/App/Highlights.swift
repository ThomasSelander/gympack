import SwiftUI

// Bruk bare økter som allerede teller i konkurransen. Merkene endrer aldri poeng.
struct Highlights {
    struct Total: Hashable {
        let title: String
        let period: String
        var count = 0
        var seconds = 0
        var km = 0.0

        mutating func add(_ entry: Doc) {
            count += 1
            seconds += entry["sec"].int
            km += entry["km"].double
        }
    }

    struct Challenge: Identifiable {
        let id: String
        let detail: String
        let symbol: String
        let value: Double
        let goal: Int

        var complete: Bool { value >= Double(goal) }
        var progress: Double { min(1, value / Double(goal)) }
    }

    let totals: [Total]
    let challenges: [Challenge]
    let week: String

    @MainActor init(store: AppStore, today: String = Day.key()) {
        let end = min(today, store.season.end)
        week = Day.monday(end)
        var recent = Total(title: "Uka", period: Day.label(week) + " – " + Day.label(Day.plus(week, 6)))
        var month = Total(
            title: "Måneden",
            period: Day.date(end).formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "nb_NO"))))
        var season = Total(
            title: "Sesongen", period: Day.label(store.season.start) + " – " + Day.label(store.season.end))
        var seconds = 0
        var early = 0
        var sports = Set<String>()
        var weeklyCounts: [String: Int] = [:]
        for workout in store.workouts where workout.day <= end && store.score(workout.uid).why[workout.id] == nil {
            if workout.day >= week {
                weeklyCounts[workout.uid, default: 0] += 1
                seconds += workout["sec"].int
                if workout["time"].string.wholeMatch(of: #/0[0-9]:[0-5][0-9]/#) != nil { early += 1 }
                if workout.uid == store.uid {
                    recent.add(workout)
                    let sport = workout["sport"].string
                    let own = workout["own"].string
                    sports.insert(sport == "annet" && !own.isEmpty ? own : sport)
                }
            }
            if workout.uid == store.uid {
                if workout.day.prefix(7) == end.prefix(7) { month.add(workout) }
                season.add(workout)
            }
        }
        totals = [recent, month, season]
        let need = store.season.need
        let start = week
        let done = weeklyCounts.values.filter { $0 >= need }.count
        let weeks = store.score(store.uid).weeks
        var day = recent.count >= need ? start : Day.plus(start, -7)
        var streak = 0
        while weeks[day, default: 0] >= need {
            streak += 1
            day = Day.plus(day, -7)
        }
        challenges = [
            Challenge(
                id: "Hele gjengen", detail: "Nå ukemålet sammen", symbol: "person.3.fill", value: Double(done),
                goal: max(1, store.players.count)),
            Challenge(
                id: "Ti timer", detail: "Samlet treningstid i timer", symbol: "stopwatch.fill",
                value: Double(seconds) / 3600, goal: 10),
            Challenge(
                id: "Morgenfugler", detail: "Økter før kl. 10 i gruppa", symbol: "sunrise.fill", value: Double(early),
                goal: 3),
            Challenge(
                id: "Stabilitet", detail: "Dine ukemål på rad", symbol: "flame.fill", value: Double(streak), goal: 4),
            Challenge(
                id: "Variasjon", detail: "Dine aktivitetstyper denne uka", symbol: "figure.mixed.cardio",
                value: Double(sports.count), goal: 3),
        ]
    }
}

struct ChallengeLink: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let highlights = Highlights(store: store)
        let complete = highlights.challenges.filter(\.complete).count
        NavigationLink {
            HighlightsView()
        } label: {
            Panel {
                HStack(spacing: 12) {
                    Image(systemName: "medal.fill").font(.title).foregroundStyle(GP.flame)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Day.calendar.component(.weekday, from: Date()) == 1 ? "Ukesoppsummering" : "Utfordringer")
                            .font(.headline)
                        Text("\(complete) av \(highlights.challenges.count) merker · Se høydepunkter")
                            .font(.subheadline).foregroundStyle(GP.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(GP.accent)
                }
            }
        }.buttonStyle(.plain).accessibilityIdentifier("challenges")
    }
}

struct HighlightsView: View {
    @Environment(AppStore.self) private var store
    @State private var period = 0

    var body: some View {
        let highlights = Highlights(store: store)
        let total = highlights.totals[period]
        let stage = FlightStage.current(store.score(store.uid).points, goal: store.season.goal)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Periode", selection: $period) {
                    ForEach(highlights.totals.indices, id: \.self) { i in Text(highlights.totals[i].title).tag(i) }
                }.pickerStyle(.segmented).labelsHidden()
                RecapCard(total: total, color: store.me?.color ?? GP.accent, stage: stage)
                ShareRecap(total: total, color: store.me?.color ?? GP.accent, stage: stage)
                    .id(total)
                Text("Ukas utfordringer").font(.title2.bold())
                Text(
                    "\(Day.label(highlights.week)) – \(Day.label(Day.plus(highlights.week, 6))) · Bare tellende økter gir merker. Merkene gir ingen ekstra poeng."
                )
                .font(.subheadline).foregroundStyle(GP.muted)
                ForEach(highlights.challenges) { challenge in
                    Panel {
                        HStack(spacing: 12) {
                            Image(systemName: challenge.symbol).font(.title3)
                                .frame(width: 44, height: 44)
                                .foregroundStyle(challenge.complete ? GP.flame : GP.muted)
                                .background((challenge.complete ? GP.flame : GP.muted).opacity(0.12), in: Circle())
                            VStack(alignment: .leading, spacing: 6) {
                                Text(challenge.id).font(.headline)
                                Text(challenge.detail).font(.subheadline).foregroundStyle(GP.muted)
                                FlightGauge(value: challenge.progress, color: GP.accent, track: GP.accent.opacity(0.12))
                                HStack {
                                    Text("\(Feed.decimal(challenge.value, precision: 1)) av \(challenge.goal)")
                                    if challenge.complete {
                                        Label("Oppnådd", systemImage: "checkmark.seal.fill").foregroundStyle(GP.accent)
                                    }
                                }.font(.footnote.bold())
                            }
                        }.accessibilityElement(children: .combine)
                    }
                }
            }.padding(GP.gutter)
        }.background(GP.background).navigationTitle("Høydepunkter")
    }
}

private struct RecapCard: View {
    let total: Highlights.Total
    let color: Color
    let stage: FlightStage

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("GymPack · " + total.period).font(.subheadline.bold())
            Text(total.title == "Uka" ? "Uka mi" : total.title == "Måneden" ? "Måneden min" : "Sesongen min").font(
                .title.bold())
            Label("\(total.count) \(total.count == 1 ? "økt" : "økter")", systemImage: "bolt.fill")
            Label(total.seconds > 0 ? Feed.duration(total.seconds) : "0 min", systemImage: "clock")
            Label("\(Feed.decimal(total.km, precision: 1)) km", systemImage: "map")
        }
        .font(.title3.bold())
        .padding(.trailing, 78)
        .frame(maxWidth: .infinity, alignment: .leading).padding(22)
        .foregroundStyle(.white)
        .background {
            NightSky(stage: stage).overlay(
                LinearGradient(
                    colors: [.black.opacity(0.76), .black.opacity(0.52), .clear], startPoint: .leading,
                    endPoint: .trailing)
            )
            .overlay(alignment: .bottomTrailing) {
                Rocket(color: color).frame(height: 114).rotationEffect(.degrees(18)).padding([.trailing, .bottom], 28)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }
}

// Bare egne treningstall fra forhåndsvisningen deles, uten navn eller helsedata.
private struct ShareRecap: View {
    let total: Highlights.Total
    let color: Color
    let stage: FlightStage
    @State private var picture: Image?
    @State private var failed = false
    var body: some View {
        Group {
            if let picture {
                ShareLink(item: picture, preview: SharePreview("GymPack", image: picture)) {
                    Label("Del som bilde", systemImage: "square.and.arrow.up").frame(minHeight: 44)
                }
            } else if failed {
                Text("Kunne ikke lage bildet. Prøv å åpne oppsummeringen på nytt.")
                    .font(.subheadline).foregroundStyle(GP.muted)
            } else {
                ProgressView("Lager bilde …").foregroundStyle(GP.muted)
            }
        }.task {
            let card = RecapCard(total: total, color: color, stage: stage)
                .environment(\.locale, Locale(identifier: "nb_NO"))
                .environment(\.dynamicTypeSize, .large).frame(width: 420)
            let renderer = ImageRenderer(content: card)
            renderer.scale = 3
            if let cg = renderer.cgImage {
                picture = Image(decorative: cg, scale: 3)
            } else {
                failed = true
            }
        }
    }
}
