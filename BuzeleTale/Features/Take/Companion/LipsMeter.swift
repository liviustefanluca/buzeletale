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
    /// Where the tongue points on screen: +x right, +y down, -1...1. (0, 0) is straight out.
    var tongueX: Double = 0
    var tongueY: Double = 0

    static let rest = LipShape(open: 0, smile: 0, pucker: 0, funnel: 0, thin: 0)

    init(open: Double, smile: Double, pucker: Double, funnel: Double, thin: Double,
         tongue: Double = 0, tongueX: Double = 0, tongueY: Double = 0) {
        self.open = open
        self.smile = smile
        self.pucker = pucker
        self.funnel = funnel
        self.thin = thin
        self.tongue = tongue
        self.tongueX = tongueX
        self.tongueY = tongueY
    }

    init(_ s: FaceSample) {
        func c(_ v: Float) -> Double { Double(min(1, max(0, v))) }
        self.init(open: c(s.opening),
                  smile: c(s.mouthSmile),
                  pucker: c(s.mouthPucker),
                  funnel: c(s.mouthFunnel),
                  thin: c(max(s.mouthPress, s.mouthRoll)),
                  tongue: c(s.tongueOut ?? 0),
                  tongueX: Double(max(-1, min(1, s.tongueX ?? 0))),
                  tongueY: Double(max(-1, min(1, s.tongueY ?? 0))))
    }

    func blended(toward target: LipShape, by k: Double) -> LipShape {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * k }
        return LipShape(open: mix(open, target.open),
                        smile: mix(smile, target.smile),
                        pucker: mix(pucker, target.pucker),
                        funnel: mix(funnel, target.funnel),
                        thin: mix(thin, target.thin),
                        tongue: mix(tongue, target.tongue),
                        tongueX: mix(tongueX, target.tongueX),
                        tongueY: mix(tongueY, target.tongueY))
    }
}

/// Virtual lips that copy the player's real lips: opening, width, smile, rounding, thickness.
/// Sits under the camera close-up so it reads as live tracking.
struct LipsMeter: View {
    let shape: LipShape
    let tracked: Bool

    static let size = CGSize(width: 76, height: 58)
    /// Extra room above and below the layout size so a tongue pointing up or down is not cut off.
    static let overhang: CGFloat = 16

    var body: some View {
        Canvas { c, size in
            let g = LipsGeometry(shape: shape,
                                 center: CGPoint(x: size.width / 2, y: Self.overhang + Self.size.height * 0.45))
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
            let upperGloss = Path(ellipseIn: CGRect(x: g.center.x - g.halfWidth * 0.55,
                                                    y: g.innerTop - g.upperThickness * 0.7,
                                                    width: g.halfWidth * 0.25, height: 2.5))
            let lowerGloss = Path(ellipseIn: CGRect(x: g.center.x + 3, y: g.innerBottom + g.lowerThickness * 0.35,
                                                    width: g.halfWidth * 0.4, height: 3.5))
            func drawUpper() {
                c.fill(g.upper, with: .color(upperColor))
                c.fill(upperGloss, with: .color(.white.opacity(0.3)))
            }
            func drawLower() {
                c.fill(g.lower, with: .color(lowerColor))
                c.fill(lowerGloss, with: .color(.white.opacity(0.35)))
            }
            func drawTongue(_ tongue: LipsGeometry.Tongue) {
                let tongueColor = tracked ? Color(hex: "#F2608A") : Color(white: 0.55)
                // A capsule along the tongue's center line, so it can point any way.
                c.stroke(tongue.spine, with: .color(tongueColor),
                         style: StrokeStyle(lineWidth: tongue.halfWidth * 2, lineCap: .round))
                // Groove down the middle and a little shine near the tip.
                c.stroke(tongue.groove, with: .color(.black.opacity(0.22)),
                         style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                c.fill(Path(ellipseIn: CGRect(x: tongue.shine.x - 2, y: tongue.shine.y - 1.25, width: 4, height: 2.5)),
                       with: .color(.white.opacity(0.35)))
            }

            // The tongue comes out from between the lips: the lip it slides past covers its root.
            if let tongue = g.tongue {
                if tongue.pointsUp {
                    drawUpper()
                    drawTongue(tongue)
                    drawLower()
                } else {
                    drawLower()
                    drawTongue(tongue)
                    drawUpper()
                }
            } else {
                drawUpper()
                drawLower()
            }
        }
        .frame(width: Self.size.width, height: Self.size.height + 2 * Self.overhang)
        .padding(.vertical, -Self.overhang)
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
    struct Tongue {
        /// Center line from inside the mouth to the tip; stroked with round caps.
        let spine: Path
        let groove: Path
        let halfWidth: CGFloat
        let shine: CGPoint
        /// Pointing up it slides out over the upper lip, so the lower lip covers its root instead.
        let pointsUp: Bool
    }

    /// Present only when the tongue is out; drawn over the lips.
    let tongue: Tongue?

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

        // Tongue: from inside the mouth out to the tip. Straight out it lies over the lower lip;
        // pointing up it covers the upper lip, sideways it reaches past a corner.
        if tongueOut > 0.08 {
            let halfW = min(w * 0.4, 6.5 + 2 * tongueOut)
            // Root on the line between the lips, so whichever lip covers it hides where it starts.
            let root = CGPoint(x: center.x, y: (innerTop + innerBottom) / 2)
            let reach = (innerBottom - root.y) + lowerThickness * 0.45 + 9 * tongueOut
            let tx = CGFloat(s.tongueX)
            let ty = CGFloat(s.tongueY)
            // Down stretches a little; up swings the tip above the root.
            let dy = ty >= 0 ? reach * (1 + 0.35 * ty) : reach * (1 + 1.9 * ty)
            let dx = tx * w * 0.7
            let tipCenter = CGPoint(x: root.x + dx, y: root.y + dy)
            // Bend: the tongue leaves the mouth straight down, then curves toward the tip.
            let bend = CGPoint(x: root.x + dx * 0.2, y: root.y + max(dy, reach * 0.3) * 0.55)
            var spine = Path()
            spine.move(to: root)
            spine.addQuadCurve(to: tipCenter, control: bend)
            var groove = Path()
            groove.move(to: root)
            groove.addQuadCurve(to: CGPoint(x: root.x + dx * 0.6, y: root.y + dy * 0.6),
                                control: CGPoint(x: bend.x, y: (root.y + bend.y) / 2))
            tongue = Tongue(spine: spine, groove: groove, halfWidth: halfW,
                            shine: CGPoint(x: tipCenter.x + halfW * 0.35, y: tipCenter.y - halfW * 0.2),
                            pointsUp: ty < -0.3)
        } else {
            tongue = nil
        }
    }
}
