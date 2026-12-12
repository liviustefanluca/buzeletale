import AVFoundation
import CoreVideo
import Photos
import QuartzCore
import SwiftUI
import UIKit

/// Hands the SongPlayer from the loading task to the main actor (it is not touched concurrently).
private struct PlayerBox: @unchecked Sendable {
    let player: SongPlayer
}

/// Orchestrates one take: prepare → calibrate → countdown/live → results (or reference saved).
@MainActor
final class TakeViewModel: ObservableObject {
    enum Phase: Equatable {
        case preparing
        case calibrating
        /// Battle only: calibrated, waiting for the opponent and the shared start.
        case waitingForRival
        case live
        case finishing
        case results
        case referenceSaved
        /// Practice only: the run is over, offer another one.
        case practiceDone
        case failed(String)
    }

    enum ExportState: Equatable {
        case idle
        case running
        case done(URL)
        case failed(String)
    }

    enum PhotoSaveState: Equatable {
        case idle
        case saving
        case saved
        case failed(String)
    }

    struct Popup: Identifiable, Equatable {
        let id = UUID()
        let judgement: Judgement
        let points: Int
        let tilt: Double
        let dx: CGFloat
        let dy: CGFloat
    }

    struct Counts: Equatable {
        var perfect = 0
        var good = 0
        var almost = 0
        var miss = 0
    }

    struct Rival: Equatable {
        let handle: String
        let score: Int
    }

    // Timing constants (seconds).
    static let calibrationSeconds: TimeInterval = 3
    static let countdownSeconds: TimeInterval = 3
    static let resultsMusicVolume: Float = 0.3
    static let scheduleDelay: TimeInterval = 0.25
    static let ingestLeadIn: TimeInterval = 0.3
    /// The clip's end card starts this long after takeEnd, once the scorer has the final score (takeEnd + 0.5).
    static let endCardDelay: TimeInterval = 0.5
    static let faceLostAfter: TimeInterval = 0.5

    let song: Song
    let mode: TakeMode
    let takeLines: [LyricLine]
    let leadIn: TimeInterval
    let tracker: FaceTracking
    let ghost: GhostRun?
    /// The live opponent link (battle mode only).
    let duel: DuelSession?
    let handle: String
    /// #1 on the board before this take.
    let rival: Rival?
    private(set) var tailEnd: TimeInterval

    // MARK: Published UI state

    @Published private(set) var phase: Phase = .preparing
    @Published private(set) var failureOpensSettings = false
    @Published private(set) var calibrationProgress: Double = 0
    @Published private(set) var faceVisible = true
    @Published private(set) var live = LiveScoreState()
    /// Smoothed shape of the player's lips, drives the virtual lips top right.
    @Published private(set) var lipShape = LipShape.rest
    @Published private(set) var popups: [Popup] = []
    @Published private(set) var judgements: [Int: Judgement] = [:]
    @Published private(set) var ghostPassCount = 0
    /// Battle: the opponent's pop-ups, shown on their half.
    @Published private(set) var rivalPopups: [Popup] = []
    @Published var showExitConfirm = false

    // Results
    @Published private(set) var finalScore = 0
    @Published private(set) var rank: Int?
    @Published private(set) var rankIsFinal = false
    @Published private(set) var accuracy: Double = 0
    @Published private(set) var maxCombo = 0
    @Published private(set) var counts = Counts()
    @Published private(set) var exportProgress: Double = 0
    @Published private(set) var exportState: ExportState = .idle {
        didSet { if case .done = exportState { stopMusicForClip() } }
    }
    @Published private(set) var photoSaveState: PhotoSaveState = .idle
    @Published private(set) var referenceSampleCount = 0

    // MARK: Private state

