import ARKit
import SceneKit
import UIKit

/// TrueDepth face tracker. One ARSession, owned by an ARSCNView that also renders the
/// mirrored front-camera feed (the preview). Session callbacks run on a private serial queue.
final class ARFaceTracker: NSObject, FaceTracking, ARSessionDelegate {

    var onSample: ((FaceSample, _ hostTime: TimeInterval) -> Void)?

    /// Read on the delegate queue, written on main: guarded by a lock.
    var onFrame: ((CVPixelBuffer, _ hostTime: TimeInterval) -> Void)? {
        get { frameLock.lock(); defer { frameLock.unlock() }; return _onFrame }
        set { frameLock.lock(); _onFrame = newValue; frameLock.unlock() }
    }

    var isSupported: Bool { ARFaceTrackingConfiguration.isSupported }

    private var _onFrame: ((CVPixelBuffer, TimeInterval) -> Void)?
    private let frameLock = NSLock()
    private let delegateQueue = DispatchQueue(label: "ro.buzeletale.arsession", qos: .userInteractive)
    private var sceneView: ARSCNView?
    private var running = false
    private let lipsMirror = LipsMirrorRenderer()
    private let tongueTracker = TongueTracker()

    // MARK: FaceTracking

    func makePreviewView() -> UIView {
        onMain { self.ensureView() }
    }

    func makeLipsMirrorView() -> UIView {
        onMain {
            let view = LipsMirrorView(frame: .zero)
            self.lipsMirror.attach(view)
            return view
        }
    }

    func start() {
        guard isSupported else { return }
        onMain {
            let view = self.ensureView()
            let config = ARFaceTrackingConfiguration()
            config.maximumNumberOfTrackedFaces = 1
            config.isLightEstimationEnabled = false
            config.isWorldTrackingEnabled = false
            if let format = Self.bestVideoFormat() {
                config.videoFormat = format
            }
            view.session.run(config, options: [.resetTracking, .removeExistingAnchors])
            self.running = true
        }
    }

    func stop() {
        onMain {
            guard self.running else { return }
            self.sceneView?.session.pause()
            self.running = false
        }
    }

    // MARK: Setup

    /// Runs `body` on the main thread (inline when already there).
    private func onMain<T>(_ body: @MainActor () -> T) -> T {
        if Thread.isMainThread { return MainActor.assumeIsolated(body) }
        return DispatchQueue.main.sync { MainActor.assumeIsolated(body) }
    }

    @MainActor
    private func ensureView() -> ARSCNView {
        if let view = sceneView { return view }
        let view = ARSCNView(frame: UIScreen.main.bounds)
        view.scene = SCNScene()
        view.automaticallyUpdatesLighting = false
        view.rendersCameraGrain = false
        view.rendersMotionBlur = false
        view.contentMode = .scaleAspectFill
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.translatesAutoresizingMaskIntoConstraints = true
        view.backgroundColor = .black
        view.clipsToBounds = true
        view.session.delegate = self
        view.session.delegateQueue = delegateQueue
        sceneView = view
        return view
    }

    /// Highest frame rate first, then the largest image among those.
    private static func bestVideoFormat() -> ARConfiguration.VideoFormat? {
        ARFaceTrackingConfiguration.supportedVideoFormats.max { a, b in
            if a.framesPerSecond != b.framesPerSecond { return a.framesPerSecond < b.framesPerSecond }
            return a.imageResolution.width * a.imageResolution.height
                < b.imageResolution.width * b.imageResolution.height
        }
    }

    // MARK: ARSessionDelegate (delegate queue)

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let hostTime = frame.timestamp
        if let onFrame = onFrame {
            onFrame(frame.capturedImage, hostTime)
        }

        var sample = FaceSample.empty
        var trackedFace: ARFaceAnchor?
        for anchor in frame.anchors {
            guard let face = anchor as? ARFaceAnchor, face.isTracked else { continue }
            sample = Self.makeSample(from: face)
            if let dir = tongueTracker.update(frame: frame, face: face, tongueOut: sample.tongueOut ?? 0) {
                sample.tongueX = dir.x
                sample.tongueY = dir.y
            }
            trackedFace = face
            break
        }
        if trackedFace == nil { tongueTracker.reset() }
        lipsMirror.process(frame: frame, face: trackedFace)

        DispatchQueue.main.async { [weak self] in
            self?.onSample?(sample, hostTime)
        }
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        #if DEBUG
        print("[ARFaceTracker] session failed: \(error.localizedDescription)")
        #endif
    }

    private static func makeSample(from face: ARFaceAnchor) -> FaceSample {
        let b = face.blendShapes
        func v(_ key: ARFaceAnchor.BlendShapeLocation) -> Float { b[key]?.floatValue ?? 0 }

        // Head pose (YXZ Euler) from the anchor rotation.
        let m = face.transform
        let pitch = asin(max(-1, min(1, -m.columns.2.y)))
        let yaw = atan2(m.columns.2.x, m.columns.2.z)
        let roll = atan2(m.columns.0.y, m.columns.1.y)

        return FaceSample(
            t: 0,
            tracked: true,
            jawOpen: v(.jawOpen),
            mouthClose: v(.mouthClose),
            mouthFunnel: v(.mouthFunnel),
            mouthPucker: v(.mouthPucker),
            mouthSmile: (v(.mouthSmileLeft) + v(.mouthSmileRight)) * 0.5,
            mouthPress: (v(.mouthPressLeft) + v(.mouthPressRight)) * 0.5,
            mouthRoll: (v(.mouthRollLower) + v(.mouthRollUpper)) * 0.5,
            yaw: yaw,
            pitch: pitch,
            roll: roll,
            tongueOut: v(.tongueOut)
        )
    }
}
