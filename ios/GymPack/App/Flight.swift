import SwiftUI

// Original vector artwork, drawn in points so the icon and race use the same silhouette.
struct Rocket: View {
    var color: Color
    var level = 0
    var body: some View {
        Canvas { c, size in
            c.scaleBy(x: size.width / 80, y: size.height / 135)
            let ink = Color(rgb: 0x0A253B)
            func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ fill: Color) {
                c.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)), with: .color(fill))
            }
            func polygon(_ xy: [CGPoint], _ fill: Color) {
                var p = Path()
                p.addLines(xy)
                p.closeSubpath()
                c.fill(p, with: .color(fill))
            }
            for end in [132.0, 120] {
                var flame = Path()
                let w = end == 132 ? 11.0 : 6.0
                flame.move(to: CGPoint(x: 40 - w, y: 94))
                flame.addQuadCurve(to: CGPoint(x: 40, y: end), control: CGPoint(x: 40 - w * 1.4, y: 112))
                flame.addQuadCurve(to: CGPoint(x: 40 + w, y: 94), control: CGPoint(x: 40 + w * 1.4, y: 112))
                c.fill(flame, with: .color(end == 132 ? Color(rgb: 0xFF8D38) : Color(rgb: 0xFFF0A3)))
            }
            let fin: [CGPoint] = [.init(x: 23, y: 56), .init(x: 7, y: 77), .init(x: 5, y: 102), .init(x: 28, y: 86)]
            polygon(fin, color)
            polygon(fin.map { CGPoint(x: 80 - $0.x, y: $0.y) }, color)
            c.fill(Path(roundedRect: CGRect(x: 25, y: 87, width: 30, height: 12), cornerRadius: 4), with: .color(ink))
            var shell = Path()
            shell.move(to: CGPoint(x: 40, y: 3))
            shell.addCurve(to: CGPoint(x: 23, y: 91), control1: CGPoint(x: 17, y: 23), control2: CGPoint(x: 14, y: 53))
            shell.addLine(to: CGPoint(x: 57, y: 91))
            shell.addCurve(to: CGPoint(x: 40, y: 3), control1: CGPoint(x: 66, y: 53), control2: CGPoint(x: 63, y: 23))
            shell.closeSubpath()
            c.fill(shell, with: .color(.white))
            c.drawLayer { layer in
                layer.clip(to: shell)
                for (y, h) in [(0, 26), (78, 9)] {
                    layer.fill(Path(CGRect(x: 0, y: y, width: 80, height: h)), with: .color(color))
                }
                layer.fill(
                    Path(ellipseIn: CGRect(x: 47, y: 3, width: 30, height: 110)), with: .color(ink.opacity(0.12)))
            }
            oval(25, 34, 30, 30, level >= 2 ? Color(rgb: 0xFFC74C) : color)
            oval(29, 38, 22, 22, ink)
            oval(33, 41, 8, 8, Color(rgb: 0x87ECE1))
            if level >= 1 {
                for x in [11.0, 60.0] {
                    c.fill(
                        Path(roundedRect: CGRect(x: x, y: 61, width: 9, height: 32), cornerRadius: 5),
                        with: .color(.white))
                    oval(x, 71, 9, 9, color)
                }
            }
            if level >= 3 { oval(35, 0, 10, 10, .yellow) }
        }
        .aspectRatio(80 / 135, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct NightSky: View {
    var body: some View {
        Canvas { c, size in
            let w = size.width
            let h = size.height
            let sky = Gradient(colors: [Color(rgb: 0x092737), Color(rgb: 0x115965), Color(rgb: 0x69BDB2)])
            c.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: w * 0.83, y: h * 1.1)))
            for i in 1...48 {
                let x = w * CGFloat((i * 109) % 191) / 191
                let y = h * CGFloat((i * i * 43) % 149) / 190
                let r: CGFloat = i % 5 == 0 ? 2.5 : 1.3
                c.fill(
                    Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)),
                    with: .color(.white.opacity(Double(i % 4 + 1) * 0.18)))
            }
            let d = min(w * 0.125, h * 0.21)
            let inset = max(20, min(w, h) * 0.11)
            let moon = CGRect(x: w - d - inset, y: inset, width: d, height: d)
            c.fill(Path(ellipseIn: moon.insetBy(dx: -6, dy: -6)), with: .color(.white.opacity(0.08)))
            c.fill(Path(ellipseIn: moon), with: .color(Color(rgb: 0xFFF3CA)))
            for (x, y, r) in [(0.20, 0.2, 0.19), (0.6, 0.57, 0.24), (0.37, 0.48, 0.12)] {
                let rect = CGRect(x: moon.minX + x * d, y: moon.minY + y * d, width: r * d, height: r * d)
                c.fill(Path(ellipseIn: rect), with: .color(Color(rgb: 0xEDDAAC)))
            }
            func ridge(_ points: [(Double, Double)], _ tint: Int) {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: h))
                for (x, y) in points { p.addLine(to: CGPoint(x: x * w, y: y * h)) }
                p.addLine(to: CGPoint(x: w, y: h))
                p.closeSubpath()
                c.fill(p, with: .color(Color(rgb: tint)))
            }
            ridge(
                [
                    (0, 0.83), (0.12, 0.70), (0.28, 0.85), (0.5, 0.68), (0.56, 0.73), (0.73, 0.51), (0.83, 0.65),
                    (1, 0.52),
                ], 0x3B918D)
            ridge(
                [
                    (0, 0.84), (0.17, 0.74), (0.31, 0.89), (0.42, 0.8), (0.57, 0.91), (0.80, 0.68), (0.87, 0.74),
                    (1, 0.65),
                ], 0x236668)
            ridge([(0, 0.9), (0.1, 0.83), (0.36, 0.93), (0.49, 0.90), (0.7, 0.96), (1, 0.78)], 0x103E4A)
        }.accessibilityHidden(true)
    }
}