    private let clock = SongClock()
    private let sink: FrameSink
    private let haptic = UIImpactFeedbackGenerator(style: .light)
    private var scorer: LipSyncScoring?
    private var player: SongPlayer?
    private var loudness: LoudnessCurve = .flat
    private var reference: ReferenceTrack?
    private var recorder: TakeRecording?
    /// Battle only: saves both players' video streams for the split-screen clip.
    /// Battle: the opponent's score curve for the clip's top half, and the last verdict time passed on.
    private var rivalTicks: [ScoreTick] = []
    private var rivalTicksSent: TimeInterval = 0
    private var lastRivalDecided: TimeInterval = 0
    private var ticksSentToVideo = 0
    private var recordingStartError: String?
    private var samples: [FaceSample] = []
    private var practiceLogSaved = false
    private var neutral: [FaceSample] = []
    private var calibrationAccum: TimeInterval = 0
    private var lastCalibrationHost: TimeInterval?
    private var lastTrackedHost: TimeInterval = 0
    private var startedAt: Date?
    private var scorerFinished = false
    private var tailHandled = false
    private var wasAheadOfGhost = false
    @Published private(set) var log: TakeLog?
    private var submitted = false
    private var started = false
    private var tornDown = false
    private var trackerStopped = false
    private var loopTask: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?
    /// Verdicts decided since the last sample, sent to the opponent.
    private var decidedForDuel: [WordResult] = []

    init(song: Song, mode: TakeMode, duel: DuelSession? = nil) {
        self.song = song
        self.mode = mode
        self.duel = mode == .battle ? duel : nil
        self.takeLines = song.takeLines
        self.leadIn = max(0, song.takeStart - max(TakeViewModel.countdownSeconds, song.prepSeconds))
        self.tailEnd = song.takeEnd + song.tailSeconds
        self.sink = FrameSink(clock: clock)
        self.tracker = Services.makeTracker()

        let rawHandle = Services.profile?.handle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.handle = rawHandle.isEmpty ? "anonim" : rawHandle

        let top = Services.leaderboard?.entries(songId: song.id).first
        self.ghost = mode == .compete ? GhostRun(entry: top) : nil
        self.rival = top.map { Rival(handle: $0.handle, score: $0.score) }
    }

    var isCompete: Bool { mode == .compete }
    var isBattle: Bool { mode == .battle }
    var isPractice: Bool { mode == .practice }
    /// Compete and battle are scored; reference only records.
    var isScored: Bool { mode != .reference }

    var showsCamera: Bool {
        guard tracker.isSupported else { return false }
        switch phase {
        case .preparing, .calibrating, .waitingForRival, .live, .finishing: return true
        default: return false
        }
    }

    /// Smooth song time for the overlay (read every display frame).
    func songTimeNow() -> TimeInterval {
        clock.songTime(host: CACurrentMediaTime()) ?? leadIn
    }

