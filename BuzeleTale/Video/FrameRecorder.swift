import AVFoundation
import CoreImage
import CoreVideo
import ImageIO
import Metal
import QuartzCore

/// Records the front TrueDepth camera frames (ARFrame.capturedImage) into a portrait,
/// mirrored, 1080x1920, 30 fps H.264 file with no audio.
///
/// With a LiveOverlaySpec, the overlay is burned into each frame while the take runs, so the clip is
/// ready right after the take (only the song audio is added afterwards, without re-encoding the video):
/// - each camera frame is first rendered into a writer buffer, then waits `overlayDelay` of song time
///   so the verdicts for that moment have arrived, then gets the overlay drawn on top and is written,
/// - frames from `holdFrom` on wait for overlayFinish (last verdicts and final score for the end card),
/// - finish() holds the last camera frame under the end card until the card has played in full.
final class FrameRecorder: TakeRecording {

    // MARK: Orientation (flip this after testing on a device)

    /// How the landscape camera buffer is turned into the portrait selfie picture.
    ///
    /// ARKit's `capturedImage` is in the camera sensor's native landscape orientation and is NOT mirrored.
    /// For the front camera with the UI in portrait, `.leftMirrored` rotates the image 90° clockwise
    /// and mirrors it horizontally, which should match the mirrored selfie preview.
    ///
    /// Check on device: raise your RIGHT hand while recording. In the exported video it must appear
    /// on the RIGHT side of the frame (like a mirror) and your head must be up.
    /// - Upside down: use `.rightMirrored`.
    /// - Upright but not mirrored (right hand on the left side): use `.right` (or `.left` if upside down).
    static let cameraOrientation: CGImagePropertyOrientation = .leftMirrored

    // MARK: Output settings

    static let outputWidth = 1080
    static let outputHeight = 1920
    static let framesPerSecond: Double = 30
    static let averageBitRate = 10_000_000
    /// Frames closer than this to the last written frame are dropped (1/30 s minus a small epsilon).
    static let minFrameSpacing: TimeInterval = 1.0 / 30.0 - 0.004
    /// How long (song time) a frame waits for the verdicts of its moment before the overlay is drawn.
    static let overlayDelay: TimeInterval = 0.2
    /// Battle: how long a frame waits for the opponent's picture of the same moment (network delay and jitter).
    static let duelDelay: TimeInterval = 0.35
    /// Most frames kept waiting (about 8 MB each). Past this the oldest is drawn without waiting.
    static let maxWaitingFrames = 24

    /// One Metal-backed context shared by every recorder (creating one is expensive).
    static let sharedContext: CIContext = {
        let options: [CIContextOption: Any] = [.cacheIntermediates: false]
        if let device = MTLCreateSystemDefaultDevice() {
            return CIContext(mtlDevice: device, options: options)
        }
        return CIContext(options: options)
    }()

    // MARK: State

    private let renderQueue = DispatchQueue(label: "buzeletale.framerecorder.render", qos: .userInitiated)
    private let lock = NSLock()

    // Guarded by `lock`.
    private var accepting = false
    private var frameInFlight = false
    private var firstSongTime: TimeInterval?
    private var lastAcceptedSongTime: TimeInterval = -.greatestFiniteMagnitude
    private var liveInput: AVAssetWriterInput?
    private var statDropped = 0

    // Touched only on `renderQueue` (after start()).
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var sessionStarted = false
    private var framesWritten = 0
    private var lastPresentationTime: CMTime = .zero
    private var outputURL: URL?
    private var finishing = false

    // Live overlay (renderQueue only).
    private var overlaySpec: LiveOverlaySpec?
    private var overlay: LiveOverlayRenderer?
    private var overlayFailed = false
    private var overlayFinal: (log: TakeLog, rank: Int?)?
    private var duelFinal: (log: TakeLog, rivalScore: Int)?
    /// Battle: held frames go out without waiting for the end card.
    private var released = false
    private var earlyRival: [WordResult] = []
    private var rivalTicks: [ScoreTick] = []
    private var earlyResults: [WordResult] = []
    private var latestTicks: [ScoreTick] = []
    /// `host`: when the camera frame came in (CACurrentMediaTime), to find the opponent's matching picture.
    private var waiting: [(buffer: CVPixelBuffer, songTime: TimeInterval, pts: CMTime, host: TimeInterval)] = []
    /// Clean camera picture of the last frame (before the overlay), repeated under the end card.
    private var lastCamera: CVPixelBuffer?

    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    init() {}

    // MARK: TakeRecording

