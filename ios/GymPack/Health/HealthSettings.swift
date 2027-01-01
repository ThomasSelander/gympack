import SwiftUI

#if os(iOS)
    import UIKit
    import UniformTypeIdentifiers
#endif

struct HealthSettings: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            HealthSettingsView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Ferdig") { dismiss() } }
                }
        }
    }
}

extension View {
    func healthError(_ error: Binding<String>) -> some View {
        alert(
            "Noe gikk galt",
            isPresented: Binding(
                get: { !error.wrappedValue.isEmpty },
                set: { if !$0 { error.wrappedValue = "" } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error.wrappedValue)
        }
    }
}

private enum HealthRemoval: String, Identifiable {
    case apple, garmin, alt, replace, insights
    var id: Self { self }
    var title: String {
        switch self {
        case .apple: "Koble fra Snarveier"
        case .garmin: "Koble fra Garmin"
        case .alt: "Slett helsetall"
        case .insights: "Slå av og slett private Garmin-tall"
        case .replace: "Erstatt nøkkel"
        }
    }
    var message: String {
        switch self {
        case .apple: "Tidligere registreringer beholdes."
        case .garmin, .insights: "Private Garmin-tall slettes. Søvn, skritt og økter beholdes."
        case .alt: "Begge tilkoblingene fjernes. Søvn, skritt og private Garmin-tall slettes permanent. Økter beholdes."
        case .replace: "Den gamle nøkkelen slutter å virke. Du må oppdatere snarveien din."
        }
    }
}

private enum HealthActionError: LocalizedError {
    case failed
    var errorDescription: String? { "Endringen ble ikke lagret. Prøv igjen." }
}

struct HealthSettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var busy = false
    @State private var failed = ""
    @State private var success = ""
    @State private var removal: HealthRemoval?
    @State private var token = ""
    @State private var garminKey = ""
    @State private var manual = false
    @State private var guide = false

    private var status: Fields { store.healthStatus }
    private var enabled: Bool { status["on"]?.bool == true }
    private var shared: Bool { status["share"]?.bool == true }
    private var garmin: Bool { status["garmin"]?.bool == true }
    private var apple: Bool { status["apple"]?.bool == true }
    private var auto: Bool { status["auto"]?.bool == true }

