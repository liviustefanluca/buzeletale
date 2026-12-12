import SwiftUI

/// Artist page: hero, follow, search in their songs, top songs, albums with dates, top fan.
struct ArtistScreen: View {
    let artistId: String

    @Environment(PlayerState.self) private var state
    @State private var toast: String?

    private var artist: CatalogArtist? { Catalog.artist(artistId) }

    var body: some View {
        if let artist {
            content(artist)
        } else {
            Text("Artist negăsit").foregroundStyle(Theme.textSecondary)
        }
    }

    private func content(_ a: CatalogArtist) -> some View {
        let tracks = Catalog.tracks(of: a.id)
        let albums = Catalog.albums(of: a.id)
        let fanKey = "artist:\(a.id)"
        return ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                hero(a)
                HStack(spacing: 10) {
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { state.toggleFollow(fanKey) }
                    } label: {
                        Label(state.isFollowing(fanKey) ? "Urmărești" : "Urmărește",
                              systemImage: state.isFollowing(fanKey) ? "checkmark" : "plus")
                            .font(Theme.body(16, weight: .black))
                            .foregroundStyle(state.isFollowing(fanKey) ? Theme.textPrimary : .white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(Capsule().fill(state.isFollowing(fanKey) ? Theme.surfaceHigh : Theme.pink))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(HomeCardPressStyle())
                    .sensoryFeedback(.success, trigger: state.isFollowing(fanKey))

                    if let top = tracks.first {
                        NavigationLink(value: Route.track(top.id)) {
                            Label("Joacă hitul", systemImage: "play.fill")
                                .font(Theme.body(16, weight: .black))
                                .foregroundStyle(Theme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .overlay(Capsule().stroke(Theme.surfaceHigh, lineWidth: 1.5))
                        }
                        .buttonStyle(HomeCardPressStyle())
                    }
                }
                .padding(.horizontal, 20)

                NavigationLink(value: Route.artistSongs(a.id, album: nil)) {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 16, weight: .black))
                        Text("Caută în cele \(tracks.count) piese")
                            .font(Theme.body(16, weight: .bold))
                        Spacer()
                    }
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 16)
                    .frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.surfaceHigh, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)

                VStack(alignment: .leading, spacing: 4) {
                    SectionHeader(title: "Populare") {
                        NavigationLink("Toate \(tracks.count)", value: Route.artistSongs(a.id, album: nil))
                    }
                    ForEach(Array(tracks.prefix(5).enumerated()), id: \.element.id) { i, t in
                        NavigationLink(value: Route.track(t.id)) {
                            TrackRow(track: t, number: i + 1, subtitle: albumLine(t))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)

                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Albume și single-uri")
                        .padding(.horizontal, 20)
                    ScrollView(.horizontal) {
                        HStack(spacing: 14) {
                            ForEach(albums) { al in
                                NavigationLink(value: Route.artistSongs(a.id, album: al.id)) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        AlbumCover(album: al, size: 140)
                                        Text(al.title)
                                            .font(Theme.body(15, weight: .black))
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(1)
                                        Text(Catalog.releaseText(al))
                                            .font(Theme.body(12, weight: .semibold))
                                            .foregroundStyle(Theme.textSecondary)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 140, alignment: .leading)
                                }
                                .buttonStyle(HomeCardPressStyle())
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .scrollIndicators(.hidden)
                }

                listenOn(a)
                topFan(a)
            }
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .tabBarInset()
        .toast($toast)
    }

    private func albumLine(_ t: CatalogTrack) -> String {
        guard let al = Catalog.album(t.albumId) else { return "" }
        return "\(al.title) · \(Catalog.year(al)) · \(Catalog.count(t.takes)) duble"
    }

    private func hero(_ a: CatalogArtist) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let photo = a.photo {
                // Full-bleed artist photo; the overlay keeps the filled image from widening the hero.
                Color.clear
                    .overlay { Image(uiImage: photo).resizable().scaledToFill() }
                    .clipped()
                LinearGradient(colors: [a.colors[0].opacity(0.35), .clear], startPoint: .top, endPoint: .center)
                    .blendMode(.screen)
            } else {
                LinearGradient(colors: [a.colors[0], a.colors[1], .black], startPoint: .top, endPoint: .bottom)
                Text(a.initials)
                    .font(Theme.display(220))
                    .foregroundStyle(.white.opacity(0.08))
                    .offset(x: 150, y: -40)
            }
            LinearGradient(colors: [.clear, .black.opacity(0.6), .black], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label("Artist verificat", systemImage: "checkmark.seal.fill")
                        .font(Theme.body(13, weight: .heavy))
                        .foregroundStyle(Theme.cyan)
                    if !a.emaWins.isEmpty {
                        Text("MTV EMA · Best Romanian Act\(a.emaWins.count > 1 ? " ×\(a.emaWins.count)" : "")")
                            .font(Theme.body(12, weight: .black))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(Capsule().fill(Color(hex: "#FFD23D")))
                    }
                }
                Text(a.name)
                    .font(Theme.display(46))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .shadow(color: a.colors[0].opacity(0.7), radius: 18)
                Text("\(a.origin) · \(a.genre)")
                    .font(Theme.body(14, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
                Text("\(Catalog.count(a.fans)) fani · \(Catalog.count(a.takes)) duble pe BuzeleTale")
                    .font(Theme.body(14, weight: .heavy))
                    .foregroundStyle(Theme.lime)
            }
            .padding(20)
        }
        .frame(height: 360)
    }

    private func listenOn(_ a: CatalogArtist) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ascultă \(a.name) pe")
                .font(Theme.body(14, weight: .heavy))
                .foregroundStyle(Theme.textSecondary)
            ServiceRow { s in toast = "Deschidem \(s.rawValue)…" }
        }
        .padding(.horizontal, 20)
    }

    private func topFan(_ a: CatalogArtist) -> some View {
        let fan = Catalog.players[Int(Catalog.stableSeed(a.id) % UInt64(Catalog.players.count))]
        return NavigationLink(value: Route.player(fan.id)) {
            HStack(spacing: 14) {
                HandleAvatar(handle: fan.handle, size: 50)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 14, weight: .black))
                            .foregroundStyle(Color(hex: "#FFD23D"))
                            .offset(x: 4, y: -6)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text("FANUL NR. 1")
                        .font(Theme.body(11, weight: .black))
                        .tracking(1.2)
                        .foregroundStyle(Color(hex: "#FFD23D"))
                    Text(HomeFormat.handle(fan.handle))
                        .font(Theme.body(17, weight: .black))
                        .foregroundStyle(Theme.textPrimary)
                    Text("\(fan.publicTakes) duble pe piesele lui \(a.name)")
                        .font(Theme.body(13, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .black))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
        }
        .buttonStyle(HomeCardPressStyle())
        .padding(.horizontal, 20)
    }
}

