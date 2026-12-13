import QuartzCore
import SwiftUI

/// One phone's side of a 1v1 duel: discovery, challenge, clock sync, synchronized start,
/// the opponent's live numbers and video. Lives for the whole signed-in app.
@MainActor
final class DuelSession: ObservableObject {
    enum Stage: Equatable {
        case idle
        /// Choosing whom to challenge and on which song.
        case picking
        /// I sent a challenge and wait for the answer.
        case inviting
        /// Someone challenged me.
        case incoming
        /// Connected: the battle take flow is on screen.
        case battle
        /// Something went wrong; the message is shown with a way back.
        case failed(String)
    }

    struct NearbyPlayer: Identifiable, Equatable {
        let peer: DuelPeer
        var id: String { peer.id }
        var handle: String { peer.handle }
    }

    static let startLead: TimeInterval = 2.0
    static let pingRounds = 10

    // MARK: Published

    @Published private(set) var stage: Stage = .idle
    @Published private(set) var nearby: [NearbyPlayer] = []
    @Published private(set) var rivalHandle = ""
    @Published private(set) var songId = ""
    @Published private(set) var isInviter = false
    /// When the invite was sent or received, for the 30 s countdown ring.
    @Published private(set) var inviteSentAt = Date()
    /// Bumped on every rematch so the take flow restarts from scratch.
    @Published private(set) var run = 0

    @Published private(set) var rivalReady = false
    @Published private(set) var rival = DuelLiveState()
    @Published private(set) var rivalFinal: DuelFinal?
    @Published private(set) var rivalLeft = false
    @Published private(set) var hasRivalVideo = false
    /// The invite was accepted and the phones are shaking hands.
    @Published private(set) var isConnecting = false

    /// Called for each word the opponent got judged on.
    var onRivalJudged: ((Judgement, Int) -> Void)?
    /// Every state update from the opponent (score, combo, sync).
    var onRivalState: ((DuelLiveState) -> Void)?
    /// Every word the opponent's phone judged.
    var onRivalWord: ((WordResult) -> Void)?
    /// Called with the local host time at which the song must start.
    var onStart: ((TimeInterval) -> Void)?

    /// Frames from the opponent are drawn straight into these views (no SwiftUI diffing at 15 fps).
    let rivalVideoView = DuelFrameView()
    let rivalMirrorView = DuelFrameView()
    /// My camera and lips close-up go out through this; the take wires it to the tracker.
    let videoSender = DuelVideoSender()

    private let link: DuelLink
    private var pendingAnswer: ((Bool) -> Void)?
    private var reader: DuelVideoReceiver?
    private var clockOffset: TimeInterval = 0
    private var bestRTT: TimeInterval = .infinity
    private var pongs = 0
    private var meReady = false
    private var startSent = false
    private var timeoutTask: Task<Void, Never>?
    private var lastStateSent: TimeInterval = 0
    private var videoWatch: Task<Void, Never>?
    /// No picture from the opponent for this long during the duel: reconnect the video.
    static let videoStall: TimeInterval = 3.5
    /// No picture at all this long after the duel connected (or after the last restart): reconnect.
    static let videoFirstWait: TimeInterval = 5

    init() {
        link = DuelLink(handle: Services.profile?.handle ?? "")
        link.onNearbyChanged = { [weak self] peers in
            self?.nearby = peers.map { NearbyPlayer(peer: $0) }.sorted { $0.handle < $1.handle }
        }
        link.onInvite = { [weak self] peer, invite, answer in
            self?.received(from: peer, invite: invite, answer: answer)
        }
        link.onConnecting = { [weak self] in
            guard let self, self.stage == .inviting else { return }
            // Accepted: the answer timeout no longer applies, the link retries the handshake itself.
            self.timeoutTask?.cancel()
            self.isConnecting = true
        }
        link.onConnected = { [weak self] _ in self?.connected() }
        link.onDisconnected = { [weak self] _ in self?.disconnected() }
        link.onMessage = { [weak self] in self?.handle($0) }
        link.onVideo = { [weak self] in self?.receive(video: $0) }
    }

    var song: Song? { Services.library?.song(id: songId) }

    // MARK: Discovery

    func startDiscovery() {
        link.startDiscovery(handle: Services.profile?.handle ?? "")
    }

    func stopDiscovery() {
        link.stopDiscovery()
        switch stage {
        case .picking, .incoming:
            decline()
        case .inviting:
            cancelChallenge()
        default:
            break
        }
    }

    // MARK: Challenge

    func openChallenge() {
        guard stage == .idle else { return }
        startDiscovery()
        // The picker slides its own card up; the cover itself appears without the system slide.
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { stage = .picking }
    }

    func closeChallenge() {
        guard stage == .picking else { return }
        stage = .idle
    }

