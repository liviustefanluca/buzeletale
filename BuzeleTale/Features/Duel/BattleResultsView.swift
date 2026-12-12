import SwiftUI

/// Who won the duel (Paper B7): crown, both scores with bars, my stats, rematch or home.
struct BattleResultsView: View {
    @ObservedObject var vm: TakeViewModel
    @ObservedObject var duel: DuelSession
    let onDone: () -> Void

    /// How long to wait for the opponent's final score before using their last live score.
    static let finalWait: TimeInterval = 4

    @State private var waitedOut = false
    @State private var revealed = false
    @State private var confettiStart: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var rivalScore: Int { duel.rivalFinal?.score ?? duel.rival.score }
    private var decided: Bool { duel.rivalFinal != nil || waitedOut }
    private var outcome: Outcome {
        if vm.finalScore > rivalScore { return .won }
        if vm.finalScore < rivalScore { return .lost }
        return .tie
    }

    private enum Outcome { case won, lost, tie }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            Circle()
                .fill(glowColor.opacity(0.35))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(y: -250)

            if let start = confettiStart, !reduceMotion {
                ConfettiBurst(start: start)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    verdict
                        .padding(.top, 20)
                    scoreboard
                        .padding(.top, 30)
                    clipSection
                        .padding(.top, 24)
                    actions
                        .padding(.top, 24)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(Self.finalWait))
            waitedOut = true
        }
        .onChange(of: decided, initial: true) { _, done in
            guard done, !revealed else { return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.6)) { revealed = true }
            if outcome == .won {
                confettiStart = .now
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else {
                UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            }
        }
    }

    private var glowColor: Color {
        guard revealed else { return Theme.cyan }
        switch outcome {
        case .won: return Theme.gold
        case .lost: return Theme.cyan
        case .tie: return Theme.lime
        }
    }

    // MARK: Verdict

    @ViewBuilder
    private var verdict: some View {
        VStack(spacing: 14) {
            ZStack(alignment: .top) {
                Avatar(text: revealed && outcome == .lost ? duel.rivalHandle : vm.handle,
                       colors: revealed && outcome == .lost ? [Theme.cyan, Color(hex: "#0B4A66")] : [Theme.pink, Color(hex: "#9E0038")],
                       size: 112, ring: revealed ? glowColor : Theme.surfaceHigh)
                    .padding(.top, 30)
                if revealed && outcome != .tie {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 40, weight: .black))
                        .foregroundStyle(Theme.gold)
                        .shadow(color: Theme.gold.opacity(0.8), radius: 12)
                        .rotationEffect(.degrees(-8))
                        .transition(.scale(scale: 0.2).combined(with: .offset(y: -40)))
                }
            }
            .frame(height: 150)

            if revealed {
                VStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 48, weight: .black, design: .rounded).italic())
                        .foregroundStyle(glowColor)
                        .shadow(color: Color(hex: "#9E0038"), radius: 0, x: 4, y: 4)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(Theme.body(16))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else {
                VStack(spacing: 10) {
                    ProgressView().tint(Theme.cyan).scaleEffect(1.3)
                    Text("Așteptăm scorul lui @\(duel.rivalHandle)…")
                        .font(Theme.display(22))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    private var title: String {
        switch outcome {
        case .won: return "AI CÂȘTIGAT!"
        case .lost: return "AI PIERDUT!"
        case .tie: return "EGALITATE!"
        }
    }

    private var subtitle: String {
        let diff = abs(vm.finalScore - rivalScore)
        switch outcome {
        case .won: return "L-ai bătut pe @\(duel.rivalHandle) cu \(Catalog.count(diff)) de puncte"
        case .lost: return "@\(duel.rivalHandle) a câștigat la \(Catalog.count(diff)) de puncte. Revanșa?"
        case .tie: return "Același scor. Doar o revanșă vă mai poate despărți."
        }
    }

    // MARK: Scoreboard

    private var scoreboard: some View {
        let top = max(vm.finalScore, rivalScore, 1)
        return VStack(spacing: 14) {
            scoreRow(label: "tu · @\(vm.handle)", score: vm.finalScore, share: Double(vm.finalScore) / Double(top),
                     color: Theme.pink, bold: true)
            scoreRow(label: "@\(duel.rivalHandle)", score: rivalScore, share: Double(rivalScore) / Double(top),
                     color: Theme.cyan, bold: false)
            Rectangle().fill(Theme.surfaceHigh).frame(height: 1)
            HStack {
                stat("\(vm.counts.perfect)", "PERFECT", Theme.perfectGreen)
                Spacer()
                stat("×\(vm.maxCombo)", "combo maxim", Theme.lime)
                Spacer()
                stat("\(Int((vm.accuracy * 100).rounded()))%", "precizie", .white)
                Spacer()
                stat(duel.rivalFinal.map { "×\($0.maxCombo)" } ?? "–", "combo @\(duel.rivalHandle.prefix(8))", Theme.cyan)
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.surface))
        .opacity(revealed ? 1 : 0.4)
    }

    private func scoreRow(label: String, score: Int, share: Double, color: Color, bold: Bool) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(Theme.body(16, weight: .heavy))
                    .foregroundStyle(bold ? .white : Theme.textSecondary)
                    .lineLimit(1)
                Spacer()
                Text(Catalog.count(score))
                    .font(Theme.display(28))
                    .monospacedDigit()
                    .foregroundStyle(color)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.surfaceHigh)
                    Capsule().fill(color)
                        .frame(width: geo.size.width * (revealed ? share : 0))
                        .shadow(color: color.opacity(0.6), radius: 8)
                }
            }
            .frame(height: 10)
            .animation(.spring(response: 0.9, dampingFraction: 0.8).delay(0.15), value: revealed)
        }
    }

    private func stat(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(Theme.display(22))
                .foregroundStyle(color)
            Text(label)
                .font(Theme.body(12, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
    }

    // MARK: Clip

    @ViewBuilder
    private var clipSection: some View {
        switch vm.exportState {
        case .idle, .running:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Facem clipul duelului…")
                        .font(Theme.display(20))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("\(Int((vm.exportProgress * 100).rounded()))%")
                        .font(Theme.body(16, weight: .heavy))
                        .monospacedDigit()
                        .foregroundStyle(Theme.cyan)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.12))
                        Capsule()
                            .fill(LinearGradient(colors: [Theme.cyan, Theme.pink], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(12, g.size.width * vm.exportProgress))
                            .shadow(color: Theme.pink.opacity(0.6), radius: 8)
                    }
                }
                .frame(height: 14)
                .animation(.easeOut(duration: 0.2), value: vm.exportProgress)
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))

        case .done(let url):
            VStack(spacing: 14) {
                ClipPlayerView(url: url)
                    .frame(maxWidth: 280)
                ShareLink(item: url) {
                    NeonButton(title: "Trimite pe TikTok / Stories", systemImage: "paperplane.fill", color: Theme.pink) {}
                        .label
                }
                .buttonStyle(.plain)
                photosButton
            }

        case .failed(let message):
            HStack(spacing: 12) {
                Image(systemName: "film.stack")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Theme.miss)
                Text(message)
                    .font(Theme.body(15))
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
        }
    }

    @ViewBuilder
    private var photosButton: some View {
        switch vm.photoSaveState {
        case .idle:
            NeonButton(title: "Salvează în Poze", systemImage: "square.and.arrow.down.fill", color: Theme.cyan, filled: false) {
                vm.saveToPhotos()
            }
        case .saving:
            NeonButton(title: "Salvăm…", systemImage: "hourglass", color: Theme.cyan, filled: false) {}
                .disabled(true)
        case .saved:
            NeonButton(title: "Salvat în Poze", systemImage: "checkmark.circle.fill", color: Theme.lime, filled: false) {}
                .disabled(true)
        case .failed(let message):
            VStack(spacing: 6) {
                NeonButton(title: "Încearcă din nou", systemImage: "square.and.arrow.down.fill", color: Theme.cyan, filled: false) {
                    vm.saveToPhotos()
                }
                Text(message)
                    .font(Theme.body(13))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: 12) {
            Button { duel.rematch() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.fill")
                    Text(duel.rivalLeft ? "@\(duel.rivalHandle) a plecat" : "Revanșă?")
                }
                .font(Theme.body(19, weight: .black))
                .foregroundStyle(duel.rivalLeft ? Theme.textSecondary : .black)
                .frame(maxWidth: .infinity)
                .frame(height: 58)
                .background(Capsule().fill(duel.rivalLeft ? Theme.surfaceHigh : Theme.cyan))
                .shadow(color: Theme.cyan.opacity(duel.rivalLeft ? 0 : 0.6), radius: 18)
            }
            .buttonStyle(HomeCardPressStyle())
            .disabled(duel.rivalLeft || !decided)

            Button("Înapoi acasă", action: onDone)
                .font(Theme.body(16, weight: .heavy))
                .foregroundStyle(Theme.textSecondary)
                .frame(height: 44)
        }
    }
}

/// Short burst of confetti from the top for the winner.
private struct ConfettiBurst: View {
    let start: Date
    private static let colors: [Color] = [Theme.pink, Theme.cyan, Theme.lime, Theme.gold, .white]

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSince(start)
            Canvas { ctx, size in
                guard t < 3.2 else { return }
                var rng = SeededRandom(seed: 0xB0_7E1E)
                for i in 0..<70 {
                    let x0 = rng.next() * size.width
                    let vy = 160 + rng.next() * 260
                    let vx = (rng.next() - 0.5) * 160
                    let spin = (rng.next() - 0.5) * 12
                    let delay = rng.next() * 0.4
                    let u = max(0, t - delay)
                    let x = x0 + vx * u
                    let y = -20 + vy * u + 120 * u * u
                    let w: CGFloat = 7 + rng.next() * 5
                    let fade = max(0, 1 - max(0, t - 2.2))
                    var c = ctx
                    c.opacity = fade
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .radians(spin * u))
                    c.fill(Path(roundedRect: CGRect(x: -w / 2, y: -w, width: w, height: w * 2), cornerRadius: 2),
                           with: .color(Self.colors[i % Self.colors.count]))
                }
            }
        }
    }
}
