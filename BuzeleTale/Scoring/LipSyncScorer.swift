import Foundation

/// Scores a take word by word from face samples.
///
/// word score = 0.5 timing + 0.3 energy + 0.2 shape (each 0...1)
/// - timing: mouth-opening onset (or lip closure for m/b/p) near word.start.
/// - energy: normalized mouth opening vs. the vocal loudness curve over the word.
/// - shape: expected mouth shape from the spelling, or similarity to the performer's reference take.
///
/// Called on the main thread about 60 times a second; keeps only a short rolling window of samples.
final class LipSyncScorer: LipSyncScoring {

    // MARK: Tuning

    enum Tuning {
        static let perfect = 0.72
        static let good = 0.58
        /// Component weights. Shape carries the most: it is what separates mouthing the words from flapping.
        static let wTiming = 0.20, wEnergy = 0.15, wShape = 0.65
        /// Minimum shape score for PERFECT / BUN, so good rhythm alone can't earn them.
        static let perfectShape = 0.78
        static let goodShape = 0.66
        /// APROAPE: close to BUN but not there.
        static let almost = 0.45
        static let almostShape = 0.5
        /// A word is decided once a sample arrives this long after its end.
        static let decideDelay: TimeInterval = 0.25
        /// Onset search window around word.start.
        static let onsetBefore: TimeInterval = 0.25
        static let onsetAfter: TimeInterval = 0.30
        /// Timing falls from 1 to 0 over this distance (after the dead zone).
        static let timingSpan: TimeInterval = 0.30
        static let timingDeadZone: TimeInterval = 0.05
        static let openThreshold: Float = 0.25
        static let closedThreshold: Float = 0.15
        /// Fraction of tracked samples needed in a word window, else miss.
        static let minTracked = 0.4
        static let syncAlpha = 0.3
        static let tickInterval: TimeInterval = 0.1
        /// Assumed vocal loudness inside a word when no loudness curve is available.
        static let flatLoudness: Float = 0.75
    }

    // MARK: Public state

    private(set) var state = LiveScoreState()
    private(set) var results: [WordResult] = []
    private(set) var ticks: [ScoreTick] = []

    // MARK: Private

    private let words: [LyricWord]
    private let profiles: [WordProfile]
    private let loudness: LoudnessCurve
    private let reference: NormalizedReference?

    private var normalizer = MouthNormalizer()
    private var buffer: [ScoredSample] = []
    private var pendingIndex = 0
    private var currentIndex = 0
    private var lastTickT: TimeInterval = -.infinity
    private var lastT: TimeInterval = -.infinity
    private let contrast = VowelContrast()
    private var hasSync = false

    init(song: Song, loudness: LoudnessCurve, reference: ReferenceTrack?) {
        words = song.takeWords.sorted { $0.start < $1.start }
        profiles = words.map { WordProfile(text: $0.text) }
        self.loudness = loudness
        self.reference = reference.flatMap(NormalizedReference.init)
        buffer.reserveCapacity(512)
    }

    // MARK: LipSyncScoring

    func calibrate(neutral: [FaceSample]) {
        normalizer.calibrate(neutral)
    }

    func ingest(_ sample: FaceSample) -> [WordResult] {
        let t = sample.t
        let v: MouthVector = sample.tracked ? normalizer.process(sample.mouthVector) : MouthVector(repeating: 0)
        if t >= lastT {
            buffer.append(ScoredSample(t: t, tracked: sample.tracked, v: v))
            lastT = t
        }

        state.faceTracked = sample.tracked
        state.mouthOpening = Double(v[MouthLane.open])

        var decided: [WordResult] = []
        while pendingIndex < words.count, t > words[pendingIndex].end + Tuning.decideDelay {
            decided.append(decide(index: pendingIndex, at: t))
            pendingIndex += 1
        }

        updateCurrentWord(t)
        if t - lastTickT >= Tuning.tickInterval { appendTick(t) }
        prune(now: t)
        return decided
    }

    func finish(at songTime: TimeInterval) -> [WordResult] {
        var decided: [WordResult] = []
        while pendingIndex < words.count {
            decided.append(decide(index: pendingIndex, at: songTime))
            pendingIndex += 1
        }
        state.currentWordId = nil
        appendTick(max(songTime, lastTickT))
        return decided
    }

    // MARK: Bookkeeping

    private func updateCurrentWord(_ t: TimeInterval) {
        while currentIndex < words.count, words[currentIndex].end < t { currentIndex += 1 }
        guard currentIndex < words.count else { state.currentWordId = nil; return }
        let w = words[currentIndex]
        state.currentWordId = (w.start <= t || w.start - t <= 0.5) ? w.id : nil
    }

