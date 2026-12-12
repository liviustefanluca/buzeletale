import Foundation
import AVFoundation
import Accelerate

/// Vocal loudness curve: mono RMS per 20 ms hop, in dB, normalized so the 5th percentile is 0
/// and the 95th is 1, clamped, then smoothed with a 3-tap filter.
final class VocalLoudnessAnalyzer: LoudnessAnalyzing {

    static let hop: TimeInterval = 0.02

    func analyze(_ song: Song) async throws -> LoudnessCurve {
        let url = song.vocalURL ?? song.audioURL
        return try await Task.detached(priority: .userInitiated) {
            try Self.compute(url: url)
        }.value
    }

    static func compute(url: URL) throws -> LoudnessCurve {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat  // float32, deinterleaved
        let sampleRate = format.sampleRate
        let channels = Int(format.channelCount)
        let hopFrames = max(1, Int((sampleRate * hop).rounded()))
        let chunkFrames = AVAudioFrameCount(hopFrames * 200)  // 4 s per read
        guard channels > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkFrames) else {
            return LoudnessCurve(hop: hop, values: [])
        }

        var db: [Float] = []
        db.reserveCapacity(Int(Double(file.length) / Double(hopFrames)) + 1)
        var mono = [Float](repeating: 0, count: Int(chunkFrames))
        // Frames carried over between reads so hops stay aligned to the file start.
        var carry: [Float] = []

        while file.framePosition < file.length {
            try file.read(into: buffer, frameCount: chunkFrames)
            let n = Int(buffer.frameLength)
            if n == 0 { break }
            guard let data = buffer.floatChannelData else { break }

            // Downmix to mono.
            mono.withUnsafeMutableBufferPointer { m in
                vDSP_mmov(data[0], m.baseAddress!, vDSP_Length(n), 1, vDSP_Length(n), vDSP_Length(n))
                if channels > 1 {
                    for c in 1..<channels {
                        vDSP_vadd(m.baseAddress!, 1, data[c], 1, m.baseAddress!, 1, vDSP_Length(n))
                    }
                    var scale = 1 / Float(channels)
                    vDSP_vsmul(m.baseAddress!, 1, &scale, m.baseAddress!, 1, vDSP_Length(n))
                }
            }

            var samples = carry
            samples.append(contentsOf: mono[0..<n])
            let hops = samples.count / hopFrames
            samples.withUnsafeBufferPointer { p in
                for h in 0..<hops {
                    var meanSquare: Float = 0
                    vDSP_measqv(p.baseAddress! + h * hopFrames, 1, &meanSquare, vDSP_Length(hopFrames))
                    db.append(10 * log10f(meanSquare + 1e-10))
                }
            }
            carry = Array(samples[(hops * hopFrames)...])
        }
        if carry.count > hopFrames / 2 {
            var meanSquare: Float = 0
            vDSP_measqv(carry, 1, &meanSquare, vDSP_Length(carry.count))
            db.append(10 * log10f(meanSquare + 1e-10))
        }

        return LoudnessCurve(hop: hop, values: normalize(db))
    }

    /// 5th percentile -> 0, 95th -> 1, clamped, then a [1, 2, 1] / 4 smoothing pass.
    static func normalize(_ db: [Float]) -> [Float] {
        guard !db.isEmpty else { return [] }
        let sorted = db.sorted()
        let lo = sorted[Int(Double(sorted.count - 1) * 0.05)]
        let hi = sorted[Int(Double(sorted.count - 1) * 0.95)]
        let range = hi - lo
        guard range > 1e-3 else { return [Float](repeating: 0.5, count: db.count) }
        let norm = db.map { max(0, min(1, ($0 - lo) / range)) }
        guard norm.count >= 3 else { return norm }
        var out = norm
        for i in 1..<(norm.count - 1) {
            out[i] = 0.25 * norm[i - 1] + 0.5 * norm[i] + 0.25 * norm[i + 1]
        }
        return out
    }
}
