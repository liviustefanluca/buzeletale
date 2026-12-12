import Foundation

// Per-sound mouth-shape check. Uses the per-letter times from forced alignment (LyricWord.phones)
// to ask, at the moment each sound is sung, whether the mouth has the right shape:
// lips together on m, pressed together on p/b, rounded on o, rounded tight on u, wide on a, spread or narrow on i/î/â, mid on e/ă,
// teeth together on s/z/ț, lips pushed forward on ș/j.
// Rhythmic "bla bla" gets the timing right but fails the rounded and spread sounds.

enum Viseme {
    case bilabial      // m: lips together, relaxed
    case pressed       // p b: lips pressed together, tense (air builds up behind them)
    case labiodental   // f v: lower lip to teeth, mouth nearly closed
    case open          // a: wide open
    case mid           // e ă: half open, not rounded
    case spread        // i î â: narrow, not rounded
    case rounded       // o: lips rounded, jaw half open
    case tight         // u: lips rounded tight, small opening, jaw nearly closed
    case teeth         // s z ț: jaw nearly closed, teeth together, lips apart and not rounded
    case protruded     // ș j: teeth nearly together (like s) and lips pushed forward

    /// Studio override wins over the letter; "none" means the sound is not judged.
    init?(override: String?, letter: String) {
        switch override {
        case nil: self.init(letter: letter)
        case "closed": self = .bilabial
        case "pressed": self = .pressed
        case "labio": self = .labiodental
        case "open": self = .open
        case "mid": self = .mid
        case "spread": self = .spread
        case "round": self = .rounded
        case "tight": self = .tight
        case "teeth": self = .teeth
        case "protruded": self = .protruded
        default: return nil
        }
    }

    init?(letter: String) {
        switch letter {
        case "m": self = .bilabial
        case "p", "b": self = .pressed
        case "f", "v": self = .labiodental
        case "a": self = .open
        case "e", "ă": self = .mid
        case "i", "î", "â": self = .spread
        case "o": self = .rounded
        case "u", "w": self = .tight
        case "y": self = .spread
        case "s", "z", "ț", "ţ", "x": self = .teeth    // x = cs/gz: ends on the s/z
        case "ș", "ş", "j": self = .protruded
        default: return nil   // other consonants: the tongue does the work, the camera can't judge it
        }
    }

    /// How much this sound counts in the word's shape score.
    var weight: Double {
        switch self {
        case .bilabial: return 0.6
        case .pressed: return 0.7
        case .rounded: return 1.6
        case .tight: return 1.6
        case .open: return 0.8
        case .spread: return 0.8
        case .mid: return 0.5
        case .labiodental: return 0.5
        case .teeth: return 0.4
        case .protruded: return 0.5
        }
    }
}

// MARK: - Romanian pronunciation rules
//
// The letter alone is not always the sound. These rules (mirrored in tools/timing_editor/index.html,
// autoShapes) turn a word's letters into the mouth shape to expect for each one, and how much it counts:
//  1. ce/ci/ge/gi: c and g sound like "ci"/"gi" (tʃ/dʒ): teeth together, lips forward, like ș.
//  2. In cea/cia/cio/ciu/gea/gia/gio/giu the e/i is silent: it only softens the c/g.
//     A final "ci"/"gi" after a vowel (voci, mergi) keeps the i silent too.
//  3. A final i after a consonant in a word with another vowel is barely voiced (pomi, valuri, mari).
//  4. Vowels side by side: i and u next to another vowel are glides (ia, ie, iu, au, ai, ui, eu, iau), and so are
//     e and o right before a (ea, oa). Glides are short and quick, so they count half. In iu/ui/ii the first
//     one is the vowel. Other pairs (oe, ee) are two syllables and both count.
// A Studio override (PhoneSpan.v) always wins over these rules.

struct AutoShape {
    var viseme: Viseme?
    var weight: Double
}

extension Viseme {
    static let vowelLetters: Set<String> = ["a", "e", "i", "o", "u", "ă", "â", "î"]

    static func normalize(_ l: String) -> String {
        switch l.lowercased() {
        case "ţ": return "ț"
        case "ş": return "ș"
        default: return l.lowercased()
        }
    }

