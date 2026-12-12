import AudioToolbox
import SwiftUI

/// The App Group shared with BT Studio on the same phone. This app publishes the player's @handle
/// (BT Studio shows that player as the artist's #1 fan); BT Studio drops thank-you videos into
/// `Thanks/inbox.json` + video files, which this app reads when it comes forward.
/// Same layout as `FanBridge` in BT Studio: keep the two in step.
enum FanBridge {
    static let groupId = "group.com.liviuluca.buzeletale"
    private static let handleKey = "fan.handle"

    struct Message: Codable, Identifiable, Equatable, Hashable {
        let id: String
        let artistId: String
        let artistName: String
        let fanHandle: String
        let sentAt: Date
        /// File name inside the Thanks folder.
        let file: String
    }

    private static var thanksDir: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId)?
            .appendingPathComponent("Thanks", isDirectory: true)
    }

    static func publish(handle: String?) {
        let d = UserDefaults(suiteName: groupId)
        if let handle, !handle.isEmpty { d?.set(handle, forKey: handleKey) } else { d?.removeObject(forKey: handleKey) }
    }

    static func loadInbox() -> [Message] {
        guard let url = thanksDir?.appendingPathComponent("inbox.json"),
              let data = try? Data(contentsOf: url) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return ((try? dec.decode([Message].self, from: data)) ?? []).sorted { $0.sentAt > $1.sentAt }
    }

    static func videoURL(_ m: Message) -> URL? {
        guard let url = thanksDir?.appendingPathComponent(m.file),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    static func delete(_ m: Message) {
        guard let dir = thanksDir else { return }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(m.file))
        let rest = loadInbox().filter { $0.id != m.id }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        try? enc.encode(rest).write(to: dir.appendingPathComponent("inbox.json"), options: .atomic)
    }
}

/// Thank-you videos from artists: what is in the inbox, what the player has opened, and the
/// notification banner for anything that arrived since the app was last in front.
@MainActor
@Observable
final class ThanksInbox {
    private(set) var messages: [FanBridge.Message] = []
    var banner: FanBridge.Message?
    var playing: FanBridge.Message?
    var showList = false

    private var seen: Set<String>
    private var announced: Set<String>
    private var bannerTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard

    init() {
        seen = Set(defaults.stringArray(forKey: "thanks.seen") ?? [])
        announced = Set(defaults.stringArray(forKey: "thanks.announced") ?? [])
    }

    var unseenCount: Int { messages.filter { !seen.contains($0.id) }.count }
    func isSeen(_ m: FanBridge.Message) -> Bool { seen.contains(m.id) }

    /// Re-reads the inbox; a new video drops the banner in after a beat, with a chime and a haptic.
    func refresh() {
        messages = FanBridge.loadInbox()
        guard let fresh = messages.first(where: { !announced.contains($0.id) }) else { return }
        announced.formUnion(messages.map(\.id))
        defaults.set(Array(announced), forKey: "thanks.announced")
        bannerTask?.cancel()
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.9))
            guard let self, !Task.isCancelled else { return }
            AudioServicesPlaySystemSound(1007)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(.spring(response: 0.5, dampingFraction: 0.72)) { self.banner = fresh }
            try? await Task.sleep(for: .seconds(7))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) { self.banner = nil }
        }
    }

    func dismissBanner() {
        bannerTask?.cancel()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { banner = nil }
    }

    func markSeen(_ m: FanBridge.Message) {
        seen.insert(m.id)
        defaults.set(Array(seen), forKey: "thanks.seen")
    }

    /// From the banner: straight into the video.
    func open(_ m: FanBridge.Message) {
        dismissBanner()
        markSeen(m)
        playing = m
    }

    func delete(_ m: FanBridge.Message) {
        FanBridge.delete(m)
        messages.removeAll { $0.id == m.id }
    }
}
