import PhotosUI
import SwiftUI

enum Invitation {
    static func parse(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let range = value.range(of: "#bli-") { value = String(value[range.upperBound...]) }
        guard value.range(of: "^[a-z0-9]{6,20}$", options: .regularExpression) != nil else { return nil }
        return value
    }
}

struct LoginView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var size
    @State private var signup = false
    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var busy = false
    @State private var error = ""
    var joining: Bool { store.phase == .join }
    var title: String { joining ? "Bli med i gruppa" : signup ? "Lag bruker" : "Logg inn" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ZStack(alignment: .bottomLeading) {
                    NightSky()
                    if !size.isAccessibilitySize {
                        Rocket(color: Color(rgb: 0xFF7046)).frame(height: 96).rotationEffect(.degrees(25))
                            .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 53).padding(
                                .bottom, 44)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("GymPack").font(.system(.largeTitle, design: .rounded, weight: .heavy)).minimumScaleFactor(
                            0.7
                        ).lineLimit(1)
                        Text("Til månen sammen").font(.subheadline.bold())
                    }.foregroundStyle(.white).padding(20).background(
                        size.isAccessibilitySize ? Color.black.opacity(0.45) : .clear)
                }.frame(minHeight: 196).clipShape(RoundedRectangle(cornerRadius: 28))
                Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 16) {
                    if !joining {
                        entry("E-post") {
                            TextField("E-post", text: $email, prompt: Text(verbatim: "navn@eksempel.no"))
                                .textContentType(.username)
                                #if os(iOS)
                                    .textInputAutocapitalization(.never).keyboardType(.emailAddress)
                                #endif
                                .autocorrectionDisabled()
                        }
                        entry("Passord") {
                            SecureField(signup ? "Minst 8 tegn" : "Passord", text: $password)
                                .textContentType(signup ? .newPassword : .password)
                        }
                    }
                    if joining || signup {
                        entry("Gruppekode") {
                            TextField("Lim inn kode eller invitasjonslenke", text: $code)
                                .autocorrectionDisabled()
                                #if os(iOS)
                                    .textInputAutocapitalization(.never)
                                #endif
                        }
                    }
                    if !error.isEmpty { Text(error).font(.callout).foregroundStyle(.red) }
                }
                Button {
                    submit()
                } label: {
                    if busy { ProgressView() } else { Label(title, systemImage: "arrow.right") }
                }
                .buttonStyle(PrimaryButtonStyle()).disabled(busy)
                if joining {
                    AccountActions()
                } else {
                    Button(signup ? "Jeg har allerede en bruker" : "Har du en invitasjon? Lag bruker") {
                        signup.toggle()
                        error = ""
                        password = ""
                    }.font(.callout.bold()).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .disabled(busy).padding(22).frame(maxWidth: 500)
        }
        .background(GP.background).scrollDismissesKeyboard(.interactively)
        .onChange(of: store.invite, initial: true) { _, new in
            if !new.isEmpty {
                signup = true
                code = new
            }
        }
    }

    private func entry<Content: View>(_ label: String, @ViewBuilder _ field: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.bold())
            field().textFieldStyle(.plain).padding(15).background(GP.surface, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityLabel(label)
        }
    }

    private func submit() {
        error = ""
        guard joining || (email.contains("@") && password.utf16.count >= 8) else {
            error = "Skriv en gyldig e-post og et passord med minst 8 tegn."
            return
        }
        let invite = Invitation.parse(code)
        guard !(joining || signup) || invite != nil else {
            error = "Sjekk koden du fikk i invitasjonen."
            return
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                if joining {
                    try await store.join(invite ?? "")
                } else {
                    try await store.authenticate(email: email, password: password, code: signup ? invite : nil)
                }
                password = ""
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct AccountActions: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(spacing: 0) {
            Button("Logg ut") { Task { await store.logout() } }.frame(minHeight: 44)
            NavigationLink("Slett konto") { DeleteAccount() }.font(.footnote).frame(minHeight: 44)
        }.frame(maxWidth: .infinity)
    }
}

