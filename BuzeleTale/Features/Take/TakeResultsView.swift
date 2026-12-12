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
                WordBreakdown(song: vm.song, results: vm.log?.words ?? [])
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
            let beat = vm.finalScore > rival.score
            HStack(spacing: 10) {
                Image(systemName: beat ? "crown.fill" : "flag.checkered")
                    .foregroundStyle(beat ? Theme.lime : Theme.cyan)
                Group {
                    if beat {
                        Text("L-ai bătut pe ") + Text("@\(rival.handle)").foregroundColor(Theme.cyan)
                            + Text(" (\(rival.score.formatted()))")
                    } else {
                        Text("De bătut: ") + Text("@\(rival.handle)").foregroundColor(Theme.cyan)
                            + Text(" cu \(rival.score.formatted())")
                    }
                }
                .font(Theme.body(17, weight: .heavy))
                .foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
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
                LoopingVideoPlayer(url: url)
                    .aspectRatio(9.0 / 16.0, contentMode: .fit)
                    .frame(maxWidth: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(Theme.pink.opacity(0.6), lineWidth: 2)
                    )
                    .shadow(color: Theme.pink.opacity(0.4), radius: 20)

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

// MARK: - Looping video

struct LoopingVideoPlayer: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.configure(url: url)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {}

    static func dismantleUIView(_ uiView: PlayerContainerView, coordinator: ()) {
        uiView.stop()
    }
}

final class PlayerContainerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?

    func configure(url: URL) {
        backgroundColor = .black
        let item = AVPlayerItem(url: url)
        let queue = AVQueuePlayer()
        looper = AVPlayerLooper(player: queue, templateItem: item)
        player = queue
        playerLayer.player = queue
        playerLayer.videoGravity = .resizeAspectFill
        queue.play()
    }

    func stop() {
        player?.pause()
        looper?.disableLooping()
        looper = nil
        player = nil
        playerLayer.player = nil
    }
}


/// Per-word score breakdown (timing / energy / shape) for tuning and for curious players.
private struct WordBreakdown: View {
    let song: Song
    let results: [WordResult]
    @State private var open = false

    var body: some View {
        if !results.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(.snappy) { open.toggle() }
                } label: {
                    HStack {
                        Text("DETALII PE CUVINTE").font(Theme.body(14, weight: .heavy)).tracking(1)
                        Spacer()
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                    }
                    .foregroundStyle(Theme.textSecondary)
                }
                if open {
                    HStack {
                        Text("cuvânt").frame(maxWidth: .infinity, alignment: .leading)
                        Text("ritm").frame(width: 44)
                        Text("forță").frame(width: 44)
                        Text("formă").frame(width: 44)
                    }
                    .font(Theme.body(11, weight: .bold)).foregroundStyle(Theme.textSecondary)
                    let texts = Dictionary(uniqueKeysWithValues: song.allWords.map { ($0.id, $0.text) })
                    ForEach(results, id: \.wordId) { r in
                        HStack {
                            Text(texts[r.wordId] ?? "?")
                                .foregroundStyle(Theme.color(for: r.judgement))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            pct(r.timing); pct(r.energy); pct(r.shape)
                        }
                        .font(Theme.body(14, weight: .semibold))
                    }
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
        }
    }

    private func pct(_ x: Double) -> some View {
        Text("\(Int((x * 100).rounded()))")
            .monospacedDigit()
            .foregroundStyle(x >= 0.6 ? Theme.lime : (x >= 0.35 ? .white : Theme.miss))
            .frame(width: 44)
    }
}
