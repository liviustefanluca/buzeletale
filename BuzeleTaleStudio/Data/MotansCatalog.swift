import SwiftUI

// MARK: - Real catalogue
//
// Artist, releases, release dates, song titles and featured artists are real
// (The Motans, Global Records; source: ro/en Wikipedia, read 12 Dec 2026).
// Everything measured inside BuzeleTale (takes, scores, sync, fans) is mock data.
// Lyrics are not reproduced: lines are named by song section.

struct Artist {
    let name: String
    let realName: String
    let initials: String
    let origin: String
    let label: String
    let since: Int
}

enum ReleaseKind {
    case album, single, snippet
    var name: String {
        switch self {
        case .album: "Album"
        case .single: "Single"
        case .snippet: "Snippet"
        }
    }
}

struct ArtStyle {
    let top: Color
    let bottom: Color
    let label: String
}

struct Release: Identifiable {
    let id: String
    let title: String
    let kind: ReleaseKind
    let date: String      // as published: full date for albums, year for singles
    let year: Int
    let art: ArtStyle
}

struct Song: Identifiable, Hashable {
    let id: String
    let title: String
    let feat: String?
    let releaseId: String
    let youtube: String?   // real milestone, as stated on Wikipedia

    // Mock BuzeleTale numbers (lifetime).
    let takes: Int
    let avgScore: Int      // out of 10.000
    let sync: Int          // % of players in sync, song average
    let trend7: Int        // % change in takes, last 7 days
    let practice: Int
    let shares: Int
    let addedToApp: String
    let addedOrder: Int    // higher = added more recently
    var lines: [LicensedMedia.Line]? = nil   // snippets published from Studio
    var isNew: Bool { addedOrder >= 100 }
    var isLive: Bool { takes == 0 }          // just published, no plays yet

    static func == (a: Song, b: Song) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    var release: Release { Catalog.release(releaseId) }
}

struct LineSync: Identifiable {
    let id: Int
    let seconds: Int
    let section: String
    let row: Int
    let pct: Int
    var text: String? = nil   // licensed lyric line, when the label supplied the .lrc

    var time: String { String(format: "%d:%02d", seconds / 60, seconds % 60) }
    var short: String { text ?? "\(section) · r. \(row)" }
}

struct Fan: Identifiable {
    let id: String          // handle without @
    let city: String
    let takes: Int
    let songs: Int
    let colors: (Color, Color)
    var handle: String { "@\(id)" }
}

struct TopTake: Identifiable {
    let id: String
    let fan: Fan
    let score: Int
    let colors: (Color, Color)
}

struct City: Identifiable {
    let id: String
    let pct: Int
}

struct AgeBucket: Identifiable {
    let id: String
    let share: Double
}

struct PendingSong: Identifiable {
    let id: String
    let title: String
    let feat: String?
    let year: Int
}

enum Period: String, CaseIterable, Identifiable {
    case days7 = "Ultimele 7 zile"
    case days30 = "Ultimele 30 de zile"
    case days90 = "Ultimele 90 de zile"
    case all = "De la lansare"
    var id: String { rawValue }

    /// Share of lifetime takes that fall in the window.
    var share: Double {
        switch self {
        case .days7: 0.112
        case .days30: 0.463
        case .days90: 0.78
        case .all: 1
        }
    }
    var playsTrend: Int { [Period.days7: 14, .days30: 32, .days90: 58, .all: 0][self]! }
}

struct Overview {
    let plays: Int
    let playsTrend: Int
    let players: Int
    let playersTrend: Int
    let avgScore: Int
    let scoreTrend: Int
    let shares: Int
    let sharePct: Int
    let comeBack: Int
    let comeBackTrend: Int
}

enum Catalog {
    static let artist = Artist(name: "The Motans", realName: "Denis Roabeș", initials: "TM",
                               origin: "Chișinău, Moldova", label: "Global Records", since: 2015)

