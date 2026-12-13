import SwiftUI

/// The duel on screen: the opponent's camera on top, mine below (drawn by TakeFlowView), each half with the
/// normal take HUD (robot, score, combo, lips close-up and virtual lips, verdicts). A pink/cyan tug bar splits them,
/// the lyrics run along the bottom.
struct BattleOverlayView: View {
    @ObservedObject var vm: TakeViewModel
    @ObservedObject var duel: DuelSession
    let onExit: (() -> Void)?

    @StateObject private var myBrain = CompanionBrain()
    @StateObject private var rivalBrain = CompanionBrain()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let popupScale: CGFloat = 0.62

    var body: some View {
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            GeometryReader { geo in
            let full = geo.size.height
            let half = full / 2
            TimelineView(.animation) { _ in
                let t = vm.songTimeNow()
                ZStack(alignment: .top) {
                    rivalVideo(height: half)

                    scrims(half: half)

                    // Opponent half.
                    VStack(spacing: 8) {
                        header(rival: true, t: t)
                        Spacer(minLength: 0)
                        nameTag(rival: true)
                    }
                    .padding(.top, insets.top + 6)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 26)
                    .frame(height: half)

                    PopupLayer(popups: vm.rivalPopups)
                        .scaleEffect(Self.popupScale)
                        .frame(height: half)
                        .offset(y: 30)
                        .allowsHitTesting(false)

                    // My half.
                    VStack(spacing: 8) {
                        header(rival: false, t: t)
                        if !vm.faceVisible, vm.phase == .live {
                            FaceLostBanner()
                                .scaleEffect(0.85)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        Spacer(minLength: 0)
                        KaraokeView(lines: vm.takeLines, t: t, judgements: vm.judgements)
                            .padding(.bottom, insets.bottom + 8)
                    }
                    .padding(.top, 30)
                    .padding(.horizontal, 16)
                    .frame(height: half)
                    .offset(y: half)
                    .animation(.spring(response: 0.35, dampingFraction: 0.75), value: vm.faceVisible)

                    PopupLayer(popups: vm.popups)
                        .scaleEffect(Self.popupScale)
                        .frame(height: half)
                        .offset(y: half - 10)
                        .allowsHitTesting(false)

                    TugBar(mine: vm.live.score, rival: duel.rival.score, reduceMotion: reduceMotion)
                        .frame(height: 40)
                        .offset(y: half - 20)

                    if vm.phase == .waitingForRival {
                        WaitingForStartCard(rival: duel.rivalHandle, rivalReady: duel.rivalReady)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }

                    if vm.phase != .waitingForRival {
                        CountdownView(t: t, takeStart: vm.song.takeStart, takeEnd: vm.song.takeEnd)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(width: geo.size.width, height: full)
                .onChange(of: stage(t: t), initial: true) { _, stage in
                    myBrain.enter(stage, at: t, sync: vm.live.sync)
                    rivalBrain.enter(stage, at: t, sync: duel.rival.sync)
                }
            }
            }
            .ignoresSafeArea()
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: vm.phase)
        .onChange(of: vm.live.lastResult) { _, result in
            guard let result else { return }
            myBrain.wordJudged(result.judgement, sync: vm.live.sync, at: vm.songTimeNow())
        }
        .onChange(of: vm.live.combo) { old, new in
            myBrain.comboChanged(from: old, to: new, at: vm.songTimeNow())
        }
        .onChange(of: vm.faceVisible) { _, visible in
            let t = vm.songTimeNow()
            guard !visible, vm.phase == .live, t >= vm.song.takeStart, t < vm.song.takeEnd else { return }
            myBrain.faceLost(at: t)
        }
        .onChange(of: vm.rivalPopups.last?.id) { _, _ in
            guard let last = vm.rivalPopups.last else { return }
            rivalBrain.wordJudged(last.judgement, sync: duel.rival.sync, at: vm.songTimeNow())
        }
        .onChange(of: duel.rival.combo) { old, new in
            rivalBrain.comboChanged(from: old, to: new, at: vm.songTimeNow())
        }
        .onChange(of: duel.rival.faceVisible) { _, visible in
            let t = vm.songTimeNow()
            guard !visible, vm.phase == .live, t >= vm.song.takeStart, t < vm.song.takeEnd else { return }
            rivalBrain.faceLost(at: t)
        }
    }

    // MARK: Pieces

    private func rivalVideo(height: CGFloat) -> some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#0B4A66"), .black], startPoint: .top, endPoint: .bottom)
            if !duel.hasRivalVideo {
                VStack(spacing: 12) {
                    Avatar(text: duel.rivalHandle, colors: [Theme.cyan, Color(hex: "#0B4A66")], size: 96, ring: Theme.cyan)
                    HStack(spacing: 8) {
                        ProgressView().tint(Theme.cyan)
                        Text("Pornim camera lui @\(duel.rivalHandle)…")
                            .font(Theme.body(14, weight: .bold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            DuelFrameHost(view: duel.rivalVideoView)
                .opacity(duel.hasRivalVideo ? 1 : 0)
                .animation(.easeOut(duration: 0.4), value: duel.hasRivalVideo)
        }
        .frame(height: height)
        .clipped()
    }

    private func scrims(half: CGFloat) -> some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 170)
            Spacer(minLength: 0)
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                .frame(height: 90)
            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 120)
            Spacer(minLength: 0)
            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                .frame(height: 230)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func header(rival: Bool, t: TimeInterval) -> some View {
        if rival {
            CompeteHeader(brain: rivalBrain,
                          companion: companionInput(t: t, brain: rivalBrain, faceVisible: duel.rival.faceVisible),
                          score: duel.rival.score,
                          combo: duel.rival.combo,
                          lips: duel.rival.lips,
                          tracked: duel.rival.faceVisible,
                          onExit: onExit) {
                RivalMirror(view: duel.rivalMirrorView, tracked: duel.rival.faceVisible && duel.hasRivalVideo)
            }
        } else {
            CompeteHeader(brain: myBrain,
                          companion: companionInput(t: t, brain: myBrain, faceVisible: vm.faceVisible),
                          score: vm.live.score,
                          combo: vm.live.combo,
                          lips: vm.lipShape,
                          tracked: vm.faceVisible,
                          onExit: nil) {
                LipsMirror(tracker: vm.tracker, tracked: vm.faceVisible, side: LipsColumnLayout.mirrorSide)
            }
        }
    }

    private func nameTag(rival: Bool) -> some View {
        HStack {
            Text("@\(duel.rivalHandle)")
                .font(Theme.body(15, weight: .black))
                .foregroundStyle(Theme.cyan)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Capsule().fill(.black.opacity(0.55)))
            Spacer()
        }
    }

    private func stage(t: TimeInterval) -> CompanionBrain.Stage {
        if vm.phase == .waitingForRival || t < vm.song.takeStart { return .countdown }
        if t < vm.song.takeEnd { return .live }
        return .final
    }

    private func companionInput(t: TimeInterval, brain: CompanionBrain, faceVisible: Bool) -> CompanionPose.Input {
        CompanionPose.Input(t: t,
                            takeStart: vm.song.takeStart,
                            takeEnd: vm.song.takeEnd,
                            reaction: brain.reaction,
                            mood: brain.mood,
                            finalGood: brain.finalGood,
                            faceVisible: faceVisible,
                            vocal: vm.vocalLevel(at: t))
    }
}

// MARK: - Tug bar

/// Opponent's share in cyan from the left, mine in pink from the right, a lime VS badge on the front line.
struct TugBar: View {
    let mine: Int
    let rival: Int
    let reduceMotion: Bool

