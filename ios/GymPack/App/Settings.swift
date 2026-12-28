import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var error: String?
    @State private var signOut = false
    @State private var health = false
    @State private var updating = false
    var body: some View {
        Form {
            Section {
                NavigationLink {
                    ProfileForm(first: false)
                } label: {
                    HStack {
                        Avatar(player: store.me, size: 48)
                        VStack(alignment: .leading) {
                            Text(store.me?.name ?? "Profil").font(.headline)
                            Text("Navn, profilbilde og rakettfarge").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 4)
                }
                Button {
                    health = true
                } label: {
                    Label("Helse og Garmin", systemImage: "heart.text.square")
                }
            }
            Section {
                NavigationLink {
                    SeasonForm(season: store.season)
                } label: {
                    Label("Sesong og regler", systemImage: "flag")
                }
                if !store.code.isEmpty {
                    NavigationLink {
                        Invitations()
                    } label: {
                        Label("Inviter og administrer", systemImage: "person.2")
                    }
                }
            } header: {
                Text("Gruppa")
            }
            Section {
                Toggle(
                    "Påminnelse kl. 20",
                    isOn: Binding(
                        get: { store.reminders },
                        set: { enabled in
                            updating = true
                            Task {
                                defer { updating = false }
                                do { try await store.enableReminders(enabled) } catch {
                                    self.error = error.localizedDescription
                                }
                            }
                        })
                ).disabled(updating)
            } footer: {
                Text(
                    "Norsk tid. Planlegges lokalt for 30 dager om gangen. Åpne appen etter logging på en annen enhet for å oppdatere varslene."
                )
            }
            Section {
                NavigationLink("Personvern") { PrivacyView() }
                Button("Logg ut") { signOut = true }
                NavigationLink("Slett konto") { DeleteAccount() }
            }
        }
        .formStyle(.grouped).navigationTitle("Innstillinger")
        .sheet(isPresented: $health) { HealthSettings() }
        .confirmationDialog("Logg ut av GymPack?", isPresented: $signOut, titleVisibility: .visible) {
            Button("Logg ut", role: .destructive) { Task { await store.logout() } }
        }
        .feedError($error)
    }
}

