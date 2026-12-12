import SwiftUI

/// Acasă: wordmark and account chip, the song of the day (the real one), artists, trending, Hot 100 hits.
struct HomeScreen: View {
    @State private var appeared = false

    private var featured: CatalogTrack { Catalog.featured }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                header
                    .rise(appeared, 0)
                hero
                    .rise(appeared, 0.06)
                DuelCard()
                    .rise(appeared, 0.09)
                artistsRow
                    .rise(appeared, 0.12)
                trending
                    .rise(appeared, 0.18)
                hot100
                    .rise(appeared, 0.24)
                discover
                    .rise(appeared, 0.30)
            }
            .padding(.top, 8)
        }
        .scrollIndicators(.hidden)
        .tabBarInset()
        .background(alignment: .top) { TopGlow(colors: [Theme.pink, Theme.cyan]) }
        .background(Theme.background.ignoresSafeArea())
        .onAppear { appeared = true }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                Wordmark(size: 30)
                LabelMark(height: 18)
            }
            Spacer(minLength: 12)
            AccountChip()
        }
        .padding(.horizontal, 20)
    }

    // MARK: Hero: the song of the day

    private var hero: some View {
        NavigationLink(value: Route.track(featured.id)) {
            ZStack(alignment: .bottomLeading) {
                heroBackground
                LinearGradient(colors: [.clear, .black.opacity(0.35), .black.opacity(0.92)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text("PIESA ZILEI")
                            .font(Theme.body(12, weight: .black))
                            .tracking(1.5)
                            .foregroundStyle(.black)
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(Capsule().fill(Theme.lime))
                        Text("LIVE LA HACKSTAGE")
                            .font(Theme.body(12, weight: .black))
                            .tracking(1.5)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(Capsule().fill(.white.opacity(0.18)))
                    }
                    Text(featured.title)
                        .font(Theme.display(40))
                        .foregroundStyle(.white)
                        .shadow(color: Theme.cyan.opacity(0.6), radius: 14)
                    Text("The Motans · \(Catalog.count(featured.takes)) duble · record \(Catalog.count(featured.topScore))")
                        .font(Theme.body(15, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                        Text("Joacă acum")
                    }
                    .font(Theme.body(17, weight: .black))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .frame(height: 48)
                    .background(Capsule().fill(Theme.pink).shadow(color: Theme.pink.opacity(0.7), radius: 16))
                    .padding(.top, 4)
                }
                .padding(20)
            }
            .frame(height: 340)
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(Theme.cyan.opacity(0.35), lineWidth: 1))
            .shadow(color: Theme.cyan.opacity(0.25), radius: 24)
        }
        .buttonStyle(HomeCardPressStyle())
        .padding(.horizontal, 20)
    }

    /// The band's own photo when the licensed files are on this phone, else the album colors.
    @ViewBuilder
    private var heroBackground: some View {
        if let url = Bundle.main.url(forResource: "valuri-mari-bg", withExtension: "jpg"),
           let image = UIImage(contentsOfFile: url.path) {
            // Overlay on a clear view so the filled photo cannot widen the card.
            Color.clear
                .overlay {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
                .clipped()
        } else {
            AlbumCover(track: featured, size: 400, corner: 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Artists

    private var artistsRow: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Artiști")
                .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                HStack(spacing: 16) {
                    ForEach(Catalog.artists) { a in
                        NavigationLink(value: Route.artist(a.id)) {
                            VStack(spacing: 8) {
                                ArtistAvatar(artist: a, size: 76, ring: a.colors[0])
                                Text(a.name)
                                    .font(Theme.body(13, weight: .heavy))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                            }
                            .frame(width: 84)
                        }
                        .buttonStyle(HomeCardPressStyle())
                    }
                }
                .padding(.horizontal, 20)
                // Room for the glowing rings.
                .padding(.vertical, 10)
            }
            // Let the ring glow spill past the row instead of ending on a hard edge.
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
        }
    }

    // MARK: Trending

    private var trending: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "În trend pe BuzeleTale")
            ForEach(Array(Catalog.trending.prefix(6).enumerated()), id: \.element.id) { i, t in
                NavigationLink(value: Route.track(t.id)) {
                    TrackRow(track: t, number: i + 1)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
    }

    // MARK: International charts

    private var hot100: some View {
        trackRail(title: "Din România în topurile lumii",
                  tracks: Catalog.chartHits) { t in
            if let peak = t.chart { ChartBadge(peak: peak) }
        }
    }

    // MARK: Discover: new Global Records artists

    private var discover: some View {
        trackRail(title: "Descoperă",
                  tracks: Catalog.discover) { t in
            NewBadge(track: t)
        }
    }

    /// A row of big album covers with title, artist and a badge under each.
    private func trackRail<Badge: View>(title: String, tracks: [CatalogTrack],
                                        @ViewBuilder badge: @escaping (CatalogTrack) -> Badge) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: title)
                .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(tracks) { t in
                        NavigationLink(value: Route.track(t.id)) {
                            VStack(alignment: .leading, spacing: 6) {
                                AlbumCover(track: t, size: 200)
                                Text(t.title)
                                    .font(Theme.body(15, weight: .black))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Text(Catalog.artist(t.artistId)?.name ?? "")
                                    .font(Theme.body(13, weight: .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                                badge(t)
                            }
                            .frame(width: 200, alignment: .leading)
                        }
                        .buttonStyle(HomeCardPressStyle())
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// Lime "NOU" chip with the release year, for tracks in Descoperă.
private struct NewBadge: View {
    let track: CatalogTrack

    var body: some View {
        HStack(spacing: 4) {
            Text("NOU").font(Theme.body(12, weight: .black))
            if let album = Catalog.album(track.albumId) {
                Text(Catalog.year(album)).font(Theme.body(11, weight: .heavy))
            }
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Capsule().fill(Theme.lime))
        .fixedSize()
    }
}

/// Handle chip with the account menu. Sign-out returns to the sign-in screen, so the demo can replay it.
struct AccountChip: View {
    @Environment(AuthSession.self) private var auth
    @State private var handle: String? = Services.profile.handle
    @Environment(\.openProfileTab) private var openProfileTab
    @State private var showRename = false

    /// Tap opens the Profile tab. Long-press keeps the rename / sign-out menu, the on-stage replay hook.
    var body: some View {
        Button { openProfileTab() } label: {
            HStack(spacing: 8) {
                HandleAvatar(handle: handle ?? "eu", size: 26)
                Text(handle.map(HomeFormat.handle) ?? "Contul tău")
                    .font(Theme.body(15, weight: .heavy))
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(.leading, 6)
            .padding(.trailing, 14)
            .frame(height: 38)
            .background(Capsule().fill(Theme.surfaceHigh))
            .overlay(Capsule().stroke(Theme.pink.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { showRename = true } label: { Label("Schimbă numele", systemImage: "pencil") }
            Button(role: .destructive) { auth.signOut() } label: {
                Label("Deconectează-te", systemImage: "rectangle.portrait.and.arrow.right")
            }
        }
        .sheet(isPresented: $showRename) {
            HandleSheet(initial: handle) { newHandle in
                Services.profile.handle = newHandle
                handle = Services.profile.handle
                showRename = false
            }
            .presentationDetents([.large])
            .presentationBackground(Theme.background)
        }
        .onAppear { handle = Services.profile.handle }
    }
}

extension View {
    /// Staggered rise-in the first time a screen appears.
    func rise(_ shown: Bool, _ delay: Double) -> some View {
        self
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 24)
            .animation(.spring(response: 0.55, dampingFraction: 0.82).delay(delay), value: shown)
    }
}

/// Home entry to a live duel with a nearby phone.
private struct DuelCard: View {
    @EnvironmentObject private var duel: DuelSession

    var body: some View {
        Button { duel.openChallenge() } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(Theme.lime).frame(width: 50, height: 50)
                        .shadow(color: Theme.lime.opacity(0.6), radius: 12)
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 22, weight: .black))
                        .foregroundStyle(.black)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Duel față în față")
                        .font(Theme.body(19, weight: .black))
                        .foregroundStyle(.white)
                    Text(duel.nearby.isEmpty
                         ? "Provoacă pe cineva de lângă tine"
                         : "\(duel.nearby.count == 1 ? "@\(duel.nearby[0].handle) e" : "\(duel.nearby.count) jucători sunt") lângă tine")
                        .font(Theme.body(14, weight: .bold))
                        .foregroundStyle(duel.nearby.isEmpty ? Theme.textSecondary : Theme.cyan)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text("Provoacă")
                    .font(Theme.body(15, weight: .black))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Capsule().fill(Theme.cyan))
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(LinearGradient(colors: [Theme.cyan.opacity(0.7), Theme.pink.opacity(0.7)],
                                       startPoint: .leading, endPoint: .trailing), lineWidth: 1.5))
        }
        .buttonStyle(HomeCardPressStyle())
        .padding(.horizontal, 20)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: duel.nearby)
        // Re-advertises under the current @handle (it can change on first run or after sign-out).
        .onAppear { duel.startDiscovery() }
    }
}
