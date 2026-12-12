import SwiftUI

/// My profile: stats, my public takes, and the feed from the players I follow.
struct MyProfileScreen: View {
    @Environment(PlayerState.self) private var state
    @Environment(AuthSession.self) private var auth
    @State private var takes: [TakeItem] = []
    @State private var handle: String? = Services.profile.handle

    var body: some View {
        let publicTakes = takes.filter { state.isPublic($0) }
        let best = takes.filter { !$0.isPractice }.max { $0.score < $1.score }
        ScrollView {
            VStack(spacing: 22) {
                HStack {
                    Spacer()
                    NavigationLink(value: Route.settings) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 42, height: 42)
                            .background(Circle().fill(Theme.surfaceHigh))
                    }
                    .buttonStyle(.plain)
                }
                ProfileHeader(handle: handle ?? "eu",
                              subtitle: [auth.provider.map { "Conectat cu \($0.title)" }, best.map { "record \(Catalog.count($0.score))" }]
                                .compactMap { $0 }.joined(separator: " · "),
                              ring: Theme.pink,
                              stats: [("\(takes.filter { !$0.isPractice }.count)", "duble"),
                                      (Catalog.count(1204), "urmăritori"),
                                      ("\(state.following.filter { !$0.hasPrefix("artist:") }.count)", "urmărești")])

                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Dublele mele publice") {
                        Text("\(publicTakes.count)")
                    }
                    TakeGrid(takes: publicTakes, showHandle: false)
                    if publicTakes.isEmpty {
                        Text("Nicio dublă publică încă. Le faci publice din Duble.")
                            .font(Theme.body(14, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                FollowingFeed()
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .tabBarInset()
        .background(alignment: .top) { TopGlow(colors: [Theme.pink, Theme.cyan]) }
        .onAppear {
            handle = Services.profile.handle
            takes = Catalog.myTakes(handle: handle)
        }
    }
}

/// Another player's profile: follow, challenge, public takes only.
struct PlayerProfileScreen: View {
    let playerId: String

    @Environment(PlayerState.self) private var state
    @EnvironmentObject private var duel: DuelSession
    @State private var toast: String?

    /// Leaderboard handles that are not in the catalog still get a believable profile.
    private var player: CatalogPlayer {
        Catalog.player(playerId) ?? CatalogPlayer(id: playerId, city: "România", colors: [Theme.pink, Theme.cyan],
                                                  publicTakes: 12, followers: 214, following: 48)
    }

    var body: some View {
        let p = player
        let following = state.isFollowing(p.id)
        let isMe = HomeFormat.isMine(p.handle, Services.profile.handle)
        ScrollView {
            VStack(spacing: 22) {
                ProfileHeader(handle: p.handle, subtitle: p.city, ring: p.colors[0],
                              stats: [("\(p.publicTakes)", "duble publice"),
                                      (Catalog.count(p.followers + (following ? 1 : 0)), "urmăritori"),
                                      ("\(p.following)", "urmărește")])

                if !isMe {
                    HStack(spacing: 10) {
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.65)) { state.toggleFollow(p.id) }
                            if !following { toast = "Îi vezi dublele publice în profilul tău" }
                        } label: {
                            Label(following ? "Urmărești" : "Urmărește", systemImage: following ? "checkmark" : "plus")
                                .font(Theme.body(17, weight: .black))
                                .foregroundStyle(following ? Theme.textPrimary : .white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(Capsule().fill(following ? Theme.surfaceHigh : Theme.pink)
                                    .shadow(color: following ? .clear : Theme.pink.opacity(0.55), radius: 16))
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(HomeCardPressStyle())
                        .sensoryFeedback(.success, trigger: following)

                        Button { duel.openChallenge() } label: {
                            Label("Provoacă", systemImage: "bolt.fill")
                                .font(Theme.body(17, weight: .black))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(Capsule().fill(Theme.cyan)
                                    .shadow(color: Theme.cyan.opacity(0.5), radius: 14))
                        }
                        .buttonStyle(HomeCardPressStyle())
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Duble publice")
                    TakeGrid(takes: Catalog.publicTakes(of: p), showHandle: false)
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .tabBarInset()
        .background(alignment: .top) { TopGlow(colors: p.colors) }
        .toast($toast)
    }
}

struct ProfileHeader: View {
    let handle: String
    let subtitle: String
    let ring: Color
    let stats: [(String, String)]

    var body: some View {
        VStack(spacing: 12) {
            HandleAvatar(handle: handle, size: 96)
                .overlay(Circle().stroke(ring, lineWidth: 3).padding(-6))
                .shadow(color: ring.opacity(0.55), radius: 22)
            Text(HomeFormat.handle(handle))
                .font(Theme.display(30))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(Theme.body(14, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: 8) {
                ForEach(stats, id: \.1) { s in
                    VStack(spacing: 2) {
                        Text(s.0).font(Theme.display(22)).foregroundStyle(Theme.textPrimary)
                        Text(s.1).font(Theme.body(12, weight: .bold)).foregroundStyle(Theme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
                }
            }
        }
    }
}

/// Three-column grid of take tiles that open the song.
struct TakeGrid: View {
    let takes: [TakeItem]
    var showHandle: Bool

    var body: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
        LazyVGrid(columns: cols, spacing: 8) {
            ForEach(takes) { t in
                NavigationLink(value: Route.track(t.trackId)) {
                    TakeTile(take: t, showHandle: showHandle)
                }
                .buttonStyle(HomeCardPressStyle())
            }
        }
    }
}

/// "De la cei urmăriți": newest public takes from followed players.
struct FollowingFeed: View {
    @Environment(PlayerState.self) private var state

    var body: some View {
        let feed = Catalog.feed(following: state.following)
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "De la cei urmăriți")
            if feed.isEmpty {
                Text("Urmărește jucători din clasamente ca să le vezi dublele aici.")
                    .font(Theme.body(14, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(feed.prefix(6)) { t in
                let track = Catalog.track(t.trackId)
                HStack(spacing: 12) {
                    NavigationLink(value: Route.player(LocalProfile.normalize(t.handle))) {
                        HandleAvatar(handle: t.handle, size: 42)
                    }
                    .buttonStyle(.plain)
                    NavigationLink(value: Route.track(t.trackId)) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(HomeFormat.handle(t.handle))
                                    .font(Theme.body(15, weight: .black))
                                    .foregroundStyle(Theme.textPrimary)
                                Text("\(track?.title ?? "") · \(Catalog.ago(t.date))")
                                    .font(Theme.body(13, weight: .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(Catalog.count(t.score))
                                .font(Theme.body(16, weight: .black))
                                .foregroundStyle(Theme.lime)
                            if let track { AlbumCover(track: track, size: 44, corner: 10) }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
            }
        }
    }
}
