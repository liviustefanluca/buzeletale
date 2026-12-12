import AVFoundation
import Observation
import SwiftUI

// Shared state, navigation and small views for the player app.

// MARK: State

/// What the player changes in the app: who they follow, which takes are private, recent searches.
/// Saved in UserDefaults so it survives relaunch; sign-out keeps it (like the handle).
@MainActor
@Observable
final class PlayerState {
    private(set) var following: Set<String>
    private(set) var privateTakes: Set<String>
    private(set) var publicTakes: Set<String>
    private(set) var recentSearches: [String]

    @ObservationIgnored private let defaults = UserDefaults.standard

    init() {
        following = Set(defaults.stringArray(forKey: "player.following") ?? ["regina.pupicilor", "mwah.master"])
        privateTakes = Set(defaults.stringArray(forKey: "player.privateTakes") ?? [])
        publicTakes = Set(defaults.stringArray(forKey: "player.publicTakes") ?? [])
        recentSearches = defaults.stringArray(forKey: "player.recentSearches") ?? ["INNA", "Valuri Mari", "Rampampam"]
    }

    func isFollowing(_ id: String) -> Bool { following.contains(id) }

    func toggleFollow(_ id: String) {
        if following.contains(id) { following.remove(id) } else { following.insert(id) }
        defaults.set(Array(following), forKey: "player.following")
    }

    func isPublic(_ take: TakeItem) -> Bool {
        if take.isPractice { return false }
        if privateTakes.contains(take.id) { return false }
        if publicTakes.contains(take.id) { return true }
        return take.isPublic
    }

    func setPublic(_ take: TakeItem, _ on: Bool) {
        privateTakes.remove(take.id); publicTakes.remove(take.id)
        if on != take.isPublic { if on { publicTakes.insert(take.id) } else { privateTakes.insert(take.id) } }
        defaults.set(Array(privateTakes), forKey: "player.privateTakes")
        defaults.set(Array(publicTakes), forKey: "player.publicTakes")
    }

    func remember(search: String) {
        let s = search.trimmingCharacters(in: .whitespaces)
        guard s.count > 1 else { return }
        recentSearches.removeAll { Catalog.fold($0) == Catalog.fold(s) }
        recentSearches.insert(s, at: 0)
        recentSearches = Array(recentSearches.prefix(6))
        defaults.set(recentSearches, forKey: "player.recentSearches")
    }

    func clearSearches() {
        recentSearches = []
        defaults.set(recentSearches, forKey: "player.recentSearches")
    }
}

// MARK: Navigation

enum Route: Hashable {
    case artist(String)
    case artistSongs(String, album: String?)
    case track(String)
    case leaderboard(String)
    case player(String)
    case settings
}

struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .artist(let id): ArtistScreen(artistId: id)
        case .artistSongs(let id, let album): ArtistSongsScreen(artistId: id, initialAlbum: album)
        case .track(let id): TrackScreen(trackId: id)
        case .leaderboard(let id): LeaderboardScreen(trackId: id)
        case .player(let id): PlayerProfileScreen(playerId: id)
        case .settings: SettingsScreen()
        }
    }
}

extension View {
    /// Pushed screens: transparent bar, pink back chevron, swipe-back kept.
    func pushedScreen() -> some View {
        self
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .background(Theme.background.ignoresSafeArea())
    }

    /// Room under the floating tab bar.
    func tabBarInset() -> some View {
        safeAreaInset(edge: .bottom) { Color.clear.frame(height: 92) }
    }
}

// MARK: Covers and avatars

/// Album cover drawn from the album's colors, title set on it like a sleeve. No real artwork.
struct AlbumCover: View {
    let colors: [Color]
    var title: String = ""
    var size: CGFloat = 64
    var corner: CGFloat? = nil
    /// Official cover art when it is in this build; otherwise the cover is drawn from `colors`.
    var art: UIImage? = nil