    static let releases: [Release] = [
        Release(id: "mgdq", title: "My Gorgeous Drama Queens", kind: .album, date: "28 feb 2018", year: 2018,
                art: ArtStyle(top: Color(hex: "#FF2D6F"), bottom: Color(hex: "#2A0012"), label: "DRAMA")),
        Release(id: "mrs", title: "My Rhythm & Soul", kind: .album, date: "13 aug 2020", year: 2020,
                art: ArtStyle(top: Color(hex: "#FFD23D"), bottom: Color(hex: "#7A2A00"), label: "R&S")),
        Release(id: "s-pentru-ca", title: "Pentru că", kind: .single, date: "2018", year: 2018,
                art: ArtStyle(top: Color(hex: "#B9A6FF"), bottom: Color(hex: "#1A1240"), label: "")),
        Release(id: "s-jackpot", title: "Jackpot", kind: .single, date: "2018", year: 2018,
                art: ArtStyle(top: Color(hex: "#C6FF3D"), bottom: Color(hex: "#1F3300"), label: "")),
        Release(id: "s-insula", title: "Insula", kind: .single, date: "2020", year: 2020,
                art: ArtStyle(top: Color(hex: "#3DE0FF"), bottom: Color(hex: "#06202E"), label: "")),
        Release(id: "s-vara", title: "Vara în care m-ai găsit", kind: .single, date: "2021", year: 2021,
                art: ArtStyle(top: Color(hex: "#FF8A3D"), bottom: Color(hex: "#3A0E00"), label: "")),
        Release(id: "s-tare", title: "Tare", kind: .single, date: "2022", year: 2022,
                art: ArtStyle(top: Color(hex: "#FF5A9E"), bottom: Color(hex: "#30001A"), label: "")),
        Release(id: "s-bucuresti", title: "București", kind: .single, date: "2024", year: 2024,
                art: ArtStyle(top: Color(hex: "#8FA8FF"), bottom: Color(hex: "#0B1640"), label: "")),
        // Snippets published from Studio land under these.
        Release(id: "s-valuri-mari", title: "Valuri Mari", kind: .single, date: "2019", year: 2019,
                art: ArtStyle(top: Color(hex: "#3DE0FF"), bottom: Color(hex: "#06202E"), label: "")),
        Release(id: "snippets", title: "Snippet-uri noi", kind: .snippet, date: "2026", year: 2026,
                art: ArtStyle(top: Color(hex: "#3DE0FF"), bottom: Color(hex: "#0B1640"), label: "NOU")),
    ]

