import Foundation

// Per-sound mouth-shape check. Uses the per-letter times from forced alignment (LyricWord.phones)
// to ask, at the moment each sound is sung, whether the mouth has the right shape:
// lips together on m/b/p, rounded on o/u, wide on a, spread or narrow on i/î/â, mid on e/ă.
// Rhythmic "bla bla" gets the timing right but fails the rounded and spread sounds.

enum Viseme {
    case bilabial      // m b p: lips together
    case labiodental   // f v: lower lip to teeth, mouth nearly closed
    case open          // a: wide open
    case mid           // e ă: half open, not rounded
    case spread        // i î â: narrow, not rounded
    case rounded       // o u: lips rounded

    init?(letter: String) {
        switch letter {
        case "m", "b", "p": self = .bilabial
        case "f", "v": self = .labiodental
        case "a": self = .open
        case "e", "ă": self = .mid
        case "i", "î", "â": self = .spread
        case "o", "u": self = .rounded
        default: return nil   // other consonants: the tongue does the work, the camera can't judge it
        }
    }

    /// How much this sound counts in the word's shape score.
    var weight: Double {
        switch self {
        case .bilabial: return 1.0
        case .rounded: return 1.2
        case .open: return 0.8
        case .spread: return 0.8
        case .mid: return 0.5
        case .labiodental: return 0.5
        }
    }
}

enum VisemeTuning {
    /// Lag search: the player may be a bit early or late (seconds).
    static let lags: [Double] = [-0.08, -0.04, 0, 0.04, 0.08]
    /// Each sound's window is widened by this much on both sides.
    static let pad: TimeInterval = 0.05
}

/// Shape score 0...1 for a word with aligned phones, or nil if the word has none the camera can judge.
/// `samples` must be sorted by time and normalized (see MouthNormalizer).
func visemeShapeScore(_ word: LyricWord, _ samples: [ScoredSample]) -> Double? {
    guard let phones = word.phones, !phones.isEmpty else { return nil }
    let judged = phones.compactMap { p -> (Viseme, PhoneSpan)? in
        guard let v = Viseme(letter: p.ch) else { return nil }
        return (v, p)
    }
    guard !judged.isEmpty else { return nil }

    var best = 0.0
    for lag in VisemeTuning.lags {
        var sum = 0.0, wsum = 0.0
        for (v, p) in judged {
            let a = p.start + lag - VisemeTuning.pad
            let b = max(p.end, p.start + 0.06) + lag + VisemeTuning.pad
            let window = samples.filter { $0.tracked && $0.t >= a && $0.t <= b }
            let s = window.isEmpty ? 0 : visemeMatch(v, window)
            sum += s * v.weight
            wsum += v.weight
        }
        if wsum > 0 { best = max(best, sum / wsum) }
    }
    return best
}

/// How well the mouth in `w` (one sound's window) matches the viseme, 0...1.
func visemeMatch(_ v: Viseme, _ w: [ScoredSample]) -> Double {
    let open = w.map { Double($0.open) }
    let round = w.map { Double(max($0.v[MouthLane.funnel], $0.v[MouthLane.pucker])) }
    let lips = w.map { Double(max($0.v[MouthLane.close], $0.v[MouthLane.press], $0.v[MouthLane.roll])) }
    let smile = w.map { Double($0.v[MouthLane.smile]) }
    let minOpen = open.min() ?? 1, maxOpen = open.max() ?? 0
    let maxRound = round.max() ?? 0
    let meanRound = round.reduce(0, +) / Double(round.count)
    let meanOpen = open.reduce(0, +) / Double(open.count)
    let maxLips = lips.max() ?? 0
    let maxSmile = smile.max() ?? 0

    switch v {
    case .bilabial:
        // Lips meet at some point in the window.
        return max(clamp01((0.32 - minOpen) / 0.22), clamp01((maxLips - 0.15) / 0.45))
    case .labiodental:
        return max(clamp01((0.40 - minOpen) / 0.28), clamp01((maxLips - 0.15) / 0.5))
    case .open:
        // Wide jaw, not pursed.
        return clamp01((maxOpen - 0.18) / 0.40) * (1 - 0.6 * clamp01((meanRound - 0.55) / 0.3))
    case .mid:
        // Some opening, not wide, not rounded.
        let band = clamp01((maxOpen - 0.08) / 0.2) * (1 - clamp01((meanOpen - 0.75) / 0.25))
        return band * (1 - clamp01((meanRound - 0.4) / 0.3))
    case .spread:
        // Narrow-ish mouth, lips not rounded; a smile/stretch helps.
        let notRound = 1 - clamp01((meanRound - 0.3) / 0.3)
        let notWide = 1 - clamp01((meanOpen - 0.45) / 0.35)
        return clamp01(notRound * notWide + 0.25 * maxSmile)
    case .rounded:
        // Lips pushed forward or funneled, without a wide smile.
        return clamp01((maxRound - 0.12) / 0.35) * (1 - 0.5 * clamp01((maxSmile - 0.5) / 0.4))
    }
}
