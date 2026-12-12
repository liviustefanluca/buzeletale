import AVFoundation
import Foundation

/// One word as the web Studio (tools/timing_editor) reads and writes it. Times are song seconds.
struct EditorWord: Codable, Hashable {
    struct Phone: Codable, Hashable {
        var ch: String
        var start: Double
        var end: Double
        var v: String?
    }
    var line: Int
    var text: String
    var start: Double
    var end: Double
    var score: Double?
    var phones: [Phone]?
}

/// A song the label already delivered, aligned (words + isolated voice). When an upload matches it,
/// the "AI" step uses this instead of guessing.
struct LicensedPackage {
    let id: String
    let title: String
    let releaseId: String
    let take: ClosedRange<Double>
    let words: [EditorWord]
    let vocal: URL?

    static func recognize(fileName: String) -> LicensedPackage? {
        let key = fileName.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        guard key.contains("valuri mari"),
              let url = Bundle.main.url(forResource: "valuri-mari-words", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let doc = try? JSONDecoder().decode(WordsDoc.self, from: data)
        else { return nil }
        return LicensedPackage(id: "valuri-mari", title: "Valuri Mari", releaseId: "s-valuri-mari",
                               take: 34...70, words: doc.words,
                               vocal: Bundle.main.url(forResource: "valuri-mari-vocal", withExtension: "m4a"))
    }

    private struct WordsDoc: Decodable { let words: [EditorWord] }
}

@Observable
final class SnippetDraft {
    let source: URL
    let fileName: String
    let package: LicensedPackage?
    var title: String
    var duration: Double = 0
    var peaks: [Float] = []
    var start: Double = 0
    var end: Double = 30
    var lyrics = ""

    // Filled by the analysis step.
    var words: [EditorWord] = []
    var mixWAV: URL?
    var vocalsWAV: URL?
    var savedInStudio = false

    static let minLength = 8.0
    static let maxLength = 60.0

    init(source: URL) {
        self.source = source
        fileName = source.deletingPathExtension().lastPathComponent
        package = LicensedPackage.recognize(fileName: fileName)
        title = package?.title ?? fileName.replacingOccurrences(of: "_", with: " ")
    }

    var length: Double { end - start }
    var phoneCount: Int { words.reduce(0) { $0 + ($1.phones?.count ?? 0) } }
    var lineCount: Int { Set(words.map(\.line)).count }
    var needsLyrics: Bool { package == nil }

    func loadWaveform() async throws {
        let src = source
        let (dur, pk) = try await Task.detached { try AudioTools.peaks(url: src, bins: 240) }.value
        duration = dur
        peaks = pk
        if let p = package, p.take.upperBound <= dur {
            start = p.take.lowerBound
            end = p.take.upperBound
        } else {
            start = (dur * 0.3).rounded()
            end = min(dur, start + 30)
        }
    }

    /// The pitch's "AI": cuts the stems for the range and lays the words on it.
    func analyze() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("snippet-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let mix = dir.appendingPathComponent("mix.wav")
        let vocals = dir.appendingPathComponent("vocals.wav")
        let (src, a, b) = (source, start, end)
        let vocalSrc = package?.vocal
        try await Task.detached {
            try AudioTools.excerptWAV(src: src, from: a, to: b, dest: mix)
            try AudioTools.excerptWAV(src: vocalSrc ?? src, from: a, to: b, dest: vocals)
        }.value
        mixWAV = mix
        vocalsWAV = vocals

        if let p = package {
            let inRange = p.words.filter { $0.start >= a - 0.05 && $0.end <= b + 0.05 }
            if !inRange.isEmpty {
                words = renumberLines(inRange)
                return
            }
        }
        words = Self.layOut(lyrics: lyrics, from: a, to: b)
    }

    private func renumberLines(_ ws: [EditorWord]) -> [EditorWord] {
        let order = Array(Set(ws.map(\.line))).sorted()
        return ws.map { w in var w = w; w.line = order.firstIndex(of: w.line) ?? 0; return w }
    }

