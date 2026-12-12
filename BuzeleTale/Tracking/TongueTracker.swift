import ARKit
import AVFoundation
import CoreVideo

/// Estimates where the tongue tip points, from the TrueDepth depth map.
///
/// ARKit only reports how far the tongue is out (`tongueOut`), not its direction. When the tongue is out
/// it is the nearest thing to the camera around the mouth, so the near-depth blob in front of the lips,
/// measured against the mouth center in the face's own axes, gives left/right/up/down.
///
/// Runs on the ARSession delegate queue. Depth arrives less often than color frames, so the last
/// estimate is held briefly between depth frames.
final class TongueTracker {
    /// As seen on the mirrored screen: +x right, +y down, each about -1...1. (0, 0) is straight out.
    struct Direction: Equatable {
        var x: Float
        var y: Float
    }

    // MARK: Tuning (face-anchor space, meters; tweak on device)

    /// Center of the lips with the mouth closed; matches LipsMirrorRenderer.
    static let mouthCenter = SIMD3<Float>(0, -0.048, 0.055)
    static let jawDrop: Float = 0.014
    /// Half the side of the square searched for the tongue, around the mouth center.
    static let searchHalfSide: Float = 0.045
    /// Depth points this much nearer than the lips count as tongue.
    static let minProtrusion: Float = 0.010
    /// A straight-out tongue rests on the lower lip, so its tip sits this far below the mouth center.
    static let neutralDrop: Float = 0.008
    /// Tip offset from neutral that maps to a full -1 or 1.
    static let fullReach: Float = 0.022
    /// Below this tongueOut the tongue is in, so there is nothing to look for.
    static let minTongueOut: Float = 0.15
    /// Fewer tongue points than this is noise.
    static let minPoints = 6
    static let holdTime: TimeInterval = 0.25
    /// Exponential smoothing, 0...1 (higher follows faster).
    static let smoothing: Float = 0.45

    private var last: Direction?
    private var lastTime: TimeInterval = 0

    func reset() {
        last = nil
    }

    func update(frame: ARFrame, face: ARFaceAnchor, tongueOut: Float) -> Direction? {
        guard tongueOut >= Self.minTongueOut else {
            last = nil
            return nil
        }
        if let depth = frame.capturedDepthData, let d = measure(frame: frame, face: face, depth: depth) {
            if let l = last {
                let s = Self.smoothing
                last = Direction(x: l.x + (d.x - l.x) * s, y: l.y + (d.y - l.y) * s)
            } else {
                last = d
            }
            lastTime = frame.timestamp
        } else if frame.timestamp - lastTime > Self.holdTime {
            last = nil
        }
        return last
    }

    private func measure(frame: ARFrame, face: ARFaceAnchor, depth: AVDepthData) -> Direction? {
        let data = depth.depthDataType == kCVPixelFormatType_DepthFloat32
            ? depth : depth.converting(toDepthDataType: kCVPixelFormatType_DepthFloat32)
        let map = data.depthDataMap

        let jaw = face.blendShapes[.jawOpen]?.floatValue ?? 0
        var center = Self.mouthCenter
        center.y -= Self.jawDrop * jaw

        func world(_ p: SIMD3<Float>) -> SIMD3<Float> {
            let w = face.transform * SIMD4<Float>(p, 1)
            return SIMD3<Float>(w.x, w.y, w.z)
        }
        // Captured-image pixels (origin top-left); the depth map has the same framing at a lower resolution.
        let resolution = frame.camera.imageResolution
        func project(_ p: SIMD3<Float>) -> CGPoint {
            frame.camera.projectPoint(world(p), orientation: .landscapeRight, viewportSize: resolution)
        }

        let c = project(center)
        let ex = project(center + SIMD3<Float>(0.01, 0, 0))
        let ey = project(center + SIMD3<Float>(0, 0.01, 0))
        let edge = project(center + SIMD3<Float>(Self.searchHalfSide, 0, 0))
        let radius = hypot(edge.x - c.x, edge.y - c.y)
        guard c.x.isFinite, c.y.isFinite, radius.isFinite, radius > 4 else { return nil }

        // Distance of the lips from the camera plane (the camera looks down -z).
        let inCamera = frame.camera.transform.inverse * SIMD4<Float>(world(center), 1)
        let lipDepth = -inCamera.z
        guard lipDepth > 0.1, lipDepth < 1.5 else { return nil }

        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(map) else { return nil }
        let width = CVPixelBufferGetWidth(map)
        let height = CVPixelBufferGetHeight(map)
        let rowBytes = CVPixelBufferGetBytesPerRow(map)
        let sx = CGFloat(width) / resolution.width
        let sy = CGFloat(height) / resolution.height

        let x0 = max(0, Int(((c.x - radius) * sx).rounded(.down)))
        let x1 = min(width - 1, Int(((c.x + radius) * sx).rounded(.up)))
        let y0 = max(0, Int(((c.y - radius) * sy).rounded(.down)))
        let y1 = min(height - 1, Int(((c.y + radius) * sy).rounded(.up)))
        guard x0 < x1, y0 < y1 else { return nil }

        // Weight by protrusion squared so the nearest part, the tip, dominates the centroid.
        var sumW: Float = 0
        var sumX: Float = 0
        var sumY: Float = 0
        var count = 0
        for y in y0...y1 {
            let row = base.advanced(by: y * rowBytes).assumingMemoryBound(to: Float32.self)
            for x in x0...x1 {
                let d = row[x]
                guard d.isFinite, d > 0 else { continue }
                let p = lipDepth - d - Self.minProtrusion
                guard p > 0 else { continue }
                let w = p * p
                sumW += w
                sumX += w * Float(x)
                sumY += w * Float(y)
                count += 1
            }
        }
        guard count >= Self.minPoints, sumW > 0 else { return nil }

        // Tip offset in image pixels, then in centimeters along the face's x and y axes.
        let tip = CGPoint(x: CGFloat(sumX / sumW) / sx, y: CGFloat(sumY / sumW) / sy)
        let off = CGPoint(x: tip.x - c.x, y: tip.y - c.y)
        let axX = CGPoint(x: ex.x - c.x, y: ex.y - c.y)
        let axY = CGPoint(x: ey.x - c.x, y: ey.y - c.y)
        let det = axX.x * axY.y - axX.y * axY.x
        guard abs(det) > 1e-6 else { return nil }
        let alongX = Float((off.x * axY.y - off.y * axY.x) / det) * 0.01
        let alongY = Float((axX.x * off.y - axX.y * off.x) / det) * 0.01

        // Face +x is the face's own left, which the mirrored screen shows on the left; face +y is up.
        let x = -alongX / Self.fullReach
        let y = -(alongY + Self.neutralDrop) / Self.fullReach
        return Direction(x: max(-1, min(1, x)), y: max(-1, min(1, y)))
    }
}
