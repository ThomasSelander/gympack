import SwiftUI

struct MealsView: View {
    @Environment(AppStore.self) private var store
    @State private var sharing = false
    @State private var selected: String?

    private var meals: [Doc] {
        store.records("meals").filter { Day.valid($0.day) && !$0["photo"].string.isEmpty }
            .sorted { $0.day == $1.day ? $0["created"].double > $1["created"].double : $0.day > $1.day }
    }

    var body: some View {
        let all = meals
        let feed = selected.map { day in all.filter { $0.day == day } } ?? all
        let comments = Dictionary(grouping: store.records("comments")) { $0["meal"].string }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                Button("Del middag", systemImage: "camera.fill") { sharing = true }
                    .buttonStyle(PrimaryButtonStyle())
                if all.isEmpty {
                    ContentUnavailableView(
                        "Hva står på menyen i dag?", systemImage: "fork.knife",
                        description: Text("Bli den første i gjengen som deler middagen sin."))
                } else {
                    MealWeek(meals: all)
                    MealGallery(meals: all, selected: $selected)
                }
                ForEach(feed, id: \.path) { meal in
                    MealPost(meal: meal, comments: (comments[meal.id] ?? []).sorted { $0["t"].double < $1["t"].double })
                    Divider()
                }
            }
            .padding(.horizontal, GP.gutter).padding(.vertical, 16)
        }
        .background(GP.background)
        .navigationTitle("Middag")
        .sheet(isPresented: $sharing, onDismiss: { selected = nil }) { MealEditor() }
        .refreshable { await store.refresh() }
    }
}

private struct MealGallery: View {
    let meals: [Doc]
    @Binding var selected: String?
    @Environment(AppStore.self) private var store

    var body: some View {
        let monday = Day.monday(selected ?? Day.key())
        let sunday = Day.plus(monday, 6)
        let images = meals.filter { $0.day >= monday && $0.day <= sunday }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button("Forrige uke", systemImage: "chevron.left") { move(from: monday, by: -7) }
                    .disabled((meals.last?.day ?? monday) >= monday)
                Spacer()
                Text(Day.label(monday) + " – " + Day.label(sunday)).font(.subheadline.bold())
                Spacer()
                Button("Neste uke", systemImage: "chevron.right") { move(from: monday, by: 7) }
                    .disabled(monday >= Day.monday(Day.key()))
            }
            .labelStyle(.iconOnly)
            .buttonStyle(GalleryArrow())
            if images.isEmpty {
                Text("Ingen bilder denne uka.").font(.footnote).foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        ForEach(images, id: \.path) { meal in
                            Button {
                                selected = selected == meal.day ? nil : meal.day
                            } label: {
                                VStack {
                                    RemotePhoto(id: meal["photo"].string)
                                        .frame(width: 82, height: 82)
                                        .clipShape(RoundedRectangle(cornerRadius: 14))
                                        .overlay {
                                            if selected == meal.day {
                                                RoundedRectangle(cornerRadius: 14).strokeBorder(GP.accent, lineWidth: 3)
                                            }
                                        }.allowsHitTesting(false)
                                    Text(Feed.date(meal.day)).font(.caption)
                                }.contentShape(Rectangle())
                            }
                            .accessibilityLabel("\(store.player(meal.uid)?.name ?? "Medlem"), \(Feed.date(meal.day))")
                            .accessibilityAddTraits(selected == meal.day ? .isSelected : [])
                        }
                    }
                }.scrollIndicators(.hidden)
            }
            if selected != nil {
                Button("Vis alle middager") { selected = nil }.font(.subheadline.bold()).frame(minHeight: 44)
            }
        }
    }

    private func move(from monday: String, by days: Int) {
        let week = Day.plus(monday, days)
        selected = meals.first { Day.monday($0.day) == week }?.day ?? week
    }
}

private struct GalleryArrow: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(width: 44, height: 44).contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

private struct MealWeek: View {
    @Environment(AppStore.self) private var store
    let meals: [Doc]
    @State private var expanded = false

