import AVFoundation
import SwiftUI

/// "Mulțumește": the artist films a short video for a fan. Camera with one record/stop button,
/// then a review screen that is the confirmation ("Gata de trimis?"), then the send and a burst.
/// The video lands in the shared inbox and the BuzeleTale app shows it as a notification.
struct ThankYouRecorder: View {
    let fan: Fan
    var onSent: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var camera = CameraRecorder()
    @State private var phase: Phase = .camera
    @State private var sendProgress: Double = 0
    @State private var sendError: String?

    enum Phase: Equatable { case camera, review(URL), sending(URL), sent }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch phase {
            case .camera:
                cameraScreen.transition(.opacity)
            case .review(let url), .sending(let url):
                reviewScreen(url).transition(.opacity.combined(with: .scale(scale: 1.04)))
            case .sent:
                SentBurst(fan: fan, reduceMotion: reduceMotion).transition(.opacity)
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.86), value: phase)
        .statusBarHidden()
        .task { await camera.start() }
        .onChange(of: camera.recordedURL) { _, url in
            guard let url else { return }
            camera.stopPreview()
            Self.usePlaybackAudio()
            phase = .review(url)
        }
        .onDisappear {
            camera.stopPreview()
            Self.usePlaybackAudio()
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: camera.isRecording)
        .sensoryFeedback(.success, trigger: phase == .sent)
        .alert("Nu s-a putut trimite", isPresented: Binding(get: { sendError != nil }, set: { if !$0 { sendError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sendError ?? "")
        }
    }

    // MARK: Camera

    private var cameraScreen: some View {
        ZStack {
            if camera.isReady || camera.isRecording {
                CameraPreview(session: camera.session).ignoresSafeArea()
            } else if let failure = camera.failure {
                unavailable(failure)
            } else {
                ProgressView().tint(ST.cyan).controlSize(.large)
            }

            VStack(spacing: 0) {
                topBar
                if !camera.isRecording && camera.failure == nil {
                    prompt.padding(.top, 22).transition(.opacity.combined(with: .move(edge: .top)))
                }
                Spacer()
                recordControl
                    .padding(.bottom, 24)
            }
            .background(alignment: .top) { shade(top: true) }
            .background(alignment: .bottom) { shade(top: false) }
            .animation(.snappy, value: camera.isRecording)
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(.ultraThinMaterial))
            }
            .buttonStyle(.plain)
            .disabled(camera.isRecording)
            .opacity(camera.isRecording ? 0.35 : 1)
            Spacer()
            if camera.isRecording, let start = camera.startedAt {
                RecTimer(start: start)
            } else {
                fanChip
            }
            Spacer()
            Color.clear.frame(width: 40, height: 40)
        }
        .padding(.horizontal, ST.gutter)
        .padding(.top, 12)
    }

    private var fanChip: some View {
        HStack(spacing: 8) {
            FanAvatar(fan: fan, size: 26)
            Text("Pentru \(fan.handle)").font(ST.font(15, .black)).foregroundStyle(.white).lineLimit(1)
        }
        .padding(.leading, 5).padding(.trailing, 14)
        .frame(height: 36)
        .background(Capsule().fill(.ultraThinMaterial))
    }

    private var prompt: some View {
        VStack(spacing: 8) {
            Text("👑 FANUL NR. 1")
                .font(ST.font(12, .black)).tracking(1.4)
                .foregroundStyle(.black)
                .padding(.horizontal, 10).frame(height: 24)
                .background(Capsule().fill(ST.gold))
            Text("Spune-i un mulțumesc")
                .font(ST.font(30, .black)).foregroundStyle(.white)
                .shadow(color: .black.opacity(0.6), radius: 10)
            Text("Până la 30 de secunde, direct pe telefonul fanului.")
                .font(ST.font(15, .semibold)).foregroundStyle(.white.opacity(0.85))
                .shadow(color: .black.opacity(0.6), radius: 8)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 30)
    }

    private var recordControl: some View {
        VStack(spacing: 12) {
            Button {
                camera.isRecording ? camera.stop() : camera.record()
            } label: {
                RecordButton(recording: camera.isRecording, start: camera.startedAt)
            }
            .buttonStyle(.plain)
            .disabled(!camera.isReady)
            .opacity(camera.isReady ? 1 : 0.4)
            .accessibilityLabel(camera.isRecording ? "Oprește înregistrarea" : "Începe înregistrarea")
            Text(camera.isRecording ? "Apasă ca să oprești" : "Apasă ca să începi")
                .font(ST.font(14, .heavy)).foregroundStyle(.white.opacity(0.9))
                .contentTransition(.opacity)
        }
    }

    private func unavailable(_ text: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "video.slash.fill").font(.system(size: 40, weight: .bold)).foregroundStyle(ST.cyan)
            Text(text).font(ST.font(17, .heavy)).foregroundStyle(.white).multilineTextAlignment(.center)
            Button("Deschide Setările") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .font(ST.font(15, .black)).foregroundStyle(ST.cyan)
        }
        .padding(40)
    }

    private func shade(top: Bool) -> some View {
        LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: top ? .top : .bottom, endPoint: top ? .bottom : .top)
            .frame(height: 220)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }

    // MARK: Review = confirmation

    private func reviewScreen(_ url: URL) -> some View {
        let sending: Bool = { if case .sending = phase { return true } else { return false } }()
        return ZStack {
            LoopingVideo(url: url).ignoresSafeArea()
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    fanChip
                    Text("Gata de trimis?")
                        .font(ST.font(30, .black)).foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 10)
                }
                .padding(.top, 12)
                Spacer()
                if sending {
                    sendingBar
                } else {
                    HStack(spacing: 12) {
                        Button {
                            camera.discard()
                            phase = .camera
                            Task { await camera.start() }
                        } label: {
                            Label("Refă", systemImage: "arrow.counterclockwise")
                                .font(ST.font(17, .black)).foregroundStyle(.white)
                                .frame(width: 110, height: 58)
                                .background(Capsule().fill(.ultraThinMaterial))
                        }
                        Button { send(url) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "paperplane.fill")
                                Text("Trimite").lineLimit(1)
                            }
                            .font(ST.font(19, .black)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 58)
                            .background(Capsule().fill(ST.pink))
                            .shadow(color: ST.pink.opacity(0.6), radius: 18)
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, ST.gutter)
                }
            }
            .padding(.bottom, 24)
            .background(alignment: .top) { shade(top: true) }
            .background(alignment: .bottom) { shade(top: false) }
        }
    }

    private var sendingBar: some View {
        VStack(spacing: 10) {
            Text("Se trimite către \(fan.handle)…").font(ST.font(16, .black)).foregroundStyle(.white)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2))
                    Capsule().fill(LinearGradient(colors: [ST.pink, ST.cyan], startPoint: .leading, endPoint: .trailing))
                        .frame(width: g.size.width * sendProgress)
                        .shadow(color: ST.pink.opacity(0.8), radius: 8)
                }
            }
            .frame(height: 8)
        }
        .padding(.horizontal, 36)
        .frame(height: 58)
    }

    private func send(_ url: URL) {
        phase = .sending(url)
        sendProgress = 0
        withAnimation(.easeInOut(duration: 1.3)) { sendProgress = 1 }
        Task {
            let result: Result<Void, Error> = await Task.detached {
                Result { try FanBridge.deliver(videoAt: url, to: fan.id) }
            }.value
            try? await Task.sleep(for: .seconds(1.35))
            switch result {
            case .success:
                try? FileManager.default.removeItem(at: url)
                phase = .sent
                onSent()
                try? await Task.sleep(for: .seconds(2.2))
                dismiss()
            case .failure:
                phase = .review(url)
                sendError = "Mai încearcă o dată."
            }
        }
    }

    private static func usePlaybackAudio() {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }
}

