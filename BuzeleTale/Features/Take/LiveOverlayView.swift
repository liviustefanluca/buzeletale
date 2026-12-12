import SwiftUI

/// The live show: score, combo, sync, ghost race, pop-ups, karaoke, countdown, mouth meter.
struct LiveOverlayView: View {
    @ObservedObject var vm: TakeViewModel
    let onExit: (() -> Void)?
    @StateObject private var brain = CompanionBrain()

    var body: some View {
        TimelineView(.animation) { _ in
            let t = vm.songTimeNow()
            ZStack {
                scrims

                VStack(spacing: 10) {
                    topBar(t: t)
                    if !vm.faceVisible {
                        FaceLostBanner()
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    Spacer(minLength: 0)
                    KaraokeView(lines: vm.takeLines, t: t, judgements: vm.judgements)
                        .padding(.bottom, 8)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 12)
                .animation(.spring(response: 0.35, dampingFraction: 0.75), value: vm.faceVisible)

                CountdownView(t: t, takeStart: vm.song.takeStart, takeEnd: vm.song.takeEnd)

                if vm.isCompete {
                    PopupLayer(popups: vm.popups)
                        .offset(y: 90)
                        .allowsHitTesting(false)
                    GhostPassFlash(trigger: vm.ghostPassCount)
                        .offset(y: -40)
                        .allowsHitTesting(false)
                }

            }
            .onChange(of: companionStage(t: t), initial: true) { _, stage in
                guard vm.isCompete else { return }
                brain.enter(stage, at: t, sync: vm.live.sync)
            }
        }
        .onChange(of: vm.live.lastResult) { _, result in
            guard let result else { return }
            brain.wordJudged(result.judgement, sync: vm.live.sync, at: vm.songTimeNow())
        }
        .onChange(of: vm.live.combo) { old, new in
            brain.comboChanged(from: old, to: new, at: vm.songTimeNow())
        }
        .onChange(of: vm.ghostPassCount) { _, _ in
            brain.ghostPassed(handle: vm.ghost?.handle, at: vm.songTimeNow())
        }
        .onChange(of: vm.faceVisible) { _, visible in
            let t = vm.songTimeNow()
            guard vm.isCompete, !visible, t >= vm.song.takeStart, t < vm.song.takeEnd else { return }
            brain.faceLost(at: t)
        }
    }

    private func companionStage(t: TimeInterval) -> CompanionBrain.Stage {
        if t < vm.song.takeStart { return .countdown }
        if t < vm.song.takeEnd { return .live }
        return .final
    }

    private func companionInput(t: TimeInterval) -> CompanionPose.Input {
        CompanionPose.Input(t: t,
                            takeStart: vm.song.takeStart,
                            takeEnd: vm.song.takeEnd,
                            reaction: brain.reaction,
                            mood: brain.mood,
                            finalGood: brain.finalGood,
                            faceVisible: vm.faceVisible,
                            vocal: vm.vocalLevel(at: t))
    }

    private var scrims: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 230)
            Spacer()
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.88)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 320)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func topBar(t: TimeInterval) -> some View {
        if vm.isCompete {
            VStack(spacing: 10) {
                CompeteHeader(brain: brain,
                              companion: companionInput(t: t),
                              score: vm.live.score,
                              combo: vm.live.combo,
                              lips: vm.lipShape,
                              tracked: vm.faceVisible,
                              onExit: onExit) {
                    lipsMirror
                }
                .zIndex(1)
                SyncMeter(sync: vm.live.sync)
                if let ghost = vm.ghost {
                    GhostRaceBar(myScore: vm.live.score,
                                 ghostScore: ghost.score(at: t),
                                 ghostHandle: ghost.handle,
                                 scale: max(ghost.finalScore, vm.live.score, 1))
                }
            }
        } else {
            HStack(alignment: .top) {
                if vm.isPractice { PracticeBadge() } else { ReferenceBadge(t: t) }
                Spacer()
                LipsColumn(lips: vm.lipShape, tracked: vm.faceVisible, onExit: onExit) {
                    lipsMirror
                }
            }
        }
    }

    private var lipsMirror: some View {
        LipsMirror(tracker: vm.tracker, tracked: vm.faceVisible, side: LipsColumnLayout.mirrorSide)
    }
}

