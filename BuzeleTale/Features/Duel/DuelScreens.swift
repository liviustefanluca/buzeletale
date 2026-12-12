import SwiftUI

/// Everything a duel shows, in one full-screen cover: pick, wait, incoming challenge, the battle itself, errors.
struct DuelRootView: View {
    @ObservedObject var duel: DuelSession

    var body: some View {
        ZStack {
            switch duel.stage {
            case .idle:
                Color.clear
            case .picking:
                ChallengePicker(duel: duel)
                    .transition(.opacity)
            case .inviting:
                WaitingForRivalView(duel: duel)
                    .transition(.zoomBlur(scale: 1.1))
            case .incoming:
                IncomingChallengeView(duel: duel)
                    .transition(.zoomBlur(scale: 1.1))
            case .battle:
                if let song = duel.song {
                    TakeFlowView(song: song, mode: .battle, duel: duel) { duel.leave() }
                        .id(duel.run)
                        .transition(.zoomBlur(scale: 0.9))
                } else {
                    DuelErrorView(message: "Melodia duelului nu e pe telefon.") { duel.dismissFailure() }
                }
            case .failed(let message):
                DuelErrorView(message: message) { duel.dismissFailure() }
                    .transition(.zoomBlur(scale: 1.1))
            }
        }
        .animation(.spring(response: 0.55, dampingFraction: 0.86), value: duel.stage)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Pick a nearby player and a song (Paper B2)

struct ChallengePicker: View {
    @ObservedObject var duel: DuelSession
    @State private var selected: String?
    @State private var songId: String?
    @State private var appeared = false

    private var songs: [Song] { Services.library?.allSongs() ?? [] }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(appeared ? 0.72 : 0)
                .ignoresSafeArea()
                .onTapGesture { duel.closeChallenge() }

            VStack(alignment: .leading, spacing: 20) {
                Capsule().fill(Theme.surfaceHigh).frame(width: 40, height: 5).frame(maxWidth: .infinity)

                VStack(spacing: 6) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 26, weight: .black))
                        .foregroundStyle(.black)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(Theme.lime))
                        .shadow(color: Theme.lime.opacity(0.7), radius: 16)
                    Text("Duel față în față")
                        .font(Theme.display(28))
                        .foregroundStyle(.white)
                    Text("Un refren, în același timp. Câștigă buzele mai sincronizate.")
                        .font(Theme.body(15))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)

                section("Aproape de tine") {
                    if duel.nearby.isEmpty {
                        HStack(spacing: 12) {
                            ProgressView().tint(Theme.cyan)
                            Text("Căutăm jucători în apropiere…")
                                .font(Theme.body(15, weight: .bold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surfaceHigh))
                    } else {
                        ForEach(duel.nearby) { p in
                            row(title: "@\(p.handle)", subtitle: "lângă tine · gata de duel",
                                isOn: selected == p.id, accent: Theme.cyan) {
                                Avatar(text: p.handle, colors: [Theme.cyan, Color(hex: "#0B4A66")], size: 44)
                            } action: { selected = p.id }
                        }
                    }
                }

                section("Alege refrenul") {
                    ForEach(songs) { s in
                        row(title: s.title, subtitle: s.artist, isOn: songId == s.id, accent: Theme.pink) {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(LinearGradient(colors: [Color(hex: s.coverHex), .black],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 44, height: 44)
                        } action: { songId = s.id }
                    }
                }

                let ready = selectedPlayer != nil && songId != nil
                Button {
                    guard let p = selectedPlayer, let songId else { return }
                    duel.challenge(p, songId: songId)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "bolt.fill")
                        Text("Trimite provocarea")
                    }
                    .font(Theme.body(19, weight: .black))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(Capsule().fill(Theme.pink.opacity(ready ? 1 : 0.35)))
                    .shadow(color: Theme.pink.opacity(ready ? 0.6 : 0), radius: 18)
                }
                .buttonStyle(HomeCardPressStyle())
                .disabled(!ready)
                .sensoryFeedback(.impact(weight: .heavy), trigger: duel.stage)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous)
                    .fill(Theme.surface)
                    .shadow(color: Theme.pink.opacity(0.25), radius: 40, y: -10)
                    .ignoresSafeArea(edges: .bottom)
            )
            .offset(y: appeared ? 0 : 700)
        }
        .onAppear {
            // Valuri Mari stays the default pick: it is the rehearsed demo song.
            if songId == nil { songId = (songs.first { $0.id == "valuri-mari" } ?? songs.first)?.id }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { appeared = true }
        }
        .onChange(of: duel.nearby) { _, nearby in
            if selected == nil || !nearby.contains(where: { $0.id == selected }) { selected = nearby.first?.id }
        }
        .onAppear { if selected == nil { selected = duel.nearby.first?.id } }
    }

    private var selectedPlayer: DuelSession.NearbyPlayer? {
        duel.nearby.first { $0.id == selected }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(Theme.body(12, weight: .heavy))
                .tracking(1.6)
                .foregroundStyle(Theme.textSecondary)
            content()
        }
    }

    private func row<Leading: View>(title: String, subtitle: String, isOn: Bool, accent: Color,
                                    @ViewBuilder leading: () -> Leading, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                leading()
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Theme.body(17, weight: .black))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(Theme.body(13, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                ZStack {
                    Circle().stroke(Theme.surfaceHigh.opacity(isOn ? 0 : 1), lineWidth: 2)
                    if isOn {
                        Circle().fill(accent)
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .black))
                            .foregroundStyle(.black)
                    }
                }
                .frame(width: 24, height: 24)
            }
            .padding(10)
            .padding(.trailing, 4)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surfaceHigh))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(accent.opacity(isOn ? 1 : 0), lineWidth: 2))
        }
        .buttonStyle(HomeCardPressStyle())
        .sensoryFeedback(.selection, trigger: isOn)
    }
}

