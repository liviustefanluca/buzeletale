import SwiftUI

/// Formatting and small shared views for the Home and Song detail screens.
enum HomeFormat {
    private static let scoreFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "\u{00A0}"
        f.usesGroupingSeparator = true
        f.maximumFractionDigits = 0
        return f
    }()

    /// 8420 -> "8 420"
    static func score(_ value: Int) -> String {
        scoreFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func handle(_ raw: String) -> String {
        "@" + LocalProfile.normalize(raw)
    }

    static func percent(_ fraction: Double) -> String {
        "\(Int((max(0, min(1, fraction)) * 100).rounded()))%"
    }

    static func seconds(_ t: TimeInterval) -> String {
        "\(Int(t.rounded())) s"
    }

    static func date(_ d: Date) -> String {
        d.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "ro_RO")))
    }

    static func isMine(_ entryHandle: String, _ myHandle: String?) -> Bool {
        guard let myHandle else { return false }
        return LocalProfile.normalize(entryHandle).lowercased() == LocalProfile.normalize(myHandle).lowercased()
    }
}

/// Square neon cover tile: gradient from the song's color, lips glyph and the title's initial.
struct HomeCoverTile: View {
    let song: Song
    var size: CGFloat = 84
    var corner: CGFloat = 22

    private var color: Color { Color(hex: song.coverHex) }
    private var initial: String {
        song.title.first.map { String($0).uppercased() } ?? "♪"
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(LinearGradient(colors: [color, color.opacity(0.35), Color.black],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Text(initial)
                .font(Theme.display(size * 0.62))
                .foregroundStyle(.white.opacity(0.18))
                .offset(x: size * 0.18, y: size * 0.12)
            Image(systemName: "mouth.fill")
                .font(.system(size: size * 0.38, weight: .black))
                .foregroundStyle(.white)
                .shadow(color: color, radius: size * 0.12)
                .offset(x: -size * 0.08, y: -size * 0.06)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(color.opacity(0.6), lineWidth: 1)
        )
        .shadow(color: color.opacity(0.35), radius: 14)
    }
}

/// Small rounded capsule label, e.g. "REFERINȚĂ".
struct HomeBadge: View {
    let text: String
    var color: Color = Theme.cyan
    var systemImage: String?

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 10, weight: .heavy))
            }
            Text(text).font(Theme.body(11, weight: .heavy)).tracking(0.8)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(0.14)))
        .overlay(Capsule().stroke(color.opacity(0.5), lineWidth: 1))
    }
}

/// Section title in small tracked caps.
struct HomeSectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(Theme.body(13, weight: .heavy))
            .tracking(2)
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Rank badge: gold, silver, bronze for the top 3, plain number after.
struct HomeRankBadge: View {
    let rank: Int

    private var medal: Color? {
        switch rank {
        case 1: return Color(hex: "#FFD23D")
        case 2: return Color(hex: "#D7DEE8")
        case 3: return Color(hex: "#E58B4E")
        default: return nil
        }
    }

    var body: some View {
        ZStack {
            if let medal {
                Circle().fill(medal)
                    .shadow(color: medal.opacity(0.6), radius: 6)
                Text("\(rank)").font(Theme.display(16)).foregroundStyle(.black)
            } else {
                Circle().stroke(Theme.surfaceHigh, lineWidth: 2)
                Text("\(rank)").font(Theme.body(15, weight: .heavy)).foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(width: 34, height: 34)
    }
}

/// Big pink call to action with a glow.
struct HomePrimaryButtonStyle: ButtonStyle {
    var color: Color = Theme.pink

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.display(20))
            .tracking(0.5)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(color)
                    .shadow(color: color.opacity(configuration.isPressed ? 0.3 : 0.7), radius: configuration.isPressed ? 8 : 22)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Outlined secondary button.
struct HomeSecondaryButtonStyle: ButtonStyle {
    var color: Color = Theme.cyan

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.body(17, weight: .heavy))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(color.opacity(configuration.isPressed ? 0.2 : 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(color.opacity(0.6), lineWidth: 1.5)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}
