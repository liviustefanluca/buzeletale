import Foundation

/// Control messages between the two phones of a duel, sent over the duel's control connection (TCP, so always in order).
/// Video and the lips close-up travel separately, on a byte stream (see DuelVideo.swift).
enum DuelMessage: Codable {
    /// Clock sync: the inviter's send time.
    case ping(t0: Double)
    /// Clock sync reply: the inviter's send time and the receiver's clock when it answered.
    case pong(t0: Double, t1: Double)
    /// Calibration done, waiting for the start.
    case ready
    /// Start the song at this host time, already converted to the receiver's clock.
    case start(hostTime: Double)
    /// About 20 times a second during the take.
    case state(DuelLiveState)
    /// One word judged on the sender's phone (older builds).
    case judged(judgement: String, points: Int)
    /// One word judged on the sender's phone, in full (its time is on the shared song clock).
    case word(WordResult)
    /// The sender's final result.
    case final(DuelFinal)
    /// Restart the duel on the same song.
    case rematch
    /// The sender is leaving the duel.
    case leave
    /// The sender has not seen the receiver's camera for a while: the inviter reopens the video connection.
    case restartVideo

    func encoded() -> Data? {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try? encoder.encode(self)
    }

    static func decode(_ data: Data) -> DuelMessage? {
        try? PropertyListDecoder().decode(DuelMessage.self, from: data)
    }
}

/// The opponent's live numbers and lip shape.
struct DuelLiveState: Codable, Equatable {
    var score = 0
    var combo = 0
    var sync = 0.0
    var faceVisible = true
    var open = 0.0
    var smile = 0.0
    var pucker = 0.0
    var funnel = 0.0
    var thin = 0.0
    var tongue = 0.0
    var teeth = 0.0
    var labio = 0.0

    init() {}

    init(score: Int, combo: Int, sync: Double, faceVisible: Bool, lips: LipShape) {
        self.score = score
        self.combo = combo
        self.sync = sync
        self.faceVisible = faceVisible
        open = lips.open
        smile = lips.smile
        pucker = lips.pucker
        funnel = lips.funnel
        thin = lips.thin
        tongue = lips.tongue
        teeth = lips.teeth
        labio = lips.labio
    }

    var lips: LipShape {
        LipShape(open: open, smile: smile, pucker: pucker, funnel: funnel, thin: thin,
                 tongue: tongue, teeth: teeth, labio: labio)
    }
}

struct DuelFinal: Codable, Equatable {
    var score: Int
    var accuracy: Double
    var maxCombo: Int
    var perfect: Int
}
