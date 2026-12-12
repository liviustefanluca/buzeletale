import SwiftUI

/// What a song card shows, computed when the list loads or the user comes back to it.
struct HomeSongSummary: Identifiable {
    var song: Song
    var leader: LeaderboardEntry?
    var myBest: LeaderboardEntry?
    var hasReference: Bool
    var id: String { song.id }

    init(song: Song, myHandle: String?) {
        self.song = song
        let entries = Services.leaderboard.entries(songId: song.id)
        leader = entries.first
        myBest = entries.first { HomeFormat.isMine($0.handle, myHandle) }
        hasReference = Services.references.reference(songId: song.id) != nil
    }
}

/// Root screen: wordmark, handle chip, song cards.
struct HomeView: View {
    @Environment(AuthSession.self) private var auth
    @State private var summaries: [HomeSongSummary] = []
    @State private var handle: String? = Services.profile.handle
    @State private var showHandleSheet = false
    @State private var showAccountMenu = false
    @State private var path: [Song] = []

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Theme.background.ignoresSafeArea()
                backgroundGlow

                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        header
                        songsSection
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 40)
                }
                .scrollIndicators(.hidden)
                .refreshable { reload(rescan: true) }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Song.self) { song in
                SongDetailView(song: song)
            }
        }
        .onAppear {
            reload(rescan: false)
        }
        .onChange(of: path) { _, newPath in
            if newPath.isEmpty { reload(rescan: false) }
        }
        .sheet(isPresented: $showHandleSheet) {
            HandleSheet(initial: handle) { newHandle in
                Services.profile.handle = newHandle
                handle = Services.profile.handle
                showHandleSheet = false
                reload(rescan: false)
            }
            .presentationDetents([.large])
            .presentationBackground(Theme.background)
            .interactiveDismissDisabled(handle == nil)
        }
    }

    // MARK: Sections

    private var backgroundGlow: some View {
        GeometryReader { geo in
            Circle()
                .fill(Theme.pink.opacity(0.22))
                .frame(width: geo.size.width * 1.1)
                .blur(radius: 90)
                .offset(x: -geo.size.width * 0.35, y: -geo.size.width * 0.75)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text("BuzeleTale")
                    .font(Theme.display(44))
                    .foregroundStyle(Theme.pink)
                    .shadow(color: Theme.pink.opacity(0.65), radius: 16)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("O singură dublă. Fără reluări.")
                    .font(Theme.body(17, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 12)
            handleChip
        }
        .padding(.top, 8)
    }

    private var handleChip: some View {
        Button {
            if handle == nil { showHandleSheet = true } else { showAccountMenu = true }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: handle == nil ? "person.crop.circle.badge.plus" : "person.crop.circle.fill")
                    .font(.system(size: 15, weight: .bold))
                Text(handle.map(HomeFormat.handle) ?? "Intră")
                    .font(Theme.body(15, weight: .heavy))
                    .lineLimit(1)
            }
            .foregroundStyle(handle == nil ? Theme.background : Theme.textPrimary)
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(Capsule().fill(handle == nil ? Theme.pink : Theme.surfaceHigh))
            .overlay(Capsule().stroke(Theme.pink.opacity(handle == nil ? 0 : 0.5), lineWidth: 1))
        }
        .buttonStyle(.plain)
        // Sign-out returns to the auth screen, so the demo can replay it without reinstalling.
        .confirmationDialog(handle.map(HomeFormat.handle) ?? "Contul tău", isPresented: $showAccountMenu, titleVisibility: .visible) {
            Button("Schimbă numele") { showHandleSheet = true }
            Button("Deconectează-te", role: .destructive) { auth.signOut() }
            Button("Anulează", role: .cancel) {}
        }
        .padding(.top, 10)
        .accessibilityLabel(handle.map { "Schimbă numele \(HomeFormat.handle($0))" } ?? "Intră")
    }

    @ViewBuilder
    private var songsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HomeSectionTitle(text: "ALEGE PIESA")
            if summaries.isEmpty {
                emptyState
            } else {
                ForEach(summaries) { summary in
                    NavigationLink(value: summary.song) {
                        HomeSongCard(summary: summary)
                    }
                    .buttonStyle(HomeCardPressStyle())
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "music.note.list")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.pink)
            Text("Nicio piesă încă")
                .font(Theme.body(20, weight: .heavy))
                .foregroundStyle(Theme.textPrimary)
            Text("Pune piesa.m4a și piesa.lrc în folderul Songs al aplicației (Finder sau Fișiere), apoi trage în jos ca să reîncarci.")
                .font(Theme.body(15, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.surface))
    }

    // MARK: Data

    private func reload(rescan: Bool) {
        if rescan, let library = Services.library as? SongLibrary {
            library.reload()
        }
        handle = Services.profile.handle
        let me = handle
        summaries = Services.library.allSongs()
            .filter { Self.visibleSongIds?.contains($0.id) ?? true }
            .map { HomeSongSummary(song: $0, myHandle: me) }
    }

    /// When set, the Home list shows only these songs (the event build shows "Valuri Mari" alone).
    /// nil shows every song.
    static let visibleSongIds: Set<String>? = ["valuri-mari"]
}

/// One song in the Home list.
struct HomeSongCard: View {
    let summary: HomeSongSummary

    private var song: Song { summary.song }
    private var color: Color { Color(hex: song.coverHex) }

    var body: some View {
        HStack(spacing: 16) {
            HomeCoverTile(song: song, size: 88)

            VStack(alignment: .leading, spacing: 5) {
                Text(song.title)
                    .font(Theme.body(19, weight: .heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(song.artist)
                    .font(Theme.body(14, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)

                leaderLine
                    .padding(.top, 2)

                HStack(spacing: 6) {
                    if let best = summary.myBest {
                        Text("Tu: \(HomeFormat.score(best.score))")
                            .font(Theme.body(13, weight: .bold))
                            .foregroundStyle(Theme.pink)
                    }
                    if summary.hasReference {
                        HomeBadge(text: "REFERINȚĂ", color: Theme.cyan, systemImage: "waveform")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 15, weight: .heavy))
                .foregroundStyle(color.opacity(0.8))
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(LinearGradient(colors: [color.opacity(0.13), Theme.surface],
                                     startPoint: .leading, endPoint: .trailing))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(color.opacity(0.28), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    @ViewBuilder
    private var leaderLine: some View {
        if let leader = summary.leader {
            HStack(spacing: 4) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color(hex: "#FFD23D"))
                Text("#1: \(HomeFormat.handle(leader.handle)) · \(HomeFormat.score(leader.score))")
                    .font(Theme.body(13, weight: .bold))
                    .foregroundStyle(Theme.lime)
                    .lineLimit(1)
            }
        } else {
            Text("Fii primul")
                .font(Theme.body(13, weight: .heavy))
                .foregroundStyle(Theme.lime)
        }
    }
}

/// Slight press-down for the song cards.
struct HomeCardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