struct ProfileForm: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let first: Bool
    @State private var name = ""
    @State private var color = "rod"
    @State private var selection: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var removePhoto = false
    @State private var error = ""
    @State private var busy = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Rocket(color: GP.colors.first { $0.0 == color }?.2 ?? .red)
                    .frame(height: 145).frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(NightSky()).clipShape(RoundedRectangle(cornerRadius: 24))
                if !first { photoEditor }
                Text("Hva skal gruppa kalle deg?").font(.headline)
                TextField("Navn", text: $name).textFieldStyle(.plain)
                    .padding().background(GP.surface, in: RoundedRectangle(cornerRadius: 14))
                    .onChange(of: name) { _, n in name = String(n.prefix(14)) }
                Text("Velg rakettfarge").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 48))], spacing: 12) {
                    ForEach(GP.colors, id: \.0) { key, label, tint in
                        Button {
                            color = key
                        } label: {
                            Circle().fill(tint).frame(width: 44, height: 44)
                                .overlay {
                                    if color == key {
                                        Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                                            .foregroundStyle(.black, .white).font(.title2)
                                    }
                                }
                        }.buttonStyle(.plain).accessibilityLabel(label)
                            .accessibilityAddTraits(color == key ? .isSelected : [])
                    }
                }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
                Button(first ? "Start reisen" : "Lagre profil") { save() }
                    .buttonStyle(PrimaryButtonStyle()).disabled(
                        busy || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if first { AccountActions() }
            }.padding(20).frame(maxWidth: 500)
        }
        .disabled(busy)
        .background(GP.background).navigationTitle(first ? "Din rakett" : "Profil")
        .onAppear {
            name = store.me?.name ?? ""
            let used = Set(store.players.map { $0["color"].string })
            color = store.me?["color"].string ?? GP.colors.first { !used.contains($0.0) }?.0 ?? "rod"
        }
    }

    private var photoEditor: some View {
        HStack(spacing: 16) {
            if let photoData, let image = Photo.thumbnail(photoData) {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
                    .frame(width: 72, height: 72).clipShape(Circle()).accessibilityLabel("Nytt profilbilde")
            } else if removePhoto {
                Image(systemName: "person.circle").font(.largeTitle).frame(width: 72, height: 72)
            } else {
                Avatar(player: store.me, size: 72)
            }
            VStack(alignment: .leading, spacing: 4) {
                PhotosPicker(selection: $selection, matching: .images) {
                    Label("Velg profilbilde", systemImage: "photo")
                }.frame(minHeight: 44)
                if photoData != nil || (!removePhoto && store.me?.profilePhotoID != nil) {
                    Button("Fjern bilde", role: .destructive) {
                        photoData = nil
                        removePhoto = true
                    }.frame(minHeight: 44)
                }
                Text("Valgfritt. Bildet vises for gruppa.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .onChange(of: selection) { _, item in
            guard let item else { return }
            busy = true
            Task {
                defer { busy = false; selection = nil }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self)
                    else { throw APIError.message("Kunne ikke lese bildet.") }
                    photoData = try await Photo.jpeg(data, maxSize: 360)
                    removePhoto = false
                    error = ""
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    private func save() {
        guard !busy else { return }
        busy = true
        let owner = store.uid
        let oldPhoto = store.me?.profilePhotoID
        var data = store.me?.data ?? ["joined": .number(Date.millis)]
        data["name"] = .string(name.trimmingCharacters(in: .whitespacesAndNewlines))
        data["color"] = .string(color)
        Task {
            defer { busy = false }
            var uploaded: String?
            do {
                if let photoData {
                    let id = try await store.upload(photoData, profile: true)
                    uploaded = id
                    data["profilePhoto"] = .string(id)
                } else if removePhoto {
                    data.removeValue(forKey: "profilePhoto")
                }
                guard owner == store.uid else { throw CancellationError() }
                try await store.put("players/" + owner, data)
                if !first { dismiss() }
                if let oldPhoto, uploaded != nil || removePhoto { await store.deletePhoto(oldPhoto) }
            } catch {
                if let uploaded { await store.deletePhoto(uploaded) }
                self.error = error.localizedDescription
            }
        }
    }
}