// MARK: - Waiting for an answer (Paper B3)

struct WaitingForRivalView: View {
    @ObservedObject var duel: DuelSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            Circle()
                .fill(Theme.cyan.opacity(0.25))
                .frame(width: 360, height: 360)
                .blur(radius: 90)
                .offset(y: -80)

            VStack(spacing: 0) {
                HStack {
                    if duel.isInviter {
                        ExitButton { duel.cancelChallenge() }
                    }
                    Spacer()
                    if let song = duel.song {
                        HStack(spacing: 8) {
                            Circle().fill(Theme.pink).frame(width: 8, height: 8).shadow(color: Theme.pink, radius: 5)
                            Text("\(song.title) · refren")
                                .font(Theme.body(13, weight: .heavy))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(Capsule().fill(Theme.surfaceHigh))
                    }
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                }
                .padding(.horizontal, 20)

                Spacer()

                TimelineView(.animation(paused: reduceMotion)) { tl in
                    let elapsed = tl.date.timeIntervalSince(duel.inviteSentAt)
                    let left = max(0, DuelLink.inviteTimeout - elapsed)
                    let pulse = reduceMotion ? 0 : (elapsed.truncatingRemainder(dividingBy: 1.6)) / 1.6
                    ZStack {
                        ForEach(0..<2, id: \.self) { i in
                            let p = (pulse + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                            Circle()
                                .stroke(Theme.cyan.opacity(0.4 * (1 - p)), lineWidth: 1.5)
                                .frame(width: 200 + 140 * p, height: 200 + 140 * p)
                        }
                        Circle().stroke(Theme.surfaceHigh, lineWidth: 8).frame(width: 200, height: 200)
                        Circle()
                            .trim(from: 0, to: duel.isInviter && !duel.isConnecting ? left / DuelLink.inviteTimeout : 1)
                            .stroke(Theme.cyan, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 200, height: 200)
                            .shadow(color: Theme.cyan.opacity(0.8), radius: 10)
                        Avatar(text: duel.rivalHandle, colors: [Theme.cyan, Color(hex: "#0B4A66")], size: 156)
                            .shadow(color: Theme.cyan.opacity(0.5), radius: 30)
                        if duel.isInviter && !duel.isConnecting {
                            Text(String(format: "0:%02d", Int(left.rounded(.up))))
                                .font(Theme.display(17))
                                .monospacedDigit()
                                .foregroundStyle(.black)
                                .frame(width: 72, height: 34)
                                .background(Capsule().fill(Theme.cyan))
                                .overlay(Capsule().stroke(.black, lineWidth: 4))
                                .offset(y: 100)
                        }
                    }
                    .frame(width: 340, height: 340)
                }

                VStack(spacing: 10) {
                    Text(duel.isInviter && !duel.isConnecting ? "PROVOCARE TRIMISĂ" : "PROVOCARE ACCEPTATĂ")
                        .font(Theme.body(12, weight: .heavy))
                        .tracking(1.7)
                        .foregroundStyle(Theme.cyan)
                    Text(duel.isInviter && !duel.isConnecting ? "Îl chemăm pe\n@\(duel.rivalHandle)…" : "Intrăm în ring cu\n@\(duel.rivalHandle)…")
                        .font(Theme.display(32))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Text(duel.isInviter && !duel.isConnecting ? "Când acceptă, intrați direct în duel." : "Ne conectăm la telefonul lui.")
                        .font(Theme.body(15))
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(.top, 30)
                .padding(.horizontal, 32)

                Spacer()

                if duel.isInviter {
                    Button("Anulează provocarea") { duel.cancelChallenge() }
                        .font(Theme.body(16, weight: .heavy))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.bottom, 20)
                }
            }
            .padding(.top, 8)
        }
    }
}

