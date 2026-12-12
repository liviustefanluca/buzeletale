import SwiftUI

/// Song page: cover, facts, one take / practice / duel (real song only), leaderboard peek, where to listen.
struct TrackScreen: View {
    let trackId: String

    @Environment(PlayerState.self) private var state
    @EnvironmentObject private var duel: DuelSession
    @State private var playing: Song?
    @State private var practicing: Song?
    /// Set by "Încă o dată" at the end of a practice run: a new run opens once the old one has closed.
    @State private var practiceAgain = false
    @State private var board: [TakeItem] = []
    @State private var notify = false
    @State private var toast: String?
    @State private var appeared = false

    private var track: CatalogTrack? { Catalog.track(trackId) }
    /// The real song, when this track is playable and its files are on the phone.
    private var song: Song? { track?.songId.flatMap { Services.library.song(id: $0) } }

    var body: some View {
        if let track {
            content(track)
                .fullScreenCover(item: $playing, onDismiss: reload) { song in
                    Services.makeTakeFlow(song, .compete) { playing = nil }
                }
                .background {
                    // Second presenter for practice runs (one view can't host two covers reliably).
                    Color.clear.fullScreenCover(item: $practicing, onDismiss: practiceClosed) { song in
                        TakeFlowView(song: song, mode: .practice, onAgain: { practiceAgain = true }) {
                            practicing = nil
                        }
                    }
                }
                .onAppear { reload(); appeared = true }
        }
    }

    private func reload() {
        if let track { board = Catalog.leaderboard(for: track) }
    }

    private func practiceClosed() {
        guard practiceAgain, let song else { return }
        practiceAgain = false
        // Let the cover finish dismissing (and the camera let go) before the next run.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { practicing = song }
    }

    /// Duels run on Valuri Mari only.
    private static let duelSongId = "valuri-mari"