    private func appendTick(_ t: TimeInterval) {
        ticks.append(ScoreTick(t: t, score: state.score, combo: state.combo, sync: state.sync))
        lastTickT = t
    }

    private func prune(now t: TimeInterval) {
        var cutoff = t - 1.0
        if pendingIndex < words.count {
            cutoff = min(cutoff, words[pendingIndex].start - 0.6)
        }
        var drop = lowerBound(buffer, cutoff)
        drop = max(drop, buffer.count - 2000)
        if drop > 0 { buffer.removeFirst(drop) }
    }

    // MARK: Deciding a word

    private func decide(index: Int, at t: TimeInterval) -> WordResult {
        let word = words[index]
        let profile = profiles[index]

        let a = lowerBound(buffer, word.start - 0.45)
        let b = lowerBound(buffer, word.end + 0.3 + 1e-9)
        var series: [ScoredSample] = []
        series.reserveCapacity(max(0, b - a))
        var total = 0, tracked = 0
        if a < b {
            for s in buffer[a..<b] {
                if s.t >= word.start - 0.1 && s.t <= word.end + 0.1 {
                    total += 1
                    if s.tracked { tracked += 1 }
                }
                if s.tracked { series.append(s) }
            }
        }

        var timing = 0.0, energy = 0.0, shape = 0.0
        if total > 0, Double(tracked) / Double(total) >= Tuning.minTracked, series.count >= 3 {
            timing = timingScore(word, profile, series)
            energy = energyScore(word, series)
            shape = shapeScore(word, profile, series)
        }
        let wordScore = Tuning.wTiming * timing + Tuning.wEnergy * energy + Tuning.wShape * shape

        let judgement: Judgement
        if wordScore >= Tuning.perfect && shape >= Tuning.perfectShape { judgement = .perfect }
        else if wordScore >= Tuning.good && shape >= Tuning.goodShape { judgement = .good }
        else if wordScore >= Tuning.almost && shape >= Tuning.almostShape { judgement = .almost }
        else { judgement = .miss }
        state.combo = judgement == .miss ? 0 : state.combo + 1
        state.maxCombo = max(state.maxCombo, state.combo)
        let multiplier = 1 + Double(min(state.combo, 20)) / 10
        let base = Int((wordScore * 100).rounded())
        // RATAT earns nothing: only words you actually mouthed count. APROAPE earns half.
        let share = judgement == .miss ? 0 : (judgement == .almost ? 0.5 : 1)
        let points = Int((Double(base) * multiplier * share).rounded())
        state.score += points

        if hasSync {
            state.sync = state.sync * (1 - Tuning.syncAlpha) + wordScore * Tuning.syncAlpha
        } else {
            state.sync = wordScore
            hasSync = true
        }

        let result = WordResult(wordId: word.id, judgement: judgement, points: points,
                                timing: timing, energy: energy, shape: shape,
                                decidedAt: t, combo: state.combo)
        results.append(result)
        state.lastResult = result
        return result
    }

    // MARK: Timing

