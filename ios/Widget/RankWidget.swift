import SwiftUI
import WidgetKit

struct RankEntry: TimelineEntry {
    let date = Date()
    let score: WidgetScore?
}

struct RankProvider: TimelineProvider {
    func placeholder(in context: Context) -> RankEntry {
        RankEntry(score: WidgetScore(points: 43, goal: 125, place: 2, members: 4))
    }
    func getSnapshot(in context: Context, completion: @escaping (RankEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : RankEntry(score: WidgetScore.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<RankEntry>) -> Void) {
        completion(Timeline(entries: [RankEntry(score: WidgetScore.read())], policy: .after(Date().addingTimeInterval(3600))))
    }
}

@main
struct RankWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GymPackRank", provider: RankProvider()) { entry in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("GymPack").font(.headline)
                    Spacer()
                    Rocket(color: .orange).frame(width: 23, height: 39).rotationEffect(.degrees(22))
                }
                if let score = entry.score {
                    Text("Plass \(score.place) av \(score.members)").font(.subheadline)
                    Text("\(score.points) poeng").font(.title2.bold()).monospacedDigit()
                    ProgressView(value: min(1, Double(score.points) / Double(max(1,score.goal))))
                        .tint(.mint).accessibilityLabel("Til månen")
                } else {
                    Text("Åpne GymPack for å se stillingen").font(.subheadline)
                }
            }
            .privacySensitive()
            .foregroundStyle(.white)
            .minimumScaleFactor(0.7)
            .containerBackground(for: .widget) {
                LinearGradient(colors: [Color(red: 0.02, green: 0.12, blue: 0.21),
                    Color(red: 0, green: 0.39, blue: 0.35)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .configurationDisplayName("Min rakett")
        .description("Se plassering og fremgang fra sist du åpnet GymPack.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