    var body: some View {
        let today = Day.key()
        let monday = Day.monday(today)
        let days = (0..<7).map { Day.plus(monday, $0) }
        let eaten = Set(meals.filter { $0.day == today }.map(\.uid))
        DisclosureGroup(isExpanded: $expanded) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    Text("Denne uka").font(.caption)
                    ForEach(0..<7, id: \.self) { i in
                        Text(["M", "T", "O", "T", "F", "L", "S"][i]).font(.caption).frame(maxWidth: .infinity)
                    }
                }.foregroundStyle(.secondary)
                ForEach(store.players) { player in
                    let shared = Set(meals.filter { $0.uid == player.id }.map(\.day))
                    GridRow {
                        Text(player.name).font(.footnote.weight(.medium))
                        ForEach(days, id: \.self) { day in
                            Circle().fill(shared.contains(day) ? player.color : Color.secondary.opacity(0.12))
                                .frame(width: 12, height: 12).frame(maxWidth: .infinity)
                                .accessibilityLabel("\(Feed.date(day)), \(shared.contains(day) ? "delt" : "ikke delt")")
                        }
                    }
                }
            }.padding(.top, 14)
        } label: {
            Label("\(eaten.count) av \(store.players.count) har delt i dag", systemImage: "calendar")
                .font(.subheadline.weight(.medium))
        }.padding(.vertical, 6)
    }
}

struct MealPost: View {
    @Environment(AppStore.self) private var store
    let meal: Doc
    let comments: [Doc]
    @State private var showingComments = false
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var deleting = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                FeedHeader(player: store.player(meal.uid), subtitle: Feed.date(meal.day))
                Spacer()
                if meal.uid == store.uid {
                    Menu {
                        Button("Endre overskrift", systemImage: "pencil") { editing = true }
                        Button("Slett middag", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Valg for middag")
                }
            }
            if !meal["title"].string.isEmpty { Text(meal["title"].string).font(.title3.bold()) }
            RemotePhoto(id: meal["photo"].string)
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 18))
            Reactions(item: meal, count: comments.count) { showingComments = true }
            ForEach(comments.suffix(3), id: \.path) { comment in
                Button {
                    showingComments = true
                } label: {
                    (Text(store.player(comment.uid)?.name ?? "").bold() + Text("  " + comment["text"].string))
                        .font(.subheadline).multilineTextAlignment(.leading).lineLimit(3)
                }.buttonStyle(.plain)
            }
        }
        .disabled(deleting)
        .sheet(isPresented: $showingComments) { MealComments(meal: meal) }
        .sheet(isPresented: $editing) { MealEditor(meal: meal) }
        .confirmationDialog("Slette middagen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Slett middag", role: .destructive) { Task { await remove() } }
        }
        .feedError($error)
    }

    private func remove() async {
        guard !deleting else { return }
        deleting = true
        defer { deleting = false }
        do {
            try await store.delete(meal.path)
            store.toast("Middagen er slettet")
            await store.deletePhoto(meal["photo"].string)
        } catch { self.error = error.localizedDescription }
    }
}

struct MealEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    private let meal: Doc?
    @State private var title: String
    @State private var yesterday = false
    @State private var data: Data?
    @State private var photoID = ""
    @State private var processing = false
    @State private var saving = false
    @State private var error: String?
    @State private var newID = UUID().uuidString.lowercased()

    init(meal: Doc? = nil) {
        self.meal = meal
        _title = State(initialValue: meal?["title"].string ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                if meal == nil {
                    Section { PhotoAttachment(data: $data, existingID: $photoID, loading: $processing, error: $error) }
                    Picker("Når spiste du?", selection: $yesterday) {
                        Text("I dag").tag(false)
                        Text("I går").tag(true)
                    }.pickerStyle(.segmented)
                }
                Section("Overskrift") {
                    TextField("Hva ble det til middag?", text: $title)
                        .onChange(of: title) { _, value in title = String(value.prefix(40)) }
                }
                Button(saving ? "Lagrer …" : meal == nil ? "Del med gruppa" : "Lagre") { Task { await save() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(meal == nil && data == nil && photoID.isEmpty)
                    .listRowBackground(Color.clear)
            }
            .disabled(saving || processing)
            .formStyle(.grouped)
            .navigationTitle(meal == nil ? "Del middag" : "Endre overskrift")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() }.disabled(saving) }
            }
            .feedError($error)
        }
        .interactiveDismissDisabled(saving)
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            var fields = meal?.data ?? [:]
            if meal == nil {
                if let data {
                    photoID = try await store.upload(data)
                    self.data = nil
                }
                guard !photoID.isEmpty else { return }
                fields["photo"] = .string(photoID)
                fields["created"] = .number(Date.millis)
                fields["day"] = .string(yesterday ? Day.plus(Day.key(), -1) : Day.key())
            }
            fields["title"] = .string(String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)))
            try await store.put(meal?.path ?? "meals/\(store.uid)/items/\(newID)", fields)
            dismiss()
            store.toast(meal == nil ? "Middagen er delt" : "Overskriften er lagret")
        } catch { self.error = error.localizedDescription }
    }
}

struct MealComments: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let meal: Doc

    var body: some View {
        NavigationStack {
            Conversation(meal: meal)
                .navigationTitle("Kommentarer")
                .toolbar { Button("Ferdig") { dismiss() } }
        }
    }
}
