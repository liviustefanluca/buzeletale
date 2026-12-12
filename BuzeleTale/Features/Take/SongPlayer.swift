import AVFoundation
import QuartzCore

/// Sample-accurate song playback on AVAudioEngine.
/// AVAudioPlayer's `currentTime` seek is approximate on VBR MP3s (can land hundreds of ms off),
/// which shifts every lyric. Here we schedule from an exact frame and start at an exact host time.
final class SongPlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let file: AVAudioFile
    private var fadeTimer: Timer?

    let duration: TimeInterval

    init(url: URL) throws {
        file = try AVAudioFile(forReading: url)
        duration = Double(file.length) / file.processingFormat.sampleRate
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: file.processingFormat)
        engine.prepare()
    }

    /// Starts playback of the song at `songTime` after `delay` seconds.
    /// Returns the host time (CACurrentMediaTime clock) at which that song position is rendered.
    func play(from songTime: TimeInterval, delay: TimeInterval) throws -> TimeInterval {
        if !engine.isRunning { try engine.start() }
        node.stop()
        let sr = file.processingFormat.sampleRate
        let start = AVAudioFramePosition(max(0, songTime) * sr)
        let count = AVAudioFrameCount(max(0, file.length - start))
        node.scheduleSegment(file, startingFrame: start, frameCount: count, at: nil)
        node.volume = 1
        let hostStart = CACurrentMediaTime() + delay
        node.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: hostStart)))
        return hostStart
    }

    /// Ramps the volume to `target` over `duration` seconds (main thread).
    func setVolume(_ target: Float, fadeDuration duration: TimeInterval) {
        fadeTimer?.invalidate()
        let from = node.volume
        let steps = max(1, Int(duration * 30))
        var i = 0
        fadeTimer = Timer.scheduledTimer(withTimeInterval: duration / Double(steps), repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            i += 1
            let k = Float(i) / Float(steps)
            self.node.volume = from + (target - from) * k
            if i >= steps { t.invalidate() }
        }
    }

    func stop() {
        fadeTimer?.invalidate()
        node.stop()
        engine.stop()
    }
}
