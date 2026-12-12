import SwiftUI

/// Plugs each module's concrete type into `Services`. Concrete type names are fixed by the build plan.
enum ServiceWiring {
    static func wire() {
        Services.makeTracker = { ARFaceTracker() }
        Services.makeScorer = { song, loudness, reference in
            LipSyncScorer(song: song, loudness: loudness, reference: reference)
        }
        Services.loudness = VocalLoudnessAnalyzer()
        Services.makeRecorder = { FrameRecorder() }
        Services.exporter = OverlayExporter()
        Services.library = SongLibrary()
        Services.leaderboard = LocalLeaderboard()
        Services.references = LocalReferenceStore()
        Services.profile = LocalProfile()
        Services.makeTakeFlow = { song, mode, onClose in
            AnyView(TakeFlowView(song: song, mode: mode, onClose: onClose))
        }
    }
}
