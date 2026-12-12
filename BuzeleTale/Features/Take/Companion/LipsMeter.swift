import SwiftUI

/// The player's lips, top right: they open with the tracked mouth opening.
/// Mirrors the robot on the left, which sings the reference.
struct LipsMeter: View {
    let opening: Double
    let tracked: Bool

    static let size = CGSize(width: 72, height: 58)

    var body: some View {
        let o = CGFloat(min(1, max(0, opening)))
        VStack(spacing: 4) {
            Canvas { c, _ in
                let g = 13 * o
                let upperColor = tracked ? Theme.pink : Color(white: 0.45)
                let lowerColor = tracked ? Color(hex: "#E01F5C") : Color(white: 0.35)

                var inner = Path()
                inner.move(to: CGPoint(x: 10, y: 28))
                inner.addQuadCurve(to: CGPoint(x: 62, y: 28), control: CGPoint(x: 36, y: 26 - g))
                inner.addQuadCurve(to: CGPoint(x: 10, y: 28), control: CGPoint(x: 36, y: 31 + 1.6 * g))
                c.fill(inner, with: .color(Color(hex: "#2A0A14")))
                if o > 0.25 {
                    // Teeth peek out once the mouth is really open.
                    let teeth = CGRect(x: 26, y: 26 - g * 0.45, width: 20, height: 2 + 2.5 * o)
                    c.fill(Path(roundedRect: teeth, cornerRadius: 1.5), with: .color(.white.opacity(0.9)))
                }

                var upper = Path()
                upper.move(to: CGPoint(x: 5, y: 28))
                upper.addQuadCurve(to: CGPoint(x: 27, y: 15), control: CGPoint(x: 15, y: 13))
                upper.addQuadCurve(to: CGPoint(x: 45, y: 15), control: CGPoint(x: 36, y: 21))
                upper.addQuadCurve(to: CGPoint(x: 67, y: 28), control: CGPoint(x: 57, y: 13))
                upper.addQuadCurve(to: CGPoint(x: 5, y: 28), control: CGPoint(x: 36, y: 22 - 1.4 * g))
                upper.closeSubpath()
                c.fill(upper, with: .color(upperColor))

                let drop = 1.3 * g
                var lower = Path()
                lower.move(to: CGPoint(x: 5, y: 28))
                lower.addQuadCurve(to: CGPoint(x: 67, y: 28), control: CGPoint(x: 36, y: 34 + 1.6 * g))
                lower.addCurve(to: CGPoint(x: 5, y: 28),
                               control1: CGPoint(x: 58, y: 46 + drop), control2: CGPoint(x: 14, y: 46 + drop))
                lower.closeSubpath()
                c.fill(lower, with: .color(lowerColor))

                // Gloss.
                c.fill(Path(ellipseIn: CGRect(x: 40, y: 36 + 0.9 * g, width: 12, height: 4)),
                       with: .color(.white.opacity(0.35)))
                c.fill(Path(ellipseIn: CGRect(x: 18, y: 18, width: 7, height: 3)),
                       with: .color(.white.opacity(0.3)))
            }
            .frame(width: Self.size.width, height: Self.size.height)
            .scaleEffect(1 + 0.08 * o)
            .shadow(color: Theme.pink.opacity(tracked ? 0.35 + 0.4 * Double(o) : 0), radius: 10)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.lime, Theme.pink], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(5, geo.size.width * o))
                }
            }
            .frame(width: 52, height: 5)
        }
        .accessibilityElement()
        .accessibilityLabel("Deschiderea gurii")
    }
}
