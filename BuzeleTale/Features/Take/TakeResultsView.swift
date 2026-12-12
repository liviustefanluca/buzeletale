import AVFoundation
import SwiftUI
import UIKit

// MARK: - Compete results

struct TakeResultsView: View {
    @ObservedObject var vm: TakeViewModel
    let onDone: () -> Void
    @State private var shownScore: Double = 0

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 22) {
                header
                scoreBlock
                statsRow
                countsRow
                rivalLine
                videoSection
                NeonButton(title: "Gata", color: .white, filled: false, action: onDone)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 36)
        }
        .background(
            RadialGradient(colors: [Theme.pink.opacity(0.28), .black], center: .top, startRadius: 10, endRadius: 520)
                .ignoresSafeArea()
        )
        .onAppear {
            withAnimation(.easeOut(duration: 1.8)) { shownScore = Double(vm.finalScore) }
        }
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text(vm.song.title.uppercased())
                .font(Theme.display(22))
                .foregroundStyle(.white)
            Text("\(vm.song.artist) · @\(vm.handle)")
                .font(Theme.body(15))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private var scoreBlock: some View {
        VStack(spacing: 6) {
            CountingNumber(value: shownScore)
                .font(Theme.display(92))
                .foregroundStyle(.white)
                .shadow(color: Theme.pink.opacity(0.8), radius: 24)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let rank = vm.rank {
                Text("#\(rank) pe \(vm.song.title)")
                    .font(Theme.display(30))
                    .foregroundStyle(rank == 1 ? Theme.lime : Theme.cyan)
                    .multilineTextAlignment(.center)
                    .shadow(color: (rank == 1 ? Theme.lime : Theme.cyan).opacity(0.6), radius: 10)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: rank)
            }
        }
    }

    private var statsRow: some View {
        HStack(spacing: 12) {
            StatTile(title: "ACURATEȚE", value: "\(Int((vm.accuracy * 100).rounded()))%", color: Theme.lime)
            StatTile(title: "COMBO MAX", value: "x\(vm.maxCombo)", color: Theme.pink)
        }
    }

    private var countsRow: some View {
        HStack(spacing: 12) {
            StatTile(title: Judgement.perfect.label, value: "\(vm.counts.perfect)", color: Theme.color(for: .perfect))
            StatTile(title: Judgement.good.label, value: "\(vm.counts.good)", color: Theme.color(for: .good))
            StatTile(title: Judgement.almost.label, value: "\(vm.counts.almost)", color: Theme.color(for: .almost))
            StatTile(title: Judgement.miss.label, value: "\(vm.counts.miss)", color: Theme.color(for: .miss))
        }
    }

    @ViewBuilder
    private var rivalLine: some View {
        if let rival = vm.rival {
            if vm.finalScore > rival.score {
                HStack(spacing: 10) {
                    Image(systemName: "crown.fill")
                        .foregroundStyle(Theme.lime)
                    Group {
                        Text("L-ai bătut pe ") + Text("@\(rival.handle)").foregroundColor(Theme.cyan)
                            + Text(" (\(rival.score.formatted()))")
                    }
                    .font(Theme.body(17, weight: .heavy))
                    .foregroundStyle(.white)
                    Spacer(minLength: 0)
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
            }
        } else {
            Text("Primul pe tabelă! Acum ceilalți te vânează pe tine.")
                .font(Theme.body(17, weight: .heavy))
                .foregroundStyle(Theme.lime)
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private var videoSection: some View {
        switch vm.exportState {
        case .idle, .running:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Facem clipul…")
                        .font(Theme.display(22))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("\(Int((vm.exportProgress * 100).rounded()))%")
                        .font(Theme.body(16, weight: .heavy))
                        .monospacedDigit()
                        .foregroundStyle(Theme.pink)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.12))
                        Capsule()
                            .fill(LinearGradient(colors: [Theme.pink, Theme.cyan], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(12, g.size.width * vm.exportProgress))
                            .shadow(color: Theme.pink.opacity(0.6), radius: 8)
                    }
                }
                .frame(height: 14)
                .animation(.easeOut(duration: 0.2), value: vm.exportProgress)
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))

        case .done(let url):
            VStack(spacing: 14) {
                ClipPlayerView(url: url)
                    .frame(maxWidth: 300)

                ShareLink(item: url) {
                    NeonButton(title: "Trimite pe TikTok / Stories", systemImage: "paperplane.fill", color: Theme.pink) {}
                        .label
                }
                .buttonStyle(.plain)

                photosButton
            }

        case .failed(let message):
            VStack(spacing: 8) {
                Image(systemName: "film.stack")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Theme.miss)
                Text(message)
                    .font(Theme.body(15))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                Text("Scorul tău e salvat pe tabelă.")
                    .font(Theme.body(15, weight: .heavy))
                    .foregroundStyle(.white)
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
        }
    }

    @ViewBuilder
    private var photosButton: some View {
        switch vm.photoSaveState {
        case .idle:
            NeonButton(title: "Salvează în Poze", systemImage: "square.and.arrow.down.fill", color: Theme.cyan, filled: false) {
                vm.saveToPhotos()
            }
        case .saving:
            NeonButton(title: "Salvăm…", systemImage: "hourglass", color: Theme.cyan, filled: false) {}
                .disabled(true)
        case .saved:
            NeonButton(title: "Salvat în Poze", systemImage: "checkmark.circle.fill", color: Theme.lime, filled: false) {}
                .disabled(true)
        case .failed(let message):
            VStack(spacing: 6) {
                NeonButton(title: "Încearcă din nou", systemImage: "square.and.arrow.down.fill", color: Theme.cyan, filled: false) {
                    vm.saveToPhotos()
                }
                Text(message)
                    .font(Theme.body(14))
                    .foregroundStyle(Theme.miss)
            }
        }
    }
}