    static let songs: [Song] = [
        Song(id: "poem", title: "Poem", feat: "Irina Rimes", releaseId: "mrs",
             youtube: "peste 46 mil. vizualizări pe YouTube",
             takes: 21_480, avgScore: 7_320, sync: 81, trend7: 12, practice: 7_040, shares: 3_880,
             addedToApp: "3 mar 2025", addedOrder: 10),
        Song(id: "saint-loneliness", title: "Saint Loneliness", feat: "Marea Neagră", releaseId: "mrs",
             youtube: nil,
             takes: 3_210, avgScore: 6_120, sync: 63, trend7: 4, practice: 1_180, shares: 410,
             addedToApp: "2 sept 2025", addedOrder: 60),
        Song(id: "weekend", title: "Weekend", feat: "Delia", releaseId: "mgdq",
             youtube: "peste 31 mil. vizualizări pe YouTube",
             takes: 14_960, avgScore: 6_880, sync: 74, trend7: 22, practice: 5_210, shares: 2_640,
             addedToApp: "3 mar 2025", addedOrder: 11),
        Song(id: "nota-de-plata", title: "Nota de plată", feat: "Inna", releaseId: "mgdq",
             youtube: "aproape 27 mil. vizualizări pe YouTube",
             takes: 9_870, avgScore: 6_410, sync: 58, trend7: 9, practice: 3_960, shares: 1_510,
             addedToApp: "14 apr 2025", addedOrder: 20),
        Song(id: "drama-queen", title: "Drama Queen", feat: nil, releaseId: "mgdq",
             youtube: nil,
             takes: 4_420, avgScore: 5_640, sync: 61, trend7: -3, practice: 1_720, shares: 590,
             addedToApp: "14 apr 2025", addedOrder: 21),
        Song(id: "versus", title: "Versus", feat: nil, releaseId: "mgdq",
             youtube: nil,
             takes: 2_980, avgScore: 5_210, sync: 55, trend7: 2, practice: 1_090, shares: 330,
             addedToApp: "2 sept 2025", addedOrder: 61),
        Song(id: "pentru-ca", title: "Pentru că", feat: "Inna", releaseId: "s-pentru-ca",
             youtube: "peste 21 mil. vizualizări pe YouTube",
             takes: 11_240, avgScore: 7_010, sync: 77, trend7: 6, practice: 4_020, shares: 1_870,
             addedToApp: "3 mar 2025", addedOrder: 12),
        Song(id: "jackpot", title: "Jackpot", feat: nil, releaseId: "s-jackpot",
             youtube: nil,
             takes: 6_120, avgScore: 6_250, sync: 69, trend7: 1, practice: 2_310, shares: 880,
             addedToApp: "20 iun 2025", addedOrder: 40),
        Song(id: "insula", title: "Insula", feat: "Emaa", releaseId: "s-insula",
             youtube: "peste 9 mil. vizualizări pe YouTube",
             takes: 12_730, avgScore: 7_540, sync: 83, trend7: 18, practice: 4_480, shares: 2_290,
             addedToApp: "20 iun 2025", addedOrder: 41),
        Song(id: "vara", title: "Vara în care m-ai găsit", feat: "PAX", releaseId: "s-vara",
             youtube: nil,
             takes: 8_310, avgScore: 6_960, sync: 72, trend7: 31, practice: 2_970, shares: 1_340,
             addedToApp: "20 iun 2025", addedOrder: 42),
        Song(id: "tare", title: "Tare", feat: "Inna", releaseId: "s-tare",
             youtube: nil,
             takes: 5_040, avgScore: 6_330, sync: 66, trend7: -1, practice: 1_840, shares: 720,
             addedToApp: "2 sept 2025", addedOrder: 62),
        Song(id: "bucuresti", title: "București", feat: "Deliric", releaseId: "s-bucuresti",
             youtube: nil,
             takes: 3_680, avgScore: 7_020, sync: 71, trend7: 140, practice: 1_510, shares: 610,
             addedToApp: "5 dec 2026", addedOrder: 120),
    ]

    /// Real songs by The Motans not in BuzeleTale yet (for "Adaugă").
    static let notInApp: [PendingSong] = [
        PendingSong(id: "inapoi-in-viitor", title: "Înapoi în viitor", feat: "Andra", year: 2024),
        PendingSong(id: "tu-oclock", title: "Tu O'clock", feat: "Delia", year: 2023),
        PendingSong(id: "la-ce-te-gandesti", title: "La ce te gândești", feat: "Emaa", year: 2023),
        PendingSong(id: "sativa", title: "Sativa", feat: nil, year: 2023),
        PendingSong(id: "gata-de-zbor", title: "Gata de zbor", feat: "Irina Rimes", year: 2022),
        PendingSong(id: "molii", title: "Molii", feat: nil, year: 2022),
        PendingSong(id: "a-mea", title: "A mea", feat: nil, year: 2021),
    ]

    // MARK: Mock audience

    /// The mock audience, led by the player signed in to BuzeleTale on this phone (shared over the
    /// App Group), so on stage the presenter is the artist's #1 fan and can be thanked for real.
    static var fans: [Fan] {
        guard let me = FanBridge.fanHandle else { return baseFans }
        let top = Fan(id: me, city: "București", takes: 168, songs: 14,
                      colors: (Color(hex: "#FF2D6F"), Color(hex: "#3DE0FF")))
        return [top] + baseFans.filter { $0.id != me }
    }

