#if DEBUG
import AVFoundation
import CoreImage
import CoreVideo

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
    private static func frame(at t: Double, in canvas: CGRect) -> CIImage {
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
}
#endif
