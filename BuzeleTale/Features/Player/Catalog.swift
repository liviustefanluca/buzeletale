import Foundation
import SwiftUI

// Test catalog for the player app.
//
// Artists are all Global Records (Romania) artists. Albums, track titles, release dates and track lengths are real,
// taken from the Apple Music RO catalog (iTunes lookup API). Chart peaks and MTV EMA wins are from Wikipedia.
// INNA's "Hot" and "I Am the Club Rocker" albums came out on Roton, not Global; they are here for INNA's real international
// chart peaks (INNA is Global Records' first signed artist). Chart peaks for the "Din România în topurile lumii" rail were
// checked against each song's (or artist's) English Wikipedia chart table; each is the song's best-known peak outside RO/MD.
// Descoperă artists (isNew): EMAA, Theo Rose, Roxen, Olivia Addams, all with "℗ Global Records" releases on iTunes RO.
// Roxen moved to Universal in 2025; her tracks here are from her Global era.
// Everything that happens inside BuzeleTale (takes, scores, players, followers) is invented test data.
// Playable: "Valuri Mari" by The Motans and a 21 s clip of Theo Rose's "Nu mă duc la club"; their `songId` points at
// the real song in `Services.library` (licensed audio in Resources/Songs/Licensed, event use only, never committed).
// No album artwork is used: covers are drawn from each album's colors.

struct CatalogArtist: Identifiable, Hashable {
    let id: String
    let name: String
    let origin: String
    let genre: String
    let colors: [Color]
    /// Years the artist won MTV EMA Best Romanian Act. Shown as a badge; empty for everyone who never won.
    let emaWins: [Int]
    /// BuzeleTale test numbers.
    let fans: Int
    let takes: Int
    /// Newer Global Records act, shown in Descoperă on Home.
    var isNew = false
}

struct CatalogAlbum: Identifiable, Hashable {
    enum Kind: String { case album = "Album", ep = "EP", single = "Single" }
    let id: String
    let artistId: String
    let title: String
    let kind: Kind
    /// nil when we could not confirm the release date.
    let released: Date?
    let colors: [Color]
}

struct ChartPeak: Hashable {
    let chart: String
    let position: Int
}

struct CatalogTrack: Identifiable, Hashable {
    let id: String
    let albumId: String
    let artistId: String
    let title: String
    /// Full track length in seconds.
    let length: Int
    /// Best real international chart peak, where there is one.
    let chart: ChartPeak?
    /// The real, playable song in `Services.library`, if any.
    let songId: String?
    /// BuzeleTale test numbers.
    let takes: Int
    let topScore: Int
}

struct CatalogPlayer: Identifiable, Hashable {
    let id: String
    var handle: String { id }
    let city: String
    let colors: [Color]
    let publicTakes: Int
    let followers: Int
    let following: Int
}

/// One take shown in lists. Either a real leaderboard entry or test data.
struct TakeItem: Identifiable, Hashable {
    let id: String
    let trackId: String
    let handle: String
    let score: Int
    let accuracy: Double
    let date: Date
    let isPractice: Bool
    var isPublic: Bool
    /// Rendered video of a real take.
    var videoPath: String?
    var isReal: Bool { videoPath != nil || id.hasPrefix("real-") }
}

enum Catalog {
    // MARK: Lookups

    static func artist(_ id: String) -> CatalogArtist? { artistsById[id] }
    static func album(_ id: String) -> CatalogAlbum? { albumsById[id] }
    static func track(_ id: String) -> CatalogTrack? { tracksById[id] }
    static func player(_ id: String) -> CatalogPlayer? { playersById[id] }

    static func albums(of artistId: String) -> [CatalogAlbum] {
        albums.filter { $0.artistId == artistId }
            .sorted { ($0.released ?? .distantFuture) > ($1.released ?? .distantFuture) }
    }
    static func tracks(of artistId: String) -> [CatalogTrack] {
        tracks.filter { $0.artistId == artistId }.sorted { $0.takes > $1.takes }
    }
    static func tracks(inAlbum albumId: String) -> [CatalogTrack] {
        tracks.filter { $0.albumId == albumId }
    }
    static func track(songId: String) -> CatalogTrack? { tracks.first { $0.songId == songId } }

    /// The one real song, and the hero on Home.
    static var featured: CatalogTrack { tracksById["motans-valuri-mari"]! }
    static var trending: [CatalogTrack] { tracks.sorted { $0.takes > $1.takes } }
    /// Tracks with a real international chart peak, best peak first. "Din România în topurile lumii" on Home.
    static var chartHits: [CatalogTrack] {
        Array(tracks.filter { $0.chart != nil }.sorted { $0.chart!.position < $1.chart!.position }.prefix(10))
    }
    /// Newest releases by the newer Global Records acts. "Descoperă" on Home.
    static var discover: [CatalogTrack] {
        let newIds = Set(artists.filter(\.isNew).map(\.id))
        return Array(tracks.filter { newIds.contains($0.artistId) && $0.chart == nil }
            .sorted { (album($0.albumId)?.released ?? .distantPast) > (album($1.albumId)?.released ?? .distantPast) }
            .prefix(10))
    }

