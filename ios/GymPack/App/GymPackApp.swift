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
                    if scene != .active {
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
                VStack(spacing: 22) {
                    Rocket(color: GP.flame).frame(height: 100)
                    ProgressView("Åpner GymPack …")
                }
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

struct MainTabs: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        @Bindable var state = store
        TabView(selection: $state.tab) {
            NavigationStack { HomeView() }.tabItem { Label("Raketten", systemImage: "moon.stars.fill") }.tag(
                AppTab.home)
            NavigationStack { WorkoutsView() }.tabItem { Label("Økter", systemImage: "figure.run") }.tag(
                AppTab.training)
            NavigationStack { MealsView() }.tabItem { Label("Middag", systemImage: "fork.knife") }.tag(AppTab.meals)
            NavigationStack { BodyView() }.tabItem { Label("Kropp", systemImage: "heart.text.square.fill") }.tag(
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
    }
}
