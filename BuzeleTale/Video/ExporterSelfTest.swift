#if DEBUG
import AVFoundation
import CoreImage
import CoreVideo
import QuartzCore

/// Debug helper: writes a synthetic raw take (animated gradient, 1080x1920, 30 fps, no audio) so the
/// exporter can be tried in the simulator without a TrueDepth camera. Not called from app code.
///
/// Example:
///     let raw = FileManager.default.temporaryDirectory.appendingPathComponent("selftest-raw.mov")
///     try await ExporterSelfTest.makeSampleRawVideo(seconds: 30, to: raw)
///     let url = try await OverlayExporter().export(rawVideo: raw, rawVideoFirstSongTime: song.takeStart - 1,
///                                                  song: song, log: log, rank: 3, outputURL: out) { print($0) }
enum ExporterSelfTest {
    static func makeSampleRawVideo(seconds: Double, to url: URL) async throws {
        let width = FrameRecorder.outputWidth, height = FrameRecorder.outputHeight
        let fps = Int32(FrameRecorder.framesPerSecond)
        try? FileManager.default.removeItem(at: url)

        let writer = try AVAssetWriter(outputURL: url, fileType: url.pathExtension.lowercased() == "mp4" ? .mp4 : .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: FrameRecorder.averageBitRate],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        guard writer.canAdd(input) else { throw FrameRecorderError.writerFailed("Cannot add the video input.") }
        writer.add(input)
        guard writer.startWriting() else {
            throw FrameRecorderError.writerFailed(writer.error?.localizedDescription ?? "startWriting failed.")
        }
        writer.startSession(atSourceTime: .zero)

        let context = FrameRecorder.sharedContext
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let frameCount = max(1, Int(seconds * Double(fps)))
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)

        for index in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            guard let pool = adaptor.pixelBufferPool else {
                throw FrameRecorderError.writerFailed(writer.error?.localizedDescription ?? "No pixel buffer pool.")
            }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { throw FrameRecorderError.writerFailed("Could not allocate a frame.") }