/// Big round record button: pink dot at rest, red square while recording, with a 30 s ring.
private struct RecordButton: View {
    let recording: Bool
    let start: Date?

    var body: some View {
        TimelineView(.animation(paused: !recording)) { tl in
            let elapsed = start.map { tl.date.timeIntervalSince($0) } ?? 0
            let progress = min(1, elapsed / CameraRecorder.maxSeconds)
            ZStack {
                Circle().stroke(.white.opacity(0.9), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(ST.pink, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: ST.pink, radius: 6)
                RoundedRectangle(cornerRadius: recording ? 9 : 33, style: .continuous)
                    .fill(recording ? ST.miss : ST.pink)
                    .frame(width: recording ? 32 : 66, height: recording ? 32 : 66)
                    .shadow(color: (recording ? ST.miss : ST.pink).opacity(0.7), radius: 14)
            }
            .frame(width: 86, height: 86)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: recording)
        }
    }
}

/// "● REC 0:07" while recording.
private struct RecTimer: View {
    let start: Date

    var body: some View {
        TimelineView(.periodic(from: start, by: 0.5)) { tl in
            let s = Int(tl.date.timeIntervalSince(start))
            let on = Int(tl.date.timeIntervalSince(start) * 2) % 2 == 0
            HStack(spacing: 8) {
                Circle().fill(ST.miss).frame(width: 10, height: 10).opacity(on ? 1 : 0.3)
                Text(String(format: "REC %d:%02d", s / 60, s % 60))
                    .font(ST.font(16, .black)).monospacedDigit().foregroundStyle(.white)
            }
            .padding(.horizontal, 14).frame(height: 36)
            .background(Capsule().fill(.black.opacity(0.55)))
        }
    }
}

