#if DEBUG
import Foundation

/// Sanity check for LipSyncScorer without a phone: synthetic song, synthetic players.
/// Not called from app code. Usage: `print(ScorerSelfTest.run())`.
enum ScorerSelfTest {

    struct Outcome {
        var name: String
        var score: Int
        var perfect: Int
        var good: Int
        var miss: Int
        var meanWord: Double
        var summary: String {
            "\(name) \(score) (P\(perfect)/G\(good)/M\(miss), avg \(String(format: "%.2f", meanWord)))"
        }
    }

    static func run() -> String {
        let song = makeSong()
        let loudness = makeLoudness(song)
        let players: [(String, Player)] = [
            ("perfect", .perfect(lag: 0, amp: 0.5)),
            ("shy", .perfect(lag: 0.04, amp: 0.18)),
            ("late200ms", .perfect(lag: 0.2, amp: 0.5)),
            ("flapper", .flapper),
            ("lazy", .lazy),
            ("noface", .noFace),
        ]
        var parts: [String] = []
        for (name, p) in players {
            parts.append(score(song, loudness, reference: nil, player: p, seed: 7, name: name).summary)
        }
        // Option B: reference = a different "perfect" performance (other noise, other amplitude).
        let refSamples = synthesize(song, player: .perfect(lag: 0, amp: 0.6), seed: 99)
        let reference = ReferenceTrack(songId: song.id, performer: "ref", recordedAt: Date(timeIntervalSince1970: 0),
                                       samples: refSamples)
        for (name, p) in players where name != "noface" {
            parts.append(score(song, loudness, reference: reference, player: p, seed: 7, name: "ref:" + name).summary)
        }
        return "ScorerSelfTest " + parts.joined(separator: " | ")
    }

    // MARK: Song

    static func makeSong() -> Song {
        let texts = ["mi-e", "dor", "de", "tine", "iubire", "nu", "pot", "să", "dorm",
                     "fără", "tine", "bună", "seara", "frumoaso", "mă", "duc", "acasă", "acum"]
        var words: [LyricWord] = []
        var t = 10.0
        for (i, text) in texts.enumerated() {
            let dur = text.count >= 5 ? 0.55 : 0.32
            words.append(LyricWord(id: i, text: text, start: t, end: t + dur))
            t += dur + (i % 4 == 3 ? 0.45 : 0.12)
        }
        let lines = stride(from: 0, to: words.count, by: 6).map { i in
            LyricLine(id: i / 6, words: Array(words[i..<min(i + 6, words.count)]))
        }
        return Song(id: "selftest", title: "Self Test", artist: "BuzeleTale",
                    audioURL: URL(fileURLWithPath: "/dev/null"), vocalURL: nil,
                    lines: lines, takeStart: 9.5, takeEnd: t + 0.5)
    }

    static func makeLoudness(_ song: Song) -> LoudnessCurve {
        let hop = 0.02
        let n = Int((song.takeEnd + 2) / hop)
        var values = [Float](repeating: 0.12, count: n)
        for w in song.allWords {
            let a = Int(w.start / hop), b = min(n - 1, Int(w.end / hop))
            guard a <= b else { continue }
            for i in a...b {
                let attack = min(1, Double(i - a) * hop / 0.04)
                values[i] = Float(0.2 + 0.7 * attack)
            }
        }
        return LoudnessCurve(hop: hop, values: values)
    }

    // MARK: Players

    enum Player {
        case perfect(lag: Double, amp: Float)
        case flapper
        case lazy
        case noFace
    }

    struct RNG {
        var state: UInt64
        mutating func next() -> Float {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Float((state >> 33) % 10_000) / 10_000  // 0..<1
        }
        mutating func noise(_ amp: Float) -> Float { (next() * 2 - 1) * amp }
    }

    static func neutral(seed: UInt64) -> [FaceSample] {
        var rng = RNG(state: seed &+ 1)
        return (0..<180).map { i in
            var s = FaceSample.empty
            s.t = Double(i) / 60
            s.tracked = true
            s.jawOpen = 0.04 + rng.noise(0.01)
            s.mouthClose = 0.02 + rng.noise(0.01)
            s.mouthSmile = 0.05 + rng.noise(0.01)
            return s
        }
    }

    static func synthesize(_ song: Song, player: Player, seed: UInt64) -> [FaceSample] {
        var rng = RNG(state: seed)
        let words = song.takeWords
        let profiles = words.map { WordProfile(text: $0.text) }
        var out: [FaceSample] = []
        var t = song.takeStart
        while t < song.takeEnd {
            var s = FaceSample.empty
            s.t = t
            s.tracked = true
            s.mouthSmile = 0.05 + rng.noise(0.02)
            s.mouthClose = 0.02 + rng.noise(0.01)
            switch player {
            case .noFace:
                s.tracked = false
            case .lazy:
                s.jawOpen = 0.04 + rng.noise(0.015)
            case .flapper:
                s.jawOpen = 0.05 + 0.25 * Float(1 + sin(2 * .pi * 2.7 * t)) + rng.noise(0.02)
            case let .perfect(lag, amp):
                let x = t - lag
                var jaw: Float = 0.04
                for (w, p) in zip(words, profiles) {
                    let e = envelope(x, w)
                    guard e > 0 || (p.labial && x > w.start - 0.15 && x < w.start + 0.03) else { continue }
                    jaw = max(jaw, 0.04 + amp * e * (p.vowel == .rounded ? 0.7 : 1))
                    if p.vowel == .rounded {
                        s.mouthFunnel = max(s.mouthFunnel, 0.35 * e)
                        s.mouthPucker = max(s.mouthPucker, 0.3 * e)
                    }
                    if p.labial && x > w.start - 0.15 && x < w.start + 0.03 {
                        s.mouthPress = 0.35
                        s.mouthClose = 0.15
                        jaw = 0.04
                    }
                }
                s.jawOpen = jaw + rng.noise(0.02)
            }
            out.append(s)
            t += 1.0 / 60
        }
        return out
    }

    /// 0 before the word, rises over 80 ms from start, holds, falls over 100 ms ending at word end.
    static func envelope(_ x: Double, _ w: LyricWord) -> Float {
        let up = (x - (w.start - 0.01)) / 0.08
        let down = (w.end + 0.03 - x) / 0.10
        return Float(max(0, min(1, min(up, down))))
    }

    // MARK: Scoring

    static func score(_ song: Song, _ loudness: LoudnessCurve, reference: ReferenceTrack?,
                      player: Player, seed: UInt64, name: String) -> Outcome {
        let scorer = LipSyncScorer(song: song, loudness: loudness, reference: reference)
        scorer.calibrate(neutral: neutral(seed: seed))
        let samples = synthesize(song, player: player, seed: seed)
        for s in samples { _ = scorer.ingest(s) }
        _ = scorer.finish(at: song.takeEnd)
        let r = scorer.results
        let mean = r.isEmpty ? 0 : r.map { 0.5 * $0.timing + 0.3 * $0.energy + 0.2 * $0.shape }.reduce(0, +) / Double(r.count)
        return Outcome(name: name, score: scorer.state.score,
                       perfect: r.filter { $0.judgement == .perfect }.count,
                       good: r.filter { $0.judgement == .good || $0.judgement == .almost }.count,
                       miss: r.filter { $0.judgement == .miss }.count,
                       meanWord: mean)
    }
}
#endif