    init(album: CatalogAlbum, size: CGFloat = 64, corner: CGFloat? = nil) {
        colors = album.colors; title = album.title; self.size = size; self.corner = corner
        art = LicensedArt.cover(albumId: album.id)
    }

    init(track: CatalogTrack, size: CGFloat = 64, corner: CGFloat? = nil) {
        let album = Catalog.album(track.albumId)
        colors = album?.colors ?? [Theme.pink, .black]; title = album?.title ?? track.title
        self.size = size; self.corner = corner
        art = LicensedArt.cover(albumId: track.albumId)
    }

    var body: some View {
        let r = corner ?? size * 0.22
        if let art {
            Image(uiImage: art)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
        } else {
            drawn(r)
        }
    }

    private func drawn(_ r: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .fill(LinearGradient(colors: [colors[0], colors.count > 1 ? colors[1] : .black, .black],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            // Soft disc, like light on vinyl.
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.28), .clear], center: .center, startRadius: 0, endRadius: size * 0.5))
                .frame(width: size * 0.9)
                .offset(x: size * 0.35, y: -size * 0.45)
            if size >= 44 {
                Text(title.uppercased())
                    .font(.system(size: max(8, size * 0.13), weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    // One-word titles stay on one line and shrink, so "HEARTBREAKER" never splits mid-word.
                    .lineLimit(title.contains(" ") ? 2 : 1)
                    .minimumScaleFactor(0.45)
                    .padding(size * 0.1)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
    }
}

struct Avatar: View {
    let text: String
    let colors: [Color]
    var size: CGFloat = 44
    var ring: Color? = nil

    var body: some View {
        Text(String(text.prefix(text.count <= 2 ? 2 : 1)).uppercased())
            .font(Theme.display(size * 0.38))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay {
                if let ring {
                    Circle().stroke(ring, lineWidth: size * 0.05).padding(-size * 0.07)
                        .shadow(color: ring.opacity(0.6), radius: size * 0.2)
                }
            }
    }
}

extension CatalogArtist {
    var initials: String {
        let parts = name.replacingOccurrences(of: "The ", with: "").split(separator: " ")
        return parts.prefix(2).compactMap(\.first).map(String.init).joined()
    }

    /// Spotify artist photo, used with Global Records' permission for the event.
    /// Lives in Resources/Artists/Licensed (gitignored), so it is nil on a clean clone and callers fall back to initials.
    @MainActor var photo: UIImage? { ArtistPhotos.image(for: id) }
}

@MainActor
enum ArtistPhotos {
    static func image(for artistId: String) -> UIImage? { LicensedArt.image(named: "artist-\(artistId)") }
}

/// Label artwork bundled from the gitignored `Licensed/` folders (artist photos, album covers).
/// Cached; returns nil when the file is not in this build, so every caller keeps a drawn fallback.
@MainActor
enum LicensedArt {
    private static var cache: [String: UIImage] = [:]
    private static var missing: Set<String> = []

    static func image(named name: String) -> UIImage? {
        if let hit = cache[name] { return hit }
        if missing.contains(name) { return nil }
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg"),
              let image = UIImage(contentsOfFile: url.path) else {
            missing.insert(name)
            return nil
        }
        cache[name] = image
        return image
    }

    /// Official cover for an album, from Resources/Covers/Licensed/cover-<albumId>.jpg.
    static func cover(albumId: String) -> UIImage? { image(named: "cover-\(albumId)") }
}

/// Round artist photo, or the initials avatar when the photo is not on this build.
struct ArtistAvatar: View {
    let artist: CatalogArtist
    var size: CGFloat = 44
    var ring: Color? = nil

    var body: some View {
        if let photo = artist.photo {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 1))
                .overlay {
                    if let ring {
                        Circle().stroke(ring, lineWidth: size * 0.05).padding(-size * 0.07)
                            .shadow(color: ring.opacity(0.6), radius: size * 0.2)
                    }
                }
        } else {
            Avatar(text: artist.initials, colors: artist.colors, size: size, ring: ring)
        }
    }
}

