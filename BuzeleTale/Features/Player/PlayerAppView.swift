import SwiftUI

/// The signed-in player app: five tabs, each with its own navigation stack, under a floating bar.
/// Acasă · Caută · lips (kiss + sound) · Duble · Profil.
struct PlayerAppView: View {
    enum Tab: Hashable { case home, search, takes, profile }

    @State private var state = PlayerState()
    @State private var tab: Tab = .home
    @State private var paths: [Tab: [Route]] = [:]
    @State private var searchFocusTick = 0
    @State private var topInset: CGFloat = 0
    @StateObject private var duel = DuelSession()
    @State private var thanks = ThanksInbox()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                stack(.home) { HomeScreen() }
                    .opacity(tab == .home ? 1 : 0)
                stack(.search) { SearchScreen(focusTick: searchFocusTick) }
                    .opacity(tab == .search ? 1 : 0)
                stack(.takes) { TakesScreen() }
                    .opacity(tab == .takes ? 1 : 0)
                stack(.profile) { MyProfileScreen() }
                    .opacity(tab == .profile ? 1 : 0)
            }
            // Thank-you videos from BT Studio: banner tap plays it, the Home bell lists them.
            .fullScreenCover(item: Bindable(thanks).playing) { ThanksPlayerView(message: $0) }
            .sheet(isPresented: Bindable(thanks).showList) {
                ThanksInboxSheet()
                    .environment(thanks)
                    .presentationDetents([.medium, .large])
                    .presentationBackground(Theme.background)
            }

            // Scrolled content fades out under the status bar instead of colliding with the clock.
            LinearGradient(colors: [Theme.background, Theme.background.opacity(0.85), Theme.background.opacity(0)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: topInset + 8)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            PlayerTabBar(tab: tab) { selected in
                if selected == tab {
                    // Second tap pops to the tab's root, like every music app.
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { paths[selected] = [] }
                    if selected == .search { searchFocusTick += 1 }
                } else {
                    tab = selected
                    if selected == .search && (paths[.search] ?? []).isEmpty { searchFocusTick += 1 }
                }
            }
        }
        .overlay(alignment: .top) {
            if let m = thanks.banner {
                ThanksBanner(message: m, open: { thanks.open(m) }, dismiss: { thanks.dismissBanner() })
                    .padding(.horizontal, 10)
                    .padding(.top, 2)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { topInset = $0 }
        .environment(state)
        .environment(thanks)
        .environmentObject(duel)
        // Duels: pick, wait, incoming challenge, battle and results all live in one cover.
        .fullScreenCover(isPresented: Binding(get: { duel.stage != .idle }, set: { shown in
            if !shown { duel.dismissFailure() }
        })) {
            DuelRootView(duel: duel)
                .presentationBackground(.clear)
        }
        .onAppear {
            duel.startDiscovery()
            FanBridge.publish(handle: Services.profile.handle)
            thanks.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                duel.startDiscovery()
                thanks.refresh()
            case .background: duel.stopDiscovery()
            default: break
            }
        }
        .environment(\.openProfileTab) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { tab = .profile }
        }
        .background(Theme.background.ignoresSafeArea())
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private func stack<Root: View>(_ t: Tab, @ViewBuilder root: () -> Root) -> some View {
        NavigationStack(path: Binding(get: { paths[t] ?? [] }, set: { paths[t] = $0 })) {
            root()
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Route.self) { RouteView(route: $0).pushedScreen() }
        }
        .allowsHitTesting(tab == t)
    }
}

/// Floating glass bar with the lips in the middle.
struct PlayerTabBar: View {
    let tab: PlayerAppView.Tab
    var select: (PlayerAppView.Tab) -> Void

    var body: some View {
        HStack(spacing: 0) {
            item(.home, "house.fill", "Acasă")
            item(.search, "magnifyingglass", "Caută")
            LipsTabButton()
                .frame(maxWidth: .infinity)
            item(.takes, "video.fill", "Duble")
            item(.profile, "person.fill", "Profil")
        }
        .padding(.horizontal, 6)
        .frame(height: 66)
        // Outline sits behind the content so it never crosses the raised lips button.
        .background(Capsule().stroke(Theme.surfaceHigh, lineWidth: 1))
        .background(Capsule().fill(.ultraThinMaterial))
        .background(Capsule().fill(Theme.surface.opacity(0.75)))
        .shadow(color: .black.opacity(0.6), radius: 20, y: 8)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    private func item(_ t: PlayerAppView.Tab, _ icon: String, _ title: String) -> some View {
        let on = tab == t
        return Button { select(t) } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .bold))
                    .symbolEffect(.bounce, value: on)
                Text(title)
                    .font(Theme.body(11, weight: on ? .black : .bold))
            }
            .foregroundStyle(on ? Theme.pink : Theme.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The middle button: blows a kiss with the splash sound, a pop of hearts and a haptic. Nothing else.
struct LipsTabButton: View {
    @State private var kissStart: Date?
    @State private var kisses = 0

    var body: some View {
        Button {
            kisses += 1
            kissStart = .now
            KissSound.shared.play()
        } label: {
            TimelineView(.animation(paused: kissStart == nil)) { tl in
                let t = kissStart.map { tl.date.timeIntervalSince($0) } ?? 10
                let pucker = t < 0.3 ? sin(t / 0.3 * .pi / 2) : max(0, exp(-(t - 0.3) * 9) * cos((t - 0.3) * 20))
                let pop = t < 1.2 ? max(0, 1 - t / 1.2) : 0
                ZStack {
                    Circle()
                        .fill(Theme.pink)
                        .frame(width: 58, height: 58)
                        .shadow(color: Theme.pink.opacity(0.6 + 0.4 * pop), radius: 14 + 14 * pop)
                        .scaleEffect(1 + 0.12 * pucker)
                    LipsLogo(pose: LipsPose(pucker: pucker, open: t > 0.3 && t < 0.6 ? 0.4 : 0), color: .white, glow: 0.3)
                        .frame(width: 36)
                        .scaleEffect(1 + 0.25 * pucker)
                        .rotationEffect(.degrees(-8 * pucker))
                    // Hearts float up after the smack.
                    ForEach(0..<6, id: \.self) { i in
                        let u = t - 0.3
                        let a = Double(i) / 6 * .pi - .pi
                        Image(systemName: "heart.fill")
                            .font(.system(size: 10 + CGFloat(i % 3) * 3, weight: .black))
                            .foregroundStyle(i % 2 == 0 ? Theme.pink : .white)
                            .offset(x: cos(a) * 46 * min(1, max(0, u) * 2.5), y: sin(a) * 40 * min(1, max(0, u) * 2.5) - 30 * max(0, u))
                            .opacity(u > 0 && u < 0.9 ? 1 - u / 0.9 : 0)
                    }
                }
            }
            .frame(width: 70, height: 70)
            .offset(y: -10)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .heavy), trigger: kisses)
        .accessibilityLabel("Trimite un pupic")
        .task(id: kisses) {
            try? await Task.sleep(for: .seconds(1.4))
            if !Task.isCancelled { kissStart = nil }
        }
    }
}

extension EnvironmentValues {
    /// Switches the player app to the Profile tab (the Home handle chip uses it).
    @Entry var openProfileTab: () -> Void = {}
}
