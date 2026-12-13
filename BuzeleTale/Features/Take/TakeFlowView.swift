import SwiftUI
import UIKit

/// Full-screen take flow: calibration, countdown, live take, results and share.
struct TakeFlowView: View {
    private let onClose: () -> Void
    /// Practice: "Încă o dată" closes this run and asks the presenter for a fresh one.
    private let onAgain: (() -> Void)?
    private let duel: DuelSession?
    @StateObject private var vm: TakeViewModel
    @State private var closed = false

    init(song: Song, mode: TakeMode, duel: DuelSession? = nil, onAgain: (() -> Void)? = nil,
         onClose: @escaping () -> Void) {
        self.onClose = onClose
        self.onAgain = onAgain
        self.duel = duel
        _vm = StateObject(wrappedValue: TakeViewModel(song: song, mode: mode, duel: duel))
    }

    /// Battle: once calibrated, my camera shrinks to the bottom half and the opponent fills the top.
    private var split: Bool {
        guard vm.isBattle else { return false }
        switch vm.phase {
        case .waitingForRival, .live, .finishing: return true
        default: return false
        }
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            if vm.showsCamera {
                GeometryReader { geo in
                    CameraPreview(tracker: vm.tracker)
                        .frame(width: geo.size.width, height: split ? geo.size.height / 2 : geo.size.height)
                        .clipped()
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .ignoresSafeArea()
                .animation(.spring(response: 0.7, dampingFraction: 0.86), value: split)
            }

            content
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear { vm.start() }
        .onDisappear { vm.tearDown() }
        .alert(vm.isBattle ? "Ieși din duel?" : "Ieși? Dubla se pierde.", isPresented: $vm.showExitConfirm) {
            Button("Ieși", role: .destructive) { close() }
            Button("Rămân", role: .cancel) {}
        } message: {
            Text(vm.isBattle ? "Adversarul câștigă la masa verde." : "Ai o singură dublă, ca pe scenă.")
        }
    }

    /// Waiting, live and finishing share one battle screen. Kept as one view so the opponent's camera view
    /// (a single UIView owned by the duel) is never moved between two hosts mid-duel, which could leave it detached.
    private var showsBattle: Bool {
        guard duel != nil else { return false }
        switch vm.phase {
        case .waitingForRival, .live, .finishing: return true
        default: return false
        }
    }

    @ViewBuilder
    private var content: some View {
        if let duel, showsBattle {
            ZStack {
                BattleOverlayView(vm: vm, duel: duel, onExit: vm.phase == .finishing ? nil : requestExit)
                if vm.phase == .finishing { FinishingBadge() }
            }
        } else {
            soloContent
        }
    }

    @ViewBuilder
    private var soloContent: some View {
        switch vm.phase {
        case .preparing:
            PreparingView(song: vm.song, onExit: requestExit)
        case .calibrating:
            CalibrationView(song: vm.song,
                            progress: vm.calibrationProgress,
                            faceVisible: vm.faceVisible,
                            onExit: requestExit)
        case .waitingForRival:
            if let duel { BattleOverlayView(vm: vm, duel: duel, onExit: requestExit) }
        case .live:
            if let duel {
                BattleOverlayView(vm: vm, duel: duel, onExit: requestExit)
            } else {
                LiveOverlayView(vm: vm, onExit: requestExit)
            }
        case .finishing:
            ZStack {
                if let duel {
                    BattleOverlayView(vm: vm, duel: duel, onExit: nil)
                } else {
                    LiveOverlayView(vm: vm, onExit: nil)
                }
                FinishingBadge()
            }
        case .results:
            if let duel {
                BattleResultsView(vm: vm, duel: duel, onDone: close)
            } else {
                TakeResultsView(vm: vm, onDone: close)
            }
        case .referenceSaved:
            ReferenceSavedView(vm: vm, onDone: close)
        case .practiceDone:
            PracticeDoneView(vm: vm, onAgain: { onAgain?(); close() }, onDone: close)
        case .failed(let message):
            TakeErrorView(message: message, opensSettings: vm.failureOpensSettings, onClose: close)
        }
    }

    private func requestExit() {
        if (vm.phase == .live || vm.phase == .waitingForRival) && !vm.isPractice {
            vm.showExitConfirm = true
        } else {
            close()
        }
    }

    private func close() {
        guard !closed else { return }
        closed = true
        vm.tearDown()
        onClose()
    }
}

// MARK: - Camera preview

struct CameraPreview: UIViewRepresentable {
    let tracker: FaceTracking