    private func timingScore(_ word: LyricWord, _ profile: WordProfile, _ s: [ScoredSample]) -> Double {
        let lo = word.start - Tuning.onsetBefore
        let hi = word.start + Tuning.onsetAfter
        var best: Double?
        // Distinct onsets in the window (merged within 0.12 s). Many onsets = flapping, not syncing.
        var onsets: [Double] = []
        func consider(_ tc: Double) {
            guard tc >= lo, tc <= hi else { return }
            if !onsets.contains(where: { abs($0 - tc) < 0.12 }) { onsets.append(tc) }
            let d = abs(tc - word.start)
            if best == nil || d < best! { best = d }
        }

        let n = s.count
        for i in 1..<n {
            let p = s[i - 1], c = s[i]
            guard c.t >= lo - 0.05, p.t <= hi + 0.05 else { continue }

            // Rise of the opening above the threshold.
            if p.open < Tuning.openThreshold && c.open >= Tuning.openThreshold {
                consider(crossTime(p, c, Tuning.openThreshold))
            }

            // m/b/p/f/v: a lip closure right before the opening also marks the word.
            if profile.labial {
                if p.open < Tuning.closedThreshold && c.open >= Tuning.closedThreshold && hasRise(s, from: i) {
                    consider(crossTime(p, c, Tuning.closedThreshold))
                }
                if p.open >= Tuning.closedThreshold && c.open < Tuning.closedThreshold && hasRise(s, from: i) {
                    consider(c.t)
                }
                let lips = max(c.v[MouthLane.close], c.v[MouthLane.press])
                let lipsPrev = max(p.v[MouthLane.close], p.v[MouthLane.press])
                if lips >= 0.5 && lipsPrev < 0.5 && hasRise(s, from: i) {
                    consider(c.t)
                }
            }

            // Strongest positive slope (re-opening without a full close, fast lyrics).
            if i >= 2 && i < n - 1 {
                let sl = slope(s, i), slPrev = slope(s, i - 1), slNext = slope(s, i + 1)
                if sl >= 1.0 && sl >= slPrev && sl > slNext {
                    let rise = maxOpen(s, from: c.t, to: c.t + 0.15) - minOpen(s, from: c.t - 0.15, to: c.t)
                    if rise >= 0.15 {
                        consider((s[i - 2].t + c.t) * 0.5 - 0.03)
                    }
                }
            }
        }

        guard let d = best else {
            // No clear onset: partial credit if the mouth is at least moving.
            let moving = maxOpen(s, from: lo, to: word.end) - minOpen(s, from: lo, to: word.end)
            return moving >= 0.25 ? 0.3 : 0
        }
        let flapPenalty = onsets.count >= 3 ? 0.7 : 1.0
        return flapPenalty * clamp01(1 - max(0, d - Tuning.timingDeadZone) / Tuning.timingSpan)
    }

    private func slope(_ s: [ScoredSample], _ i: Int) -> Float {
        let j = max(0, i - 2)
        let dt = s[i].t - s[j].t
        guard dt > 0.01 else { return 0 }
        return (s[i].open - s[j].open) / Float(dt)
    }

    private func crossTime(_ a: ScoredSample, _ b: ScoredSample, _ level: Float) -> Double {
        let dv = b.open - a.open
        guard dv > 1e-6 else { return b.t }
        return a.t + Double((level - a.open) / dv) * (b.t - a.t)
    }

    /// The mouth opens by at least 0.2 within 0.35 s after sample i.
    private func hasRise(_ s: [ScoredSample], from i: Int) -> Bool {
        maxOpen(s, from: s[i].t, to: s[i].t + 0.35) >= s[i].open + 0.2
    }

    // MARK: Energy

    /// Compared over the word plus a little silence on each side when a loudness curve exists,
    /// so a mouth that stays open (or flaps) through pauses loses points.
    private func energyScore(_ word: LyricWord, _ s: [ScoredSample]) -> Double {
        let flat = loudness.values.isEmpty
        let a = flat ? word.start : word.start - 0.1
        let dur = max(word.end - word.start, 0.06) + (flat ? 0 : 0.25)
        let steps = max(3, min(100, Int(dur / 0.02)))
        var target = [Float](repeating: 0, count: steps)
        for k in 0..<steps {
            let x = a + dur * (Double(k) + 0.5) / Double(steps)
            target[k] = flat ? Tuning.flatLoudness : loudness.value(at: x)
        }
        var bestErr = Float.infinity
        for lag in [-0.1, -0.05, 0, 0.05, 0.1] {
            var err: Float = 0
            for k in 0..<steps {
                let x = a + dur * (Double(k) + 0.5) / Double(steps) + lag
                err += abs(interp(s, x)[MouthLane.open] - target[k])
            }
            bestErr = min(bestErr, err / Float(steps))
        }
        return clamp01(1 - Double(bestErr))
    }

    // MARK: Shape

    private func shapeScore(_ word: LyricWord, _ profile: WordProfile, _ s: [ScoredSample]) -> Double {
        let viseme = visemeShapeScore(word, s, contrast: contrast)
        if let ref = reference, let score = referenceShape(word, s, ref) {
            return viseme.map { 0.5 * $0 + 0.5 * score } ?? score
        }
        return viseme ?? heuristicShape(word, profile, s)
    }

