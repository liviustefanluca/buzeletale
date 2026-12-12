import AVFoundation
import CoreHaptics
import UIKit

/// Sound and haptics for the splash, both scheduled on `SplashTimeline` so they land with the visuals.
@MainActor
final class SplashFX {
    private var player: AVAudioPlayer?
    private var engine: CHHapticEngine?
    private var hapticPlayer: CHHapticPatternPlayer?

    init() {
        let session = AVAudioSession.sharedInstance()
        // .playback so the splash is heard even with the silent switch on (demo stage).
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)

        if let url = Bundle.main.url(forResource: "splash-smooch", withExtension: "m4a") {
            player = try? AVAudioPlayer(contentsOf: url)
            player?.volume = 1
            player?.prepareToPlay()
        }

        if CHHapticEngine.capabilitiesForHardware().supportsHaptics {
            engine = try? CHHapticEngine()
            engine?.isAutoShutdownEnabled = true
            try? engine?.start()
            if let pattern = try? Self.pattern() {
                hapticPlayer = try? engine?.makePlayer(with: pattern)
            }
        }
    }

    /// Starts sound and haptics together. Call at timeline t = 0.
    func start() {
        player?.currentTime = 0
        player?.play()
        try? hapticPlayer?.start(atTime: CHHapticTimeImmediate)
    }

    /// Skip: fade the sound out quickly and stop the haptics.
    func stop() {
        player?.setVolume(0, fadeDuration: 0.25)
        try? hapticPlayer?.stop(atTime: CHHapticTimeImmediate)
    }

    private static func pattern() throws -> CHHapticPattern {
        typealias T = SplashTimeline
        var events: [CHHapticEvent] = []

        func tap(_ at: Double, _ intensity: Float, _ sharpness: Float) {
            events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ], relativeTime: at))
        }

        func rumble(_ at: Double, _ duration: Double, _ intensity: Float, _ sharpness: Float) {
            events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
                CHHapticEventParameter(parameterID: .decayTime, value: Float(duration)),
                CHHapticEventParameter(parameterID: .sustained, value: 0),
            ], relativeTime: at, duration: duration))
        }

        tap(T.heartbeat, 0.4, 0.1)
        // The "mmmm": a soft hum that swells into the smack.
        let hum = T.smack - T.kissStart
        rumble(T.kissStart, hum, 0.5, 0.15)
        let curve = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 0.15),
            .init(relativeTime: hum, value: 0.8),
        ], relativeTime: T.kissStart)
        tap(T.smack, 0.8, 0.6)
        tap(T.wordmarkIn, 0.3, 0.7)
        return try CHHapticPattern(events: events, parameterCurves: [curve])
    }
}
