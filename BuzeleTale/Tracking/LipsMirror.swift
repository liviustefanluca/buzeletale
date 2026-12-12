import ARKit
import CoreImage
import UIKit

/// Small square view that shows a live, mirrored close-up of the tracked lips.
/// The tracker pushes images into it; it only asks for them while it is on screen.
final class LipsMirrorView: UIView {

    /// Set by the tracker. Called on main with true when the view enters a window, false when it leaves.
    var onActiveChange: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        layer.contentsGravity = .resizeAspectFill
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onActiveChange?(window != nil)
    }

    /// Main thread only.
    func show(_ image: CGImage) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        CATransaction.commit()
    }
}

/// Crops the mouth region out of each ARFrame and renders it as a small mirrored square.
/// `process` runs on the ARSession delegate queue; the Core Image work runs on its own queue
/// and drops frames while busy, so it never holds up tracking or recording.
final class LipsMirrorRenderer {

    // MARK: Tuning (face-anchor space, meters; tweak on device)

    /// Center of the lips with the mouth closed. +y is up, +z points out of the face.
    static let mouthCenter = SIMD3<Float>(0, -0.048, 0.055)
    /// How far the center drops when the jaw is fully open.
    static let jawDrop: Float = 0.014
    /// Half the side of the square crop. 0.04 m covers both lips with a margin.
    static let halfSide: Float = 0.04
    /// Output side in pixels (about 2x the on-screen size).
    static let outputSide: CGFloat = 200
    /// Rendered frames are at most this often.
    static let minInterval: TimeInterval = 1.0 / 30.0 - 0.004
    /// Exponential smoothing for the crop square (0..1, higher follows faster).
    static let smoothing: CGFloat = 0.4

    /// Must match FrameRecorder.cameraOrientation so the close-up mirrors like the main preview.
    static let cameraOrientation: CGImagePropertyOrientation = .leftMirrored

    // MARK: State

    /// Read and written on the delegate queue only.
    private var smoothedCenter: CGPoint?
    private var smoothedRadius: CGFloat = 0
    private var lastRenderTime: TimeInterval = 0

    private let lock = NSLock()
    private var _active = false
    private var _busy = false
    private weak var _view: LipsMirrorView?
    private var _onImage: ((CGImage) -> Void)?

    /// Called on the render queue with every rendered close-up (the duel sends it to the opponent).
    var onImage: ((CGImage) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onImage }
        set { lock.lock(); _onImage = newValue; lock.unlock() }
    }

    private let renderQueue = DispatchQueue(label: "ro.buzeletale.lipsmirror", qos: .userInitiated)
    private let context: CIContext = {
        let options: [CIContextOption: Any] = [.cacheIntermediates: false]
        if let device = MTLCreateSystemDefaultDevice() {
            return CIContext(mtlDevice: device, options: options)
        }
        return CIContext(options: options)
    }()

    // MARK: View (main)

    @MainActor
    func attach(_ view: LipsMirrorView) {
        lock.lock(); _view = view; lock.unlock()
        view.onActiveChange = { [weak self, weak view] active in
            guard let self else { return }
            self.lock.lock()
            if self._view === view { self._active = active }
            self.lock.unlock()
        }
        if view.window != nil { view.onActiveChange?(true) }
    }

    // MARK: Frames (delegate queue)

    func process(frame: ARFrame, face: ARFaceAnchor?) {
        lock.lock()
        let active = _active
        lock.unlock()
        guard active, let face else {
            if face == nil { smoothedCenter = nil }
            return
        }
        guard frame.timestamp - lastRenderTime >= Self.minInterval else { return }

        guard let square = cropSquare(frame: frame, face: face) else { return }

        lock.lock()
        if _busy { lock.unlock(); return }
        _busy = true
        lock.unlock()
        lastRenderTime = frame.timestamp

        let pixelBuffer = frame.capturedImage
        renderQueue.async { [weak self] in
            guard let self else { return }
            let image = self.render(pixelBuffer, crop: square)
            self.lock.lock()
            self._busy = false
            let view = self._view
            let onImage = self._onImage
            self.lock.unlock()
            guard let image else { return }
            onImage?(image)
            DispatchQueue.main.async { view?.show(image) }
        }
    }

    /// The lips square in captured-image pixels (origin top-left), smoothed over frames.
    private func cropSquare(frame: ARFrame, face: ARFaceAnchor) -> CGRect? {
        let resolution = frame.camera.imageResolution
        let jaw = face.blendShapes[.jawOpen]?.floatValue ?? 0
        var center = Self.mouthCenter
        center.y -= Self.jawDrop * jaw
        let edge = center + SIMD3<Float>(Self.halfSide, 0, 0)

        func project(_ p: SIMD3<Float>) -> CGPoint {
            let world = face.transform * SIMD4<Float>(p, 1)
            return frame.camera.projectPoint(SIMD3<Float>(world.x, world.y, world.z),
                                             orientation: .landscapeRight,
                                             viewportSize: resolution)
        }

        let c = project(center)
        let e = project(edge)
        let radius = hypot(e.x - c.x, e.y - c.y)
        guard radius.isFinite, radius > 4, c.x.isFinite, c.y.isFinite else { return nil }

        if let prev = smoothedCenter {
            let a = Self.smoothing
            smoothedCenter = CGPoint(x: prev.x + (c.x - prev.x) * a, y: prev.y + (c.y - prev.y) * a)
            smoothedRadius += (radius - smoothedRadius) * a
        } else {
            smoothedCenter = c
            smoothedRadius = radius
        }
        guard let sc = smoothedCenter else { return nil }
        return CGRect(x: sc.x - smoothedRadius, y: sc.y - smoothedRadius,
                      width: smoothedRadius * 2, height: smoothedRadius * 2)
    }

    /// Render queue.
    private func render(_ pixelBuffer: CVPixelBuffer, crop: CGRect) -> CGImage? {
        let source = CIImage(cvPixelBuffer: pixelBuffer)
        let height = source.extent.height
        // Core Image's origin is bottom-left.
        let ciCrop = CGRect(x: crop.minX, y: height - crop.maxY, width: crop.width, height: crop.height)
        let clipped = ciCrop.intersection(source.extent)
        guard !clipped.isNull, clipped.width > 4, clipped.height > 4 else { return nil }

        var image = source.cropped(to: ciCrop)
            // Out-of-frame parts of the square stay black instead of shrinking the crop.
            .composited(over: CIImage(color: .black).cropped(to: ciCrop))
            .oriented(Self.cameraOrientation)
        let extent = image.extent
        image = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        let scale = Self.outputSide / max(extent.width, extent.height)
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        let out = CGRect(x: 0, y: 0, width: Self.outputSide, height: Self.outputSide)
        return context.createCGImage(image, from: out)
    }
}