// MARK: - Compete header

/// Robot cheers on the left, your lips on the right, score and combo in between.
struct CompeteHeader<Mirror: View>: View {
    @ObservedObject var brain: CompanionBrain
    let companion: CompanionPose.Input
    let score: Int
    let combo: Int
    let lips: LipShape
    let tracked: Bool
    let onExit: (() -> Void)?
    @ViewBuilder let mirror: () -> Mirror

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 6) {
                ScoreTicker(score: score, alignment: .center)
                ComboBadge(combo: combo)
            }
            .frame(maxWidth: 190)
            // Drawn after the score so the robot's speech bubble stays on top of the combo pulse.
            HStack(alignment: .top, spacing: 0) {
                CompanionView(brain: brain, input: companion)
                    .padding(.leading, -6)
                    .padding(.top, -26)
                Spacer(minLength: 0)
                LipsColumn(lips: lips, tracked: tracked, onExit: onExit, mirror: mirror)
            }
        }
    }
}

enum LipsColumnLayout {
    static let mirrorSide: CGFloat = 76
}

/// Top right: the live camera close-up of your lips, and under it the virtual lips copying their shape,
/// so it is obvious the lips are tracked live.
struct LipsColumn<Mirror: View>: View {
    let lips: LipShape
    let tracked: Bool
    let onExit: (() -> Void)?
    @ViewBuilder let mirror: () -> Mirror

    var body: some View {
        VStack(spacing: 2) {
            mirror()
                .frame(width: LipsColumnLayout.mirrorSide, height: LipsColumnLayout.mirrorSide)
                .overlay(alignment: .topTrailing) {
                    if let onExit {
                        ExitButton(action: onExit)
                            .scaleEffect(0.72)
                            .offset(x: 12, y: -12)
                    }
                }
            LipsMeter(shape: lips, tracked: tracked)
        }
    }
}

// MARK: - Score

struct ScoreTicker: View {
    let score: Int
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            Text("SCOR")
                .font(Theme.body(12, weight: .heavy))
                .tracking(3)
                .foregroundStyle(Theme.textSecondary)
            Text(score, format: .number)
                .font(Theme.display(52))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(value: Double(score)))
                .animation(.snappy(duration: 0.3), value: score)
                .shadow(color: Theme.pink.opacity(0.6), radius: 10)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

struct ComboBadge: View {
    let combo: Int
    @State private var pulse = 0
    @State private var shake = 0
    @State private var dimmed = false

    var body: some View {
        HStack(spacing: 4) {
            Text("x\(combo)")
                .font(Theme.display(30))
                .monospacedDigit()
            Text("COMBO")
                .font(Theme.body(13, weight: .black))
                .tracking(1.5)
        }
        .foregroundStyle(combo > 0 ? Color.black : Color.white.opacity(0.7))
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(
            Capsule().fill(combo > 0 ? Theme.lime : Color.white.opacity(0.15))
        )
        .shadow(color: combo > 0 ? Theme.lime.opacity(0.7) : .clear, radius: 12)
        .opacity(dimmed ? 0.45 : 1)
        .keyframeAnimator(initialValue: 1.0, trigger: pulse) { content, scale in
            content.scaleEffect(scale)
        } keyframes: { _ in
            KeyframeTrack {
                SpringKeyframe(1.35, duration: 0.1)
                SpringKeyframe(1.0, duration: 0.35, spring: .bouncy)
            }
        }
        .keyframeAnimator(initialValue: 0.0, trigger: shake) { content, x in
            content.offset(x: x)
        } keyframes: { _ in
            KeyframeTrack {
                LinearKeyframe(-12, duration: 0.05)
                LinearKeyframe(10, duration: 0.07)
                LinearKeyframe(-7, duration: 0.07)
                LinearKeyframe(4, duration: 0.06)
                LinearKeyframe(0, duration: 0.05)
            }
        }
        .onChange(of: combo) { old, new in
            if new > old {
                pulse += 1
            } else if new < old {
                shake += 1
                withAnimation(.easeOut(duration: 0.15)) { dimmed = true }
                withAnimation(.easeIn(duration: 0.4).delay(0.6)) { dimmed = false }
            }
        }
    }
}

