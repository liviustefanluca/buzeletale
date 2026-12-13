import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import QuartzCore
import UIKit
import VideoToolbox

// The opponent's camera travels as hardware H.264 and the lips close-up as small JPEGs, both on the
// duel's video connection (`DuelWire`). Frame: 1 byte kind, 4 bytes big-endian length, then the body.
// - cameraFormat: H.264 parameter sets, sent before every keyframe: 1 byte count, then per set
//   2 bytes big-endian length + the set.
// - camera: 8 bytes big-endian capture time (Float64 bits, sender's host clock), then one H.264 frame in
//   AVCC form (4-byte length-prefixed NAL units), as VideoToolbox makes it.
// - mirror: one JPEG.

enum DuelFrameKind: UInt8 {
    case camera = 1
    case mirror = 2
    case cameraFormat = 3
}

/// Shows the opponent's media, aspect fill. Main thread only, except `playout`.
/// The camera is H.264 decoded and drawn by an `AVSampleBufferDisplayLayer`; the close-up is a plain image.
final class DuelFrameView: UIView {
    private let videoLayer = AVSampleBufferDisplayLayer()
    /// Feed camera frames here from any thread.
    nonisolated let playout: DuelPlayout

    override init(frame: CGRect) {
        playout = DuelPlayout(layer: videoLayer)
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = true
        layer.contentsGravity = .resizeAspectFill
        isUserInteractionEnabled = false
        videoLayer.videoGravity = .resizeAspectFill
        layer.addSublayer(videoLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        videoLayer.frame = bounds
        CATransaction.commit()
    }

    func show(_ image: CGImage) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        CATransaction.commit()
    }

    func clear() {
        layer.contents = nil
        playout.reset()
    }
}

/// Plays the opponent's frames on the sender's own timing, `lag` behind (see `RivalFrames.playoutLag`), so
/// bursty arrival over the phone-to-phone Wi-Fi does not show as stutter. Frames are stamped with their capture
/// time on the sender's clock; the layer's timebase runs on my host clock `lag` behind and re-syncs when the
/// lag moves.
final class DuelPlayout: @unchecked Sendable {
    private let renderer: AVSampleBufferVideoRenderer
    private let timebase: CMTimebase
    private let lock = NSLock()
    private var started = false

    init(layer: AVSampleBufferDisplayLayer) {
        renderer = layer.sampleBufferRenderer
        var tb: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault, sourceClock: CMClockGetHostTimeClock(),
                                        timebaseOut: &tb)
        timebase = tb!
        CMTimebaseSetRate(timebase, rate: 0)
        layer.controlTimebase = timebase
    }

    func enqueue(_ sample: CMSampleBuffer, lag: TimeInterval) {
        lock.lock()
        let wanted = CACurrentMediaTime() - lag
        let now = CMTimebaseGetTime(timebase).seconds
        if !started || abs(now - wanted) > 0.04 {
            CMTimebaseSetTime(timebase, time: CMTime(seconds: wanted, preferredTimescale: 90_000))
            CMTimebaseSetRate(timebase, rate: 1)
            started = true
        }
        lock.unlock()
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(sample)
    }

    func reset() {
        lock.lock()
        started = false
        CMTimebaseSetRate(timebase, rate: 0)
        lock.unlock()
        renderer.flush(removingDisplayedImage: true, completionHandler: nil)
    }
}

/// Encodes my camera (H.264) and lips close-ups (JPEG) and writes them to the stream.
/// `sendCamera` runs on the ARSession queue, `sendMirror` on the lips renderer queue; both return at once
/// and drop the frame while the previous one of the same kind is still being encoded or written.
final class DuelVideoSender: @unchecked Sendable {
    /// Encoded camera size (portrait, mirrored like the preview).
    static let cameraSize = (width: 720, height: 960)
    static let frameRate: Double = 30
    /// Under 1/30 s so a 30 fps camera keeps every frame and a 60 fps one every second frame.
    static let cameraInterval: TimeInterval = 1.0 / frameRate - 0.008
    static let mirrorInterval: TimeInterval = 1.0 / 15.0 - 0.004
    static let mirrorQuality: CGFloat = 0.6
    /// Bitrate steps in bits per second, lowest first. Starts at `startLevel`, moves up while the link
    /// keeps up and down when writes back up.
    static let bitrates = [500_000, 800_000, 1_200_000, 1_800_000, 2_500_000, 3_500_000]
    static let startLevel = 3
    /// Frames in a row that must go out fast before stepping up a level.
    static let upAfter = 48

