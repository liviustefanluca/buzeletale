import AVFoundation
import SwiftUI

private let roRelative: RelativeDateTimeFormatter = {
    let f = RelativeDateTimeFormatter()
    f.locale = Locale(identifier: "ro_RO")
    f.unitsStyle = .full
    return f
}()

private extension FanBridge.Message {
    @MainActor var artist: CatalogArtist? { Catalog.artist(artistId) }
    var ago: String {
        Date.now.timeIntervalSince(sentAt) < 60 ? "acum" : roRelative.localizedString(for: sentAt, relativeTo: .now)
    }
}

// MARK: - Notification banner

/// Drops in from the top like a system notification: app mark, the artist, "tap to watch".
/// Tap opens the video, a swipe up dismisses it.
struct ThanksBanner: View {
    let message: FanBridge.Message
    var open: () -> Void
    var dismiss: () -> Void
    @State private var drag: CGFloat = 0

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.pink)
                LipsLogo(color: .white, glow: 0.2).frame(width: 26)
            }
            .frame(width: 40, height: 40)
            .shadow(color: Theme.pink.opacity(0.6), radius: 10)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("BUZELETALE").font(Theme.body(12, weight: .black)).tracking(1.2)
                        .foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    Text(message.ago).font(Theme.body(12, weight: .bold)).foregroundStyle(.white.opacity(0.6))
                }
                Text("\(message.artistName) ți-au trimis un video 💌")
                    .font(Theme.body(15, weight: .black)).foregroundStyle(.white).lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text("Mulțumesc că ești fanul nr. 1! Apasă să-l vezi.")
                    .font(Theme.body(14, weight: .semibold)).foregroundStyle(.white.opacity(0.75)).lineLimit(2)
            }
            if let artist = message.artist {
                ArtistAvatar(artist: artist, size: 44, ring: Theme.pink)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "play.fill").font(.system(size: 9, weight: .black)).foregroundStyle(.white)
                            .frame(width: 18, height: 18).background(Circle().fill(Theme.pink))
                            .offset(x: 3, y: 3)
                    }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.ultraThinMaterial))
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.surface.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Theme.pink.opacity(0.45), lineWidth: 1))
        .shadow(color: .black.opacity(0.55), radius: 24, y: 10)
        .shadow(color: Theme.pink.opacity(0.25), radius: 30)
        .offset(y: min(0, drag))
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .gesture(DragGesture()
            .onChanged { drag = $0.translation.height }
            .onEnded { v in
                if v.translation.height < -30 { dismiss() } else { withAnimation(.spring) { drag = 0 } }
            })
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Bell on Home

/// Shows once an artist has sent something; pink badge for unopened videos.
struct ThanksBell: View {
    @Environment(ThanksInbox.self) private var inbox