    // MARK: Search

    struct SearchResults {
        var top: SearchHit?
        var hits: [SearchHit]
        var isEmpty: Bool { top == nil && hits.isEmpty }
    }

    enum SearchHit: Hashable, Identifiable {
        case artist(CatalogArtist), track(CatalogTrack), album(CatalogAlbum), player(CatalogPlayer)
        var id: String {
            switch self {
            case .artist(let a): "a-\(a.id)"
            case .track(let t): "t-\(t.id)"
            case .album(let a): "al-\(a.id)"
            case .player(let p): "p-\(p.id)"
            }
        }
    }

    enum SearchScope: String, CaseIterable, Identifiable {
        case all = "Tot", artists = "Artiști", tracks = "Piese", albums = "Albume", players = "Jucători"
        var id: String { rawValue }
    }

    static func search(_ raw: String, scope: SearchScope) -> SearchResults {
        let q = fold(raw)
        guard !q.isEmpty else { return SearchResults(top: nil, hits: []) }
        func match(_ s: String) -> Int? {
            let f = fold(s)
            if f.hasPrefix(q) { return 0 }
            if f.split(separator: " ").contains(where: { $0.hasPrefix(q) }) { return 1 }
            return f.contains(q) ? 2 : nil
        }
        var scored: [(Int, Int, SearchHit)] = []
        if scope == .all || scope == .artists {
            for a in artists { if let m = match(a.name) { scored.append((m, -a.fans, .artist(a))) } }
        }
        if scope == .all || scope == .tracks {
            for t in tracks {
                let byArtist = artist(t.artistId).flatMap { match($0.name) }.map { $0 + 1 }
                if let m = [match(t.title), byArtist].compactMap({ $0 }).min() { scored.append((m, -t.takes, .track(t))) }
            }
        }
        if scope == .all || scope == .albums {
            for al in albums where al.kind != .single {
                let byArtist = artist(al.artistId).flatMap { match($0.name) }.map { $0 + 1 }
                if let m = [match(al.title), byArtist].compactMap({ $0 }).min() { scored.append((m, 0, .album(al))) }
            }
        }
        if scope == .all || scope == .players {
            for p in players { if let m = match(p.handle) { scored.append((m, -p.followers, .player(p))) } }
        }
        let sorted = scored.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
        guard scope == .all, let first = sorted.first else { return SearchResults(top: nil, hits: sorted) }
        return SearchResults(top: first, hits: Array(sorted.dropFirst().prefix(12)))
    }

    /// Lowercased, without diacritics, so "valuri" finds "Valuri" and "titi" finds "Tití".
    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "ro_RO"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Leaderboards and takes

    /// Test leaderboard for a track; for the real song, the device's real entries are merged in.
    static func leaderboard(for track: CatalogTrack) -> [TakeItem] {
        var items = fakeBoard(track)
        if let songId = track.songId {
            items += Services.leaderboard.entries(songId: songId).map { e in
                TakeItem(id: "real-\(e.id.uuidString)", trackId: track.id, handle: e.handle, score: e.score,
                         accuracy: e.accuracy, date: e.date, isPractice: false, isPublic: true, videoPath: e.videoPath)
            }
        }
        // Best take per player.
        var best: [String: TakeItem] = [:]
        for i in items where !i.isPractice {
            let key = fold(i.handle)
            if best[key].map({ $0.score < i.score }) ?? true { best[key] = i }
        }
        return best.values.sorted { $0.score > $1.score }
    }

    private static func fakeBoard(_ track: CatalogTrack) -> [TakeItem] {
        var rng = BrandRandom(seed: stableSeed(track.id))
        let names = players.map(\.handle) + extraHandles
        var score = Double(track.topScore)
        return names.enumerated().map { i, h in
            let item = TakeItem(id: "fake-\(track.id)-\(i)", trackId: track.id, handle: h, score: Int(score),
                                accuracy: min(0.99, 0.62 + score / 30000), date: Date(timeIntervalSinceNow: -rng.range(3600, 86400 * 20)),
                                isPractice: false, isPublic: true)
            score -= rng.range(40, 260)
            return item
        }
    }