struct SyncMeter: View {
    let sync: Double

    var body: some View {
        HStack(spacing: 10) {
            Text("SINCRON")
                .font(Theme.body(11, weight: .black))
                .tracking(2)
                .foregroundStyle(.white.opacity(0.85))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    LinearGradient(colors: [Theme.miss, Theme.lime, Theme.pink],
                                   startPoint: .leading, endPoint: .trailing)
                        .mask(alignment: .leading) {
                            Capsule()
                                .frame(width: max(10, g.size.width * min(1, max(0, sync))))
                        }
                }
            }
            .frame(height: 12)
            .animation(.easeOut(duration: 0.25), value: sync)
            Text("\(Int((min(1, max(0, sync)) * 100).rounded()))%")
                .font(Theme.body(13, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(width: 44, alignment: .trailing)
        }
    }
}

// MARK: - Ghost race

struct GhostRaceBar: View {
    let myScore: Int
    let ghostScore: Int
    let ghostHandle: String
    let scale: Int

    var body: some View {
        VStack(spacing: 5) {
            lane(label: "TU", score: myScore, color: Theme.pink)
            lane(label: "@\(ghostHandle)", score: ghostScore, color: Theme.cyan)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.45)))
    }

    private func lane(label: String, score: Int, color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(Theme.body(12, weight: .heavy))
                .foregroundStyle(color)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 96, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12))
                    Capsule()
                        .fill(color)
                        .frame(width: max(4, g.size.width * min(1, Double(score) / Double(max(scale, 1)))))
                        .shadow(color: color.opacity(0.7), radius: 6)
                }
            }
            .frame(height: 6)
            Text(score, format: .number)
                .font(Theme.body(12, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(width: 56, alignment: .trailing)
        }
    }
}

struct GhostPassFlash: View {
    let trigger: Int

    var body: some View {
        Text("ÎL BAȚI!")
            .font(Theme.display(54))
            .foregroundStyle(Theme.cyan)
            .shadow(color: Theme.cyan.opacity(0.9), radius: 18)
            .keyframeAnimator(initialValue: 0.0, trigger: trigger) { content, v in
                content
                    .opacity(v)
                    .scaleEffect(0.6 + 0.4 * v)
            } keyframes: { _ in
                KeyframeTrack {
                    SpringKeyframe(1.0, duration: 0.2)
                    LinearKeyframe(1.0, duration: 0.8)
                    LinearKeyframe(0.0, duration: 0.3)
                }
            }
    }
}

// MARK: - Pop-ups

struct PopupLayer: View {
    let popups: [TakeViewModel.Popup]

    var body: some View {
        ZStack {
            ForEach(popups) { popup in
                JudgementPopup(popup: popup)
            }
        }
    }
}

struct JudgementPopup: View {
    let popup: TakeViewModel.Popup
    @State private var appeared = false
    @State private var faded = false

