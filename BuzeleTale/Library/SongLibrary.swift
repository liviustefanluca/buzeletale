import Foundation

/// Song manifest, `song-<id>.json`. File names are relative to the manifest's folder.
///
///     {
///       "id": "demo-buzele",
///       "title": "Buzele Tale (demo)",
///       "artist": "BuzeleTale Crew",
///       "audio": "demo-buzele.m4a",
///       "vocal": "demo-buzele-vocal.m4a",   // optional isolated vocal stem
///       "lrc": "demo-buzele.lrc",
///       "takeStart": 4.2,                   // optional, seconds
///       "takeEnd": 26.11,                   // optional, seconds
///       "coverHex": "#FF2D6F",              // optional
///       "background": "demo-buzele-bg.jpg", // optional photo behind the cover
///       "logo": "demo-buzele-logo.png"      // optional artist logo, shown in a circle
///     }
struct SongManifest: Codable, Hashable {
    var id: String
    var title: String?
    var artist: String?
    var audio: String
    var vocal: String?
    var lrc: String
    var takeStart: TimeInterval?
    var takeEnd: TimeInterval?
    var coverHex: String?
    /// Optional words JSON from tools/force_align.py: exact word times plus per-letter phones.
    var words: String?
    var prepSeconds: TimeInterval?
    var tailSeconds: TimeInterval?
    /// Optional cover artwork: a background photo and an artist logo (image files next to the manifest).
    var background: String?
    var logo: String?
}

/// Bundled songs (`song-*.json` in the app bundle) plus songs the team drops into the app's
/// Documents folder with Finder file sharing or the Files app:
/// - `Documents/Songs/<any folder>/song-<id>.json` (+ the audio, vocal and LRC files it names), or
/// - just `<name>.m4a|mp3|wav|aac` + `<name>.lrc` side by side anywhere under Documents
///   (optional stem `<name>-vocal.<ext>`); title/artist come from the LRC `[ti:]`/`[ar:]` tags.
/// A user song with the same id as a bundled one replaces it.
final class SongLibrary: SongLibraryProviding {
    static let audioExtensions = ["m4a", "mp3", "wav", "aac", "caf", "aif", "aiff", "mp4"]
    /// Lead-in kept before the first word when a take section is guessed.
    static let defaultLeadIn: TimeInterval = 1.0
    static let defaultMaxTake: TimeInterval = 45

    private let lock = NSLock()
    private var cache: [Song]?
    private let bundle: Bundle
    private let documents: URL?

    init(bundle: Bundle = .main, documents: URL? = nil) {
        self.bundle = bundle
        self.documents = documents ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        Self.prepareSongsFolder(in: self.documents)
    }

    func allSongs() -> [Song] {
        lock.lock(); defer { lock.unlock() }
        if let cache { return cache }
        let songs = loadAll()
        cache = songs
        return songs
    }

    func song(id: String) -> Song? {
        allSongs().first { $0.id == id }
    }

    /// Forget the cache and rescan the bundle and Documents.
    @discardableResult
    func reload() -> [Song] {
        lock.lock()
        cache = nil
        lock.unlock()
        return allSongs()
    }

    // MARK: - Loading

    private func loadAll() -> [Song] {
        var bundled: [Song] = []
        let manifests = (bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("song-") }
        for url in manifests {
            if let s = Self.loadManifest(at: url) { bundled.append(s) }
        }
        bundled.sort { $0.id < $1.id }

        var user: [Song] = []
        if let documents { user = Self.scanUserSongs(in: documents) }
        user.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }

