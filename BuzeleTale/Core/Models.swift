import Foundation

// Shared data types. Every module depends on these; change them only by agreement.
// All times are seconds. "Song time" means position in the song's audio file.

struct LyricWord: Codable, Hashable, Identifiable {
    /// Global word index within the song (0-based, increasing with time).
    var id: Int
    var text: String
    /// Song time when the word starts being sung.
    var start: TimeInterval
    /// Song time when the word ends.
    var end: TimeInterval
    /// Per-letter times from forced alignment (lowercase letter, diacritics kept), if known.
    /// The scorer uses them to check the mouth shape for each sound.
    var phones: [PhoneSpan]? = nil
}

extension LyricWord {
    /// Karaoke sweep as (song time, revealed fraction of the word) points. With per-letter phones the sweep follows
    /// the singer, so a held last vowel keeps the cursor on that letter instead of slowing the whole word.
    /// Without phones (or when they do not match the letters) it runs linearly from start to end.
    var sweepPoints: [(TimeInterval, Double)] {
        let end = max(self.end, start + 0.05)
        let chars = Array(text)
        let letters = chars.indices.filter { chars[$0].isLetter }
        guard let phones, !phones.isEmpty, phones.count == letters.count else { return [(start, 0), (end, 1)] }
        let n = Double(chars.count)
        var pts: [(TimeInterval, Double)] = [(start, 0)]
        for (k, p) in phones.enumerated() {
            let a = max(p.start, pts.last!.0)
            pts.append((a, Double(letters[k]) / n))
        }
        pts.append((max(end, pts.last!.0), 1))
        return pts
    }

    /// Revealed fraction of the word at song time `t` (0 before it starts, 1 once it ends).
    func sweep(at t: TimeInterval) -> Double {
        let pts = sweepPoints
        guard let first = pts.first, t > first.0 else { return 0 }
        for i in 1..<pts.count where t < pts[i].0 {
            let (t0, v0) = pts[i - 1], (t1, v1) = pts[i]
            return t1 > t0 ? v0 + (v1 - v0) * (t - t0) / (t1 - t0) : v1
        }
        return 1
    }
}

/// One aligned letter. `start` is when the aligner hears it; it lasts until the next letter starts.
struct PhoneSpan: Codable, Hashable {
    var ch: String
    var start: TimeInterval
    var end: TimeInterval
    /// Manual mouth-shape override from BuzeleTale Studio: closed, round, open, spread, mid, labio, or none (not judged).
    var v: String? = nil
}

struct LyricLine: Codable, Hashable, Identifiable {
    var id: Int
    var words: [LyricWord]
    var start: TimeInterval { words.first?.start ?? 0 }
    var end: TimeInterval { words.last?.end ?? 0 }
    var text: String { words.map(\.text).joined(separator: " ") }
}

struct Song: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var artist: String
    /// Full mix the player hears.
    var audioURL: URL
    /// Optional isolated vocal stem; when present, the loudness curve is built from it.
    var vocalURL: URL?
    var lines: [LyricLine]
    /// The section played in a take (for example the chorus), in song time.
    var takeStart: TimeInterval
    var takeEnd: TimeInterval
    /// Hex color used for this song's cover tile, for example "#FF2D6F".
    var coverHex: String = "#FF2D6F"
    /// Seconds of music before takeStart: the "get ready" screen, with a 3-2-1 at the end.
    var prepSeconds: TimeInterval = 3
    /// Seconds of music after takeEnd before the music ducks under the results screen (the video's end card sits here).
    var tailSeconds: TimeInterval = 2.5
    /// Optional photo shown behind the cover, and the artist logo drawn in a circle on top.
    var backgroundURL: URL?
    var logoURL: URL?

    var allWords: [LyricWord] { lines.flatMap(\.words) }
    /// Words whose start falls inside the take section.
    var takeWords: [LyricWord] { allWords.filter { $0.start >= takeStart && $0.start < takeEnd } }
    var takeLines: [LyricLine] { lines.filter { $0.end > takeStart && $0.start < takeEnd } }
}

/// One face-tracking sample (ARKit blendshapes are 0...1).
struct FaceSample: Codable, Hashable {
    /// Song time of the camera frame this sample came from (set by the take orchestrator).
    var t: TimeInterval
    var tracked: Bool
    var jawOpen: Float
    var mouthClose: Float
    var mouthFunnel: Float
    var mouthPucker: Float
    /// Average of mouthSmileLeft/Right.
    var mouthSmile: Float
    /// Average of mouthPressLeft/Right.
    var mouthPress: Float
    /// Average of mouthRollLower/Upper.
    var mouthRoll: Float
    /// Head pose in radians, from the face anchor transform.
    var yaw: Float
    var pitch: Float
    var roll: Float
    /// ARKit tongueOut, 0...1. Optional so takes and references saved before it still decode.
    var tongueOut: Float? = nil
    /// Averages of mouthUpperUpLeft/Right and mouthLowerDownLeft/Right: lips drawn back off the teeth.
    /// They tell ș/j (lips forward but parted, teeth showing) from u (lips tight, teeth hidden).
    /// Optional so older takes and references still decode.
    var mouthUpperUp: Float? = nil
    var mouthLowerDown: Float? = nil