    private let lock = NSLock()
    private var stream: DuelWire?
    private var cameraBusy = false
    /// Bumped every time the camera slot is taken: a late completion of an older frame frees nothing.
    private var cameraToken = 0
    private var mirrorBusy = false
    /// A slot busy longer than this is released (a frame lost when a connection dropped mid-write).
    static let staleBusy: TimeInterval = 1.0
    private var lastCamera: TimeInterval = 0
    private var lastMirror: TimeInterval = 0
    private var level = DuelVideoSender.startLevel
    private var appliedLevel = -1
    private var fastStreak = 0
    private var forceKeyframe = true
    private var statFrames = 0
    private var statBytes = 0
    private var statStart: TimeInterval = 0
    private var statConvert: TimeInterval = 0
    private var statEncode: TimeInterval = 0
    private var statWrite: TimeInterval = 0
    private var statStuck = 0
    /// Rotates and scales the camera on the media hardware, off the GPU (which the clip recorder keeps busy).
    private let converter = CameraConverter(width: DuelVideoSender.cameraSize.width,
                                            height: DuelVideoSender.cameraSize.height)

    private var encoder: VTCompressionSession?
    /// The opponent's camera, decoded for the duel clip while it records.
    let rivalFrames = RivalFrames()
    private let cameraQueue = DispatchQueue(label: "ro.buzeletale.duel.camera", qos: .userInitiated)
    private let mirrorQueue = DispatchQueue(label: "ro.buzeletale.duel.mirror", qos: .userInitiated)
    private let context: CIContext = {
        let options: [CIContextOption: Any] = [.cacheIntermediates: false]
        if let device = MTLCreateSystemDefaultDevice() { return CIContext(mtlDevice: device, options: options) }
        return CIContext(options: options)
    }()
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    deinit {
        if let encoder { VTCompressionSessionInvalidate(encoder) }
    }

    func attach(_ stream: DuelWire) {
        lock.lock()
        self.stream = stream
        // A frame cut off by the previous duel must not block this one.
        cameraBusy = false
        mirrorBusy = false
        statFrames = 0
        statBytes = 0
        statStart = 0
        statConvert = 0
        statEncode = 0
        statWrite = 0
        statStuck = 0
        cameraToken += 1
        forceKeyframe = true
        level = Self.startLevel
        fastStreak = 0
        lock.unlock()
    }

    func detach() {
        lock.lock()
        stream = nil
        lock.unlock()
    }

    // MARK: Camera (AR queue)

    func sendCamera(_ pixelBuffer: CVPixelBuffer, host: TimeInterval) {
        lock.lock()
        if cameraBusy, host - lastCamera > Self.staleBusy {
            cameraBusy = false
            forceKeyframe = true
            statStuck += 1
        }
        guard stream != nil, !cameraBusy, host - lastCamera >= Self.cameraInterval else { lock.unlock(); return }
        cameraBusy = true
        cameraToken += 1
        let token = cameraToken
        lastCamera = host
        lock.unlock()

        cameraQueue.async { [self] in
            if !encode(pixelBuffer, host: host, token: token) { release(token, keyframe: false) }
        }
    }

    /// Frees the camera slot, unless a newer frame took it since.
    private func release(_ token: Int, keyframe: Bool) {
        lock.lock()
        if token == cameraToken { cameraBusy = false }
        if keyframe { forceKeyframe = true }
        lock.unlock()
    }

    /// Scales and mirrors the camera into an encoder buffer and hands it to VideoToolbox.
    /// Returns false when nothing was submitted (the caller then frees the slot).
    private func encode(_ pixelBuffer: CVPixelBuffer, host: TimeInterval, token: Int) -> Bool {
        guard let session = encoderSession() else { return false }

        lock.lock()
        let wanted = level
        let keyframe = forceKeyframe
        forceKeyframe = false
        lock.unlock()
        if wanted != appliedLevel {
            applyBitrate(Self.bitrates[wanted], to: session)
            appliedLevel = wanted
        }

        guard let pool = VTCompressionSessionGetPixelBufferPool(session) else {
            NSLog("%@", "[Duel] encoder has no buffer pool")
            return false
        }
        var target: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &target)
        guard let target else {
            NSLog("%@", "[Duel] encoder buffer pool empty")
            return false
        }

