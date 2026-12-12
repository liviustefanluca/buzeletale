import AVFoundation
import SwiftUI

@main
struct StudioApp: App {
    @State private var session = StudioSession.shared

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .preferredColorScheme(.dark)
        }
    }
}

/// Mock session: nothing leaves the device.
@Observable
final class StudioSession {
    static let shared = StudioSession()

    var signedIn = false
    var published: [Song] = []
    var period: Period = .days30
    var thanked: Set<String> = ["buzatul"]
    var reposted: Set<String> = []
    var submitted: Set<String> = []
    var notifyTop = true
    var weeklyReport = true

    /// Public profile, kept on the device.
    var profile = ArtistProfile.load() { didSet { profile.save() } }
    var profilePhoto: UIImage? = ArtistProfile.loadPhoto() { didSet { ArtistProfile.savePhoto(profilePhoto) } }
    /// Releases created by publishing a snippet, and covers chosen at publish time (by release id).
    var extraReleases: [Release] = []
    var covers: [String: UIImage] = [:]

    /// The artist's photo: the one they set, else the label's photo, else nil (initials).
    var artistPhoto: UIImage? { profilePhoto ?? LicensedMedia.image("artist-motans") }

    func publish(_ song: Song, release: Release? = nil, cover: UIImage? = nil) {
        if let release {
            extraReleases.removeAll { $0.id == release.id }
            extraReleases.insert(release, at: 0)
        }
        if let cover { covers[song.releaseId] = cover }
        published.removeAll { $0.id == song.id }
        published.insert(song, at: 0)
    }
}

struct RootView: View {
    @Environment(StudioSession.self) private var session

    var body: some View {
        ZStack {
            if session.signedIn {
                MainTabs().transition(.opacity)
            } else {
                SignInView().transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: session.signedIn)
    }
}

enum StudioTab: CaseIterable {
    case stats, songs, fans, account

    var title: String {
        switch self {
        case .stats: "Statistici"
        case .songs: "Piese"
        case .fans: "Fani"
        case .account: "Cont"
        }
    }

    var icon: String {
        switch self {
        case .stats: "chart.bar.fill"
        case .songs: "music.note"
        case .fans: "person.2"
        case .account: "person"
        }
    }
}

struct MainTabs: View {
    @State private var tab: StudioTab = .stats
    @State private var statsPath: [String] = []
    @State private var songsPath: [String] = []

    private var showBar: Bool {
        switch tab {
        case .stats: statsPath.isEmpty
        case .songs: songsPath.isEmpty
        default: true
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ST.stage.ignoresSafeArea()
            switch tab {
            case .stats:
                NavigationStack(path: $statsPath) {
                    DashboardView(openSong: { statsPath.append($0) }, openFans: { tab = .fans })
                        .songDestination()
                }
            case .songs:
                NavigationStack(path: $songsPath) {
                    CatalogView(openSong: { songsPath.append($0) })
                        .songDestination()
                }
            case .fans:
                FansView()
            case .account:
                AccountView()
            }
            if showBar {
                StudioTabBar(tab: $tab)
                    .padding(.bottom, 4)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.25), value: showBar)
    }
}

private extension View {
    func songDestination() -> some View {
        self
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                if let song = Catalog.song(id) {
                    SongInsightsView(song: song)
                }
            }
    }
}

struct StudioTabBar: View {
    @Binding var tab: StudioTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(StudioTab.allCases, id: \.self) { t in
                let on = t == tab
                Button {
                    tab = t
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.icon)
                            .font(.system(size: 19, weight: .bold))
                            .frame(height: 24)
                        Text(t.title).font(ST.font(11, on ? .black : .heavy))
                    }
                    .foregroundStyle(on ? ST.cyan : ST.dim)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 62)
        .background(Capsule().fill(ST.surfaceHigh.opacity(0.92)))
        .overlay(Capsule().stroke(ST.line, lineWidth: 1))
        .padding(.horizontal, ST.gutter)
        .background(alignment: .top) {
            // Fade the content under the bar, down past the home indicator.
            LinearGradient(stops: [.init(color: .clear, location: 0),
                                   .init(color: .black.opacity(0.92), location: 0.18),
                                   .init(color: .black, location: 0.42)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 220)
                .offset(y: -40)
                .allowsHitTesting(false)
        }
    }
}

/// Keep the edge-swipe back gesture while the navigation bar is hidden.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}