    func makeUIView(context: Context) -> UIView {
        let view = tracker.makePreviewView()
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// Small square close-up of the tracked lips, fed live by the tracker.
struct LipsMirror: View {
    let tracker: FaceTracking
    let tracked: Bool
    var side: CGFloat = 84

    var body: some View {
        LipsMirrorHost(tracker: tracker)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(.white.opacity(tracked ? 0.35 : 0.15), lineWidth: 1.5)
            )
            .opacity(tracked ? 1 : 0.4)
            .animation(.easeOut(duration: 0.2), value: tracked)
            .shadow(color: .black.opacity(0.4), radius: 8, y: 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct LipsMirrorHost: UIViewRepresentable {
    let tracker: FaceTracking

    func makeUIView(context: Context) -> UIView { tracker.makeLipsMirrorView() }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

// MARK: - Shared bits

struct ExitButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .black))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Circle().fill(.black.opacity(0.55)))
                .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 1))
        }
        .accessibilityLabel("Ieși")
    }
}

struct FaceLostBanner: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "eye.slash.fill")
            Text("Nu te vedem. Ține telefonul în fața feței.")
                .multilineTextAlignment(.leading)
        }
        .font(Theme.body(16, weight: .heavy))
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Capsule().fill(Theme.miss))
        .shadow(color: Theme.miss.opacity(0.6), radius: 14)
    }
}

struct NeonButton: View {
    let title: String
    var systemImage: String?
    var color: Color = Theme.pink
    var filled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            label
        }
        .buttonStyle(.plain)
    }

    var label: some View {
        HStack(spacing: 10) {
            if let systemImage { Image(systemName: systemImage) }
            Text(title)
        }
        .font(Theme.body(19, weight: .heavy))
        .foregroundStyle(filled ? Color.black : color)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 17)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(filled ? color : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(color, lineWidth: filled ? 0 : 2)
        )
        .shadow(color: filled ? color.opacity(0.5) : .clear, radius: 16)
    }
}

// MARK: - Preparing

private struct PreparingView: View {
    let song: Song
    let onExit: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 18) {
                ProgressView()
                    .tint(Theme.pink)
                    .scaleEffect(1.6)
                Text("Pregătim scena…")
                    .font(Theme.display(28))
                    .foregroundStyle(.white)
                Text("\(song.title) · \(song.artist)")
                    .font(Theme.body(16))
                    .foregroundStyle(Theme.textSecondary)
            }
            VStack {
                HStack {
                    Spacer()
                    ExitButton(action: onExit)
                }
                Spacer()
            }
            .padding(20)
        }
    }
}

// MARK: - Calibration

private struct CalibrationView: View {
    let song: Song
    let progress: Double
    let faceVisible: Bool
    let onExit: () -> Void

    var body: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0.25), .black.opacity(0.8)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 26) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title.uppercased())
                            .font(Theme.display(20))
                            .foregroundStyle(.white)
                        Text(song.artist)
                            .font(Theme.body(14))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    ExitButton(action: onExit)
                }

                Spacer()

                ZStack {
                    Circle()
                        .stroke(.white.opacity(0.15), lineWidth: 14)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Theme.pink, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: Theme.pink.opacity(0.8), radius: 12)
                        .animation(.linear(duration: 0.1), value: progress)
                    VStack(spacing: 6) {
                        Image(systemName: "mouth.fill")
                            .font(.system(size: 54, weight: .bold))
                            .foregroundStyle(.white)
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(Theme.display(22))
                            .monospacedDigit()
                            .foregroundStyle(Theme.pink)
                    }
                }
                .frame(width: 210, height: 210)

                VStack(spacing: 8) {
                    Text("Ține gura închisă și relaxată")
                        .font(Theme.display(30))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Text("Învățăm cum arată buzele tale în repaus.")
                        .font(Theme.body(16))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }

                if !faceVisible {
                    FaceLostBanner()
                        .transition(.scale.combined(with: .opacity))
                }

                Spacer()
            }
            .padding(20)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: faceVisible)
        }
    }
}

// MARK: - Finishing

private struct FinishingBadge: View {
    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(Theme.lime)
                .scaleEffect(1.4)
            Text("Numărăm punctele…")
                .font(Theme.display(26))
                .foregroundStyle(.white)
        }
        .padding(28)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.black.opacity(0.8)))
    }
}

// MARK: - Error

private struct TakeErrorView: View {
    let message: String
    let opensSettings: Bool
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 60, weight: .bold))
                .foregroundStyle(Theme.miss)
            Text("Ups!")
                .font(Theme.display(40))
                .foregroundStyle(.white)
            Text(message)
                .font(Theme.body(18))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Spacer()
            if opensSettings {
                NeonButton(title: "Deschide Setări", systemImage: "gearshape.fill", color: Theme.cyan) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
            NeonButton(title: "Închide", color: Theme.pink, action: onClose)
        }
        .padding(24)
    }
}
