import CoreGraphics
import Foundation

/// Everything the robot drawing needs for one frame.
/// Built by a pure function of song time, so live view and a future video export draw the same robot.
struct CompanionPose: Equatable {
    enum Eyes: Equatable { case hearts, smile, sad, shocked, searching, closed }
    enum Mouth: Equatable { case sing, smile, grin, frown, oh }
    enum Particles: Equatable { case none, hearts, tear, sweat, sparkles, confetti, question }

    // Body transform, in design points (robot is 80 x 92).
    var x: CGFloat = 0
    var y: CGFloat = 0
    var rotation: Double = 0       // degrees, around the feet
    var spin: Double = 0           // degrees, around the head
    var scaleX: CGFloat = 1
    var scaleY: CGFloat = 1

    var eyes: Eyes = .hearts
    var eyeScale: CGFloat = 1
    var eyeShift: CGFloat = 0
    var mouth: Mouth = .sing
    var mouthOpen: CGFloat = 0     // 0...1
    var blush: Double = 0
    var chestGlow: Double = 0.4

    var leftArm: Double = 15       // degrees away from hanging down; 135 = raised
    var rightArm: Double = 15
    var micSway: Double = 0

    var particles: Particles = .none
    var particleAge: Double = 0
}

extension CompanionPose {
    struct Input {
        var t: TimeInterval
        var takeStart: TimeInterval
        var takeEnd: TimeInterval
        var reaction: CompanionBrain.Reaction?
        var mood: Double
        var finalGood: Bool
        var faceVisible: Bool
        /// Loudness of the original vocal now, 0...1: the robot sings the reference.
        var vocal: Double
    }

    static func make(_ i: Input) -> CompanionPose {
        var p = CompanionPose()
        let t = i.t
        let tau = 2 * Double.pi

        // Baseline: bob, sway, sing the reference.
        let bob = sin(t * tau * 0.9)
        p.y = CGFloat(-2 - 2 * bob)
        p.rotation = 3 * sin(t * tau * 0.45)
        p.leftArm = 15 + 6 * sin(t * tau * 0.9)
        p.rightArm = 15 + 6 * sin(t * tau * 0.9 + .pi)
        p.micSway = 9 * sin(t * tau * 1.0)
        p.mouth = .sing
        p.mouthOpen = CGFloat(min(1, max(0, i.vocal)))
        p.chestGlow = 0.35 + 0.65 * i.vocal
        p.eyeScale = i.mood < 0.35 ? 0.8 : CGFloat(1 + 0.05 * bob)
        p.blush = i.mood > 0.75 ? 0.6 : 0.25
        if isBlinking(t) { p.eyes = .closed }

        if t < i.takeStart {
            countdown(&p, remaining: i.takeStart - t, t: t)
        } else if t >= i.takeEnd {
            finale(&p, good: i.finalGood, t: t, since: t - i.takeEnd)
        }

        if let r = i.reaction, r.isActive(at: t) {
            apply(r.kind, age: r.age(at: t), to: &p)
        }

        // Losing the face wins over everything while the take runs.
        if !i.faceVisible, t >= i.takeStart, t < i.takeEnd {
            p = searching(base: p, t: t)
        }
        return p
    }

    // MARK: Stages

    private static func countdown(_ p: inout CompanionPose, remaining: TimeInterval, t: TimeInterval) {
        p.mouth = .smile
        p.mouthOpen = 0
        p.eyes = isBlinking(t) ? .closed : .hearts
        p.micSway = 14 * sin(t * 2 * .pi * 2)
        guard remaining <= 3 else { return }
        // One hop per counted second, arms taking turns.
        let k = 1 - (remaining - floor(remaining))
        let hop = hopCurve(age: k * 0.9, height: 10)
        p.y = hop.y
        p.scaleX = hop.sx
        p.scaleY = hop.sy
        let left = Int(remaining.rounded(.up)) % 2 == 0
        p.leftArm = left ? 140 : 20
        p.rightArm = left ? 20 : 140
        p.mouth = .grin
        p.eyes = .hearts
        p.eyeScale = 1.15
    }

    private static func finale(_ p: inout CompanionPose, good: Bool, t: TimeInterval, since: TimeInterval) {
        p.mouthOpen = 0
        if good {
            p.y = CGFloat(-8 * abs(sin(t * 2 * .pi * 1.1)))
            p.rotation = 8 * sin(t * 2 * .pi * 0.55)
            p.leftArm = 140 + 15 * sin(t * 2 * .pi * 2.2)
            p.rightArm = 140 + 15 * sin(t * 2 * .pi * 2.2 + .pi)
            p.eyes = .hearts
            p.eyeScale = CGFloat(1.2 + 0.12 * abs(sin(t * 2 * .pi * 2)))
            p.mouth = .grin
            p.blush = 1
            p.particles = .confetti
            p.particleAge = since
            p.spin = since < 0.9 ? 360 * easeOut(since / 0.9) : 0
        } else {
            p.y = 0
            p.rotation = 6 * sin(t * 2 * .pi * 0.4)
            p.leftArm = 45
            p.rightArm = 45
            p.eyes = isBlinking(t) ? .closed : .smile
            p.mouth = .smile
            p.blush = 0.7
            p.particles = .hearts
            p.particleAge = since
        }
    }

