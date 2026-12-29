import Charts
import SwiftUI

struct BodyView: View {
    @Environment(AppStore.self) private var store
    @State private var setup = false
    @State private var newMeasurement = false
    @State private var page = Page.overview
    private enum Page: String, CaseIterable {
        case overview = "Oversikt", trends = "Utvikling", records = "Rekorder"
    }
    @State private var entry: BodyMetric?

    var body: some View {
        let values = measurements(store)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Picker("Helsevisning", selection: $page) {
                    ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                switch page {
                case .overview:
                    HealthSummary(expanded: true)
                    WeeklyHealth()
                case .trends: HealthTrends()
                case .records:
                    metrics("Personlige rekorder", isTest: true, values: values)
                    Text("Dine beste tester, inkludert private målinger.").font(.footnote).foregroundStyle(.secondary)
                }
                if page != .records {
                    metrics("Formtester", isTest: true, values: values)
                    metrics("Målinger", isTest: false, values: values)
                }
            }
            .padding(.horizontal, GP.gutter)
            .padding(.vertical, 12)
        }
        .background(GP.background)
        .navigationTitle("Helse")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    setup = true
                } label: {
                    Label("Helseinnstillinger", systemImage: "slider.horizontal.3")
                }
                Button {
                    newMeasurement = true
                } label: {
                    Label("Ny måling", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $setup) { HealthSettings() }
        .sheet(isPresented: $newMeasurement) { MeasurementEditor(metric: .vekt, chooseType: true) }
        .sheet(item: $entry) { MeasurementEditor(metric: $0) }
        .refreshable { await store.refresh() }
        .privacySensitive()
    }

    private func metrics(_ name: String, isTest: Bool, values: [Doc]) -> some View {
        let metrics = BodyMetric.allCases.filter { $0.isTest == isTest }
        let records = store.score(store.uid).records
        return VStack(alignment: .leading, spacing: 10) {
            Text(name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Panel {
                VStack(spacing: 0) {
                    ForEach(metrics) { metric in
                        if metric != metrics.first { Divider().padding(.leading, 36) }
                        let own = values.filter { $0.uid == store.uid && $0["m"].string == metric.rawValue }
                        let latest = page == .records ? metric.best(in: own) : own.last
                        if latest == nil && !values.contains(where: { $0["m"].string == metric.rawValue }) {
                            Button {
                                entry = metric
                            } label: {
                                MetricRow(metric: metric, latest: nil, records: records, quickAdd: true)
                            }.buttonStyle(.plain)
                        } else {
                            NavigationLink {
                                MetricDetail(metric: metric)
                            } label: {
                                MetricRow(metric: metric, latest: latest, records: records)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            if isTest {
                Text(
                    "Første delte test setter utgangspunktet. Fra neste måned gir en ny personlig rekord ett poeng per test."
                )
                .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

extension BodyMetric {
    func best(in rows: [Doc]) -> Doc? {
        guard isTest else { return nil }
        return rows.min { self == .k5 ? $0["v"].double < $1["v"].double : $0["v"].double > $1["v"].double }
    }
}

@MainActor private func measurements(_ store: AppStore) -> [Doc] {
    let mine = store.records("data").filter { $0.path.hasPrefix("data/users/\(store.uid)/") }
    return (store.records("measures") + mine).filter {
        guard case .number(let value) = $0["v"] else { return false }
        return Day.valid($0.day) && value.isFinite && (0...999_999).contains(value)
    }.sorted {
        $0.day == $1.day ? $0["created"].double < $1["created"].double : $0.day < $1.day
    }
}

private struct MetricRow: View {
    let metric: BodyMetric
    let latest: Doc?
    let records: [String: Double]
    var quickAdd = false
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: metric.symbol)
                .foregroundStyle(metric.isTest ? GP.flame : GP.accent)
                .frame(width: 24).accessibilityHidden(true)
            let layout =
                size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                Text(metric.label).font(.body.weight(.medium))
                if !size.isAccessibilitySize { Spacer(minLength: 4) }
                if let latest {
                    HStack(spacing: 5) {
                        if latest.path.hasPrefix("data/") {
                            Image(systemName: "lock.fill").font(.caption2).accessibilityLabel("Privat")
                        }
                        Text(metric.withUnit(latest["v"].double)).monospacedDigit()
                    }
                    .foregroundStyle(.secondary)
                } else {
                    Text(quickAdd ? "Legg til" : "Se gruppa").font(.subheadline).foregroundStyle(GP.accent)
                }
                if records[String(Day.key().prefix(7)) + metric.rawValue] != nil {
                    Text("+1").font(.caption.bold()).foregroundStyle(GP.flame)
                        .accessibilityLabel("Ett poeng denne måneden")
                }
            }
            Image(systemName: quickAdd ? "plus" : "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct MetricDetail: View {
    @Environment(AppStore.self) private var store
    let metric: BodyMetric
    @State private var edit = false
    @State private var remove: Doc?
    @State private var error = ""
    @State private var selected: Date?
    @State private var period = LogPeriod.all

    var body: some View {
        let today = Day.key()
        let rows = measurements(store).filter {
            $0["m"].string == metric.rawValue && period.includes($0.day, season: store.season, today: today)
        }
        let groups = Dictionary(grouping: rows, by: \.uid)
        let mine = groups[store.uid] ?? []
        let participants = store.players.filter { groups[$0.id] != nil }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                Picker("Periode", selection: $period) {
                    ForEach(LogPeriod.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.menu).onChange(of: period) { _, _ in selected = nil }
                if rows.isEmpty {
                    ContentUnavailableView(
                        "Ingen målinger i perioden", systemImage: metric.symbol,
                        description: Text("Logg den første målingen for å følge utviklingen."))
                } else {
                    Panel { trend(rows) }
                }
                Button {
                    edit = true
                } label: {
                    Label("Registrer måling", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(PrimaryButtonStyle())
                if !participants.isEmpty {
                    Text("Utvikling").font(.title2.bold())
                    Panel {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(participants) { player in
                                if player.id != participants.first?.id { Divider() }
                                comparison(player, rows: groups[player.id] ?? [])
                            }
                        }
                    }
                }
                if !mine.isEmpty {
                    Text("Dine målinger").font(.title2.bold())
                    ForEach(mine.reversed(), id: \.path) { row in
                        history(row)
                        Divider()
                    }
                }
            }
            .padding(GP.gutter)
        }
        .background(GP.background)
        .navigationTitle(metric.label)
        .sheet(isPresented: $edit) { MeasurementEditor(metric: metric) }
        .confirmationDialog(
            "Slette målingen?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }),
            titleVisibility: .visible, presenting: remove
        ) { row in
            Button("Slett måling", role: .destructive) {
                Task {
                    do {
                        try await store.delete(row.path)
                        store.toast("Målingen er slettet.")
                    } catch { self.error = error.localizedDescription }
                }
            }
        }
        .healthError($error)
        .privacySensitive()
    }

    private func history(_ row: Doc) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(metric.withUnit(row["v"].double)).font(.headline)
                HStack(spacing: 4) {
                    Text(Day.date(row.day), format: .dateTime.day().month().year())
                    if row.path.hasPrefix("data/") { Label("Privat", systemImage: "lock.fill") }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(role: .destructive) {
                remove = row
            } label: {
                Image(systemName: "trash").frame(width: 44, height: 44)
            }.accessibilityLabel("Slett måling fra \(HealthText.day(Day.date(row.day)))")
        }
    }

    @ViewBuilder private func comparison(_ player: Doc, rows: [Doc]) -> some View {
        if let first = rows.first, let last = rows.last {
            let records = store.score(player.id).records
            let change = last["v"].double - first["v"].double
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Circle().fill(player.color).frame(width: 9, height: 9)
                    Text(player.name).font(.headline)
                    Spacer()
                    Text(metric.withUnit(last["v"].double)).font(.headline.monospacedDigit())
                }
                if rows.count >= 2 {
                    let prefix = change > 0 ? "+" : change < 0 ? "−" : ""
                    Text("Fra \(metric.withUnit(first["v"].double)) · Endring \(prefix)\(metric.format(abs(change)))")
                        .font(.subheadline)
                }
                if metric.isTest, let best = records[metric.rawValue] {
                    let bonus = records[String(Day.key().prefix(7)) + metric.rawValue] != nil
                    Text("Delt rekord \(metric.withUnit(best))\(bonus ? " · +1 denne måneden" : "")")
                        .font(.subheadline.weight(.medium)).foregroundStyle(GP.accent)
                }
                Text("Sist målt \(HealthText.day(Day.date(last.day)))").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func trend(_ rows: [Doc]) -> some View {
        let all = rows.map { $0["v"].double }
        let lo = all.min() ?? 0
        let hi = all.max() ?? 0
        let pad = max((hi - lo) * 0.15, metric == .k5 ? 20 : 1)
        let nearest = selected.flatMap { date in
            rows.min { abs(Day.date($0.day).timeIntervalSince(date)) < abs(Day.date($1.day).timeIntervalSince(date)) }
        }
        let heading = nearest ?? rows.last
        let best = metric.best(in: rows.filter { $0.uid == store.uid })
        return VStack(alignment: .leading, spacing: 10) {
            if let row = heading {
                Text(HealthText.day(Day.date(row.day))).font(.subheadline).foregroundStyle(.secondary)
                ForEach(rows.filter { $0.day == row.day }, id: \.path) { day in
                    HStack {
                        Circle().fill(store.player(day.uid)?.color ?? GP.accent).frame(width: 9, height: 9)
                        Text(store.player(day.uid)?.name ?? "–").foregroundStyle(.secondary)
                        Spacer()
                        Text(metric.withUnit(day["v"].double)).font(.title3.bold().monospacedDigit())
                    }
                }
            }
            Chart {
                ForEach(rows, id: \.path) { row in
                    let date = Day.date(row.day)
                    let name = store.player(row.uid)?.name ?? "–"
                    LineMark(
                        x: .value("Dato", date), y: .value(metric.label, row["v"].double),
                        series: .value("Medlem", row.uid)
                    )
                    .foregroundStyle(store.player(row.uid)?.color ?? GP.accent)
                    .symbol(.circle)
                    .accessibilityLabel("\(name), \(HealthText.day(date))")
                    .accessibilityValue(metric.withUnit(row["v"].double))
                }
                if let best {
                    PointMark(x: .value("Dato", Day.date(best.day)), y: .value(metric.label, best["v"].double))
                        .symbolSize(85).foregroundStyle(GP.flame)
                        .accessibilityLabel("Din rekord i perioden")
                }
                if let nearest {
                    RuleMark(x: .value("Valgt", Day.date(nearest.day))).foregroundStyle(.secondary)
                }
            }
            .chartXScale(range: .plotDimension(padding: 8))
            .chartYScale(domain: max(0, lo - pad)...(hi + pad))
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { tick in
                    AxisGridLine()
                    if let value = tick.as(Double.self) { AxisValueLabel(metric.format(value)) }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { AxisValueLabel(format: .dateTime.day().month()) }
            }
            .chartXSelection(value: $selected)
            .frame(height: 185)
            if let best {
                Label("Din rekord i perioden · \(metric.withUnit(best["v"].double))", systemImage: "trophy.fill")
                    .font(.subheadline.bold()).foregroundStyle(GP.accent)
            }
        }
    }
}

struct MeasurementEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var metric: BodyMetric
    var chooseType = false
    @State private var date = Date()
    @State private var value = ""
    @State private var shared = false
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if chooseType {
                        Picker("Måling", selection: $metric) {
                            ForEach(BodyMetric.allCases) { Text($0.label).tag($0) }
                        }.onChange(of: metric) { _, _ in
                            value = ""
                            shared = false
                        }
                        .accessibilityIdentifier("measurement-type")
                    }
                    HStack {
                        TextField(metric == .k5 ? "25:30" : "Verdi", text: $value)
                            .accessibilityLabel(metric.label)
                            #if os(iOS)
                                .keyboardType(metric.integerOnly ? .numberPad : .decimalPad)
                            #endif
                        Text(metric.unit).foregroundStyle(.secondary)
                    }
                    DatePicker("Dato", selection: $date, in: ...Date(), displayedComponents: .date)
                } footer: {
                    Text(metric == .k5 ? "Skriv 25,30 for 25 minutter og 30 sekunder." : metric.guidance)
                }
                Section {
                    Toggle("Del med gruppa", isOn: $shared)
                } footer: {
                    Text(shared ? "Alle i gruppa kan se denne målingen." : "Bare du kan se denne målingen.")
                    if metric.isTest { Text("Bare delte formtester kan gi poeng.") }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(chooseType ? "Ny måling" : metric.label)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy {
                        ProgressView()
                    } else {
                        Button("Lagre") { save() }.disabled(value.isEmpty)
                    }
                }
            }
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .healthError($error)
        }
    }

    private func save() {
        guard let number = metric.parse(value) else {
            error = metric.guidance
            return
        }
        busy = true
        let before = store.score(store.uid).bonus
        let path = shared ? "measures/\(store.uid)/items" : "data/users/\(store.uid)"
        let data: Fields = [
            "m": .string(metric.rawValue), "day": .string(Day.key(date)),
            "v": .number(number), "created": .number(Date.millis),
        ]
        Task {
            defer { busy = false }
            do {
                try await store.put("\(path)/\(UUID().uuidString.lowercased())", data)
                dismiss()
                let bonus = shared && metric.isTest && store.score(store.uid).bonus > before
                store.toast(
                    bonus
                        ? "Ny rekord! Ett poeng til raketten."
                        : shared ? "Målingen er delt." : "Målingen er lagret privat.")
            } catch { self.error = error.localizedDescription }
        }
    }
}
