import Foundation

@main struct Bench {
    static func main() {
        let data = (0..<1000).map { i -> Doc in
            Doc(
                path: "workouts/test/items/\(i)",
                data: [
                    "day": .string(Day.plus("2026-12-28", (i * 47) % 175)), "time": i % 2 == 0 ? "07:00" : "16:00",
                    "sec": i % 7 == 0 ? 900 : 1800,
                ])
        }
        var times: [Double] = []
        for _ in 0..<21 {
            let start = Date()
            let s = Score(Season(), workouts: data)
            times.append(-1000 * start.timeIntervalSinceNow)
            if s.points != 150 { fatalError("Score \(s.points)") }
        }
        print(String(format: "Poengberegning for 1 000 økter, median %.3f ms", times.sorted()[10]))
    }
}
