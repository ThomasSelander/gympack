import PhotosUI
import SwiftUI

#if os(iOS)
    import AVFoundation
    import UIKit
#endif

enum Sport {
    static let keys = ["lop", "styrke", "sykkel", "tur", "ski", "svom", "fotball", "yoga", "annet"]
    private static let labels = [
        "lop": ("Løpetur", "figure.run"), "styrke": ("Styrke", "dumbbell.fill"),
        "sykkel": ("Sykkeltur", "bicycle"), "tur": ("Gåtur", "figure.walk"),
        "ski": ("Skitur", "figure.skiing.crosscountry"), "svom": ("Svømming", "figure.pool.swim"),
        "fotball": ("Fotball", "soccerball"), "yoga": ("Yoga", "figure.yoga"),
        "annet": ("Annet", "figure.mixed.cardio"),
    ]
    static func name(_ key: String) -> String { labels[key]?.0 ?? "Annet" }
    static func icon(_ key: String) -> String { labels[key]?.1 ?? "figure.mixed.cardio" }
    static func hasDistance(_ key: String) -> Bool { !["styrke", "fotball", "yoga"].contains(key) }

    static func title(_ sport: String, own: String, date: Date) -> String {
        let name = sport == "annet" ? (own.isEmpty ? "Økt" : own) : name(sport)
        let period =
            switch Calendar.current.component(.hour, from: date) {
            case ..<5: "om natta"
            case ..<10: "om morgenen"
            case ..<12: "på formiddagen"
            case ..<17: "på ettermiddagen"
            default: "på kvelden"
            }
        return name + " " + period
    }

    static func effort(_ level: Int) -> String {
        let names = [
            "Veldig lett", "Lett", "Lett", "Moderat", "Moderat",
            "Ganske hardt", "Hardt", "Hardt", "Veldig hardt", "Alt jeg hadde",
        ]
        return names[min(10, max(1, level)) - 1]
    }
}

enum Feed {
    static func date(_ day: String) -> String {
        let today = Day.key()
        if day == today { return "I dag" }
        if day == Day.plus(today, -1) { return "I går" }
        return Day.date(day).formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted).locale(Locale(identifier: "nb_NO")))
    }

    static func decimal(_ n: Double, precision: Int = 2) -> String {
        n.formatted(
            .number.locale(Locale(identifier: "nb_NO")).grouping(.never).precision(.fractionLength(0...precision)))
    }

    static func duration(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        return [h > 0 ? "\(h) t" : "", m > 0 ? "\(m) min" : "", s > 0 ? "\(s) s" : ""]
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func decimalInput(_ text: String) -> Double? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return 0 }
        guard let n = Double(value.replacingOccurrences(of: ",", with: ".")), n.isFinite, n >= 0, n <= 1_000_000 else {
            return nil
        }
        return n
    }
}

extension View {
    func feedError(_ message: Binding<String?>) -> some View {
        alert(
            "Noe gikk galt",
            isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } })
        ) {
            Button("OK", role: .cancel) { message.wrappedValue = nil }
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }

    func numberEntry(decimal: Bool = false) -> some View {
        #if os(iOS)
            self.keyboardType(decimal ? .decimalPad : .numberPad)
        #else
            self
        #endif
    }
}

struct FeedHeader: View {
    let player: Doc?
    let subtitle: String
    var body: some View {
        HStack(spacing: 10) {
            Avatar(player: player)
            VStack(alignment: .leading, spacing: 2) {
                Text(player?.name ?? "Medlem").font(.subheadline.bold())
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct Reactions: View {
    let item: Doc
    let count: Int
    let reply: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ReactionMenu(item: item)
            Button(action: reply) {
                Label(count > 0 ? "Kommentarer (\(count))" : "Kommenter", systemImage: "bubble.right")
                    .frame(minHeight: 44)
            }.font(.subheadline.weight(.medium))
        }
    }
}

private let reactionChoices = ["❤️", "👏", "🔥", "😋", "😂"]

struct ReactionSummary: View {
    @Environment(AppStore.self) private var store
    let item: Doc

    var body: some View {
        let votes = store.records("likes").map { doc in
            doc[item.path].bool ? "❤️" : doc["emoji:" + item.path].string
        }
        let title = reactionChoices.compactMap { icon -> String? in
            let count = votes.filter { $0 == icon }.count
            return count > 0 ? icon + " " + String(count) : nil
        }.joined(separator: "  ")
        if !title.isEmpty {
            Text(title).font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 4)
                .background(GP.surface, in: Capsule())
        }
    }
}

struct ReactionMenu: View {
    @Environment(AppStore.self) private var store
    let item: Doc
    @State private var sending = false
    @State private var error: String?

    private var isChat: Bool { item.path.hasPrefix("chat/") }
    private var key: String { isChat ? item.path : item.id }
    private func selected(_ doc: Doc) -> String {
        doc[key].bool ? "❤️" : doc["emoji:" + key].string
    }

