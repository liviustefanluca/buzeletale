// Replays takes saved on the phone through the scorer on the Mac.
// Build: tools/replay/build.sh   Run: tools/out/replay WORDS.json LEADERBOARD.json VOCAL.m4a TAKE_START TAKE_END
import Foundation

protocol LipSyncScoring: AnyObject {}
protocol LoudnessAnalyzing {}

let args = CommandLine.arguments
struct AW: Decodable { var line: Int; var text: String; var start: Double; var end: Double; var phones: [PhoneSpan]? }
struct AWFile: Decodable { var words: [AW]; var phoneEnds: Bool? }
let awFile = try JSONDecoder().decode(AWFile.self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
let aw = awFile.words
var lines: [LyricLine] = []
for (i, w) in aw.enumerated() {
    var phones = w.phones ?? []
    if awFile.phoneEnds != true { for k in phones.indices { phones[k].end = k + 1 < phones.count ? max(phones[k].start + 0.02, phones[k + 1].start) : max(phones[k].start + 0.04, w.end) } }
    let lw = LyricWord(id: i, text: w.text, start: w.start, end: w.end, phones: phones)
    if lines.last?.id == w.line { lines[lines.count - 1].words.append(lw) } else { lines.append(LyricLine(id: w.line, words: [lw])) }
}
let takeStart = Double(args[4])!, takeEnd = Double(args[5])!
let vocal = URL(fileURLWithPath: args[3])
let song = Song(id: "x", title: "x", artist: "x", audioURL: vocal, vocalURL: vocal, lines: lines, takeStart: takeStart, takeEnd: takeEnd)
let loud = (try? VocalLoudnessAnalyzer.compute(url: vocal)) ?? .flat

let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
let dec = JSONDecoder()
var entries = (try? dec.decode([LeaderboardEntry].self, from: data)) ?? []
if entries.isEmpty, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let e = obj["entries"] {
    entries = try dec.decode([LeaderboardEntry].self, from: JSONSerialization.data(withJSONObject: e))
}
let texts = Dictionary(uniqueKeysWithValues: song.allWords.map { ($0.id, $0.text) })
for e in entries.sorted(by: { $0.date < $1.date }) {
    guard let log = e.log else { continue }
    let scorer = LipSyncScorer(song: song, loudness: loud, reference: nil)
    scorer.calibrate(neutral: log.samples.filter { $0.t < takeStart - 1 })
    for s in log.samples where s.t >= takeStart - 0.3 { _ = scorer.ingest(s) }
    _ = scorer.finish(at: takeEnd)
    let r = scorer.results
    let c = Dictionary(grouping: r, by: \.judgement).mapValues(\.count)
    let avg = { (k: KeyPath<WordResult, Double>) in r.map { $0[keyPath: k] }.reduce(0, +) / Double(max(1, r.count)) }
    print(String(format: "take %.0f  phone-score %d  replay %d  P%d B%d R%d  T%.2f E%.2f S%.2f",
                 e.date.timeIntervalSinceReferenceDate, e.score, scorer.state.score,
                 c[.perfect] ?? 0, c[.good] ?? 0, c[.miss] ?? 0, avg(\.timing), avg(\.energy), avg(\.shape)))
    if args.count > 6 { for x in r { print("   \(texts[x.wordId] ?? "?") \(x.judgement.label) T\(Int(x.timing*100)) E\(Int(x.energy*100)) S\(Int(x.shape*100))") } }
}