    /// Expected shape and weight for every letter of a word, in order.
    static func autoShapes(_ letters: [String]) -> [AutoShape] {
        let L = letters.map(normalize), n = L.count
        var out = L.map { AutoShape(viseme: Viseme(letter: $0), weight: 1) }
        var silent = Set<Int>()
        func isV(_ k: Int) -> Bool { k >= 0 && k < n && vowelLetters.contains(L[k]) }
        func vowelBefore(_ k: Int) -> Bool { (0..<k).contains { isV($0) && !silent.contains($0) } }

        for j in 0..<n where (L[j] == "c" || L[j] == "g") && j + 1 < n && (L[j + 1] == "e" || L[j + 1] == "i") {
            out[j].viseme = .protruded                                                   // rule 1
            if isV(j + 2) && L[j + 2] != "e" && L[j + 2] != "i" { silent.insert(j + 1) } // rule 2
            else if L[j + 1] == "i" && j + 2 == n && vowelBefore(j) { silent.insert(j + 1) }
        }
        if n >= 2, L[n - 1] == "i", !isV(n - 2), !silent.contains(n - 1), vowelBefore(n - 1) { silent.insert(n - 1) }   // rule 3

        var j = 0                                                                         // rule 4
        while j < n {
            guard isV(j) && !silent.contains(j) else { j += 1; continue }
            var k = j
            while k + 1 < n && isV(k + 1) && !silent.contains(k + 1) { k += 1 }
            if k > j {
                let onlyIU = (j...k).allSatisfy { L[$0] == "i" || L[$0] == "u" }
                for g in j...k {
                    let glide = onlyIU ? g > j
                        : (L[g] == "i" || L[g] == "u") || ((L[g] == "e" || L[g] == "o") && g < k && L[g + 1] == "a")
                    if glide { out[g].weight = 0.5 }
                }
            }
            j = k + 1
        }
        for k in silent { out[k] = AutoShape(viseme: nil, weight: 0) }
        return out
    }
}

enum VisemeTuning {
    /// Lag search: the player may be a bit early or late (seconds).
    static let lags: [Double] = [-0.08, -0.04, 0, 0.04, 0.08]
    /// Each sound's window is widened by this much on both sides.
    static let pad: TimeInterval = 0.05
}

// MARK: - Vowel contrast (anti "bla bla")
//
// Absolute thresholds can't tell a real singer from someone flapping "bla bla": a big "bla" clears
// every vowel threshold. What real lip-sync has is *contrast*: wider on "a" than on "i", rounder on
// "o/u" than on anything else. We keep running stats of the player's own vowel features in this take
// and score each vowel by how far it sits on the expected side of the player's own average (z-score).
// "bla" gives the same mouth for every vowel, so its z-scores hover around 0 and it lands near 0.5.

struct RunningStat {
    private(set) var n = 0
    private var mean = 0.0, m2 = 0.0
    mutating func add(_ x: Double) {
        n += 1
        let d = x - mean
        mean += d / Double(n)
        m2 += d * (x - mean)
    }
    var average: Double { mean }
    var std: Double { n > 1 ? max(0.04, (m2 / Double(n - 1)).squareRoot()) : 1 }
    func z(_ x: Double) -> Double { (x - mean) / std }
}

/// Peak features of the mouth during one vowel.
struct VowelFeatures {
    var open: Double
    var round: Double
}

final class VowelContrast {
    var open = RunningStat()
    var round = RunningStat()
    /// Vowels needed before contrast scoring kicks in (before that, absolute checks are used).
    static let warmup = 6
    /// Steepness of the z → score curve.
    static let k = 1.6

    var ready: Bool { open.n >= Self.warmup }

    func add(_ f: VowelFeatures) {
        open.add(f.open)
        round.add(f.round)
    }

    /// Score 0...1 for a vowel of class `v` with features `f`.
    func score(_ v: Viseme, _ f: VowelFeatures) -> Double {
        let zo = open.z(f.open), zr = round.z(f.round)
        func sig(_ x: Double) -> Double { 1 / (1 + exp(-Self.k * x)) }
        switch v {
        case .open:    return sig(zo - 0.25 * max(0, zr))          // wider than your average, not pursed
        case .rounded:                                              // really rounded, and rounder than your average
            return 0.65 * clamp01((f.round - 0.25) / 0.45) + 0.35 * sig(zr)
        case .tight:                                                // as rounded, and not more open than your average
            return (0.65 * clamp01((f.round - 0.25) / 0.45) + 0.35 * sig(zr)) * (1 - 0.4 * clamp01((zo - 0.5) / 1.5))
        case .spread:  return sig(-0.6 * zo - 0.6 * zr)             // narrower and less round than average
        case .mid:     return sig(-0.8 * zr + 0.2)                  // just not rounded
        default:       return 0.5
        }
    }
}

func vowelFeatures(_ w: [ScoredSample]) -> VowelFeatures {
    VowelFeatures(open: Double(w.map(\.open).max() ?? 0),
                  round: Double(w.map { max($0.v[MouthLane.funnel], $0.v[MouthLane.pucker]) }.max() ?? 0))
}

