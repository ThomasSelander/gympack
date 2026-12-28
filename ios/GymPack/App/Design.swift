import ImageIO
import SwiftUI
import UniformTypeIdentifiers

extension Color {
    static func adaptive(_ day: Int, _ night: Int) -> Color {
        #if os(iOS)
            Color(uiColor: UIColor { traits in UIColor(Color(rgb: traits.userInterfaceStyle == .dark ? night : day)) })
        #else
            Color(
                nsColor: NSColor(name: nil) { style in
                    NSColor(Color(rgb: style.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? night : day))
                })
        #endif
    }
}

enum GP {
    static let accent = Color.adaptive(0x00796B, 0x69E4CB)
    static let flame = Color.adaptive(0xC44610, 0xFF9663)
    static let ink = Color.adaptive(0x102A2A, 0xF3F8F7)
    static let background = Color.adaptive(0xF5F7F8, 0x0B1416)
    static let surface = Color.adaptive(0xFFFFFF, 0x152326)
    static let onAccent = Color.adaptive(0xFFFFFF, 0x052E2D)
    static let muted = Color.adaptive(0x526568, 0xB9CBCC)
    static let gutter: CGFloat = 20
    static let colors: [(String, String, Color)] = [
        ("rod", "Rød", Color(rgb: 0xE44437)), ("gul", "Gul", Color(rgb: 0xFFBD32)),
        ("turkis", "Turkis", Color(rgb: 0x14B999)), ("lilla", "Lilla", Color(rgb: 0x8962E6)),
        ("bla", "Blå", Color(rgb: 0x3480EA)), ("rosa", "Rosa", Color(rgb: 0xF06BA4)),
        ("oransje", "Oransje", Color(rgb: 0xFF8733)), ("gronn", "Grønn", Color(rgb: 0x4BA740)),
        ("vin", "Vinrød", Color(rgb: 0xAE315E)), ("gra", "Grå", Color(rgb: 0x818D96)),
    ]
}

extension Doc {
    var color: Color { GP.colors.first { $0.0 == self["color"].string }?.2 ?? GP.colors[0].2 }
}

struct Panel<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(GP.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

extension Doc {
    var profilePhotoID: String? {
        let value = self["profilePhoto"].string
        let prefix = uid + "_profile_"
        guard value.hasPrefix(prefix), value.hasSuffix(".jpg"),
            UUID(uuidString: String(value.dropFirst(prefix.count).dropLast(4))) != nil
        else { return nil }
        return value
    }
}

struct Avatar: View {
    @Environment(AppStore.self) private var store
    @State private var thumbnail: CGImage?
    @State private var loadedID: String?
    let player: Doc?
    var size: CGFloat = 36
    private var initials: String {
        let words = player?.name.split(whereSeparator: \.isWhitespace) ?? []
        let letters = words.prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
    var body: some View {
        let color = player?.color ?? GP.accent
        ZStack {
            Circle().fill(
                LinearGradient(
                    colors: [color.opacity(0.34), color.opacity(0.08)], startPoint: .topLeading,
                    endPoint: .bottomTrailing))
            Text(initials)
                .font(.system(size: size * (initials.count > 1 ? 0.36 : 0.44), weight: .bold, design: .rounded))
                .foregroundStyle(GP.ink)
            if let thumbnail, let loadedID, loadedID == player?.profilePhotoID {
                Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
                    .frame(width: size, height: size).clipShape(Circle())
            }
        }
        .frame(width: size, height: size)
        .task(id: player?.profilePhotoID) {
            thumbnail = nil
            guard let id = player?.profilePhotoID, !store.preview, !store.offline,
                let data = try? await store.api.avatar(id), !Task.isCancelled else { return }
            loadedID = id
            thumbnail = Photo.thumbnail(data)
        }
        .overlay(Circle().strokeBorder(color, lineWidth: 2))
        .accessibilityHidden(true)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 28).padding(.vertical, 12).padding(.horizontal, 14)
            .foregroundStyle(GP.onAccent)
            .background(GP.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(!enabled ? 0.5 : configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed && !reduce ? 0.98 : 1)
    }
}

enum Photo {
    static func thumbnail(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 180,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func jpeg(_ data: Data, maxSize: Int = 1400) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxSize,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ]
            let result = NSMutableData()
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                let target = CGImageDestinationCreateWithData(result, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw APIError.message("Kunne ikke lese bildet.") }
            CGImageDestinationAddImage(
                target, thumb, [kCGImageDestinationLossyCompressionQuality: 0.84] as CFDictionary)
            guard CGImageDestinationFinalize(target) else { throw APIError.message("Kunne ikke lagre bildet.") }
            return result as Data
        }.value
    }
}

struct RemotePhoto: View {
    @Environment(AppStore.self) private var store
    let id: String
    @State private var picture: Image?
    @State private var failed = false
    @State private var zoom = false
    @State private var retry = 0
    var body: some View {
        Rectangle().fill(GP.accent.opacity(0.08)).overlay {
            if let picture {
                Button {
                    zoom = true
                } label: {
                    picture.resizable().scaledToFill()
                }.buttonStyle(.plain).accessibilityLabel("Vis hele bildet")
            } else if failed {
                Button("Last inn på nytt", systemImage: "arrow.clockwise") { retry += 1 }
            } else {
                ProgressView()
            }
        }
        .clipped().contentShape(Rectangle())
        .task(id: "\(id)-\(retry)") {
            picture = nil
            failed = false
            do {
                let data: Data
                #if DEBUG
                    if store.preview { data = Demo.image } else { data = try await store.api.photo(id) }
                #else
                    data = try await store.api.photo(id)
                #endif
                try Task.checkCancellation()
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                    let cg = CGImageSourceCreateImageAtIndex(source, 0, nil)
                else { throw APIError.invalidResponse }
                picture = Image(decorative: cg, scale: 1)
            } catch { if !Task.isCancelled { failed = true } }
        }
        .sheet(isPresented: $zoom) {
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                picture?.resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                Button("Lukk", systemImage: "xmark.circle.fill") { zoom = false }
                    .labelStyle(.iconOnly).font(.title).foregroundStyle(.white).padding()
            }
        }
    }
}
