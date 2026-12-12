import AVFoundation
import CoreImage
import CoreVideo
import ImageIO
import Metal

/// Records the front TrueDepth camera frames (ARFrame.capturedImage) into a portrait,
/// mirrored, 1080x1920, 30 fps H.264 file with no audio.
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

    // Touched only on `renderQueue` (after start()).
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var sessionStarted = false
    private var framesWritten = 0
    private var lastPresentationTime: CMTime = .zero
    private var outputURL: URL?
    private var finishing = false

    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    init() {}

    // MARK: TakeRecording

    func start(outputURL: URL) throws {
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
        // The ARKit buffer is held only until this block has rendered it (at most one frame in flight).
        renderQueue.async { [self] in
            self.render(pixelBuffer, at: pts)
            self.lock.lock()
            self.frameInFlight = false
            self.lock.unlock()
        }
    }

    func finish() async throws -> (url: URL, firstSongTime: TimeInterval) {
        let first = stopAccepting()
        return try await withCheckedThrowingContinuation { continuation in
            // Serial queue: runs after every frame already queued.
            renderQueue.async { [self] in
                guard let writer = self.writer, let input = self.input, let url = self.outputURL, !self.finishing else {
                    continuation.resume(throwing: FrameRecorderError.notStarted)
                    return
                }
                self.finishing = true
                guard self.framesWritten > 0, let first else {
                    writer.cancelWriting()
                    continuation.resume(throwing: FrameRecorderError.noFramesWritten)
                    return
                }
                input.markAsFinished()
                let frameDuration = CMTime(value: 1, timescale: CMTimeScale(Self.framesPerSecond))
                writer.endSession(atSourceTime: CMTimeAdd(self.lastPresentationTime, frameDuration))
                writer.finishWriting {
                    if writer.status == .completed {
                        continuation.resume(returning: (url, first))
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

    // MARK: Rendering (renderQueue only)

    private func render(_ source: CVPixelBuffer, at pts: CMTime) {
        guard !finishing, let writer, let input, let adaptor, writer.status == .writing else { return }
        guard input.isReadyForMoreMediaData else { return }
        if framesWritten > 0, CMTimeCompare(pts, lastPresentationTime) <= 0 { return }

        if !sessionStarted {
            writer.startSession(atSourceTime: .zero)
            sessionStarted = true
        }

        guard let output = makeOutputBuffer(pool: adaptor.pixelBufferPool) else { return }
        let image = Self.portraitImage(from: CIImage(cvPixelBuffer: source))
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
        if adaptor.append(output, withPresentationTime: pts) {
            framesWritten += 1
            lastPresentationTime = pts
        }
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
