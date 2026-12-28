import AppKit
import SwiftUI

// Renders the actual shared views through AppKit, without imitating iOS chrome.
@main @MainActor struct Render {
    static func main() throws {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.prohibited)
        let path = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let icon = NightSky().overlay {
            Rocket(color: Color(rgb: 0xFF6543), level: 0).rotationEffect(.degrees(28)).frame(height: 820)
        }.frame(width: 1024, height: 1024)
        let renderer = ImageRenderer(content: icon)
        renderer.isOpaque = true
        if let cg = renderer.cgImage {
            let context = CGContext(
                data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 4096,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.draw(cg, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
            let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
            try bitmap.representation(using: .png, properties: [:])!.write(
                to: path.appendingPathComponent("AppIcon.png"))
        }
        let store = AppStore()
        Demo.load(store)
        let fresh = AppStore()
        fresh.fixture(store.players, id: store.uid)
        let joining = AppStore()
        joining.fixture([], id: store.uid)
        joining.phase = .join
        let registration = AppStore()
        registration.fixture([], id: "")
        registration.phase = .login
        registration.invite = "demogruppe"
        let failed = AppStore()
        failed.fixture([], id: "")
        failed.phase = .failed("Får ikke kontakt. Sjekk nettet og prøv igjen.")
        let workout = store.workouts[0]
        let dinner = store.records("meals")[0]
        let screens: [(String, AnyView)] = [
            ("highlights", AnyView(HighlightsView())), ("home", AnyView(HomeView())), ("race", AnyView(RaceView())),
            ("stats", AnyView(SeasonStats())),
            ("rules", AnyView(RulesView())), ("login", AnyView(LoginView())),
            ("join", AnyView(LoginView().environment(joining))), ("profile", AnyView(ProfileForm(first: true))),
            ("workouts", AnyView(WorkoutsView())), ("add", AnyView(WorkoutEditor())),
            ("edit", AnyView(WorkoutEditor(workout: workout))), ("detail", AnyView(WorkoutDetail(workout: workout))),
            ("meals", AnyView(MealsView())), ("share", AnyView(MealEditor())),
            ("comments", AnyView(MealComments(meal: dinner))), ("chat", AnyView(ChatView())),
            ("body", AnyView(BodyView())), ("metric", AnyView(MetricDetail(metric: .k5))),
            ("measurement", AnyView(MeasurementEditor(metric: .k5))), ("health", AnyView(HealthSettingsView())),
            ("manual", AnyView(ManualHealth())), ("settings", AnyView(SettingsView())),
            ("invite", AnyView(Invitations())), ("season", AnyView(SeasonForm(season: store.season))),
            ("privacy", AnyView(PrivacyView())), ("delete", AnyView(DeleteAccount())),
            ("empty", AnyView(WorkoutsView().environment(fresh))),
            ("signup", AnyView(LoginView().environment(registration))),
            ("failure", AnyView(AppRoot().environment(failed))),
            ("newchat", AnyView(ChatView().environment(fresh))),
            ("newmeals", AnyView(MealsView().environment(fresh))),
        ]
        for (width, height, dark) in [(390, 844, false), (320, 700, true)] {
            NSApplication.shared.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            for (name, view) in screens {
                try autoreleasepool {
                    let standalone = ["race", "share", "measurement", "manual", "add", "edit", "comments", "detail"]
                        .contains(name)
                    let result = standalone ? view : AnyView(NavigationStack { view })
                    let root = result.environment(store).environment(\.locale, Locale(identifier: "nb_NO"))
                        .environment(\.colorScheme, dark ? .dark : .light).tint(GP.accent)
                        .environment(\.dynamicTypeSize, dark ? .xLarge : .large)
                        .frame(width: CGFloat(width), height: CGFloat(height)).background(GP.background)
                    let host = NSHostingView(rootView: root)
                    let window = NSWindow(
                        contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.borderless],
                        backing: .buffered, defer: false)
                    window.contentView = host
                    host.layoutSubtreeIfNeeded()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.13))
                    host.layoutSubtreeIfNeeded()
                    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try rep.representation(using: .png, properties: [:])!.write(
                        to: path.appendingPathComponent("\(name)-\(width).png"))
                }
            }
        }
    }
}