extension Viseme {
    var isVowel: Bool {
        switch self {
        case .open, .mid, .spread, .rounded, .tight: return true
        default: return false
        }
    }
}

/// Shape score 0...1 for a word with aligned phones, or nil if the word has none the camera can judge.
/// `samples` must be sorted by time and normalized (see MouthNormalizer).
/// With `contrast`, vowels are scored relative to the player's own vowels so far (and added to the stats).
func visemeShapeScore(_ word: LyricWord, _ samples: [ScoredSample], contrast: VowelContrast? = nil) -> Double? {
    guard let phones = word.phones, !phones.isEmpty else { return nil }
    let auto = Viseme.autoShapes(phones.map(\.ch))
    let judged = phones.enumerated().compactMap { i, p -> (Viseme, PhoneSpan, Double)? in
        if p.v != nil {
            guard let v = Viseme(override: p.v, letter: p.ch) else { return nil }
            return (v, p, v.weight)
        }
        guard let v = auto[i].viseme else { return nil }
        return (v, p, v.weight * auto[i].weight)
    }
    guard !judged.isEmpty else { return nil }

    // Pick the lag once (best absolute fit), then score with contrast at that lag.
    var best = 0.0, bestLag = 0.0
    for lag in VisemeTuning.lags {
        var sum = 0.0, wsum = 0.0
        for (v, p, wt) in judged {
            let a = p.start + lag - VisemeTuning.pad
            let b = max(p.end, p.start + 0.06) + lag + VisemeTuning.pad
            let window = samples.filter { $0.tracked && $0.t >= a && $0.t <= b }
            let s = window.isEmpty ? 0 : visemeMatch(v, window)
            sum += s * wt
            wsum += wt
        }
        if wsum > 0, sum / wsum > best { best = sum / wsum; bestLag = lag }
    }
    guard let contrast else { return best }

    var feats: [(Viseme, VowelFeatures?, [ScoredSample], Double)] = []
    for (v, p, wt) in judged {
        let a = p.start + bestLag - VisemeTuning.pad
        let b = max(p.end, p.start + 0.06) + bestLag + VisemeTuning.pad
        let window = samples.filter { $0.tracked && $0.t >= a && $0.t <= b }
        feats.append((v, v.isVowel && !window.isEmpty ? vowelFeatures(window) : nil, window, wt))
    }
    // Only full vowels feed the player's running stats; glides are too short to describe their range.
    for case (let v, let f?, _, let wt) in feats where wt >= v.weight { contrast.add(f) }
    guard contrast.ready else { return best }

    var sum = 0.0, wsum = 0.0
    for (v, f, window, wt) in feats {
        let s: Double
        if let f { s = contrast.score(v, f) }
        else { s = window.isEmpty ? 0 : visemeMatch(v, window) }
        sum += s * wt
        wsum += wt
    }
    return wsum > 0 ? sum / wsum : best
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
    let maxPress = w.map { Double(max($0.v[MouthLane.press], $0.v[MouthLane.roll])) }.max() ?? 0

    switch v {
    case .bilabial:
        // Lips meet at some point in the window.
        return max(clamp01((0.32 - minOpen) / 0.22), clamp01((maxLips - 0.15) / 0.45))
    case .pressed:
        // Lips meet, and they are pressed or rolled in (tense). Meeting without a visible press still earns 75%:
        // ARKit sees the press only weakly on many faces, and the labelled takes showed no gain from a harsher rule.
        let meet = max(clamp01((0.32 - minOpen) / 0.22), clamp01((maxLips - 0.15) / 0.45))
        return meet * (0.75 + 0.25 * clamp01((maxPress - 0.12) / 0.4))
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
    case .tight:
        // Rounded as for o, with a small opening: a wide-open jaw loses up to 60%.
        let rounded = clamp01((maxRound - 0.12) / 0.35) * (1 - 0.5 * clamp01((maxSmile - 0.5) / 0.4))
        return rounded * (1 - 0.6 * clamp01((meanOpen - 0.4) / 0.3))
    case .teeth:
        // Jaw nearly closed at some point, lips not pursed; a slight stretch helps.
        let nearlyClosed = clamp01((0.40 - minOpen) / 0.26)
        let notRound = 1 - clamp01((meanRound - 0.45) / 0.3)
        return clamp01(nearlyClosed * notRound + 0.2 * maxSmile * nearlyClosed)
    case .protruded:
        // Jaw nearly closed with the lips pushed forward.
        let nearlyClosed = clamp01((0.45 - minOpen) / 0.28)
        return nearlyClosed * (0.35 + 0.65 * clamp01((maxRound - 0.15) / 0.35))
    }
}