        let userIds = Set(user.map(\.id))
        // Real tracks first: they are what the demo is about.
        return user + bundled.filter { !userIds.contains($0.id) }
    }

    static func loadManifest(at url: URL) -> Song? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let manifest: SongManifest
        do {
            manifest = try JSONDecoder().decode(SongManifest.self, from: data)
        } catch {
            print("[SongLibrary] bad manifest \(url.lastPathComponent): \(error)")
            return nil
        }
        let dir = url.deletingLastPathComponent()
        let audio = dir.appendingPathComponent(manifest.audio)
        let lrc = dir.appendingPathComponent(manifest.lrc)
        let vocal = manifest.vocal.map { dir.appendingPathComponent($0) }
        let wordsURL = manifest.words.map { dir.appendingPathComponent($0) }
        guard var song = makeSong(manifest: manifest, audio: audio, vocal: vocal, lrc: lrc, wordsJSON: wordsURL) else {
            return nil
        }
        let fm = FileManager.default
        func existing(_ name: String?) -> URL? {
            guard let name else { return nil }
            let u = dir.appendingPathComponent(name)
            guard fm.fileExists(atPath: u.path) else {
                print("[SongLibrary] \(manifest.id): missing image \(name)")
                return nil
            }
            return u
        }
        song.backgroundURL = existing(manifest.background)
        song.logoURL = existing(manifest.logo)
        return song
    }

    private struct AlignedWords: Decodable {
        struct W: Decodable { var start: TimeInterval; var end: TimeInterval; var phones: [PhoneSpan]? }
        /// True once BuzeleTale Studio has saved the file: each sound then has its own end (gaps allowed).
        /// The aligner's own ends are just one frame long, so without the flag a sound lasts until the next one.
        var phoneEnds: Bool?
        var words: [W]
    }

    /// Replaces word times with the aligner's and attaches per-letter phones (same word order as the LRC).
    static func applyAlignedWords(_ lines: [LyricLine], from url: URL?) -> [LyricLine] {
        guard let url, let data = try? Data(contentsOf: url),
              let aligned = try? JSONDecoder().decode(AlignedWords.self, from: data) else { return lines }
        let count = lines.reduce(0) { $0 + $1.words.count }
        guard aligned.words.count == count else {
            print("[SongLibrary] words JSON has \(aligned.words.count) words, LRC has \(count); ignoring phones")
            return lines
        }
        var k = 0
        return lines.map { line in
            var line = line
            line.words = line.words.map { w in
                var w = w
                let a = aligned.words[k]; k += 1
                w.start = a.start; w.end = a.end
                if let ph = a.phones, !ph.isEmpty {
                    w.phones = ph.enumerated().map { i, p in
                        if aligned.phoneEnds == true, p.end > p.start { return p }   // Studio clip: its own start and end
                        // Aligner output: a letter lasts until the next one starts; the last one until the word ends.
                        return PhoneSpan(ch: p.ch, start: p.start, end: i + 1 < ph.count ? max(p.start + 0.02, ph[i + 1].start) : max(p.start + 0.04, a.end), v: p.v)
                    }
                }
                return w
            }
            return line
        }
    }

    static func makeSong(manifest: SongManifest, audio: URL, vocal: URL?, lrc: URL, wordsJSON: URL? = nil) -> Song? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: audio.path) else {
            print("[SongLibrary] \(manifest.id): missing audio \(audio.lastPathComponent)")
            return nil
        }
        guard let doc = LRCParser.parseDocument(contentsOf: lrc), !doc.lines.isEmpty else {
            print("[SongLibrary] \(manifest.id): missing or empty LRC \(lrc.lastPathComponent)")
            return nil
        }
        let vocalURL = vocal.flatMap { fm.fileExists(atPath: $0.path) ? $0 : nil }
        let lines = applyAlignedWords(doc.lines, from: wordsJSON)
        let words = lines.flatMap(\.words)
        let firstStart = words.first?.start ?? 0
        let lastEnd = words.last?.end ?? 0

        var takeStart = manifest.takeStart ?? max(0, firstStart - defaultLeadIn)
        var takeEnd = manifest.takeEnd ?? min(lastEnd + 0.5, takeStart + defaultMaxTake)
        if takeEnd <= takeStart {
            takeStart = max(0, firstStart - defaultLeadIn)
            takeEnd = lastEnd + 0.5
        }

        return Song(id: manifest.id,
                    title: manifest.title ?? doc.title ?? manifest.id,
                    artist: manifest.artist ?? doc.artist ?? "",
                    audioURL: audio,
                    vocalURL: vocalURL,
                    lines: lines,
                    takeStart: takeStart,
                    takeEnd: takeEnd,
                    coverHex: manifest.coverHex ?? coverHex(for: manifest.id),
                    prepSeconds: manifest.prepSeconds ?? 3,
                    tailSeconds: manifest.tailSeconds ?? 2.5)
    }

    /// Finds manifests and bare audio+LRC pairs under Documents (at most 4 levels deep).
    static func scanUserSongs(in documents: URL) -> [Song] {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: documents,
                                    includingPropertiesForKeys: [.isDirectoryKey],
                                    options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var manifests: [URL] = []
        var lrcs: [URL] = []
        for case let url as URL in e {
            if e.level > 4 { e.skipDescendants(); continue }
            let name = url.lastPathComponent
            let ext = url.pathExtension.lowercased()
            if ext == "json" && name.hasPrefix("song-") { manifests.append(url) }
            if ext == "lrc" { lrcs.append(url) }
        }

        var songs: [String: Song] = [:]
        var usedLRC = Set<String>()
        for url in manifests.sorted(by: { $0.path < $1.path }) {
            if let data = try? Data(contentsOf: url),
               let m = try? JSONDecoder().decode(SongManifest.self, from: data) {
                usedLRC.insert(url.deletingLastPathComponent().appendingPathComponent(m.lrc).standardizedFileURL.path)
            }
            if let s = loadManifest(at: url) { songs[s.id] = s }
        }

        // Bare pairs: <name>.lrc next to <name>.<audio ext>.
        for lrc in lrcs.sorted(by: { $0.path < $1.path }) where !usedLRC.contains(lrc.standardizedFileURL.path) {
            let base = lrc.deletingPathExtension()
            let name = base.lastPathComponent
            guard let audio = firstExisting(base: base, suffix: "") else { continue }
            let vocal = firstExisting(base: base, suffix: "-vocal")
            let id = "user-" + name
            guard songs[id] == nil else { continue }
            let manifest = SongManifest(id: id, title: nil, artist: nil, audio: audio.lastPathComponent,
                                        vocal: vocal?.lastPathComponent, lrc: lrc.lastPathComponent,
                                        takeStart: nil, takeEnd: nil, coverHex: nil,
                                        words: nil, prepSeconds: nil, tailSeconds: nil)
            if var s = makeSong(manifest: manifest, audio: audio, vocal: vocal, lrc: lrc) {
                if s.title == id { s.title = name }
                songs[id] = s
            }
        }
        return Array(songs.values)
    }

    private static func firstExisting(base: URL, suffix: String) -> URL? {
        let dir = base.deletingLastPathComponent()
        let name = base.lastPathComponent + suffix
        for ext in audioExtensions {
            for e in [ext, ext.uppercased()] {
                let u = dir.appendingPathComponent(name).appendingPathExtension(e)
                if FileManager.default.fileExists(atPath: u.path) { return u }
            }
        }
        return nil
    }

    /// Stable neon color picked from the id.
    static func coverHex(for id: String) -> String {
        let palette = ["#FF2D6F", "#C6FF3D", "#3DE0FF", "#FF5A36", "#B04DFF", "#FFD23D"]
        let sum = id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7FFF_FFFF }
        return palette[sum % palette.count]
    }

    /// Creates Documents/Songs with a short how-to, so the folder shows up in Finder and Files.
    private static func prepareSongsFolder(in documents: URL?) {
        guard let documents else { return }
        let fm = FileManager.default
        let songs = documents.appendingPathComponent("Songs", isDirectory: true)
        try? fm.createDirectory(at: songs, withIntermediateDirectories: true)
        let readme = songs.appendingPathComponent("CUM-ADAUGI-O-PIESA.txt")
        guard !fm.fileExists(atPath: readme.path) else { return }
        let text = """
        Adaugă o piesă în BuzeleTale

        Varianta simplă: pune aici piesa.m4a (sau .mp3) și piesa.lrc cu același nume.
        Opțional: piesa-vocal.m4a (doar vocea) pentru un scor mai bun.
        Titlul și artistul vin din etichetele [ti:] și [ar:] din LRC.

        Varianta completă: un folder cu song-<id>.json, de forma:
        {
          "id": "motans-refren",
          "title": "Titlul piesei",
          "artist": "The Motans",
          "audio": "piesa.m4a",
          "vocal": "piesa-vocal.m4a",
          "lrc": "piesa.lrc",
          "takeStart": 42.0,
          "takeEnd": 64.0,
          "coverHex": "#FF2D6F"
        }
        Lasă 3-4 secunde de muzică înainte de takeStart (numărătoarea 3-2-1).
        Trage în jos pe ecranul principal ca să reîncarci lista.
        """
        try? text.write(to: readme, atomically: true, encoding: .utf8)
    }
}
