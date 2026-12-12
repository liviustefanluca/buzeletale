import CoreVideo
import Foundation

/// Maps host time (CACurrentMediaTime / ARFrame.timestamp clock) to song time.
/// songTime(host) = leadIn + (host − hostStart) − outputLatency + userOffset
/// Thread-safe: read on the main thread (overlay, scorer) and on the AR delegate queue (recorder).
final class SongClock: @unchecked Sendable {
    /// Manual A/V sync trim in seconds. Positive = the song is treated as further along.
    /// Tune on device if the karaoke/scoring feels early or late.
    static let userOffset: TimeInterval = 0

    private let lock = NSLock()
    private var leadIn: TimeInterval = 0
    private var hostStart: TimeInterval = 0
    private var outputLatency: TimeInterval = 0
    private var running = false

    func start(leadIn: TimeInterval, hostStart: TimeInterval, outputLatency: TimeInterval) {
        lock.lock()
        self.leadIn = leadIn
        self.hostStart = hostStart
        self.outputLatency = outputLatency
        running = true
        lock.unlock()
    }

    func stop() {
        lock.lock()
        running = false
        lock.unlock()
    }

    /// Song time for a host timestamp, or nil if the music has not been scheduled yet.
    func songTime(host: TimeInterval) -> TimeInterval? {
        lock.lock()
        defer { lock.unlock() }
        guard running else { return nil }
        return leadIn + (host - hostStart) - outputLatency + SongClock.userOffset
    }
}

/// Forwards camera frames from the AR queue to the recorder while song time is inside the recording window.
/// The lock is held during `append`, so `disarm()` guarantees no append is in flight afterwards.
final class FrameSink: @unchecked Sendable {
    private let lock = NSLock()
    private let clock: SongClock
    private var recorder: TakeRecording?
    private var window: ClosedRange<TimeInterval> = 0...0

    init(clock: SongClock) {
        self.clock = clock
    }

    func arm(recorder: TakeRecording, window: ClosedRange<TimeInterval>) {
        lock.lock()
        self.recorder = recorder
        self.window = window
        lock.unlock()
    }

    func disarm() {
        lock.lock()
        recorder = nil
        lock.unlock()
    }

    /// Called on the AR delegate queue.
    func handle(_ pixelBuffer: CVPixelBuffer, host: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        guard let recorder, let t = clock.songTime(host: host), window.contains(t) else { return }
        recorder.append(pixelBuffer, songTime: t)
    }
}

/// The #1 run on this song, replayed against the player's live score.
struct GhostRun {
    let handle: String
    let ticks: [ScoreTick]
    let finalScore: Int

    init?(entry: LeaderboardEntry?) {
        guard let entry, let log = entry.log, !log.ticks.isEmpty else { return nil }
        handle = entry.handle
        ticks = log.ticks.sorted { $0.t < $1.t }
        finalScore = max(entry.score, log.finalScore)
    }

    /// Their score at the same song time, linearly interpolated between ticks.
    func score(at t: TimeInterval) -> Int {
        guard let first = ticks.first, let last = ticks.last else { return 0 }
        if t < first.t { return 0 }
        if t >= last.t { return t > last.t + 0.5 ? finalScore : last.score }
        var lo = 0
        var hi = ticks.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if ticks[mid].t <= t { lo = mid } else { hi = mid }
        }
        let a = ticks[lo], b = ticks[hi]
        let span = b.t - a.t
        guard span > 0 else { return b.score }
        let f = (t - a.t) / span
        return Int((Double(a.score) + Double(b.score - a.score) * f).rounded())
    }
}