    func challenge(_ player: NearbyPlayer, songId: String) {
        guard stage == .picking else { return }
        prepareRun(rival: player.handle, songId: songId, inviter: true)
        stage = .inviting
        link.invite(player.peer, songId: songId)
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(DuelLink.inviteTimeout + 1))
            guard let self, !Task.isCancelled, self.stage == .inviting else { return }
            self.fail("@\(self.rivalHandle) n-a răspuns la provocare.")
        }
    }

    func cancelChallenge() {
        link.disconnect()
        reset()
    }

    func accept() {
        guard stage == .incoming, let answer = pendingAnswer else { return }
        pendingAnswer = nil
        answer(true)
        stage = .inviting   // until the session connects
    }

    func decline() {
        pendingAnswer?(false)
        pendingAnswer = nil
        reset()
    }

    private func received(from peer: DuelPeer, invite: DuelLink.Invite, answer: @escaping (Bool) -> Void) {
        guard stage == .idle || stage == .picking, Services.library?.song(id: invite.songId) != nil else {
            answer(false)
            return
        }
        prepareRun(rival: peer.handle, songId: invite.songId, inviter: false)
        pendingAnswer = answer
        stage = .incoming
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(DuelLink.inviteTimeout))
            guard let self, !Task.isCancelled, self.stage == .incoming else { return }
            self.decline()
        }
    }

    private func prepareRun(rival: String, songId: String, inviter: Bool) {
        timeoutTask?.cancel()
        rivalHandle = rival
        self.songId = songId
        isInviter = inviter
        inviteSentAt = Date()
        clearRunState()
        clockOffset = 0
        bestRTT = .infinity
        pongs = 0
        rivalLeft = false
        isConnecting = false
    }

    private func clearRunState() {
        rivalReady = false
        rival = DuelLiveState()
        rivalFinal = nil
        meReady = false
        startSent = false
        lastStateSent = 0
    }

    // MARK: Connection

    private func connected() {
        timeoutTask?.cancel()
        isConnecting = false
        stage = .battle
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if isInviter { syncClock() }
        startVideoWatch()
    }

    /// Keeps the opponent's camera alive for the whole duel: when no picture has come out of the decoder for a
    /// few seconds, the video connection is opened again (the inviter does it; the invitee asks for it).
    private func startVideoWatch() {
        videoWatch?.cancel()
        videoSender.rivalFrames.resetWatch()
        videoWatch = Task { [weak self] in
            var since = CACurrentMediaTime()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, self.stage == .battle else { return }
                // Once the opponent finished, their camera stops on purpose.
                guard self.rivalFinal == nil, !self.rivalLeft else { since = CACurrentMediaTime(); continue }
                let now = CACurrentMediaTime()
                let stalled: Bool
                if let gap = self.videoSender.rivalFrames.sinceLastPicture {
                    stalled = gap > Self.videoStall && now - since > Self.videoStall
                } else {
                    stalled = now - since > Self.videoFirstWait
                }
                guard stalled else { continue }
                NSLog("%@", "[Duel] no camera from @\(self.rivalHandle), reconnecting video")
                if self.isInviter { self.link.restartVideo() } else { self.link.send(.restartVideo) }
                self.videoSender.rivalFrames.resetWatch()
                since = now
            }
        }
    }

    private func disconnected() {
        switch stage {
        case .inviting:
            if isConnecting {
                fail("Nu ne-am putut conecta la @\(rivalHandle). Încercați din nou, mai aproape.")
            } else {
                fail(isInviter ? "@\(rivalHandle) n-a acceptat provocarea." : "Nu ne-am putut conecta la @\(rivalHandle).")
            }
        case .battle:
            rivalLeft = true
            // After both finals the results stay on screen; mid-take the duel cannot go on.
            if rivalFinal == nil { fail("Duelul s-a întrerupt. @\(rivalHandle) a ieșit.") }
            teardownMedia()
        default:
            break
        }
    }

    /// The take calls this when the player leaves the duel.
    func leave() {
        link.send(.leave)
        let l = link
        Task {
            // Give the leave message a moment to go out.
            try? await Task.sleep(for: .milliseconds(250))
            l.disconnect()
        }
        teardownMedia()
        reset()
    }

    func dismissFailure() {
        link.disconnect()
        teardownMedia()
        reset()
    }

    private func fail(_ message: String) {
        timeoutTask?.cancel()
        pendingAnswer?(false)
        pendingAnswer = nil
        link.disconnect()
        teardownMedia()
        stage = .failed(message)
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    private func reset() {
        timeoutTask?.cancel()
        isConnecting = false
        stage = .idle
        clearRunState()
        rivalLeft = false
    }

    private func teardownMedia() {
        videoWatch?.cancel()
        videoWatch = nil
        videoSender.detach()
        reader?.stop()
        reader = nil
        hasRivalVideo = false
        rivalVideoView.clear()
        rivalMirrorView.clear()
        onStart = nil
        onRivalJudged = nil
        onRivalState = nil
        onRivalWord = nil
    }

    // MARK: Clock sync and start

    private func syncClock() {
        Task { [weak self] in
            for _ in 0..<Self.pingRounds {
                guard let self, self.stage == .battle else { return }
                self.link.send(.ping(t0: CACurrentMediaTime()))
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }

    /// The take calls this when calibration is done.
    func markReady() {
        meReady = true
        link.send(.ready)
        maybeStart()
    }

    private func maybeStart() {
        guard isInviter, meReady, rivalReady, !startSent, stage == .battle else { return }
        startSent = true
        let local = CACurrentMediaTime() + Self.startLead
        link.send(.start(hostTime: local + clockOffset))
        onStart?(local)
    }

    // MARK: Live

    /// About 20 Hz: my score, combo and lips go to the opponent.
    func publish(score: Int, combo: Int, sync: Double, faceVisible: Bool, lips: LipShape) {
        let now = CACurrentMediaTime()
        guard now - lastStateSent >= 0.05 else { return }
        lastStateSent = now
        link.send(.state(DuelLiveState(score: score, combo: combo, sync: sync, faceVisible: faceVisible, lips: lips)),
                  reliable: false)
    }

    func publish(judged result: WordResult) {
        link.send(.word(result))
    }

    func publish(final: DuelFinal) {
        link.send(.final(final))
    }

    /// Restart on the same song, on both phones.
    func rematch() {
        guard stage == .battle, !rivalLeft else { return }
        link.send(.rematch)
        startRematch()
    }

    private func startRematch() {
        clearRunState()
        run += 1
        // The opponent's camera paused between takes: give it a fresh grace period.
        startVideoWatch()
    }

    // MARK: Messages

    private func handle(_ message: DuelMessage) {
        switch message {
        case .ping(let t0):
            link.send(.pong(t0: t0, t1: CACurrentMediaTime()))
        case .pong(let t0, let t1):
            let now = CACurrentMediaTime()
            let rtt = now - t0
            pongs += 1
            if rtt < bestRTT {
                bestRTT = rtt
                clockOffset = t1 - (t0 + now) / 2
            }
        case .ready:
            rivalReady = true
            maybeStart()
        case .start(let hostTime):
            startSent = true
            onStart?(hostTime)
        case .state(let s):
            rival = s
            onRivalState?(s)
        case .judged(let raw, let points):
            if let j = Judgement(rawValue: raw) { onRivalJudged?(j, points) }
        case .word(let result):
            onRivalJudged?(result.judgement, result.points)
            onRivalWord?(result)
        case .final(let f):
            rivalFinal = f
        case .rematch:
            startRematch()
        case .restartVideo:
            if isInviter { link.restartVideo() }
        case .leave:
            rivalLeft = true
            if rivalFinal == nil, stage == .battle { fail("@\(rivalHandle) a ieșit din duel.") }
        }
    }

    private func receive(video wire: DuelWire) {
        guard stage == .battle else {
            NSLog("%@", "[Duel] video arrived outside the battle (\(stage)), ignored")
            return
        }
        NSLog("%@", "[Duel] video attached")
        videoSender.attach(wire)
        reader?.stop()
        let feed = FrameFeed(video: rivalVideoView, mirror: rivalMirrorView) { [weak self] in
            self?.hasRivalVideo = true
        }
        let playout = rivalVideoView.playout
        let frames = videoSender.rivalFrames
        let first = FirstFlag()
        let r = DuelVideoReceiver(wire: wire, frames: videoSender.rivalFrames) { frame in
            switch frame {
            case .camera(let sample):
                // Straight to the layer from the decode thread: the main thread is busy animating.
                playout.enqueue(sample, lag: frames.playoutLag)
                if first.take() {
                    DispatchQueue.main.async { MainActor.assumeIsolated { feed.firstCamera() } }
                }
            case .mirror:
                DispatchQueue.main.async { MainActor.assumeIsolated { feed.show(frame) } }
            }
        }
        reader = r
        r.start()
    }
}

/// Routes decoded frames to the two views (main thread).
@MainActor
private final class FrameFeed {
    let video: DuelFrameView
    let mirror: DuelFrameView
    let firstFrame: () -> Void
    private var gotFirst = false

    init(video: DuelFrameView, mirror: DuelFrameView, firstFrame: @escaping () -> Void) {
        self.video = video
        self.mirror = mirror
        self.firstFrame = firstFrame
    }

    func show(_ frame: DuelIncomingFrame) {
        if case .mirror(let image) = frame { mirror.show(image) }
    }

    func firstCamera() {
        guard !gotFirst else { return }
        gotFirst = true
        firstFrame()
    }
}

/// True exactly once, from any thread.
private final class FirstFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func take() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
