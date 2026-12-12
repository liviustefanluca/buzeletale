import SwiftUI

/// Neon input row: icon, text or secure field, pink glow when focused, red when invalid.
struct NeonField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var prefix: String? = nil
    var isSecure = false
    var isInvalid = false
    var contentType: UITextContentType? = nil
    var keyboard: UIKeyboardType = .default
    var focused: Bool

    @State private var revealed = false

    private var strokeColor: Color {
        if isInvalid { return Theme.miss }
        return focused ? Theme.pink : Theme.surfaceHigh
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(focused ? Theme.pink : Theme.textSecondary)
                .frame(width: 22)
            if let prefix {
                Text(prefix)
                    .font(Theme.display(22))
                    .foregroundStyle(Theme.pink)
                    .padding(.trailing, -8)
            }
            Group {
                if isSecure && !revealed {
                    SecureField("", text: $text, prompt: prompt)
                } else {
                    TextField("", text: $text, prompt: prompt)
                }
            }
            .font(Theme.body(18, weight: .bold))
            .foregroundStyle(Theme.textPrimary)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textContentType(contentType)
            .keyboardType(keyboard)

            if isSecure {
                Button {
                    revealed.toggle()
                } label: {
                    Image(systemName: revealed ? "eye.slash.fill" : "eye.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(revealed ? "Ascunde parola" : "Arată parola")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 58)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(strokeColor, lineWidth: focused || isInvalid ? 1.8 : 1)
        )
        .shadow(color: (isInvalid ? Theme.miss : Theme.pink).opacity(focused || isInvalid ? 0.45 : 0), radius: 14)
        .animation(.easeOut(duration: 0.2), value: focused)
        .animation(.easeOut(duration: 0.2), value: isInvalid)
    }

    private var prompt: Text {
        Text(placeholder).foregroundStyle(Theme.textSecondary.opacity(0.6))
    }
}

/// Lips that keep blowing kisses: the loading indicator.
struct LipsSpinner: View {
    var color: Color = .white

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let k = (sin(t * 9) + 1) / 2
            LipsLogo(pose: LipsPose(pucker: k, open: 0), color: color, glow: 0.4)
                .rotationEffect(.degrees(8 * sin(t * 4.5)))
                .scaleEffect(1 + 0.12 * k)
        }
        .accessibilityLabel("Se încarcă")
    }
}

/// Brand lips that breathe and blow a kiss every few seconds.
struct IdleLips: View {
    var period = 3.2

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let phase = t.truncatingRemainder(dividingBy: period)
            let kiss = phase < 0.45 ? sin(phase / 0.45 * .pi) : 0
            LipsLogo(pose: LipsPose(pucker: kiss, open: 0), glow: 1 + 0.6 * kiss)
                .scaleEffect(1 + 0.03 * sin(t * 2.4) + 0.08 * kiss)
                .rotationEffect(.degrees(-4 * kiss))
        }
    }
}

/// Shakes horizontally when `trigger` changes.
struct ShakeEffect: GeometryEffect {
    var travel: CGFloat = 10
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: travel * sin(animatableData * .pi * 6), y: 0))
    }
}

/// Full-width social sign-in button in each provider's own colors.
struct ProviderButton: View {
    let provider: AuthSession.Provider
    var isBusy = false
    let action: () -> Void

    private var fill: Color {
        switch provider {
        case .tiktok: .black
        case .google: .white
        case .meta: Color(hex: "#0866FF")
        }
    }

    private var ink: Color { provider == .google ? Color(hex: "#111113") : .white }

    var body: some View {
        Button(action: action) {
            ZStack {
                HStack(spacing: 12) {
                    icon
                    Text("Continuă cu \(provider.title)")
                        .font(Theme.body(19, weight: .heavy))
                }
                .opacity(isBusy ? 0 : 1)
                if isBusy {
                    LipsSpinner(color: provider == .google ? Theme.pink : .white)
                        .frame(width: 46)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            // Shadows sit on the shape only, so the label stays crisp.
            // TikTok gets its split cyan/pink edge; every button a soft brand glow.
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(fill)
                    .shadow(color: provider == .tiktok ? Theme.cyan : .clear, radius: 0, x: -3)
                    .shadow(color: provider == .tiktok ? Theme.pink : .clear, radius: 0, x: 3)
                    .shadow(color: glow.opacity(0.35), radius: 16)
            )
            .overlay {
                if provider == .tiktok {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(.white, lineWidth: 1.5)
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isBusy)
        }
        .buttonStyle(HomeCardPressStyle())
        .accessibilityLabel("Continuă cu \(provider.title)")
    }

    private var glow: Color {
        switch provider {
        case .tiktok: Theme.pink
        case .google: .white
        case .meta: Color(hex: "#0866FF")
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch provider {
        case .tiktok:
            Image(systemName: "music.note")
                .font(.system(size: 20, weight: .black))
                .shadow(color: Theme.cyan, radius: 0, x: -1.5, y: -1)
                .shadow(color: Theme.pink, radius: 0, x: 1.5, y: 1)
        case .google:
            Text("G")
                .font(.system(size: 22, weight: .black, design: .rounded))
                .foregroundStyle(AngularGradient(colors: [Color(hex: "#EA4335"), Color(hex: "#FBBC05"), Color(hex: "#34A853"), Color(hex: "#4285F4"), Color(hex: "#EA4335")],
                                                 center: .center))
        case .meta:
            MetaMark()
                .stroke(.white, style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
                .frame(width: 28, height: 18)
        }
    }
}

/// Simple loop mark for the Meta button, drawn in a 28 × 18 box.
struct MetaMark: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: r.minX + x / 28 * r.width, y: r.minY + y / 18 * r.height)
        }
        var path = Path()
        path.move(to: p(3, 12.5))
        path.addCurve(to: p(8, 2.5), control1: p(3, 7), control2: p(5.2, 2.5))
        path.addCurve(to: p(19.6, 15.5), control1: p(11.6, 2.5), control2: p(15.6, 15.5))
        path.addCurve(to: p(25, 9.1), control1: p(22.2, 15.5), control2: p(25, 13.7))
        path.addCurve(to: p(20.6, 2.5), control1: p(25, 5.1), control2: p(23.2, 2.5))
        path.addCurve(to: p(9, 15.5), control1: p(16.6, 2.5), control2: p(13, 15.5))
        path.addCurve(to: p(3, 12.5), control1: p(5.4, 15.5), control2: p(3, 14.6))
        path.closeSubpath()
        return path
    }
}