    private func content(_ t: CatalogTrack) -> some View {
        let album = Catalog.album(t.albumId)
        let artist = Catalog.artist(t.artistId)
        let colors = album?.colors ?? [Theme.pink, .black]
        return ScrollView {
            VStack(spacing: 22) {
                cover(t)
                    .scaleEffect(appeared ? 1 : 0.85)
                    .opacity(appeared ? 1 : 0)
                    .animation(.spring(response: 0.6, dampingFraction: 0.7), value: appeared)

                VStack(spacing: 8) {
                    if let peak = t.chart { ChartBadge(peak: peak) }
                    Text(t.title)
                        .font(Theme.display(34))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.6)
                    if let artist {
                        NavigationLink(value: Route.artist(artist.id)) {
                            Text(artist.name)
                                .font(Theme.body(17, weight: .heavy))
                                .foregroundStyle(Theme.pink)
                        }
                        .buttonStyle(.plain)
                    }
                    if let album {
                        Text(album.kind == .single ? Catalog.releaseText(album) : "din \(album.title) · \(Catalog.releaseText(album))")
                            .font(Theme.body(14, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }

                stats(t)
                playArea(t)
                leaderPeek(t)
                listenOn(t)
                howItWorks
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .background(alignment: .top) { TopGlow(colors: colors, height: 480) }
        .tabBarInset()
        .toast($toast)
    }

    @ViewBuilder
    private func cover(_ t: CatalogTrack) -> some View {
        if t.songId == "valuri-mari", let url = Bundle.main.url(forResource: "valuri-mari-bg", withExtension: "jpg"),
           let img = UIImage(contentsOfFile: url.path) {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
                .frame(width: 230, height: 230)
                .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    if let logoURL = Bundle.main.url(forResource: "valuri-mari-logo", withExtension: "png"),
                       let logo = UIImage(contentsOfFile: logoURL.path) {
                        Image(uiImage: logo).resizable().scaledToFit()
                            .frame(width: 64, height: 64)
                            .background(Circle().fill(.black))
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Theme.cyan, lineWidth: 2))
                            .offset(x: 12, y: 12)
                    }
                }
                .shadow(color: Theme.cyan.opacity(0.45), radius: 30)
        } else {
            AlbumCover(track: t, size: 230, corner: 34)
                .shadow(color: (Catalog.album(t.albumId)?.colors.first ?? Theme.pink).opacity(0.5), radius: 30)
        }
    }

    private func stats(_ t: CatalogTrack) -> some View {
        let clip = song.map { $0.takeEnd - $0.takeStart }
        return HStack(spacing: 0) {
            stat(Catalog.count(t.takes + board.filter(\.isReal).count), "duble", Theme.textPrimary)
            stat(Catalog.count(board.first?.score ?? t.topScore), "record", Theme.lime)
            if let clip {
                stat("0:\(String(format: "%02d", Int(clip.rounded())))", "de jucat", Theme.cyan)
            } else {
                stat(t.length > 0 ? Catalog.length(t.length) : "–", "durată", Theme.cyan)
            }
        }
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
    }

    private func stat(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(Theme.display(22)).foregroundStyle(color)
            Text(label).font(Theme.body(12, weight: .bold)).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func playArea(_ t: CatalogTrack) -> some View {
        if let song {
            VStack(spacing: 12) {
                Button { playing = song } label: {
                    PlayChoiceLabel(icon: "play.fill", title: "Joacă one take!",
                                    subtitle: "O singură încercare pentru clasament, ești gata?",
                                    style: .filled(Theme.pink))
                }
                .buttonStyle(HomeCardPressStyle())
                Button { practicing = song } label: {
                    PlayChoiceLabel(icon: "arrow.counterclockwise", title: "Exersează",
                                    subtitle: "Fără scor, de câte ori vrei tu.",
                                    style: .outlined(Theme.cyan))
                }
                .buttonStyle(HomeCardPressStyle())
                if song.id == Self.duelSongId {
                    Button { duel.openChallenge() } label: {
                        PlayChoiceLabel(icon: "bolt.fill", title: "Duel față în față",
                                        subtitle: "Provoacă pe cineva la un lip-sync battle",
                                        style: .outlined(Theme.lime),
                                        badge: duel.nearby.isEmpty ? nil : "\(duel.nearby.count) lângă tine")
                    }
                    .buttonStyle(HomeCardPressStyle())
                    // Re-advertises under the current @handle (it can change on first run or after sign-out).
                    .onAppear { duel.startDiscovery() }
                    .animation(.spring(response: 0.4, dampingFraction: 0.8), value: duel.nearby)
                }
            }
        } else if t.songId != nil {
            // Playable track whose licensed files are not on this device.
            Text("Piesa se descarcă pe telefonul de demo.")
                .font(Theme.body(15, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 18, weight: .black))
                        .foregroundStyle(Theme.lime)
                    Text("Vine curând pe BuzeleTale")
                        .font(Theme.body(17, weight: .black))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Toggle("", isOn: $notify)
                        .labelsHidden()
                        .tint(Theme.pink)
                        .onChange(of: notify) { _, on in if on { toast = "Te anunțăm când intră în joc 💋" } }
                }
                Text("Până atunci, încearcă piesa zilei.")
                    .font(Theme.body(14, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                NavigationLink(value: Route.track(Catalog.featured.id)) {
                    Label("Joacă \(Catalog.featured.title)", systemImage: "play.fill")
                }
                .buttonStyle(HomePrimaryButtonStyle())
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.surfaceHigh, lineWidth: 1))
        }
    }

    private func leaderPeek(_ t: CatalogTrack) -> some View {
        NavigationLink(value: Route.leaderboard(t.id)) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Clasament")
                        .font(Theme.display(20))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text("Vezi tot")
                        .font(Theme.body(15, weight: .heavy))
                        .foregroundStyle(Theme.pink)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .black))
                        .foregroundStyle(Theme.pink)
                }
                ForEach(Array(board.prefix(3).enumerated()), id: \.element.id) { i, e in
                    HStack(spacing: 12) {
                        Text("\(i + 1)")
                            .font(Theme.display(17))
                            .foregroundStyle(LeaderboardScreen.medal(i + 1))
                            .frame(width: 22)
                        HandleAvatar(handle: e.handle, size: 34)
                        Text(HomeFormat.handle(e.handle))
                            .font(Theme.body(15, weight: .heavy))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        Text(Catalog.count(e.score))
                            .font(Theme.body(16, weight: .black))
                            .foregroundStyle(Theme.lime)
                    }
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.surface))
        }
        .buttonStyle(HomeCardPressStyle())
    }

    private func listenOn(_ t: CatalogTrack) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ascultă piesa întreagă pe")
                .font(Theme.body(14, weight: .heavy))
                .foregroundStyle(Theme.textSecondary)
            ServiceRow { s in toast = "Deschidem „\(t.title)” în \(s.rawValue)…" }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var howItWorks: some View {
        HStack(spacing: 10) {
            step("1", "faţa", "Ține telefonul în fața ta")
            step("2", "music.mic", "Cântă din buze, fără sunet")
            step("3", "trophy.fill", "Scor pe fiecare cuvânt")
        }
    }

    private func step(_ n: String, _ icon: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            Group {
                if icon == "faţa" { Image(systemName: "faceid") } else { Image(systemName: icon) }
            }
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(Theme.cyan)
            Text(text)
                .font(Theme.body(12, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 96)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
    }
}

