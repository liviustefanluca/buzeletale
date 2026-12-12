import SwiftUI

/// Mock sign-in: TikTok, Google or Meta only. Everything succeeds. The first time, the player
/// picks an @handle before Home; after that a provider tap goes straight to the welcome burst.
/// Only an invalid handle is refused, so the demo can never get stuck here.
struct AuthView: View {
    private enum Step: Equatable {
        case providers
        case pickHandle(AuthSession.Account)
    }
    private enum Busy: Equatable { case provider(AuthSession.Provider), claim }

    @Environment(AuthSession.self) private var auth

    @State private var step: Step = .providers
    @State private var handle = ""
    @State private var busy: Busy?
    @State private var invalid = false
    @State private var shakes: CGFloat = 0
    @State private var errorCount = 0
    @State private var successCount = 0
    @State private var welcomeHandle: String?
    @State private var signedInWith: AuthSession.Provider = .tiktok
    @State private var appeared = false
    @FocusState private var handleFocused: Bool

    var body: some View {
        ZStack {
            AuthBackdrop()

            ScrollView {
                VStack(spacing: 0) {
                    switch step {
                    case .providers:
                        providersStep
                            .transition(.asymmetric(insertion: .move(edge: .leading).combined(with: .opacity),
                                                    removal: .move(edge: .leading).combined(with: .opacity)))
                    case .pickHandle(let account):
                        pickHandleStep(account)
                            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                    removal: .move(edge: .trailing).combined(with: .opacity)))
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)

            if let welcomeHandle {
                WelcomeBurst(handle: welcomeHandle) {
                    auth.complete(provider: signedInWith)
                }
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .sensoryFeedback(.error, trigger: errorCount)
        .sensoryFeedback(.success, trigger: successCount)
        .sensoryFeedback(.impact(weight: .light), trigger: busy)
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) { appeared = true }
        }
        .onChange(of: handle) { invalid = false }
    }

    // MARK: Step 1: providers