    /// Loudness of the original vocal at song time t, 0...1 (0 when the song has no curve).
    func vocalLevel(at t: TimeInterval) -> Double {
        Double(loudness.value(at: t))
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        UIApplication.shared.isIdleTimerDisabled = true
        configureAudioSession()

        guard tracker.isSupported else {
            fail("Telefonul ăsta nu are cameră TrueDepth. Ai nevoie de un iPhone cu Face ID ca să joci.")
            return
        }

        tracker.onSample = Self.makeSampleHandler { [weak self] sample, host in
            self?.handle(sample, host: host)
        }
        tracker.onFrame = Self.makeFrameHandler(sink, video: duel?.videoSender)
        if let sender = duel?.videoSender {
            tracker.onLipsImage = { image in sender.sendMirror(image) }
        }
        // Give the camera a moment to boot before warning about a missing face.
        lastTrackedHost = CACurrentMediaTime() + 1.0
        tracker.start()
        haptic.prepare()

        loopTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(33))
            }
        }

        Task { [weak self] in await self?.prepare() }
    }

    /// Stops everything. Safe to call more than once.
    func tearDown() {
        guard !tornDown else { return }
        // Leaving the results screen before the export finished: keep the score anyway.
        if phase == .results, !submitted { submit(videoPath: nil) }
        // A practice run closed with ✕ before the end still keeps its face samples for tuning.
        if mode == .practice, !practiceLogSaved, !samples.isEmpty { Self.savePracticeLog(buildLog()) }
        tornDown = true
        loopTask?.cancel()
        exportTask?.cancel()
        sink.disarm()
        clock.stop()
        stopTracker()
        player?.stop()
        player = nil
        if let recorder {
            self.recorder = nil
            Task { _ = try? await recorder.finish() }
        }
        duel?.videoSender.rivalFrames.setActive(false)
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Prepare

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            // .playback plays even with the silent switch on.
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            print("[Take] audio session error: \(error)")
        }
    }

    private func prepare() async {
        let url = song.audioURL
        do {
            let box = try await Task.detached(priority: .userInitiated) { () throws -> PlayerBox in
                return PlayerBox(player: try SongPlayer(url: url))
            }.value
            player = box.player
        } catch {
            fail("Nu am putut încărca melodia. (\(error.localizedDescription))")
            return
        }

        if let analyzer = Services.loudness {
            do {
                loudness = try await analyzer.analyze(song)
            } catch {
                print("[Take] loudness failed, using flat curve: \(error)")
                loudness = .flat
            }
        }
        if isScored {
            reference = Services.references?.reference(songId: song.id)
        }

        guard !tornDown, phase == .preparing else { return }

        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .denied || status == .restricted {
            failureOpensSettings = true
            fail("Avem nevoie de cameră ca să-ți vedem buzele. Activeaz-o din Setări.")
            return
        }

        if let player, player.duration > 0 {
            tailEnd = min(song.takeEnd + song.tailSeconds, max(song.takeEnd, player.duration))
        }
        phase = .calibrating
    }

    private func fail(_ message: String) {
        phase = .failed(message)
        sink.disarm()
        stopTracker()
        player?.stop()
    }

    private func stopTracker() {
        guard !trackerStopped else { return }
        trackerStopped = true
        tracker.onSample = nil
        tracker.onFrame = nil
        tracker.onLipsImage = nil
        tracker.stop()
    }

    // MARK: Samples (main thread)

    private func handle(_ sample: FaceSample, host: TimeInterval) {
        guard !tornDown else { return }
        if sample.tracked { lastTrackedHost = host }
        // Untracked: keep the last shape so the lips freeze instead of snapping shut.
        // The virtual lips ease toward this every display frame (LipsEaser), like the Studio editor.
        if sample.tracked { lipShape = LipShape(sample) }

        switch phase {
        case .calibrating:
            guard sample.tracked else {
                lastCalibrationHost = nil
                return
            }
            if let last = lastCalibrationHost {
                calibrationAccum += min(max(host - last, 0), 0.1)
            }
            lastCalibrationHost = host
            neutral.append(sample)
            calibrationProgress = min(1, calibrationAccum / Self.calibrationSeconds)
            if calibrationAccum >= Self.calibrationSeconds { finishCalibration() }

        case .live:
            guard let t = clock.songTime(host: host) else { return }
            var s = sample
            s.t = t
            if t >= leadIn { samples.append(s) }
            if let scorer, !scorerFinished, t >= song.takeStart - Self.ingestLeadIn {
                let decided = scorer.ingest(s)
                apply(decided)
                sendToVideo(decided)
                live = scorer.state
                checkGhost(at: t)
            }
            if let duel {
                for r in decidedForDuel { duel.publish(judged: r) }
                decidedForDuel.removeAll()
                duel.publish(score: live.score, combo: live.combo, sync: live.sync,
                             faceVisible: sample.tracked, lips: lipShape)
            }

        default:
            break
        }
    }

    private func finishCalibration() {
        guard phase == .calibrating else { return }
        if isScored {
            let s = Services.makeScorer(song, loudness, reference)
            s.calibrate(neutral: neutral)
            scorer = s
            live = s.state
        }
        if let duel {
            phase = .waitingForRival
            duel.onStart = { [weak self] hostTime in self?.startTake(at: hostTime) }
            duel.onRivalJudged = { [weak self] judgement, points in self?.rivalJudged(judgement, points: points) }
            duel.onRivalState = { [weak self] state in self?.rivalState(state) }
            duel.onRivalWord = { [weak self] result in self?.rivalWord(result) }
            duel.markReady()
        } else {
            startTake()
        }
    }

    /// The opponent's verdict, shown as a pop-up on their half.
    private func rivalJudged(_ judgement: Judgement, points: Int) {
        let popup = Popup(judgement: judgement,
                          points: points,
                          tilt: Double.random(in: -12...12),
                          dx: CGFloat.random(in: -60...60),
                          dy: CGFloat.random(in: -20...20))
        rivalPopups.append(popup)
        if rivalPopups.count > 3 { rivalPopups.removeFirst(rivalPopups.count - 3) }
        let id = popup.id
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1000))
            self?.rivalPopups.removeAll { $0.id == id }
        }
    }

    // MARK: Take

    /// `hostTime`: battle start shared with the opponent (CACurrentMediaTime clock); nil starts right away.
    private func startTake(at hostTime: TimeInterval? = nil) {
        guard !tornDown, phase == .calibrating || phase == .waitingForRival else { return }
        guard let player else {
            fail("Melodia nu e pregătită.")
            return
        }
        startedAt = Date()

        if mode == .compete || duel != nil {
            let rec = Services.makeRecorder()
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("take-\(UUID().uuidString).mp4")
            do {
                let endCard = song.takeEnd + Self.endCardDelay
                var overlay = LiveOverlaySpec(song: song, handle: handle, endCardSongTime: endCard,
                                              holdFrom: song.takeEnd)
                if let duel {
                    // Battle: the opponent fills the top half; the winner card waits for their final score,
                    // so the camera stops where the card starts and the card plays over the last frame.
                    overlay.duel = DuelOverlaySpec(rivalHandle: duel.rivalHandle, rivalFrames: duel.videoSender.rivalFrames)
                    duel.videoSender.rivalFrames.setActive(true)
                    rivalTicks = []
                    rivalTicksSent = 0
                    lastRivalDecided = 0
                }
                try rec.start(outputURL: url, overlay: overlay)
                recorder = rec
                let lo = max(leadIn + 0.5, song.takeStart - 2.0)  // clip starts on the last 2 s of the countdown
                let hi = duel != nil ? endCard : tailEnd
                sink.arm(recorder: rec, window: lo...max(lo, hi))
            } catch {
                recordingStartError = "Clipul nu s-a putut înregistra: \(error.localizedDescription)"
                print("[Take] recorder start failed: \(error)")
            }
        }

        let latency = AVAudioSession.sharedInstance().outputLatency
        let hostStart: TimeInterval
        do {
            let delay = hostTime.map { max(0.02, $0 - CACurrentMediaTime()) } ?? Self.scheduleDelay
            hostStart = try player.play(from: leadIn, delay: delay)
        } catch {
            fail("Nu am putut porni muzica.")
            return
        }
        clock.start(leadIn: leadIn, hostStart: hostStart, outputLatency: latency)
        phase = .live
    }

    /// ~30 Hz housekeeping: face-lost warning and end-of-take transitions.
    private func tick() {
        guard !tornDown else { return }
        let now = CACurrentMediaTime()
        let visible = now - lastTrackedHost <= Self.faceLostAfter
        if visible != faceVisible { faceVisible = visible }

        guard phase == .live, let t = clock.songTime(host: now) else { return }
        if isScored, !scorerFinished, t >= song.takeEnd + 0.5 {
            finishScorer()
        }
        if !tailHandled, t >= tailEnd {
            tailHandled = true
            Task { [weak self] in await self?.endTake() }
        }
    }

    private func finishScorer() {
        guard let scorer, !scorerFinished else { return }
        scorerFinished = true
        let decided = scorer.finish(at: song.takeEnd)
        apply(decided)
        live = scorer.state
        if let duel {
            for r in decidedForDuel { duel.publish(judged: r) }
            decidedForDuel.removeAll()
            duel.publish(score: live.score, combo: live.combo, sync: live.sync, faceVisible: faceVisible, lips: lipShape)
        }
        sendToVideo(decided)
        // The clip's end card needs the final score now: frames from takeEnd wait for it.
        // A battle's card also needs the opponent's final, so its frames go out now and the card comes later.
        if let recorder, duel != nil {
            recorder.overlayRelease()
        } else if let recorder {
            let log = buildLog()
            let rank = Services.leaderboard?.prospectiveRank(songId: song.id, score: log.finalScore)
            recorder.overlayFinish(log: log, rank: rank)
        }
    }

    /// Passes new verdicts, and the score ticks when they changed, to the recorder's burned-in overlay.
    private func sendToVideo(_ decided: [WordResult]) {
        guard let recorder, let scorer else { return }
        let ticks = scorer.ticks
        let newTicks = ticks.count != ticksSentToVideo
        guard !decided.isEmpty || newTicks else { return }
        ticksSentToVideo = ticks.count
        recorder.overlayUpdate(results: decided, ticks: newTicks ? ticks : nil)
    }

    private func apply(_ results: [WordResult]) {
        if duel != nil { decidedForDuel.append(contentsOf: results) }
        for r in results {
            judgements[r.wordId] = r.judgement
            let popup = Popup(judgement: r.judgement,
                              points: r.points,
                              tilt: Double.random(in: -12...12),
                              dx: CGFloat.random(in: -70...70),
                              dy: CGFloat.random(in: -30...20))
            popups.append(popup)
            if popups.count > 4 { popups.removeFirst(popups.count - 4) }
            if r.judgement == .perfect {
                haptic.impactOccurred()
                haptic.prepare()
            }
            let id = popup.id
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1000))
                self?.popups.removeAll { $0.id == id }
            }
        }
    }

    private func checkGhost(at t: TimeInterval) {
        guard let ghost else { return }
        let ahead = live.score > ghost.score(at: t) && live.score > 0
        if ahead && !wasAheadOfGhost { ghostPassCount += 1 }
        wasAheadOfGhost = ahead
    }

    private func endTake() async {
        guard phase == .live, !tornDown else { return }
        phase = .finishing
        sink.disarm()
        fadeOutAudio()
        stopTracker()
        // The clock keeps running so the overlay stays on the take's end while we finish.

        if mode == .reference {
            saveReference()
            return
        }

        finishScorer()

        if mode == .practice {
            let log = buildLog()   // fills the word counts for the practice screen
            Self.savePracticeLog(log)
            practiceLogSaved = true
            phase = .practiceDone
            return
        }

        var raw: RecordedTake?
        var recordError = recordingStartError
        if let rec = recorder, duel == nil {
            recorder = nil
            do {
                raw = try await rec.finish()
            } catch {
                recordError = "Clipul nu s-a putut înregistra: \(error.localizedDescription)"
            }
        }
        guard !tornDown else { return }

        let log = buildLog()
        self.log = log
        finalScore = log.finalScore
        accuracy = log.accuracy
        maxCombo = log.maxCombo
        if let duel {
            duel.publish(final: DuelFinal(score: log.finalScore, accuracy: log.accuracy,
                                          maxCombo: log.maxCombo, perfect: counts.perfect))
            submitted = true   // battles stay off the leaderboard
            phase = .results
            if let rec = recorder {
                recorder = nil
                exportState = .running
                exportProgress = 0
                exportTask = Task { [weak self] in await self?.finishDuelClip(rec, duel: duel, log: log) }
            } else {
                exportState = .failed(recordError ?? "Clipul duelului nu s-a putut înregistra.")
            }
            return
        }
        rank = Services.leaderboard?.prospectiveRank(songId: song.id, score: log.finalScore)
        phase = .results

        if let raw {
            exportTask = Task { [weak self] in await self?.export(raw: raw, log: log) }
        } else {
            submit(videoPath: nil)
            exportState = .failed(recordError ?? "Clipul nu s-a putut înregistra.")
        }
    }

    /// Duck the song under the results screen instead of stopping it; tearDown() stops it.
    private func fadeOutAudio() {
        guard let p = player else { return }
        p.setVolume(Self.resultsMusicVolume, fadeDuration: 1.2)
    }

    /// Practice runs are not ranked, but their face samples are kept (last 10, never shown in the app) so mouth
    /// shapes can be tuned from real faces: Application Support/BuzeleTale/PracticeLogs/<song>-<time>.json.
    private static func savePracticeLog(_ log: TakeLog) {
        let dir = LibraryFiles.directory("PracticeLogs")
        let stamp = Int(log.startedAt.timeIntervalSince1970)
        let url = dir.appendingPathComponent("\(LibraryFiles.safeName(log.songId))-\(stamp).json")
        DispatchQueue.global(qos: .utility).async {
            guard let data = try? JSONEncoder().encode(log) else { return }
            try? data.write(to: url, options: .atomic)
            let fm = FileManager.default
            let old = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                .sorted { a, b in
                    let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                    let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                    return da > db
                }
                .dropFirst(10)
            for u in old { try? fm.removeItem(at: u) }
        }
    }

    private func buildLog() -> TakeLog {
        let words = scorer?.results ?? []
        var c = Counts()
        for w in words {
            switch w.judgement {
            case .perfect: c.perfect += 1
            case .good: c.good += 1
            case .almost: c.almost += 1
            case .miss: c.miss += 1
            }
        }
        counts = c
        let acc = words.isEmpty ? 0 : Double(c.perfect + c.good) / Double(words.count)
        let state = scorer?.state ?? live
        let combo = max(state.maxCombo, words.map(\.combo).max() ?? 0)
        return TakeLog(songId: song.id,
                       handle: handle,
                       startedAt: startedAt ?? Date(),
                       takeStart: song.takeStart,
                       takeEnd: song.takeEnd,
                       words: words,
                       ticks: scorer?.ticks ?? [],
                       samples: samples,
                       finalScore: state.score,
                       maxCombo: combo,
                       accuracy: acc)
    }

    private func saveReference() {
        let lo = song.takeStart - 0.5
        let hi = song.takeEnd + 0.5
        let kept = samples.filter { $0.t >= lo && $0.t <= hi }
        let track = ReferenceTrack(songId: song.id, performer: handle, recordedAt: Date(), samples: kept)
        guard let store = Services.references else {
            phase = .failed("Nu am putut salva referința.")
            return
        }
        store.save(track)
        referenceSampleCount = kept.count
        phase = .referenceSaved
    }

    // MARK: Export and sharing

    private func export(raw: RecordedTake, log: TakeLog) async {
        exportState = .running
        exportProgress = 0
        guard let exporter = Services.exporter else {
            submit(videoPath: nil)
            exportState = .failed("Exportul video nu e disponibil.")
            return
        }
        do {
            let dir = try await Task.detached(priority: .utility) { try TakeViewModel.takesDirectory() }.value
            let out = dir.appendingPathComponent("\(UUID().uuidString).mp4")
            let progress = Self.makeProgressHandler { [weak self] p in
                self?.exportProgress = min(1, max(0, p))
            }
            let url: URL
            if raw.overlayBurnedIn {
                // The overlay went into the frames during the take: only the song audio is left to add.
                url = try await exporter.addAudio(toComposedVideo: raw.url,
                                                  firstSongTime: raw.firstSongTime,
                                                  song: song,
                                                  outputURL: out,
                                                  progress: progress)
            } else {
                url = try await exporter.export(rawVideo: raw.url,
                                                rawVideoFirstSongTime: raw.firstSongTime,
                                                song: song,
                                                log: log,
                                                rank: rank,
                                                outputURL: out,
                                                progress: progress)
            }
            guard !tornDown else { return }
            exportProgress = 1
            submit(videoPath: url.path)
            exportState = .done(url)
            let rawURL = raw.url
            Task.detached(priority: .background) { try? FileManager.default.removeItem(at: rawURL) }
        } catch {
            guard !tornDown else { return }
            submit(videoPath: nil)
            exportState = .failed("Nu am putut face clipul: \(error.localizedDescription)")
        }
    }

    /// Battle clip: the split screen and overlay went in during the take. Waits for the opponent's final
    /// score for the winner card, closes the file, then adds the song audio like a solo take.
    private func finishDuelClip(_ rec: TakeRecording, duel: DuelSession, log: TakeLog) async {
        let deadline = Date().addingTimeInterval(BattleResultsView.finalWait)
        while duel.rivalFinal == nil, Date() < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(150))
        }
        rec.overlayFinishDuel(log: log, rivalScore: duel.rivalFinal?.score ?? duel.rival.score)
        let raw: RecordedTake
        do {
            raw = try await rec.finish()
        } catch {
            NSLog("%@", "[Duel] clip recording failed: \(error)")
            duel.videoSender.rivalFrames.setActive(false)
            guard !tornDown else { return }
            exportState = .failed("Clipul duelului nu s-a putut înregistra.")
            return
        }
        duel.videoSender.rivalFrames.setActive(false)
        guard !tornDown, !Task.isCancelled else { return }
        await export(raw: raw, log: log)
        if case .failed(let message) = exportState { NSLog("%@", "[Duel] clip failed: \(message)") }
    }

    /// Battle: the opponent's sync meter for the clip, sampled 10 times a second, sent 4 times a second.
    private func rivalState(_ state: DuelLiveState) {
        guard let recorder, let t = clock.songTime(host: CACurrentMediaTime()) else { return }
        if t - (rivalTicks.last?.t ?? -1) >= 0.1 {
            rivalTicks.append(ScoreTick(t: t, score: state.score, combo: state.combo, sync: state.sync))
        }
        if t - rivalTicksSent >= 0.25 {
            rivalTicksSent = t
            recorder.overlayRivalUpdate(results: [], ticks: rivalTicks)
        }
    }

    /// Battle: one of the opponent's verdicts goes into the clip. It shows no earlier than it arrived
    /// (the clip's frames do not wait for the network).
    private func rivalWord(_ result: WordResult) {
        guard let recorder, let t = clock.songTime(host: CACurrentMediaTime()) else { return }
        var shown = result
        shown.decidedAt = max(result.decidedAt, t, lastRivalDecided)
        lastRivalDecided = shown.decidedAt
        recorder.overlayRivalUpdate(results: [shown], ticks: nil)
    }

    /// The clip has its own copy of the song: stop the take's music once it shows.
    private func stopMusicForClip() {
        guard let p = player else { return }
        p.setVolume(0, fadeDuration: 0.35)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, let p = self.player, self.phase == .results else { return }
            p.stop()
        }
    }

    private func submit(videoPath: String?) {
        guard !submitted, let log, let board = Services.leaderboard else { return }
        submitted = true
        let entry = LeaderboardEntry(id: UUID(),
                                     songId: song.id,
                                     handle: handle,
                                     score: log.finalScore,
                                     accuracy: log.accuracy,
                                     maxCombo: log.maxCombo,
                                     date: Date(),
                                     videoPath: videoPath,
                                     log: log)
        rank = board.submit(entry)
        rankIsFinal = true
    }

    func saveToPhotos() {
        guard case .done(let url) = exportState, photoSaveState != .saving else { return }
        photoSaveState = .saving
        Task { [weak self] in
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                self?.photoSaveState = .failed("Permite accesul la Poze din Setări.")
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    _ = PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
                }
                self?.photoSaveState = .saved
            } catch {
                self?.photoSaveState = .failed("Nu am putut salva: \(error.localizedDescription)")
            }
        }
    }

    // MARK: Non-isolated helpers (closures called off the main actor must not inherit its isolation)

    nonisolated private static func makeFrameHandler(_ sink: FrameSink, video: DuelVideoSender?) -> (CVPixelBuffer, TimeInterval) -> Void {
        { pixelBuffer, host in
            sink.handle(pixelBuffer, host: host)
            video?.sendCamera(pixelBuffer, host: host)
        }
    }

    nonisolated private static func makeSampleHandler(
        _ handler: @escaping @MainActor (FaceSample, TimeInterval) -> Void
    ) -> (FaceSample, TimeInterval) -> Void {
        { sample, host in
            if Thread.isMainThread {
                MainActor.assumeIsolated { handler(sample, host) }
            } else {
                DispatchQueue.main.async { MainActor.assumeIsolated { handler(sample, host) } }
            }
        }
    }

    nonisolated private static func makeProgressHandler(
        _ update: @escaping @MainActor (Double) -> Void
    ) -> (Double) -> Void {
        { p in Task { @MainActor in update(p) } }
    }

    nonisolated private static func takesDirectory() throws -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Takes", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
