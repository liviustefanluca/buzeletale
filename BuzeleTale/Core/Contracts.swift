import Foundation
import CoreVideo
import SwiftUI
import UIKit

// Module boundaries. Each module implements its protocol in its own folder;
// App/ServiceWiring.swift plugs the concrete types into `Services`.
// Feature code only talks to `Services`, never to a concrete type from another module.

// MARK: Tracking (Tracking/)

protocol FaceTracking: AnyObject {
    /// False on devices without TrueDepth face tracking.
    var isSupported: Bool { get }
    /// Called on the main thread for every ARFrame with a face (about 60 Hz).
    /// `hostTime` is ARFrame.timestamp (seconds, same clock as CACurrentMediaTime()).
    /// The sample's `t` is 0; the orchestrator converts hostTime to song time.
    var onSample: ((FaceSample, _ hostTime: TimeInterval) -> Void)? { get set }
    /// Called on the ARSession delegate queue (NOT main) for every camera frame.
    /// The buffer is ARFrame.capturedImage (landscape, unmirrored, YUV 420f).
    var onFrame: ((CVPixelBuffer, _ hostTime: TimeInterval) -> Void)? { get set }
    func start()
    func stop()
    /// Full-screen, mirrored, portrait camera preview backed by the same ARSession.
    func makePreviewView() -> UIView
    /// Small square, mirrored live close-up of the tracked lips. Updates only while on screen.
    func makeLipsMirrorView() -> UIView
}

// MARK: Scoring (Scoring/)

protocol LipSyncScoring: AnyObject {
    /// Neutral-face baseline from about 3 s of samples with the mouth closed and relaxed.
    func calibrate(neutral: [FaceSample])
    /// Feed one sample (t = song time, increasing). Returns words whose verdict was decided by this sample.
    func ingest(_ sample: FaceSample) -> [WordResult]
    /// Decide every remaining word (call at the end of the take).
    func finish(at songTime: TimeInterval) -> [WordResult]
    var state: LiveScoreState { get }
    /// Every decided word so far, in order.
    var results: [WordResult] { get }
    /// Score ticks recorded so far (about 10 Hz).
    var ticks: [ScoreTick] { get }
}

protocol LoudnessAnalyzing {
    /// Vocal loudness curve for the song (from vocalURL if present, else audioURL), normalized 0...1, hop about 1/50 s.
    func analyze(_ song: Song) async throws -> LoudnessCurve
}

// MARK: Video (Video/)

protocol TakeRecording: AnyObject {
    /// Prepare to write portrait, mirrored, 1080x1920 H.264 video with no audio.
    func start(outputURL: URL) throws
    /// Thread-safe; call from the AR delegate queue. `songTime` becomes the frame's presentation time.
    func append(_ pixelBuffer: CVPixelBuffer, songTime: TimeInterval)
    /// Finish writing. Returns the file and the song time of its first frame.
    func finish() async throws -> (url: URL, firstSongTime: TimeInterval)
}

protocol TakeExporting {
    /// Compose the shareable 1080x1920 H.264/AAC MP4: camera video, the song audio for the same span,
    /// and the animated overlay (karaoke line, per-word pop-ups, combo, score, final rank card) rendered from `log`.
    func export(rawVideo: URL,
                rawVideoFirstSongTime: TimeInterval,
                song: Song,
                log: TakeLog,
                rank: Int?,
                outputURL: URL,
                progress: @escaping (Double) -> Void) async throws -> URL
}

// MARK: Library and storage (Library/)

protocol SongLibraryProviding: AnyObject {
    func allSongs() -> [Song]
    func song(id: String) -> Song?
}

protocol LeaderboardStoring: AnyObject {
    /// Sorted best first.
    func entries(songId: String) -> [LeaderboardEntry]
    /// Saves the entry and returns its 1-based rank on that song's board.
    @discardableResult func submit(_ entry: LeaderboardEntry) -> Int
    /// Rank the score would get, without saving.
    func prospectiveRank(songId: String, score: Int) -> Int
}

protocol ReferenceStoring: AnyObject {
    func reference(songId: String) -> ReferenceTrack?
    func save(_ track: ReferenceTrack)
    func delete(songId: String)
}

protocol ProfileStoring: AnyObject {
    /// The player's handle, shown with an @ (stand-in for TikTok Login Kit in v1).
    var handle: String? { get set }
}

// MARK: Registry

/// Filled in by App/ServiceWiring.swift at launch.
enum Services {
    static var makeTracker: () -> FaceTracking = { fatalError("Services.makeTracker not wired") }
    static var makeScorer: (_ song: Song, _ loudness: LoudnessCurve, _ reference: ReferenceTrack?) -> LipSyncScoring = { _, _, _ in fatalError("Services.makeScorer not wired") }
    static var loudness: LoudnessAnalyzing!
    static var makeRecorder: () -> TakeRecording = { fatalError("Services.makeRecorder not wired") }
    static var exporter: TakeExporting!
    static var library: SongLibraryProviding!
    static var leaderboard: LeaderboardStoring!
    static var references: ReferenceStoring!
    static var profile: ProfileStoring!
    /// The full take flow (calibration, countdown, live take, results, share). `onClose` dismisses it.
    static var makeTakeFlow: (_ song: Song, _ mode: TakeMode, _ onClose: @escaping () -> Void) -> AnyView = { _, _, _ in AnyView(Text("Take flow not wired")) }
}
