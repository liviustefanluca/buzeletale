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

/// Square neon cover tile: gradient from the song's color, lips glyph and the title's initial,
/// or the song's background photo and artist logo when the manifest names them.
struct HomeCoverTile: View {
    let song: Song
    var size: CGFloat = 84
    var corner: CGFloat = 22

    private var color: Color { Color(hex: song.coverHex) }

    var body: some View {
        SongCoverArt(song: song, glyphSize: size * 0.38, initialSize: size * 0.62,
                     logoSize: size * 0.7, glow: size * 0.12,
                     glyphOffset: CGSize(width: -size * 0.08, height: -size * 0.06))
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .stroke(color.opacity(0.6), lineWidth: 1)
            )
            .shadow(color: color.opacity(0.35), radius: 14)
    }
}

/// Cover art that fills its frame: background photo (or the neon gradient) with the logo
/// (or the lips glyph and the title's initial) on top. The caller sets the frame and clip.
struct SongCoverArt: View {
    let song: Song
    var glyphSize: CGFloat
    var initialSize: CGFloat
    var logoSize: CGFloat
    var glow: CGFloat
    var glyphOffset: CGSize = .zero

    private var color: Color { Color(hex: song.coverHex) }

    var body: some View {
        ZStack {
            if let bg = SongArtworkCache.image(song.backgroundURL) {
                Color.black
                    .overlay(Image(uiImage: bg).resizable().scaledToFill())
                    .clipped()
                LinearGradient(colors: [color.opacity(0.22), .clear, .black.opacity(0.45)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            } else {
                LinearGradient(colors: [color, color.opacity(0.35), Color.black],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }

            if let logo = SongArtworkCache.image(song.logoURL) {
                Image(uiImage: logo)
                    .resizable()
                    .scaledToFill()
                    .frame(width: logoSize, height: logoSize)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(.white.opacity(0.85), lineWidth: max(1, logoSize * 0.02)))
                    .shadow(color: color, radius: glow)
            } else {
                Text(song.title.first.map { String($0).uppercased() } ?? "♪")
                    .font(Theme.display(initialSize))
                    .foregroundStyle(.white.opacity(song.backgroundURL == nil ? 0.18 : 0.12))
                    .offset(x: initialSize * 0.29, y: initialSize * 0.19)
                Image(systemName: "mouth.fill")
                    .font(.system(size: glyphSize, weight: .black))
                    .foregroundStyle(.white)
                    .shadow(color: color, radius: glow)
                    .offset(glyphOffset)
            }
        }
    }
}

/// Decoded cover images, kept so list scrolling does not re-read files.
enum SongArtworkCache {
    private static let cache = NSCache<NSURL, UIImage>()

    static func image(_ url: URL?) -> UIImage? {
        guard let url else { return nil }
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        guard let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(img, forKey: url as NSURL)
        return img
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