    var body: some View {
        if !inbox.messages.isEmpty {
            Button { inbox.showList = true } label: {
                Image(systemName: "bell.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .symbolEffect(.wiggle, options: .repeat(2), value: inbox.unseenCount)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Theme.surfaceHigh))
                    .overlay(alignment: .topTrailing) {
                        if inbox.unseenCount > 0 {
                            Text("\(inbox.unseenCount)")
                                .font(Theme.body(11, weight: .black)).foregroundStyle(.white)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(Circle().fill(Theme.pink))
                                .shadow(color: Theme.pink, radius: 6)
                                .offset(x: 4, y: -4)
                                .transition(.scale)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mesaje de la artiști")
            .transition(.scale.combined(with: .opacity))
        }
    }
}

// MARK: - Inbox list

struct ThanksInboxSheet: View {
    @Environment(ThanksInbox.self) private var inbox
    @Environment(\.dismiss) private var dismiss
    @State private var playing: FanBridge.Message?

    var body: some View {
        NavigationStack {
            List {
                ForEach(inbox.messages) { m in
                    Button {
                        inbox.markSeen(m)
                        playing = m
                    } label: { row(m) }
                    .listRowBackground(Theme.background)
                    .listRowSeparatorTint(Theme.surfaceHigh)
                    .swipeActions {
                        Button(role: .destructive) { inbox.delete(m) } label: { Label("Șterge", systemImage: "trash") }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Mesaje de la artiști")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gata") { dismiss() }.font(Theme.body(16, weight: .black)).tint(Theme.pink)
                }
            }
            .overlay {
                if inbox.messages.isEmpty {
                    Text("Niciun mesaj încă").font(Theme.body(17, weight: .heavy)).foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .fullScreenCover(item: $playing) { ThanksPlayerView(message: $0) }
    }

    private func row(_ m: FanBridge.Message) -> some View {
        HStack(spacing: 14) {
            if let artist = m.artist { ArtistAvatar(artist: artist, size: 52) }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(m.artistName).font(Theme.body(17, weight: .black)).foregroundStyle(Theme.textPrimary)
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 13)).foregroundStyle(Theme.cyan)
                }
                Text("Video de mulțumire · \(m.ago)")
                    .font(Theme.body(14, weight: .semibold)).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if !inbox.isSeen(m) {
                Circle().fill(Theme.pink).frame(width: 10, height: 10).shadow(color: Theme.pink, radius: 5)
            }
            VideoThumb(message: m).frame(width: 54, height: 72)
        }
        .padding(.vertical, 6)
    }
}

/// First frame of the video, with a play glyph.
private struct VideoThumb: View {
    let message: FanBridge.Message
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surfaceHigh)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
            Image(systemName: "play.fill").font(.system(size: 16, weight: .black)).foregroundStyle(.white)
                .shadow(radius: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .task(id: message.id) {
            guard let url = FanBridge.videoURL(message) else { return }
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 240, height: 240)
            if let cg = try? await gen.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image {
                image = UIImage(cgImage: cg)
            }
        }
    }
}

// MARK: - Player

@MainActor
private final class ThanksPlayback: ObservableObject {
    let player: AVPlayer?
    @Published var progress: Double = 0
    @Published var ended = false
    @Published var paused = false
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    init(url: URL?) {
        player = url.map { AVPlayer(url: $0) }
        guard let player else { return }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, let d = player.currentItem?.duration.seconds, d.isFinite, d > 0 else { return }
                self.progress = min(1, t.seconds / d)
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                             object: player.currentItem, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.ended = true }
        }
    }

    func play() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        player?.play()
        paused = false
    }

    func toggle() {
        guard let player else { return }
        if ended { replay(); return }
        if player.rate > 0 { player.pause(); paused = true } else { play() }
    }

    func replay() {
        ended = false
        player?.seek(to: .zero)
        play()
    }

    func stop() {
        player?.pause()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil
        endObserver = nil
    }
}

/// Full-screen thank-you video: artist header, #1 fan badge, a burst of hearts on open,
/// progress line, and a hearts button to answer back.
struct ThanksPlayerView: View {
    let message: FanBridge.Message
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var playback: ThanksPlayback
    @State private var opened = Date.now
    @State private var hearts: [Date] = []
    @State private var heartTaps = 0