    var body: some View {
        let color = Theme.color(for: popup.judgement)
        VStack(spacing: -4) {
            Text(popup.judgement.label)
                .font(Theme.display(popup.judgement == .perfect ? 66 : 56))
                .foregroundStyle(color)
                .shadow(color: color.opacity(0.9), radius: 16)
                .shadow(color: .black.opacity(0.6), radius: 2, y: 2)
            if popup.points > 0 {
                Text("+\(popup.points)")
                    .font(Theme.display(30))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.7), radius: 3)
            }
        }
        .rotationEffect(.degrees(popup.tilt))
        .scaleEffect(appeared ? 1 : 0.3)
        .opacity(faded ? 0 : 1)
        .offset(x: popup.dx, y: popup.dy + (faded ? -50 : 0))
        .onAppear {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.5)) { appeared = true }
            withAnimation(.easeIn(duration: 0.3).delay(0.5)) { faded = true }
        }
    }
}

// MARK: - Countdown

struct CountdownView: View {
    let t: TimeInterval
    let takeStart: TimeInterval
    let takeEnd: TimeInterval

    var body: some View {
        let remaining = takeStart - t
        Group {
            if remaining > 0 {
                VStack(spacing: 0) {
                    Text("PREGĂTEȘTE-TE")
                        .font(Theme.display(30))
                        .tracking(2)
                        .foregroundStyle(Theme.cyan)
                        .shadow(color: Theme.cyan.opacity(0.8), radius: 12)
                    if remaining > 3 {
                        Text("Începem în \(Int(remaining.rounded(.up)))")
                            .font(Theme.body(22, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.top, 10)
                    } else {
                        let n = Int(remaining.rounded(.up))
                        let frac = remaining - floor(remaining)
                        Text("\(n)")
                            .font(Theme.display(200))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .shadow(color: Theme.pink, radius: 24)
                            .scaleEffect(1 + 0.45 * frac)
                            .opacity(0.35 + 0.65 * frac)
                    }
                }
            } else if t < takeStart + 0.7 {
                let k = (t - takeStart) / 0.7
                Text("CÂNTĂ!")
                    .font(Theme.display(84))
                    .foregroundStyle(Theme.pink)
                    .shadow(color: Theme.pink, radius: 24)
                    .scaleEffect(1 + 0.3 * k)
                    .opacity(1 - k)
            } else if t >= takeEnd {
                Text("FINAL!")
                    .font(Theme.display(84))
                    .foregroundStyle(Theme.lime)
                    .shadow(color: Theme.lime, radius: 24)
                    .scaleEffect(min(1, 0.6 + (t - takeEnd) * 2))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Karaoke

struct KaraokeView: View {
    let lines: [LyricLine]
    let t: TimeInterval
    let judgements: [Int: Judgement]

    var body: some View {
        let index = currentIndex
        VStack(spacing: 12) {
            if let index {
                CenteredFlowLayout(spacing: 9, lineSpacing: 4) {
                    ForEach(lines[index].words) { word in
                        KaraokeWord(word: word, t: t, judgement: judgements[word.id])
                    }
                }
                .id(lines[index].id)
                if index + 1 < lines.count {
                    Text(lines[index + 1].text)
                        .font(Theme.display(21))
                        .foregroundStyle(.white.opacity(0.42))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var currentIndex: Int? {
        guard !lines.isEmpty else { return nil }
        return lines.firstIndex { $0.end + 0.3 > t } ?? lines.count - 1
    }
}

/// One lyric word.
/// While it is sung, only the letter OUTLINES sweep in (cyan), so the fill stays free for the verdict.
/// The verdict colors the whole word at once (Theme.color(for:)): PERFECT green with a big pop, a soft glow
/// and sparkles around it, BUN yellow-green with a small pop, APROAPE yellow-orange, RATAT orange-red.
struct KaraokeWord: View {
    let word: LyricWord
    let t: TimeInterval
    let judgement: Judgement?
    /// Song time the verdict arrived, for the pop and the sparkles.
    @State private var judgedAt: TimeInterval?

    static let fontSize: CGFloat = 36
    static let outlineWidth: CGFloat = 1.8

    /// How much the word swells when its verdict lands.
    static func popAmount(_ judgement: Judgement?) -> CGFloat {
        switch judgement {
        case .perfect: return 0.32
        case .good: return 0.1
        case .almost, .miss, nil: return 0
        }
    }

    var body: some View {
        let progress = sweepProgress
        let age = judgedAt.map { max(0, t - $0) }
        let pop: CGFloat = age.map { a in a < 0.32 ? 1 + Self.popAmount(judgement) * CGFloat(sin(.pi * a / 0.32)) : 1 } ?? 1

        Text(word.text)
            .font(Theme.display(Self.fontSize))
            .foregroundStyle(fillStyle)
            .background {
                // Fake stroke: the word drawn in the outline color, nudged in eight directions,
                // revealed left to right with the sung part.
                outline(color: outlineColor)
                    .mask(alignment: .leading) {
                        GeometryReader { g in
                            Rectangle().frame(width: (g.size.width + Self.outlineWidth * 2) * progress)
                                .offset(x: -Self.outlineWidth)
                        }
                    }
                    .opacity(outlineOpacity)
            }
            .overlay {
                if judgement == .perfect, let age {
                    PerfectSparkles(seed: word.id, age: age, t: t)
                        .allowsHitTesting(false)
                }
            }
            .shadow(color: glowColor.opacity(glowOpacity(progress: progress, age: age)), radius: 7)
            // Same size while sung; only the verdict pops.
            .scaleEffect(pop, anchor: .bottom)
            .onChange(of: judgement) { old, new in
                if old == nil, new != nil { judgedAt = t }
            }
    }

    // MARK: Pieces

    private func outline(color: Color) -> some View {
        let w = Self.outlineWidth
        let offsets: [CGSize] = [
            CGSize(width: -w, height: 0), CGSize(width: w, height: 0),
            CGSize(width: 0, height: -w), CGSize(width: 0, height: w),
            CGSize(width: -w * 0.7, height: -w * 0.7), CGSize(width: w * 0.7, height: -w * 0.7),
            CGSize(width: -w * 0.7, height: w * 0.7), CGSize(width: w * 0.7, height: w * 0.7),
        ]
        return ZStack {
            ForEach(offsets.indices, id: \.self) { i in
                Text(word.text)
                    .font(Theme.display(Self.fontSize))
                    .foregroundStyle(color)
                    .offset(offsets[i])
            }
        }
    }

    private var fillStyle: AnyShapeStyle {
        switch judgement {
        case nil:
            return AnyShapeStyle(Color.white.opacity(0.92))
        case let j?: return AnyShapeStyle(Theme.color(for: j))
        }
    }

    private var outlineColor: Color {
        switch judgement {
        // A thin dark edge keeps the colored word readable.
        case nil: return Theme.cyan
        case .some: return .black
        }
    }

    private var glowColor: Color {
        switch judgement {
        case nil: return Theme.cyan
        case let j?: return Theme.color(for: j)
        }
    }

    private var outlineOpacity: Double {
        guard judgement != nil else { return 1 }
        return 0.3
    }

    private func glowOpacity(progress: CGFloat, age: TimeInterval?) -> Double {
        switch judgement {
        case nil: return progress > 0 ? 0.45 : 0
        case .perfect:
            let flash = age.map { max(0, 1 - $0 / 0.6) } ?? 0
            return 0.45 + 0.35 * flash
        case .good: return 0.35
        case .almost: return 0.2
        case .miss: return 0
        }
    }

    private var sweepProgress: CGFloat {
        if judgement != nil { return 1 }
        let span = word.end - word.start
        guard span > 0 else { return t >= word.start ? 1 : 0 }
        return CGFloat(min(1, max(0, (t - word.start) / span)))
    }
}

/// Sparkle burst on a PERFECT word, then a few slow twinkles while the line is on screen.
struct PerfectSparkles: View {
    let seed: Int
    let age: TimeInterval
    let t: TimeInterval

    var body: some View {
        Canvas { c, size in
            var rng = SeededRandom(seed: UInt64(truncatingIfNeeded: seed &* 7919 &+ 17))
            let burst = 0.75
            for i in 0..<7 {
                let fx = CGFloat(rng.next()), fy = CGFloat(rng.next())
                let p = CGPoint(x: size.width * (-0.05 + 1.1 * fx), y: size.height * (-0.1 + 1.2 * fy))
                let color: Color = i % 2 == 0 ? .white : Theme.perfectGreen
                if age < burst {
                    // Burst: stars fly a little outward from the word's center, grow, then fade.
                    let k = age / burst
                    let out = CGPoint(x: (p.x - size.width / 2) * 0.35 * k, y: (p.y - size.height / 2) * 0.5 * k)
                    var s = c
                    s.opacity = 1 - k * k
                    s.fill(Self.star(at: CGPoint(x: p.x + out.x, y: p.y + out.y), r: 3 + 6 * sin(.pi * min(1, k * 1.4))),
                           with: .color(color))
                } else if i < 3 {
                    // Twinkle: each star blinks on its own slow cycle.
                    let phase = (t * 0.8 + Double(rng.next()) * 3).truncatingRemainder(dividingBy: 1.6) / 1.6
                    guard phase < 0.5 else { continue }
                    var s = c
                    s.opacity = sin(.pi * phase / 0.5) * 0.9
                    s.fill(Self.star(at: p, r: 3.5), with: .color(color))
                }
            }
        }
        .padding(-12)
    }

    static func star(at p: CGPoint, r: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: p.x, y: p.y - r))
        path.addQuadCurve(to: CGPoint(x: p.x + r, y: p.y), control: p)
        path.addQuadCurve(to: CGPoint(x: p.x, y: p.y + r), control: p)
        path.addQuadCurve(to: CGPoint(x: p.x - r, y: p.y), control: p)
        path.addQuadCurve(to: CGPoint(x: p.x, y: p.y - r), control: p)
        return path
    }
}

/// Small deterministic generator so each word's sparkles sit in the same spots every frame.
struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }

    /// 0...1
    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state % 10_000) / 10_000
    }
}

/// Wraps words into centered rows.
struct CenteredFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = makeRows(maxWidth: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        if let w = proposal.width, w.isFinite { return CGSize(width: w, height: height) }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = makeRows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX + (bounds.width - row.width) / 2
            for i in row.indices {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                  proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func makeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            let extra = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if extra > maxWidth, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
                current.indices = [i]
                current.width = size.width
                current.height = size.height
            } else {
                current.indices.append(i)
                current.width = extra
                current.height = max(current.height, size.height)
            }
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

// MARK: - Reference badge

/// Top left in a practice run: it does not count.
struct PracticeBadge: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 14, weight: .black))
            Text("EXERSEZI · FĂRĂ SCOR")
                .font(Theme.body(14, weight: .black))
                .tracking(1.2)
        }
        .foregroundStyle(Theme.cyan)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Capsule().fill(Theme.cyan.opacity(0.14)))
        .overlay(Capsule().stroke(Theme.cyan, lineWidth: 1.5))
        .shadow(color: Theme.cyan.opacity(0.5), radius: 10)
    }
}

struct ReferenceBadge: View {
    let t: TimeInterval

    var body: some View {
        let blink = 0.35 + 0.65 * abs(cos(t * .pi))
        HStack(spacing: 8) {
            Circle()
                .fill(Color.red)
                .frame(width: 12, height: 12)
                .opacity(blink)
            Text("REC REFERINȚĂ")
                .font(Theme.body(15, weight: .black))
                .tracking(1.5)
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Capsule().fill(Color.red.opacity(0.35)))
        .overlay(Capsule().stroke(Color.red, lineWidth: 2))
    }
}