/// Avatar for any handle: catalog players keep their colors, others get a stable pick.
struct HandleAvatar: View {
    let handle: String
    var size: CGFloat = 40

    var body: some View {
        let n = LocalProfile.normalize(handle)
        let colors = Catalog.player(n)?.colors ?? Self.palette[Int(Catalog.stableSeed(n) % UInt64(Self.palette.count))]
        Avatar(text: n.isEmpty ? "?" : n, colors: colors, size: size)
    }

    private static let palette: [[Color]] = [
        [Theme.pink, Color(hex: "#6A0026")], [Theme.cyan, Color(hex: "#0B4A66")],
        [Theme.lime, Color(hex: "#1F3300")], [Color(hex: "#FFD23D"), Color(hex: "#FF5A36")],
        [Color(hex: "#B9A6FF"), Color(hex: "#1A1240")],
    ]
}

// MARK: Text bits

struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(Theme.display(22))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            trailing
                .font(Theme.body(15, weight: .heavy))
                .foregroundStyle(Theme.pink)
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String) { self.init(title: title) { EmptyView() } }
}

/// "#3 UK Singles Chart" pill. Only shown where the peak is real.
struct ChartBadge: View {
    let peak: ChartPeak

    var body: some View {
        HStack(spacing: 4) {
            Text("#\(peak.position)").font(Theme.body(12, weight: .black))
            Text(peak.chart).font(Theme.body(11, weight: .heavy))
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Capsule().fill(Color(hex: "#FFD23D")))
        .fixedSize()
    }
}

/// Streaming service chip in the service's own color. Text only, no logos.
struct ServiceChip: View {
    enum Service: String, CaseIterable, Identifiable {
        case spotify = "Spotify", appleMusic = "Apple Music", youtubeMusic = "YouTube Music"
        var id: String { rawValue }
        var color: Color {
            switch self {
            case .spotify: Color(hex: "#1DB954")
            case .appleMusic: Color(hex: "#FA243C")
            case .youtubeMusic: Color(hex: "#FF0000")
            }
        }
        var symbol: String {
            switch self {
            case .spotify: "waveform"
            case .appleMusic: "music.note"
            case .youtubeMusic: "play.fill"
            }
        }
    }

    let service: Service
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: service.symbol)
                    .font(.system(size: 11, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(service.color))
                Text(service.rawValue)
                    .font(Theme.body(13, weight: .heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.leading, 6)
            .padding(.trailing, 12)
            .frame(height: 34)
            .background(Capsule().fill(Theme.surfaceHigh))
            .overlay(Capsule().stroke(service.color.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(HomeCardPressStyle())
    }
}

/// Filter chip used on Search, Artist songs and Duble.
struct FilterChip: View {
    let title: String
    let selected: Bool
    var tint: Color = Theme.pink
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.body(14, weight: selected ? .black : .heavy))
                .lineLimit(1)
                .foregroundStyle(selected ? (tint == Theme.pink ? Color.white : Color.black) : Theme.textPrimary)
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(Capsule().fill(selected ? tint : Theme.surfaceHigh))
                .shadow(color: selected ? tint.opacity(0.5) : .clear, radius: 10)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: selected)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: selected)
    }
}

// MARK: Rows

/// Song row: optional rank, cover or number, title, artist or album line, trailing score or play.
struct TrackRow: View {
    let track: CatalogTrack
    var number: Int? = nil
    var showCover = true
    var subtitle: String? = nil

    var body: some View {
        HStack(spacing: 14) {
            if let number {
                Text("\(number)")
                    .font(Theme.body(15, weight: .heavy))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 22)
            }
            if showCover { AlbumCover(track: track, size: 48, corner: 12) }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(track.title)
                        .font(Theme.body(16, weight: .black))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if track.songId != nil { PlayableDot() }
                }
                Text(subtitle ?? defaultSubtitle)
                    .font(Theme.body(13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(Catalog.count(track.topScore))
                .font(Theme.body(15, weight: .black))
                .foregroundStyle(Theme.lime)
                .frame(width: 60, alignment: .trailing)
        }
        .frame(minHeight: 58)
        .contentShape(Rectangle())
    }