    var body: some View {
        GeometryReader { geo in
            let total = mine + rival
            let rivalShare = total > 0 ? CGFloat(rival) / CGFloat(total) : 0.5
            let x = geo.size.width * min(0.92, max(0.08, rivalShare))
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    Rectangle().fill(Theme.cyan)
                        .frame(width: x)
                        .shadow(color: Theme.cyan.opacity(0.8), radius: 10)
                    Rectangle().fill(Theme.pink)
                        .shadow(color: Theme.pink.opacity(0.8), radius: 10)
                }
                .frame(height: 10)

                Text("VS")
                    .font(.system(size: 15, weight: .black, design: .rounded).italic())
                    .foregroundStyle(.black)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.lime))
                    .overlay(Circle().stroke(.black, lineWidth: 3))
                    .shadow(color: Theme.lime.opacity(0.9), radius: 12)
                    .offset(x: x - 20)
            }
            .frame(maxHeight: .infinity)
            .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.7), value: x)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Opponent lips close-up

/// The opponent's lips close-up, styled like my LipsMirror.
struct RivalMirror: View {
    let view: DuelFrameView
    let tracked: Bool

    var body: some View {
        DuelFrameHost(view: view)
            .background(Color.black)
            .frame(width: LipsColumnLayout.mirrorSide, height: LipsColumnLayout.mirrorSide)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Theme.cyan.opacity(tracked ? 0.6 : 0.2), lineWidth: 1.5)
            )
            .opacity(tracked ? 1 : 0.4)
            .animation(.easeOut(duration: 0.2), value: tracked)
            .shadow(color: .black.opacity(0.4), radius: 8, y: 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Hosts the duel's shared frame view inside a container of its own. The shared view is (re)claimed on every
/// update and layout, so if another host briefly took it (a transition, a rematch) it comes back instead of
/// leaving this half black.
struct DuelFrameHost: UIViewRepresentable {
    let view: DuelFrameView

    func makeUIView(context: Context) -> DuelFrameContainer {
        let container = DuelFrameContainer()
        container.frameView = view
        return container
    }

    func updateUIView(_ container: DuelFrameContainer, context: Context) {
        container.frameView = view
        container.claim()
    }
}

final class DuelFrameContainer: UIView {
    weak var frameView: DuelFrameView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = true
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func claim() {
        guard let frameView else { return }
        if frameView.superview !== self {
            frameView.removeFromSuperview()
            addSubview(frameView)
        }
        frameView.frame = bounds
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Layout only picks up an orphaned view, so two live hosts never trade it back and forth.
        guard let frameView else { return }
        if frameView.superview == nil { addSubview(frameView) }
        if frameView.superview === self { frameView.frame = bounds }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { claim() }
    }
}

// MARK: - Waiting for the shared start

private struct WaitingForStartCard: View {
    let rival: String
    let rivalReady: Bool

    var body: some View {
        VStack(spacing: 10) {
            if rivalReady {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 30, weight: .black))
                    .foregroundStyle(Theme.lime)
                    .shadow(color: Theme.lime.opacity(0.8), radius: 12)
                Text("Pornim!")
                    .font(Theme.display(30))
                    .foregroundStyle(.white)
            } else {
                ProgressView().tint(Theme.cyan).scaleEffect(1.3)
                Text("Așteptăm pe @\(rival)…")
                    .font(Theme.display(24))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Text("Își calibrează buzele.")
                    .font(Theme.body(15, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 20)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.black.opacity(0.78)))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Theme.surfaceHigh, lineWidth: 1))
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: rivalReady)
    }
}