/// Slow drifting neon blobs for the auth background.
struct AuthBackdrop: View {
    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                ZStack {
                    Theme.background
                    Circle()
                        .fill(Theme.pink.opacity(0.45))
                        .frame(width: w * 1.1)
                        .blur(radius: 90)
                        .position(x: w * (0.2 + 0.12 * sin(t * 0.35)), y: h * (0.12 + 0.05 * cos(t * 0.4)))
                    Circle()
                        .fill(Theme.cyan.opacity(0.22))
                        .frame(width: w * 0.9)
                        .blur(radius: 100)
                        .position(x: w * (0.9 + 0.1 * cos(t * 0.3)), y: h * (0.62 + 0.08 * sin(t * 0.33)))
                    Circle()
                        .fill(Theme.lime.opacity(0.1))
                        .frame(width: w * 0.7)
                        .blur(radius: 90)
                        .position(x: w * (0.1 + 0.08 * cos(t * 0.27)), y: h * (0.95 + 0.04 * sin(t * 0.5)))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Welcome moment after sign-in: lips blow a kiss, hearts burst, handle slams in. Calls `onDone` at the end.
struct WelcomeBurst: View {
    let handle: String
    var onDone: () -> Void

    @State private var start = Date()
    private static let duration = 1.6

    private static let hearts: [(angle: Double, speed: Double, size: Double, color: Color)] = {
        var rng = BrandRandom(seed: 99)
        let colors = [Theme.pink, .white, Theme.lime, Theme.cyan]
        return (0..<34).map { i in
            (rng.range(0, 2 * .pi), rng.range(260, 720), rng.range(12, 30), colors[i % colors.count])
        }
    }()

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSince(start)
            GeometryReader { geo in
                let c = CGPoint(x: geo.size.width / 2, y: geo.size.height * 0.42)
                ZStack {
                    Color.black.opacity(min(0.92, t * 5))
                    RadialGradient(colors: [Theme.pink.opacity(0.5 * min(1, t * 4)), .clear],
                                   center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: geo.size.width)

                    // Kiss: pucker then smack at 0.35 s.
                    let pucker = t < 0.35 ? sin(min(1, t / 0.35) * .pi / 2) : exp(-(t - 0.35) * 14) * cos((t - 0.35) * 22)
                    let enter = 1 - exp(-t * 10) * cos(t * 16)
                    LipsLogo(pose: LipsPose(pucker: pucker, open: t > 0.35 ? 0.6 * exp(-(t - 0.35) * 8) : 0), glow: 1.5)
                        .frame(width: 170)
                        .scaleEffect(enter * (1 + 0.15 * max(0, pucker)))
                        .position(c)

                    Canvas { ctx, _ in
                        let u = t - 0.35
                        guard u > 0 else { return }
                        let heart = ctx.resolve(Image(systemName: "heart.fill"))
                        for h in Self.hearts {
                            let d = h.speed * (1 - exp(-u * 3)) / 3
                            var cc = ctx
                            cc.opacity = max(0, 1 - u / 1.2)
                            var img = heart
                            img.shading = .color(h.color)
                            let x = c.x + cos(h.angle) * d, y = c.y + sin(h.angle) * d + 160 * u * u
                            cc.draw(img, in: CGRect(x: x - h.size / 2, y: y - h.size / 2, width: h.size, height: h.size))
                        }
                    }

                    let tu = t - 0.45
                    VStack(spacing: 4) {
                        Text("Bun venit,")
                            .font(Theme.body(20, weight: .heavy))
                            .foregroundStyle(Theme.textSecondary)
                        Text(HomeFormat.handle(handle))
                            .font(Theme.display(40))
                            .foregroundStyle(Theme.pink)
                            .shadow(color: Theme.pink.opacity(0.8), radius: 16)
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 24)
                    .scaleEffect(tu > 0 ? 1 + 1.5 * exp(-tu * 14) : 2.5)
                    .blur(radius: tu > 0 ? 8 * exp(-tu * 14) : 8)
                    .opacity(tu > 0 ? min(1, tu * 10) : 0)
                    .position(x: c.x, y: c.y + 140)
                }
            }
        }
        .ignoresSafeArea()
        .task {
            start = .now
            try? await Task.sleep(for: .seconds(Self.duration))
            onDone()
        }
    }
}
