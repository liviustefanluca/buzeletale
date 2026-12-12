#if DEBUG
import SwiftUI

/// Debug-only stage for the companion: runs a scripted fake take so the robot can be checked
/// without a TrueDepth camera (Simulator). Launch with `-companionDemo YES`.
struct CompanionDemoView: View {
    @StateObject private var brain = CompanionBrain()
    @State private var startedAt = Date()
    @State private var score = 0
    @State private var combo = 0
    @State private var sync = 0.6
    @State private var faceVisible = true
    @State private var lastStage: CompanionBrain.Stage?

    private let takeStart: TimeInterval = 4
    private let takeEnd: TimeInterval = 34

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(startedAt)
            let lips = Self.demoLips(t)
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(hex: "#3A2A4A"), Color(hex: "#120E18")],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                VStack(spacing: 10) {
                    CompeteHeader(brain: brain, companion: input(t: t), score: score, combo: combo,
                                  lips: lips, tracked: faceVisible, onExit: {}) {
                        // No camera in the Simulator: a stand-in for the live lips close-up.
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(white: 0.12))
                            .overlay(Image(systemName: "camera.fill").foregroundStyle(.white.opacity(0.4)))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(.white.opacity(0.35), lineWidth: 1.5))
                    }
                        .zIndex(1)
                    SyncMeter(sync: sync)
                    Spacer()
                    let karaoke = Self.demoKaraoke(t)
                    KaraokeView(lines: [karaoke.line], t: t, judgements: karaoke.judgements)
                        .padding(.bottom, 8)
                    controls(t: t)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                CountdownView(t: t, takeStart: takeStart, takeEnd: takeEnd)
                    .frame(maxHeight: .infinity)
            }
            .onChange(of: stage(t), initial: true) { _, s in
                brain.enter(s, at: t, sync: sync)
            }
        }
        .task { await script() }
    }

    private func controls(t: TimeInterval) -> some View {
        let now = { Date().timeIntervalSince(startedAt) }
        return VStack(spacing: 8) {
            HStack {
                Button("Perfect") { judge(.perfect, at: now()) }
                Button("Good") { judge(.good, at: now()) }
                Button("Miss") { judge(.miss, at: now()) }
            }
            HStack {
                Button("Combo +5") {
                    let old = combo
                    combo = (combo / 5 + 1) * 5
                    brain.comboChanged(from: old, to: combo, at: now())
                }
                Button("Ghost") { brain.ghostPassed(handle: "ana", at: now()) }
                Button(faceVisible ? "Hide face" : "Show face") {
                    faceVisible.toggle()
                    if !faceVisible { brain.faceLost(at: now()) }
                }
                Button("Restart") { startedAt = Date(); score = 0; combo = 0 }
            }
        }
        .buttonStyle(.bordered)
        .tint(.white)
        .padding(.bottom, 24)
    }

    /// A four-word line sung on a loop: each word is judged a beat after it ends
    /// (PERFECT, BUN, PERFECT, RATAT), so the highlight and verdict colors can be checked.
    static func demoKaraoke(_ t: TimeInterval) -> (line: LyricLine, judgements: [Int: Judgement]) {
        let period = 4.4
        let loop = Int(t / period)
        let lt = t - Double(loop) * period
        let base = Double(loop) * period
        let texts = ["Valuri", "mari", "ne", "poartă"]
        let verdicts: [Judgement] = [.perfect, .good, .perfect, .miss]
        var words: [LyricWord] = []
        var judged: [Int: Judgement] = [:]
        for (i, text) in texts.enumerated() {
            let start = 0.3 + Double(i) * 0.75
            let w = LyricWord(id: loop * 10 + i, text: text, start: base + start, end: base + start + 0.65)
            words.append(w)
            if lt >= start + 0.65 + 0.2 { judged[w.id] = verdicts[i] }
        }
        return (LyricLine(id: loop, words: words), judged)
    }

    /// Cycles through rest, "a", smile, "u", "o", pressed lips and the tongue out, left, right, up and down, easing between them.
    static func demoLips(_ t: TimeInterval) -> LipShape {
        let shapes: [LipShape] = [
            .rest,
            LipShape(open: 0.8, smile: 0, pucker: 0, funnel: 0, thin: 0),
            LipShape(open: 0.25, smile: 0.9, pucker: 0, funnel: 0, thin: 0),
            LipShape(open: 0.1, smile: 0, pucker: 0.9, funnel: 0.3, thin: 0),
            LipShape(open: 0.5, smile: 0, pucker: 0.3, funnel: 0.9, thin: 0),
            LipShape(open: 0, smile: 0.2, pucker: 0, funnel: 0, thin: 0.9),
            LipShape(open: 0.35, smile: 0.1, pucker: 0, funnel: 0, thin: 0, tongue: 1),
            LipShape(open: 0.35, smile: 0.1, pucker: 0, funnel: 0, thin: 0, tongue: 1, tongueX: -1, tongueY: -0.2),
            LipShape(open: 0.35, smile: 0.1, pucker: 0, funnel: 0, thin: 0, tongue: 1, tongueX: 1, tongueY: -0.2),
            LipShape(open: 0.4, smile: 0, pucker: 0, funnel: 0, thin: 0, tongue: 1, tongueX: 0, tongueY: -1),
            LipShape(open: 0.4, smile: 0, pucker: 0, funnel: 0, thin: 0, tongue: 1, tongueX: 0, tongueY: 1),
        ]
        let step = 1.3
        let i = Int(t / step) % shapes.count
        let k = min(1, (t.truncatingRemainder(dividingBy: step)) / 0.35)
        let from = shapes[(i + shapes.count - 1) % shapes.count]
        return from.blended(toward: shapes[i], by: k)
    }

    private func input(t: TimeInterval) -> CompanionPose.Input {
        CompanionPose.Input(t: t, takeStart: takeStart, takeEnd: takeEnd,
                            reaction: brain.reaction, mood: brain.mood, finalGood: brain.finalGood,
                            faceVisible: faceVisible,
                            vocal: max(0, 0.55 + 0.45 * sin(t * 7.3) * sin(t * 1.9)))
    }

    private func stage(_ t: TimeInterval) -> CompanionBrain.Stage {
        t < takeStart ? .countdown : (t < takeEnd ? .live : .final)
    }

    private func judge(_ j: Judgement, at t: TimeInterval) {
        let old = combo
        switch j {
        case .perfect: score += 300 + 20 * combo; combo += 1; sync = min(1, sync + 0.08)
        case .good: score += 150 + 10 * combo; combo += 1; sync = min(1, sync + 0.03)
        case .miss: combo = 0; sync = max(0, sync - 0.15)
        }
        brain.wordJudged(j, sync: sync, at: t)
        brain.comboChanged(from: old, to: combo, at: t)
    }

    /// Fake take: a run to x10, a miss, a ghost pass, a lost face, then the finale.
    private func script() async {
        let plan: [(TimeInterval, () -> Void)] = {
            var steps: [(TimeInterval, () -> Void)] = []
            var at = takeStart + 0.8
            for i in 0..<11 {
                let j: Judgement = i % 3 == 2 ? .good : .perfect
                steps.append((at, { judge(j, at: Date().timeIntervalSince(startedAt)) }))
                at += 0.7
            }
            steps.append((at + 0.5, { judge(.miss, at: Date().timeIntervalSince(startedAt)) }))
            steps.append((at + 3, { brain.ghostPassed(handle: "ana", at: Date().timeIntervalSince(startedAt)) }))
            steps.append((at + 6, {
                faceVisible = false
                brain.faceLost(at: Date().timeIntervalSince(startedAt))
            }))
            steps.append((at + 9, { faceVisible = true }))
            return steps
        }()
        for (when, action) in plan {
            let wait = when - Date().timeIntervalSince(startedAt)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if Task.isCancelled { return }
            action()
        }
    }
}
#endif