/// Per-song leaderboard: podium, ranks, pinned "you" row with a rematch.
struct LeaderboardScreen: View {
    let trackId: String

    @State private var board: [TakeItem] = []
    @State private var playing: Song?
    @State private var shown = false

    private var track: CatalogTrack? { Catalog.track(trackId) }
    private var me: String? { Services.profile.handle }
    private var myIndex: Int? { board.firstIndex { HomeFormat.isMine($0.handle, me) } }

    static func medal(_ rank: Int) -> Color {
        switch rank {
        case 1: Color(hex: "#FFD23D")
        case 2: Color(white: 0.82)
        case 3: Color(hex: "#E08A4A")
        default: Theme.textSecondary
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 4) {
                    Text("Clasament")
                        .font(Theme.display(34))
                        .foregroundStyle(Theme.textPrimary)
                    Text("\(track?.title ?? "") · \(Catalog.artist(track?.artistId ?? "")?.name ?? "")")
                        .font(Theme.body(15, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                }
                if board.count >= 3 { podium }
                VStack(spacing: 6) {
                    ForEach(Array(board.enumerated().dropFirst(3).prefix(17)), id: \.element.id) { i, e in
                        row(rank: i + 1, e)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) { pinned }
        .tabBarInset()
        .background(alignment: .top) { TopGlow(colors: [Color(hex: "#FFD23D"), Theme.pink]) }
        .fullScreenCover(item: $playing, onDismiss: reload) { song in
            Services.makeTakeFlow(song, .compete) { playing = nil }
        }
        .onAppear { reload() }
    }

    private func reload() {
        if let track { board = Catalog.leaderboard(for: track) }
        withAnimation(.spring(response: 0.7, dampingFraction: 0.7).delay(0.1)) { shown = true }
    }

    private var podium: some View {
        HStack(alignment: .bottom, spacing: 10) {
            podiumColumn(board[1], rank: 2, height: 96)
            podiumColumn(board[0], rank: 1, height: 132)
            podiumColumn(board[2], rank: 3, height: 76)
        }
    }

    private func podiumColumn(_ e: TakeItem, rank: Int, height: CGFloat) -> some View {
        NavigationLink(value: Route.player(LocalProfile.normalize(e.handle))) {
            VStack(spacing: 8) {
                if rank == 1 {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 22, weight: .black))
                        .foregroundStyle(Self.medal(1))
                        .shadow(color: Self.medal(1).opacity(0.8), radius: 10)
                }
                HandleAvatar(handle: e.handle, size: rank == 1 ? 68 : 54)
                    .overlay(Circle().stroke(Self.medal(rank), lineWidth: 3))
                Text(HomeFormat.handle(e.handle))
                    .font(Theme.body(13, weight: .heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(Catalog.count(e.score))
                    .font(Theme.display(17))
                    .foregroundStyle(Theme.lime)
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(LinearGradient(colors: [Self.medal(rank).opacity(0.5), Theme.surface], startPoint: .top, endPoint: .bottom))
                    Text("\(rank)")
                        .font(Theme.display(30))
                        .foregroundStyle(Self.medal(rank))
                        .padding(.top, 8)
                }
                .frame(height: shown ? height : 0)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func row(rank: Int, _ e: TakeItem) -> some View {
        let mine = HomeFormat.isMine(e.handle, me)
        return NavigationLink(value: Route.player(LocalProfile.normalize(e.handle))) {
            HStack(spacing: 12) {
                Text("\(rank)")
                    .font(Theme.body(15, weight: .heavy))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 26)
                HandleAvatar(handle: e.handle, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(HomeFormat.handle(e.handle) + (mine ? " (tu)" : ""))
                        .font(Theme.body(15, weight: .heavy))
                        .foregroundStyle(mine ? Theme.pink : Theme.textPrimary)
                        .lineLimit(1)
                    Text("sincron \(HomeFormat.percent(e.accuracy)) · \(Catalog.ago(e.date))")
                        .font(Theme.body(12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text(Catalog.count(e.score))
                    .font(Theme.body(16, weight: .black))
                    .foregroundStyle(Theme.lime)
            }
            .padding(.horizontal, 12)
            .frame(height: 58)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(mine ? Theme.pink.opacity(0.12) : Theme.surface))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var pinned: some View {
        let song = track?.songId.flatMap { Services.library.song(id: $0) }
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let i = myIndex {
                    Text("Locul tău: \(i + 1)")
                        .font(Theme.body(16, weight: .black))
                        .foregroundStyle(Theme.textPrimary)
                    Text(i < 10 ? "Ești în top 10!" : "−\(Catalog.count(max(0, board[min(9, board.count - 1)].score - board[i].score))) până la top 10")
                        .font(Theme.body(13, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    Text("Încă nu ești în clasament")
                        .font(Theme.body(15, weight: .black))
                        .foregroundStyle(Theme.textPrimary)
                    Text(song == nil ? "Piesa intră curând în joc." : "O dublă și intri.")
                        .font(Theme.body(13, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer()
            if let song {
                Button { playing = song } label: {
                    Label(myIndex == nil ? "Joacă" : "Revanșă", systemImage: "play.fill")
                        .font(Theme.body(16, weight: .black))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .frame(height: 46)
                        .background(Capsule().fill(Theme.pink).shadow(color: Theme.pink.opacity(0.6), radius: 12))
                }
                .buttonStyle(HomeCardPressStyle())
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.ultraThinMaterial))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.pink.opacity(0.5), lineWidth: 1))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

/// One of the song page's play choices: icon, title and a line under it.
private struct PlayChoiceLabel: View {
    enum Style {
        case filled(Color)
        case outlined(Color)
    }

    let icon: String
    let title: String
    let subtitle: String
    let style: Style
    var badge: String? = nil

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .black))
                .foregroundStyle(accent)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.body(filled ? 20 : 18, weight: .black))
                    .foregroundStyle(accent)
                Text(subtitle)
                    .font(Theme.body(13, weight: .bold))
                    .foregroundStyle(filled ? .white.opacity(0.85) : Theme.textSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 8)
            if let badge {
                Text(badge)
                    .font(Theme.body(12, weight: .black))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Capsule().fill(Theme.cyan))
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, minHeight: filled ? 72 : 64, alignment: .leading)
        .background(background)
    }

    private var filled: Bool {
        if case .filled = style { return true }
        return false
    }

    private var accent: Color {
        switch style {
        case .filled: .white
        case .outlined(let c): c
        }
    }

    @ViewBuilder
    private var background: some View {
        switch style {
        case .filled(let c):
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(c)
                .shadow(color: c.opacity(0.7), radius: 22)
        case .outlined(let c):
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(c.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(c, lineWidth: 1.5))
        }
    }
}