        let convertStart = CACurrentMediaTime()
        if !converter.convert(pixelBuffer, into: target) {
            renderWithCoreImage(pixelBuffer, into: target)
        }
        let submitted = CACurrentMediaTime()

        let props: CFDictionary? = keyframe
            ? [kVTEncodeFrameOptionKey_ForceKeyFrame: kCFBooleanTrue] as CFDictionary
            : nil
        let pts = CMTime(seconds: host, preferredTimescale: 600)
        let status = VTCompressionSessionEncodeFrame(session, imageBuffer: target, presentationTimeStamp: pts,
                                                     duration: .invalid, frameProperties: props,
                                                     infoFlagsOut: nil) { [weak self] status, _, sample in
            guard let self else { return }
            guard status == noErr, let sample else {
                if status != noErr { NSLog("%@", "[Duel] encode failed: \(status)") }
                self.release(token, keyframe: true)
                return
            }
            let encoded = CACurrentMediaTime()
            self.writeEncoded(sample, token: token, convert: submitted - convertStart, encode: encoded - submitted)
        }
        if status != noErr {
            NSLog("%@", "[Duel] encode refused: \(status)")
            lock.lock(); forceKeyframe = true; lock.unlock()
            return false
        }
        return true
    }

    /// The old GPU path, used only if the hardware converter cannot handle this camera format.
    private func renderWithCoreImage(_ pixelBuffer: CVPixelBuffer, into target: CVPixelBuffer) {
        var image = CIImage(cvPixelBuffer: pixelBuffer).oriented(LipsMirrorRenderer.cameraOrientation)
        let extent = image.extent
        image = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        let w = CGFloat(Self.cameraSize.width), h = CGFloat(Self.cameraSize.height)
        let scale = max(w / max(extent.width, 1), h / max(extent.height, 1))
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        image = image.transformed(by: CGAffineTransform(translationX: (w - image.extent.width) / 2,
                                                        y: (h - image.extent.height) / 2))
        context.render(image, to: target, bounds: CGRect(x: 0, y: 0, width: w, height: h), colorSpace: colorSpace)
    }

    private func encoderSession() -> VTCompressionSession? {
        if let encoder { return encoder }
        let attrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
            kCVPixelBufferMetalCompatibilityKey: true,
        ]
        var session: VTCompressionSession?
        let status = VTCompressionSessionCreate(allocator: nil, width: Int32(Self.cameraSize.width),
                                                height: Int32(Self.cameraSize.height),
                                                codecType: kCMVideoCodecType_H264, encoderSpecification: nil,
                                                imageBufferAttributes: attrs as CFDictionary,
                                                compressedDataAllocator: nil, outputCallback: nil, refcon: nil,
                                                compressionSessionOut: &session)
        guard status == noErr, let session else {
            NSLog("%@", "[Duel] H.264 encoder failed: \(status)")
            return nil
        }
        func set(_ key: CFString, _ value: CFTypeRef) { VTSessionSetProperty(session, key: key, value: value) }
        set(kVTCompressionPropertyKey_RealTime, kCFBooleanTrue)
        set(kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_H264_High_AutoLevel)
        set(kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse)
        set(kVTCompressionPropertyKey_MaxFrameDelayCount, 0 as CFNumber)
        set(kVTCompressionPropertyKey_ExpectedFrameRate, Self.frameRate as CFNumber)
        set(kVTCompressionPropertyKey_MaxKeyFrameInterval, 60 as CFNumber)
        set(kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, 2 as CFNumber)
        set(kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality, kCFBooleanTrue)
        VTCompressionSessionPrepareToEncodeFrames(session)
        encoder = session
        return session
    }

    private func applyBitrate(_ bps: Int, to session: VTCompressionSession) {
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: bps as CFNumber)
        // Hard cap: 1.5× the average over any one second, in bytes.
        let limits = [Double(bps) * 1.5 / 8, 1.0] as CFArray
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_DataRateLimits, value: limits)
    }

    /// Writes the parameter sets (on keyframes) and the frame, then frees the camera slot.
    private func writeEncoded(_ sample: CMSampleBuffer, token: Int, convert: TimeInterval, encode: TimeInterval) {
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]]
        let isKeyframe = !(attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool ?? false)

        var format: Data?
        if isKeyframe, let desc = CMSampleBufferGetFormatDescription(sample) {
            format = Self.parameterSets(desc)
        }
        guard let block = CMSampleBufferGetDataBuffer(sample) else {
            release(token, keyframe: false)
            return
        }
        let length = CMBlockBufferGetDataLength(block)
        var frame = Data(count: length + 8)
        // Capture time first, for the receiver's playout.
        let captured = CMSampleBufferGetPresentationTimeStamp(sample).seconds.bitPattern.bigEndian
        withUnsafeBytes(of: captured) { frame.replaceSubrange(0..<8, with: $0) }
        let copied = frame.withUnsafeMutableBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base + 8)
        }
        guard copied == noErr else {
            release(token, keyframe: true)
            return
        }

        if let format { write(format, kind: .cameraFormat, done: nil) }
        let started = CACurrentMediaTime()
        let bytes = frame.count + (format?.count ?? 0)
        write(frame, kind: .camera) { [self] ok in
            adapt(token: token, writeTime: CACurrentMediaTime() - started, bytes: bytes, ok: ok,
                  convert: convert, encode: encode)
        }
    }

    static func parameterSets(_ desc: CMFormatDescription) -> Data? {
        var count = 0
        guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(desc, parameterSetIndex: 0, parameterSetPointerOut: nil,
                                                                 parameterSetSizeOut: nil, parameterSetCountOut: &count,
                                                                 nalUnitHeaderLengthOut: nil) == noErr, count > 0 else { return nil }
        var out = Data([UInt8(count)])
        for i in 0..<count {
            var ptr: UnsafePointer<UInt8>?
            var size = 0
            guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(desc, parameterSetIndex: i, parameterSetPointerOut: &ptr,
                                                                     parameterSetSizeOut: &size, parameterSetCountOut: nil,
                                                                     nalUnitHeaderLengthOut: nil) == noErr, let ptr else { return nil }
            out.append(UInt8(size >> 8))
            out.append(UInt8(size & 0xFF))
            out.append(ptr, count: size)
        }
        return out
    }

    // MARK: Lips close-up (renderer queue)

    func sendMirror(_ cgImage: CGImage) {
        let now = CACurrentMediaTime()
        lock.lock()
        if mirrorBusy, now - lastMirror > Self.staleBusy { mirrorBusy = false }
        guard stream != nil, !mirrorBusy, now - lastMirror >= Self.mirrorInterval else { lock.unlock(); return }
        mirrorBusy = true
        lastMirror = now
        lock.unlock()

        mirrorQueue.async { [self] in
            let key = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
            let data = context.jpegRepresentation(of: CIImage(cgImage: cgImage), colorSpace: colorSpace,
                                                  options: [key: Self.mirrorQuality])
            guard let data else {
                lock.lock(); mirrorBusy = false; lock.unlock()
                return
            }
            write(data, kind: .mirror) { [self] _ in
                lock.lock(); mirrorBusy = false; lock.unlock()
            }
        }
    }

    // MARK: Private

    /// Steps the bitrate down when a frame took longer to write than the frame interval (the link is full),
    /// and up after a long run of fast writes. Logs the real rate every 3 s.
    private func adapt(token: Int, writeTime: TimeInterval, bytes: Int, ok: Bool,
                       convert: TimeInterval, encode: TimeInterval) {
        let now = CACurrentMediaTime()
        lock.lock()
        if token == cameraToken { cameraBusy = false }
        if !ok { forceKeyframe = true }
        if writeTime > Self.cameraInterval * 1.5 {
            fastStreak = 0
            if level > 0 { level -= 1 }
        } else if writeTime < Self.cameraInterval * 0.5 {
            fastStreak += 1
            if fastStreak >= Self.upAfter, level < Self.bitrates.count - 1 {
                level += 1
                fastStreak = 0
            }
        } else {
            fastStreak = 0
        }
        if statStart == 0 { statStart = now }
        statFrames += 1
        statBytes += bytes
        statConvert += convert
        statEncode += encode
        statWrite += writeTime
        let elapsed = now - statStart
        var line: String?
        if elapsed >= 3 {
            let n = Double(max(statFrames, 1))
            line = String(format: "[Duel] video H.264 %dx%d %.1f fps, %.0f kbps sent, target %d kbps; "
                          + "convert %.1f ms, encode %.1f ms, write %.1f ms, %d stuck, thermal %d",
                          Self.cameraSize.width, Self.cameraSize.height, Double(statFrames) / elapsed,
                          Double(statBytes) * 8 / 1000 / elapsed, Self.bitrates[level] / 1000,
                          statConvert / n * 1000, statEncode / n * 1000, statWrite / n * 1000, statStuck,
                          ProcessInfo.processInfo.thermalState.rawValue)
            statFrames = 0
            statBytes = 0
            statConvert = 0
            statEncode = 0
            statWrite = 0
            statStuck = 0
            statStart = now
        }
        lock.unlock()
        if let line { NSLog("%@", line) }
    }

    private func write(_ data: Data, kind: DuelFrameKind, done: ((Bool) -> Void)?) {
        lock.lock()
        let s = stream
        lock.unlock()
        guard let s else { done?(false); return }
        s.send(kind.rawValue, data, completion: done)
    }
}

