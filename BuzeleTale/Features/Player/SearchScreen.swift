import SwiftUI

/// Caută: one search across artists, songs, albums and players, with a top result like a music app.
struct SearchScreen: View {
    var focusTick: Int

    @Environment(PlayerState.self) private var state
    @State private var query = ""
    @State private var scope: Catalog.SearchScope = .all
    @FocusState private var focused: Bool

    private var results: Catalog.SearchResults { Catalog.search(query, scope: scope) }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            scopes
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        recent
                        browse
                    } else if results.isEmpty {
                        empty
                    } else {
                        if let top = results.top { topResult(top) }
                        if !results.hits.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                if scope == .all { SectionHeader(title: "Rezultate") }
                                ForEach(results.hits) { hit in row(hit) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: query)
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: scope)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
        .tabBarInset()
        .background(Theme.background.ignoresSafeArea())
        .onChange(of: focusTick) { focused = true }
    }

    // MARK: Bar

    private var searchBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .black))
                    .foregroundStyle(focused ? Theme.pink : Theme.textSecondary)
                TextField("", text: $query, prompt: Text("Artiști, piese, albume, jucători").foregroundStyle(Theme.textSecondary.opacity(0.7)))
                    .font(Theme.body(17, weight: .heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .focused($focused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { state.remember(search: query) }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(focused ? Theme.pink : Theme.surfaceHigh, lineWidth: focused ? 1.5 : 1))
            .shadow(color: Theme.pink.opacity(focused ? 0.35 : 0), radius: 12)
            .animation(.easeOut(duration: 0.2), value: focused)

            if focused {
                Button("Anulează") { focused = false; query = "" }
                    .font(Theme.body(15, weight: .heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: focused)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var scopes: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Catalog.SearchScope.allCases) { s in
                    FilterChip(title: s.rawValue, selected: scope == s) { scope = s }
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .padding(.bottom, 12)
    }

    // MARK: Empty query

    @ViewBuilder
    private var recent: some View {
        if !state.recentSearches.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Căutări recente") {
                    Button("Șterge") { withAnimation { state.clearSearches() } }
                }
                ForEach(state.recentSearches, id: \.self) { s in
                    Button { query = s } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(Theme.textSecondary)
                            Text(s)
                                .font(Theme.body(16, weight: .bold))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            Image(systemName: "arrow.up.left")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .frame(height: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// Big colored tiles per artist, like browse categories.
    private var browse: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Răsfoiește")
            let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
            LazyVGrid(columns: cols, spacing: 12) {
                ForEach(Catalog.artists) { a in
                    NavigationLink(value: Route.artist(a.id)) {
                        ZStack(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(LinearGradient(colors: a.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                            Text(a.name)
                                .font(Theme.display(18))
                                .foregroundStyle(.white)
                                .padding(12)
                            ArtistAvatar(artist: a, size: 64)
                                .shadow(color: .black.opacity(0.45), radius: 8, x: -2, y: 2)
                                .rotationEffect(.degrees(18))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                                .offset(x: 10, y: 10)
                        }
                        .frame(height: 96)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(HomeCardPressStyle())
                }
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 10) {
            LipsLogo(color: Theme.surfaceHigh, glow: 0).frame(width: 90)
            Text("Nimic pentru „\(query)”")
                .font(Theme.body(17, weight: .heavy))
                .foregroundStyle(Theme.textPrimary)
            Text("Încearcă un artist sau o piesă.")
                .font(Theme.body(15, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    // MARK: Results

    private func route(_ hit: Catalog.SearchHit) -> Route {
        switch hit {
        case .artist(let a): .artist(a.id)
        case .track(let t): .track(t.id)
        case .album(let al): .artistSongs(al.artistId, album: al.id)
        case .player(let p): .player(p.id)
        }
    }

    private func topResult(_ hit: Catalog.SearchHit) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Rezultatul de top")
            NavigationLink(value: route(hit)) {
                HStack(spacing: 16) {
                    art(hit, size: 84)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title(hit))
                            .font(Theme.display(24))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                        Text(kind(hit))
                            .font(Theme.body(12, weight: .heavy))
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(Capsule().fill(.white.opacity(0.1)))
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "play.fill")
                        .font(.system(size: 18, weight: .black))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(Theme.pink).shadow(color: Theme.pink.opacity(0.6), radius: 12))
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(LinearGradient(colors: [Theme.pink.opacity(0.22), Theme.surface], startPoint: .topLeading, endPoint: .bottomTrailing))
                )
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.surfaceHigh, lineWidth: 1))
            }
            .buttonStyle(HomeCardPressStyle())
            .simultaneousGesture(TapGesture().onEnded { state.remember(search: query) })
        }
    }

    private func row(_ hit: Catalog.SearchHit) -> some View {
        NavigationLink(value: route(hit)) {
            HStack(spacing: 14) {
                art(hit, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(hit))
                        .font(Theme.body(16, weight: .black))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text(detail(hit))
                        .font(Theme.body(13, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .black))
                    .foregroundStyle(Theme.textSecondary.opacity(0.6))
            }
            .frame(height: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { state.remember(search: query) })
    }

    @ViewBuilder
    private func art(_ hit: Catalog.SearchHit, size: CGFloat) -> some View {
        switch hit {
        case .artist(let a): ArtistAvatar(artist: a, size: size)
        case .track(let t): AlbumCover(track: t, size: size, corner: size * 0.2)
        case .album(let al): AlbumCover(album: al, size: size, corner: size * 0.2)
        case .player(let p): HandleAvatar(handle: p.handle, size: size)
        }
    }

    private func title(_ hit: Catalog.SearchHit) -> String {
        switch hit {
        case .artist(let a): a.name
        case .track(let t): t.title
        case .album(let al): al.title
        case .player(let p): HomeFormat.handle(p.handle)
        }
    }

    private func kind(_ hit: Catalog.SearchHit) -> String {
        switch hit {
        case .artist(let a): "Artist · \(Catalog.tracks(of: a.id).count) piese"
        case .track(let t): "Piesă · \(Catalog.artist(t.artistId)?.name ?? "")"
        case .album(let al): "\(al.kind.rawValue) · \(Catalog.artist(al.artistId)?.name ?? "")"
        case .player(let p): "Jucător · \(p.city)"
        }
    }

    private func detail(_ hit: Catalog.SearchHit) -> String {
        switch hit {
        case .artist(let a): "Artist · \(a.genre)"
        case .track(let t): "Piesă · \(Catalog.artist(t.artistId)?.name ?? "")"
        case .album(let al): "\(Catalog.releaseText(al)) · \(Catalog.artist(al.artistId)?.name ?? "")"
        case .player(let p): "Jucător · \(p.publicTakes) duble publice"
        }
    }
}
