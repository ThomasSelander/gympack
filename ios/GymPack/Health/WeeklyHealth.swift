import SwiftUI

struct HealthSummary: View {
    @Environment(AppStore.self) private var store
    @State private var setup = false
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        if store.healthStatus["on"]?.bool == true {
            let day = HealthText.serverDay()
            let today = store.records("health").first { $0.uid == store.uid && $0.day == day }
            Button {
                setup = true
            } label: {
                let layout =
                    size.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 16))
                layout {
                    Label(today?["steps"].valueText ?? "Skritt", systemImage: "figure.walk")
                    Label(today?["sleep"].durationText ?? "Søvn", systemImage: "moon.stars.fill")
                    if !size.isAccessibilitySize { Spacer() }
                    Image(systemName: "slider.horizontal.3")
                }
                .foregroundStyle(GP.accent)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .privacySensitive()
            .accessibilityLabel(
                "I dag, \(today?["steps"].valueText ?? "ingen") skritt. Søvn, \(today?["sleep"].durationText ?? "ikke registrert"). Helseinnstillinger"
            )
            .sheet(isPresented: $setup) { HealthSettings() }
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
                if let issue = store.healthStatus["garmin_err"]?.string, !issue.isEmpty {
                    Button {
                        setup = true
                    } label: {
                        Label(issue, systemImage: "exclamationmark.triangle")
                    }
                    .font(.footnote).tint(.red)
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
        let score = sleep && rows.contains { $0["score"].double > 0 }
        let field = sleep ? (score ? "score" : "sleep") : "steps"
        let peak = max(1, score ? 100 : rows.map { $0[field].double }.max() ?? 1)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(score ? "Søvnscore" : sleep ? "Søvntid" : "Skritt")
                Spacer()
                Text(sleep && !score ? HealthText.duration(peak) : HealthText.number(peak))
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