/// What the reader hands over: a ready-to-show close-up or an H.264 frame for the display layer.
enum DuelIncomingFrame: @unchecked Sendable {
    case camera(CMSampleBuffer)
    case mirror(CGImage)
}

/// Takes the opponent's frames off the video wire, decodes close-ups and wraps H.264 frames on its own
/// queue, and hands them to `onFrame`.
final class DuelVideoReceiver: @unchecked Sendable {
    private let wire: DuelWire
    private let onFrame: (DuelIncomingFrame) -> Void
    private let frames: RivalFrames
    private let queue = DispatchQueue(label: "ro.buzeletale.duel.decode", qos: .userInitiated)
    private var format: CMVideoFormatDescription?
    private var statFrames = 0
    private var statMirrors = 0
    private var statStart: TimeInterval = 0

    init(wire: DuelWire, frames: RivalFrames, onFrame: @escaping (DuelIncomingFrame) -> Void) {
        self.wire = wire
        self.frames = frames
        self.onFrame = onFrame
    }

    func start() {
        wire.setOnFrame { [weak self] type, body in
            let arrived = CACurrentMediaTime()
            self?.queue.async { self?.handle(type, body, arrived: arrived) }
        }
    }

    func stop() {
        wire.setOnFrame(nil)
    }

    private func handle(_ type: UInt8, _ body: Data, arrived: TimeInterval) {
        if statStart == 0 { statStart = arrived }
        if arrived - statStart >= 3 {
            NSLog("%@", String(format: "[Duel] received %.1f camera fps, %.1f close-up fps%@",
                               Double(statFrames) / (arrived - statStart), Double(statMirrors) / (arrived - statStart),
                               format == nil ? ", no format yet" : ""))
            statFrames = 0
            statMirrors = 0
            statStart = arrived
        }
        switch DuelFrameKind(rawValue: type) {
        case .cameraFormat:
            format = Self.makeFormat(body)
            if format == nil { NSLog("%@", "[Duel] bad H.264 format packet") }
        case .camera:
            statFrames += 1
            guard body.count > 12, let format else { break }
            let bits = body.prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
            let captured = Double(bitPattern: bits)
            let avcc = Data(body.dropFirst(8))
            // Decoded once: the screen plays the pictures on the sender's clock, the clip takes the newest.
            if let sample = Self.makeSample(avcc, format: format, host: captured) {
                frames.decode(sample, isKeyframe: Self.isIDR(avcc)) { [onFrame] image, pts in
                    if let shown = Self.imageSample(image, pts: pts) { onFrame(.camera(shown)) }
                }
            }
        case .mirror:
            statMirrors += 1
            if let image = Self.decodeJPEG(body) { onFrame(.mirror(image)) }
        case nil:
            break
        }
    }

