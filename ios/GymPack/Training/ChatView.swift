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
    @State private var sending = false
    @State private var error: String?
    @State private var deleting: Doc?
    @State private var detail: Doc?
    @State private var showLatest = false
    @State private var isNearBottom = true
    @FocusState private var focused: Bool

    private var timeline: [Doc] {
        guard let meal else { return store.timeline }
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
        let references = store.workoutIndex
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    // Én stabil rad per hendelse gir riktig bunnposisjon også i lange samtaler.
                    ForEach(Array(rows.enumerated()), id: \.element.path) { i, doc in
                        let day = Day.key(doc.activityTime)
                        VStack(spacing: 12) {
                            if i == 0 || day != Day.key(rows[i - 1].activityTime) {
                                Text(Feed.date(day)).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                    .padding(.top, 8)
                            }
                            entry(doc, reference: references[doc["ref"].string])
                        }
                    }
                    Color.clear.frame(height: 2).id("bottom")
                        .onAppear { isNearBottom = true }
                        .onDisappear { isNearBottom = false }
                }
                .padding(.horizontal, GP.gutter).padding(.top, 10)
            }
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
                if meal == nil && store.tab == .chat { store.markRead() }
                if previous == nil || last == nil || isNearBottom || rows.last?.uid == store.uid {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: focused) { _, active in if active { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onChange(of: showLatest) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: store.replyID, initial: true) { _, value in
                if meal == nil, value != nil, store.tab == .chat { focused = true }
            }
            .onAppear {
                if meal == nil && store.tab == .chat {
                    store.markRead()
                    if store.replyID != nil { focused = true }
                }
            }
            .refreshable { await store.refresh() }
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
                    do { try await store.delete(message.path) } catch { self.error = error.localizedDescription }
                }
            }
        }
    }

    @ViewBuilder private func entry(_ row: Doc, reference: Doc?) -> some View {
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
                Text((mine ? "" : name + " · ") + Day.time(row.activityTime))
                    .font(.caption).foregroundStyle(.secondary)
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
                    Text(linked(row["text"].string)).textSelection(.enabled)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(mine ? GP.accent : GP.surface, in: RoundedRectangle(cornerRadius: 18))
                .foregroundStyle(mine ? GP.onAccent : GP.ink)
                .tint(mine ? GP.onAccent : GP.accent)
                .contextMenu {
                    if mine {
                        Button("Slett melding", systemImage: "trash", role: .destructive) { deleting = row }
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
            if let reply {
                HStack {
                    Label(reply["title"].string, systemImage: "arrowshape.turn.up.left").lineLimit(2)
                    Spacer()
                    Button("Fjern svar", systemImage: "xmark.circle.fill") { store.replyID = nil }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                }.font(.subheadline)
            }
            HStack(alignment: .bottom, spacing: 8) {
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
                .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, GP.gutter).padding(.vertical, 10).background(.regularMaterial)
    }

    private func send() async {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sending, !message.isEmpty else { return }
        sending = true
        defer { sending = false }
        let now = Date()
        var data: Fields = ["text": .string(message), "t": .number((now.timeIntervalSince1970 * 1000).rounded())]
        var collection = "chat/\(store.uid)/\(Day.key(now).prefix(7))"
        if let meal {
            collection = "comments/\(store.uid)/items"
            data["meal"] = .string(meal.id)
        } else if let reply {
            data["ref"] = .string(reply.id)
        }
        do {
            try await store.put(collection + "/" + UUID().uuidString.lowercased(), data)
            text = ""
            if meal == nil { store.replyID = nil }
            showLatest.toggle()
        } catch { self.error = error.localizedDescription }
    }
}

extension Doc {
    var activityTime: Date {
        let ms = self[path.hasPrefix("workouts/") ? "created" : "t"].double
        if ms <= 0 || ms >= 253_402_300_800_000 { return Day.valid(day) ? Day.date(day) : .distantPast }
        return Date(timeIntervalSince1970: ms / 1000)
    }
}
