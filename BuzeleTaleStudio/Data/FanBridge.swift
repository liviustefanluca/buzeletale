import Foundation

/// The App Group BT Studio shares with the BuzeleTale player app on the same phone.
/// The player app publishes its @handle here (so the artist sees that player as their top fan),
/// and BT Studio drops thank-you videos into an inbox the player app reads when it comes forward.
/// Same layout as `FanBridge` in the player app: keep the two in step.
enum FanBridge {
    static let groupId = "group.com.liviuluca.buzeletale"
    private static let handleKey = "fan.handle"

    struct Message: Codable, Identifiable, Equatable {
        let id: String
        let artistId: String
        let artistName: String
        let fanHandle: String
        let sentAt: Date
        /// File name inside the Thanks folder.
        let file: String
    }

    private static var defaults: UserDefaults? { UserDefaults(suiteName: groupId) }
    private static var thanksDir: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId)?
            .appendingPathComponent("Thanks", isDirectory: true)
    }

    /// The player app's @handle (without @), or nil when the player app never signed in on this phone.
    static var fanHandle: String? {
        guard let h = defaults?.string(forKey: handleKey), !h.isEmpty else { return nil }
        return h
    }

    /// Copies the recorded video into the shared inbox. Throws only if the App Group is missing.
    @discardableResult
    static func deliver(videoAt source: URL, to handle: String,
                        artistId: String = "motans", artistName: String = "The Motans") throws -> Message {
        guard let dir = thanksDir else { throw CocoaError(.fileNoSuchFile) }
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let id = UUID().uuidString
        let file = "\(id).\(source.pathExtension.isEmpty ? "mov" : source.pathExtension)"
        try fm.copyItem(at: source, to: dir.appendingPathComponent(file))
        let message = Message(id: id, artistId: artistId, artistName: artistName,
                              fanHandle: handle, sentAt: .now, file: file)
        var inbox = load(dir)
        inbox.insert(message, at: 0)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        try enc.encode(inbox).write(to: dir.appendingPathComponent("inbox.json"), options: .atomic)
        return message
    }

    private static func load(_ dir: URL) -> [Message] {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("inbox.json")) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([Message].self, from: data)) ?? []
    }
}