/// All of an artist's songs, grouped by album (newest first) with cover and release date, searchable.
struct ArtistSongsScreen: View {
    let artistId: String
    var initialAlbum: String?

    @State private var query = ""
    @State private var album: String?
    @FocusState private var focused: Bool

    init(artistId: String, initialAlbum: String?) {
        self.artistId = artistId
        self.initialAlbum = initialAlbum
        _album = State(initialValue: initialAlbum)
    }

    var body: some View {
        let a = Catalog.artist(artistId)
        let albums = Catalog.albums(of: artistId)
        let q = Catalog.fold(query)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(a?.name ?? "")
                        .font(Theme.body(15, weight: .heavy))
                        .foregroundStyle(Theme.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Toate piesele")
                            .font(Theme.display(34))
                            .foregroundStyle(Theme.textPrimary)
                        Text("\(Catalog.tracks(of: artistId).count)")
                            .font(Theme.display(34))
                            .foregroundStyle(Theme.pink)
                    }
                }

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .black))
                        .foregroundStyle(focused ? Theme.pink : Theme.textSecondary)
                    TextField("", text: $query, prompt: Text("Caută în piesele lui \(a?.name ?? "")").foregroundStyle(Theme.textSecondary.opacity(0.7)))
                        .font(Theme.body(16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .focused($focused)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(focused ? Theme.pink : Theme.surfaceHigh, lineWidth: 1))

                if albums.count > 1 {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            FilterChip(title: "Toate", selected: album == nil, tint: .white) { album = nil }
                            ForEach(albums) { al in
                                FilterChip(title: al.title, selected: album == al.id) { album = al.id }
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .scrollIndicators(.hidden)
                    .padding(.horizontal, -20)
                }

                ForEach(albums.filter { album == nil || $0.id == album }) { al in
                    let tracks = Catalog.tracks(inAlbum: al.id).filter { q.isEmpty || Catalog.fold($0.title).contains(q) }
                    if !tracks.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 14) {
                                AlbumCover(album: al, size: 72)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(al.title)
                                        .font(Theme.display(20))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    Text(al.released == nil ? al.kind.rawValue : "\(al.kind.rawValue) · apărut \(Catalog.releaseText(al).components(separatedBy: " · ").last ?? "")")
                                        .font(Theme.body(14, weight: .bold))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                            }
                            .padding(.bottom, 4)
                            ForEach(Array(tracks.enumerated()), id: \.element.id) { i, t in
                                NavigationLink(value: Route.track(t.id)) {
                                    TrackRow(track: t, number: i + 1, showCover: false,
                                             subtitle: [t.length > 0 ? Catalog.length(t.length) : nil, "\(Catalog.count(t.takes)) duble"]
                                                .compactMap { $0 }.joined(separator: " · "))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 8)
                        .transition(.opacity)
                    }
                }

                if !q.isEmpty && Catalog.tracks(of: artistId).allSatisfy({ !Catalog.fold($0.title).contains(q) }) {
                    Text("Nicio piesă cu „\(query)”.")
                        .font(Theme.body(16, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 30)
                }
            }
            .padding(.horizontal, 20)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: album)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: query)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .tabBarInset()
    }
}