    private var defaultSubtitle: String {
        let artist = Catalog.artist(track.artistId)?.name ?? ""
        return "\(artist) · \(Catalog.count(track.takes)) duble"
    }
}

/// Lime dot meaning "you can play this one now".
struct PlayableDot: View {
    var body: some View {
        Text("JOACĂ")
            .font(Theme.body(10, weight: .black))
            .foregroundStyle(.black)
            .padding(.horizontal, 6)
            .frame(height: 17)
            .background(Capsule().fill(Theme.lime))
            .fixedSize()
    }
}

/// Take tile for grids: cover colors, score, title, visibility tag.
struct TakeTile: View {
    let take: TakeItem
    var showHandle = false
    var height: CGFloat = 170

    var body: some View {
        let track = Catalog.track(take.trackId)
        let colors = track.flatMap { Catalog.album($0.albumId)?.colors } ?? [Theme.pink, .black]
        let art = track.flatMap { LicensedArt.cover(albumId: $0.albumId) }
        ZStack(alignment: .bottomLeading) {
            if let art {
                // Cover fills the tile; the overlay keeps the filled image from widening the grid cell.
                Color.clear
                    .overlay { Image(uiImage: art).resizable().scaledToFill() }
                    .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            } else {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [colors[0], colors.count > 1 ? colors[1] : .black],
                                         startPoint: .top, endPoint: .bottom))
            }
            LipsLogo(color: .white, glow: 0)
                .frame(width: 46)
                .opacity(art == nil ? 0.16 : 0.3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 2) {
                Text(take.isPractice ? "exersare" : Catalog.count(take.score))
                    .font(Theme.display(take.isPractice ? 15 : 19))
                    .foregroundStyle(.white)
                Text(showHandle ? HomeFormat.handle(take.handle) : (track?.title ?? ""))
                    .font(Theme.body(11, weight: .heavy))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
            .padding(10)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: Feedback

/// Floating toast at the top: `.toast($message)`.
struct ToastModifier: ViewModifier {
    @Binding var message: String?

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let message {
                Text(message)
                    .font(Theme.body(15, weight: .heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Theme.surfaceHigh))
                    .overlay(Capsule().stroke(Theme.pink.opacity(0.6), lineWidth: 1))
                    .shadow(color: Theme.pink.opacity(0.4), radius: 14)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: message) {
                        try? await Task.sleep(for: .seconds(2))
                        withAnimation { self.message = nil }
                    }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: message)
    }
}

extension View {
    func toast(_ message: Binding<String?>) -> some View { modifier(ToastModifier(message: message)) }
}

/// The splash kiss, replayed by the lips button in the tab bar.
@MainActor
final class KissSound {
    static let shared = KissSound()
    private var player: AVAudioPlayer?

    func play() {
        if player == nil, let url = Bundle.main.url(forResource: "splash-smooch", withExtension: "m4a") {
            player = try? AVAudioPlayer(contentsOf: url)
            player?.prepareToPlay()
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        player?.currentTime = 0
        player?.play()
    }
}

/// Soft colored glow behind the top of a screen.
struct TopGlow: View {
    var colors: [Color] = [Theme.pink]
    var height: CGFloat = 420

    var body: some View {
        LinearGradient(colors: [colors[0].opacity(0.35), (colors.count > 1 ? colors[1] : colors[0]).opacity(0.12), .clear],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: height)
            .frame(maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

/// Spotify / Apple Music / YouTube Music chips in a row that scrolls past the screen edge.
struct ServiceRow: View {
    var onOpen: (ServiceChip.Service) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(ServiceChip.Service.allCases) { s in
                    ServiceChip(service: s) { onOpen(s) }
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -20)
    }
}
