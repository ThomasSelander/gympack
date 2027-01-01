import Charts
import SwiftUI

struct HealthSummary: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var size
    @State private var setup = false
    @State private var syncing = false
    @State private var error = ""
    var expanded = false

    var body: some View {
        let status = store.healthStatus
        if status["on"]?.bool == true {
            let day = HealthText.serverDay()
            let today = store.records("health").first { $0.uid == store.uid && $0.day == day }
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    if expanded { setup = true } else { store.tab = .body }
                } label: {
                    let layout =
                        size.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
                    layout {
                        reading("Skritt i dag", icon: "figure.walk", value: today?["steps"].valueText) {
                            if let today, today["goal"].double > 0, today["steps"] != .null {
                                let goal = today["goal"].double
                                let steps = today["steps"].double
                                ProgressView(value: max(0, min(steps / goal, 1))).tint(GP.accent)
                                Text(steps >= goal ? "Målet er nådd" : "\(HealthText.number(goal - steps)) igjen")
                            }
                        }
                        reading("Søvn i natt", icon: "moon.stars.fill", value: today?["sleep"].durationText) {
                            if let score = today?["score"].valueText { Text("Score \(score)/100") }
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint(expanded ? "Åpne helseinnstillinger" : "Åpne Helse")
                if expanded {
                    HStack {
                        let share = status["share"]?.bool == true
                        Label(share ? "Delt med gruppa" : "Privat", systemImage: share ? "person.2" : "lock")
                        Spacer()
                        Button("Endre deling") { setup = true }.frame(minHeight: 44)
                    }.font(.subheadline)
                }
                if status["garmin"]?.bool == true {
                    HStack {
                        let time = HealthText.timestamp(status["garmin_at"]?.string ?? "")
                        let issue = status["garmin_err"]?.string ?? ""
                        Button {
                            setup = true
                        } label: {
                            Label(
                                issue.isEmpty ? time.map { "Garmin · Oppdatert \($0)" } ?? "Garmin tilkoblet" : issue,
                                systemImage: issue.isEmpty ? "applewatch" : "exclamationmark.triangle"
                            )
                            .multilineTextAlignment(.leading)
                        }
                        Spacer()
                        if syncing {
                            ProgressView().accessibilityLabel("Henter fra Garmin")
                        } else {
                            Button {
                                Task { await sync() }
                            } label: {
                                Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                            }.accessibilityLabel("Hent fra Garmin").disabled(store.offline)
                        }
                    }.font(.footnote.weight(.medium))
                    if expanded && (today == nil || today?["steps"] == .null || today?["sleep"] == .null) {
                        Text("Mangler tall? Synkroniser klokka med Garmin Connect.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .privacySensitive()
            .sheet(isPresented: $setup) { HealthSettings() }
            .healthError($error)
        }
    }

    private func reading<Detail: View>(
        _ title: String, icon: String, value: String?, @ViewBuilder detail: () -> Detail
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).foregroundStyle(GP.accent).font(.subheadline.weight(.medium))
            Text(value ?? "–").foregroundStyle(.primary).font(.title3.bold().monospacedDigit())
            detail()
        }
        .font(.footnote).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
        .padding(14).background(GP.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    private func sync() async {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        do {
            let result = try await store.health(["op": "sync"]).object
            store.toast(result["ran"]?.bool == false ? "Nettopp hentet. Vent et minutt." : "Garmin er oppdatert.")
        } catch { self.error = error.localizedDescription }
        await store.refresh()
    }
}

private enum GarminMetric: String, CaseIterable {
    case restHR, hrv, battery, stress, vo2_generic, vo2_cycling, vo2_rowing

    var title: String {
        switch self {
        case .restHR: "Hvilepuls"
        case .hrv: "HRV om natten"
        case .battery: "Body Battery · siste verdi"
        case .stress: "Stress · dagssnitt"
        case .vo2_generic: "VO₂-maks"
        case .vo2_cycling: "VO₂-maks · sykkel"
        case .vo2_rowing: "VO₂-maks · roing"
        }
    }

    var unit: String {
        switch self {
        case .restHR: "slag/min"
        case .hrv: "ms"
        case .battery, .stress: "/ 100"
        case .vo2_generic, .vo2_cycling, .vo2_rowing: "ml/kg/min"
        }
    }
}

struct HealthTrends: View {
    @State private var metric = GarminMetric.restHR
    @Environment(AppStore.self) private var store
    @State private var period = LogPeriod.week
    @State private var selected: Date?

    var body: some View {
        let today = HealthText.serverDay()
        let rows = store.records("health").filter { $0.uid == store.uid && Day.valid($0.day) }.sorted { $0.day < $1.day }
        let current = rows.filter { period.includes($0.day, season: store.season, today: today) }
        Picker("Periode", selection: $period) {
            ForEach(LogPeriod.allCases) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.menu).onChange(of: period) { _, _ in selected = nil }
        let climbs = store.workouts.filter {
            $0.uid == store.uid && $0["elev"].double > 0 && period.includes($0.day, season: store.season, today: today)
        }
        if !climbs.isEmpty {
            Panel {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Høydemeter i perioden").font(.headline)
                    Text(HealthText.number(climbs.reduce(0) { $0 + $1["elev"].double }) + " m").font(.title3.bold())
                    Text("Fra \(climbs.count) \(climbs.count == 1 ? "økt" : "økter") med registrert stigning.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        graph("Skritt", key: "steps", current: current, all: rows, today: today)
        graph("Søvn", key: "sleep", current: current, all: rows, today: today)
        if store.healthStatus["insights"]?.bool == true {
            let personal = store.records("data").filter {
                $0.uid == store.uid && Day.valid($0.day) && $0.id == "garmin-" + $0.day
            }.sorted { $0.day < $1.day }
            let visible = personal.filter { period.includes($0.day, season: store.season, today: today) }
            VStack(alignment: .leading, spacing: 8) {
                Label("Private Garmin-tall", systemImage: "lock.fill").font(.headline)
                Picker("Privat Garmin-måling", selection: $metric) {
                    ForEach(GarminMetric.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.menu).onChange(of: metric) { _, _ in selected = nil }
                Text("Bare du ser disse tallene. Hvilke målinger du får, avhenger av klokka og Garmin Connect.")
                    .font(.footnote).foregroundStyle(.secondary)
                graph(metric.title, key: metric.rawValue, current: visible, all: personal, today: today)
            }.privacySensitive()
        }
    }

    private func graph(_ title: String, key: String, current: [Doc], all: [Doc], today: String) -> some View {
        let rows = current.filter { $0[key] != .null }
        let nearest = selected.flatMap { date in
            rows.min { abs(Day.date($0.day).timeIntervalSince(date)) < abs(Day.date($1.day).timeIntervalSince(date)) }
        } ?? rows.last
        func format(_ value: Double) -> String {
            if key == "sleep" { return HealthText.duration(value) }
            if let metric = GarminMetric(rawValue: key) { return HealthText.number(value) + " " + metric.unit }
            return HealthText.number(value)
        }
        func average(_ docs: [Doc]) -> String {
            let values = docs.filter { $0[key] != .null && (key != "steps" || $0.day != today) }
            guard !values.isEmpty else { return "–" }
            return format(values.map { $0[key].double }.reduce(0, +) / Double(values.count))
        }
        let lastWeek = Day.plus(today, -7)
        let previous = Day.plus(today, -14)
        return Panel {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.headline)
                if let nearest {
                    Text("\(format(nearest[key].double)) · \(Day.label(nearest.day))")
                        .font(.title3.bold().monospacedDigit())
                        .accessibilityIdentifier("trend-" + key)
                    Chart(rows, id: \.path) { row in
                        BarMark(x: .value("Dag", Day.date(row.day), unit: .day), y: .value(title, row[key].double))
                            .foregroundStyle(row.day == nearest.day ? GP.flame : GP.accent)
                            .accessibilityLabel(Day.label(row.day)).accessibilityValue(format(row[key].double))
                    }
                    .chartYAxis(.hidden)
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 3)) { AxisValueLabel(format: .dateTime.day().month()) }
                    }
                    .chartXSelection(value: $selected)
                    .frame(height: 136)
                    LabeledContent(key == "steps" ? "Snitt uten i dag" : "Snitt i perioden", value: average(rows))
                    LabeledContent("Siste 7 hele dager", value: average(all.filter { $0.day >= lastWeek && $0.day < today }))
                    LabeledContent("Forrige 7 dager", value: average(all.filter { $0.day >= previous && $0.day < lastWeek }))
                } else {
                    Text("Ingen tall i perioden.").foregroundStyle(.secondary)
                }
            }.font(.subheadline)
        }
    }
}

struct GarminWorkoutDetails: View {
    @Environment(AppStore.self) private var store
    let workout: Doc

    var body: some View {
        if workout.uid == store.uid, workout["src"].string == "garmin",
            store.healthStatus["insights"]?.bool == true,
            let values = store.records("data").first(where: {
                $0.path == "data/users/\(store.uid)/garmin-\(workout.id)"
            })
        {
            DisclosureGroup("Garmin-tall · bare deg") {
                if let average = values["avgHR"].valueText {
                    LabeledContent("Snittpuls", value: average + " slag/min")
                }
                if let peak = values["maxHR"].valueText {
                    LabeledContent("Makspuls", value: peak + " slag/min")
                }
                if let calories = values["kcal"].valueText {
                    LabeledContent("Energi", value: calories + " kcal")
                }
                ForEach(1...5, id: \.self) { zone in
                    let value = values["zone\(zone)"]
                    if value != .null {
                        LabeledContent("Pulssone \(zone)", value: "\(value.int / 60) min \(value.int % 60) s")
                    }
                }
            }.font(.subheadline).privacySensitive()
        }
    }
}

extension JSON {
    fileprivate var valueText: String? { self == .null ? nil : HealthText.number(double) }
    fileprivate var durationText: String? { self == .null ? nil : HealthText.duration(double) }
}

struct WeeklyHealth: View {
    @Environment(AppStore.self) private var store
    @State private var manual = false
    @State private var showSleep = false
    @State private var offset = 0
    @State private var selected: String?
    @State private var setup = false

    var body: some View {
        let records = store.records("health").filter { Day.valid($0.day) }
        let all = Dictionary(grouping: records, by: \.uid)
        let people = store.players.filter { all[$0.id] != nil }
        let today = HealthText.serverDay()
        let days = (0...6).map { Day.plus(today, $0 - 6 - offset * 7) }
        let week = records.filter { days.contains($0.day) }
        let key = showSleep ? "sleep" : "steps"
        let chosen =
            selected.flatMap { days.contains($0) ? $0 : nil } ?? week.filter { $0[key] != .null }.map(\.day).max()
            ?? days[6]
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Søvn og skritt", systemImage: "heart.fill")
                        .font(.headline).foregroundStyle(GP.accent)
                    Spacer()
                    if !store.healthStatus.isEmpty {
                        Button {
                            manual = true
                        } label: {
                            Image(systemName: "plus.circle.fill").font(.title2).frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain).foregroundStyle(GP.accent)
                        .accessibilityLabel("Registrer søvn og skritt")
                    }
                }
                if people.isEmpty {
                    Text("Følg utviklingen din fra dag til dag. Du velger selv om gruppa får se tallene.")
                        .foregroundStyle(.secondary).font(.subheadline)
                    Button("Koble til Garmin eller iPhone") { setup = true }.buttonStyle(.bordered)
                } else {
                    Picker("Vis", selection: $showSleep) {
                        Text("Skritt").tag(false)
                        Text("Søvn").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).onChange(of: showSleep) { _, _ in selected = nil }
                    period(days, first: records.map(\.day).min() ?? days[0])
                    HealthBars(days: days, rows: week, people: people, chosen: chosen, sleep: showSleep) {
                        selected = $0
                    }
                    Text((showSleep ? "Natt til " : "") + Day.label(chosen)).font(.headline)
                    VStack(spacing: 4) {
                        ForEach(people) { player in
                            if player != people.first { Divider() }
                            DayBreakdown(
                                player: player, rows: week.filter { $0.uid == player.id }, day: chosen, sleep: showSleep
                            )
                        }
                    }
                    Text(showSleep ? "Søvn gir ikke poeng." : "Snittet utelater dagens skritt. Skritt gir ikke poeng.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .sheet(isPresented: $setup) { HealthSettings() }
        .sheet(isPresented: $manual) { ManualHealth() }
    }

    private func period(_ days: [String], first: String) -> some View {
        HStack {
            Button {
                offset += 1
                selected = nil
            } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Forrige sju dager")
            .disabled(first >= days[0])
            Spacer()
            Text("\(Day.label(days[0])) – \(Day.label(days[6]))").font(.subheadline.weight(.medium))
            Spacer()
            Button {
                offset -= 1
                selected = nil
            } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Neste sju dager")
            .disabled(offset == 0)
        }
        .buttonStyle(.plain)
    }
}

private struct HealthBars: View {
    let days: [String]
    let rows: [Doc]
    let people: [Doc]
    let chosen: String
    let sleep: Bool
    let choose: (String) -> Void

    var body: some View {
        let field = sleep ? "sleep" : "steps"
        let peak = max(1, rows.map { $0[field].double }.max() ?? 1)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(sleep ? "Søvntid" : "Skritt")
                Spacer()
                Text(sleep ? HealthText.duration(peak) : HealthText.number(peak))
            }.font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    let samples = rows.filter { $0.day == day }
                    let summary = people.compactMap { player -> String? in
                        guard let value = samples.first(where: { $0.uid == player.id })?[field], value != .null else {
                            return nil
                        }
                        let formatted =
                            field == "sleep" ? HealthText.duration(value.double) : HealthText.number(value.double)
                        return "\(player.name) \(formatted)"
                    }
                    Button {
                        choose(day)
                    } label: {
                        VStack(spacing: 8) {
                            HStack(alignment: .bottom, spacing: people.count > 5 ? 0 : 2) {
                                ForEach(people) { player in
                                    let amount = samples.first { $0.uid == player.id }?[field].double ?? 0
                                    Capsule().fill(player.color)
                                        .frame(maxWidth: 12)
                                        .frame(height: 100 * min(1, max(0, amount / peak)))
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 100, alignment: .bottom)
                            Text(Day.date(day), format: .dateTime.weekday(.narrow))
                                .font(.caption2.bold())
                            Text(Day.date(day), format: .dateTime.day())
                                .font(.caption.weight(.medium).monospacedDigit())
                        }
                        .padding(.vertical, 8)
                        .foregroundStyle(chosen == day ? GP.accent : .secondary)
                        .background(
                            chosen == day ? GP.accent.opacity(0.12) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Day.label(day))
                    .accessibilityValue(summary.isEmpty ? "Ingen tall" : summary.joined(separator: ", "))
                    .accessibilityAddTraits(chosen == day ? .isSelected : [])
                }
            }
            .overlay(alignment: .top) { Divider().allowsHitTesting(false) }
        }
    }
}

private struct DayBreakdown: View {
    let player: Doc
    let rows: [Doc]
    let day: String
    let sleep: Bool
    @State private var expanded = false
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let record = rows.first { $0.day == day }
        let values = rows.compactMap { row -> Double? in
            if !sleep && row.day == HealthText.serverDay() { return nil }
            let value = row[sleep ? "sleep" : "steps"]
            return value == .null ? nil : value.double
        }
        let main = sleep ? record?["sleep"].durationText : record?["steps"].valueText
        DisclosureGroup(isExpanded: $expanded) {
            VStack(spacing: 8) {
                if sleep {
                    if let score = record?["score"].valueText { LabeledContent("Søvnscore", value: score) }
                    if let bed = record?["bed"].string, !bed.isEmpty { LabeledContent("La seg", value: bed) }
                    if let up = record?["up"].string, !up.isEmpty { LabeledContent("Sto opp", value: up) }
                    if let deep = record?["deep"].durationText { LabeledContent("Dyp søvn", value: deep) }
                    if let rem = record?["rem"].durationText { LabeledContent("REM", value: rem) }
                    if let light = record?["light"].durationText { LabeledContent("Lett søvn", value: light) }
                    if let awake = record?["awake"].durationText { LabeledContent("Våken", value: awake) }
                    let scores = rows.compactMap { $0["score"] != .null ? $0["score"].double : nil }
                    if !scores.isEmpty {
                        LabeledContent(
                            "Snittscore", value: HealthText.number(scores.reduce(0, +) / Double(scores.count)))
                    }
                } else {
                    if let record, record["goal"].double > 0, record["steps"] != .null {
                        let ratio = record["steps"].double / record["goal"].double
                        LabeledContent(
                            "Dagsmål",
                            value: "\(HealthText.number(ratio * 100)) % av \(HealthText.number(record["goal"].double))")
                    }
                    if let record, record["dist"] != .null {
                        LabeledContent(
                            "Distanse", value: HealthText.number(record["dist"].double / 1000, decimals: 1) + " km")
                    }
                    let steps = rows.filter { $0["steps"] != .null }.map { $0["steps"].double }
                    if let best = steps.max() {
                        LabeledContent("Beste dag", value: HealthText.number(best))
                        LabeledContent("Totalt", value: HealthText.number(steps.reduce(0, +)))
                    }
                }
                if !values.isEmpty {
                    let avg = values.reduce(0, +) / Double(values.count)
                    LabeledContent("Snitt", value: sleep ? HealthText.duration(avg) : HealthText.number(avg))
                }
                if main == nil { Text("Ingen tall for denne dagen").foregroundStyle(.secondary) }
            }
            .font(.subheadline.monospacedDigit()).padding(.vertical, 8)
        } label: {
            let layout =
                size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                HStack {
                    Circle().fill(player.color).frame(width: 9, height: 9)
                    Text(player.name)
                }
                if !size.isAccessibilitySize { Spacer(minLength: 4) }
                HStack {
                    Text(main ?? "–").font(.headline.monospacedDigit())
                    if sleep, let score = record?["score"].valueText {
                        Text(score).font(.caption.bold()).foregroundStyle(GP.accent).accessibilityLabel(
                            "Score \(score)")
                    }
                }
            }.frame(minHeight: 44)
        }
    }
}
