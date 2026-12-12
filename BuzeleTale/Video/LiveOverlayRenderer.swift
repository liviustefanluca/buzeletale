import CoreVideo
import Metal
import QuartzCore

/// Draws an OverlayComposer tree on top of a finished 1080x1920 BGRA frame, in place, with CARenderer
/// writing into the frame's own Metal texture. Animations are evaluated at the video time passed to `draw`.
///
/// Facts this relies on (checked in the simulator):
/// - CARenderer does not clear the texture, so the camera picture stays under the overlay.
///   Each frame must be drawn exactly once: a second draw blends the overlay over itself.
/// - Layer changes reach the renderer only after a CATransaction flush, so `draw` flushes first.
/// - With the composer's flipped root, CARenderer's output is upside down compared with
///   AVVideoCompositionCoreAnimationTool, so a container mirrors the tree vertically.
/// Use from one serial queue only.
final class LiveOverlayRenderer {
    let composer: OverlayComposer
    /// Battle: the opponent's half, drawn under mine (my composer holds the end card).
    let rival: OverlayComposer?

    private let queue: MTLCommandQueue
    private let textureCache: CVMetalTextureCache
    private let container = CALayer()
    private var renderer: CARenderer?
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    init?(composer: OverlayComposer, rival: OverlayComposer? = nil) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        var cache: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(nil, nil, device, nil, &cache) == kCVReturnSuccess, let cache else { return nil }
        self.composer = composer
        self.rival = rival
        self.queue = queue
        self.textureCache = cache

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.frame = CGRect(origin: .zero, size: OverlayComposer.canvas)
        container.sublayerTransform = CATransform3DMakeScale(1, -1, 1)
        if let rival {
            rival.root.frame = container.bounds
            container.addSublayer(rival.root)
        }
        composer.root.frame = container.bounds
        container.addSublayer(composer.root)
        CATransaction.commit()
    }

    /// Draws the overlay at `videoTime` over `buffer` and waits until the GPU is done.
    @discardableResult
    func draw(onto buffer: CVPixelBuffer, at videoTime: TimeInterval) -> Bool {
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        var cvTexture: CVMetalTexture?
        guard CVMetalTextureCacheCreateTextureFromImage(nil, textureCache, buffer, nil, .bgra8Unorm,
                                                        width, height, 0, &cvTexture) == kCVReturnSuccess,
              let cvTexture, let texture = CVMetalTextureGetTexture(cvTexture) else { return false }

        if let renderer {
            renderer.setDestination(texture)
        } else {
            let created = CARenderer(mtlTexture: texture, options: [
                kCARendererMetalCommandQueue as String: queue,
                kCARendererColorSpace as String: colorSpace,
            ])
            created.layer = container
            created.bounds = container.bounds
            renderer = created
        }
        guard let renderer else { return false }
        CATransaction.flush()

        renderer.beginFrame(atTime: max(videoTime, 0.0001), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()

        // CARenderer encodes on `queue`; an empty buffer committed after it completes after it.
        guard let fence = queue.makeCommandBuffer() else { return false }
        fence.commit()
        fence.waitUntilCompleted()
        withExtendedLifetime(cvTexture) {}
        CVMetalTextureCacheFlush(textureCache, 0)
        return true
    }
}
