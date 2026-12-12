import SwiftUI

/// Decides how the robot companion reacts to the take.
/// Every time here is SONG time, so a reaction is a pure function of (event, start time):
/// the same event list can later drive the exported video.
@MainActor
final class CompanionBrain: ObservableObject {
    enum Kind: Equatable {
        case perfect
        case good
        case miss
        case comboMilestone(Int)
        case comboBreak
        case ghostPass
        case go

        var duration: TimeInterval {
            switch self {
            case .perfect: return 0.9
            case .good: return 0.6
            case .miss: return 1.3
            case .comboMilestone: return 1.8
            case .comboBreak: return 1.5
            case .ghostPass: return 1.8
            case .go: return 1.0
            }
        }

        /// A new reaction only cuts a running one of the same or lower priority.
        var priority: Int {
            switch self {
            case .good: return 0
            case .perfect, .miss: return 1
            case .comboBreak: return 2
            case .comboMilestone, .ghostPass, .go: return 3
            }
        }
    }

    struct Reaction: Equatable {
        let kind: Kind
        let start: TimeInterval

        func age(at t: TimeInterval) -> TimeInterval { t - start }
        func isActive(at t: TimeInterval) -> Bool { t >= start && t - start < kind.duration }
    }

    struct Bubble: Equatable, Identifiable {
        let id = UUID()
        let text: String
    }

    enum Stage: Equatable {
        case countdown, live, final
    }

    static let bubbleSeconds: TimeInterval = 1.7
    static let bubbleCooldown: TimeInterval = 2.2

    @Published private(set) var reaction: Reaction?
    @Published private(set) var bubble: Bubble?
    /// 0...1, smoothed from the live sync so one hit or miss does not swing it.
    @Published private(set) var mood: Double = 0.6
    @Published private(set) var finalGood = true

    private var lastBubbleAt: TimeInterval = -.infinity
    private var lastLines: [String: String] = [:]
    private var bubbleTask: Task<Void, Never>?

    // MARK: Inputs

    func wordJudged(_ judgement: Judgement, sync: Double, at t: TimeInterval) {
        mood += (min(1, max(0, sync)) - mood) * 0.3
        switch judgement {
        case .perfect:
            react(.perfect, at: t)
            say(Lines.perfect, key: "perfect", at: t, chance: 0.45)
        case .good:
            react(.good, at: t)
            say(Lines.good, key: "good", at: t, chance: 0.25)
        case .almost:
            // Close enough: a small nod, no speech bubble.
            react(.good, at: t)
        case .miss:
            react(.miss, at: t)
            say(Lines.miss, key: "miss", at: t, chance: 0.6)
        }
    }

    func comboChanged(from old: Int, to new: Int, at t: TimeInterval) {
        if new > old, Self.isMilestone(new) {
            let level = new >= 20 ? 3 : (new >= 10 ? 2 : 1)
            react(.comboMilestone(level), at: t)
            say([Lines.combo(new)], key: "combo", at: t, force: true)
        } else if new < old, old >= 3 {
            react(.comboBreak, at: t)
            say(Lines.comboBreak, key: "break", at: t, force: true)
        }
    }

    func ghostPassed(handle: String?, at t: TimeInterval) {
        react(.ghostPass, at: t)
        say(Lines.ghostPass(handle), key: "ghost", at: t, force: true)
    }

    func faceLost(at t: TimeInterval) {
        say(Lines.faceLost, key: "lost", at: t, force: true)
    }

    func enter(_ stage: Stage, at t: TimeInterval, sync: Double) {
        switch stage {
        case .countdown:
            say(Lines.countdown, key: "countdown", at: t, force: true)
        case .live:
            react(.go, at: t)
            say(Lines.go, key: "go", at: t, force: true)
        case .final:
            finalGood = sync >= 0.5
            say(finalGood ? Lines.finalGood : Lines.finalBad, key: "final", at: t, force: true)
        }
    }

    // MARK: Internals

    static func isMilestone(_ combo: Int) -> Bool {
        combo == 5 || combo == 10 || combo == 15 || (combo >= 20 && combo % 10 == 0)
    }

    private func react(_ kind: Kind, at t: TimeInterval) {
        if let current = reaction, current.isActive(at: t), current.kind.priority > kind.priority { return }
        reaction = Reaction(kind: kind, start: t)
    }

    private func say(_ pool: [String], key: String, at t: TimeInterval,
                     chance: Double = 1, force: Bool = false) {
        guard !pool.isEmpty else { return }
        if !force {
            guard t - lastBubbleAt >= Self.bubbleCooldown, Double.random(in: 0..<1) < chance else { return }
        }
        // Never the same line twice in a row for one event.
        let options = pool.count > 1 ? pool.filter { $0 != lastLines[key] } : pool
        let text = options.randomElement() ?? pool[0]
        lastLines[key] = text
        lastBubbleAt = t

        let next = Bubble(text: text)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { bubble = next }
        bubbleTask?.cancel()
        bubbleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.bubbleSeconds))
            guard !Task.isCancelled, let self, self.bubble?.id == next.id else { return }
            withAnimation(.easeIn(duration: 0.2)) { self.bubble = nil }
        }
    }

    /// Romanian cheer lines.
    enum Lines {
        static let perfect = ["Wow, ce buze!", "Perfect!", "Ești pe foc!", "Superb!", "Așaaa!"]
        static let good = ["Bine!", "Frumos!", "Ține-o tot așa!"]
        static let miss = ["Hai, revino!", "Nu-i nimic!", "Următorul e al tău!"]
        static let comboBreak = ["Ups! Hai că poți!", "Lasă, recuperăm!"]
        static let faceLost = ["Unde ai dispărut?", "Nu te mai văd!"]
        static let countdown = ["Încălzește buzele!", "Gata de show?"]
        static let go = ["Cântă cu mine!", "Hai!"]
        static let finalGood = ["Ești vedeta mea!", "Ce show!"]
        static let finalBad = ["Data viitoare e a ta!", "Mai încercăm o dată?"]

        static func combo(_ n: Int) -> String {
            switch n {
            case 5: return "x5! Super!"
            case 10: return "x10! Nu te opri!"
            case 15: return "x15! Incredibil!"
            default: return "x\(n)! Legendă!"
            }
        }

        static func ghostPass(_ handle: String?) -> [String] {
            if let handle, !handle.isEmpty { return ["L-ai depășit pe @\(handle)!"] }
            return ["Ai trecut în față!"]
        }
    }
}