    private var providersStep: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                IdleLips()
                    .frame(width: 150)
                    .padding(.bottom, 6)
                Text("BuzeleTale")
                    .font(Theme.display(48))
                    .foregroundStyle(Theme.pink)
                    .shadow(color: Theme.pink.opacity(0.7), radius: 16)
                Text("Un tap și ești pe scenă. Fără parole.")
                    .font(Theme.body(18, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 72)
            .padding(.bottom, 48)
            .entrance(appeared, delay: 0)

            VStack(spacing: 12) {
                ForEach(Array(AuthSession.Provider.allCases.enumerated()), id: \.element) { i, p in
                    ProviderButton(provider: p, isBusy: busy == .provider(p)) { signIn(with: p) }
                        .entrance(appeared, delay: 0.1 + Double(i) * 0.06)
                }
            }
            .disabled(busy != nil)

            VStack(spacing: 6) {
                Text("Prima dată aici? Îți alegi @-ul după.")
                    .font(Theme.body(14, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                Text("Continuând, ești de acord cu Termenii și Confidențialitatea.")
                    .font(Theme.body(12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary.opacity(0.6))
            }
            .multilineTextAlignment(.center)
            .padding(.top, 22)
            .entrance(appeared, delay: 0.32)
        }
    }

    // MARK: Step 2: pick a handle (first sign-in only)

    private func pickHandleStep(_ account: AuthSession.Account) -> some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                IdleLips()
                    .frame(width: 96)
                Text("Alege-ți @-ul")
                    .font(Theme.display(40))
                    .foregroundStyle(Theme.pink)
                    .shadow(color: Theme.pink.opacity(0.7), radius: 16)
                Text("Cum să te strige clasamentul?")
                    .font(Theme.body(17, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.top, 48)
            .padding(.bottom, 8)

            connectedChip(account)

            VStack(alignment: .leading, spacing: 6) {
                NeonField(icon: "person.fill", placeholder: "handle", text: $handle, prefix: "@",
                          isInvalid: invalid || handleHint != nil,
                          keyboard: .asciiCapable, focused: handleFocused)
                    .focused($handleFocused)
                    .submitLabel(.go)
                    .onSubmit(claim)
                    .modifier(ShakeEffect(animatableData: shakes))
                Text(handleHint ?? "Apare în clasament și pe videoclipul cu scorul.")
                    .font(Theme.body(13, weight: .medium))
                    .foregroundStyle(handleHint == nil ? Theme.textSecondary : Theme.miss)
                    .padding(.leading, 6)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Libere acum")
                    .font(Theme.body(13, weight: .heavy))
                    .foregroundStyle(Theme.textSecondary)
                HStack(spacing: 8) {
                    ForEach(account.suggestions, id: \.self) { s in
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { handle = s }
                        } label: {
                            Text(HomeFormat.handle(s))
                                .font(Theme.body(14, weight: .heavy))
                                .lineLimit(1)
                                .foregroundStyle(LocalProfile.normalize(handle) == s ? .black : Theme.textPrimary)
                                .padding(.horizontal, 12)
                                .frame(height: 34)
                                .background(Capsule().fill(LocalProfile.normalize(handle) == s ? Theme.lime : Theme.surfaceHigh))
                        }
                        .buttonStyle(HomeCardPressStyle())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: claim) {
                ZStack {
                    Text("Gata, intră")
                        .opacity(busy == .claim ? 0 : 1)
                    if busy == .claim {
                        LipsSpinner()
                            .frame(width: 58)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
            .buttonStyle(HomePrimaryButtonStyle())
            .disabled(busy != nil)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: busy)
            .padding(.top, 4)

            Button("Altă metodă") {
                handleFocused = false
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { step = .providers }
            }
            .font(Theme.body(15, weight: .bold))
            .foregroundStyle(Theme.cyan)
            .disabled(busy != nil)
        }
    }

    private func connectedChip(_ account: AuthSession.Account) -> some View {
        HStack(spacing: 12) {
            Text(String(account.displayName.prefix(1)))
                .font(Theme.display(18))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Circle().fill(LinearGradient(colors: [Theme.pink, Color(hex: "#6A0026")],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing)))
            VStack(alignment: .leading, spacing: 1) {
                Text(account.displayName)
                    .font(Theme.body(16, weight: .heavy))
                    .foregroundStyle(Theme.textPrimary)
                Text("Conectat cu \(account.provider.title)")
                    .font(Theme.body(13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Theme.lime)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.surfaceHigh, lineWidth: 1))
    }

    // MARK: Actions

    private var handleHint: String? {
        let n = LocalProfile.normalize(handle)
        if n.isEmpty { return nil }
        if n.count < 2 { return "Minim 2 caractere." }
        if n.count > 24 { return "Maxim 24 de caractere." }
        if !LocalProfile.isValid(handle) { return "Doar litere, cifre, punct și _." }
        return nil
    }

    private func signIn(with p: AuthSession.Provider) {
        guard busy == nil else { return }
        busy = .provider(p)
        signedInWith = p
        Task {
            let result = await auth.signIn(with: p)
            busy = nil
            if let existing = result.handle {
                welcome(existing)
            } else {
                handle = result.account.suggestions.first ?? ""
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                    step = .pickHandle(result.account)
                }
            }
        }
    }

    private func claim() {
        guard busy == nil else { return }
        guard LocalProfile.isValid(handle) else {
            invalid = true
            errorCount += 1
            withAnimation(.linear(duration: 0.45)) { shakes += 1 }
            return
        }
        handleFocused = false
        busy = .claim
        Task {
            let h = await auth.claim(handle: LocalProfile.normalize(handle))
            busy = nil
            welcome(h)
        }
    }

    private func welcome(_ h: String) {
        successCount += 1
        withAnimation(.easeOut(duration: 0.25)) { welcomeHandle = h }
    }
}

private extension View {
    /// Staggered rise-in on first appearance.
    func entrance(_ shown: Bool, delay: Double) -> some View {
        self
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 28)
            .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(delay), value: shown)
    }
}

#Preview {
    AuthView()
        .environment(AuthSession())
        .preferredColorScheme(.dark)
}
