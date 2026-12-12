import SwiftUI

struct SongInsightsView: View {
    @Environment(StudioSession.self) private var session
    let song: Song

    var body: some View {
        let lines = Catalog.lines(for: song)
        let hist = Catalog.histogram(for: song)
        let peak = hist.indices.max { hist[$0] < hist[$1] } ?? 7
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                BackButton()
                header
                if !song.isLive { stats }
                if song.isLive {
                    liveBanner
                    lyricLines(lines)
                } else {
                    distribution(hist, peak: peak)
                    topTakes
                }
            }
            .padding(.horizontal, ST.gutter)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(ST.stage.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private var header: some View {
        HStack(spacing: 14) {
            CoverArt(release: song.release, size: 76, radius: 18, showLabel: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).font(ST.font(26, .black)).tracking(-0.5).foregroundStyle(ST.text)
                    .lineLimit(2).minimumScaleFactor(0.8)
                if let feat = song.feat {
                    Text("The Motans feat. \(feat)").font(ST.font(14, .heavy)).foregroundStyle(ST.text.opacity(0.85))
                }
                Text("\(song.release.title) · în aplicație din \(song.addedToApp)")
                    .font(ST.font(14, .bold)).foregroundStyle(ST.muted)
                if let yt = song.youtube {
                    Label(yt, systemImage: "play.rectangle.fill")
                        .font(ST.font(12, .bold)).foregroundStyle(ST.dim)
                        .padding(.top, 2)
                }
            }
        }
    }

    private var stats: some View {
        HStack(spacing: 0) {
            stat(song.takes.ro, "duble", ST.text)
            stat(song.practice.ro, "exersări", ST.cyan)
            stat(song.avgScore.ro, "scor mediu", ST.scoreColor(song.avgScore))
            stat(song.shares.ro, "distribuite", ST.text)
        }
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(ST.surface))
    }

    private func stat(_ v: String, _ l: String, _ c: Color) -> some View {
        VStack(spacing: 2) {
            Text(v).font(ST.font(20, .black)).foregroundStyle(c)
            Text(l).font(ST.font(12, .bold)).foregroundStyle(ST.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private var liveBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 20, weight: .bold)).foregroundStyle(ST.lime)
            VStack(alignment: .leading, spacing: 2) {
                Text("Live de azi").font(ST.font(16, .black)).foregroundStyle(ST.text)
                Text("Statisticile apar după primele duble ale fanilor.")
                    .font(ST.font(13, .semibold)).foregroundStyle(ST.muted)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(ST.lime.opacity(0.1)))
    }

    private func lyricLines(_ lines: [LineSync]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Versuri în snippet", trailing: "\(lines.count) versuri")
            ForEach(lines) { l in
                HStack(spacing: 10) {
                    Text(l.time).font(ST.font(12, .bold)).foregroundStyle(ST.dim)
                        .frame(width: 36, alignment: .leading)
                    Text(l.short).font(ST.font(15, .heavy)).foregroundStyle(ST.text)
                }
            }
        }
    }

    private func distribution(_ hist: [Double], peak: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Cum se distribuie scorurile").font(ST.font(17, .black)).foregroundStyle(ST.text)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(hist.indices, id: \.self) { i in
                    let color: Color = i == peak ? ST.lime
                        : i == 9 ? ST.gold
                        : abs(i - peak) == 1 ? ST.lineHigh : ST.line
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(color)
                        .frame(height: i == 9 ? 5 : max(6, 90 * hist[i]))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 90)
            HStack {
                Text("0").foregroundStyle(ST.dim)
                Spacer()
                Text("cei mai mulți: \(peak)–\(peak + 1) mii").foregroundStyle(ST.lime)
                Spacer()
                Text("10.000").foregroundStyle(ST.gold)
            }
            .font(ST.font(12, .bold))
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ST.surface))
    }

    private var topTakes: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Cele mai bune duble publice")
            HStack(spacing: 8) {
                ForEach(Catalog.topTakes(for: song)) { t in
                    let done = session.reposted.contains(t.id)
                    VStack(alignment: .leading, spacing: 6) {
                        Spacer()
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .black))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(maxWidth: .infinity, alignment: .center)
                        Spacer()
                        Text(t.score.ro).font(ST.font(16, .black)).foregroundStyle(.white)
                        Text(t.fan.handle).font(ST.font(11, .bold)).foregroundStyle(.white.opacity(0.9))
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Button {
                            withAnimation(.snappy) {
                                if done { session.reposted.remove(t.id) } else { session.reposted.insert(t.id) }
                            }
                        } label: {
                            Text(done ? "Repostat ✓" : "Repostează")
                                .font(ST.font(12, .black))
                                .foregroundStyle(done ? ST.lime : ST.cyan)
                                .frame(maxWidth: .infinity)
                                .frame(height: 28)
                                .background(Capsule().fill(.black.opacity(0.5)))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity)
                    .frame(height: 150)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(LinearGradient(colors: [t.colors.0, t.colors.1], startPoint: .top, endPoint: .bottom))
                    )
                }
            }
        }
    }
}
