import SwiftUI

/// The robot companion: headphones, a microphone antenna, heart eyes.
/// Drawn in an 80 x 92 design space, anchored at the feet, with room around it for hops and particles.
struct CompanionRobotView: View {
    let pose: CompanionPose

    static let size = CGSize(width: 100, height: 124)
    /// Where design point (0, 0) sits inside the canvas.
    private static let origin = CGPoint(x: 10, y: 30)

    private enum Palette {
        static let head = Color(hex: "#ECE8FF")
        static let body = Color(hex: "#D9D4F2")
        static let screen = Color(hex: "#1A1426")
        static let stick = Color(hex: "#B9B3D6")
        static let mouth = Color(hex: "#FF8FB1")
        static let pink = Theme.pink
        static let cyan = Theme.cyan
        static let lime = Theme.lime
    }

    var body: some View {
        Canvas { ctx, _ in
            var c = ctx
            c.translateBy(x: Self.origin.x, y: Self.origin.y)
            drawParticlesBehind(c)

            // Feet anchor: sway and squash happen around the bottom center.
            c.translateBy(x: 40 + pose.x, y: 88 + pose.y)
            c.rotate(by: .degrees(pose.rotation))
            c.scaleBy(x: pose.scaleX, y: pose.scaleY)
            c.translateBy(x: -40, y: -88)
            // Spins turn around the middle of the robot.
            if pose.spin != 0 {
                c.translateBy(x: 40, y: 50)
                c.rotate(by: .degrees(pose.spin))
                c.translateBy(x: -40, y: -50)
            }

            drawMic(c)
            drawBody(c)
            drawHead(c)
            drawFace(c)
            drawArms(c)
            drawParticlesFront(c)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityHidden(true)
    }

    // MARK: Parts

    private func drawMic(_ ctx: GraphicsContext) {
        var c = ctx
        c.translateBy(x: 40, y: 18)
        c.rotate(by: .degrees(pose.micSway))
        c.translateBy(x: -40, y: -18)
        c.fill(Path(roundedRect: CGRect(x: 38.5, y: 4, width: 3, height: 15), cornerRadius: 1.5),
               with: .color(Palette.stick))
        let head = CGRect(x: 33.5, y: -7, width: 13, height: 14)
        c.fill(Path(roundedRect: head, cornerRadius: 6.5), with: .color(Palette.pink))
        for row in 0..<3 {
            let y = -3.5 + CGFloat(row) * 3
            c.fill(Path(roundedRect: CGRect(x: 36, y: y, width: 8, height: 1.3), cornerRadius: 0.6),
                   with: .color(.white.opacity(0.55)))
        }
        c.fill(Path(ellipseIn: CGRect(x: 35.5, y: -5.5, width: 3, height: 3)), with: .color(.white.opacity(0.8)))
    }

    private func drawBody(_ c: GraphicsContext) {
        c.fill(Path(roundedRect: CGRect(x: 22, y: 64, width: 36, height: 25), cornerRadius: 11),
               with: .color(Palette.body))
        let chest = Path(roundedRect: CGRect(x: 33, y: 71, width: 14, height: 8), cornerRadius: 4)
        c.fill(chest, with: .color(Palette.screen))
        c.fill(Path(roundedRect: CGRect(x: 34.5, y: 72.5, width: 11 * (0.3 + 0.7 * pose.chestGlow), height: 5),
                    cornerRadius: 2.5),
               with: .color(Palette.cyan.opacity(0.5 + 0.5 * pose.chestGlow)))
    }

    private func drawHead(_ c: GraphicsContext) {
        c.fill(Path(roundedRect: CGRect(x: 10, y: 16, width: 60, height: 52), cornerRadius: 22),
               with: .color(Palette.head))
        c.fill(Path(roundedRect: CGRect(x: 17, y: 24, width: 46, height: 37), cornerRadius: 15),
               with: .color(Palette.screen))
        // Screen shine.
        c.fill(Path(roundedRect: CGRect(x: 21, y: 27, width: 12, height: 3), cornerRadius: 1.5),
               with: .color(.white.opacity(0.12)))

        // Headphones: band over the top, cups on the sides.
        var band = Path()
        band.move(to: CGPoint(x: 7, y: 40))
        band.addCurve(to: CGPoint(x: 73, y: 40), control1: CGPoint(x: 7, y: 3), control2: CGPoint(x: 73, y: 3))
        c.stroke(band, with: .color(Palette.pink), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        for x in [CGFloat(0), 67] {
            c.fill(Path(roundedRect: CGRect(x: x, y: 31, width: 13, height: 22), cornerRadius: 6.5),
                   with: .color(Palette.pink))
            c.fill(Path(roundedRect: CGRect(x: x + 3, y: 35, width: 3.5, height: 13), cornerRadius: 1.75),
                   with: .color(.white.opacity(0.35)))
        }
    }

    private func drawFace(_ c: GraphicsContext) {
        // Blush.
        if pose.blush > 0 {
            for x in [CGFloat(19), 53] {
                c.fill(Path(ellipseIn: CGRect(x: x, y: 48, width: 8, height: 4.5)),
                       with: .color(Palette.pink.opacity(0.55 * pose.blush)))
            }
        }

        let left = CGPoint(x: 30 + pose.eyeShift, y: 41)
        let right = CGPoint(x: 50 + pose.eyeShift, y: 41)
        switch pose.eyes {
        case .hearts:
            for p in [left, right] {
                c.fill(Self.heart(center: p, size: 13 * pose.eyeScale), with: .color(Palette.pink))
                c.fill(Path(ellipseIn: CGRect(x: p.x - 4 * pose.eyeScale, y: p.y - 3.5 * pose.eyeScale,
                                              width: 2.4, height: 2.4)),
                       with: .color(.white.opacity(0.85)))
            }
        case .smile:
            for p in [left, right] {
                // Happy "^" eyes.
                var arc = Path()
                arc.move(to: CGPoint(x: p.x - 5.5, y: p.y + 3))
                arc.addQuadCurve(to: CGPoint(x: p.x, y: p.y - 4), control: CGPoint(x: p.x - 4, y: p.y - 3))
                arc.addQuadCurve(to: CGPoint(x: p.x + 5.5, y: p.y + 3), control: CGPoint(x: p.x + 4, y: p.y - 3))
                c.stroke(arc, with: .color(Palette.pink),
                         style: StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round))
            }
        case .sad:
            for p in [left, right] {
                c.fill(Self.heart(center: CGPoint(x: p.x, y: p.y + 2), size: 13 * pose.eyeScale),
                       with: .color(Palette.pink.opacity(0.75)))
            }
            var brows = Path()
            brows.move(to: CGPoint(x: 24, y: 34))
            brows.addLine(to: CGPoint(x: 34, y: 31))
            brows.move(to: CGPoint(x: 46, y: 31))
            brows.addLine(to: CGPoint(x: 56, y: 34))
            c.stroke(brows, with: .color(Palette.head.opacity(0.8)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        case .shocked:
            for p in [left, right] {
                c.fill(Path(ellipseIn: CGRect(x: p.x - 5.5, y: p.y - 5.5, width: 11, height: 11)), with: .color(.white))
                c.fill(Path(ellipseIn: CGRect(x: p.x - 1.8, y: p.y - 1.8, width: 3.6, height: 3.6)),
                       with: .color(Palette.screen))
            }
        case .searching:
            for p in [left, right] {
                c.fill(Path(ellipseIn: CGRect(x: p.x - 3.2, y: p.y - 3.2, width: 6.4, height: 6.4)),
                       with: .color(Palette.cyan))
            }
        case .closed:
            for p in [left, right] {
                var lid = Path()
                lid.move(to: CGPoint(x: p.x - 5, y: p.y))
                lid.addQuadCurve(to: CGPoint(x: p.x + 5, y: p.y), control: CGPoint(x: p.x, y: p.y + 4))
                c.stroke(lid, with: .color(Palette.pink), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            }
        }

        let m = CGPoint(x: 40, y: 53)
        switch pose.mouth {
        case .sing:
            let h = 1.6 + 7 * pose.mouthOpen
            let w = 7 - 1.5 * pose.mouthOpen
            c.fill(Path(ellipseIn: CGRect(x: m.x - w / 2, y: m.y - h / 2, width: w, height: h)),
                   with: .color(Palette.mouth))
        case .smile:
            var s = Path()
            s.move(to: CGPoint(x: m.x - 6, y: m.y - 2))
            s.addQuadCurve(to: CGPoint(x: m.x + 6, y: m.y - 2), control: CGPoint(x: m.x, y: m.y + 4))
            c.stroke(s, with: .color(Palette.mouth), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
        case .grin:
            var g = Path()
            g.move(to: CGPoint(x: m.x - 7, y: m.y - 3))
            g.addQuadCurve(to: CGPoint(x: m.x + 7, y: m.y - 3), control: CGPoint(x: m.x, y: m.y + 9))
            g.closeSubpath()
            c.fill(g, with: .color(Palette.mouth))
            c.fill(Path(ellipseIn: CGRect(x: m.x - 2.5, y: m.y + 0.5, width: 5, height: 2.5)),
                   with: .color(Palette.pink))
        case .frown:
            var f = Path()
            f.move(to: CGPoint(x: m.x - 5, y: m.y + 2))
            f.addQuadCurve(to: CGPoint(x: m.x + 5, y: m.y + 2), control: CGPoint(x: m.x, y: m.y - 3))
            c.stroke(f, with: .color(Palette.mouth), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
        case .oh:
            let h = 5 + 4 * pose.mouthOpen
            c.fill(Path(ellipseIn: CGRect(x: m.x - 3.5, y: m.y - h / 2, width: 7, height: h)),
                   with: .color(Palette.mouth))
        }
    }

    private func drawArms(_ ctx: GraphicsContext) {
        for (shoulder, angle) in [(CGPoint(x: 23, y: 72), pose.leftArm), (CGPoint(x: 57, y: 72), -pose.rightArm)] {
            var c = ctx
            c.translateBy(x: shoulder.x, y: shoulder.y)
            c.rotate(by: .degrees(angle))
            c.fill(Path(roundedRect: CGRect(x: -3, y: 0, width: 6, height: 17), cornerRadius: 3),
                   with: .color(Palette.body))
            c.fill(Path(ellipseIn: CGRect(x: -4.5, y: 14, width: 9, height: 9)), with: .color(Palette.head))
        }
    }

    // MARK: Particles

    private func drawParticlesBehind(_ c: GraphicsContext) {
        guard pose.particles == .confetti else { return }
        let colors: [Color] = [Palette.pink, Palette.lime, Palette.cyan, .white]
        for i in 0..<10 {
            let period = 1.4 + Double(i % 3) * 0.25
            let phase = (pose.particleAge + Double(i) * 0.37).truncatingRemainder(dividingBy: period) / period
            let x = CGFloat(-4 + (Double(i) * 9.7).truncatingRemainder(dividingBy: 88))
                + CGFloat(4 * sin(phase * 2 * .pi + Double(i)))
            let y = CGFloat(-28 + 118 * phase)
            var p = c
            p.opacity = 1 - phase * 0.6
            p.translateBy(x: x, y: y)
            p.rotate(by: .degrees(phase * 540 + Double(i) * 40))
            p.fill(Path(CGRect(x: -2.5, y: -1.5, width: 5, height: 3)), with: .color(colors[i % colors.count]))
        }
    }

    private func drawParticlesFront(_ c: GraphicsContext) {
        let a = pose.particleAge
        switch pose.particles {
        case .none, .confetti:
            break
        case .hearts:
            let starts: [(CGFloat, CGFloat, Double)] = [(6, 20, 0), (74, 14, 0.18), (40, -2, 0.34)]
            for (x, y, delay) in starts {
                let k = (a - delay).truncatingRemainder(dividingBy: 1.0)
                guard a >= delay, k >= 0 else { continue }
                var p = c
                p.opacity = 1 - k
                p.fill(Self.heart(center: CGPoint(x: x + CGFloat(3 * sin(k * 6)), y: y - CGFloat(22 * k)),
                                  size: 8 + CGFloat(3 * k)),
                       with: .color(Palette.pink))
            }
        case .tear:
            let k = min(1, max(0, (a - 0.2) / 0.9))
            guard k > 0 else { return }
            var p = c
            p.opacity = 1 - k * k
            p.fill(Self.drop(at: CGPoint(x: 55, y: 45 + 14 * k), size: 5), with: .color(Palette.cyan))
        case .sweat:
            var p = c
            p.opacity = max(0, 1 - a / 0.5)
            p.fill(Self.drop(at: CGPoint(x: 68, y: 20 + 6 * a), size: 6), with: .color(Palette.cyan))
        case .sparkles:
            let spots: [CGPoint] = [CGPoint(x: 0, y: 14), CGPoint(x: 80, y: 10), CGPoint(x: 4, y: 60), CGPoint(x: 78, y: 58)]
            for (n, s) in spots.enumerated() {
                let k = (a * 2.2 + Double(n) * 0.25).truncatingRemainder(dividingBy: 1)
                var p = c
                p.opacity = sin(.pi * k)
                p.fill(Self.sparkle(center: s, size: 5 + 5 * sin(.pi * k)),
                       with: .color(n % 2 == 0 ? Palette.lime : .white))
            }
        case .question:
            let bob = CGFloat(3 * sin(a * 2 * .pi * 1.2))
            c.draw(Text("?").font(.system(size: 20, weight: .black, design: .rounded)).foregroundStyle(Palette.cyan),
                   at: CGPoint(x: 72, y: 4 + bob))
        }
    }

    // MARK: Shapes

    static func heart(center p: CGPoint, size s: CGFloat) -> Path {
        var path = Path()
        let bottom = CGPoint(x: p.x, y: p.y + 0.42 * s)
        path.move(to: bottom)
        path.addCurve(to: CGPoint(x: p.x - 0.5 * s, y: p.y - 0.12 * s),
                      control1: CGPoint(x: p.x - 0.18 * s, y: p.y + 0.24 * s),
                      control2: CGPoint(x: p.x - 0.5 * s, y: p.y + 0.12 * s))
        path.addCurve(to: CGPoint(x: p.x, y: p.y - 0.22 * s),
                      control1: CGPoint(x: p.x - 0.5 * s, y: p.y - 0.5 * s),
                      control2: CGPoint(x: p.x - 0.06 * s, y: p.y - 0.5 * s))
        path.addCurve(to: CGPoint(x: p.x + 0.5 * s, y: p.y - 0.12 * s),
                      control1: CGPoint(x: p.x + 0.06 * s, y: p.y - 0.5 * s),
                      control2: CGPoint(x: p.x + 0.5 * s, y: p.y - 0.5 * s))
        path.addCurve(to: bottom,
                      control1: CGPoint(x: p.x + 0.5 * s, y: p.y + 0.12 * s),
                      control2: CGPoint(x: p.x + 0.18 * s, y: p.y + 0.24 * s))
        path.closeSubpath()
        return path
    }

    static func drop(at p: CGPoint, size s: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: p.x, y: p.y - s))
        path.addQuadCurve(to: CGPoint(x: p.x, y: p.y + s * 0.6), control: CGPoint(x: p.x + s, y: p.y + s * 0.4))
        path.addQuadCurve(to: CGPoint(x: p.x, y: p.y - s), control: CGPoint(x: p.x - s, y: p.y + s * 0.4))
        return path
    }

    static func sparkle(center p: CGPoint, size s: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: p.x, y: p.y - s))
        path.addQuadCurve(to: CGPoint(x: p.x + s, y: p.y), control: p)
        path.addQuadCurve(to: CGPoint(x: p.x, y: p.y + s), control: p)
        path.addQuadCurve(to: CGPoint(x: p.x - s, y: p.y), control: p)
        path.addQuadCurve(to: CGPoint(x: p.x, y: p.y - s), control: p)
        return path
    }
}

/// White speech bubble that pops out under the robot.
struct CompanionBubble: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.body(14, weight: .heavy))
            .foregroundStyle(Color(hex: "#1A1426"))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                BubbleShape()
                    .fill(.white)
                    .shadow(color: Theme.pink.opacity(0.45), radius: 8)
            )
    }

    /// Rounded box with a small tail pointing up at the robot.
    private struct BubbleShape: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path(roundedRect: r, cornerRadius: 12)
            p.move(to: CGPoint(x: r.minX + 30, y: r.minY + 1))
            p.addLine(to: CGPoint(x: r.minX + 38, y: r.minY - 7))
            p.addLine(to: CGPoint(x: r.minX + 44, y: r.minY + 1))
            p.closeSubpath()
            return p
        }
    }
}

/// Robot plus speech bubble, fed by the brain and the song clock.
struct CompanionView: View {
    @ObservedObject var brain: CompanionBrain
    let input: CompanionPose.Input

    var body: some View {
        CompanionRobotView(pose: CompanionPose.make(input))
            .overlay(alignment: .bottomLeading) {
                if let bubble = brain.bubble {
                    CompanionBubble(text: bubble.text)
                        .id(bubble.id)
                        .offset(x: 4, y: 30)
                        .transition(.scale(scale: 0.2, anchor: .topLeading).combined(with: .opacity))
                }
            }
    }
}
