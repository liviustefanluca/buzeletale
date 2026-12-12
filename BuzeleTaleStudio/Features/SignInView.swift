import SwiftUI

struct SignInView: View {
    @Environment(StudioSession.self) private var session
    @State private var email = "studio@themotans.demo"
    @State private var password = "demo-studio"
    @FocusState private var focus: Field?

    private enum Field { case email, password }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("💋")
                .font(.system(size: 72))
                .shadow(color: ST.pink.opacity(0.6), radius: 18)
                .padding(.top, 70)

            HStack(spacing: 12) {
                Text("BuzeleTale")
                    .font(ST.font(38, .black))
                    .tracking(-0.8)
                    .foregroundStyle(ST.text)
                Text("STUDIO")
                    .font(ST.font(13, .black))
                    .tracking(1.6)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(ST.cyan))
            }
            .padding(.top, 14)

            Text("Vezi cum îți cântă fanii piesele.\nPentru artiști și case de discuri.")
                .font(ST.font(17, .semibold))
                .foregroundStyle(ST.muted)
                .lineSpacing(3)
                .padding(.top, 12)

            VStack(spacing: 14) {
                field(icon: "envelope.fill", field: .email) {
                    TextField("", text: $email, prompt: Text("Email").foregroundStyle(ST.dim))
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                field(icon: "lock.fill", field: .password) {
                    SecureField("", text: $password, prompt: Text("Parolă").foregroundStyle(ST.dim))
                }
                Button {
                    focus = nil
                    session.signedIn = true
                } label: {
                    Text("Intră în Studio")
                        .font(ST.font(19, .black))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 60)
                        .background(Capsule().fill(ST.cyan))
                        .shadow(color: ST.cyan.opacity(0.45), radius: 18)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)

                Text("Ești artist și nu ai cont? \(Text("Cere acces").foregroundStyle(ST.cyan).fontWeight(.heavy))")
                    .font(ST.font(14, .bold))
                    .foregroundStyle(ST.muted)
                    .padding(.top, 6)
            }
            .padding(.top, 30)

            Spacer()

            Text("Aplicație separată de BuzeleTale pentru jucători")
                .font(ST.font(12, .bold))
                .foregroundStyle(ST.dim)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 12)
        }
        .padding(.horizontal, ST.gutter)
        .background {
            ZStack {
                ST.stage
                RadialGradient(colors: [Color(hex: "#0E3A44").opacity(0.9), .clear],
                               center: .init(x: 0.5, y: 0.05), startRadius: 0, endRadius: 520)
            }
            .ignoresSafeArea()
        }
        .onTapGesture { focus = nil }
    }

    private func field<Content: View>(icon: String, field: Field, @ViewBuilder content: () -> Content) -> some View {
        let on = focus == field
        return HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(on ? ST.cyan : ST.dim)
                .frame(width: 20)
            content()
                .font(ST.font(17, .heavy))
                .foregroundStyle(ST.text)
                .focused($focus, equals: field)
        }
        .padding(.horizontal, 18)
        .frame(height: 56)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ST.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(on ? ST.cyan : ST.line, lineWidth: on ? 1.5 : 1)
                .shadow(color: on ? ST.cyan.opacity(0.5) : .clear, radius: 8)
        )
        .contentShape(Rectangle())
        .onTapGesture { focus = field }
    }
}
