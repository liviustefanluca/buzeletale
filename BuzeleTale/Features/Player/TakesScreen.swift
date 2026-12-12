import SwiftUI

/// Duble: every take and practice run, with a public / private switch on each real take.
struct TakesScreen: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "Toate", takes = "Duble", practice = "Exersări"
        var id: String { rawValue }
    }

    @Environment(PlayerState.self) private var state
    @State private var filter: Filter = .all
    @State private var takes: [TakeItem] = []
    @State private var toast: String?

    private var shown: [TakeItem] {
        switch filter {
        case .all: takes
        case .takes: takes.filter { !$0.isPractice }
        case .practice: takes.filter(\.isPractice)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Duble")
                        .font(Theme.display(38))
                        .foregroundStyle(Theme.textPrimary)
                    Text("\(takes.filter { state.isPublic($0) }.count) publice · exersările rămân doar ale tale")
                        .font(Theme.body(14, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                HStack(spacing: 8) {
                    ForEach(Filter.allCases) { f in
                        let n = f == .all ? takes.count : f == .takes ? takes.filter { !$0.isPractice }.count : takes.filter(\.isPractice).count
                        FilterChip(title: "\(f.rawValue) \(n)", selected: filter == f, tint: f == .practice ? Theme.cyan : Theme.pink) { filter = f }
                    }
                }
                ForEach(shown) { t in
                    row(t)
                        .transition(.asymmetric(insertion: .scale(scale: 0.95).combined(with: .opacity), removal: .opacity))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: filter)
        }
        .scrollIndicators(.hidden)
        .tabBarInset()
        .background(alignment: .top) { TopGlow(colors: [Theme.cyan, Theme.pink]) }
        .toast($toast)
        .onAppear { takes = Catalog.myTakes(handle: Services.profile.handle) }
    }

    private func row(_ t: TakeItem) -> some View {
        let track = Catalog.track(t.trackId)
        return HStack(spacing: 14) {
            NavigationLink(value: Route.track(t.trackId)) {
                HStack(spacing: 14) {
                    ZStack {
                        if t.isPractice {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Theme.cyan, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                                .frame(width: 62, height: 78)
                            Image(systemName: "figure.mind.and.body")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(Theme.cyan)
                        } else if let track {
                            AlbumCover(track: track, size: 62, corner: 14)
                            Image(systemName: "play.fill")
                                .font(.system(size: 18, weight: .black))
                                .foregroundStyle(.white)
                                .shadow(radius: 6)
                        }
                    }
                    .frame(width: 62, height: 78)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track?.title ?? "")
                            .font(Theme.body(16, weight: .black))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Text("\(Catalog.ago(t.date))\(t.isPractice ? " · exersare" : "")")
                            .font(Theme.body(13, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                        if t.isPractice {
                            Text("sincron \(HomeFormat.percent(t.accuracy))")
                                .font(Theme.body(15, weight: .black))
                                .foregroundStyle(Theme.cyan)
                        } else {
                            Text(Catalog.count(t.score))
                                .font(Theme.body(17, weight: .black))
                                .foregroundStyle(Theme.lime)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer(minLength: 6)
            if t.isPractice {
                Text("Exersare")
                    .font(Theme.body(12, weight: .heavy))
                    .foregroundStyle(Theme.cyan)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Capsule().fill(Theme.cyan.opacity(0.14)))
            } else {
                visibilityToggle(t)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
    }

    private func visibilityToggle(_ t: TakeItem) -> some View {
        let on = state.isPublic(t)
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { state.setPublic(t, !on) }
            toast = on ? "Dubla e acum privată" : "Dubla e publică. Urmăritorii o văd."
        } label: {
            HStack(spacing: 6) {
                Image(systemName: on ? "globe" : "lock.fill")
                    .font(.system(size: 12, weight: .black))
                Text(on ? "Public" : "Privat")
                    .font(Theme.body(13, weight: .heavy))
            }
            .foregroundStyle(on ? .black : Theme.textPrimary)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule().fill(on ? Theme.lime : Theme.surfaceHigh))
            .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: on)
    }
}