/// The payoff: check mark pops, hearts fly, "Trimis!".
private struct SentBurst: View {
    let fan: Fan
    let reduceMotion: Bool
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { tl in
            let t = reduceMotion ? 1 : tl.date.timeIntervalSince(start)
            let pop = t < 0.35 ? sin(t / 0.35 * .pi / 2) * 1.15 : 1 + 0.15 * exp(-(t - 0.35) * 6) * cos((t - 0.35) * 18)
            ZStack {
                RadialGradient(colors: [ST.pink.opacity(0.45), .clear], center: .center, startRadius: 0, endRadius: 320)
                    .opacity(min(1, t * 3))
                    .ignoresSafeArea()
                if !reduceMotion {
                    ForEach(0..<18, id: \.self) { i in
                        let a = Double(i) / 18 * 2 * .pi + 0.3
                        let d = 70 + 150 * min(1, t * 1.6) + Double(i % 3) * 22
                        Image(systemName: i % 3 == 0 ? "sparkle" : "heart.fill")
                            .font(.system(size: 14 + CGFloat(i % 4) * 5, weight: .black))
                            .foregroundStyle([ST.pink, ST.cyan, ST.lime, .white][i % 4])
                            .offset(x: cos(a) * d, y: sin(a) * d - 40 * t)
                            .opacity(t < 1.6 ? 1 - t / 1.6 : 0)
                    }
                }
                VStack(spacing: 18) {
                    ZStack {
                        Circle().fill(ST.pink).frame(width: 120, height: 120)
                            .shadow(color: ST.pink.opacity(0.8), radius: 30)
                        Image(systemName: "checkmark")
                            .font(.system(size: 54, weight: .black))
                            .foregroundStyle(.white)
                    }
                    .scaleEffect(pop)
                    Text("Trimis!").font(ST.font(40, .black)).foregroundStyle(.white)
                    Text("\(fan.handle) primește notificarea acum.")
                        .font(ST.font(17, .semibold)).foregroundStyle(ST.muted)
                }
                .opacity(min(1, t * 4))
            }
        }
    }
}
