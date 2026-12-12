import SwiftUI

enum CatalogSort: String, CaseIterable, Identifiable {
    case mostPlayed = "Cele mai jucate"
    case newest = "Cele mai noi"
    case weakSync = "Sincron slab"
    var id: String { rawValue }
}

struct CatalogView: View {
    let openSong: (String) -> Void
    @State private var query = ""
    @State private var sort: CatalogSort = .mostPlayed
    @State private var showSnippet = false

    private var groups: [(Release, [Song])] {
        let matches = Catalog.allSongs.filter { s in
            guard !query.isEmpty else { return true }
            let hay = s.title + " " + (s.feat ?? "") + " " + s.release.title
            return hay.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        .filter { sort != .weakSync || (!$0.isLive && $0.sync < 70) }

        let byRelease = Dictionary(grouping: matches, by: \.releaseId)
        let songOrder: (Song, Song) -> Bool = {
            switch sort {
            case .mostPlayed: $0.takes > $1.takes
            case .newest: $0.addedOrder > $1.addedOrder
            case .weakSync: $0.sync < $1.sync
            }
        }
        var out = byRelease.map { (Catalog.release($0.key), $0.value.sorted(by: songOrder)) }
        out.sort { a, b in
            switch sort {
            case .mostPlayed: a.1.reduce(0) { $0 + $1.takes } > b.1.reduce(0) { $0 + $1.takes }
            case .newest: (a.1.map(\.addedOrder).max() ?? 0) > (b.1.map(\.addedOrder).max() ?? 0)
            case .weakSync: (a.1.map(\.sync).min() ?? 0) < (b.1.map(\.sync).min() ?? 0)
            }
        }
        return out
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Piesele tale").font(ST.font(32, .black)).tracking(-0.6).foregroundStyle(ST.text)
                    Spacer()
                    Button {
                        showSnippet = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus").font(.system(size: 13, weight: .black))
                            Text("Snippet").font(ST.font(15, .black))
                        }
                        .foregroundStyle(ST.cyan)
                        .padding(.horizontal, 16)
                        .frame(height: 42)
                        .background(Capsule().fill(ST.cyan.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 20)

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .bold)).foregroundStyle(ST.muted)
                    TextField("", text: $query, prompt: Text("Caută o piesă").foregroundStyle(ST.muted))
                        .font(ST.font(16, .semibold))
                        .foregroundStyle(ST.text)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(ST.dim)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ST.surface))

                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(CatalogSort.allCases) { s in
                            let on = s == sort
                            Button { withAnimation(.snappy) { sort = s } } label: {
                                Text(s.rawValue)
                                    .font(ST.font(14, .heavy))
                                    .foregroundStyle(on ? .black : ST.text)
                                    .padding(.horizontal, 12)
                                    .frame(height: 34)
                                    .background(Capsule().fill(on ? Color.white : ST.surfaceHigh))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollIndicators(.hidden)

                if groups.isEmpty {
                    Text(sort == .weakSync ? "Nicio piesă cu sincron sub 70%." : "Nimic pentru „\(query)”.")
                        .font(ST.font(15, .bold))
                        .foregroundStyle(ST.muted)
                        .padding(.top, 30)
                        .frame(maxWidth: .infinity)
                }

                ForEach(groups, id: \.0.id) { release, songs in
                    releaseHeader(release)
                        .padding(.top, 4)
                    ForEach(songs) { s in
                        Button { openSong(s.id) } label: { songCard(s) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, ST.gutter)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .background(ST.stage.ignoresSafeArea())
        .fullScreenCover(isPresented: $showSnippet) {
            NewSnippetFlow { _ in
                query = ""
                sort = .newest
            }
        }
    }

    private func releaseHeader(_ r: Release) -> some View {
        let all = Catalog.songs(in: r)
        let total = all.reduce(0) { $0 + $1.takes }
        let isNew = all.contains(where: \.isNew)
        return HStack(spacing: 14) {
            CoverArt(release: r, size: 56, radius: 14, showLabel: r.kind == .album)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title).font(ST.font(20, .black)).foregroundStyle(ST.text).lineLimit(2)
                Text("\(r.kind.name) · \(r.date) · \(total.ro) duble")
                    .font(ST.font(14, .semibold)).foregroundStyle(ST.muted)
            }
            Spacer(minLength: 4)
            if isNew {
                Text("NOU")
                    .font(ST.font(12, .black))
                    .foregroundStyle(ST.lime)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Capsule().fill(ST.lime.opacity(0.16)))
            }
        }
    }

    private func songCard(_ s: Song) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                songTitle(s).font(ST.font(17, .black)).lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(ST.dim)
            }
            if s.isLive {
                HStack(spacing: 8) {
                    Text("LIVE").font(ST.font(11, .black)).tracking(1.2).foregroundStyle(.black)
                        .padding(.horizontal, 8).frame(height: 22)
                        .background(Capsule().fill(ST.lime))
                    Text("Publicat azi · primele duble apar în câteva minute")
                        .font(ST.font(13, .semibold)).foregroundStyle(ST.muted).lineLimit(1)
                }
            } else {
            HStack(alignment: .top, spacing: 0) {
                metric(s.takes.ro, "duble", ST.text)
                metric(s.avgScore.ro, "scor mediu", ST.scoreColor(s.avgScore))
                metric("\(s.sync)%", "sincron", s.sync < 60 ? ST.miss : ST.text)
                metric(s.trend7.trend, "7 zile", s.trend7 < 0 ? ST.miss : ST.cyan)
            }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ST.surface))
    }

    private func metric(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(ST.font(17, .black)).foregroundStyle(color)
            Text(label).font(ST.font(12, .semibold)).foregroundStyle(ST.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AddSongSheet: View {
    @Environment(StudioSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Adaugă o piesă").font(ST.font(24, .black)).foregroundStyle(ST.text)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .black)).foregroundStyle(.white)
                        .frame(width: 34, height: 34).background(Circle().fill(ST.surfaceHigh))
                }
                .buttonStyle(.plain)
            }
            Text("Alegi piesa, noi aliniem versurile pe buze. Apare în BuzeleTale în 2–3 zile.")
                .font(ST.font(15, .semibold)).foregroundStyle(ST.muted)
                .padding(.top, 6)
                .padding(.bottom, 18)

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Catalog.notInApp) { p in
                        let sent = session.submitted.contains(p.id)
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.title).font(ST.font(16, .black)).foregroundStyle(ST.text)
                                Text(p.feat.map { "feat. \($0) · \(String(p.year))" } ?? "Single · \(String(p.year))")
                                    .font(ST.font(13, .semibold)).foregroundStyle(ST.muted)
                            }
                            Spacer()
                            Button {
                                withAnimation(.snappy) { _ = session.submitted.insert(p.id) }
                            } label: {
                                Text(sent ? "În verificare" : "Trimite")
                                    .font(ST.font(13, .black))
                                    .foregroundStyle(sent ? ST.gold : .black)
                                    .padding(.horizontal, 14)
                                    .frame(height: 34)
                                    .background(Capsule().fill(sent ? ST.gold.opacity(0.14) : ST.cyan))
                            }
                            .buttonStyle(.plain)
                            .disabled(sent)
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ST.surface))
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, ST.gutter)
        .padding(.top, 24)
        .background(ST.stage.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationBackground(ST.stage)
    }
}
