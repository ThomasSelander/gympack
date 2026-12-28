import PhotosUI
import SwiftUI

struct ChatView: View {
    var body: some View {
        Conversation(meal: nil).navigationTitle("Chat")
    }
}

struct Conversation: View {
    @Environment(AppStore.self) private var store
    let meal: Doc?
    @State private var text = ""
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var preparing = false
    @State private var selectedMessage: String?
    @State private var replyPath: String?
    @State private var firstUnread: String?
    @State private var hideWorkouts = false
    @State private var sending = false
    @State private var error: String?
    @State private var deleting: Doc?
    @State private var detail: Doc?
    @State private var showLatest = false
    @State private var isNearBottom = true
    @FocusState private var focused: Bool

    private var timeline: [Doc] {
        guard let meal else {
            return hideWorkouts ? store.timeline.filter { $0.path.hasPrefix("chat/") } : store.timeline
        }
        return store.records("comments")
            .filter { $0["meal"].string == meal.id && !$0["text"].string.isEmpty }
            .sorted { $0.activityTime < $1.activityTime }
    }
    private var reply: Doc? {
        guard meal == nil, let id = store.replyID else { return nil }
        return store.workoutIndex[id]
    }

    var body: some View {
        let rows = timeline
        ScrollViewReader { proxy in
            history(rows)
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView(
                        meal == nil ? "Ingen meldinger ennå" : "Ingen kommentarer ennå",
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text(
                            meal == nil
                                ? "Skriv til gruppa. Nye økter vises også her." : "Bli den første som kommenterer."))
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            .task {
                // Vent til den første visningen er lagt ut før vi går til siste melding.
                await Task.yield()
                if !Task.isCancelled { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: rows.last?.path) { previous, last in
                if meal == nil && store.tab == .chat && isNearBottom { store.markRead() }
                if previous == nil || last == nil || isNearBottom || rows.last?.uid == store.uid {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: focused) { _, active in if active { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onChange(of: showLatest) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: store.replyID, initial: true) { _, value in
                if meal == nil, value != nil, store.tab == .chat { replyPath = nil; focused = true }
            }
            .onAppear { openChat(rows) }
            .onChange(of: isNearBottom) { _, visible in
                if visible && meal == nil && store.tab == .chat { store.markRead() }
            }
            .refreshable { await store.refresh() }
        }
        .toolbar {
            if meal == nil {
                Button(hideWorkouts ? "Vis økter" : "Skjul økter") {
                    hideWorkouts.toggle()
                    if !store.preview { UserDefaults.standard.set(hideWorkouts, forKey: "hideWorkouts." + store.uid) }
                    showLatest.toggle()
                }
            }
        }
        .background(GP.background)
        .feedError($error)
        .sheet(item: $detail) { WorkoutDetail(workout: $0) }
        .confirmationDialog(
            "Slette meldingen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { message in
            Button("Slett", role: .destructive) {
                Task {
                    do {
                        try await store.delete(message.path)
                        if meal == nil { await store.deletePhoto(message["photo"].string) }
                        if replyPath == message.path { replyPath = nil }
                    } catch { self.error = error.localizedDescription }
                }
            }
        }
    }

    private func history(_ rows: [Doc]) -> some View {
        let references = store.workoutIndex
        let messages = Dictionary(uniqueKeysWithValues: store.records("chat").map { ($0.path, $0) })
        return ScrollView {
                LazyVStack(spacing: 12) {
                    // Én stabil rad per hendelse gir riktig bunnposisjon også i lange samtaler.
                    ForEach(Array(rows.enumerated()), id: \.element.path) { i, doc in
                        let day = Day.key(doc.activityTime)
                        VStack(spacing: 12) {
                            if i == 0 || day != Day.key(rows[i - 1].activityTime) {
                                Text(Feed.date(day)).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                    .padding(.top, 8)
                            }
                            if doc.path == firstUnread {
                                Text("Nye meldinger").font(.footnote.bold()).foregroundStyle(GP.accent)
                            }
                            entry(doc, reference: references[doc["ref"].string], message: messages[doc["reply"].string])
                        }
                    }
                    Color.clear.frame(height: 2).id("bottom")
                        .onAppear { isNearBottom = true }
                        .onDisappear { isNearBottom = false }
                }
                .padding(.horizontal, GP.gutter).padding(.top, 10)
            }
    }

    private func openChat(_ rows: [Doc]) {
        guard meal == nil, store.tab == .chat else { return }
        if !store.preview { hideWorkouts = UserDefaults.standard.bool(forKey: "hideWorkouts." + store.uid) }
        firstUnread = nil
        for doc in rows {
            guard doc.path.hasPrefix("chat/"), doc.uid != store.uid else { continue }
            if doc["t"].double > store.readThrough {
                firstUnread = doc.path
                break
            }
        }
        store.markRead()
        if store.replyID != nil { focused = true }
    }

    private func quote(_ message: Doc) -> String {
        let author = store.player(message.uid)?.name ?? "Medlem"
        return author + " · " + String(message["text"].string.prefix(100))
    }

    private func answer(_ row: Doc) {
        store.replyID = nil
        replyPath = row.path
        selectedMessage = nil
        focused = true
    }

    @ViewBuilder private func entry(_ row: Doc, reference: Doc?, message: Doc?) -> some View {
        let name = store.player(row.uid)?.name ?? "Medlem"
        let mine = row.uid == store.uid
        let align: HorizontalAlignment = mine ? .trailing : .leading
        if row.path.hasPrefix("workouts/") {
            Button {
                detail = row
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: Sport.icon(row["sport"].string)).font(.title2).foregroundStyle(GP.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name + " · " + Feed.duration(row["sec"].int)).font(.caption).foregroundStyle(.secondary)
                        Text(row["title"].string).font(.subheadline.bold()).multilineTextAlignment(.leading)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }.padding(14).background(GP.surface, in: RoundedRectangle(cornerRadius: 16))
            }.buttonStyle(.plain)
        } else if row["sys"].bool {
            Text(name + " " + row["text"].string).font(.caption).foregroundStyle(.secondary)
        } else {
            VStack(alignment: align, spacing: 4) {
                HStack(spacing: 5) {
                    if !mine { Avatar(player: store.player(row.uid), size: 24) }
                    Text((mine ? "" : name + " · ") + Day.time(row.activityTime))
                        .font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    if let reference {
                        Button {
                            detail = reference
                        } label: {
                            Label(reference["title"].string, systemImage: "arrowshape.turn.up.left.fill")
                                .font(.footnote.bold()).multilineTextAlignment(.leading)
                        }.buttonStyle(.plain)
                        Divider().overlay(.secondary)
                    }
                    if meal == nil, !row["reply"].string.isEmpty {
                        Text(message.map(quote) ?? "Meldingen er ikke tilgjengelig")
                            .font(.footnote.bold()).lineLimit(2)
                        Divider().overlay(.secondary)
                    }
                    if meal == nil, row["photo"].string.hasPrefix(row.uid + "_") {
                        RemotePhoto(id: row["photo"].string)
                            .frame(maxWidth: 240).frame(height: 170)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    Text(linked(row["text"].string)).textSelection(.enabled)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(mine ? GP.accent : GP.surface, in: RoundedRectangle(cornerRadius: 18))
                .foregroundStyle(mine ? GP.onAccent : GP.ink)
                .tint(mine ? GP.onAccent : GP.accent)
                .onTapGesture {
                    if meal == nil { selectedMessage = selectedMessage == row.path ? nil : row.path }
                }
                .accessibilityHint(meal == nil ? "Trykk for å svare eller reagere" : "")
                .contextMenu {
                    if meal == nil {
                        Button("Svar", systemImage: "arrowshape.turn.up.left") { answer(row) }
                        Button("Reager", systemImage: "face.smiling") { selectedMessage = row.path }
                    }
                    if mine {
                        Button("Slett melding", systemImage: "trash", role: .destructive) { deleting = row }
                    }
                }
                if meal == nil {
                    if selectedMessage == row.path {
                        HStack {
                            ReactionMenu(item: row)
                            Button("Svar") { answer(row) }.frame(minHeight: 44)
                        }
                    } else {
                        ReactionSummary(item: row)
                    }
                }
            }
            .padding(mine ? .leading : .trailing, 36)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        }
    }

    private func linked(_ text: String) -> AttributedString {
        var value = AttributedString(text)
        guard text.contains("https://"),
            let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return value }
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let url = match.url, url.scheme == "https", let range = Range(match.range, in: value) {
                value[range][AttributeScopes.FoundationAttributes.LinkAttribute.self] = url
            }
        }
        return value
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if let replyPath, let message = store.records("chat").first(where: { $0.path == replyPath }) {
                HStack {
                    Label(quote(message), systemImage: "arrowshape.turn.up.left").lineLimit(2)
                    Spacer()
                    Button("Fjern svar", systemImage: "xmark.circle.fill") { self.replyPath = nil }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                }.font(.subheadline)
            }
            if let reply {
                HStack {
                    Label(reply["title"].string, systemImage: "arrowshape.turn.up.left").lineLimit(2)
                    Spacer()
                    Button("Fjern svar", systemImage: "xmark.circle.fill") { store.replyID = nil }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                }.font(.subheadline)
            }
            if let photoData {
                HStack {
                    #if os(iOS)
                        if let image = UIImage(data: photoData) {
                            Image(uiImage: image).resizable().scaledToFit().frame(height: 76)
                        }
                    #else
                        if let image = NSImage(data: photoData) {
                            Image(nsImage: image).resizable().scaledToFit().frame(height: 76)
                        }
                    #endif
                    Spacer()
                    Button("Fjern bilde", role: .destructive) { self.photoData = nil }.frame(minHeight: 44)
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                if meal == nil {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Label("Legg ved bilde", systemImage: "photo")
                    }
                    .labelStyle(.iconOnly)
                    .opacity(preparing ? 0 : 1)
                    .overlay { if preparing { ProgressView() } }
                    .frame(width: 44, height: 44)
                    .onChange(of: selectedPhoto) { _, item in
                        guard let item else { return }
                        preparing = true
                        Task {
                            defer { preparing = false; selectedPhoto = nil }
                            do {
                                guard let raw = try await item.loadTransferable(type: Data.self) else {
                                    throw APIError.message("Kunne ikke lese bildet.")
                                }
                                photoData = try await Photo.jpeg(raw)
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                }
                TextField(meal == nil ? "Skriv til gruppa" : "Skriv en kommentar", text: $text, axis: .vertical)
                    .focused($focused).lineLimit(1...6).textFieldStyle(.plain)
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(GP.surface, in: RoundedRectangle(cornerRadius: 22))
                    .onChange(of: text) { _, new in text = String(new.prefix(meal == nil ? 2000 : 400)) }
                    .disabled(sending)
                Button {
                    Task { await send() }
                } label: {
                    if sending {
                        ProgressView().frame(width: 44, height: 44)
                    } else {
                        Image(systemName: "arrow.up.circle.fill").font(.largeTitle).frame(width: 44, height: 44)
                    }
                }
                .buttonStyle(.borderless).accessibilityLabel("Send")
                .disabled(photoData == nil && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .disabled(sending || preparing)
        .padding(.horizontal, GP.gutter).padding(.vertical, 10).background(.regularMaterial)
    }

    private func send() async {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sending, !preparing, !message.isEmpty || photoData != nil else { return }
        sending = true
        defer { sending = false }
        let now = Date()
        var data: Fields = ["text": .string(message.isEmpty ? "Bilde" : message), "t": .number((now.timeIntervalSince1970 * 1000).rounded())]
        var collection = "chat/\(store.uid)/\(Day.key(now).prefix(7))"
        if let meal {
            collection = "comments/\(store.uid)/items"
            data["meal"] = .string(meal.id)
        } else if let reply {
            data["ref"] = .string(reply.id)
        } else if let replyPath {
            data["reply"] = .string(replyPath)
        }
        do {
            if let photoData { data["photo"] = .string(try await store.upload(photoData)) }
            try await store.put(collection + "/" + UUID().uuidString.lowercased(), data)
            text = ""
            photoData = nil
            replyPath = nil
            if meal == nil { store.replyID = nil }
            showLatest.toggle()
        } catch {
            if let image = data["photo"] { await store.deletePhoto(image.string) }
            self.error = error.localizedDescription
        }
    }
}

extension Doc {
    var activityTime: Date {
        let ms = self[path.hasPrefix("workouts/") ? "created" : "t"].double
        if ms <= 0 || ms >= 253_402_300_800_000 { return Day.valid(day) ? Day.date(day) : .distantPast }
        return Date(timeIntervalSince1970: ms / 1000)
    }
}
