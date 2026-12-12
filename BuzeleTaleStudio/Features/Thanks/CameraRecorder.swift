import AVFoundation
import SwiftUI

/// Front camera + mic into a portrait, mirrored .mov in the temp folder. Main-thread state,
/// capture work on its own queue.
@Observable
final class CameraRecorder: NSObject, AVCaptureFileOutputRecordingDelegate {
    static let maxSeconds: Double = 30

    let session = AVCaptureSession()
    private(set) var isReady = false
    private(set) var isRecording = false
    private(set) var startedAt: Date?
    private(set) var recordedURL: URL?
    private(set) var failure: String?

    @ObservationIgnored private let output = AVCaptureMovieFileOutput()
    @ObservationIgnored private let queue = DispatchQueue(label: "ro.buzeletale.studio.camera")
    @ObservationIgnored private var configured = false

    /// Asks for camera and mic, then starts the preview.
    func start() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            failure = "Permite accesul la cameră din Setări ca să filmezi mesajul."
            return
        }
        let mic = await AVCaptureDevice.requestAccess(for: .audio)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async { [self] in
                let ok = configured || configure(mic: mic)
                if ok, !session.isRunning { session.startRunning() }
                DispatchQueue.main.async {
                    if ok { self.isReady = true } else { self.failure = "Camera frontală nu e disponibilă." }
                    done.resume()
                }
            }
        }
    }

    func stopPreview() {
        isReady = false
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
        }
    }

    func record() {
        guard isReady, !isRecording else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("multumesc-\(UUID().uuidString).mov")
        recordedURL = nil
        isRecording = true
        startedAt = .now
        queue.async { [self] in output.startRecording(to: url, recordingDelegate: self) }
    }

    func stop() {
        guard isRecording else { return }
        queue.async { [self] in output.stopRecording() }
    }

    /// Back to the live camera for another take.
    func discard() {
        if let url = recordedURL { try? FileManager.default.removeItem(at: url) }
        recordedURL = nil
    }

    private func configure(mic: Bool) -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .high
        guard let cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: cam), session.canAddInput(input) else { return false }
        session.addInput(input)
        if mic, let device = AVCaptureDevice.default(for: .audio),
           let audio = try? AVCaptureDeviceInput(device: device), session.canAddInput(audio) {
            session.addInput(audio)
        }
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        output.maxRecordedDuration = CMTime(seconds: Self.maxSeconds, preferredTimescale: 600)
        if let c = output.connection(with: .video) {
            if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
            if c.isVideoMirroringSupported {
                c.automaticallyAdjustsVideoMirroring = false
                c.isVideoMirrored = true   // the fan sees it the way the artist saw the preview
            }
        }
        configured = true
        return true
    }

    // MARK: AVCaptureFileOutputRecordingDelegate

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        // Hitting the 30 s cap reports an "error" that still carries a finished file.
        let finished = error == nil
            || ((error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? false)
        DispatchQueue.main.async {
            self.isRecording = false
            self.startedAt = nil
            if finished {
                self.recordedURL = url
            } else {
                self.failure = "Înregistrarea s-a oprit. Încearcă din nou."
            }
        }
    }
}

/// Live front-camera preview, filling its frame.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.backgroundColor = .black
        v.preview.session = session
        v.preview.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ v: PreviewView, context: Context) {
        if let c = v.preview.connection, c.isVideoRotationAngleSupported(90), c.videoRotationAngle != 90 {
            c.videoRotationAngle = 90
        }
    }
}

/// Plays a clip on a loop, with sound, filling its frame.
struct LoopingVideo: UIViewRepresentable {
    let url: URL

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var looper: AVPlayerLooper?
    }

    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.backgroundColor = .black
        let player = AVQueuePlayer()
        v.looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspectFill
        player.play()
        return v
    }

    func updateUIView(_ v: PlayerView, context: Context) {}

    static func dismantleUIView(_ v: PlayerView, coordinator: ()) {
        v.playerLayer.player?.pause()
        v.looper = nil
    }
}
