import SwiftUI

// Original vector artwork, drawn in points so the icon and race use the same silhouette.
struct Rocket: View {
    var color: Color
    var level = 0
    var pulse = 0.0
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
                flame.addQuadCurve(to: CGPoint(x: 40, y: end - 7 * pulse), control: CGPoint(x: 40 - w * 1.4, y: 112))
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

extension Color {
    init(rgb: Int) {
        self.init(
            red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255)
    }
}
