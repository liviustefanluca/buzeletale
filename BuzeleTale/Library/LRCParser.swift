import Foundation

/// Parsed LRC file: lyric lines plus the metadata tags the library cares about.
struct LRCDocument: Hashable {
    var title: String?
    var artist: String?
    var lines: [LyricLine]
}

/// Parses LRC lyrics into `LyricLine`/`LyricWord`.
///
/// Supported:
/// - Enhanced (word-level) LRC: `[00:12.30]<00:12.30>Buze <00:12.80>tale <00:13.40>`.
///   A word ends where the next word tag starts; a trailing empty tag is the end of the last word.
///   Without a trailing tag the last word lasts 0.4 s (never past the next line).
/// - Plain line-level LRC: `[00:12.30]Buzele tale`. The words are spread evenly until the next
///   line's time (at most `maxPlainWordDuration` per word, so instrumental gaps are not swallowed).
/// - Several time tags on one plain line (`[00:12.30][00:40.10]refren`), `[offset:+250]`,
///   metadata tags (`[ar:]`, `[ti:]`, `[al:]`, `[by:]`, `[length:]`, ...), CRLF, BOM.
/// Word ids are global (0-based, in time order) across the song.
enum LRCParser {
    static let lastWordDefaultDuration: TimeInterval = 0.4
    static let maxPlainWordDuration: TimeInterval = 1.0
    static let minWordDuration: TimeInterval = 0.05

    static func parse(_ text: String) -> [LyricLine] {
        parseDocument(text).lines
    }

    static func parse(contentsOf url: URL) -> [LyricLine]? {
        parseDocument(contentsOf: url)?.lines
    }

    static func parseDocument(contentsOf url: URL) -> LRCDocument? {
        guard let data = try? Data(contentsOf: url), let text = decode(data) else { return nil }
        return parseDocument(text)
    }

    /// UTF-8 first, then the encodings Romanian LRC files usually come in.
    static func decode(_ data: Data) -> String? {
        for enc in [String.Encoding.utf8, .utf16, .windowsCP1250, .isoLatin2, .windowsCP1252] {
            if let s = String(data: data, encoding: enc) { return s }
        }
        return nil
    }

    // MARK: - Parsing

    private struct Segment {
        var time: TimeInterval
        var text: String
    }

    private struct RawLine {
        var time: TimeInterval
        /// Text before the first word tag (plain lines: the whole text).
        var lead: String
        /// Word-tag segments; empty for plain lines.
        var segments: [Segment]
        var order: Int
        var isEnhanced: Bool { !segments.isEmpty }
        var isEmpty: Bool {
            lead.trimmingCharacters(in: .whitespaces).isEmpty
                && segments.allSatisfy { $0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        }
    }