    private static func decodeJPEG(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        return CGImageSourceCreateImageAtIndex(source, 0, options)
    }

    /// Parses the parameter-set packet into a format description.
    static func makeFormat(_ data: Data) -> CMVideoFormatDescription? {
        let bytes = [UInt8](data)
        guard let count = bytes.first, count > 0 else { return nil }
        var sets: [[UInt8]] = []
        var i = 1
        for _ in 0..<Int(count) {
            guard i + 2 <= bytes.count else { return nil }
            let size = Int(bytes[i]) << 8 | Int(bytes[i + 1])
            i += 2
            guard i + size <= bytes.count else { return nil }
            sets.append(Array(bytes[i..<i + size]))
            i += size
        }
        var desc: CMVideoFormatDescription?
        let status = withPointers(sets) { pointers, sizes in
            CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: sets.count,
                                                                parameterSetPointers: pointers,
                                                                parameterSetSizes: sizes,
                                                                nalUnitHeaderLength: 4, formatDescriptionOut: &desc)
        }
        return status == noErr ? desc : nil
    }

    private static func withPointers<R>(_ sets: [[UInt8]],
                                        _ body: (UnsafePointer<UnsafePointer<UInt8>>, UnsafePointer<Int>) -> R) -> R {
        let buffers = sets.map { set -> UnsafeMutablePointer<UInt8> in
            let p = UnsafeMutablePointer<UInt8>.allocate(capacity: set.count)
            p.initialize(from: set, count: set.count)
            return p
        }
        defer { buffers.forEach { $0.deallocate() } }
        let pointers = buffers.map { UnsafePointer($0) }
        let sizes = sets.map(\.count)
        return pointers.withUnsafeBufferPointer { p in
            sizes.withUnsafeBufferPointer { s in body(p.baseAddress!, s.baseAddress!) }
        }
    }

    /// Wraps one AVCC frame in a sample buffer stamped `host` (seconds), marked as a keyframe or not from
    /// its NAL units (the clip writer must start on a keyframe and needs the sync flags).
    static func makeSample(_ data: Data, format: CMVideoFormatDescription, host: TimeInterval) -> CMSampleBuffer? {
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: data.count,
                                                 blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
                                                 offsetToData: 0, dataLength: data.count,
                                                 flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr,
              let block else { return nil }
        let copied = data.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: block, offsetIntoDestination: 0, dataLength: data.count)
        }
        guard copied == noErr else { return nil }

        var sample: CMSampleBuffer?
        var size = data.count
        var timing = CMSampleTimingInfo(duration: .invalid,
                                        presentationTimeStamp: CMTime(seconds: host, preferredTimescale: 90_000),
                                        decodeTimeStamp: .invalid)
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
                                        sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                        sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample) == noErr,
              let sample else { return nil }
        if !isIDR(data), let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sample
    }

    /// A decoded picture as a sample buffer for the display layer, shown at `pts` (sender's clock).
    static func imageSample(_ image: CVPixelBuffer, pts: CMTime) -> CMSampleBuffer? {
        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: image,
                                                           formatDescriptionOut: &format) == noErr,
              let format else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: image, formatDescription: format,
                                                       sampleTiming: &timing, sampleBufferOut: &sample) == noErr
        else { return nil }
        return sample
    }

    /// True when the AVCC frame holds an IDR slice (NAL type 5).
    static func isIDR(_ data: Data) -> Bool {
        let bytes = [UInt8](data)
        var i = 0
        while i + 5 <= bytes.count {
            let length = Int(bytes[i]) << 24 | Int(bytes[i + 1]) << 16 | Int(bytes[i + 2]) << 8 | Int(bytes[i + 3])
            if bytes[i + 4] & 0x1F == 5 { return true }
            guard length > 0 else { return false }
            i += 4 + length
        }
        return false
    }
}