    init(message: FanBridge.Message) {
        self.message = message
        _playback = StateObject(wrappedValue: ThanksPlayback(url: FanBridge.videoURL(message)))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player = playback.player {
                PlayerLayerView(player: player).ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { playback.toggle() }
            } else {
                Text("Video-ul nu mai e pe telefon.").font(Theme.body(17, weight: .heavy)).foregroundStyle(Theme.textSecondary)
            }

            if playback.paused || playback.ended {
                Button { playback.toggle() } label: {
                    Image(systemName: playback.ended ? "arrow.counterclockwise" : "play.fill")
                        .font(.system(size: 34, weight: .black)).foregroundStyle(.white)
                        .frame(width: 88, height: 88)
                        .background(Circle().fill(.ultraThinMaterial))
                }
                .buttonStyle(.plain)
                .transition(.scale.combined(with: .opacity))
            }

            HeartsLayer(opened: opened, taps: hearts, reduceMotion: reduceMotion)
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                header
                Spacer()
                footer
            }
            .background(alignment: .top) { shade(top: true) }
            .background(alignment: .bottom) { shade(top: false) }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: playback.paused || playback.ended)
        .statusBarHidden()
        .sensoryFeedback(.success, trigger: opened)
        .sensoryFeedback(.impact(weight: .medium), trigger: heartTaps)
        .onAppear {
            opened = .now
            playback.play()
        }
        .onDisappear { playback.stop() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if let artist = message.artist { ArtistAvatar(artist: artist, size: 44, ring: Theme.pink) }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(message.artistName).font(Theme.body(18, weight: .black)).foregroundStyle(.white)
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 14)).foregroundStyle(Theme.cyan)
                    }
                    Text("pentru @\(message.fanHandle) · \(message.ago)")
                        .font(Theme.body(13, weight: .bold)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .black)).foregroundStyle(.white)
                        .frame(width: 40, height: 40).background(Circle().fill(.ultraThinMaterial))
                }
                .buttonStyle(.plain)
            }
            Text("👑 FANUL NR. 1")
                .font(Theme.body(12, weight: .black)).tracking(1.4).foregroundStyle(.black)
                .padding(.horizontal, 10).frame(height: 24)
                .background(Capsule().fill(Theme.gold))
                .shadow(color: Theme.gold.opacity(0.6), radius: 10)
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
    }

    private var footer: some View {
        VStack(spacing: 16) {
            Button {
                heartTaps += 1
                hearts.append(.now)
                if hearts.count > 6 { hearts.removeFirst() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "heart.fill")
                    Text(heartTaps == 0 ? "Trimite inimioare" : "Inimioare trimise · \(heartTaps)")
                        .contentTransition(.numericText())
                }
                .font(Theme.body(18, weight: .black)).foregroundStyle(.white)
                .padding(.horizontal, 26).frame(height: 56)
                .background(Capsule().fill(Theme.pink))
                .shadow(color: Theme.pink.opacity(0.6), radius: 18)
            }
            .buttonStyle(.plain)
            .animation(.snappy, value: heartTaps)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25))
                    Capsule().fill(.white).frame(width: g.size.width * playback.progress)
                }
            }
            .frame(height: 4)
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 16)
    }

    private func shade(top: Bool) -> some View {
        LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: top ? .top : .bottom, endPoint: top ? .bottom : .top)
            .frame(height: 220)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

/// Hearts that rise from the bottom: a big burst when the video opens and a small one per tap.
private struct HeartsLayer: View {
    let opened: Date
    let taps: [Date]
    let reduceMotion: Bool

    var body: some View {
        if reduceMotion { EmptyView() } else {
            TimelineView(.animation) { tl in
                Canvas { ctx, size in
                    draw(&ctx, size, since: tl.date.timeIntervalSince(opened), count: 22, seed: 1)
                    for (i, d) in taps.enumerated() {
                        draw(&ctx, size, since: tl.date.timeIntervalSince(d), count: 9, seed: 7 + i * 13)
                    }
                } symbols: {
                    Image(systemName: "heart.fill").foregroundStyle(Theme.pink).font(.system(size: 26, weight: .black)).tag(0)
                    Image(systemName: "heart.fill").foregroundStyle(.white).font(.system(size: 20, weight: .black)).tag(1)
                    Image(systemName: "sparkle").foregroundStyle(Theme.gold).font(.system(size: 18, weight: .black)).tag(2)
                }
            }
            .ignoresSafeArea()
        }
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, since t: Double, count: Int, seed: Int) {
        guard t >= 0, t < 2.6 else { return }
        for i in 0..<count {
            let r = pseudo(seed * 31 + i)
            let delay = r * 0.5
            let u = t - delay
            guard u > 0, u < 2 else { continue }
            let x = size.width * (0.5 + (pseudo(seed * 17 + i * 3) - 0.5) * 0.8) + sin(u * 4 + r * 6) * 18
            let y = size.height * 0.86 - u * size.height * 0.33 * (0.8 + r * 0.5)
            guard let sym = ctx.resolveSymbol(id: i % 3) else { continue }
            var c = ctx
            c.opacity = u < 1.4 ? 1 : max(0, 1 - (u - 1.4) / 0.6)
            let s = 0.7 + r * 0.7
            c.translateBy(x: x, y: y)
            c.scaleBy(x: s, y: s)
            c.draw(sym, at: .zero)
        }
    }

    private func pseudo(_ n: Int) -> Double {
        let v = sin(Double(n) * 12.9898) * 43758.5453
        return v - floor(v)
    }
}

private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class View: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> View {
        let v = View()
        v.backgroundColor = .black
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ v: View, context: Context) {}
}