/// Animatable number for the score count-up.
struct CountingNumber: View, Animatable {
    var value: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(Int(value.rounded()), format: .number)
            .monospacedDigit()
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(Theme.display(30))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(Theme.body(11, weight: .black))
                .tracking(1.5)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(color.opacity(0.35), lineWidth: 1)
        )
    }
}

// MARK: - Reference saved

struct ReferenceSavedView: View {
    @ObservedObject var vm: TakeViewModel
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 76, weight: .bold))
                .foregroundStyle(Theme.lime)
                .shadow(color: Theme.lime.opacity(0.7), radius: 20)
            Text("Referința e salvată.")
                .font(Theme.display(34))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text("De acum toți jucătorii sunt comparați cu buzele tale.")
                .font(Theme.body(19))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Text("\(vm.song.title) · @\(vm.handle) · \(vm.referenceSampleCount) cadre")
                .font(Theme.body(14))
                .foregroundStyle(Theme.cyan)
            Spacer()
            NeonButton(title: "Gata", color: Theme.pink, action: onDone)
        }
        .padding(24)
    }
}

/// End of a practice run: how many words landed, then another run or back to the song.
struct PracticeDoneView: View {
    @ObservedObject var vm: TakeViewModel
    let onAgain: () -> Void
    let onDone: () -> Void
    @State private var shown = false