struct Invitations: View {
    @Environment(AppStore.self) private var store
    @State private var toRemove: Doc?
    @State private var rotate = false
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                Text(store.code).font(.title2.monospaced().bold()).textSelection(.enabled).privacySensitive()
                ShareLink(
                    item:
                        "Bli med i GymPack! Gruppekode \(store.code)\nhttps://thomasselander.github.io/gympack/#bli-\(store.code)"
                ) {
                    Label("Del invitasjon", systemImage: "square.and.arrow.up")
                }
                Button("Bytt gruppekode") { rotate = true }
            } footer: {
                Text("Alle med koden kan bli med og se innholdet som er delt i gruppa.")
            }
            Section("Medlemmer") {
                ForEach(store.players) { p in
                    HStack {
                        Avatar(player: p)
                        Text(p.name)
                        Spacer()
                        if p.uid != store.uid {
                            Button("Fjern", role: .destructive) { toRemove = p }.buttonStyle(.borderless)
                        } else {
                            Text("Eier").foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .disabled(busy || store.code.isEmpty)
        .formStyle(.grouped).navigationTitle("Gruppa")
        .alert("Bytte gruppekode?", isPresented: $rotate) {
            Button("Bytt kode", role: .destructive) { change(nil) }
            Button("Avbryt", role: .cancel) {}
        } message: {
            Text("Tidligere invitasjoner slutter å virke.")
        }
        .alert(
            "Fjerne \(toRemove?.name ?? "")?",
            isPresented: Binding(get: { toRemove != nil }, set: { if !$0 { toRemove = nil } }), presenting: toRemove
        ) { player in
            Button("Fjern", role: .destructive) { change(player) }
            Button("Avbryt", role: .cancel) {}
        } message: { _ in
            Text(
                "Medlemmet mister tilgang og helsedataene slettes. Annen historikk kan bli liggende. Gruppekoden byttes."
            )
        }
        .feedError($error)
    }

    private func change(_ player: Doc?) {
        busy = true
        Task {
            defer { busy = false }
            do {
                if let player {
                    guard try await store.rpc("remove_member", ["uid": .string(player.uid)]).bool else {
                        throw APIError.forbidden
                    }
                    store.code = ""
                    await store.refresh()
                } else {
                    let new = try await store.rpc("invite_code", ["fresh": true]).string
                    guard !new.isEmpty else { throw APIError.forbidden }
                    store.code = new
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct SeasonForm: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var season: Season
    @State private var confirm = false
    @State private var busy = false
    @State private var error: String?
    private func date(_ path: WritableKeyPath<Season, String>) -> Binding<Date> {
        Binding(get: { Day.date(season[keyPath: path]) }, set: { season[keyPath: path] = Day.key($0) })
    }
    var body: some View {
        Form {
            Section("Sesong") {
                DatePicker("Start", selection: date(\.start), displayedComponents: .date)
                DatePicker("Slutt", selection: date(\.end), displayedComponents: .date)
                Stepper("Mål · \(season.goal) poeng", value: $season.goal, in: 10...500)
            }
            Section("Poeng") {
                Stepper("Minst \(season.minMin) min", value: $season.minMin, in: 0...180)
                Stepper("Maks \(season.maxDay) per dag", value: $season.maxDay, in: 1...5)
                Stepper("Maks \(season.maxWeek) per uke", value: $season.maxWeek, in: 1...14)
                Stepper("Bonus ved \(season.need) økter", value: $season.need, in: 1...14)
            }
            Section {
                if season.end <= season.start {
                    Text("Sluttdatoen må komme etter starten.").foregroundStyle(.red)
                } else if season.need > season.maxWeek {
                    Text("Bonusen kan ikke kreve flere økter enn ukegrensen.").foregroundStyle(.red)
                }
                Button("Oppdater sesong") { confirm = true }
                    .disabled(
                        season == store.season || season.end <= season.start || season.need > season.maxWeek || busy)
            } footer: {
                Text("Reglene gjelder hele gruppa. Også poeng fra tidligere økter beregnes på nytt.")
            }
        }
        .formStyle(.grouped).navigationTitle("Sesong og regler")
        .alert("Endre reglene for alle?", isPresented: $confirm) {
            Button("Avbryt", role: .cancel) {}
            Button("Oppdater") { save() }
        }.feedError($error)
    }

    private func save() {
        busy = true
        Task {
            defer { busy = false }
            do {
                let existing = store.docs.first { $0.path == "config/season" }?.data ?? [:]
                try await store.put("config/season", existing.merging(season.data) { _, new in new })
                let month = Day.key().prefix(7)
                do {
                    try await store.put(
                        "chat/\(store.uid)/\(month)/\(UUID().uuidString.lowercased())",
                        ["sys": true, "text": "endret reglene for sesongen.", "t": .number(Date.millis)])
                } catch { store.toast("Reglene er lagret, men chatten ble ikke oppdatert.") }
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct DeleteAccount: View {
    @Environment(AppStore.self) private var store
    @State private var password = ""
    @State private var confirm = false
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        Form {
            Section {
                Text(
                    "Kontoen, profilen, helsedataene, bildene og innleggene dine slettes permanent. Kopier andre har lagret kan fortsatt finnes."
                )
                if !store.code.isEmpty { Text("Eierskapet overføres til det neste medlemmet hvis det finnes flere.") }
                SecureField("Bekreft passord", text: $password).textContentType(.password)
                Button("Slett kontoen min", role: .destructive) { confirm = true }.disabled(busy || password.isEmpty)
                if busy { ProgressView() }
            }
        }.formStyle(.grouped).navigationTitle("Slett konto")
            .alert("Slette kontoen for godt?", isPresented: $confirm) {
                Button("Avbryt", role: .cancel) {}
                Button("Slett permanent", role: .destructive) {
                    busy = true
                    Task {
                        defer {
                            busy = false
                            password = ""
                        }
                        do {
                            guard !store.preview else { throw APIError.offline }
                            try await store.api.deleteAccount(password: password)
                            await store.logout()
                        } catch { self.error = error.localizedDescription }
                    }
                }
            }.feedError($error)
    }
}

struct PrivacyView: View {
    var body: some View {
        List {
            Section("Gruppa") {
                Text(
                    "Navn, økter, meldinger, kommentarer, bilder og delte målinger er synlige for andre medlemmer. Alle kan endre konkurransereglene. Gruppeeieren kan fjerne medlemmer."
                )
            }
            Section("Helse") {
                Text(
                    "Private målinger er bare for deg. Du velger selv om du vil dele skritt og søvn. Økter du importerer fra Garmin deles med gruppa. Du kan fjerne helsedata under Helse og Garmin."
                )
            }
            Section("På telefonen") {
                Text(
                    "Påloggingen lagres i nøkkelringen. For frakoblet lesing lagres egen profil, egne økter og sesongregler kryptert i opptil sju dager. Logg ut for å fjerne kopien."
                )
            }
            Section("Lagring og sletting") {
                Text(
                    "GymPack bruker Supabase til pålogging, lagring og synkronisering. Du kan slette egne oppføringer enkeltvis eller velge Slett konto i innstillingene."
                )
            }
        }.navigationTitle("Personvern")
    }
}
