import SwiftUI

enum FlightStage: Int, CaseIterable {
    case pad, clouds, aurora, horizon, orbit, moon, landed

    var name: String {
        ["Startplassen", "Skyene", "Nordlyset", "Atmosfæren", "Verdensrommet", "Månebanen", "Månen"][rawValue]
    }
    func threshold(_ goal: Int) -> Int {
        let fraction = [0.0, 0.08, 0.2, 0.4, 0.6, 0.8, 1][rawValue]
        return Int(exactly: ceil(Double(goal) * fraction)) ?? goal
    }
    static func current(_ points: Int, goal: Int) -> Self {
        allCases.last { points >= $0.threshold(goal) } ?? .pad
    }
}

struct NightSky: View {
    var stage = FlightStage.pad
    var drift = 0.0
    var showsMoon = true
    var body: some View {
        Canvas { c, size in
            let w = size.width
            let h = size.height
            let colors: [Int] =
                switch stage {
                case .pad: [0x092737, 0x115965, 0x69BDB2]
                case .clouds: [0x0E3055, 0x276BA0, 0xF6CFB1]
                case .aurora: [0x111D4B, 0x353775, 0xF58563]
                case .horizon: [0x071633, 0x163577, 0x4191CC]
                case .orbit: [0x070B20, 0x122253, 0x382568]
                case .moon, .landed: [0x060F23, 0x102B42, 0x304660]
                }
            let sky = Gradient(colors: colors.map { Color(rgb: $0) })
            c.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: w * 0.83, y: h * 1.1)))
            if stage == .aurora {
                for i in 0..<32 {
                    let delta = Double(i) / 32.0
                    var ribbon = Path()
                    ribbon.move(to: CGPoint(x: 0, y: h * (0.1 + delta * 0.15)))
                    ribbon.addCurve(
                        to: CGPoint(x: w, y: h * (0.46 + delta * 0.3)),
                        control1: CGPoint(x: w * 0.55, y: h * (0.73 + delta * 0.17)),
                        control2: CGPoint(x: w * 0.83, y: h * (delta * 0.18 - 0.12)))
                    c.stroke(ribbon, with: .color(Color(rgb: 0x55F4C4).opacity(delta * 0.26)), lineWidth: h * 0.011)
                }
            }
            for i in 1...(stage == .orbit ? 120 : 48) {
                let x = w * CGFloat((i * 109) % 191) / 191 + drift * CGFloat(1 + i % 3)
                let y = h * CGFloat((i * i * 43) % 149) / 190
                let r: CGFloat = i % 5 == 0 ? 2.5 : 1.3
                c.fill(
                    Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)),
                    with: .color(.white.opacity(Double(i % 4 + 1) * 0.18)))
            }
            if showsMoon {
                let d = min(w * 0.125, h * 0.21) * (stage == .moon ? 1.65 : 1)
                let inset = max(20, min(w, h) * 0.11)
                let moon = CGRect(x: w - d - inset, y: inset, width: d, height: d)
                c.fill(Path(ellipseIn: moon.insetBy(dx: -6, dy: -6)), with: .color(.white.opacity(0.08)))
                c.fill(Path(ellipseIn: moon), with: .color(Color(rgb: 0xFFF3CA)))
                for (x, y, r) in [(0.20, 0.2, 0.19), (0.6, 0.57, 0.24), (0.37, 0.48, 0.12)] {
                    let rect = CGRect(x: moon.minX + x * d, y: moon.minY + y * d, width: r * d, height: r * d)
                    c.fill(Path(ellipseIn: rect), with: .color(Color(rgb: 0xEDDAAC)))
                }
            }
            func ridge(_ points: [(Double, Double)], _ tint: Int) {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: h))
                for (x, y) in points { p.addLine(to: CGPoint(x: x * w, y: y * h)) }
                p.addLine(to: CGPoint(x: w, y: h))
                p.closeSubpath()
                c.fill(p, with: .color(Color(rgb: tint)))
            }
            if stage == .landed {
                let ground = CGRect(x: -w * 0.2, y: h * 0.74, width: w * 1.4, height: h * 0.9)
                c.fill(Path(ellipseIn: ground), with: .color(Color(rgb: 0xAAADBD)))
                for i in 0...10 {
                    let x = Double((i * 37) % 100) / 100
                    let y = 0.82 + Double((i * 31) % 20) / 100
                    let crater = CGRect(x: x * w, y: y * h, width: w * 0.09, height: h * 0.04)
                    c.fill(Path(ellipseIn: crater), with: .color(.black.opacity(0.18)))
                }
                return
            }
            if stage == .horizon || stage == .orbit || stage == .moon {
                let planet = CGRect(
                    x: w * 0.02, y: h * (stage == .horizon ? 0.62 : 0.87), width: w * 1.5, height: h * 2.4)
                for (inset, tint) in [(-10.0, 0x2B75C3), (-4.0, 0x94F9FF), (0.0, 0x154575), (14.0, 0x0C2C51)] {
                    c.fill(Path(ellipseIn: planet.insetBy(dx: inset, dy: inset)), with: .color(Color(rgb: tint)))
                }
                return
            }
            if stage == .clouds {
                for (x, y) in [(0.08, 0.22), (0.45, 0.39), (0.84, 0.55)] {
                    for (dx, dy, r) in [(0.0, 0.0, 0.07), (0.04, -0.04, 0.11), (0.11, 0.0, 0.07)] {
                        c.fill(
                            Path(ellipseIn: CGRect(x: (x + dx) * w, y: (y + dy) * h, width: w * r, height: h * r)),
                            with: .color(.white.opacity(0.3)))
                    }
                }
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
            if stage == .pad {
                let pad = CGRect(x: w * 0.56, y: h * 0.90, width: w * 0.29, height: 5)
                c.fill(Path(roundedRect: pad, cornerRadius: 2), with: .color(.white.opacity(0.48)))
                for i in 0..<5 {
                    let line = CGRect(
                        x: pad.minX + pad.width * Double(i) / 5, y: pad.minY, width: pad.width * 0.08, height: 5)
                    c.fill(Path(line), with: .color(Color(rgb: 0xFFC857)))
                }
            }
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
    var position: String
    @Environment(\.scenePhase) private var phase
    private var stage: FlightStage { FlightStage.current(points, goal: goal) }
    private var milestone: String {
        guard let next = FlightStage(rawValue: stage.rawValue + 1) else { return "Du har nådd månen!" }
        return "\(next.threshold(goal) - points) poeng til \(next.name.lowercased())"
    }
    var body: some View {
        ZStack(alignment: .leading) {
            TimelineView(.animation(minimumInterval: 1.0 / 15, paused: still || phase != .active)) { tick in
                let time = still ? 0.0 : tick.date.timeIntervalSinceReferenceDate
                NightSky(stage: stage, drift: sin(time * 0.4) * 1.8)
                    .overlay(
                        LinearGradient(
                            colors: [.black.opacity(0.52), .clear], startPoint: .leading, endPoint: .trailing)
                    )
                    .overlay {
                        GeometryReader { proxy in
                            let height = proxy.size.height
                            Rocket(color: player.color, level: player.rocketLevel(points: points, goal: goal), pulse: 0.5 + sin(time * 13) * 0.5)
                                .frame(height: min(132, height * 0.59))
                                .rotationEffect(.degrees(stage == .landed ? 0 : 19))
                                .position(
                                    x: proxy.size.width * 0.745,
                                    y: height * (0.63 - 0.2 * progress) + 3 * sin(time * 1.8)
                                )
                                .animation(still ? nil : .spring(duration: 0.9), value: points)
                        }
                    }
            }
            VStack(alignment: .leading, spacing: 6) {
                Label(position, systemImage: "flag.checkered")
                    .font(.caption.bold()).tracking(1.3).foregroundStyle(Color(rgb: 0xA3EADB))
                let row =
                    size.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading))
                    : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: 6))
                row {
                    Text("\(points)").font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        .minimumScaleFactor(0.55).lineLimit(1).contentTransition(.numericText())
                    Text("av \(goal)").font(.headline)
                }
                FlightGauge(value: progress, color: Color(rgb: 0x75F5D1), track: Color.white.opacity(0.23)).frame(
                    maxWidth: 145
                )
                .padding(.vertical, 4)
                Text(milestone).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                Label("Se kappløpet", systemImage: "arrow.up.right.circle.fill")
                    .font(.subheadline.bold()).padding(.top, 10)
            }
            .foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, size.isAccessibilitySize ? 12 : 112).padding(20)
            .background(size.isAccessibilitySize ? Color.black.opacity(0.5) : .clear)
        }
        .frame(minHeight: 208)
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

// Sammenlign bare resultater fra samme sesong, etter bekreftet lagring.
struct FlightResult: Equatable {
    let season: Season
    let place: Int
    let points: Int
    let owner: String

    @MainActor init(store: AppStore) {
        owner = store.uid
        season = store.season
        place = store.place
        points = store.score(owner).points
    }

    func celebration(after old: Self) -> String? {
        guard owner == old.owner, season == old.season, points > old.points else { return nil }
        let stage = FlightStage.current(points, goal: season.goal)
        var messages: [String] = []
        if stage != FlightStage.current(old.points, goal: season.goal) {
            messages.append("Du har nådd \(stage.name.lowercased())!")
        }
        if place < old.place {
            messages.append(place == 1 ? "Du er på førsteplass!" : "Du rykket opp til \(place). plass!")
        }
        return messages.isEmpty ? nil : messages.joined(separator: " ")
    }
}