    var body: some View {
        let hit = vm.counts.perfect + vm.counts.good
        let total = hit + vm.counts.almost + vm.counts.miss
        VStack(spacing: 22) {
            Spacer()
            ZStack {
                Circle().fill(Theme.cyan.opacity(0.15)).frame(width: 150, height: 150)
                    .scaleEffect(shown ? 1 : 0.4)
                Image(systemName: "arrow.counterclockwise.circle.fill")
                    .font(.system(size: 84, weight: .bold))
                    .foregroundStyle(Theme.cyan)
                    .shadow(color: Theme.cyan.opacity(0.8), radius: 24)
                    .rotationEffect(.degrees(shown ? 0 : -200))
            }
            Text("Bună încălzire!")
                .font(Theme.display(36))
                .foregroundStyle(.white)
            Text(total > 0 ? "Ai prins \(hit) din \(total) cuvinte.\nCând ești gata, joacă one take."
                           : "Când ești gata, joacă one take.")
                .font(Theme.body(18, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button(action: onAgain) {
                Label("Încă o dată", systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(HomePrimaryButtonStyle(color: Theme.cyan))
            Button("Înapoi la piesă", action: onDone)
                .font(Theme.body(17, weight: .heavy))
                .foregroundStyle(Theme.textSecondary)
                .frame(height: 44)
        }
        .padding(24)
        .opacity(shown ? 1 : 0)
        .onAppear {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { shown = true }
        }
    }
}

// MARK: - Clip player

/// The finished clip on a loop: tap the picture to pause or play, drag the bar under it to seek.
struct ClipPlayerView: View {
    @StateObject private var playback: ClipPlayback

    init(url: URL) {
        _playback = StateObject(wrappedValue: ClipPlayback(url: url))
    }

    var body: some View {
        VStack(spacing: 12) {
            PlayerLayerView(player: playback.player)
                .aspectRatio(9.0 / 16.0, contentMode: .fit)
                .overlay {
                    if !playback.isPlaying {
                        Image(systemName: "play.fill")
                            .font(.system(size: 34, weight: .black))
                            .foregroundStyle(.white)
                            .frame(width: 78, height: 78)
                            .background(Circle().fill(.black.opacity(0.45)))
                            .transition(.scale(scale: 0.7).combined(with: .opacity))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Theme.pink.opacity(0.6), lineWidth: 2)
                )
                .shadow(color: Theme.pink.opacity(0.4), radius: 20)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.snappy(duration: 0.2)) { playback.toggle() }
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(playback.isPlaying ? "Pauză" : "Redă")

            seekBar
        }
        .onDisappear { playback.stop() }
    }

    private var seekBar: some View {
        VStack(spacing: 6) {
            GeometryReader { g in
                let width = g.size.width
                let x = width * playback.progress
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15)).frame(height: 6)
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.pink, Theme.cyan], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, x), height: 6)
                    Circle()
                        .fill(.white)
                        .frame(width: playback.isScrubbing ? 22 : 16, height: playback.isScrubbing ? 22 : 16)
                        .shadow(color: Theme.pink.opacity(0.7), radius: 6)
                        .offset(x: min(max(0, x - 8), width - 16))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            playback.scrub(to: value.location.x / max(width, 1))
                        }
                        .onEnded { _ in playback.endScrub() }
                )
            }
            .frame(height: 28)

            HStack {
                Text(ClipPlayback.format(playback.progress * playback.duration))
                Spacer()
                Text(ClipPlayback.format(playback.duration))
            }
            .font(Theme.body(12, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(Theme.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Poziție în clip")
        .accessibilityValue(ClipPlayback.format(playback.progress * playback.duration))
        .accessibilityAdjustableAction { direction in
            let step = playback.duration > 0 ? 2 / playback.duration : 0.1
            playback.scrub(to: playback.progress + (direction == .increment ? step : -step))
            playback.endScrub()
        }
    }
}

@MainActor
final class ClipPlayback: ObservableObject {
    let player = AVQueuePlayer()
    @Published private(set) var progress: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var isPlaying = true
    @Published private(set) var isScrubbing = false

    private var looper: AVPlayerLooper?
    private var timeObserver: Any?
    private var playAfterScrub = false

    init(url: URL) {
        let item = AVPlayerItem(url: url)
        looper = AVPlayerLooper(player: player, templateItem: item)
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        Task { [weak self] in
            let seconds = (try? await item.asset.load(.duration).seconds) ?? 0
            self?.duration = seconds.isFinite ? seconds : 0
        }
        player.play()
    }

    private func tick(_ time: CMTime) {
        guard !isScrubbing, duration > 0, time.seconds.isFinite else { return }
        progress = min(1, max(0, time.seconds / duration))
    }

    func toggle() {
        if isPlaying { player.pause() } else { player.play() }
        isPlaying.toggle()
    }

    func scrub(to fraction: Double) {
        if !isScrubbing {
            isScrubbing = true
            playAfterScrub = isPlaying
            player.pause()
        }
        progress = min(1, max(0, fraction))
        guard duration > 0 else { return }
        let target = CMTime(seconds: progress * duration, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func endScrub() {
        isScrubbing = false
        if playAfterScrub { player.play() }
    }

    func stop() {
        player.pause()
        isPlaying = false
        looper?.disableLooping()
        looper = nil
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
    }

    static func format(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.isFinite ? seconds : 0))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerLayerUIView, context: Context) {}
}

final class PlayerLayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
