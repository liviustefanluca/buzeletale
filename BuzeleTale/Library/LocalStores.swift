import Foundation

/// Small JSON-file helpers shared by the local stores. Every read tolerates missing or corrupt files.
enum LibraryFiles {
    static var applicationSupport: URL {
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        return base.appendingPathComponent("BuzeleTale", isDirectory: true)
    }

    static func directory(_ name: String) -> URL {
        let url = applicationSupport.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// File-system-safe name for a song id.
    static func safeName(_ id: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let s = String(id.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        return s.isEmpty ? "_" : s
    }

    static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            print("[Library] corrupt file \(url.lastPathComponent): \(error)")
            return nil
        }
    }

    static func write<T: Encodable>(_ value: T, to url: URL) {
        do {
            let data = try JSONEncoder().encode(value)
            try data.write(to: url, options: .atomic)
        } catch {
            print("[Library] could not write \(url.lastPathComponent): \(error)")
        }
    }
}

// MARK: - Leaderboard

/// One JSON file per song in Application Support/BuzeleTale/Leaderboards.
/// Sorted by score (high first), then date (earlier first). Keeps the top 100.
/// Only the top `logsKept` entries keep their full `TakeLog` (the ghost race needs #1), to keep files small.
final class LocalLeaderboard: LeaderboardStoring {
    static let maxEntries = 100
    static let logsKept = 5
    static let recentLogsKept = 10

    private let dir: URL
    private let lock = NSLock()
    private var cache: [String: [LeaderboardEntry]] = [:]

    init(directory: URL? = nil) {
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            dir = directory
        } else {
            dir = LibraryFiles.directory("Leaderboards")
        }
    }

    private func url(_ songId: String) -> URL {
        dir.appendingPathComponent(LibraryFiles.safeName(songId) + ".json")
    }

    static func sorted(_ entries: [LeaderboardEntry]) -> [LeaderboardEntry] {
        entries.sorted { a, b in
            a.score != b.score ? a.score > b.score : a.date < b.date
        }
    }

    private func load(_ songId: String) -> [LeaderboardEntry] {
        if let cached = cache[songId] { return cached }
        let entries = Self.sorted(LibraryFiles.read([LeaderboardEntry].self, from: url(songId)) ?? [])
        cache[songId] = entries
        return entries
    }

    func entries(songId: String) -> [LeaderboardEntry] {
        lock.lock(); defer { lock.unlock() }
        return load(songId)
    }

    @discardableResult
    func submit(_ entry: LeaderboardEntry) -> Int {
        lock.lock(); defer { lock.unlock() }
        var list = load(entry.songId).filter { $0.id != entry.id }
        list.append(entry)
        list = Self.sorted(list)
        let rank = (list.firstIndex { $0.id == entry.id } ?? list.count - 1) + 1
        if list.count > Self.maxEntries { list.removeLast(list.count - Self.maxEntries) }
        // Keep full logs for the top entries (ghost race) and the most recent takes (scoring tuning).
        let recent = Set(list.sorted { $0.date > $1.date }.prefix(Self.recentLogsKept).map(\.id))
        for i in list.indices where i >= Self.logsKept && !recent.contains(list[i].id) { list[i].log = nil }
        cache[entry.songId] = list
        LibraryFiles.write(list, to: url(entry.songId))
        return rank
    }

    func prospectiveRank(songId: String, score: Int) -> Int {
        lock.lock(); defer { lock.unlock() }
        return 1 + load(songId).filter { $0.score > score }.count
    }

    /// Removes every entry for a song (debug / demo reset).
    func reset(songId: String) {
        lock.lock(); defer { lock.unlock() }
        cache[songId] = []
        try? FileManager.default.removeItem(at: url(songId))
    }
}

// MARK: - References

/// One JSON file per song in Application Support/BuzeleTale/References.
final class LocalReferenceStore: ReferenceStoring {
    private let dir: URL
    private let lock = NSLock()
    private var cache: [String: ReferenceTrack?] = [:]

    init(directory: URL? = nil) {
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            dir = directory
        } else {
            dir = LibraryFiles.directory("References")
        }
    }

    private func url(_ songId: String) -> URL {
        dir.appendingPathComponent(LibraryFiles.safeName(songId) + ".json")
    }

    func reference(songId: String) -> ReferenceTrack? {
        lock.lock(); defer { lock.unlock() }
        if let cached = cache[songId] { return cached }
        let track = LibraryFiles.read(ReferenceTrack.self, from: url(songId))
        cache[songId] = .some(track)
        return track
    }

    func save(_ track: ReferenceTrack) {
        lock.lock(); defer { lock.unlock() }
        cache[track.songId] = .some(track)
        LibraryFiles.write(track, to: url(track.songId))
    }

    func delete(songId: String) {
        lock.lock(); defer { lock.unlock() }
        cache[songId] = .some(nil)
        try? FileManager.default.removeItem(at: url(songId))
    }
}

// MARK: - Profile

/// Stores the player's handle in UserDefaults, without the leading @.
final class LocalProfile: ProfileStoring {
    private let defaults: UserDefaults
    private let key = "buzeletale.profile.handle"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var handle: String? {
        get {
            guard let h = defaults.string(forKey: key).map(Self.normalize), !h.isEmpty else { return nil }
            return h
        }
        set {
            let h = newValue.map(Self.normalize) ?? ""
            if h.isEmpty { defaults.removeObject(forKey: key) } else { defaults.set(h, forKey: key) }
            FanBridge.publish(handle: h.isEmpty ? nil : h)
        }
    }

    /// Trims whitespace and leading @ characters.
    static func normalize(_ s: String) -> String {
        var h = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while h.hasPrefix("@") { h.removeFirst() }
        return h
    }

    /// 2–24 characters: ASCII letters, digits, "." and "_".
    static func isValid(_ s: String) -> Bool {
        let h = normalize(s)
        guard (2...24).contains(h.count) else { return false }
        return h.unicodeScalars.allSatisfy { c in
            (c.isASCII && CharacterSet.alphanumerics.contains(c)) || c == "." || c == "_"
        }
    }
}