    var body: some View {
        Form {
            if status.isEmpty {
                Section {
                    Text("Kunne ikke hente helseinnstillingene.")
                    Button("Prøv igjen") { Task { await store.refresh() } }
                }
            } else {
                Section {
                    Toggle("Del søvn og skritt med gruppa", isOn: Binding(get: { shared }, set: { changeSharing($0) }))
                    Button {
                        manual = true
                    } label: {
                        Label("Registrer selv", systemImage: "plus.circle")
                    }
                } footer: {
                    Text(
                        shared
                            ? "Alle i gruppa kan se søvn og skritt. Du kan slå av deling når som helst."
                            : "Bare du kan se søvn og skritt. Tallene gir ikke poeng.")
                }
                garminSection
                appleSection
                if enabled {
                    Section {
                        Button("Slett helsetall", role: .destructive) { removal = .alt }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .disabled(busy)
        .interactiveDismissDisabled(busy)
        .overlay {
            if busy {
                ProgressView("Oppdaterer …").padding(20).background(
                    .regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !success.isEmpty {
                Label(success, systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.medium)).foregroundStyle(GP.accent)
                    .frame(maxWidth: .infinity).padding().background(.regularMaterial)
                    .task(id: success) {
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled { success = "" }
                    }
            }
        }
        .navigationTitle("Søvn og skritt")
        .sheet(isPresented: $manual) { ManualHealth() }
        .healthError($failed)
        .confirmationDialog(
            "Bekreft endringen", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
            presenting: removal
        ) { option in
            Button(option.title, role: .destructive) {
                if option == .replace { generateKey() }
                else if option == .insights { changeInsights(false) }
                else { disconnect(option) }
            }
        } message: { option in
            Text(option.message)
        }
        .privacySensitive()
        .onDisappear {
            garminKey = ""
            token = ""
        }
    }

    private var garminSection: some View {
        Section {
            if garmin {
                statusLabel("garmin_at", fallback: "Koblet til")
                if let issue = status["garmin_err"]?.string, !issue.isEmpty {
                    Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(.callout)
                }
                Toggle("Del Garmin-økter automatisk", isOn: Binding(get: { auto }, set: { changeAuto($0) }))
                Text(
                    "Importerte økter blir synlige for hele gruppa og kan gi poeng. Første import kan hente inntil 14 dager."
                )
                .font(.footnote).foregroundStyle(.secondary)
                if status["insights"] != nil {
                    Toggle("Hent private Garmin-tall", isOn: Binding(
                        get: { status["insights"]?.bool == true },
                        set: { if $0 { changeInsights(true) } else { removal = .insights } }
                    ))
                    Text("Bare du ser hvilepuls, HRV, Body Battery, stress og VO₂-maks under Utvikling. På importerte økter ser du også puls, soner og kalorier. Disse ekstra tallene slettes når du slår av valget eller kobler fra.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button {
                    run { try await sync() }
                } label: {
                    Label("Hent nå", systemImage: "arrow.triangle.2.circlepath")
                }
                Button("Koble fra Garmin", role: .destructive) { removal = .garmin }
            }
            if !garmin || status["garmin_err"]?.string.isEmpty == false {
                Link(
                    "Opprett nøkkel i Garmin Connect",
                    destination: URL(string: "https://connect.garmin.com/app/settings/personalApiToken")!)
                Text("Velg «Create Key» og kopier nøkkelen med en gang. Den vises bare én gang. Hold den hemmelig.")
                    .font(.footnote).foregroundStyle(.secondary)
                SecureField("Nøkkel fra Garmin", text: $garminKey).autocorrectionDisabled()
                    #if os(iOS)
                        .textInputAutocapitalization(.never)
                    #endif
                if auto { Text("Automatisk deling av Garmin-økter er aktivert.").font(.footnote) }
                Button("Koble til Garmin", action: connect).disabled(garminKey.isEmpty)
            }
        } header: {
            Label("Garmin", systemImage: "applewatch")
        } footer: {
            Text("GymPack henter søvn og skritt fra Garmin flere ganger om dagen.")
        }
    }

    private var appleSection: some View {
        Section {
            if garmin {
                Text("Bruk én kilde om gangen. Tall fra Snarveier kan erstatte Garmin-tall for samme dag.").font(
                    .callout)
            }
            if apple {
                statusLabel("apple_at", fallback: "Venter på første melding fra Snarveier.")
                Link("Kjør GymPack-snarveien", destination: URL(string: "shortcuts://run-shortcut?name=GymPack")!)
            }
            if token.isEmpty {
                Button(apple ? "Lag ny nøkkel" : "Lag nøkkel til Snarveier") {
                    if apple { removal = .replace } else { generateKey() }
                }
            } else {
                Button {
                    copy(GymAPI.healthURL)
                } label: {
                    Label("Kopier adresse", systemImage: "link")
                }
                Button {
                    copy(token)
                } label: {
                    Label("Kopier personlig nøkkel", systemImage: "key")
                }
                Text("Kopier nøkkelen før du lukker arket. Den fjernes fra utklippstavlen etter fem minutter.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            DisclosureGroup("Slik lager du snarveien", isExpanded: $guide) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("1. Lag en snarvei med navnet GymPack i Snarveier.")
                    Text(
                        "2. Finn helsedata for dagens skritt. Grupper per dag og bruk «Beregn statistikk» for å summere."
                    )
                    Text(
                        "3. Finn søvndata fra de siste 28 timene. Utelat «I sengen» og «Våken». Hent varighet og summer."
                    )
                    Text(
                        "4. Legg til «Hent innhold fra URL». Lim inn adressen, velg POST og bruk JSON med tre tekstfelt."
                    )
                    Text("**nokkel** – personlig nøkkel\n**skritt** – første sum\n**sovn** – andre sum")
                    Text(
                        "5. Velg «Vis resultat», kjør snarveien og gi den tilgang til Helse. Du kan også velge en daglig automatisering."
                    )
                }.font(.callout).padding(.vertical, 8)
            }
            if apple {
                Button("Koble fra Snarveier", role: .destructive) { removal = .apple }
            }
        } header: {
            Label("Apple Helse via Snarveier", systemImage: "heart")
        } footer: {
            Text("Ikke del snarveien med andre. Den inneholder din personlige nøkkel.")
        }
    }

    private func statusLabel(_ field: String, fallback: String) -> some View {
        let time = status[field].flatMap { HealthText.timestamp($0.string) }
        return Label(time.map { "Sist hentet \($0)" } ?? fallback, systemImage: "checkmark.circle.fill")
            .font(.subheadline).foregroundStyle(GP.accent)
    }

    private func run(_ action: @escaping @MainActor () async throws -> String) {
        guard !busy else { return }
        busy = true
        success = ""
        Task {
            do {
                success = try await action()
            } catch { failed = error.localizedDescription }
            await store.refresh()
            busy = false
        }
    }

    private func changeSharing(_ on: Bool) {
        run {
            guard try await store.rpc("health_share", ["show": .bool(on)]).bool else { throw HealthActionError.failed }
            return on ? "Søvn og skritt deles med gruppa." : "Bare du ser søvn og skritt."
        }
    }

    private func connect() {
        let key = garminKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (16...4000).contains(key.count), !key.contains(where: \.isWhitespace) else {
            failed = "Lim inn hele Garmin-nøkkelen."
            return
        }
        run {
            let data = try await store.health(["op": .string("connect"), "key": .string(key)]).object
            guard data["ok"]?.bool == true else { throw HealthActionError.failed }
            garminKey = ""
            return "Garmin er koblet til."
        }
    }

    private func changeInsights(_ on: Bool) {
        run {
            guard try await store.rpc("health_insights", ["show": .bool(on)]).bool else { throw HealthActionError.failed }
            if on { return try await sync() }
            return "De ekstra Garmin-tallene er slettet."
        }
    }

    private func changeAuto(_ on: Bool) {
        run {
            guard try await store.rpc("health_auto", ["show": .bool(on)]).bool else { throw HealthActionError.failed }
            if on { return try await sync() }
            return "Automatisk import er slått av."
        }
    }

    private func sync() async throws -> String {
        let data = try await store.health(["op": .string("sync")]).object
        guard data["ok"]?.bool == true else { throw HealthActionError.failed }
        if data["ran"]?.bool == false { return "Nettopp oppdatert. Vent et minutt." }
        let count = data["okter"]?.int ?? 0
        return count == 1 ? "Hentet én ny økt." : count == 0 ? "Garmin er oppdatert." : "Hentet \(count) nye økter."
    }

    private func generateKey() {
        run {
            let result = try await store.rpc("health_apple_key").string
            guard !result.isEmpty else { throw HealthActionError.failed }
            token = result
            guide = true
            return "Nøkkelen er klar."
        }
    }

    private func disconnect(_ option: HealthRemoval) {
        run {
            guard try await store.rpc("health_off", ["kind": .string(option.rawValue)]).bool else {
                throw HealthActionError.failed
            }
            if option != .garmin { token = "" }
            return option == .alt ? "Helsetallene er slettet." : "Tilkoblingen er fjernet."
        }
    }

    private func copy(_ value: String) {
        #if os(iOS)
            UIPasteboard.general.setItems(
                [[UTType.plainText.identifier: value]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
            success = "Kopiert."
        #endif
    }
}

struct ManualHealth: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var steps = ""
    @State private var hours = ""
    @State private var minutes = ""
    @State private var error = ""
    @State private var busy = false

    var body: some View {
        let oslo = HealthText.oslo
        let lower = oslo.date(byAdding: .day, value: -40, to: oslo.startOfDay(for: Date()))!
        NavigationStack {
            Form {
                Section {
                    DatePicker("Dag", selection: $date, in: lower...Date(), displayedComponents: .date)
                        .environment(\.timeZone, oslo.timeZone)
                    TextField("Skritt", text: $steps)
                } footer: {
                    Text("Bruk norsk tid. La feltet stå tomt for å beholde dagens skritt.")
                }
                Section {
                    TextField("Timer", text: $hours)
                    TextField("Minutter", text: $minutes)
                } header: {
                    Text("Søvn")
                }
                Section {
                    if store.healthStatus["share"]?.bool == true {
                        Label("Gruppa ser tallene.", systemImage: "person.2")
                    } else {
                        Label("Bare du ser tallene.", systemImage: "lock")
                    }
                }
            }
            #if os(iOS)
                .keyboardType(.numberPad)
            #endif
            .formStyle(.grouped)
            .navigationTitle("Registrer selv")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy {
                        ProgressView()
                    } else {
                        Button("Lagre", action: save).disabled(steps.isEmpty && hours.isEmpty && minutes.isEmpty)
                    }
                }
            }
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .healthError($error)
        }
    }

    private func save() {
        let count = steps.filter { !$0.isWhitespace && $0 != "." }
        let n = Int(count)
        let h = Int(hours.isEmpty ? "0" : hours)
        let m = Int(minutes.isEmpty ? "0" : minutes)
        guard count.isEmpty || (0...150_000).contains(n ?? -1),
            let h, (0...24).contains(h), let m, (0...59).contains(m), h * 60 + m <= 1440,
            n != nil || h + m > 0
        else {
            error = "Skriv 0–150 000 skritt eller inntil 24 timer søvn. Bruk 0–59 minutter."
            return
        }
        let day = HealthText.serverDay(date)
        guard day >= Day.plus(HealthText.serverDay(), -40), day <= HealthText.serverDay() else {
            error = "Velg i dag eller en av de siste 40 dagene."
            return
        }
        let seconds = Double(h * 3600 + m * 60)
        let args: Fields = [
            "day": .string(day), "steps": n.map { .number(Double($0)) } ?? .null,
            "sleep": seconds > 0 ? .number(seconds) : .null,
        ]
        busy = true
        Task {
            defer { busy = false }
            do {
                if store.healthStatus["on"]?.bool != true {
                    guard try await store.rpc("health_share", ["show": .bool(false)]).bool else {
                        throw HealthActionError.failed
                    }
                }
                guard try await store.rpc("health_manual", args).bool else { throw HealthActionError.failed }
                await store.refresh()
                dismiss()
                store.toast("Tallene er lagret.")
            } catch { self.error = error.localizedDescription }
        }
    }
}
