import SwiftUI

#if os(iOS)
    @main
#endif
struct GymPackApp: App {
    @State private var store = AppStore()
    @Environment(\.scenePhase) private var scene

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .environment(store)
                .environment(\.locale, Locale(identifier: "nb_NO"))
                .tint(GP.accent)
                .task {
                    #if DEBUG
                        if Demo.launch(store) { return }
                    #endif
                    await store.start()
                }
                .onOpenURL { url in
                    guard store.uid.isEmpty, url.scheme == "gympack", url.host == "bli",
                        let value = Invitation.parse(url.lastPathComponent)
                    else { return }
                    store.invite = value
                }
                .onChange(of: scene) { _, next in
                    guard next == .active, !store.uid.isEmpty else { return }
                    Task { await store.refresh() }
                }
                .task(id: scene == .active && store.phase == .ready) {
                    if scene == .active && store.phase == .ready { await store.watch() }
                }
                .overlay {
                    if scene != .active && store.phase != .loading {
                        GP.background.ignoresSafeArea().overlay(Rocket(color: .orange).frame(height: 85))
                    }
                }
        }
    }
}

struct AppRoot: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Group {
            switch store.phase {
            case .loading:
                LaunchView()
            case .login: LoginView()
            case .join: NavigationStack { LoginView() }
            case .profile: NavigationStack { ProfileForm(first: true) }
            case .failed(let text):
                ContentUnavailableView {
                    Label("Kunne ikke åpne GymPack", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(text)
                } actions: {
                    Button("Prøv igjen") {
                        store.phase = .loading
                        Task { await store.start() }
                    }.buttonStyle(.borderedProminent)
                    Button("Logg ut") { Task { await store.logout() } }
                }
            case .ready: MainTabs()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GP.background.ignoresSafeArea())
        .animation(still ? nil : .easeOut(duration: 0.2), value: store.phase)
        .overlay(alignment: .top) {
            if !store.notice.isEmpty {
                Text(store.notice).font(.subheadline.bold()).padding().background(.regularMaterial, in: Capsule())
                    .padding(.horizontal).allowsHitTesting(false).transition(.opacity)
            }
        }
        .onChange(of: store.notice) { _, notice in
            #if os(iOS)
                if !notice.isEmpty { UIAccessibility.post(notification: .announcement, argument: notice) }
            #endif
        }
    }
}

private struct LaunchView: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var moving = false
    @State private var slow = false

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let scale = min(1, size.width / 290, size.height / 500)
            let shift: CGFloat = size.height < 560 ? -20 : 0
            ZStack {
                sky
                Image("LaunchRocket")
                    .resizable()
                    .frame(width: 256 * scale, height: 336 * scale)
                    .offset(y: shift)
                VStack(spacing: 6) {
                    Text("GymPack")
                        .font(.system(size: 48 * scale, weight: .heavy, design: .rounded))
                        .tracking(-2 * scale).foregroundStyle(.white)
                    Text("Til månen sammen")
                        .font(.system(size: 17 * scale, weight: .medium))
                        .foregroundStyle(Color(rgb: 0x9FE9DF))
                }.offset(y: 105 * scale + shift)
                VStack(spacing: 14) {
                    HStack(spacing: 8) {
                        ForEach(0..<3, id: \.self) { i in
                            Circle().fill(Color(rgb: 0x6AF4D5)).frame(width: 7, height: 7)
                                .opacity(still || moving ? 1 : 0.35)
                                .offset(y: !still && moving ? -5 : 0)
                                .animation(still ? nil : .easeInOut(duration: 0.65)
                                    .repeatForever().delay(Double(i) * 0.16), value: moving)
                        }
                    }
                    Text("Åpner GymPack …").font(.subheadline).foregroundStyle(.white).opacity(slow ? 1 : 0)
                }.offset(y: 210 * scale + shift)
            }.frame(width: size.width, height: size.height)
        }
        .background(Color(rgb: 0x061527))
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Åpner GymPack")
        .accessibilityIdentifier("launch-screen")
        .onAppear { moving = !still }
        .task {
            do {
                try await Task.sleep(for: .seconds(4))
                slow = true
            } catch {}
        }
    }

    private var sky: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let center = CGPoint(x: w / 2, y: h * 0.42)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                Gradient(colors: [Color(rgb: 0x104E62), Color(rgb: 0x061527)]), center: center,
                startRadius: 0, endRadius: min(420, max(w, h) * 0.52)))
            for i in 1...90 {
                let x = Double(i * 137 % 401) / 401 * w
                let y = Double(i * i * 23 % 941) / 941 * h
                if abs(x - w / 2) < 130 && abs(y - h / 2) < 190 { continue }
                let d = i % 5 == 0 ? 2.4 : 1.4
                let star = Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d))
                context.fill(star, with: .color(.white.opacity(Double(2 + i % 6) / 10)))
            }
            let rim = h * (h < 560 ? 0.94 : 0.87)
            let planet = Path(ellipseIn: CGRect(x: -0.55 * w, y: rim, width: w * 2.1, height: 0.72 * h))
            context.addFilter(.shadow(color: Color(rgb: 0x22DFC7).opacity(0.7), radius: 26))
            context.fill(planet, with: .linearGradient(
                Gradient(colors: [Color(rgb: 0x35CFC0), Color(rgb: 0x126480), Color(rgb: 0x0A3453), Color(rgb: 0x061527)]),
                startPoint: CGPoint(x: 0, y: rim), endPoint: CGPoint(x: 0, y: rim + h * 0.12)))
            context.stroke(planet, with: .color(Color(rgb: 0x96FFEA)), lineWidth: 1.5)
        }
    }
}

struct MainTabs: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var award: String?
    var body: some View {
        @Bindable var state = store
        TabView(selection: $state.tab) {
            NavigationStack { HomeView() }.tabItem { Label("Raketten", systemImage: "moon.stars.fill") }.tag(
                AppTab.home)
            NavigationStack { WorkoutsView() }.tabItem { Label("Økter", systemImage: "figure.run") }.tag(
                AppTab.training)
            NavigationStack { MealsView() }.tabItem { Label("Middag", systemImage: "fork.knife") }.tag(AppTab.meals)
            NavigationStack { BodyView() }.tabItem { Label("Helse", systemImage: "heart.text.square.fill") }.tag(
                AppTab.body)
            NavigationStack { ChatView() }.tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right.fill") }
                .badge(store.unread).tag(AppTab.chat)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if store.offline {
                Button {
                    Task { await store.refresh() }
                } label: {
                    Label("Frakoblet · Prøv igjen", systemImage: "wifi.slash").font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 44).background(.thinMaterial)
                }
            }
        }
        .sensoryFeedback(.success, trigger: store.score(store.uid).points) { $1 > $0 }
        .onChange(of: FlightResult(store: store)) { old, result in
            guard !store.offline, let message = result.celebration(after: old) else { return }
            award = message
        }
        .overlay(alignment: .top) {
            if let award, store.notice.isEmpty {
                Label(award, systemImage: "sparkles")
                    .font(.headline).foregroundStyle(GP.onAccent)
                    .padding(.horizontal, 20).padding(.vertical, 14)
                    .background(GP.accent, in: RoundedRectangle(cornerRadius: 20))
                    .padding(.horizontal).allowsHitTesting(false)
                    .transition(still ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .task(id: award) {
                        #if os(iOS)
                            UIAccessibility.post(notification: .announcement, argument: award)
                        #endif
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled { self.award = nil }
                    }
            }
        }
        .animation(still ? nil : .spring(duration: 0.45), value: award)
    }
}