/// Decodes the opponent's camera (one hardware decode for both the screen and the clip) and measures how late
/// frames arrive. While the duel clip records (`setActive(true)`) it keeps the last second and a half of pictures,
/// so the recorder can take the one filmed at the same moment as each of my frames.
final class RivalFrames: @unchecked Sendable {
    /// Extra playout delay on top of the worst recent lateness.
    static let margin: TimeInterval = 0.03
    private let lock = NSLock()
    private var active = false
    /// Decoded pictures by capture time (sender's clock), oldest first. Only while active.
    private var ring: [(pts: TimeInterval, image: CVPixelBuffer)] = []
    /// Arrival minus capture time per frame (my clock minus theirs, plus the network delay), last 10 s.
    private var lags: [(at: TimeInterval, lag: TimeInterval)] = []
    private var lag: TimeInterval?
    private var lagUpdated: TimeInterval = 0
    // Decode queue only.
    private var session: VTDecompressionSession?
    private var format: CMFormatDescription?
    private var failures = 0
    /// Decode errors in a row; past `resetAfter` the decoder starts again on the next keyframe.
    private var failStreak = 0
    static let resetAfter = 5
    /// When the last picture came out of the decoder (my clock), for the stall watchdog.
    private var lastPicture: TimeInterval = 0

