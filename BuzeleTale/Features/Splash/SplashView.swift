import SwiftUI

/// Cue times for the splash, in seconds from start. `tools/make_splash_sfx.py` uses the same numbers.
enum SplashTimeline {
    static let heartbeat = 0.05
    static let lipsIn = 0.25
    /// The "mmmm" of the kiss sample starts here; the lips pucker through it.
    static let kissStart = 0.64
    /// The "uah" release of the kiss.
    static let smack = 1.16
    static let logoMove = 1.55
    static let wordmark = Array("BUZELETALE")
    static let wordmarkIn = 1.62
    static let letterStagger = 0.035
    static func letterTime(_ i: Int) -> Double { wordmarkIn + Double(i) * letterStagger }
    /// "by GLOBAL RECORDS" fades in once the wordmark has landed.
    static let labelIn = 2.05
    static let end = 2.9
}

/// Launch splash: neon lips glow in, pucker through one long "mmmm-uah" kiss with a soft heart burst,
/// then settle above the wordmark. Tap anywhere to skip.
struct SplashView: View {
    var onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?
    @State private var fx: SplashFX?
    @State private var finished = false

    var body: some View {
        GeometryReader { geo in
            if reduceMotion {
                CalmSplash()
            } else {
                TimelineView(.animation(paused: start == nil || finished)) { tl in
                    let t = Self.frozenTime ?? start.map { tl.date.timeIntervalSince($0) } ?? 0
                    SplashFrame(t: t, size: geo.size)
                }
            }
        }
        .background(Color.black)
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { finish(skipped: true) }
        .task {
            if Self.frozenTime != nil { return }
            if reduceMotion {
                try? await Task.sleep(for: .seconds(1.4))
            } else {
                let fx = SplashFX()
                self.fx = fx
                fx.start()
                start = .now
                try? await Task.sleep(for: .seconds(SplashTimeline.end))
            }
            finish(skipped: false)
        }
        .statusBarHidden()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("BuzeleTale")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Atinge ca să sari peste")
    }

    /// Debug aid: launch with `-SplashFreeze 1.2` to hold the splash on one moment (tap still skips).
    private static let frozenTime: Double? = {
        #if DEBUG
        let v = UserDefaults.standard.double(forKey: "SplashFreeze")
        return v > 0 ? v : nil
        #else
        return nil
        #endif
    }()

    private func finish(skipped: Bool) {
        guard !finished else { return }
        finished = true
        if skipped { fx?.stop() }
        onFinish()
    }
}

// MARK: - One frame

/// Every visual is a pure function of `t`, so audio, haptics and picture stay locked together.
private struct SplashFrame: View {
    let t: Double
    let size: CGSize

    private typealias T = SplashTimeline

    private var w: Double { size.width }
    private var h: Double { size.height }
    private var lipsWidth: Double { min(w * 0.56, 280) }
    private var cy: Double { h * 0.45 }

    var body: some View {
        ZStack {
            Color.black
            glow
            ring
            lips
            KissHearts(t: t - T.smack, center: CGPoint(x: w / 2, y: cy))
            wordmarkBlock
            labelBlock
        }
        .frame(width: w, height: h)
        .clipped()
    }

    // MARK: Kiss

    /// 0 before the kiss, 1 at the smack: the slow "mmmm" build.
    private var build: Double {
        guard t >= T.kissStart else { return 0 }
        return ease(min(1, (t - T.kissStart) / (T.smack - T.kissStart)))
    }

    private var sinceSmack: Double? { t >= T.smack ? t - T.smack : nil }

    private var pose: LipsPose {
        if let u = sinceSmack {
            return LipsPose(pucker: 0.9 * exp(-u * 10) * cos(u * 14), open: 0.5 * exp(-u * 6) * min(1, u * 20))
        }
        return LipsPose(pucker: 0.9 * build, open: 0.12 * build)
    }

    /// 0 → 1 as the lips glide up to make room for the wordmark.
    private var settle: Double {
        guard t >= T.logoMove else { return 0 }
        return ease((t - T.logoMove) / 0.45)
    }

    private var lipsScale: Double {
        guard t >= T.lipsIn else { return 0 }
        let u = t - T.lipsIn
        let intro = 1 - exp(-u * 7) * cos(u * 9)
        let lean = 1 + 0.06 * build
        let punch = sinceSmack.map { 1 + 0.05 * exp(-$0 * 8) } ?? 1
        let breath = 1 + 0.012 * sin(t * 5)
        return intro * lean * punch * breath * (1 - 0.45 * settle)
    }

    private var lips: some View {
        LipsLogo(pose: pose, glow: 0.8 + 0.5 * build + (sinceSmack.map { 0.5 * exp(-$0 * 4) } ?? 0))
            .frame(width: lipsWidth)
            .scaleEffect(lipsScale)
            .position(x: w / 2, y: cy - 78 * settle)
    }