    func start(outputURL: URL, overlay: LiveOverlaySpec?) throws {
        try? FileManager.default.removeItem(at: outputURL)
        let fileType: AVFileType = outputURL.pathExtension.lowercased() == "mp4" ? .mp4 : .mov
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: fileType)

        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Self.outputWidth,
            AVVideoHeightKey: Self.outputHeight,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Self.averageBitRate,
                AVVideoExpectedSourceFrameRateKey: Int(Self.framesPerSecond),
                AVVideoMaxKeyFrameIntervalKey: Int(Self.framesPerSecond),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Self.outputWidth,
                kCVPixelBufferHeightKey as String: Self.outputHeight,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
                kCVPixelBufferMetalCompatibilityKey as String: true,
            ])
        guard writer.canAdd(input) else { throw FrameRecorderError.writerFailed("Cannot add the video input.") }
        writer.add(input)
        guard writer.startWriting() else {
            throw FrameRecorderError.writerFailed(writer.error?.localizedDescription ?? "startWriting failed.")
        }

        renderQueue.sync {
            self.writer = writer
            self.input = input
            self.adaptor = adaptor
            self.sessionStarted = false
            self.framesWritten = 0
            self.lastPresentationTime = .zero
            self.outputURL = outputURL
            self.finishing = false
            self.overlaySpec = overlay
            self.overlay = nil
            self.overlayFailed = false
            self.overlayFinal = nil
            self.duelFinal = nil
            self.released = false
            self.earlyRival = []
            self.rivalTicks = []
            self.earlyResults = []
            self.latestTicks = []
            self.waiting = []
            self.lastCamera = nil
        }
        lock.lock()
        accepting = true
        frameInFlight = false
        firstSongTime = nil
        lastAcceptedSongTime = -.greatestFiniteMagnitude
        liveInput = input
        lock.unlock()
    }

    /// Called on the AR delegate queue. Never blocks: the frame is dropped if the previous one is still
    /// being rendered, if the writer is not ready, or if it comes too soon for 30 fps.
    func append(_ pixelBuffer: CVPixelBuffer, songTime: TimeInterval) {
        lock.lock()
        guard accepting, !frameInFlight, liveInput?.isReadyForMoreMediaData ?? false else {
            if accepting, songTime - lastAcceptedSongTime >= Self.minFrameSpacing { statDropped += 1 }
            lock.unlock()
            return
        }
        if firstSongTime != nil, songTime - lastAcceptedSongTime < Self.minFrameSpacing {
            lock.unlock()
            return
        }
        if firstSongTime == nil { firstSongTime = songTime }
        let first = firstSongTime ?? songTime
        lastAcceptedSongTime = songTime
        frameInFlight = true
        lock.unlock()

        let pts = CMTime(seconds: songTime - first, preferredTimescale: 600)
        let host = CACurrentMediaTime()
        // The ARKit buffer is held only until this block has rendered it (at most one frame in flight).
        renderQueue.async { [self] in
            let started = CACurrentMediaTime()
            self.render(pixelBuffer, at: pts, host: host)
            self.noteRender(CACurrentMediaTime() - started)
            self.lock.lock()
            self.frameInFlight = false
            self.lock.unlock()
        }
    }

    func overlayUpdate(results: [WordResult], ticks: [ScoreTick]?) {
        guard !results.isEmpty || ticks != nil else { return }
        renderQueue.async { [self] in
            guard self.overlaySpec != nil else { return }
            if let ticks { self.latestTicks = ticks }
            if let overlay = self.overlay {
                Self.inTransaction {
                    for result in results { overlay.composer.add(result) }
                    if ticks != nil { overlay.composer.setTicks(self.latestTicks) }
                }
            } else {
                self.earlyResults.append(contentsOf: results)
            }
        }
    }

    func overlayFinish(log: TakeLog, rank: Int?) {
        renderQueue.async { [self] in
            guard self.overlaySpec != nil, self.overlayFinal == nil else { return }
            self.overlayFinal = (log, rank)
            if let overlay = self.overlay {
                Self.inTransaction { overlay.composer.finish(log: log, rank: rank) }
            }
            self.writeWaitingFrames(flush: false)
        }
    }

    func overlayRivalUpdate(results: [WordResult], ticks: [ScoreTick]?) {
        guard !results.isEmpty || ticks != nil else { return }
        renderQueue.async { [self] in
            guard self.overlaySpec?.duel != nil else { return }
            if let ticks { self.rivalTicks = ticks }
            if let overlay = self.overlay, let rival = overlay.rival {
                Self.inTransaction {
                    for result in results {
                        rival.add(result)
                        overlay.composer.setRivalScore(rival.score, at: result.decidedAt)
                    }
                    if ticks != nil { rival.setTicks(self.rivalTicks) }
                }
            } else {
                self.earlyRival.append(contentsOf: results)
            }
        }
    }

    func overlayRelease() {
        renderQueue.async { [self] in
            guard self.overlaySpec != nil else { return }
            self.released = true
            self.writeWaitingFrames(flush: false)
        }
    }

    func overlayFinishDuel(log: TakeLog, rivalScore: Int) {
        renderQueue.async { [self] in
            guard self.overlaySpec?.duel != nil, self.duelFinal == nil else { return }
            self.duelFinal = (log, rivalScore)
            if let overlay = self.overlay {
                Self.inTransaction { overlay.composer.finishDuel(log: log, rivalScore: rivalScore) }
            }
            self.writeWaitingFrames(flush: false)
        }
    }

    func finish() async throws -> RecordedTake {
        let first = stopAccepting()
        return try await withCheckedThrowingContinuation { continuation in
            // Serial queue: runs after every frame already queued.
            renderQueue.async { [self] in
                guard let writer = self.writer, let input = self.input, let url = self.outputURL, !self.finishing else {
                    continuation.resume(throwing: FrameRecorderError.notStarted)
                    return
                }
                self.writeWaitingFrames(flush: true)
                let burnedIn = self.overlay != nil && !self.overlayFailed
                if burnedIn { self.writeEndCardTail() }
                self.finishing = true
                guard self.framesWritten > 0, let first else {
                    writer.cancelWriting()
                    continuation.resume(throwing: FrameRecorderError.noFramesWritten)
                    return
                }
                input.markAsFinished()
                let frameDuration = CMTime(value: 1, timescale: CMTimeScale(Self.framesPerSecond))
                writer.endSession(atSourceTime: CMTimeAdd(self.lastPresentationTime, frameDuration))
                self.waiting = []
                self.lastCamera = nil
                writer.finishWriting {
                    if writer.status == .completed {
                        continuation.resume(returning: RecordedTake(url: url, firstSongTime: first,
                                                                    overlayBurnedIn: burnedIn))
                    } else {
                        let message = writer.error?.localizedDescription ?? "status \(writer.status.rawValue)"
                        continuation.resume(throwing: FrameRecorderError.writerFailed(message))
                    }
                }
            }
        }
    }

    /// Stops taking new frames; returns the song time of the first accepted frame.
    private func stopAccepting() -> TimeInterval? {
        lock.lock()
        defer { lock.unlock() }
        accepting = false
        return firstSongTime
    }

    // Render timing, logged every 3 s (renderQueue only).
    private var statFrames = 0
    private var statTime: TimeInterval = 0
    private var statStart: TimeInterval = 0

    private func noteRender(_ duration: TimeInterval) {
        let now = CACurrentMediaTime()
        if statStart == 0 { statStart = now }
        statFrames += 1
        statTime += duration
        guard now - statStart >= 3 else { return }
        lock.lock()
        let dropped = statDropped
        statDropped = 0
        lock.unlock()
        NSLog("%@", String(format: "[FrameRecorder] %.1f fps recorded, render %.1f ms, %d dropped, %d waiting",
                           Double(statFrames) / (now - statStart), statTime / Double(statFrames) * 1000,
                           dropped, waiting.count))
        statFrames = 0
        statTime = 0
        statStart = now
    }

    private static func inTransaction(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    // MARK: Rendering (renderQueue only)

    private func render(_ source: CVPixelBuffer, at pts: CMTime, host: TimeInterval) {
        guard !finishing, let writer, let input, let adaptor, writer.status == .writing else { return }
        guard overlaySpec != nil || input.isReadyForMoreMediaData else { return }
        let newest = waiting.last?.pts ?? lastPresentationTime
        if framesWritten > 0 || !waiting.isEmpty, CMTimeCompare(pts, newest) <= 0 { return }

        if !sessionStarted {
            writer.startSession(atSourceTime: .zero)
            sessionStarted = true
        }

        guard let output = makeOutputBuffer(pool: adaptor.pixelBufferPool) else { return }
        let image: CIImage
        if overlaySpec?.duel != nil {
            // The opponent's half goes in when the frame is written: their matching picture may still be on its way.
            image = Self.splitImage(mine: CIImage(cvPixelBuffer: source), rival: nil)
        } else {
            image = Self.portraitImage(from: CIImage(cvPixelBuffer: source))
        }
        do {
            let destination = CIRenderDestination(pixelBuffer: output)
            destination.colorSpace = colorSpace
            let task = try Self.sharedContext.startTask(
                toRender: image,
                from: CGRect(x: 0, y: 0, width: Self.outputWidth, height: Self.outputHeight),
                to: destination,
                at: .zero)
            _ = try task.waitUntilCompleted()
        } catch {
            return
        }

        guard let spec = overlaySpec else {
            write(output, at: pts)
            return
        }
        lock.lock()
        let first = firstSongTime ?? 0
        lock.unlock()
        if overlay == nil, !overlayFailed { makeOverlay(spec: spec, firstSongTime: first) }
        waiting.append((output, first + pts.seconds, pts, host))
        writeWaitingFrames(flush: false)
    }

    private func makeOverlay(spec: LiveOverlaySpec, firstSongTime: TimeInterval) {
        var made: LiveOverlayRenderer?
        Self.inTransaction {
            let composer = OverlayComposer(song: spec.song, handle: spec.handle, firstSongTime: firstSongTime,
                                           endCardStart: spec.endCardSongTime - firstSongTime,
                                           rivalHandle: spec.duel?.rivalHandle)
            var rival: OverlayComposer?
            if let duel = spec.duel {
                let panel = OverlayComposer(song: spec.song, handle: duel.rivalHandle, firstSongTime: firstSongTime,
                                            endCardStart: spec.endCardSongTime - firstSongTime, rivalPanel: true)
                for result in earlyRival {
                    panel.add(result)
                    composer.setRivalScore(panel.score, at: result.decidedAt)
                }
                panel.setTicks(rivalTicks)
                rival = panel
            }
            for result in earlyResults { composer.add(result) }
            composer.setTicks(latestTicks)
            if let final = overlayFinal { composer.finish(log: final.log, rank: final.rank) }
            if let final = duelFinal { composer.finishDuel(log: final.log, rivalScore: final.rivalScore) }
            made = LiveOverlayRenderer(composer: composer, rival: rival)
        }
        earlyResults = []
        earlyRival = []
        if let made {
            overlay = made
        } else {
            overlayFailed = true
            print("[FrameRecorder] live overlay unavailable; recording the camera only")
        }
    }

    /// Draws the overlay on waiting frames whose verdicts are in, oldest first, and writes them.
    /// `flush` writes every waiting frame (end of the take).
    private func writeWaitingFrames(flush: Bool) {
        guard let spec = overlaySpec else { return }
        while let head = waiting.first {
            if !flush {
                let newest = waiting.last?.songTime ?? head.songTime
                let crowded = waiting.count > Self.maxWaitingFrames
                let held = head.songTime >= spec.holdFrom && overlayFinal == nil && duelFinal == nil && !released
                // A battle frame also waits for the opponent's picture of the same moment.
                let delay = spec.duel != nil ? Self.duelDelay : Self.overlayDelay
                let early = newest - head.songTime < delay
                if (held || early) && !crowded { return }
                guard input?.isReadyForMoreMediaData ?? false else { return }
            } else if !waitUntilReady() {
                return
            }
            waiting.removeFirst()
            if spec.duel != nil { drawRival(into: head.buffer, capturedAt: head.host) }
            if flush, waiting.isEmpty { lastCamera = copyOf(head.buffer) }
            if let overlay, !overlayFailed {
                if !overlay.draw(onto: head.buffer, at: head.pts.seconds) {
                    overlayFailed = true
                    print("[FrameRecorder] overlay draw failed; the take falls back to the full export")
                }
            }
            write(head.buffer, at: head.pts)
        }
    }

    /// After the last camera frame: repeat it under the end card until the card has played in full.
    private func writeEndCardTail() {
        guard let spec = overlaySpec, let overlay, let clean = lastCamera, let adaptor else { return }
        lock.lock()
        let first = firstSongTime ?? 0
        lock.unlock()
        let end = spec.endCardSongTime - first + OverlayExporter.endCardLength
        let step = 1.0 / Self.framesPerSecond
        var t = lastPresentationTime.seconds + step
        while t < end {
            guard waitUntilReady(), let frame = makeOutputBuffer(pool: adaptor.pixelBufferPool) else { return }
            Self.sharedContext.render(CIImage(cvPixelBuffer: clean), to: frame,
                                      bounds: CGRect(x: 0, y: 0, width: Self.outputWidth, height: Self.outputHeight),
                                      colorSpace: colorSpace)
            overlay.draw(onto: frame, at: t)
            write(frame, at: CMTime(seconds: t, preferredTimescale: 600))
            t += step
        }
    }

    private func copyOf(_ buffer: CVPixelBuffer) -> CVPixelBuffer? {
        guard let copy = makeOutputBuffer(pool: nil) else { return nil }
        Self.sharedContext.render(CIImage(cvPixelBuffer: buffer), to: copy,
                                  bounds: CGRect(x: 0, y: 0, width: Self.outputWidth, height: Self.outputHeight),
                                  colorSpace: colorSpace)
        return copy
    }

    private func write(_ buffer: CVPixelBuffer, at pts: CMTime) {
        guard let adaptor, let input, input.isReadyForMoreMediaData else { return }
        if framesWritten > 0, CMTimeCompare(pts, lastPresentationTime) <= 0 { return }
        if adaptor.append(buffer, withPresentationTime: pts) {
            framesWritten += 1
            lastPresentationTime = pts
        }
    }

    /// Waits (briefly) for the writer to take more frames. Used only once the take is over.
    private func waitUntilReady() -> Bool {
        guard let input, let writer else { return false }
        var tries = 0
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing, tries < 500 else { return false }
            Thread.sleep(forTimeInterval: 0.002)
            tries += 1
        }
        return true
    }

    private func makeOutputBuffer(pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        }
        if buffer == nil {
            let attrs: [String: Any] = [
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
                kCVPixelBufferMetalCompatibilityKey as String: true,
            ]
            CVPixelBufferCreate(nil, Self.outputWidth, Self.outputHeight, kCVPixelFormatType_32BGRA,
                                attrs as CFDictionary, &buffer)
        }
        return buffer
    }

    /// Puts the opponent's picture filmed at the same moment into the top half of a waiting battle frame.
    private func drawRival(into buffer: CVPixelBuffer, capturedAt host: TimeInterval) {
        guard let duel = overlaySpec?.duel, let picture = duel.rivalFrames.picture(capturedAt: host) else { return }
        let half = CGFloat(Self.outputHeight) / 2
        let top = CGRect(x: 0, y: half, width: CGFloat(Self.outputWidth), height: half)
        let destination = CIRenderDestination(pixelBuffer: buffer)
        destination.colorSpace = colorSpace
        let image = Self.fill(CIImage(cvPixelBuffer: picture), into: top)
        _ = try? Self.sharedContext.startTask(toRender: image, from: top, to: destination, at: top.origin)
            .waitUntilCompleted()
    }

    /// Battle frame: the opponent fills the top half, my camera the bottom half (both aspect fill).
    static func splitImage(mine source: CIImage, rival: CVPixelBuffer?) -> CIImage {
        let width = CGFloat(outputWidth), half = CGFloat(outputHeight) / 2
        // Core Image's origin is bottom-left: y 0..half is the bottom half.
        let me = fill(source.oriented(cameraOrientation), into: CGRect(x: 0, y: 0, width: width, height: half))
        let top = CGRect(x: 0, y: half, width: width, height: half)
        let them = rival.map { fill(CIImage(cvPixelBuffer: $0), into: top) }
            ?? CIImage(color: CIColor(red: 0.07, green: 0.05, blue: 0.09)).cropped(to: top)
        return them.composited(over: me)
            .cropped(to: CGRect(x: 0, y: 0, width: width, height: CGFloat(outputHeight)))
    }

    /// Aspect-fills `image` into `rect` (center crop).
    private static func fill(_ image: CIImage, into rect: CGRect) -> CIImage {
        let extent = image.extent
        var out = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        let scale = max(rect.width / extent.width, rect.height / extent.height)
        out = out.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let dx = (extent.width * scale - rect.width) / 2
        let dy = (extent.height * scale - rect.height) / 2
        out = out.transformed(by: CGAffineTransform(translationX: rect.minX - dx, y: rect.minY - dy))
        return out.cropped(to: rect)
    }

    /// Rotates and mirrors the sensor image to portrait, then aspect-fills (center crop) to 1080x1920
    /// with its origin at (0, 0).
    static func portraitImage(from source: CIImage) -> CIImage {
        var image = source.oriented(cameraOrientation)
        let extent = image.extent
        image = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        let width = CGFloat(outputWidth), height = CGFloat(outputHeight)
        let scale = max(width / extent.width, height / extent.height)
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let dx = (extent.width * scale - width) / 2
        let dy = (extent.height * scale - height) / 2
        image = image.transformed(by: CGAffineTransform(translationX: -dx, y: -dy))
        return image.cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
    }
}

enum FrameRecorderError: LocalizedError {
    case notStarted
    case noFramesWritten
    case writerFailed(String)

    var errorDescription: String? {
        switch self {
        case .notStarted: return "FrameRecorder: finish() called before start()."
        case .noFramesWritten: return "FrameRecorder: no camera frames were recorded."
        case .writerFailed(let message): return "FrameRecorder: video writer failed (\(message))."
        }
    }
}
