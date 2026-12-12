#if DEBUG
import AVFoundation
import CoreImage
import Foundation
import QuartzCore
import UIKit
import VideoToolbox

/// Runs the battle clip's live path on a device with synthetic cameras, paced like a real duel:
/// split-screen frames, the duel overlay (verdicts, both scores, tug bar), the winner card, then the
/// song audio. Start the app with `-duelClipSelfTest YES`; the clip goes to Documents/selftest/duel.mp4.
enum DuelClipSelfTest {
    static func run() async {
        checkConverter()
        guard let song = Services.library?.allSongs().first(where: { !$0.takeLines.isEmpty }) else {
            NSLog("%@", "[SelfTest] no song")
            return
        }
        do {
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("selftest", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let log = ExporterSelfTest.sampleLog(for: song)
            let first = song.takeStart - 2
            let endCard = song.takeEnd + 0.5

            let frames = RivalFrames()
            frames.setActive(true)
            let recorder = FrameRecorder()
            var spec = LiveOverlaySpec(song: song, handle: "liviu", endCardSongTime: endCard, holdFrom: song.takeEnd)
            spec.duel = DuelOverlaySpec(rivalHandle: "iulian", rivalFrames: frames)
            try recorder.start(outputURL: dir.appendingPathComponent("duel-raw.mp4"), overlay: spec)

            let landscape = CGRect(x: 0, y: 0, width: 1920, height: 1440)
            let portrait = CGRect(x: 0, y: 0, width: 720, height: 960)
            var sent = 0, ticksSent = 0, released = false
            let rival = rivalLog(from: log)
            var rivalSent = 0, rivalTicksSent = 0
            let clockStart = CACurrentMediaTime()
            var t = first
            while t < endCard {
                let decided = log.words.filter { $0.decidedAt <= t }
                let ticks = log.ticks.filter { $0.t <= t }
                if decided.count > sent || ticks.count > ticksSent {
                    recorder.overlayUpdate(results: Array(decided[sent...]), ticks: ticks.count > ticksSent ? ticks : nil)
                    sent = decided.count
                    ticksSent = ticks.count
                }
                if !released, t >= song.takeEnd + 0.4 {
                    released = true
                    recorder.overlayRelease()
                }
                // The opponent's verdicts arrive 80 ms late, their meter four times a second.
                let rivalDecided = rival.words.filter { $0.decidedAt + 0.08 <= t }
                let rivalTicks = rival.ticks.filter { $0.t <= t }
                if rivalDecided.count > rivalSent {
                    recorder.overlayRivalUpdate(results: Array(rivalDecided[rivalSent...]), ticks: nil)
                    rivalSent = rivalDecided.count
                }
                if rivalTicks.count >= rivalTicksSent + 3 {
                    recorder.overlayRivalUpdate(results: [], ticks: rivalTicks)
                    rivalTicksSent = rivalTicks.count
                }
                if let rival = buffer(portrait, at: t, hue: 0.52) { frames.store(rival) }
                if let mine = buffer(landscape, at: t, hue: 0.95) { recorder.append(mine, songTime: t) }
                t += 1.0 / 30.0
                let wait = clockStart + (t - first) - CACurrentMediaTime()
                if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1e9)) }
            }
            let afterTake = CACurrentMediaTime()
            recorder.overlayFinishDuel(log: log, rivalScore: rival.finalScore)
            let raw = try await recorder.finish()
            let url = try await OverlayExporter().addAudio(toComposedVideo: raw.url, firstSongTime: raw.firstSongTime,
                                                           song: song, outputURL: dir.appendingPathComponent("duel.mp4")) { _ in }
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            NSLog("%@", String(format: "[SelfTest] PASS: duel.mp4 %d KB, burnedIn=%@, ready %.1f s after the take",
                               size / 1024, raw.overlayBurnedIn ? "yes" : "no", CACurrentMediaTime() - afterTake))
        } catch {
            NSLog("%@", "[SelfTest] FAIL: \(error)")
        }
    }

    /// The opponent: same words, other verdicts, a lower score.
    private static func rivalLog(from log: TakeLog) -> TakeLog {
        let order: [Judgement] = [.good, .perfect, .almost, .miss, .good, .perfect, .almost]
        var out = log
        var score = 0, combo = 0
        out.words = log.words.enumerated().map { i, word in
            var w = word
            w.judgement = order[i % order.count]
            combo = w.judgement == .miss ? 0 : combo + 1
            w.points = w.judgement == .perfect ? 300 : w.judgement == .good ? 200 : w.judgement == .almost ? 100 : 0
            w.combo = combo
            w.decidedAt += 0.15
            score += w.points
            return w
        }
        // Their meter starts before the clip does, like in a real duel (states flow during the countdown).
        let early = stride(from: log.takeStart - 4, to: log.takeStart, by: 0.1).map {
            ScoreTick(t: $0, score: 0, combo: 0, sync: 0.001)
        }
        out.ticks = early + log.ticks.map { ScoreTick(t: $0.t, score: 0, combo: 0, sync: 0.5 + 0.4 * cos($0.t * 1.3)) }
        out.finalScore = score
        return out
    }

    /// Compares the hardware camera converter with the Core Image path on an asymmetric picture, for each
    /// rotation and flip, and logs which one matches `.leftMirrored`.
    private static func checkConverter() {
        let source = CGRect(x: 0, y: 0, width: 1920, height: 1440)
        var input: CVPixelBuffer?
        CVPixelBufferCreate(nil, 1920, 1440, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                            [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &input)
        guard let input else { return }
        let ctx = FrameRecorder.sharedContext
        let gray = CIImage(color: CIColor(red: 0.3, green: 0.3, blue: 0.3)).cropped(to: source)
        let red = CIImage(color: .red).cropped(to: CGRect(x: 100, y: 900, width: 500, height: 400))
        let green = CIImage(color: .green).cropped(to: CGRect(x: 1300, y: 150, width: 300, height: 600))
        ctx.render(red.composited(over: green.composited(over: gray)), to: input)

        func target() -> CVPixelBuffer? {
            var b: CVPixelBuffer?
            CVPixelBufferCreate(nil, 720, 960, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                                [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &b)
            return b
        }
        func thumb(_ b: CVPixelBuffer) -> [UInt8] {
            let small = CIImage(cvPixelBuffer: b).transformed(by: CGAffineTransform(scaleX: 0.05, y: 0.05))
            var bytes = [UInt8](repeating: 0, count: 36 * 48 * 4)
            ctx.render(small, toBitmap: &bytes, rowBytes: 36 * 4, bounds: CGRect(x: 0, y: 0, width: 36, height: 48),
                       format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            return bytes
        }
        guard let reference = target() else { return }
        var image = CIImage(cvPixelBuffer: input).oriented(LipsMirrorRenderer.cameraOrientation)
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        image = image.transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5))
        ctx.render(image, to: reference)
        let want = thumb(reference)

        let rotations: [(String, CFString)] = [("0", kVTRotation_0), ("CW90", kVTRotation_CW90),
                                               ("180", kVTRotation_180), ("CCW90", kVTRotation_CCW90)]
        var best = (name: "", diff: Double.infinity)
        let saved = (CameraConverter.rotation, CameraConverter.flipHorizontal)
        for (name, rotation) in rotations {
            for flip in [false, true] {
                CameraConverter.rotation = rotation
                CameraConverter.flipHorizontal = flip
                guard let out = target(), CameraConverter(width: 720, height: 960).convert(input, into: out) else { continue }
                let got = thumb(out)
                let diff = zip(got, want).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(want.count)
                NSLog("%@", String(format: "[SelfTest] converter %@%@: diff %.1f", name, flip ? "+flipH" : "", diff))
                if diff < best.diff { best = ("\(name)\(flip ? "+flipH" : "")", diff) }
            }
        }
        CameraConverter.rotation = saved.0
        CameraConverter.flipHorizontal = saved.1
        NSLog("%@", "[SelfTest] converter best match: \(best.name) (diff \(best.diff))")
    }

    /// A colored field with a white disc that moves, so frozen or dropped frames show.
    private static func buffer(_ rect: CGRect, at t: TimeInterval, hue: CGFloat) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(rect.width), Int(rect.height), kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &buffer)
        guard let buffer else { return nil }
        let color = CIColor(color: UIColor(hue: hue, saturation: 0.8, brightness: 0.7, alpha: 1))
        let disc = CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": CIVector(x: rect.midX + CGFloat(sin(t * 2)) * rect.width * 0.25,
                                    y: rect.midY + CGFloat(cos(t * 3)) * rect.height * 0.25),
            "inputRadius0": rect.width * 0.08, "inputRadius1": rect.width * 0.1,
            "inputColor0": CIColor.white, "inputColor1": color,
        ])?.outputImage ?? CIImage(color: color)
        FrameRecorder.sharedContext.render(disc.cropped(to: rect), to: buffer, bounds: rect,
                                           colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return buffer
    }
}
#endif
