import SwiftUI

struct DashboardView: View {
    @Environment(StudioSession.self) private var session
    let openSong: (String) -> Void
    let openFans: () -> Void

    var body: some View {
        let o = Catalog.overview(session.period)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                hero(o)
                tiles(o)
                dailyChart
                topSongs
                HStack(alignment: .top, spacing: 8) {
                    citiesCard
                    ageCard
                }
                topFans
            }
            .padding(.horizontal, ST.gutter)
            .padding(.top, 8)
            .padding(.bottom, 120)
            .animation(.snappy, value: session.period)
        }
        .scrollIndicators(.hidden)
        .background {
            ZStack(alignment: .top) {
                ST.stage
                Ellipse()
                    .fill(ST.pink.opacity(0.32))
                    .frame(width: 360, height: 300)
                    .blur(radius: 110)
                    .offset(x: 120, y: -140)
            }
            .ignoresSafeArea()
        }
    }

    // MARK: Header

    private var header: some View {
        @Bindable var session = session
        return HStack(spacing: 12) {
            ArtistPhoto(size: 44)
            VStack(alignment: .leading, spacing: 0) {
                Text("STUDIO ARTIST").font(ST.font(12, .black)).tracking(1.2).foregroundStyle(ST.cyan)
                Text(session.profile.displayName).font(ST.font(18, .black)).foregroundStyle(ST.text)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            Menu {
                Picker("Perioadă", selection: $session.period) {
                    ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(session.period.rawValue).font(ST.font(14, .heavy)).lineLimit(1).fixedSize()
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .black))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Capsule().fill(ST.surfaceHigh))
            }
        }
    }

    private func hero(_ o: Overview) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Duble jucate pe piesele tale").font(ST.font(15, .bold)).foregroundStyle(ST.muted)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(o.plays.ro)
                    .font(ST.font(56, .black))
                    .tracking(-1.7)
                    .foregroundStyle(ST.text)
                    .contentTransition(.numericText())
                if o.playsTrend != 0 {
                    Text(o.playsTrend.trend)
                        .font(ST.font(14, .black))
                        .foregroundStyle(ST.lime)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Capsule().fill(ST.lime.opacity(0.14)))
                }
            }
        }
    }

    private func tiles(_ o: Overview) -> some View {
        let all = session.period == .all
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                StatTile(title: "Jucători unici", value: o.players.ro,
                         foot: all ? "din mar 2025" : o.playersTrend.trend,
                         footColor: all ? ST.muted : ST.lime)
                StatTile(title: "Scor mediu", value: o.avgScore.ro, valueColor: ST.lime,
                         foot: all ? "din 10.000" : o.scoreTrend.trend, footColor: all ? ST.muted : ST.lime)
            }
            HStack(spacing: 8) {
                StatTile(title: "Clipuri distribuite", value: o.shares.ro, foot: "\(o.sharePct)% din duble")
                StatTile(title: "Revin a doua zi", value: "\(o.comeBack)%", foot: o.comeBackTrend.trend,
                         footColor: o.comeBackTrend < 0 ? ST.miss : ST.lime)
            }
        }
    }

    // MARK: Chart

    private var dailyChart: some View {
        let week = session.period == .days7
        let values = week ? Array(Catalog.daily.suffix(7)) : Catalog.daily
        let offset = week ? Catalog.daily.count - 7 : 0
        let peakSong = Catalog.song(Catalog.dailyPeakSong)!
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Duble pe zi").font(ST.font(17, .black)).foregroundStyle(ST.text)
                Spacer()
                Text(week ? "ultimele 7 zile" : "vârf: \(Catalog.dailyPeak.ro) · 26 nov")
                    .font(ST.font(13, .bold)).foregroundStyle(ST.muted)
            }
            HStack(alignment: .bottom, spacing: week ? 8 : 3) {
                ForEach(values.indices, id: \.self) { i in
                    let day = i + offset
                    let isPeak = day == Catalog.dailyPeakIndex
                    let isToday = day == Catalog.daily.count - 1
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(isPeak ? ST.pink : isToday ? ST.lime : day == Catalog.daily.count - 2 ? ST.lineHigh : ST.line)
                        .frame(height: max(4, 120 * values[i]))
                        .frame(maxWidth: .infinity)
                        .shadow(color: isPeak ? ST.pink.opacity(0.8) : .clear, radius: 6)
                }
            }
            .frame(height: 120)
            HStack {
                Text(week ? "6 dec" : "13 nov").foregroundStyle(ST.dim)
                Spacer()
                if !week {
                    Text("Piesa zilei: \(peakSong.title)").foregroundStyle(ST.pink)
                    Spacer()
                }
                Text("azi").foregroundStyle(ST.lime)
            }
            .font(ST.font(12, .bold))
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ST.surface))
    }

    // MARK: Songs

    private var topSongs: some View {
        let share = session.period.share
        let top = Catalog.songs.sorted { $0.takes > $1.takes }.prefix(3)
        let maxTakes = Double(top.first?.takes ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Piesele tale", trailing: "duble · scor mediu")
            ForEach(Array(top.enumerated()), id: \.element.id) { i, s in
                Button {
                    openSong(s.id)
                } label: {
                    VStack(spacing: 7) {
                        HStack(spacing: 10) {
                            CoverArt(release: s.release)
                            Text(s.title).font(ST.font(15, .heavy)).foregroundStyle(ST.text)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(Int(Double(s.takes) * share).ro)
                                .font(ST.font(15, .black)).foregroundStyle(ST.text)
                                .frame(width: 60, alignment: .trailing)
                                .contentTransition(.numericText())
                            Text(s.avgScore.ro)
                                .font(ST.font(14, .heavy)).foregroundStyle(ST.scoreColor(s.avgScore))
                                .frame(width: 48, alignment: .trailing)
                        }
                        ProgressLine(fraction: Double(s.takes) / maxTakes)
                            .opacity([1, 0.75, 0.55][i])
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Audience

    private var citiesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Orașe").font(ST.font(15, .black)).foregroundStyle(ST.text)
            VStack(spacing: 7) {
                ForEach(Catalog.cities.prefix(4)) { c in
                    HStack {
                        Text(c.id).foregroundStyle(ST.text)
                        Spacer()
                        Text("\(c.pct)%").foregroundStyle(ST.cyan)
                    }
                    .font(ST.font(13, .heavy))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ST.surface))
    }

    private var ageCard: some View {
        let top = Catalog.ages.max { $0.share < $1.share }!.id
        return VStack(alignment: .leading, spacing: 10) {
            Text("Vârstă").font(ST.font(15, .black)).foregroundStyle(ST.text)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Catalog.ages) { a in
                    VStack(spacing: 4) {
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(a.id == top ? ST.cyan : ST.line)
                            .frame(height: 56 * a.share)
                        Text(a.id)
                            .font(ST.font(11, .bold))
                            .foregroundStyle(a.id == top ? ST.text : ST.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 74)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ST.surface))
    }

    private var topFans: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: "Fanii de top", trailing: "Trimite un pupic", trailingColor: ST.pink, action: openFans)
                .padding(.bottom, 6)
            ForEach(Array(Catalog.fans.prefix(3).enumerated()), id: \.element.id) { i, f in
                HStack(spacing: 12) {
                    Text("\(i + 1)").font(ST.font(16, .black))
                        .foregroundStyle(i == 0 ? ST.gold : ST.dim)
                        .frame(width: 24, alignment: .leading)
                    FanAvatar(fan: f)
                    Text(f.handle).font(ST.font(15, .heavy)).foregroundStyle(ST.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(f.takes) duble").font(ST.font(13, .bold)).foregroundStyle(ST.muted)
                }
                .frame(height: 52)
            }
        }
    }
}