            let t = Double(index) / Double(fps)
            context.render(frame(at: t, in: canvas), to: buffer, bounds: canvas, colorSpace: colorSpace)
            if !adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: fps)) {
                throw FrameRecorderError.writerFailed(writer.error?.localizedDescription ?? "append failed")
            }
        }

        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed {
            throw FrameRecorderError.writerFailed(writer.error?.localizedDescription ?? "finishWriting failed")
        }
    }

    /// Diagonal gradient whose hues drift over time, plus a bright "face" disc bobbing in the middle.
    static func frame(at t: Double, in canvas: CGRect) -> CIImage {
        func hue(_ h: Double) -> CIColor {
            let x = h - floor(h)
            let r = 0.5 + 0.5 * cos(2 * .pi * (x + 0.0))
            let g = 0.5 + 0.5 * cos(2 * .pi * (x + 0.33))
            let b = 0.5 + 0.5 * cos(2 * .pi * (x + 0.67))
            return CIColor(red: r * 0.6, green: g * 0.6, blue: b * 0.6)
        }
        let gradient = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0),
            "inputPoint1": CIVector(x: canvas.width, y: canvas.height),
            "inputColor0": hue(t * 0.05),
            "inputColor1": hue(t * 0.05 + 0.4),
        ])?.outputImage ?? CIImage(color: .black)

        let center = CIVector(x: canvas.midX + 120 * sin(t * 1.3), y: canvas.midY + 80 + 60 * sin(t * 2.1))
        let disc = CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": center,
            "inputRadius0": 230,
            "inputRadius1": 260,
            "inputColor0": CIColor(red: 0.95, green: 0.8, blue: 0.7, alpha: 1),
            "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 0),
        ])?.outputImage ?? CIImage.empty()

        return disc.composited(over: gradient).cropped(to: canvas)
    }

    // MARK: Live overlay self-test

    /// Runs the live path end to end with synthetic camera frames, paced like a real take, then the old
    /// full export on the same take for comparison. Start the app with `-liveVideoSelfTest YES`;
    /// results go to Documents/selftest (live.mp4, batch.mp4) and timings to the console.
    static func runLive() async {
        guard let song = Services.library?.allSongs().first(where: { !$0.takeLines.isEmpty }) else {
            print("[SelfTest] no song")
            return
        }
        do {
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("selftest", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let log = sampleLog(for: song)
            let first = song.takeStart - 2
            let tailEnd = song.takeEnd + song.tailSeconds

            // Live: frames, verdicts and ticks arrive in song-time order, 30 frames a second.
            let recorder = FrameRecorder()
            let rawURL = dir.appendingPathComponent("live-raw.mp4")
            try recorder.start(outputURL: rawURL, overlay: LiveOverlaySpec(
                song: song, handle: log.handle, endCardSongTime: song.takeEnd + 0.5, holdFrom: song.takeEnd))
            let landscape = CGRect(x: 0, y: 0, width: 1280, height: 720)
            var sent = 0, ticksSent = 0, finished = false
            let clockStart = CACurrentMediaTime()
            var t = first
            var slowest = 0.0
            while t < tailEnd {
                let decided = log.words.filter { $0.decidedAt <= t }
                let ticks = log.ticks.filter { $0.t <= t }
                if decided.count > sent || ticks.count > ticksSent {
                    recorder.overlayUpdate(results: Array(decided[sent...]), ticks: ticks.count > ticksSent ? ticks : nil)
                    sent = decided.count
                    ticksSent = ticks.count
                }
                if !finished, t >= song.takeEnd + 0.5 {
                    finished = true
                    recorder.overlayFinish(log: log, rank: 3)
                }
                guard let buffer = makeBuffer(width: Int(landscape.width), height: Int(landscape.height)) else { break }
                FrameRecorder.sharedContext.render(frame(at: t, in: landscape), to: buffer, bounds: landscape,
                                                   colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
                let before = CACurrentMediaTime()
                recorder.append(buffer, songTime: t)
                slowest = max(slowest, CACurrentMediaTime() - before)
                t += 1.0 / 30.0
                let due = clockStart + (t - first)
                let wait = due - CACurrentMediaTime()
                if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1e9)) }
            }
            let afterTake = CACurrentMediaTime()
            let recorded = try await recorder.finish()
            let recorderDone = CACurrentMediaTime()
            let liveURL = dir.appendingPathComponent("live.mp4")
            _ = try await OverlayExporter().addAudio(toComposedVideo: recorded.url, firstSongTime: recorded.firstSongTime,
                                                     song: song, outputURL: liveURL) { _ in }
            let liveDone = CACurrentMediaTime()
            print(String(format: "[SelfTest] live: burnedIn=%@ finish %.2fs, audio %.2fs, total after take %.2fs",
                         recorded.overlayBurnedIn ? "yes" : "no", recorderDone - afterTake, liveDone - recorderDone,
                         liveDone - afterTake))

            // Batch: the old export of the same take, for comparison.
            let batchRaw = dir.appendingPathComponent("batch-raw.mov")
            try await makeSampleRawVideo(seconds: tailEnd - first, to: batchRaw)
            let batchStart = CACurrentMediaTime()
            _ = try await OverlayExporter().export(rawVideo: batchRaw, rawVideoFirstSongTime: first, song: song, log: log,
                                                   rank: 3, outputURL: dir.appendingPathComponent("batch.mp4")) { _ in }
            print(String(format: "[SelfTest] batch export %.2fs", CACurrentMediaTime() - batchStart))
            print("[SelfTest] done: \(dir.path)")
        } catch {
            print("[SelfTest] failed: \(error)")
        }
    }

    private static func makeBuffer(width: Int, height: Int) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &buffer)
        return buffer
    }

    /// A plausible take: every word judged 0.1 s after it ends, cycling through the verdicts.
    static func sampleLog(for song: Song) -> TakeLog {
        let order: [Judgement] = [.perfect, .perfect, .good, .almost, .perfect, .miss, .good, .perfect]
        var words: [WordResult] = []
        var score = 0, combo = 0, maxCombo = 0
        for (i, word) in song.takeWords.enumerated() {
            let judgement = order[i % order.count]
            combo = judgement == .miss ? 0 : combo + 1
            maxCombo = max(maxCombo, combo)
            let points = judgement == .perfect ? 300 : judgement == .good ? 200 : judgement == .almost ? 100 : 0
            score += points
            words.append(WordResult(wordId: word.id, judgement: judgement, points: points, timing: 0.8, energy: 0.7,
                                    shape: 0.6, decidedAt: word.end + 0.1, combo: combo))
        }
        var ticks: [ScoreTick] = []
        var t = song.takeStart
        while t < song.takeEnd {
            let s = words.filter { $0.decidedAt <= t }.reduce(0) { $0 + $1.points }
            ticks.append(ScoreTick(t: t, score: s, combo: 0, sync: 0.5 + 0.4 * sin(t)))
            t += 0.1
        }
        let good = words.filter { $0.judgement == .perfect || $0.judgement == .good }.count
        return TakeLog(songId: song.id, handle: "selftest", startedAt: Date(), takeStart: song.takeStart,
                       takeEnd: song.takeEnd, words: words, ticks: ticks, samples: [], finalScore: score,
                       maxCombo: maxCombo, accuracy: words.isEmpty ? 0 : Double(good) / Double(words.count))
    }
}
#endif