// MARK: - Incoming challenge (Paper B4, in-app)

struct IncomingChallengeView: View {
    @ObservedObject var duel: DuelSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#0B2A3A"), .black, Color(hex: "#1A0612")], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()
                TimelineView(.animation(paused: reduceMotion)) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    let wobble = reduceMotion ? 0 : sin(t * 9) * 4 * max(0, sin(t * 1.6))
                    ZStack {
                        Avatar(text: duel.rivalHandle, colors: [Theme.pink, Color(hex: "#9E0038")], size: 150, ring: Theme.pink)
                            .rotationEffect(.degrees(wobble))
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 24, weight: .black))
                            .foregroundStyle(.black)
                            .frame(width: 52, height: 52)
                            .background(Circle().fill(Theme.lime))
                            .overlay(Circle().stroke(.black, lineWidth: 4))
                            .shadow(color: Theme.lime.opacity(0.8), radius: 14)
                            .offset(x: 58, y: 58)
                    }
                }
                .frame(height: 190)

                VStack(spacing: 10) {
                    Text("@\(duel.rivalHandle) te provoacă!")
                        .font(Theme.display(34))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.6)
                    if let song = duel.song {
                        Text("Duel față în față pe \(song.title).\nUn refren, în același timp.")
                            .font(Theme.body(16))
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.top, 34)
                .padding(.horizontal, 28)

                Spacer()

                HStack(spacing: 12) {
                    Button { duel.decline() } label: {
                        Text("Refuz")
                            .font(Theme.body(18, weight: .heavy))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 60)
                            .background(Capsule().fill(Theme.surfaceHigh))
                    }
                    .buttonStyle(HomeCardPressStyle())

                    Button { duel.accept() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "bolt.fill")
                            Text("Accept duelul")
                        }
                        .font(Theme.body(18, weight: .black))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 60)
                        .background(Capsule().fill(Theme.cyan))
                        .shadow(color: Theme.cyan.opacity(0.7), radius: 18)
                    }
                    .buttonStyle(HomeCardPressStyle())
                    .layoutPriority(1)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
    }
}

// MARK: - Error

struct DuelErrorView: View {
    let message: String
    let onBack: () -> Void

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 20) {
                Spacer()
                Image(systemName: "bolt.slash.fill")
                    .font(.system(size: 58, weight: .bold))
                    .foregroundStyle(Theme.miss)
                    .shadow(color: Theme.miss.opacity(0.6), radius: 18)
                Text("Duel anulat")
                    .font(Theme.display(36))
                    .foregroundStyle(.white)
                Text(message)
                    .font(Theme.body(17))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                Spacer()
                NeonButton(title: "Înapoi", color: Theme.pink, action: onBack)
            }
            .padding(24)
        }
    }
}
