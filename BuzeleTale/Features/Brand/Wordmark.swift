import SwiftUI

/// Static BUZELETALE wordmark, matching the splash: "BUZELE" white, "TALE" pink, pink neon glow.
/// The splash animates the same letters one by one (see `SplashView.letter`).
struct Wordmark: View {
    var size: CGFloat = 30

    var body: some View {
        (Text("BUZELE").foregroundStyle(.white) + Text("TALE").foregroundStyle(Theme.pink))
            .font(Theme.display(size))
            .shadow(color: Theme.pink.opacity(0.6), radius: 14)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityLabel("BuzeleTale")
    }
}

/// Small "by GLOBAL RECORDS" mark with the label's own logo (white PNG from globalrecords.com).
/// The logo lives in Resources/Brand/Licensed (gitignored, label permission for the event);
/// without it the mark falls back to plain text.
struct LabelMark: View {
    /// Height of the logo; the "by" text scales with it.
    var height: CGFloat = 11

    private static let logo: UIImage? = Bundle.main.url(forResource: "global-records-logo", withExtension: "png")
        .flatMap { UIImage(contentsOfFile: $0.path) }

    var body: some View {
        HStack(spacing: height * 0.45) {
            Text("by")
                .font(Theme.body(min(height * 0.8, 16), weight: .bold))
                .foregroundStyle(Theme.textSecondary)
            if let logo = Self.logo {
                Image(uiImage: logo)
                    .resizable()
                    .scaledToFit()
                    .frame(height: height)
            } else {
                Text("GLOBAL RECORDS")
                    .font(Theme.body(height * 1.05, weight: .black))
                    .tracking(height * 0.12)
                    .foregroundStyle(.white)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("by Global Records")
    }
}