    static let empty = FaceSample(t: 0, tracked: false, jawOpen: 0, mouthClose: 0, mouthFunnel: 0,
                                  mouthPucker: 0, mouthSmile: 0, mouthPress: 0, mouthRoll: 0,
                                  yaw: 0, pitch: 0, roll: 0)

    /// Mouth opening, 0 (closed) ... 1 (wide open).
    var opening: Float { max(0, min(1, jawOpen - mouthClose * 0.8)) }
}

/// Vocal loudness over song time, normalized 0...1.
struct LoudnessCurve: Codable, Hashable {
    /// Seconds between values.
    var hop: TimeInterval
    var values: [Float]

    func value(at t: TimeInterval) -> Float {
        guard !values.isEmpty, hop > 0 else { return 0 }
        let x = t / hop
        let i = Int(x.rounded(.down))
        if i < 0 { return values[0] }
        if i >= values.count - 1 { return values[values.count - 1] }
        let f = Float(x - Double(i))
        return values[i] * (1 - f) + values[i + 1] * f
    }

    static let flat = LoudnessCurve(hop: 1, values: [])
}

/// A performer's recorded take used as the scoring reference (Option B, google/lipsync style).
struct ReferenceTrack: Codable, Hashable {
    var songId: String
    var performer: String
    var recordedAt: Date
    var samples: [FaceSample]
}

enum Judgement: String, Codable, Hashable {
    /// .almost (HMM) sits between .good (SUPER) and .miss (UPS): half of SUPER's points, and the combo keeps going.
    case perfect, good, almost, miss

    /// On-screen label (Romanian).
    var label: String {
        switch self {
        case .perfect: return "PERFECT"
        case .good: return "SUPER"
        case .almost: return "HMM"
        case .miss: return "UPS"
        }
    }
}

/// The scorer's verdict on one word.
struct WordResult: Codable, Hashable {
    var wordId: Int
    var judgement: Judgement
    /// Points added to the score for this word (combo multiplier included).
    var points: Int
    /// Component scores, 0...1.
    var timing: Double
    var energy: Double
    var shape: Double
    /// Song time when the verdict was made (used to time pop-ups in the video).
    var decidedAt: TimeInterval
    /// Combo after this word.
    var combo: Int
}

/// Snapshot of the running score, sampled about 10 times a second.
struct ScoreTick: Codable, Hashable {
    var t: TimeInterval
    var score: Int
    var combo: Int
    /// Rolling sync meter, 0...1.
    var sync: Double
}

/// Live state the overlay draws from.
struct LiveScoreState: Hashable {
    var score: Int = 0
    var combo: Int = 0
    var maxCombo: Int = 0
    var sync: Double = 0
    var currentWordId: Int?
    var lastResult: WordResult?
    var mouthOpening: Double = 0
    var faceTracked: Bool = false
}

/// Everything that happened in one take. Feeds the results screen, the video render and the leaderboard ghost.
struct TakeLog: Codable, Hashable {
    var songId: String
    var handle: String
    var startedAt: Date
    var takeStart: TimeInterval
    var takeEnd: TimeInterval
    var words: [WordResult]
    var ticks: [ScoreTick]
    var samples: [FaceSample]
    var finalScore: Int
    var maxCombo: Int
    /// Fraction of words judged perfect or good.
    var accuracy: Double
}

struct LeaderboardEntry: Codable, Hashable, Identifiable {
    var id: UUID
    var songId: String
    var handle: String
    var score: Int
    var accuracy: Double
    var maxCombo: Int
    var date: Date
    /// Absolute path of the rendered video, if any.
    var videoPath: String?
    /// Full log, kept for the ghost race.
    var log: TakeLog?
}

enum TakeMode: Hashable {
    /// One scored take, goes on the leaderboard.
    case compete
    /// Records the performer's mouth as the song's scoring reference.
    case reference
    /// Live 1v1 against a nearby phone: scored like compete, no clip, not on the leaderboard.
    case battle
    /// Warm-up run: words light up as you hit them, but no score, no clip, no leaderboard.
    case practice
}