    private var glow: some View {
        let beat = t >= T.heartbeat ? exp(-(t - T.heartbeat) * 6) : 0
        let flash = sinceSmack.map { 0.3 * exp(-$0 * 5) } ?? 0
        let strength = min(0.7, 0.14 + 0.25 * beat + 0.18 * build + flash)
        return RadialGradient(colors: [Theme.pink.opacity(strength), Theme.pink.opacity(strength * 0.2), .clear],
                              center: UnitPoint(x: 0.5, y: 0.45),
                              startRadius: 0,
                              endRadius: max(w, h) * 0.5)
    }

    @ViewBuilder
    private var ring: some View {
        if let u = sinceSmack, u < 0.8 {
            let x = u / 0.8
            let d = lipsWidth * (0.8 + 1.4 * (1 - pow(1 - x, 3)))
            Circle()
                .stroke(Theme.pink, lineWidth: 2)
                .frame(width: d, height: d)
                .opacity(0.5 * (1 - x))
                .position(x: w / 2, y: cy)
        }
    }

    // MARK: Wordmark

    private var wordmarkBlock: some View {
        let fontSize = min((w - 48) / 7.2, 58)
        return HStack(spacing: 0) {
            ForEach(Array(T.wordmark.enumerated()), id: \.offset) { i, ch in
                letter(ch, i, fontSize)
            }
        }
        .position(x: w / 2, y: cy + 45)
    }

    private var labelBlock: some View {
        let u = t - T.labelIn
        let p: Double = u <= 0 ? 0 : ease(min(1, u / 0.4))
        return LabelMark(height: 24)
            .opacity(0.9 * p)
            .offset(y: 8 * (1 - p))
            .position(x: w / 2, y: h - 64)
    }

    private func letter(_ ch: Character, _ i: Int, _ fontSize: Double) -> some View {
        let u = t - T.letterTime(i)
        let p: Double = u <= 0 ? 0 : ease(u / 0.3)
        let fill: Color = i < 6 ? .white : Theme.pink
        return Text(String(ch))
            .font(Theme.display(fontSize))
            .foregroundStyle(fill)
            .shadow(color: Theme.pink.opacity(0.6), radius: 14)
            .scaleEffect(1.15 - 0.15 * p)
            .offset(y: 12 * (1 - p))
            .opacity(p)
    }
}

// MARK: - Pieces

/// A soft handful of hearts that float up after the kiss. `t` is time since the smack.
private struct KissHearts: View {
    let t: Double
    let center: CGPoint

    private static let hearts: [(angle: Double, speed: Double, size: Double, sway: Double, white: Bool)] = {
        var rng = BrandRandom(seed: 2026)
        return (0..<16).map { i in
            (rng.range(-.pi * 0.95, -.pi * 0.05), rng.range(160, 420), rng.range(10, 22), rng.range(0, 6.28), i % 4 == 0)
        }
    }()

    var body: some View {
        Canvas { ctx, _ in
            guard t > 0, t < 1.6 else { return }
            let heart = ctx.resolve(Image(systemName: "heart.fill"))
            let life = t / 1.6
            for hrt in Self.hearts {
                let d = hrt.speed * (1 - exp(-t * 2.5)) / 2.5
                let x = center.x + cos(hrt.angle) * d + 8 * sin(t * 4 + hrt.sway)
                let y = center.y + sin(hrt.angle) * d - 40 * t
                var c = ctx
                c.opacity = (1 - life) * min(1, t * 8) * 0.85
                var img = heart
                img.shading = .color(hrt.white ? .white : Theme.pink)
                c.draw(img, in: CGRect(x: x - hrt.size / 2, y: y - hrt.size / 2, width: hrt.size, height: hrt.size))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Reduce Motion: lips and wordmark fade in, one soft glow pulse.
private struct CalmSplash: View {
    @State private var shown = false

    var body: some View {
        ZStack {
            Color.black
            RadialGradient(colors: [Theme.pink.opacity(shown ? 0.35 : 0.1), .clear],
                           center: .center, startRadius: 0, endRadius: 420)
            VStack(spacing: 16) {
                LipsLogo()
                    .frame(width: 150)
                Text("BuzeleTale")
                    .font(Theme.display(46))
                    .foregroundStyle(Theme.pink)
                    .shadow(color: Theme.pink.opacity(0.65), radius: 16)
            }
            .opacity(shown ? 1 : 0)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.6)) { shown = true }
        }
    }
}

private func ease(_ x: Double) -> Double {
    let c = min(max(x, 0), 1)
    return c * c * (3 - 2 * c)
}

#Preview {
    SplashView {}
}