    private static let baseFans: [Fan] = [
        Fan(id: "regina.pupicilor", city: "București", takes: 142, songs: 12, colors: (Color(hex: "#FFD23D"), Color(hex: "#FF2D6F"))),
        Fan(id: "mwah.master", city: "Chișinău", takes: 97, songs: 9, colors: (Color(hex: "#3DE0FF"), Color(hex: "#0B4A66"))),
        Fan(id: "buzatul", city: "Cluj", takes: 81, songs: 7, colors: (Color(hex: "#C6FF3D"), Color(hex: "#3B5A00"))),
        Fan(id: "insula.mea", city: "Constanța", takes: 74, songs: 6, colors: (Color(hex: "#B9A6FF"), Color(hex: "#2A1A66"))),
        Fan(id: "poem.pe.repeat", city: "Iași", takes: 69, songs: 5, colors: (Color(hex: "#FF8A3D"), Color(hex: "#6A1A00"))),
        Fan(id: "motanel.ro", city: "Chișinău", takes: 61, songs: 8, colors: (Color(hex: "#FF5A9E"), Color(hex: "#4A0024"))),
        Fan(id: "drama.queen.cluj", city: "Cluj", takes: 55, songs: 6, colors: (Color(hex: "#3DFFB0"), Color(hex: "#00402A"))),
        Fan(id: "weekend.forever", city: "Timișoara", takes: 48, songs: 4, colors: (Color(hex: "#8FA8FF"), Color(hex: "#0B1640"))),
    ]

    static let cities: [City] = [
        City(id: "București", pct: 34), City(id: "Chișinău", pct: 17), City(id: "Cluj", pct: 12),
        City(id: "Iași", pct: 10), City(id: "Timișoara", pct: 7),
    ]

    static let ages: [AgeBucket] = [
        AgeBucket(id: "13–17", share: 0.42), AgeBucket(id: "18–24", share: 0.76),
        AgeBucket(id: "25–34", share: 0.38), AgeBucket(id: "35+", share: 0.14),
    ]

    static let lifetimePlayers = 27_940
    static let playersLast7 = 1_120
    static let loyalFans = 3_210

    /// Takes per day, 13 nov → 12 dec 2026 (30 days), as a share of the peak day.
    static let daily: [Double] = [0.22, 0.26, 0.20, 0.30, 0.28, 0.34, 0.40, 0.33, 0.31, 0.38,
                                  0.44, 0.42, 0.50, 1.00, 0.72, 0.58, 0.52, 0.49, 0.55, 0.61,
                                  0.57, 0.63, 0.66, 0.60, 0.68, 0.74, 0.70, 0.78, 0.82, 0.76]
    static let dailyPeak = 3_410
    static let dailyPeakIndex = 13          // 26 nov: "Poem" was Piesa zilei
    static let dailyPeakSong = "poem"

    // MARK: Lookups

    static func release(_ id: String) -> Release {
        StudioSession.shared.extraReleases.first { $0.id == id } ?? releases.first { $0.id == id }!
    }
    /// Catalogue plus snippets published in this session.
    static var allSongs: [Song] { StudioSession.shared.published + songs }
    static func song(_ id: String) -> Song? { allSongs.first { $0.id == id } }
    static func songs(in release: Release) -> [Song] { allSongs.filter { $0.releaseId == release.id } }
    static var lifetimeTakes: Int { songs.reduce(0) { $0 + $1.takes } }

