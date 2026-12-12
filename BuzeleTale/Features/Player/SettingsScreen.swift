import SwiftUI

/// Setări: account, privacy, game, connected services, sign-out.
struct SettingsScreen: View {
    @Environment(AuthSession.self) private var auth
    @AppStorage("settings.takesPublicByDefault") private var publicByDefault = true
    @AppStorage("settings.ghost") private var ghost = true
    @AppStorage("settings.haptics") private var haptics = true
    @AppStorage("settings.notifyChallenges") private var notifyChallenges = true
    @AppStorage("settings.spotify") private var spotifyLinked = false
    @State private var showRename = false
    @State private var handle = Services.profile.handle
    @State private var toast: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Setări")
                    .font(Theme.display(38))
                    .foregroundStyle(Theme.textPrimary)

                group("CONT") {
                    button("person.fill", "Numele tău", value: handle.map(HomeFormat.handle) ?? "–") { showRename = true }
                    divider
                    info("link", "Conectat cu", value: auth.provider?.title ?? "–")
                }

                group("CONFIDENȚIALITATE") {
                    toggle("globe", "Dublele noi sunt publice", $publicByDefault)
                    divider
                    info("lock.fill", "Exersările", value: "mereu private")
                }

                group("JOC") {
                    toggle("person.2.wave.2.fill", "Fantoma liderului în dublă", $ghost)
                    divider
                    toggle("iphone.radiowaves.left.and.right", "Vibrații", $haptics)
                    divider
                    toggle("bell.fill", "Anunță-mă la provocări", $notifyChallenges)
                }

                group("SERVICII CONECTATE") {
                    HStack(spacing: 12) {
                        Image(systemName: "waveform")
                            .font(.system(size: 13, weight: .black))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Color(hex: "#1DB954")))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Spotify")
                                .font(Theme.body(16, weight: .heavy))
                                .foregroundStyle(Theme.textPrimary)
                            Text(spotifyLinked ? "Piesele tale de top apar primele" : "Recomandări din ce asculți")
                                .font(Theme.body(12, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Button(spotifyLinked ? "Conectat" : "Conectează") {
                            withAnimation { spotifyLinked.toggle() }
                            if spotifyLinked { toast = "Spotify conectat" }
                        }
                        .font(Theme.body(14, weight: .black))
                        .foregroundStyle(spotifyLinked ? Theme.textPrimary : .black)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(Capsule().fill(spotifyLinked ? Theme.surfaceHigh : Color(hex: "#1DB954")))
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 64)
                }

                Button(role: .destructive) { auth.signOut() } label: {
                    Text("Deconectează-te")
                        .font(Theme.body(17, weight: .black))
                        .foregroundStyle(Theme.miss)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.miss.opacity(0.12)))
                }
                .buttonStyle(HomeCardPressStyle())

                Text("BuzeleTale · HACKSTAGE 2026 · date de test\nNumele artiștilor, piesele și serviciile aparțin deținătorilor lor.")
                    .font(Theme.body(12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .tabBarInset()
        .toast($toast)
        .sheet(isPresented: $showRename) {
            HandleSheet(initial: handle) { newHandle in
                Services.profile.handle = newHandle
                handle = Services.profile.handle
                showRename = false
            }
            .presentationDetents([.large])
            .presentationBackground(Theme.background)
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.surfaceHigh).frame(height: 1).padding(.leading, 58)
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(Theme.body(12, weight: .black))
                .tracking(1.4)
                .foregroundStyle(Theme.textSecondary)
            VStack(spacing: 0) { content() }
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(Theme.pink)
            .frame(width: 30)
    }

    private func info(_ i: String, _ title: String, value: String) -> some View {
        HStack(spacing: 12) {
            icon(i)
            Text(title).font(Theme.body(16, weight: .heavy)).foregroundStyle(Theme.textPrimary)
            Spacer()
            Text(value).font(Theme.body(15, weight: .bold)).foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
    }

    private func button(_ i: String, _ title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon(i)
                Text(title).font(Theme.body(16, weight: .heavy)).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(value).font(Theme.body(15, weight: .bold)).foregroundStyle(Theme.textSecondary)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .black)).foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggle(_ i: String, _ title: String, _ value: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            icon(i)
            Toggle(title, isOn: value)
                .font(Theme.body(16, weight: .heavy))
                .foregroundStyle(Theme.textPrimary)
                .tint(Theme.pink)
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
    }
}