    private func heuristicShape(_ word: LyricWord, _ profile: WordProfile, _ s: [ScoredSample]) -> Double {
        let a = word.start, b = word.end + 0.1
        var peakOpen: Float = 0, peakRound: Float = 0, smileSum: Float = 0
        var count = 0
        for x in s where x.t >= a && x.t <= b {
            peakOpen = max(peakOpen, x.open)
            peakRound = max(peakRound, max(x.v[MouthLane.funnel], x.v[MouthLane.pucker]))
            smileSum += x.v[MouthLane.smile]
            count += 1
        }
        guard count > 0 else { return 0 }
        let smile = Double(smileSum) / Double(count)
        let open = Double(peakOpen), round = Double(peakRound)
        let activity = clamp01(max(open, round) / 0.35)

        var vowelScore: Double
        switch profile.vowel {
        case .rounded:
            vowelScore = clamp01(0.45 + 0.8 * round)
        case .open:
            vowelScore = clamp01(0.55 + 0.6 * open + 0.15 * smile - 0.3 * max(0, round - 0.6))
        case .none:
            vowelScore = 0.8
        }
        vowelScore *= activity

        guard profile.labial else { return vowelScore }

        // Lips closed (or pressed) just before the word, then open.
        var minOpenEarly: Float = 1, lipsEarly: Float = 0
        for x in s where x.t >= word.start - 0.25 && x.t <= word.start + 0.12 {
            minOpenEarly = min(minOpenEarly, x.open)
            lipsEarly = max(lipsEarly, max(x.v[MouthLane.close], x.v[MouthLane.press], x.v[MouthLane.roll]))
        }
        let closure = max(clamp01((0.4 - Double(minOpenEarly)) / 0.3), clamp01(Double(lipsEarly) / 0.5))
        let openAfter = clamp01(open / 0.35)
        let labialScore = openAfter * (0.4 + 0.6 * closure)
        return 0.5 * labialScore + 0.5 * vowelScore
    }

    /// Similarity of the player's mouth vector to the reference over the word, best over ±120 ms lag.
    /// Nil when the reference does not cover the word.
    private func referenceShape(_ word: LyricWord, _ s: [ScoredSample], _ ref: NormalizedReference) -> Double? {
        let a = word.start - 0.05, b = word.end + 0.05
        guard ref.count(in: a - 0.2, b + 0.2) >= 3 else { return nil }
        let dur = b - a
        let steps = max(4, min(80, Int(dur / 0.025)))
        var player = [MouthVector](repeating: .zero, count: steps)
        var times = [Double](repeating: 0, count: steps)
        var pNorm2: Float = 0
        for k in 0..<steps {
            let x = a + dur * (Double(k) + 0.5) / Double(steps)
            times[k] = x
            player[k] = interp(s, x)
            pNorm2 += (player[k] * player[k]).sum()
        }

        var best = 0.0
        for lag in stride(from: -0.12, through: 0.1201, by: 0.04) {
            var dot: Float = 0, rNorm2: Float = 0
            for k in 0..<steps {
                // Player late by `lag` compared with the reference.
                let r = ref.value(at: times[k] - lag)
                dot += (player[k] * r).sum()
                rNorm2 += (r * r).sum()
            }
            let pn = pNorm2.squareRoot(), rn = rNorm2.squareRoot()
            let sim: Double
            if pn < 1e-4 && rn < 1e-4 {
                sim = 0.8  // both at rest
            } else if pn < 1e-4 || rn < 1e-4 {
                sim = 0
            } else {
                let cosine = Double(dot / (pn * rn))
                let magRatio = Double(min(pn, rn) / max(pn, rn))
                sim = cosine * magRatio.squareRoot()
            }
            best = max(best, sim)
        }
        return clamp01((best - 0.3) / 0.5)
    }

    // MARK: Series helpers (s is sorted by t, tracked only)

    private func interp(_ s: [ScoredSample], _ x: Double) -> MouthVector {
        let i = lowerBound(s, x)
        if i <= 0 { return s[0].v }
        if i >= s.count { return s[s.count - 1].v }
        let p = s[i - 1], c = s[i]
        // Do not bridge long tracking gaps.
        if c.t - p.t > 0.25 { return x - p.t < c.t - x ? p.v : c.v }
        let f = c.t > p.t ? Float((x - p.t) / (c.t - p.t)) : 0
        return p.v + (c.v - p.v) * f
    }

    private func maxOpen(_ s: [ScoredSample], from a: Double, to b: Double) -> Float {
        var m: Float = 0
        var i = lowerBound(s, a)
        while i < s.count, s[i].t <= b { m = max(m, s[i].open); i += 1 }
        return m
    }

    private func minOpen(_ s: [ScoredSample], from a: Double, to b: Double) -> Float {
        var m: Float = 1
        var i = lowerBound(s, a)
        while i < s.count, s[i].t <= b { m = min(m, s[i].open); i += 1 }
        return m
    }

    private func lowerBound(_ s: [ScoredSample], _ x: Double) -> Int {
        var lo = 0, hi = s.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if s[mid].t < x { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }
}
