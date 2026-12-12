import SwiftUI

/// Shape of the player's lips, from ARKit blend shapes. All values 0...1.
struct LipShape: Equatable {
    /// Jaw/lip opening.
    var open: Double
    /// Corners pulled up and out.
    var smile: Double
    /// Lips pushed forward and narrowed ("u").
    var pucker: Double
    /// Lips rounded around an open mouth ("o").
    var funnel: Double
    /// Lips pressed or rolled in, so they look thin.
    var thin: Double
    /// Tongue sticking out past the lips.
    var tongue: Double

    static let rest = LipShape(open: 0, smile: 0, pucker: 0, funnel: 0, thin: 0)

    init(open: Double, smile: Double, pucker: Double, funnel: Double, thin: Double, tongue: Double = 0) {
        self.open = open
        self.smile = smile
        self.pucker = pucker
        self.funnel = funnel
        self.thin = thin
        self.tongue = tongue
    }

    init(_ s: FaceSample) {
        func c(_ v: Float) -> Double { Double(min(1, max(0, v))) }
        self.init(open: c(s.opening),
                  smile: c(s.mouthSmile),
                  pucker: c(s.mouthPucker),
                  funnel: c(s.mouthFunnel),
                  thin: c(max(s.mouthPress, s.mouthRoll)),
                  tongue: c(s.tongueOut ?? 0))
    }

    func blended(toward target: LipShape, by k: Double) -> LipShape {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * k }
        return LipShape(open: mix(open, target.open),
                        smile: mix(smile, target.smile),
                        pucker: mix(pucker, target.pucker),
                        funnel: mix(funnel, target.funnel),
                        thin: mix(thin, target.thin),
                        tongue: mix(tongue, target.tongue))
    }
}

/// Virtual lips that copy the player's real lips: opening, width, smile, rounding, thickness.
/// Sits under the camera close-up so it reads as live tracking.
struct LipsMeter: View {
    let shape: LipShape
    let tracked: Bool

    static let size = CGSize(width: 76, height: 58)