    /// Seconds since the opponent's last decoded picture, or nil if none came yet.
    var sinceLastPicture: TimeInterval? {
        lock.lock(); defer { lock.unlock() }
        return lastPicture == 0 ? nil : CACurrentMediaTime() - lastPicture
    }

    /// Forgets the last picture time (a new duel or a new video connection).
    func resetWatch() {
        lock.lock(); lastPicture = 0; lock.unlock()
    }

    func setActive(_ on: Bool) {
        lock.lock()
        active = on
        ring = []
        lock.unlock()
    }

    /// How far behind my clock the screen plays their frames: the worst lateness of the last 2 s plus a margin,
    /// easing down slowly when the link calms.
    var playoutLag: TimeInterval {
        lock.lock(); defer { lock.unlock() }
        return lag ?? 0.15
    }

    /// The picture filmed at the same moment as my frame captured at `host`, or the closest earlier one.
    func picture(capturedAt host: TimeInterval) -> CVPixelBuffer? {
        lock.lock(); defer { lock.unlock() }
        guard !ring.isEmpty else { return nil }
        // The smallest lag is (nearly) the clock difference alone.
        let offset = lags.map(\.lag).min() ?? 0
        let theirs = host - offset + 0.005
        return ring.last(where: { $0.pts <= theirs })?.image ?? ring.first?.image
    }

    /// For tests: a picture filmed now on my own clock.
    func store(_ buffer: CVPixelBuffer) {
        record(buffer, pts: CACurrentMediaTime())
    }

    private func record(_ image: CVPixelBuffer, pts: TimeInterval) {
        let now = CACurrentMediaTime()
        lock.lock()
        defer { lock.unlock() }
        let late = now - pts
        lags.append((now, late))
        if let first = lags.first, now - first.at > 10 { lags.removeAll { now - $0.at > 10 } }
        let worst = lags.reversed().prefix { now - $0.at <= 2 }.map(\.lag).max() ?? late
        let target = worst + Self.margin
        if let current = lag, target < current {
            lag = max(target, current - 0.05 * (now - lagUpdated))
        } else {
            lag = target
        }
        lagUpdated = now
        guard active else { return }
        ring.append((pts, image))
        if let newest = ring.last?.pts { ring.removeAll { newest - $0.pts > 1.5 } }
    }

    /// Decodes one frame and hands the picture to `shown` (with the sample's time). Call from one queue.
    func decode(_ sample: CMSampleBuffer, isKeyframe: Bool, shown: @escaping (CVPixelBuffer, CMTime) -> Void) {
        guard let desc = CMSampleBufferGetFormatDescription(sample) else { return }
        if failStreak >= Self.resetAfter, let broken = session {
            // Errors in a row: a fresh decoder from the next keyframe beats a frozen half.
            NSLog("%@", "[Duel] rival decoder reset after \(failStreak) errors")
            VTDecompressionSessionInvalidate(broken)
            session = nil
            format = nil
            failStreak = 0
        }
        if session == nil || format.map({ !CMFormatDescriptionEqual($0, otherFormatDescription: desc) }) ?? true {
            // A new decoder starts on a keyframe, or it shows garbage until the next one.
            guard isKeyframe else { return }
            if let session { VTDecompressionSessionInvalidate(session) }
            session = nil
            let attributes: [CFString: Any] = [
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
                kCVPixelBufferMetalCompatibilityKey: true,
            ]
            var made: VTDecompressionSession?
            let status = VTDecompressionSessionCreate(allocator: nil, formatDescription: desc, decoderSpecification: nil,
                                                      imageBufferAttributes: attributes as CFDictionary,
                                                      outputCallback: nil, decompressionSessionOut: &made)
            guard status == noErr, let made else {
                NSLog("%@", "[Duel] rival decoder failed: \(status)")
                return
            }
            session = made
            format = desc
        }
        guard let session else { return }
        let status = VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) {
            [weak self] status, _, image, pts, _ in
            guard let self else { return }
            guard status == noErr, let image else {
                self.failures += 1
                self.failStreak += 1
                if self.failures % 30 == 1 { NSLog("%@", "[Duel] rival decode error \(status)") }
                return
            }
            self.failStreak = 0
            self.lock.lock(); self.lastPicture = CACurrentMediaTime(); self.lock.unlock()
            self.record(image, pts: pts.seconds)
            shown(image, pts)
        }
        if status != noErr {
            // A broken decoder: start again on the next keyframe.
            VTDecompressionSessionInvalidate(session)
            self.session = nil
            format = nil
            failStreak = 0
        }
    }
}

