import SwiftUI

/// Mouth pose shared by both lip shapes.
/// `pucker`: 0 = relaxed, 1 = full kiss (corners pulled in, lips pushed out). Small negatives widen.
/// `open`: 0 = closed, 1 = wide gap between the lips.
struct LipsPose: Equatable {
    var pucker: Double = 0
    var open: Double = 0

    static let rest = LipsPose()

    fileprivate var cornerInset: Double { 0.21 * pucker }
    fileprivate var gap: Double { 0.11 * max(0, open) }
}

private extension CGRect {
    func p(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: minX + width * x, y: minY + height * y)
    }
}

/// Upper lip with a cupid's bow, in a unit-square layout scaled to the rect.
struct UpperLipShape: Shape {
    var pose: LipsPose

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(pose.pucker, pose.open) }
        set { pose = LipsPose(pucker: newValue.first, open: newValue.second) }
    }

    func path(in r: CGRect) -> Path {
        let k = pose.pucker
        let cl = pose.cornerInset, cr = 1 - pose.cornerInset, cy = 0.5
        let top = 0.07 - 0.05 * k
        let dip = 0.21 - 0.07 * k
        let peakL = 0.35 + 0.05 * k, peakR = 1 - peakL
        let inner = cy - pose.gap + 0.012

        var p = Path()
        p.move(to: r.p(cl, cy))
        p.addCurve(to: r.p(peakL, top), control1: r.p(cl + 0.12, cy - 0.13 - 0.18 * k), control2: r.p(peakL - 0.12, top))
        p.addCurve(to: r.p(0.5, dip), control1: r.p(peakL + 0.07, top), control2: r.p(0.47, dip))
        p.addCurve(to: r.p(peakR, top), control1: r.p(0.53, dip), control2: r.p(peakR - 0.07, top))
        p.addCurve(to: r.p(cr, cy), control1: r.p(peakR + 0.12, top), control2: r.p(cr - 0.12, cy - 0.13 - 0.18 * k))
        // Inner edge back to the left corner.
        p.addCurve(to: r.p(0.5, inner), control1: r.p(cr - 0.1, cy + 0.01), control2: r.p(0.64, inner))
        p.addCurve(to: r.p(cl, cy), control1: r.p(0.36, inner), control2: r.p(cl + 0.1, cy + 0.01))
        p.closeSubpath()
        return p
    }
}

/// Fuller lower lip.
struct LowerLipShape: Shape {
    var pose: LipsPose

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(pose.pucker, pose.open) }
        set { pose = LipsPose(pucker: newValue.first, open: newValue.second) }
    }

    func path(in r: CGRect) -> Path {
        let k = pose.pucker
        let cl = pose.cornerInset, cr = 1 - pose.cornerInset, cy = 0.5
        let bottom = 0.95 + 0.04 * k
        let inner = cy + pose.gap + 0.012
        let belly = cy + 0.33 + 0.12 * k

        var p = Path()
        p.move(to: r.p(cl, cy))
        p.addCurve(to: r.p(0.5, inner), control1: r.p(cl + 0.1, cy + 0.01), control2: r.p(0.36, inner))
        p.addCurve(to: r.p(cr, cy), control1: r.p(0.64, inner), control2: r.p(cr - 0.1, cy + 0.01))
        p.addCurve(to: r.p(0.5, bottom), control1: r.p(cr - 0.03, belly), control2: r.p(0.73, bottom))
        p.addCurve(to: r.p(cl, cy), control1: r.p(0.27, bottom), control2: r.p(cl + 0.03, belly))
        p.closeSubpath()
        return p
    }
}

/// Both lips as one shape (for masks, prints and strokes).
struct LipsShape: Shape {
    var pose: LipsPose = .rest

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(pose.pucker, pose.open) }
        set { pose = LipsPose(pucker: newValue.first, open: newValue.second) }
    }

    func path(in r: CGRect) -> Path {
        var p = UpperLipShape(pose: pose).path(in: r)
        p.addPath(LowerLipShape(pose: pose).path(in: r))
        return p
    }
}

/// The brand mark: glossy neon lips. Size it with `.frame`; aspect ratio is about 1.7 : 1.
struct LipsLogo: View {
    var pose: LipsPose = .rest
    var color: Color = Theme.pink
    var glow: Double = 1

    private var deep: Color { Color(hex: "#9E0038") }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                // Mouth interior, visible when the lips part.
                Ellipse()
                    .fill(Color(hex: "#2A0010"))
                    .frame(width: w * (0.5 - 0.25 * pose.pucker), height: h * 0.22 * max(0, pose.open))
                    .position(x: w / 2, y: h * 0.51)

                UpperLipShape(pose: pose)
                    .fill(LinearGradient(colors: [color, deep], startPoint: .top, endPoint: .bottom))
                LowerLipShape(pose: pose)
                    .fill(LinearGradient(colors: [color.mix(with: .white, by: 0.12), color, deep],
                                         startPoint: .top, endPoint: .bottom))

                // Gloss highlights.
                Ellipse()
                    .fill(.white.opacity(0.55))
                    .frame(width: w * 0.2, height: h * 0.07)
                    .blur(radius: h * 0.025)
                    .position(x: w * 0.42, y: h * (0.7 + 0.03 * pose.pucker))
                Ellipse()
                    .fill(.white.opacity(0.35))
                    .frame(width: w * 0.1, height: h * 0.05)
                    .blur(radius: h * 0.02)
                    .position(x: w * 0.36, y: h * (0.2 - 0.03 * pose.pucker))

                // Rim light.
                LipsShape(pose: pose)
                    .stroke(.white.opacity(0.25), lineWidth: max(1, h * 0.012))
            }
            .compositingGroup()
            .shadow(color: color.opacity(0.9 * glow), radius: h * 0.12 * glow)
            .shadow(color: color.opacity(0.5 * glow), radius: h * 0.35 * glow)
        }
        .aspectRatio(1.7, contentMode: .fit)
    }
}

/// Tiny deterministic PRNG so particle layouts are identical every run.
struct BrandRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }

    /// Uniform in 0..<1.
    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state >> 11) / Double(1 << 53)
    }

    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
}