    var body: some View {
        let likes = store.records("likes")
        let mine = likes.first { $0.uid == store.uid }.map(selected) ?? ""
        let grouped = Dictionary(grouping: likes, by: selected)
        let canReact = isChat || item.uid != store.uid
        HStack(spacing: 6) {
            if canReact {
                Menu {
                    ForEach(reactionChoices, id: \.self) { icon in
                        Button(icon == mine ? "Fjern \(icon)" : icon) {
                            Task { await toggle(icon == mine ? "" : icon) }
                        }
                    }
                } label: {
                    Label("Reager", systemImage: "face.smiling")
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                }
                .disabled(sending)
                .sensoryFeedback(.selection, trigger: mine)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 5) {
                    ForEach(reactionChoices, id: \.self) { icon in
                        if let votes = grouped[icon] {
                            let names = votes.compactMap { store.player($0.uid)?.name }.joined(separator: ", ")
                            Button {
                                if canReact { Task { await toggle(icon == mine ? "" : icon) } }
                            } label: {
                                Text("\(icon) \(votes.count)").padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(icon == mine ? GP.accent.opacity(0.16) : GP.surface, in: Capsule())
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .disabled(!canReact || sending)
                            .accessibilityLabel("\(icon) fra \(names)")
                            .contextMenu { Text(names) }
                        }
                    }
                }
            }.scrollIndicators(.hidden)
        }
        .font(.subheadline)
        .feedError($error)
    }

    private func toggle(_ value: String) async {
        guard !sending else { return }
        sending = true
        defer { sending = false }
        var data = store.records("likes").first { $0.uid == store.uid }?.data ?? [:]
        data[key] = .bool(value == "❤️")
        data["emoji:" + key] = value == "❤️" || value.isEmpty ? nil : .string(value)
        do { try await store.put("likes/" + store.uid, data) } catch { self.error = error.localizedDescription }
    }
}

struct PhotoAttachment: View {
    @Binding var data: Data?
    @Binding var existingID: String
    @Binding var loading: Bool
    @Binding var error: String?
    @State private var selection: PhotosPickerItem?
    #if os(iOS)
        @State private var camera = false
    #endif

    var body: some View {
        Group {
            if let data {
                #if os(iOS)
                    if let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFit() }
                #else
                    if let image = NSImage(data: data) { Image(nsImage: image).resizable().scaledToFit() }
                #endif
            } else if !existingID.isEmpty {
                RemotePhoto(id: existingID).frame(height: 230)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityLabel("Valgt bilde")
        if loading {
            ProgressView("Klargjør bildet …")
        } else {
            let pickerTitle = data == nil && existingID.isEmpty ? "Velg bilde" : "Bytt bilde"
            PhotosPicker(selection: $selection, matching: .images) {
                Label(pickerTitle, systemImage: "photo")
            }
            .onChange(of: selection) { _, item in
                guard let item else { return }
                loading = true
                Task {
                    do {
                        if let raw = try await item.loadTransferable(type: Data.self) {
                            await prepare(raw)
                        } else {
                            error = "Velg en annen bildefil."
                            loading = false
                        }
                    } catch {
                        self.error = error.localizedDescription
                        loading = false
                    }
                    selection = nil
                }
            }
            #if os(iOS)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("Ta bilde", systemImage: "camera") {
                        Task {
                            if await AVCaptureDevice.requestAccess(for: .video) {
                                camera = true
                            } else {
                                error =
                                    "Gi GymPack tilgang til kameraet i Innstillinger, eller velg et bilde fra biblioteket."
                            }
                        }
                    }
                    .fullScreenCover(isPresented: $camera) {
                        CameraCapture { image in
                            camera = false
                            guard let raw = image?.jpegData(compressionQuality: 0.95) else { return }
                            loading = true
                            Task { await prepare(raw) }
                        }.ignoresSafeArea()
                    }
                }
            #endif
            if data != nil || !existingID.isEmpty {
                Button("Fjern bilde", role: .destructive) {
                    data = nil
                    existingID = ""
                }
            }
        }
    }

    private func prepare(_ raw: Data) async {
        defer { loading = false }
        do {
            data = try await Photo.jpeg(raw)
            existingID = ""
        } catch { self.error = error.localizedDescription }
    }
}

#if os(iOS)
    private struct CameraCapture: UIViewControllerRepresentable {
        let completion: (UIImage?) -> Void
        func makeCoordinator() -> Coordinator { Coordinator(completion) }
        func makeUIViewController(context: Context) -> UIImagePickerController {
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.delegate = context.coordinator
            return picker
        }
        func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

        final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
            let completion: (UIImage?) -> Void
            init(_ completion: @escaping (UIImage?) -> Void) { self.completion = completion }
            func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { completion(nil) }
            func imagePickerController(
                _ picker: UIImagePickerController,
                didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
            ) {
                completion(info[.originalImage] as? UIImage)
            }
        }
    }
#endif
