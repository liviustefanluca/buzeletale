import UIKit

/// Licensed media supplied by the label (lyrics, cover art).
///
/// Drop files into `BuzeleTaleStudio/Resources/` and rebuild:
/// - Lyrics: `Lyrics/<song-id>.lrc` — same LRC format as the player app (plain or word-level).
/// - Covers: `Covers/<release-id>.jpg` or `.png`, or an asset named `cover-<release-id>`.
/// Ids are in `MotansCatalog.swift` (e.g. song `poem`, release `mrs`).
/// Anything missing falls back to section labels and gradient covers.
enum LicensedMedia {
    struct Line {
        let seconds: Int
        let text: String
    }

    private static var lyricsCache: [String: [Line]] = [:]

    static func lyrics(for songId: String) -> [Line]? {
        if let hit = lyricsCache[songId] { return hit.isEmpty ? nil : hit }
        let url = Bundle.main.url(forResource: songId, withExtension: "lrc")
            ?? Bundle.main.url(forResource: songId, withExtension: "lrc", subdirectory: "Lyrics")
        let lines = url.flatMap(read) ?? []
        lyricsCache[songId] = lines
        return lines.isEmpty ? nil : lines
    }

    /// A bundled label image by base name (`<name>.jpg`), cached.
    static func image(_ name: String) -> UIImage? {
        if let hit = imageCache[name] { return hit }
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg"),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        imageCache[name] = img
        return img
    }
    nonisolated(unsafe) private static var imageCache: [String: UIImage] = [:]

    static func cover(for releaseId: String) -> UIImage? {
        if let img = imageCache["cover:" + releaseId] { return img }
        if let img = UIImage(named: "cover-\(releaseId)") { return img }
        for ext in ["jpg", "jpeg", "png"] {
            if let url = Bundle.main.url(forResource: releaseId, withExtension: ext)
                ?? Bundle.main.url(forResource: releaseId, withExtension: ext, subdirectory: "Covers"),
               let img = UIImage(contentsOfFile: url.path) {
                imageCache["cover:" + releaseId] = img
                return img
            }
        }
        return nil
    }

    /// Line-level read of an LRC file: `[mm:ss.xx]` times, word tags `<..>` stripped,
    /// metadata tags skipped, several time tags per line expanded.
    private static func read(_ url: URL) -> [Line]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let text = [String.Encoding.utf8, .utf16, .windowsCP1250, .isoLatin2]
            .lazy.compactMap { String(data: data, encoding: $0) }.first ?? ""
        var out: [Line] = []
        for raw in text.components(separatedBy: .newlines) {
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            var times: [Int] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let t = seconds(tag) { times.append(t) }
                rest = rest[rest.index(after: close)...]
            }
            let words = rest.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            guard !times.isEmpty, !words.isEmpty else { continue }
            out += times.map { Line(seconds: $0, text: words) }
        }
        return out.sorted { $0.seconds < $1.seconds }
    }

    private static func seconds(_ tag: Substring) -> Int? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2, let m = Int(parts[0]), let s = Double(parts[1]) else { return nil }
        return m * 60 + Int(s)
    }
}
