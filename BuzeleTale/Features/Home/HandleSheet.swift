import SwiftUI

/// Asks for the player's @handle (stand-in for TikTok Login Kit, which comes in v2).
struct HandleSheet: View {
    var initial: String?
    var onSave: (String) -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    private var normalized: String { LocalProfile.normalize(text) }
    private var isValid: Bool { LocalProfile.isValid(text) }
    private var hint: String? {
        if normalized.isEmpty { return nil }
        if normalized.count < 2 { return "Minim 2 caractere." }
        if normalized.count > 24 { return "Maxim 24 de caractere." }
        if !isValid { return "Doar litere, cifre, punct și _." }
        return nil
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 22) {
                Image(systemName: "mouth.fill")
                    .font(.system(size: 40, weight: .black))
                    .foregroundStyle(Theme.pink)
                    .shadow(color: Theme.pink.opacity(0.7), radius: 14)
                    .padding(.top, 8)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Cum te strigă pe TikTok?")
                        .font(Theme.display(30))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Numele tău apare în clasament și pe videoclipul cu scorul.")
                        .font(Theme.body(16, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 4) {
                        Text("@")
                            .font(Theme.display(24))
                            .foregroundStyle(Theme.pink)
                        TextField("", text: $text, prompt: Text("handle").foregroundStyle(Theme.textSecondary.opacity(0.6)))
                            .font(Theme.body(22, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.username)
                            .keyboardType(.asciiCapable)
                            .submitLabel(.done)
                            .focused($focused)
                            .onSubmit(save)
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 60)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(hint == nil ? (focused ? Theme.pink : Theme.surfaceHigh) : Theme.miss, lineWidth: 1.5)
                    )
                    Text(hint ?? "2–24 caractere: litere, cifre, punct și _.")
                        .font(Theme.body(13, weight: .medium))
                        .foregroundStyle(hint == nil ? Theme.textSecondary : Theme.miss)
                }

                Spacer(minLength: 8)

                // TikTok Login Kit is v2: shown, but not active.
                HStack(spacing: 10) {
                    Image(systemName: "music.note")
                        .font(.system(size: 17, weight: .black))
                    Text("Continuă cu TikTok")
                        .font(Theme.body(17, weight: .heavy))
                    HomeBadge(text: "ÎN CURÂND", color: Theme.textSecondary)
                }
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.surfaceHigh, lineWidth: 1))
                .opacity(0.6)
                .accessibilityLabel("Continuă cu TikTok, în curând")

                Button(action: save) {
                    Text("Continuă")
                }
                .buttonStyle(HomePrimaryButtonStyle())
                .disabled(!isValid)
                .opacity(isValid ? 1 : 0.4)
                .sensoryFeedback(.success, trigger: savedCount)
            }
            .padding(24)
        }
        .onAppear {
            text = initial ?? ""
            focused = true
        }
    }

    @State private var savedCount = 0

    private func save() {
        guard isValid else { return }
        savedCount += 1
        onSave(normalized)
    }
}