    /// Words spread over the range, weighted by length; letters split evenly inside each word.
    static func layOut(lyrics: String, from: Double, to: Double) -> [EditorWord] {
        let lines = lyrics.split(whereSeparator: \.isNewline)
            .map { $0.split(separator: " ").map(String.init) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return [] }
        let lead = 0.8, lineGap = 0.6, wordGap = 0.08
        let weight: (String) -> Double = { Double(max(2, $0.filter(\.isLetter).count)) }
        let totalWeight = lines.flatMap { $0 }.reduce(0) { $0 + weight($1) }
        let wordCount = lines.reduce(0) { $0 + $1.count }
        let usable = (to - from) - 2 * lead - Double(lines.count - 1) * lineGap - Double(wordCount) * wordGap
        let perUnit = max(0.06, usable / totalWeight)
        var t = from + lead
        var out: [EditorWord] = []
        for (li, line) in lines.enumerated() {
            for text in line {
                let d = weight(text) * perUnit
                let letters = text.lowercased().filter(\.isLetter).map(String.init)
                let step = d / Double(max(1, letters.count))
                let phones = letters.enumerated().map { j, ch in
                    EditorWord.Phone(ch: ch, start: t + Double(j) * step, end: t + Double(j + 1) * step)
                }
                out.append(EditorWord(line: li, text: text, start: t, end: t + d, score: nil, phones: phones))
                t += d + wordGap
            }
            t += lineGap
        }
        return out
    }

    /// JSON for the web Studio's GET /data.
    func editorData(artist: String) -> Data {
        struct Payload: Encodable {
            let songId: String, phoneEnds: Bool, words: [EditorWord]
            let windowStart: Double, windowEnd: Double, title: String, artist: String
            let takeStart: Double, takeEnd: Double, stems: [String]
        }
        let p = Payload(songId: package?.id ?? "snippet", phoneEnds: true, words: words,
                        windowStart: start, windowEnd: end, title: title, artist: artist,
                        takeStart: start, takeEnd: end, stems: ["mix", "vocals"])
        return (try? JSONEncoder().encode(p)) ?? Data("{}".utf8)
    }

    /// Lines for the catalogue once published, relative to the snippet start.
    var publishedLines: [LicensedMedia.Line] {
        Dictionary(grouping: words, by: \.line).keys.sorted().compactMap { li in
            let ws = words.filter { $0.line == li }.sorted { $0.start < $1.start }
            guard let first = ws.first else { return nil }
            return LicensedMedia.Line(seconds: Int(first.start - start), text: ws.map(\.text).joined(separator: " "))
        }
    }
}

enum AudioTools {
    /// Normalised peak per bin and the duration in seconds.
    static func peaks(url: URL, bins: Int) throws -> (Double, [Float]) {
        let f = try AVAudioFile(forReading: url)
        let total = Int(f.length)
        let per = max(1, total / bins)
        var out = [Float](repeating: 0, count: bins)
        let chunk: AVAudioFrameCount = 1 << 16
        guard let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: chunk) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var pos = 0
        while f.framePosition < f.length {
            try f.read(into: buf, frameCount: chunk)
            let n = Int(buf.frameLength)
            if n == 0 { break }
            let ch = buf.floatChannelData![0]
            for i in stride(from: 0, to: n, by: 16) {
                let b = min(bins - 1, (pos + i) / per)
                let v = abs(ch[i])
                if v > out[b] { out[b] = v }
            }
            pos += n
        }
        let m = out.max() ?? 0
        return (Double(total) / f.processingFormat.sampleRate, out.map { m > 0 ? $0 / m : 0 })
    }

    /// Mono 16-bit WAV of [from, to]; silence where the source has no audio.
    static func excerptWAV(src: URL, from: Double, to: Double, dest: URL) throws {
        let f = try AVAudioFile(forReading: src)
        let fmt = f.processingFormat
        let sr = fmt.sampleRate
        let want = max(1, Int((to - from) * sr))
        var samples = [Int16](repeating: 0, count: want)
        let startFrame = AVAudioFramePosition(max(0, from) * sr)
        if startFrame < f.length {
            f.framePosition = startFrame
            let cap = AVAudioFrameCount(min(Int64(want), f.length - startFrame))
            guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: cap) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try f.read(into: buf, frameCount: cap)
            let n = Int(buf.frameLength), chs = Int(fmt.channelCount)
            let d = buf.floatChannelData!
            for i in 0..<n {
                var s: Float = 0
                for c in 0..<chs { s += d[c][i] }
                samples[i] = Int16(max(-1, min(1, s / Float(chs))) * 32767)
            }
        }
        var data = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = samples.count * 2
        data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + bytes))
        data.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(sr)); put(UInt32(sr * 2)); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(UInt32(bytes))
        samples.withUnsafeBufferPointer { data.append(Data(buffer: $0)) }
        try data.write(to: dest)
    }
}
