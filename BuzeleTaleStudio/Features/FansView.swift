import SwiftUI

struct FansView: View {
    @Environment(StudioSession.self) private var session
    @State private var showAll = false
    @State private var thanking: Fan?
    /// Re-reads the top fan (the BuzeleTale player's @handle) each time the app comes forward.
    @State private var fanRefresh = 0
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Fanii tăi").font(ST.font(32, .black)).tracking(-0.6).foregroundStyle(ST.text)
                    .padding(.top, 20)
                summary
                cities
                loyal.id(fanRefresh)
            }
            .padding(.horizontal, ST.gutter)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .background(ST.stage.ignoresSafeArea())
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { fanRefresh += 1 }
        }
        .fullScreenCover(item: $thanking) { fan in
            ThankYouRecorder(fan: fan) {
                withAnimation(.snappy) { _ = session.thanked.insert(fan.id) }
            }
        }
    }

    private var summary: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Catalog.lifetimePlayers.ro).font(ST.font(28, .black)).foregroundStyle(ST.text)
                Text("jucători unici").font(ST.font(14, .semibold)).foregroundStyle(ST.muted)
                Text("▲ \(Catalog.playersLast7.ro) în 7 zile").font(ST.font(13, .black)).foregroundStyle(ST.cyan)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: "#0C2A33"), ST.surface],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(Catalog.loyalFans.ro).font(ST.font(28, .black)).foregroundStyle(ST.text)
                Text("fani fideli").font(ST.font(14, .semibold)).foregroundStyle(ST.muted)
                Text("5+ duble pe piesele tale").font(ST.font(13, .semibold)).foregroundStyle(ST.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ST.surface))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var cities: some View {
        let maxPct = Double(Catalog.cities.map(\.pct).max() ?? 1)
        return VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "Unde cântă")
            ForEach(Catalog.cities) { c in
                HStack(spacing: 12) {
                    Text(c.id).font(ST.font(15, .heavy)).foregroundStyle(ST.text)
                        .frame(width: 90, alignment: .leading)
                    ProgressLine(fraction: Double(c.pct) / maxPct, color: ST.cyan, height: 10)
                    Text("\(c.pct)%").font(ST.font(15, .black)).foregroundStyle(ST.text)
                        .frame(width: 40, alignment: .trailing)
                }
            }
        }
    }

    private var loyal: some View {
        let list = showAll ? Catalog.fans : Array(Catalog.fans.prefix(3))
        return VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "Cei mai fideli", trailing: showAll ? "Top 3" : "Toți", trailingColor: ST.cyan) {
                withAnimation(.snappy) { showAll.toggle() }
            }
            .padding(.bottom, 6)
            ForEach(Array(list.enumerated()), id: \.element.id) { i, f in
                row(rank: i + 1, fan: f)
            }
        }
    }

    private func row(rank: Int, fan: Fan) -> some View {
        let sent = session.thanked.contains(fan.id)
        let rankColor: Color = rank == 1 ? ST.gold : rank == 2 ? Color(hex: "#C8C8D0") : rank == 3 ? ST.bronze : ST.dim
        return HStack(spacing: 12) {
            Text("\(rank)").font(ST.font(17, .black)).foregroundStyle(rankColor)
                .frame(width: 24, alignment: .leading)
            FanAvatar(fan: fan, size: 40)
                .overlay(alignment: .topTrailing) {
                    if rank == 1 {
                        Text("👑").font(.system(size: 15)).offset(x: 5, y: -9).rotationEffect(.degrees(18))
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(fan.handle).font(ST.font(16, .black)).foregroundStyle(ST.text).lineLimit(1).minimumScaleFactor(0.85)
                Text("\(fan.takes) duble · \(fan.songs) piese · \(fan.city)")
                    .minimumScaleFactor(0.85)
                    .font(ST.font(13, .semibold)).foregroundStyle(ST.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                thanking = fan
            } label: {
                Text(sent ? "Trimis ✓" : "Mulțumește")
                    .font(ST.font(13, .black))
                    .foregroundStyle(ST.cyan)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Capsule().fill(sent ? ST.cyan.opacity(0.14) : .clear))
                    .overlay(Capsule().stroke(sent ? .clear : ST.cyan, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
        }
        .frame(height: 60)
    }
}