struct FlightBanner: View {
    let player: Doc
    let points: Int
    let goal: Int
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var size
    var progress: Double { min(1, Double(points) / Double(max(1, goal))) }
    private var milestone: String {
        let marks = [
            (0.05, "tretoppene"), (0.1, "Galdhøpiggen"), (0.2, "flyhøyde"), (0.3, "ozonlaget"),
            (0.4, "nordlyset"), (0.55, "romstasjonen"), (0.75, "GPS-satellittene"), (1.0, "månen"),
        ]
        guard let next = marks.first(where: { $0.0 > progress }) else { return "Du har nådd månen!" }
        return "\(Int(ceil(Double(goal) * next.0)) - points) poeng til \(next.1)"
    }
    var body: some View {
        ZStack(alignment: .leading) {
            GeometryReader { proxy in
                let height = proxy.size.height
                Rocket(color: player.color, level: [0.2, 0.4, 0.75].filter { progress >= $0 }.count)
                    .frame(height: min(112, height * 0.56))
                    .rotationEffect(.degrees(22))
                    .position(x: proxy.size.width * 0.735, y: height * (0.68 - 0.10 * progress))
                    .animation(still ? nil : .spring(duration: 0.9), value: points)
            }
            VStack(alignment: .leading, spacing: 6) {
                Label("DIN RAKETT", systemImage: "arrow.up.right.circle")
                    .font(.caption.bold()).tracking(1.3).foregroundStyle(Color(rgb: 0xA3EADB))
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text("\(points)").font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        .contentTransition(.numericText())
                    Text("av \(goal)").font(.headline)
                }
                FlightGauge(value: progress, color: Color(rgb: 0x75F5D1), track: Color.white.opacity(0.23)).frame(
                    maxWidth: 145
                )
                .padding(.vertical, 4)
                Text(milestone).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, size.isAccessibilitySize ? 12 : 122).padding(20)
            .background(size.isAccessibilitySize ? Color.black.opacity(0.5) : .clear)
        }
        .frame(minHeight: 196)
        .background(NightSky())
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct FlightGauge: View {
    let value: Double
    let color: Color
    let track: Color
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(track).overlay(alignment: .leading) {
                Capsule().fill(color).frame(width: proxy.size.width * value)
                    .animation(still ? nil : .easeOut(duration: 0.45), value: value)
            }
        }.frame(height: 6).accessibilityHidden(true)
    }
}

enum FlightAltitude {
    static func label(_ points: Int, goal: Int) -> String {
        let fraction = min(1, Double(points) / Double(max(1, goal)))
        let levels: [(Double, Double)] = [
            (0.05, 30), (0.1, 2469), (0.2, 11000), (0.3, 25000), (0.4, 1e5),
            (0.55, 4e5), (0.75, 2.02e7), (1, 3.844e8),
        ]
        var meters = 30 * fraction / 0.05
        for (a, b) in zip(levels, levels.dropFirst()) where fraction > a.0 && fraction <= b.0 {
            meters = a.1 * pow(b.1 / a.1, (fraction - a.0) / (b.0 - a.0))
        }
        let km = meters >= 10000
        return Int((km ? meters / 1000 : meters).rounded()).formatted(.number.locale(Locale(identifier: "nb_NO")))
            + (km ? " km" : " m")
    }
}
