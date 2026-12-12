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
    /// Called on a background queue with each rendered lips close-up (only while the close-up view is on screen).
    var onLipsImage: ((CGImage) -> Void)? { get set }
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

/// What the recorder needs to burn the overlay into the frames while the take runs.
struct LiveOverlaySpec {
    var song: Song
    var handle: String
    /// Song time when the end card starts. The video runs until `endCardSongTime` + the end card length,
    /// holding the last camera frame if the recording stops sooner.
    var endCardSongTime: TimeInterval
    /// Frames from this song time on wait for `overlayFinish` (the last verdicts and the final score).
    var holdFrom: TimeInterval
    /// Battle: the opponent fills the top half of each frame, with their handle and live score.
    var duel: DuelOverlaySpec? = nil
}

struct DuelOverlaySpec {
    var rivalHandle: String
    /// Newest decoded frame of the opponent's camera.
    var rivalFrames: RivalFrames
}

/// A finished recording.
struct RecordedTake {
    var url: URL
    /// Song time of the first frame.
    var firstSongTime: TimeInterval
    /// True when the overlay and end card are already in the frames (only the song audio is missing).
    var overlayBurnedIn: Bool
}

protocol TakeRecording: AnyObject {
    /// Prepare to write portrait, mirrored, 1080x1920 H.264 video with no audio.
    /// With `overlay`, the overlay is drawn into every frame as it is recorded (if the device allows it).
    func start(outputURL: URL, overlay: LiveOverlaySpec?) throws
    /// Thread-safe; call from the AR delegate queue. `songTime` becomes the frame's presentation time.
    func append(_ pixelBuffer: CVPixelBuffer, songTime: TimeInterval)
    /// Thread-safe. New verdicts (in order) and, when they changed, all score ticks so far.
    func overlayUpdate(results: [WordResult], ticks: [ScoreTick]?)
    /// Thread-safe. The final score for the end card; releases the frames held from `holdFrom`.
    func overlayFinish(log: TakeLog, rank: Int?)
    /// Thread-safe. Battle: the opponent's new verdicts (in order) and, when they changed, their score ticks.
    func overlayRivalUpdate(results: [WordResult], ticks: [ScoreTick]?)
    /// Thread-safe. Battle: releases the frames held from `holdFrom` (the end card waits for the opponent).
    func overlayRelease()
    /// Thread-safe. Battle end card: winner and both final scores.
    func overlayFinishDuel(log: TakeLog, rivalScore: Int)
    /// Finish writing.
    func finish() async throws -> RecordedTake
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

    /// Copy a video that already has the overlay burned in (no re-encode) and add the song audio
    /// for the same span.
    func addAudio(toComposedVideo video: URL,
                  firstSongTime: TimeInterval,
                  song: Song,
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