    static func parseDocument(_ text: String) -> LRCDocument {
        var title: String?
        var artist: String?
        var offset: TimeInterval = 0
        var raws: [RawLine] = []

        let body = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        var order = 0
        for rawLine in body.components(separatedBy: .newlines) {
            var rest = Substring(rawLine.trimmingCharacters(in: .whitespaces))
            var times: [TimeInterval] = []
            // Leading [..] tags: time tags or metadata.
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let content = rest[rest.index(after: rest.startIndex)..<close]
                rest = rest[rest.index(after: close)...]
                if let t = parseTime(content) {
                    times.append(t)
                } else if let colon = content.firstIndex(of: ":") {
                    let key = content[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    let value = content[content.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    switch key {
                    case "ti": title = value.isEmpty ? nil : value
                    case "ar": artist = value.isEmpty ? nil : value
                    case "offset": offset = (Double(value) ?? 0) / 1000
                    default: break
                    }
                }
            }
            guard !times.isEmpty else { continue }

            let (lead, segments) = splitWordTags(rest)
            if segments.isEmpty {
                for t in times {
                    raws.append(RawLine(time: t, lead: lead, segments: [], order: order))
                    order += 1
                }
            } else {
                raws.append(RawLine(time: times[0], lead: lead, segments: segments, order: order))
                order += 1
            }
        }

        // Positive offset means lyrics show earlier.
        if offset != 0 {
            for i in raws.indices {
                raws[i].time = max(0, raws[i].time - offset)
                for j in raws[i].segments.indices {
                    raws[i].segments[j].time = max(0, raws[i].segments[j].time - offset)
                }
            }
        }
        raws.sort { $0.time != $1.time ? $0.time < $1.time : $0.order < $1.order }

        var lines: [LyricLine] = []
        var wordId = 0
        for (i, raw) in raws.enumerated() where !raw.isEmpty {
            // Next line boundary: the next raw line (empty ones count, they mark ends).
            let nextTime: TimeInterval? = raws[(i + 1)...].first(where: { $0.time > raw.time })?.time
            let words = raw.isEnhanced
                ? enhancedWords(raw, nextLineTime: nextTime)
                : plainWords(raw, nextLineTime: nextTime)
            guard !words.isEmpty else { continue }
            var numbered: [LyricWord] = []
            for w in words {
                numbered.append(LyricWord(id: wordId, text: w.text, start: w.start, end: w.end))
                wordId += 1
            }
            lines.append(LyricLine(id: lines.count, words: numbered))
        }
        return LRCDocument(title: title, artist: artist, lines: lines)
    }

    private typealias TimedText = (text: String, start: TimeInterval, end: TimeInterval)

    private static func tokens(_ s: String) -> [String] {
        s.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
    }

    /// Spread `toks` evenly over [start, end].
    private static func spread(_ toks: [String], start: TimeInterval, end: TimeInterval) -> [TimedText] {
        guard !toks.isEmpty else { return [] }
        let span = max(end - start, minWordDuration * Double(toks.count))
        let step = span / Double(toks.count)
        return toks.enumerated().map { i, t in
            (t, start + step * Double(i), start + step * Double(i + 1))
        }
    }

    private static func plainWords(_ raw: RawLine, nextLineTime: TimeInterval?) -> [TimedText] {
        let toks = tokens(raw.lead)
        guard !toks.isEmpty else { return [] }
        let cap = maxPlainWordDuration * Double(toks.count)
        let available = nextLineTime.map { $0 - raw.time } ?? lastWordDefaultDuration * Double(toks.count)
        return spread(toks, start: raw.time, end: raw.time + min(cap, max(available, 0)))
    }

    private static func enhancedWords(_ raw: RawLine, nextLineTime: TimeInterval?) -> [TimedText] {
        var segs = raw.segments
        let leadToks = tokens(raw.lead)
        if !leadToks.isEmpty {
            segs.insert(Segment(time: raw.time, text: raw.lead), at: 0)
        }
        var out: [TimedText] = []
        for (i, seg) in segs.enumerated() {
            let toks = tokens(seg.text)
            guard !toks.isEmpty else { continue }
            let end: TimeInterval
            if i + 1 < segs.count {
                end = segs[i + 1].time
            } else {
                var e = seg.time + lastWordDefaultDuration * Double(toks.count)
                if let n = nextLineTime, n > seg.time { e = min(e, n) }
                end = e
            }
            out += spread(toks, start: seg.time, end: max(end, seg.time + minWordDuration))
        }
        return out
    }

    /// Splits `text <t1>w1 <t2>w2 <t3>` into lead text and (time, text) segments.
    private static func splitWordTags(_ s: Substring) -> (String, [Segment]) {
        var lead = ""
        var segments: [Segment] = []
        var current = ""
        var rest = s
        while let open = rest.firstIndex(of: "<") {
            guard let close = rest[open...].firstIndex(of: ">"),
                  let t = parseTime(rest[rest.index(after: open)..<close]) else {
                // Not a time tag: keep the "<" as text.
                current += rest[...open]
                rest = rest[rest.index(after: open)...]
                continue
            }
            current += rest[..<open]
            if segments.isEmpty { lead = current } else { segments[segments.count - 1].text = current }
            current = ""
            segments.append(Segment(time: t, text: ""))
            rest = rest[rest.index(after: close)...]
        }
        current += rest
        if segments.isEmpty { lead = current } else { segments[segments.count - 1].text = current }
        return (lead.trimmingCharacters(in: .whitespaces), segments)
    }

    /// `mm:ss`, `mm:ss.xx`, `mm:ss.xxx`, `mm:ss:xx` (centiseconds), `hh:mm:ss.xx`.
    static func parseTime(_ s: Substring) -> TimeInterval? {
        let parts = s.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        func num(_ p: Substring) -> Double? {
            guard !p.isEmpty, p.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else { return nil }
            return Double(p)
        }
        switch parts.count {
        case 2:
            guard let m = num(parts[0]), let sec = num(parts[1]), !parts[0].contains(".") else { return nil }
            return m * 60 + sec
        case 3:
            guard let a = num(parts[0]), let b = num(parts[1]), let c = num(parts[2]) else { return nil }
            if parts[2].contains(".") { return a * 3600 + b * 60 + c }
            let frac = c / pow(10, Double(parts[2].count))
            return a * 60 + b + frac
        default:
            return nil
        }
    }
}