/// Turns the landscape front-camera buffer into the portrait, mirrored encoder picture on the media
/// hardware: scale (VTPixelTransferSession), then rotate and flip (VTPixelRotationSession).
/// Matches `CIImage.oriented(LipsMirrorRenderer.cameraOrientation)` with aspect fill (checked by DuelClipSelfTest).
final class CameraConverter {
    /// Rotation and flip equal to `.leftMirrored`.
    static var rotation: CFString = kVTRotation_CW90
    static var flipHorizontal = true
    static var flipVertical = false

    private let width: Int
    private let height: Int
    private var transfer: VTPixelTransferSession?
    private var rotator: VTPixelRotationSession?
    private var scaled: CVPixelBuffer?
    private var failed = false

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    /// False when the hardware path is unavailable for this input (the caller falls back).
    func convert(_ source: CVPixelBuffer, into target: CVPixelBuffer) -> Bool {
        guard !failed else { return false }
        let sw = CVPixelBufferGetWidth(source), sh = CVPixelBufferGetHeight(source)
        // Landscape source scaled to the target's rotated size; crop the source to that aspect first.
        let lw = height, lh = width
        guard sw > 0, sh > 0 else { return false }
        if transfer == nil {
            var t: VTPixelTransferSession?
            var r: VTPixelRotationSession?
            guard VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &t) == noErr,
                  VTPixelRotationSessionCreate(nil, &r) == noErr,
                  let t, let r else {
                failed = true
                NSLog("%@", "[Duel] hardware converter unavailable, using the GPU")
                return false
            }
            VTSessionSetProperty(t, key: kVTPixelTransferPropertyKey_ScalingMode,
                                 value: kVTScalingMode_CropSourceToCleanAperture)
            VTSessionSetProperty(t, key: kVTPixelTransferPropertyKey_RealTime, value: kCFBooleanTrue)
            VTSessionSetProperty(r, key: kVTPixelRotationPropertyKey_Rotation, value: Self.rotation)
            VTSessionSetProperty(r, key: kVTPixelRotationPropertyKey_FlipHorizontalOrientation,
                                 value: Self.flipHorizontal ? kCFBooleanTrue : kCFBooleanFalse)
            VTSessionSetProperty(r, key: kVTPixelRotationPropertyKey_FlipVerticalOrientation,
                                 value: Self.flipVertical ? kCFBooleanTrue : kCFBooleanFalse)
            transfer = t
            rotator = r
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, lw, lh, CVPixelBufferGetPixelFormatType(target),
                                [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &buffer)
            scaled = buffer
        }
        guard let transfer, let rotator, let scaled else { return false }

        // Center crop of the source with the scaled buffer's aspect (aspect fill).
        let aspect = Double(lw) / Double(lh)
        var cw = Double(sw), ch = Double(sw) / aspect
        if ch > Double(sh) { ch = Double(sh); cw = ch * aspect }
        let aperture: [CFString: Any] = [
            kCVImageBufferCleanApertureWidthKey: cw,
            kCVImageBufferCleanApertureHeightKey: ch,
            kCVImageBufferCleanApertureHorizontalOffsetKey: 0,
            kCVImageBufferCleanApertureVerticalOffsetKey: 0,
        ]
        CVBufferSetAttachment(source, kCVImageBufferCleanApertureKey, aperture as CFDictionary, .shouldNotPropagate)
        let status = VTPixelTransferSessionTransferImage(transfer, from: source, to: scaled)
        CVBufferRemoveAttachment(source, kCVImageBufferCleanApertureKey)
        guard status == noErr else {
            failed = true
            NSLog("%@", "[Duel] hardware scale failed: \(status), using the GPU")
            return false
        }
        let rotated = VTPixelRotationSessionRotateImage(rotator, scaled, target)
        guard rotated == noErr else {
            failed = true
            NSLog("%@", "[Duel] hardware rotate failed: \(rotated), using the GPU")
            return false
        }
        return true
    }
}