    static func overview(_ p: Period) -> Overview {
        let plays = Int((Double(lifetimeTakes) * p.share).rounded())
        let weighted = songs.reduce(0) { $0 + $1.avgScore * $1.takes } / max(1, lifetimeTakes)
        return Overview(
            plays: plays, playsTrend: p.playsTrend,
            players: p == .all ? lifetimePlayers : Int(Double(plays) * 0.27),
            playersTrend: [Period.days7: 9, .days30: 18, .days90: 41, .all: 0][p]!,
            avgScore: weighted + [Period.days7: 140, .days30: 90, .days90: 30, .all: 0][p]!,
            scoreTrend: [Period.days7: 2, .days30: 4, .days90: 6, .all: 0][p]!,
            shares: Int(Double(plays) * 0.17), sharePct: 17,
            comeBack: 41, comeBackTrend: -2)
    }

    // MARK: Derived per-song mock detail (deterministic per song)

    static func lines(for s: Song) -> [LineSync] {
        if let own = s.lines {
            return own.enumerated().map { i, l in
                LineSync(id: i, seconds: l.seconds, section: "", row: i + 1, pct: 0, text: l.text)
            }
        }
        if let lyrics = LicensedMedia.lyrics(for: s.id) {
            var rng = SeededRNG(s.id + "lyrics")
            let hardest = lyrics.count > 3 ? 2 + rng.int(lyrics.count - 3) : 0
            return lyrics.enumerated().map { i, l in
                var p = s.sync + rng.int(19) - 4
                if i == hardest { p = s.sync - 38 - rng.int(8) }
                return LineSync(id: i, seconds: l.seconds, section: "", row: i + 1,
                                pct: min(97, max(22, p)), text: l.text)
            }
        }
        var rng = SeededRNG(s.id)
        let sections: [(String, Int)] = [("Strofa 1", 1), ("Strofa 1", 2), ("Pre-refren", 1),
                                         ("Refren", 1), ("Refren", 2), ("Strofa 2", 1), ("Refren final", 1)]
        let hardest = 2 + rng.int(3)
        var t = 6 + rng.int(8)
        var out: [LineSync] = []
        for (i, sec) in sections.enumerated() {
            var p = s.sync + rng.int(19) - 4
            if i == hardest { p = s.sync - 38 - rng.int(8) }
            p = min(97, max(22, p))
            out.append(LineSync(id: i, seconds: t, section: sec.0, row: sec.1, pct: p))
            t += 9 + rng.int(10)
        }
        return out
    }


    /// 10 buckets (0–1k … 9–10k), heights relative to the tallest.
    static func histogram(for s: Song) -> [Double] {
        let mu = Double(s.avgScore) / 1000
        let raw = (0..<10).map { i -> Double in
            let x = Double(i) + 0.5 - mu
            return exp(-(x * x) / (2 * 1.55 * 1.55)) + (i == 9 ? 0.02 : 0)
        }
        let m = raw.max() ?? 1
        return raw.map { max(0.1, $0 / m) }
    }

    static func topTakes(for s: Song) -> [TopTake] {
        var rng = SeededRNG(s.id + "takes")
        let start = rng.int(fans.count)
        let palette: [(Color, Color)] = [(Color(hex: "#FFD23D"), Color(hex: "#3A1A00")),
                                         (Color(hex: "#3DE0FF"), Color(hex: "#06202E")),
                                         (Color(hex: "#C6FF3D"), Color(hex: "#1F3300"))]
        var score = 9_960 + rng.int(35)
        return (0..<3).map { i in
            let fan = fans[(start + i * 3) % fans.count]
            defer { score -= 60 + rng.int(90) }
            return TopTake(id: "\(s.id)-\(fan.id)", fan: fan, score: score, colors: palette[i])
        }
    }
}

/// Stable across launches (String.hashValue is not).
struct SeededRNG {
    private var state: UInt64
    init(_ seed: String) {
        var h: UInt64 = 5381
        for b in seed.utf8 { h = (h &* 33) &+ UInt64(b) }
        state = h
    }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func int(_ upper: Int) -> Int { Int(next() % UInt64(max(1, upper))) }
}
