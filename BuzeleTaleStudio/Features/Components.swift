import SwiftUI

struct CoverArt: View {
    let release: Release
    var size: CGFloat = 30
    var radius: CGFloat = 8
    var showLabel = false

    var body: some View {
        if let img = StudioSession.shared.covers[release.id] ?? LicensedMedia.cover(for: release.id) {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            gradient
        }
    }

    private var gradient: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: [release.art.top, release.art.bottom],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay(alignment: .bottomLeading) {
                if showLabel {
                    Text(release.art.label.isEmpty ? initials(release.title) : release.art.label)
                        .font(ST.font(size > 60 ? 15 : 12, .black))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(size > 60 ? 8 : 6)
                }
            }
    }

    private func initials(_ s: String) -> String {
        s.uppercased()
    }
}

/// Round artist photo (profile photo, else the label's photo, else initials).
struct ArtistPhoto: View {
    var size: CGFloat = 44

    var body: some View {
        if let img = StudioSession.shared.artistPhoto {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(Circle().stroke(.white.opacity(0.1), lineWidth: 1))
        } else {
            Circle()
                .fill(LinearGradient(colors: [ST.pink, Color(hex: "#6A0026")], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: size, height: size)
                .overlay(Text(Catalog.artist.initials).font(ST.font(size * 0.34, .black)).foregroundStyle(.white))
        }
    }
}

struct FanAvatar: View {
    let fan: Fan
    var size: CGFloat = 36

    var body: some View {
        Circle()
            .fill(LinearGradient(colors: [fan.colors.0, fan.colors.1],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var valueColor: Color = ST.text
    let foot: String
    var footColor: Color = ST.muted

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(ST.font(13, .bold)).foregroundStyle(ST.muted)
            Text(value)
                .font(ST.font(26, .black))
                .foregroundStyle(valueColor)
                .contentTransition(.numericText())
            Text(foot).font(ST.font(12, .heavy)).foregroundStyle(footColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(ST.surface))
    }
}

struct SectionTitle: View {
    let title: String
    var trailing: String? = nil
    var trailingColor: Color = ST.muted
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(ST.font(20, .black)).foregroundStyle(ST.text)
            Spacer(minLength: 8)
            if let trailing {
                if let action {
                    Button(trailing, action: action)
                        .font(ST.font(14, .heavy))
                        .foregroundStyle(trailingColor)
                        .buttonStyle(.plain)
                } else {
                    Text(trailing).font(ST.font(13, .bold)).foregroundStyle(trailingColor)
                }
            }
        }
    }
}

struct ProgressLine: View {
    let fraction: Double
    var color: Color = ST.pink
    var height: CGFloat = 6
    var glow = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(ST.surfaceHigh)
                Capsule()
                    .fill(color)
                    .frame(width: max(height, geo.size.width * min(1, max(0, fraction))))
                    .shadow(color: glow ? color.opacity(0.8) : .clear, radius: 4)
            }
        }
        .frame(height: height)
    }
}

struct BackButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(ST.surfaceHigh))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Înapoi")
    }
}

/// "Poem" + muted " feat. Irina Rimes"
func songTitle(_ s: Song, size: CGFloat = 17) -> Text {
    if let feat = s.feat {
        return Text("\(Text(s.title).foregroundStyle(ST.text))\(Text("  feat. \(feat)").font(ST.font(size - 4, .bold)).foregroundStyle(ST.muted))")
    }
    return Text(s.title).foregroundStyle(ST.text)
}