    private static func searching(base: CompanionPose, t: TimeInterval) -> CompanionPose {
        var p = base
        p.x = 0
        p.y = 0
        p.spin = 0
        p.scaleX = 1
        p.scaleY = 1
        p.rotation = 12 * sin(t * 2 * .pi * 0.6)
        p.eyes = .searching
        p.eyeShift = CGFloat(5 * sin(t * 2 * .pi * 0.8))
        p.mouth = .oh
        p.mouthOpen = 0.3
        p.leftArm = 100
        p.rightArm = 20
        p.blush = 0
        p.particles = .question
        p.particleAge = t
        return p
    }

    // MARK: Reactions

    private static func apply(_ kind: CompanionBrain.Kind, age a: TimeInterval, to p: inout CompanionPose) {
        let tau = 2 * Double.pi
        p.particleAge = a
        switch kind {
        case .perfect, .go:
            let hop = hopCurve(age: a, height: kind == .go ? 18 : 15)
            p.y = hop.y
            p.scaleX = hop.sx
            p.scaleY = hop.sy
            p.rotation = 0
            p.eyes = .hearts
            p.eyeScale = CGFloat(1.3 + 0.12 * sin(a * tau * 5))
            p.mouth = .grin
            p.leftArm = 140
            p.rightArm = 140
            p.blush = 1
            p.particles = kind == .go ? .sparkles : .hearts

        case .good:
            p.rotation = 9 * sin(a * tau * 3.3) * (1 - a / kind.duration)
            p.eyes = .smile
            p.mouth = .smile
            p.blush = 0.6
            p.rightArm = 70

        case .miss:
            let e = easeOut(min(1, a / 0.25))
            p.y = CGFloat(4 * e)
            p.rotation = -9 * e
            p.eyes = .sad
            p.eyeScale = 0.75
            p.mouth = .frown
            p.leftArm = 6
            p.rightArm = 6
            p.blush = 0
            p.particles = .tear

        case .comboMilestone(let level):
            let beat = a * tau * 2.4
            p.rotation = 14 * sin(beat)
            p.x = CGFloat(4 * sin(beat))
            p.y = CGFloat(-6 * abs(sin(beat)))
            p.leftArm = 120 + 30 * sin(beat)
            p.rightArm = 120 - 30 * sin(beat)
            p.eyes = .hearts
            p.eyeScale = 1.2
            p.mouth = .grin
            p.blush = 1
            p.particles = .sparkles
            if level >= 3 { p.spin = 360 * easeOut(min(1, a / 0.7)) }

        case .comboBreak:
            if a < 0.5 {
                p.x = CGFloat(4 * sin(a * tau * 14) * (1 - a / 0.5))
                p.eyes = .shocked
                p.mouth = .oh
                p.mouthOpen = 0.6
                p.leftArm = 60
                p.rightArm = 60
                p.particles = .sweat
            } else {
                // Shake it off: fist pump.
                p.y = CGFloat(-3 * abs(sin(a * tau * 2)))
                p.rightArm = 150 + 12 * sin(a * tau * 4)
                p.leftArm = 25
                p.eyes = .smile
                p.mouth = .grin
                p.blush = 0.6
            }

        case .ghostPass:
            let hop = hopCurve(age: a, height: 14)
            p.y = hop.y
            p.spin = 360 * easeOut(min(1, a / 0.8))
            p.leftArm = 145
            p.rightArm = 145
            p.eyes = .hearts
            p.eyeScale = 1.3
            p.mouth = .grin
            p.blush = 1
            p.particles = .sparkles
        }
    }

    // MARK: Curves

    /// Squash, leap, squash on landing, settle.
    static func hopCurve(age a: TimeInterval, height h: Double) -> (y: CGFloat, sx: CGFloat, sy: CGFloat) {
        if a < 0 { return (0, 1, 1) }
        if a < 0.12 {
            let k = a / 0.12
            return (0, CGFloat(1 + 0.1 * k), CGFloat(1 - 0.14 * k))
        }
        if a < 0.5 {
            let k = (a - 0.12) / 0.38
            let stretch = 0.08 * cos(.pi * k)
            return (CGFloat(-h * sin(.pi * k)), CGFloat(1 - stretch * 0.6), CGFloat(1 + stretch))
        }
        if a < 0.66 {
            let k = sin(.pi * (a - 0.5) / 0.16)
            return (0, CGFloat(1 + 0.09 * k), CGFloat(1 - 0.11 * k))
        }
        return (0, 1, 1)
    }

    static func easeOut(_ x: Double) -> Double {
        let c = min(1, max(0, x))
        return 1 - pow(1 - c, 3)
    }

    /// Short blink roughly every 3.4 s, a little irregular.
    static func isBlinking(_ t: TimeInterval) -> Bool {
        let cycle = 3.4
        let phase = (t + 0.8 * sin(t * 0.37)).truncatingRemainder(dividingBy: cycle)
        let p = phase < 0 ? phase + cycle : phase
        return p < 0.12
    }
}