    /// Same seed on every launch (String.hashValue is randomized per process).
    static func stableSeed(_ s: String) -> UInt64 {
        s.unicodeScalars.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1.value)) &* 1099511628211 }
    }

    /// Public takes of another player (test data).
    static func publicTakes(of player: CatalogPlayer) -> [TakeItem] {
        var rng = BrandRandom(seed: UInt64(player.followers))
        return trending.prefix(9).enumerated().map { i, t in
            TakeItem(id: "pt-\(player.id)-\(i)", trackId: t.id, handle: player.handle,
                     score: Int(Double(t.topScore) - rng.range(80, 1400)), accuracy: rng.range(0.7, 0.97),
                     date: Date(timeIntervalSinceNow: -Double(i) * 86400 * 1.7 - 3600), isPractice: false, isPublic: true)
        }
    }

    /// My takes: the real ones from this phone plus test history, practice runs included.
    static func myTakes(handle: String?) -> [TakeItem] {
        let me = handle ?? "eu"
        var items: [TakeItem] = []
        for t in tracks {
            guard let songId = t.songId else { continue }
            for e in Services.leaderboard.entries(songId: songId) where HomeFormat.isMine(e.handle, handle) {
                items.append(TakeItem(id: "real-\(e.id.uuidString)", trackId: t.id, handle: e.handle, score: e.score,
                                      accuracy: e.accuracy, date: e.date, isPractice: false, isPublic: true,
                                      videoPath: e.videoPath))
            }
        }
        let history: [(String, Int, Double, Double, Bool, Bool)] = [
            ("motans-valuri-mari", 0, 0.81, 0.9, true, false),
            ("inna-hot", 8_940, 0.91, 1.2, false, true),
            ("minelli-rampampam", 8_210, 0.88, 2.4, false, true),
            ("carlas-sub-pielea-mea", 0, 0.77, 3.1, true, false),
            ("irina-visele", 7_430, 0.84, 4.6, false, false),
            ("delia-acadele", 6_980, 0.8, 6.2, false, true),
            ("inna-flashbacks", 0, 0.69, 7.5, true, false),
            ("motans-nota", 7_760, 0.85, 9.0, false, true),
        ]
        for (i, h) in history.enumerated() {
            items.append(TakeItem(id: "mine-\(i)", trackId: h.0, handle: me, score: h.1, accuracy: h.2,
                                  date: Date(timeIntervalSinceNow: -h.3 * 86400), isPractice: h.4, isPublic: h.5))
        }
        return items.sorted { $0.date > $1.date }
    }

    /// Latest public takes from the players I follow.
    static func feed(following: Set<String>) -> [TakeItem] {
        players.filter { following.contains($0.id) }
            .flatMap { publicTakes(of: $0).prefix(2) }
            .sorted { $0.date > $1.date }
    }

    // MARK: Formatting

    private static let ro = Locale(identifier: "ro_RO")

    static func releaseText(_ album: CatalogAlbum) -> String {
        guard let d = album.released else { return album.kind.rawValue }
        return "\(album.kind.rawValue) · \(d.formatted(.dateTime.day().month(.abbreviated).year().locale(ro)))"
    }

    static func year(_ album: CatalogAlbum) -> String {
        album.released.map { String(Calendar.current.component(.year, from: $0)) } ?? "single"
    }

    static func length(_ seconds: Int) -> String { String(format: "%d:%02d", seconds / 60, seconds % 60) }

    static func count(_ n: Int) -> String { HomeFormat.score(n) }

    static func ago(_ d: Date) -> String {
        let s = -d.timeIntervalSinceNow
        if s < 3600 { return "acum \(max(1, Int(s / 60))) min" }
        if s < 86400 { return "acum \(Int(s / 3600)) h" }
        let days = Int(s / 86400)
        return days == 1 ? "ieri" : "acum \(days) zile"
    }

    // MARK: Data

    private static func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }
    private static func c(_ hex: String) -> Color { Color(hex: hex) }

    static let artists: [CatalogArtist] = [
        .init(id: "motans", name: "The Motans", origin: "Chișinău, Moldova", genre: "Pop · Alternative",
              colors: [c("#3DE0FF"), c("#0A3A5C")], emaWins: [], fans: 186_400, takes: 412_300),
        .init(id: "inna", name: "INNA", origin: "Mangalia, România", genre: "Dance · House",
              colors: [c("#FF2D6F"), c("#5A0A2A")], emaWins: [2009, 2010, 2015], fans: 254_800, takes: 468_900),
        .init(id: "carlas", name: "Carla's Dreams", origin: "Chișinău, Moldova", genre: "Pop · Hip hop",
              colors: [c("#B9A6FF"), c("#1A1240")], emaWins: [], fans: 201_300, takes: 351_700),
        .init(id: "delia", name: "Delia", origin: "București, România", genre: "Pop · Dance",
              colors: [c("#C6FF3D"), c("#1F3300")], emaWins: [], fans: 168_200, takes: 274_900),
        .init(id: "irina", name: "Irina Rimes", origin: "Florești, Moldova", genre: "Pop",
              colors: [c("#FFD23D"), c("#6A3A00")], emaWins: [], fans: 143_600, takes: 228_400),
        .init(id: "minelli", name: "Minelli", origin: "Slobozia, România", genre: "Dance-pop · House",
              colors: [c("#FF5A36"), c("#3A0A00")], emaWins: [], fans: 97_800, takes: 152_600),
        .init(id: "alina", name: "Alina Eremia", origin: "București, România", genre: "Pop · R&B",
              colors: [c("#9FB7FF"), c("#1B2350")], emaWins: [], fans: 88_400, takes: 131_200),

        .init(id: "emaa", name: "EMAA", origin: "Lugoj, România", genre: "Alt-pop · Indie",
              colors: [c("#7CF2C8"), c("#063A2A")], emaWins: [], fans: 21_400, takes: 18_900, isNew: true),
        .init(id: "theo", name: "Theo Rose", origin: "Ploiești, România", genre: "Pop",
              colors: [c("#FF9EC4"), c("#4A0A2A")], emaWins: [], fans: 34_800, takes: 27_300, isNew: true),
        .init(id: "roxen", name: "Roxen", origin: "Cluj-Napoca, România", genre: "Pop · Dance",
              colors: [c("#C08BFF"), c("#24083F")], emaWins: [], fans: 26_100, takes: 22_600, isNew: true),
        .init(id: "olivia", name: "Olivia Addams", origin: "București, România", genre: "Pop · Electronic",
              colors: [c("#FFB43A"), c("#4A2600")], emaWins: [], fans: 19_700, takes: 16_400, isNew: true),
    ]

    static let albums: [CatalogAlbum] = [
        .init(id: "motans-valuri-mari", artistId: "motans", title: "Valuri Mari", kind: .single, released: day(2019, 8, 2),
              colors: [c("#3DE0FF"), c("#0A3A5C")]),
        .init(id: "motans-mrs", artistId: "motans", title: "My Rhythm & Soul", kind: .album, released: day(2020, 8, 13),
              colors: [c("#FF7AB8"), c("#2A0A3A")]),
        .init(id: "motans-mgdq", artistId: "motans", title: "My Gorgeous Drama Queens", kind: .album, released: day(2018, 2, 28),
              colors: [c("#FFD23D"), c("#5A1A00")]),
        .init(id: "inna-heartbreaker", artistId: "inna", title: "Heartbreaker", kind: .album, released: day(2020, 11, 27),
              colors: [c("#FF2D6F"), c("#3A0010")]),
        .init(id: "inna-hot", artistId: "inna", title: "Hot", kind: .album, released: day(2009, 8, 4),
              colors: [c("#FF5A36"), c("#2A0A00")]),
        .init(id: "inna-club-rocker", artistId: "inna", title: "I Am the Club Rocker", kind: .album, released: day(2011, 9, 19),
              colors: [c("#FFD23D"), c("#4A1A00")]),
        .init(id: "inna-up", artistId: "inna", title: "Up", kind: .single, released: day(2021, 10, 29),
              colors: [c("#3DE0FF"), c("#2A0A4A")]),
        .init(id: "carlas-antiexemplu", artistId: "carlas", title: "Antiexemplu", kind: .album, released: day(2017, 5, 13),
              colors: [c("#B9A6FF"), c("#140A30")]),
        .init(id: "carlas-ngoc", artistId: "carlas", title: "Ngoc", kind: .album, released: day(2016, 5, 7),
              colors: [c("#3DB2FF"), c("#08203A")]),
        .init(id: "delia-flex", artistId: "delia", title: "FLEX", kind: .album, released: day(2023, 11, 7),
              colors: [c("#C6FF3D"), c("#102000")]),
        .init(id: "delia-7", artistId: "delia", title: "7", kind: .album, released: day(2020, 2, 11),
              colors: [c("#FF7AB8"), c("#3A0A3A")]),
        .init(id: "irina-cosmos", artistId: "irina", title: "Cosmos", kind: .album, released: day(2018, 12, 3),
              colors: [c("#5A6AFF"), c("#0A0A2A")]),
        .init(id: "irina-despre-el", artistId: "irina", title: "Despre El", kind: .album, released: day(2017, 10, 20),
              colors: [c("#F2D7A6"), c("#5A4020")]),
        .init(id: "minelli-sg2", artistId: "minelli", title: "Silver & Gold - Chapter II", kind: .album, released: day(2023, 3, 3),
              colors: [c("#D9D9E6"), c("#2A2A3A")]),
        .init(id: "minelli-rampampam", artistId: "minelli", title: "Rampampam", kind: .single, released: day(2021, 3, 18),
              colors: [c("#FF5A36"), c("#3A0A00")]),
        .init(id: "minelli-mmm", artistId: "minelli", title: "MMM", kind: .single, released: day(2022, 3, 18),
              colors: [c("#FF2D6F"), c("#2A0018")]),
        .init(id: "alina-dejavu", artistId: "alina", title: "Déjà Vu", kind: .album, released: day(2021, 5, 14),
              colors: [c("#9FB7FF"), c("#1B2350")]),

        .init(id: "emaa-zburatorul", artistId: "emaa", title: "Zburătorul", kind: .single, released: day(2021, 2, 17),
              colors: [c("#7CF2C8"), c("#063A2A")]),
        .init(id: "emaa-lejer", artistId: "emaa", title: "Cât mai lejer", kind: .single, released: day(2023, 6, 8),
              colors: [c("#C6FF3D"), c("#1A3300")]),
        .init(id: "emaa-fluturi", artistId: "emaa", title: "Fluturi", kind: .single, released: day(2026, 3, 24),
              colors: [c("#9FE8FF"), c("#0A2A4A")]),
        .init(id: "theo-dragoste", artistId: "theo", title: "Dragoste nouă", kind: .single, released: day(2025, 3, 27),
              colors: [c("#FF9EC4"), c("#4A0A2A")]),
        .init(id: "theo-rai", artistId: "theo", title: "Rai pe Pământ", kind: .single, released: day(2026, 3, 2),
              colors: [c("#FFE3A6"), c("#5A3A10")]),
        .init(id: "theo-ceai", artistId: "theo", title: "Ceai langa tine", kind: .single, released: day(2026, 7, 14),
              colors: [c("#FFB08A"), c("#4A1A0A")]),
        .init(id: "theo-club", artistId: "theo", title: "Nu mă duc la club", kind: .single, released: day(2024, 6, 15),
              colors: [c("#FF2D6F"), c("#3A0418")]),
        .init(id: "roxen-ufo", artistId: "roxen", title: "UFO", kind: .single, released: day(2022, 2, 10),
              colors: [c("#C08BFF"), c("#24083F")]),
        .init(id: "roxen-alt-dreams", artistId: "roxen", title: "Alternative Dreams", kind: .album, released: day(2024, 5, 10),
              colors: [c("#FF7AB8"), c("#1A0A3A")]),
        .init(id: "olivia-stranger", artistId: "olivia", title: "Stranger", kind: .single, released: day(2021, 4, 16),
              colors: [c("#FFB43A"), c("#4A2600")]),
        .init(id: "olivia-nsn", artistId: "olivia", title: "Never Say Never", kind: .single, released: day(2022, 2, 11),
              colors: [c("#3DE0FF"), c("#062A3A")]),
        .init(id: "olivia-fmo", artistId: "olivia", title: "Fool Me Once", kind: .single, released: day(2022, 6, 3),
              colors: [c("#FF5A36"), c("#3A0A00")]),
    ]

    static let tracks: [CatalogTrack] = [
        .init(id: "motans-valuri-mari", albumId: "motans-valuri-mari", artistId: "motans", title: "Valuri Mari", length: 231,
              chart: nil, songId: "valuri-mari", takes: 96_400, topScore: 9_870),
        .init(id: "motans-inainte", albumId: "motans-mrs", artistId: "motans", title: "Înainte Să Ne Fi Născut", length: 241,
              chart: nil, songId: nil, takes: 58_200, topScore: 9_640),
        .init(id: "motans-poem", albumId: "motans-mrs", artistId: "motans", title: "Poem (feat. Irina Rimes)", length: 220,
              chart: nil, songId: nil, takes: 41_700, topScore: 9_520),
        .init(id: "motans-jackpot", albumId: "motans-mrs", artistId: "motans", title: "Jackpot", length: 211,
              chart: nil, songId: nil, takes: 36_900, topScore: 9_470),
        .init(id: "motans-versus", albumId: "motans-mgdq", artistId: "motans", title: "Versus", length: 288,
              chart: nil, songId: nil, takes: 33_100, topScore: 9_410),
        .init(id: "motans-august", albumId: "motans-mgdq", artistId: "motans", title: "August", length: 240,
              chart: nil, songId: nil, takes: 38_600, topScore: 9_450),
        .init(id: "motans-weekend", albumId: "motans-mgdq", artistId: "motans", title: "Weekend (feat. Delia)", length: 215,
              chart: nil, songId: nil, takes: 44_800, topScore: 9_560),
        .init(id: "motans-nota", albumId: "motans-mgdq", artistId: "motans", title: "Nota De Plata (feat. INNA)", length: 195,
              chart: nil, songId: nil, takes: 52_300, topScore: 9_610),
        .init(id: "motans-drama", albumId: "motans-mgdq", artistId: "motans", title: "Drama Queen", length: 207,
              chart: nil, songId: nil, takes: 29_700, topScore: 9_360),

        .init(id: "inna-maza-jaja", albumId: "inna-heartbreaker", artistId: "inna", title: "Maza Jaja", length: 200,
              chart: nil, songId: nil, takes: 47_900, topScore: 9_590),
        .init(id: "inna-flashbacks", albumId: "inna-heartbreaker", artistId: "inna", title: "Flashbacks", length: 178,
              chart: ChartPeak(chart: "Russia Airplay", position: 1), songId: nil, takes: 88_400, topScore: 9_790),
        .init(id: "inna-gucci", albumId: "inna-heartbreaker", artistId: "inna", title: "Gucci Balenciaga", length: 170,
              chart: nil, songId: nil, takes: 39_200, topScore: 9_480),
        .init(id: "inna-heartbreaker", albumId: "inna-heartbreaker", artistId: "inna", title: "Heartbreaker", length: 181,
              chart: nil, songId: nil, takes: 34_600, topScore: 9_430),
        .init(id: "inna-hot", albumId: "inna-hot", artistId: "inna", title: "Hot", length: 217,
              chart: ChartPeak(chart: "Billboard Dance Airplay", position: 1), songId: nil, takes: 131_200, topScore: 9_900),
        .init(id: "inna-amazing", albumId: "inna-hot", artistId: "inna", title: "Amazing", length: 207,
              chart: ChartPeak(chart: "France SNEP", position: 2), songId: nil, takes: 72_800, topScore: 9_720),
        .init(id: "inna-10-minutes", albumId: "inna-hot", artistId: "inna", title: "10 Minutes", length: 199,
              chart: ChartPeak(chart: "France SNEP", position: 8), songId: nil, takes: 41_300, topScore: 9_500),
        .init(id: "inna-sun-is-up", albumId: "inna-club-rocker", artistId: "inna", title: "Sun Is Up", length: 225,
              chart: ChartPeak(chart: "UK Singles Chart", position: 15), songId: nil, takes: 84_700, topScore: 9_760),
        .init(id: "inna-up", albumId: "inna-up", artistId: "inna", title: "Up", length: 150,
              chart: ChartPeak(chart: "Poland Airplay", position: 1), songId: nil, takes: 57_900, topScore: 9_640),
        .init(id: "inna-deja-vu", albumId: "inna-hot", artistId: "inna", title: "Deja Vu (feat. Bob Taylor)", length: 262,
              chart: nil, songId: nil, takes: 31_400, topScore: 9_390),

        .init(id: "carlas-antiexemplu", albumId: "carlas-antiexemplu", artistId: "carlas", title: "Antiexemplu", length: 212,
              chart: nil, songId: nil, takes: 61_900, topScore: 9_700),
        .init(id: "carlas-imperfect", albumId: "carlas-antiexemplu", artistId: "carlas", title: "Imperfect", length: 214,
              chart: nil, songId: nil, takes: 43_500, topScore: 9_540),
        .init(id: "carlas-tu-si-eu", albumId: "carlas-antiexemplu", artistId: "carlas", title: "Tu Si Eu (feat. Inna)", length: 191,
              chart: nil, songId: nil, takes: 38_100, topScore: 9_460),
        .init(id: "carlas-inima", albumId: "carlas-antiexemplu", artistId: "carlas", title: "Inima (feat. Delia)", length: 262,
              chart: nil, songId: nil, takes: 35_800, topScore: 9_420),
        .init(id: "carlas-sub-pielea-mea", albumId: "carlas-ngoc", artistId: "carlas", title: "Sub Pielea Mea", length: 208,
              chart: ChartPeak(chart: "CIS Airplay", position: 1), songId: nil, takes: 117_800, topScore: 9_850),
        .init(id: "carlas-te-rog", albumId: "carlas-ngoc", artistId: "carlas", title: "Te Rog", length: 234,
              chart: nil, songId: nil, takes: 49_300, topScore: 9_580),
        .init(id: "carlas-aripile", albumId: "carlas-ngoc", artistId: "carlas", title: "Aripile", length: 212,
              chart: nil, songId: nil, takes: 27_400, topScore: 9_330),
        .init(id: "carlas-pohui", albumId: "carlas-ngoc", artistId: "carlas", title: "P.O.H.U.I. (feat. Inna)", length: 235,
              chart: nil, songId: nil, takes: 22_600, topScore: 9_200),

        .init(id: "delia-skndl", albumId: "delia-flex", artistId: "delia", title: "SKNDL", length: 129,
              chart: nil, songId: nil, takes: 28_900, topScore: 9_350),
        .init(id: "delia-erai", albumId: "delia-flex", artistId: "delia", title: "eRAI", length: 190,
              chart: nil, songId: nil, takes: 24_300, topScore: 9_270),
        .init(id: "delia-flex", albumId: "delia-flex", artistId: "delia", title: "Flex", length: 199,
              chart: nil, songId: nil, takes: 31_800, topScore: 9_410),
        .init(id: "delia-acadele", albumId: "delia-7", artistId: "delia", title: "Acadele", length: 164,
              chart: nil, songId: nil, takes: 64_100, topScore: 9_660),
        .init(id: "delia-ramai", albumId: "delia-7", artistId: "delia", title: "Ramai (feat. The Motans)", length: 208,
              chart: nil, songId: nil, takes: 59_300, topScore: 9_620),
        .init(id: "delia-fata", albumId: "delia-7", artistId: "delia", title: "Fata Lu' Tata", length: 224,
              chart: nil, songId: nil, takes: 33_700, topScore: 9_400),
        .init(id: "delia-despablito", albumId: "delia-7", artistId: "delia", title: "Despablito (feat. Grasu XXL)", length: 197,
              chart: nil, songId: nil, takes: 42_100, topScore: 9_510),

        .init(id: "irina-dorule", albumId: "irina-cosmos", artistId: "irina", title: "Dorule", length: 233,
              chart: nil, songId: nil, takes: 45_200, topScore: 9_550),
        .init(id: "irina-doctore", albumId: "irina-cosmos", artistId: "irina", title: "Ce Se Intampla Doctore", length: 198,
              chart: nil, songId: nil, takes: 37_900, topScore: 9_460),
        .init(id: "irina-dj", albumId: "irina-cosmos", artistId: "irina", title: "Cel Mai Bun DJ (feat. The Motans)", length: 194,
              chart: nil, songId: nil, takes: 51_600, topScore: 9_600),
        .init(id: "irina-visele", albumId: "irina-despre-el", artistId: "irina", title: "Visele", length: 199,
              chart: nil, songId: nil, takes: 68_300, topScore: 9_690),
        .init(id: "irina-iubirea", albumId: "irina-despre-el", artistId: "irina", title: "Iubirea Noastră Mută", length: 225,
              chart: nil, songId: nil, takes: 54_700, topScore: 9_630),
        .init(id: "irina-cosmos", albumId: "irina-despre-el", artistId: "irina", title: "Cosmos", length: 228,
              chart: nil, songId: nil, takes: 26_800, topScore: 9_310),
        .init(id: "irina-bandana", albumId: "irina-despre-el", artistId: "irina", title: "Bandana (feat. Killa Fonic)", length: 188,
              chart: nil, songId: nil, takes: 23_400, topScore: 9_250),

        .init(id: "minelli-rampampam", albumId: "minelli-rampampam", artistId: "minelli", title: "Rampampam", length: 200,
              chart: ChartPeak(chart: "Czech Radio Top 100", position: 1), songId: nil, takes: 102_600, topScore: 9_880),
        .init(id: "minelli-mmm", albumId: "minelli-mmm", artistId: "minelli", title: "MMM", length: 193,
              chart: ChartPeak(chart: "Poland Airplay", position: 1), songId: nil, takes: 46_200, topScore: 9_570),
        .init(id: "minelli-silver-gold", albumId: "minelli-sg2", artistId: "minelli", title: "Silver & Gold", length: 160,
              chart: nil, songId: nil, takes: 21_900, topScore: 9_220),
        .init(id: "minelli-think", albumId: "minelli-sg2", artistId: "minelli", title: "Think About U", length: 171,
              chart: nil, songId: nil, takes: 19_700, topScore: 9_150),
        .init(id: "minelli-deep-sea", albumId: "minelli-sg2", artistId: "minelli", title: "Deep Sea", length: 155,
              chart: nil, songId: nil, takes: 17_300, topScore: 9_110),
        .init(id: "minelli-maracatu", albumId: "minelli-sg2", artistId: "minelli", title: "Maracatu", length: 145,
              chart: nil, songId: nil, takes: 15_800, topScore: 9_060),

        .init(id: "alina-deja-vu", albumId: "alina-dejavu", artistId: "alina", title: "Déjà Vu", length: 160,
              chart: nil, songId: nil, takes: 36_400, topScore: 9_440),
        .init(id: "alina-bipolara", albumId: "alina-dejavu", artistId: "alina", title: "Bipolară", length: 181,
              chart: nil, songId: nil, takes: 28_100, topScore: 9_340),
        .init(id: "alina-arde", albumId: "alina-dejavu", artistId: "alina", title: "Arde", length: 166,
              chart: nil, songId: nil, takes: 21_500, topScore: 9_210),
        .init(id: "alina-printre", albumId: "alina-dejavu", artistId: "alina", title: "Printre Cuvinte", length: 168,
              chart: nil, songId: nil, takes: 18_900, topScore: 9_130),

        .init(id: "emaa-zburatorul", albumId: "emaa-zburatorul", artistId: "emaa", title: "Zburătorul", length: 189,
              chart: nil, songId: nil, takes: 8_400, topScore: 9_280),
        .init(id: "emaa-lejer", albumId: "emaa-lejer", artistId: "emaa", title: "Cât mai lejer (feat. Macanache)", length: 181,
              chart: nil, songId: nil, takes: 6_900, topScore: 9_190),
        .init(id: "emaa-fluturi", albumId: "emaa-fluturi", artistId: "emaa", title: "Fluturi", length: 155,
              chart: nil, songId: nil, takes: 3_600, topScore: 9_040),
        .init(id: "theo-dragoste", albumId: "theo-dragoste", artistId: "theo", title: "Dragoste nouă", length: 166,
              chart: nil, songId: nil, takes: 11_800, topScore: 9_330),
        .init(id: "theo-rai", albumId: "theo-rai", artistId: "theo", title: "Rai pe Pământ", length: 216,
              chart: nil, songId: nil, takes: 7_200, topScore: 9_160),
        .init(id: "theo-club", albumId: "theo-club", artistId: "theo", title: "Nu mă duc la club (feat. DOMINO & Alessandra)",
              length: 210, chart: nil, songId: "nu-ma-duc-la-club", takes: 23_500, topScore: 9_520),
        .init(id: "theo-ceai", albumId: "theo-ceai", artistId: "theo", title: "Ceai langa tine", length: 149,
              chart: nil, songId: nil, takes: 2_900, topScore: 8_980),
        .init(id: "roxen-ufo", albumId: "roxen-ufo", artistId: "roxen", title: "UFO", length: 172,
              chart: nil, songId: nil, takes: 9_600, topScore: 9_300),
        .init(id: "roxen-saruta-ma", albumId: "roxen-alt-dreams", artistId: "roxen", title: "Saruta-ma", length: 145,
              chart: nil, songId: nil, takes: 5_400, topScore: 9_120),
        .init(id: "olivia-stranger", albumId: "olivia-stranger", artistId: "olivia", title: "Stranger", length: 167,
              chart: ChartPeak(chart: "Poland Airplay", position: 1), songId: nil, takes: 12_300, topScore: 9_350),
        .init(id: "olivia-nsn", albumId: "olivia-nsn", artistId: "olivia", title: "Never Say Never", length: 197,
              chart: nil, songId: nil, takes: 6_100, topScore: 9_170),
        .init(id: "olivia-fmo", albumId: "olivia-fmo", artistId: "olivia", title: "Fool Me Once", length: 196,
              chart: nil, songId: nil, takes: 4_800, topScore: 9_090),
    ]

    static let players: [CatalogPlayer] = [
        .init(id: "regina.pupicilor", city: "București", colors: [c("#FFD23D"), c("#FF5A36")], publicTakes: 142, followers: 8_410, following: 213),
        .init(id: "mwah.master", city: "Cluj", colors: [c("#3DE0FF"), c("#0B4A66")], publicTakes: 64, followers: 3_870, following: 112),
        .init(id: "buzatul", city: "Iași", colors: [c("#C6FF3D"), c("#1F3300")], publicTakes: 81, followers: 2_940, following: 96),
        .init(id: "iris.sync", city: "Timișoara", colors: [c("#B9A6FF"), c("#3DE0FF")], publicTakes: 24, followers: 1_120, following: 340),
        .init(id: "pupic_pro", city: "Brașov", colors: [c("#FF2D6F"), c("#6A0026")], publicTakes: 57, followers: 2_210, following: 75),
        .init(id: "buze.de.aur", city: "Constanța", colors: [c("#FFD23D"), c("#3A1A00")], publicTakes: 38, followers: 980, following: 150),
    ]

    private static let extraHandles = ["vlad.lipsync", "dj.pupic", "ioana.buze", "sync.queen", "mihai.mwah", "lips.ro"]

    private static let artistsById = Dictionary(uniqueKeysWithValues: artists.map { ($0.id, $0) })
    private static let albumsById = Dictionary(uniqueKeysWithValues: albums.map { ($0.id, $0) })
    private static let tracksById = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
    private static let playersById = Dictionary(uniqueKeysWithValues: players.map { ($0.id, $0) })
}