    var body: some View {
        Canvas { c, size in
            let g = LipsGeometry(shape: shape, center: CGPoint(x: size.width / 2, y: size.height * 0.45))
            let upperColor = tracked ? Theme.pink : Color(white: 0.45)
            let lowerColor = tracked ? Color(hex: "#E01F5C") : Color(white: 0.35)

            c.fill(g.inner, with: .color(Color(hex: "#2A0A14")))
            if shape.open > 0.2 {
                // Teeth peek out under the upper lip once the mouth is open.
                var teeth = c
                teeth.clip(to: g.inner)
                let h = 2 + 4 * shape.open
                teeth.fill(Path(roundedRect: CGRect(x: g.center.x - g.halfWidth * 0.55, y: g.innerTop - 1,
                                                    width: g.halfWidth * 1.1, height: h),
                                cornerRadius: 1.5),
                           with: .color(.white.opacity(0.92)))
                // Tongue at the bottom of a wide-open mouth.
                teeth.fill(Path(ellipseIn: CGRect(x: g.center.x - g.halfWidth * 0.45, y: g.innerBottom - 5,
                                                  width: g.halfWidth * 0.9, height: 9)),
                           with: .color(Color(hex: "#B23A5A").opacity(min(1, shape.open * 1.4))))
            }
            c.fill(g.upper, with: .color(upperColor))
            c.fill(g.lower, with: .color(lowerColor))

            // Gloss.
            c.fill(Path(ellipseIn: CGRect(x: g.center.x + 3, y: g.innerBottom + g.lowerThickness * 0.35,
                                          width: g.halfWidth * 0.4, height: 3.5)),
                   with: .color(.white.opacity(0.35)))
            c.fill(Path(ellipseIn: CGRect(x: g.center.x - g.halfWidth * 0.55, y: g.innerTop - g.upperThickness * 0.7,
                                          width: g.halfWidth * 0.25, height: 2.5)),
                   with: .color(.white.opacity(0.3)))

            if let tongue = g.tongue {
                let tongueColor = tracked ? Color(hex: "#F2608A") : Color(white: 0.55)
                c.fill(tongue, with: .color(tongueColor))
                // Groove down the middle and a little shine.
                var groove = Path()
                groove.move(to: CGPoint(x: g.center.x, y: g.tongueTop + 3))
                groove.addLine(to: CGPoint(x: g.center.x, y: g.tongueTip - g.tongueLength * 0.35))
                c.stroke(groove, with: .color(.black.opacity(0.22)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                c.fill(Path(ellipseIn: CGRect(x: g.center.x + 2.5, y: g.tongueTip - g.tongueLength * 0.45,
                                              width: 4, height: 2.5)),
                       with: .color(.white.opacity(0.35)))
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .shadow(color: Theme.pink.opacity(tracked ? 0.35 + 0.4 * shape.open : 0), radius: 10)
        .animation(.easeOut(duration: 0.2), value: tracked)
        .accessibilityElement()
        .accessibilityLabel("Buzele tale, urmărite live")
    }
}

/// Builds the three lip paths from a LipShape.
struct LipsGeometry {
    let center: CGPoint
    let halfWidth: CGFloat
    let innerTop: CGFloat
    let innerBottom: CGFloat
    let upperThickness: CGFloat
    let lowerThickness: CGFloat
    let upper: Path
    let lower: Path
    let inner: Path
    /// Present only when the tongue is out; drawn over the lower lip.
    let tongue: Path?
    let tongueTop: CGFloat
    let tongueTip: CGFloat
    let tongueLength: CGFloat

    init(shape s: LipShape, center: CGPoint) {
        self.center = center
        let open = CGFloat(s.open)
        let smile = CGFloat(s.smile)
        let pucker = CGFloat(s.pucker)
        let funnel = CGFloat(s.funnel)
        let thin = CGFloat(s.thin)
        let round = max(pucker, funnel)

        // Width: a smile stretches, a pucker or funnel pulls the corners in.
        let w = 31 * (1 + 0.16 * smile - 0.38 * pucker - 0.22 * funnel)
        halfWidth = w
        // Smiling lifts the corners.
        let cornerY = center.y - 5 * smile + 1.5 * thin
        let left = CGPoint(x: center.x - w, y: cornerY)
        let right = CGPoint(x: center.x + w, y: cornerY)

        // Opening: the jaw drops the lower lip more than the upper one rises; a funnel adds a little "o".
        // A tongue out needs the lips parted around it.
        let tongueOut = CGFloat(s.tongue)
        let gap = max(16 * open + 5 * funnel * max(open, 0.25), 7 * tongueOut)
        innerTop = center.y - gap * 0.35
        innerBottom = center.y + gap * 0.65

        // Thickness: pressed/rolled lips thin out, puckered lips bulge.
        let bulge = 1 + 0.45 * pucker
        upperThickness = 8.5 * (1 - 0.65 * thin) * bulge
        lowerThickness = 10.5 * (1 - 0.65 * thin) * bulge

        // Rounder shapes put the curve's control points near the corners (an "O"); flat ones near the middle.
        let reach = w * (0.62 - 0.5 * round)

        // A symmetric cubic from a to b peaks at (2a + 6c) / 8, so c = (8 * peak - 2a) / 6.
        func control(_ peak: CGFloat) -> CGFloat { (8 * peak - 2 * cornerY) / 6 }

        var inner = Path()
        inner.move(to: left)
        inner.addCurve(to: right,
                       control1: CGPoint(x: left.x + reach, y: control(innerTop)),
                       control2: CGPoint(x: right.x - reach, y: control(innerTop)))
        inner.addCurve(to: left,
                       control1: CGPoint(x: right.x - reach, y: control(innerBottom)),
                       control2: CGPoint(x: left.x + reach, y: control(innerBottom)))
        inner.closeSubpath()
        self.inner = inner

        // Upper lip: corner, up into the Cupid's bow, down to the other corner, back along the opening.
        let top = innerTop - upperThickness
        let bowHalf = w * 0.3
        let bowDip = 3.5 * (1 - 0.5 * round)
        var upper = Path()
        upper.move(to: left)
        upper.addCurve(to: CGPoint(x: center.x - bowHalf, y: top),
                       control1: CGPoint(x: left.x + w * 0.25, y: cornerY - upperThickness * 0.3 - round * 4),
                       control2: CGPoint(x: center.x - bowHalf - w * 0.22, y: top))
        upper.addQuadCurve(to: CGPoint(x: center.x, y: top + bowDip),
                           control: CGPoint(x: center.x - bowHalf * 0.4, y: top - 1))
        upper.addQuadCurve(to: CGPoint(x: center.x + bowHalf, y: top),
                           control: CGPoint(x: center.x + bowHalf * 0.4, y: top - 1))
        upper.addCurve(to: right,
                       control1: CGPoint(x: center.x + bowHalf + w * 0.22, y: top),
                       control2: CGPoint(x: right.x - w * 0.25, y: cornerY - upperThickness * 0.3 - round * 4))
        upper.addCurve(to: left,
                       control1: CGPoint(x: right.x - reach, y: control(innerTop)),
                       control2: CGPoint(x: left.x + reach, y: control(innerTop)))
        upper.closeSubpath()
        self.upper = upper

        // Lower lip: along the opening, then the full curve underneath.
        let bottom = innerBottom + lowerThickness
        let underReach = w * (0.2 - 0.12 * round)
        var lower = Path()
        lower.move(to: left)
        lower.addCurve(to: right,
                       control1: CGPoint(x: left.x + reach, y: control(innerBottom)),
                       control2: CGPoint(x: right.x - reach, y: control(innerBottom)))
        lower.addCurve(to: left,
                       control1: CGPoint(x: right.x - underReach, y: control(bottom)),
                       control2: CGPoint(x: left.x + underReach, y: control(bottom)))
        lower.closeSubpath()
        self.lower = lower

        // Tongue: a rounded "U" from inside the mouth, over the lower lip, longer the further it is out.
        tongueTop = innerTop + (innerBottom - innerTop) * 0.25
        tongueLength = (innerBottom - tongueTop) + lowerThickness * 0.5 + 15 * tongueOut
        tongueTip = tongueTop + tongueLength
        if tongueOut > 0.08 {
            let half = min(w * 0.55, 10 + 4 * tongueOut)
            var t = Path()
            t.move(to: CGPoint(x: center.x - half, y: tongueTop))
            t.addLine(to: CGPoint(x: center.x - half, y: tongueTip - half))
            t.addCurve(to: CGPoint(x: center.x + half, y: tongueTip - half),
                       control1: CGPoint(x: center.x - half, y: tongueTip + half * 0.33),
                       control2: CGPoint(x: center.x + half, y: tongueTip + half * 0.33))
            t.addLine(to: CGPoint(x: center.x + half, y: tongueTop))
            t.closeSubpath()
            tongue = t
        } else {
            tongue = nil
        }
    }
}
