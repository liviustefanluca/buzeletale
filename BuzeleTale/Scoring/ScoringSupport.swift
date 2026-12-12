import Foundation

// Helpers for LipSyncScorer. Foundation only, so the scorer also builds on macOS for the self test.

/// Lanes of the mouth vector. Lanes 0...6 are ARKit blendshapes, lane 7 is FaceSample.opening.
enum MouthLane {
    static let jaw = 0, close = 1, funnel = 2, pucker = 3, smile = 4, press = 5, roll = 6, open = 7
}

typealias MouthVector = SIMD8<Float>

extension FaceSample {
    var mouthVector: MouthVector {
        MouthVector(jawOpen, mouthClose, mouthFunnel, mouthPucker, mouthSmile, mouthPress, mouthRoll, opening)
    }
}

/// Per-player normalization: neutral baseline subtracted, then divided by a slowly decaying
/// running max per lane (with a floor), so every lane lands in 0...1.
struct MouthNormalizer {
    var baseline = MouthVector(repeating: 0)
    /// Floors for the running max (opening and jaw 0.25, as per the brief).
    /// Funnel/pucker floors are high on purpose: real "o/u" rounding peaks around 0.7-0.8 raw, while
    /// "bla bla" stays near 0.2. A low floor would stretch that tiny range to 1 and reward it.
    let floor = MouthVector(0.25, 0.12, 0.45, 0.45, 0.12, 0.12, 0.12, 0.25)
    /// Per-sample decay at ~60 Hz: half-life about 23 s.
    let decay: Float = 0.9995
    private(set) var runMax: MouthVector
    private var prevAdj = MouthVector(repeating: 0)

    init() { runMax = floor }

    mutating func calibrate(_ neutral: [FaceSample]) {
        let tracked = neutral.filter(\.tracked).map(\.mouthVector)
        guard tracked.count >= 5 else { return }
        var base = MouthVector(repeating: 0)
        for lane in 0..<8 {
            let sorted = tracked.map { $0[lane] }.sorted()
            base[lane] = sorted[sorted.count / 2]
        }
        // A player who calibrates with the mouth open must not lose all their range.
        let cap = MouthVector(0.3, 0.3, 0.3, 0.3, 0.3, 0.3, 0.3, 0.15)
        baseline = pointwiseMin(base, cap)
        runMax = floor
        prevAdj = MouthVector(repeating: 0)
    }

    /// Returns the normalized vector (0...1 per lane).
    mutating func process(_ raw: MouthVector) -> MouthVector {
        let adj = pointwiseMax(raw - baseline, MouthVector(repeating: 0))
        // Track the max of a 2-sample average so a one-frame glitch does not inflate it.
        let smooth = (adj + prevAdj) * 0.5
        prevAdj = adj
        runMax = pointwiseMax(pointwiseMax(runMax * decay, smooth), floor)
        return pointwiseMin(adj / runMax, MouthVector(repeating: 1))
    }
}

/// One sample after normalization, kept in the scorer's rolling window.
struct ScoredSample {
    var t: TimeInterval
    var tracked: Bool
    /// Normalized lanes, 0...1. Zero when untracked.
    var v: MouthVector
    var open: Float { v[MouthLane.open] }
}

/// What the mouth should do for a word, guessed from its Romanian spelling.
struct WordProfile: Equatable {
    enum Vowel: Equatable { case rounded, open, none }
    /// Starts with m/b/p/f/v: lips closed (or lip to teeth) before opening.
    var labial: Bool
    var vowel: Vowel

    init(labial: Bool, vowel: Vowel) {
        self.labial = labial
        self.vowel = vowel
    }

    init(text: String) {
        let folded = text.lowercased()
            .folding(options: [.diacriticInsensitive], locale: Locale(identifier: "ro_RO"))
        let letters = folded.filter { $0.isLetter }
        labial = letters.first.map { "mbpfv".contains($0) } ?? false
        var rounded = 0, open = 0
        var first: Vowel = .none
        for ch in letters {
            if "ou".contains(ch) {
                rounded += 1
                if first == .none { first = .rounded }
            } else if "aeiy".contains(ch) {
                open += 1
                if first == .none { first = .open }
            }
        }
        if rounded == 0 && open == 0 { vowel = .none }
        else if rounded > open { vowel = .rounded }
        else if open > rounded { vowel = .open }
        else { vowel = first }
    }
}

/// The performer's reference take, normalized the same way as the player
/// (baseline = 5th percentile per lane, scale = 95th percentile).
struct NormalizedReference {
    let t: [TimeInterval]
    let v: [MouthVector]

    init?(_ track: ReferenceTrack) {
        let tracked = track.samples.filter(\.tracked).sorted { $0.t < $1.t }
        guard tracked.count >= 10 else { return nil }
        let raw = tracked.map(\.mouthVector)
        var base = MouthVector(repeating: 0)
        var top = MouthVector(repeating: 0)
        for lane in 0..<8 {
            let s = raw.map { $0[lane] }.sorted()
            base[lane] = s[Int(Double(s.count - 1) * 0.05)]
            top[lane] = s[Int(Double(s.count - 1) * 0.95)]
        }
        /// Funnel/pucker floors are high on purpose: real "o/u" rounding peaks around 0.7-0.8 raw, while
    /// "bla bla" stays near 0.2. A low floor would stretch that tiny range to 1 and reward it.
    let floor = MouthVector(0.25, 0.12, 0.45, 0.45, 0.12, 0.12, 0.12, 0.25)
        let scale = pointwiseMax(top - base, floor)
        let zero = MouthVector(repeating: 0), one = MouthVector(repeating: 1)
        t = tracked.map(\.t)
        v = raw.map { pointwiseMin(pointwiseMax($0 - base, zero) / scale, one) }
    }

    /// Number of reference samples inside [a, b].
    func count(in a: TimeInterval, _ b: TimeInterval) -> Int {
        lowerBound(b + 1e-9) - lowerBound(a)
    }

    /// Linearly interpolated vector at song time `x` (clamped at the ends).
    func value(at x: TimeInterval) -> MouthVector {
        let i = lowerBound(x)
        if i <= 0 { return v[0] }
        if i >= t.count { return v[t.count - 1] }
        let t0 = t[i - 1], t1 = t[i]
        let f = t1 > t0 ? Float((x - t0) / (t1 - t0)) : 0
        return v[i - 1] + (v[i] - v[i - 1]) * f
    }

    private func lowerBound(_ x: TimeInterval) -> Int {
        var lo = 0, hi = t.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if t[mid] < x { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }
}

@inline(__always) func clamp01(_ x: Double) -> Double { max(0, min(1, x)) }
