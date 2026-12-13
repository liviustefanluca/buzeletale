import Foundation
import Network

/// A phone seen nearby: `id` is unique per app launch, `handle` is the player's @handle.
struct DuelPeer: Hashable {
    let id: String
    let handle: String
    let endpoint: NWEndpoint
}

/// Network plumbing for duels, on Network.framework: Bonjour finds nearby phones running BuzeleTale,
/// and the duel runs over two direct TCP connections (control and video), over peer-to-peer Wi-Fi when
/// there is no shared network. No internet needed. Every callback is delivered on the main thread.
///
/// Flow: the inviter opens the control connection and sends `hello` with the song; the invitee's
/// listener shows the challenge and answers `accept` or `decline`. After `accept` the inviter opens the
/// video connection and sends `hello` with the same token.
final class DuelLink: @unchecked Sendable {
    static let serviceType = "_buzele-duel._tcp"
    static let inviteTimeout: TimeInterval = 30

    struct Invite: Codable {
        var songId: String
    }

    // Callbacks (main thread).
    var onNearbyChanged: (([DuelPeer]) -> Void)?
    var onInvite: ((DuelPeer, Invite, @escaping (Bool) -> Void) -> Void)?
    /// Kept for the session's "connecting" state; TCP connects as soon as the invite is accepted.
    var onConnecting: (() -> Void)?
    var onConnected: ((DuelPeer) -> Void)?
    var onDisconnected: ((DuelPeer?) -> Void)?
    var onMessage: ((DuelMessage) -> Void)?
    /// The video connection is up: frames go out and come in through this wire.
    var onVideo: ((DuelWire) -> Void)?

    private let queue = DispatchQueue(label: "ro.buzeletale.duel.link")
    private let videoQueue = DispatchQueue(label: "ro.buzeletale.duel.video", qos: .userInitiated)
    private let myId = UUID().uuidString
    private var handle: String

    private var listener: NWListener?
    private var browser: NWBrowser?
    private var wantDiscovery = false
    private var nearby: [DuelPeer] = []

    // The current duel (queue only).
    private var control: DuelWire?
    private var video: DuelWire?
    private var rival: DuelPeer?
    private var token: String?
    private var isConnected = false
    /// This phone sent the challenge, so it opens (and reopens) the video connection.
    private var isInviter = false
    /// Bumped for every video connection attempt: callbacks and timers of older attempts do nothing.
    private var videoAttempt = 0
    private var videoReady = false
    /// A video connection not ready by then is dropped and tried again.
    static let videoConnectTimeout: TimeInterval = 4
    static let videoRetryDelay: TimeInterval = 0.5
    private var pending: [ObjectIdentifier: DuelWire] = [:]

    init(handle: String) {
        self.handle = Self.cleanHandle(handle)
    }

    static func cleanHandle(_ handle: String) -> String {
        let h = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        return h.isEmpty ? "jucător" : String(h.prefix(40))
    }

    static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 8
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 2
        tcp.keepaliveInterval = 1
        tcp.keepaliveCount = 4
        let params = NWParameters(tls: nil, tcp: tcp)
        params.includePeerToPeer = true
        return params
    }

    // MARK: Discovery

    /// Advertises this phone and looks for others. Restarts the advertisement if the handle changed.
    func startDiscovery(handle: String) {
        let clean = Self.cleanHandle(handle)
        queue.async { [self] in
            wantDiscovery = true
            if clean != self.handle {
                self.handle = clean
                listener?.cancel()
                listener = nil
            }
            startListener()
            if !isConnected { startBrowser() }
        }
    }

    func stopDiscovery() {
        queue.async { [self] in
            wantDiscovery = false
            listener?.cancel()
            listener = nil
            stopBrowser()
        }
    }

    private func startListener() {
        guard listener == nil else { return }
        do {
            let l = try NWListener(using: Self.parameters())
            let txt = NWTXTRecord(["id": myId, "handle": handle])
            l.service = NWListener.Service(name: myId, type: Self.serviceType, domain: nil, txtRecord: txt)
            l.stateUpdateHandler = { [weak self] state in
                switch state {
                case .failed(let error):
                    NSLog("%@", "[Duel] listener failed: \(error)")
                    self?.queue.async {
                        self?.listener?.cancel()
                        self?.listener = nil
                        self?.queue.asyncAfter(deadline: .now() + 1) { if self?.wantDiscovery == true { self?.startListener() } }
                    }
                case .ready:
                    NSLog("%@", "[Duel] listening as @\(self?.handle ?? "")")
                default: break
                }
            }
            l.newConnectionHandler = { [weak self] connection in self?.incoming(connection) }
            l.start(queue: queue)
            listener = l
        } catch {
            NSLog("%@", "[Duel] listener error: \(error)")
        }
    }

    private func startBrowser() {
        guard browser == nil else { return }
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: Self.serviceType, domain: nil), using: Self.parameters())
        b.browseResultsChangedHandler = { [weak self] results, _ in self?.updateNearby(results) }
        b.stateUpdateHandler = { state in
            if case .failed(let error) = state { NSLog("%@", "[Duel] browser failed: \(error)") }
        }
        b.start(queue: queue)
        browser = b
    }

    private func stopBrowser() {
        browser?.cancel()
        browser = nil
        nearby = []
        publishNearby()
    }

    private func updateNearby(_ results: Set<NWBrowser.Result>) {
        var byId: [String: DuelPeer] = [:]
        for r in results {
            guard case .bonjour(let txt) = r.metadata, let id = txt["id"], id != myId else { continue }
            let handle = txt["handle"] ?? "jucător"
            byId[id] = DuelPeer(id: id, handle: handle, endpoint: r.endpoint)
        }
        nearby = byId.values.sorted { $0.handle < $1.handle }
        publishNearby()
    }

    private func publishNearby() {
        let list = nearby
        DispatchQueue.main.async { [weak self] in self?.onNearbyChanged?(list) }
    }

    // MARK: Inviting

    func invite(_ peer: DuelPeer, songId: String) {
        queue.async { [self] in
            closeDuel()
            let t = UUID().uuidString
            token = t
            rival = peer
            isInviter = true
            NSLog("%@", "[Duel] inviting @\(peer.handle) to \(songId)")
            let wire = DuelWire(NWConnection(to: peer.endpoint, using: Self.parameters()), queue: queue, name: "control")
            control = wire
            wire.onReady = { [weak self, weak wire] in
                NSLog("%@", "[Duel] control connected to @\(peer.handle)")
                guard let self, let wire else { return }
                let hello = Hello(kind: .control, token: t, id: self.myId, handle: self.handle, songId: songId)
                wire.send(WireType.hello.rawValue, hello.encoded())
            }
            wire.onFrame = { [weak self, weak wire] type, body in
                guard let self, let wire, wire === self.control else { return }
                self.controlFrame(type, body)
            }
            wire.onClosed = { [weak self, weak wire] error in
                guard let self, let wire, wire === self.control else { return }
                NSLog("%@", "[Duel] control closed: \(String(describing: error))")
                self.lost()
            }
            wire.start()
        }
    }

    /// Inviter side: the invitee answered. Accepting opens the video connection.
    private func accepted() {
        guard let rival else { return }
        isConnected = true
        stopBrowser()
        NSLog("%@", "[Duel] @\(rival.handle) accepted")
        DispatchQueue.main.async { [weak self] in self?.onConnected?(rival) }
        openVideo()
    }

    /// Inviter side (queue only): opens the video connection, replacing any earlier one. A connection that fails,
    /// drops or is not ready within `videoConnectTimeout` is tried again for as long as the duel lasts, so the
    /// opponent's camera always comes back.
    private func openVideo() {
        guard isInviter, isConnected, let rival, let token else { return }
        videoAttempt += 1
        let attempt = videoAttempt
        videoReady = false
        let old = video
        video = nil
        old?.cancel()
        if attempt > 1 { NSLog("%@", "[Duel] video connect, attempt \(attempt)") }

        let wire = DuelWire(NWConnection(to: rival.endpoint, using: Self.parameters()), queue: videoQueue, name: "video")
        video = wire
        wire.onReady = { [weak self, weak wire] in
            guard let self, let wire else { return }
            let hello = Hello(kind: .video, token: token, id: self.myId, handle: self.handle, songId: nil)
            wire.send(WireType.hello.rawValue, hello.encoded())
            self.queue.async {
                guard attempt == self.videoAttempt, self.isConnected else { return }
                self.videoReady = true
                NSLog("%@", "[Duel] video connected")
                DispatchQueue.main.async { [weak self] in self?.onVideo?(wire) }
            }
        }
        wire.onClosed = { [weak self] error in
            self?.queue.async {
                guard let self, attempt == self.videoAttempt, self.isConnected else { return }
                NSLog("%@", "[Duel] video closed: \(String(describing: error)), reconnecting")
                self.video = nil
                self.queue.asyncAfter(deadline: .now() + Self.videoRetryDelay) {
                    guard attempt == self.videoAttempt, self.isConnected, self.video == nil else { return }
                    self.openVideo()
                }
            }
        }
        wire.start()
        queue.asyncAfter(deadline: .now() + Self.videoConnectTimeout) { [weak self] in
            guard let self, attempt == self.videoAttempt, self.isConnected, !self.videoReady else { return }
            NSLog("%@", "[Duel] video not ready after \(Self.videoConnectTimeout) s, retrying")
            self.openVideo()
        }
    }

    /// Opens a fresh video connection (inviter only; the invitee asks with `DuelMessage.restartVideo`).
    func restartVideo() {
        queue.async { [self] in
            guard isInviter, isConnected else { return }
            NSLog("%@", "[Duel] video restart requested")
            openVideo()
        }
    }

    // MARK: Being invited

    private func incoming(_ connection: NWConnection) {
        let wire = DuelWire(connection, queue: queue, name: "incoming")
        let key = ObjectIdentifier(wire)
        pending[key] = wire
        wire.onFrame = { [weak self, weak wire] type, body in
            guard let self, let wire else { return }
            self.pending[key] = nil
            guard type == WireType.hello.rawValue, let hello = Hello.decode(body) else {
                wire.cancel()
                return
            }
            switch hello.kind {
            case .control: self.incomingChallenge(wire, hello)
            case .video: self.incomingVideo(wire, hello)
            }
        }
        wire.onClosed = { [weak self] _ in self?.queue.async { self?.pending[key] = nil } }
        wire.start()
    }

    private func incomingChallenge(_ wire: DuelWire, _ hello: Hello) {
        guard control == nil, let songId = hello.songId else {
            wire.send(WireType.decline.rawValue, Data()) { _ in wire.cancel() }
            return
        }
        // The connection came in, so the endpoint to reach them back is not needed: video comes to us.
        let peer = DuelPeer(id: hello.id, handle: hello.handle, endpoint: wire.connection.endpoint)
        control = wire
        rival = peer
        token = hello.token
        isInviter = false
        NSLog("%@", "[Duel] challenge from @\(peer.handle): \(songId)")
        wire.onFrame = { [weak self, weak wire] type, body in
            guard let self, let wire, wire === self.control else { return }
            self.controlFrame(type, body)
        }
        wire.onClosed = { [weak self, weak wire] error in
            guard let self, let wire, wire === self.control else { return }
            NSLog("%@", "[Duel] control closed: \(String(describing: error))")
            self.lost()
        }
        let answer: (Bool) -> Void = { [weak self, weak wire] accept in
            guard let self else { return }
            self.queue.async {
                guard let wire, wire === self.control else { return }
                if accept {
                    wire.send(WireType.accept.rawValue, Data())
                    self.isConnected = true
                    self.stopBrowser()
                    NSLog("%@", "[Duel] accepted @\(peer.handle)")
                    DispatchQueue.main.async { [weak self] in self?.onConnected?(peer) }
                } else {
                    wire.send(WireType.decline.rawValue, Data()) { _ in wire.cancel() }
                    self.control = nil
                    self.rival = nil
                    self.token = nil
                }
            }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, let onInvite = self.onInvite else { answer(false); return }
            onInvite(peer, Invite(songId: songId), answer)
        }
    }

    private func incomingVideo(_ wire: DuelWire, _ hello: Hello) {
        guard isConnected, hello.token == token else {
            wire.cancel()
            return
        }
        // Frames go to the reader once the session attaches one.
        wire.onFrame = nil
        // A reconnect replaces the old video connection.
        let old = video
        video = wire
        if let old, old !== wire { old.cancel() }
        NSLog("%@", "[Duel] video connected")
        DispatchQueue.main.async { [weak self] in self?.onVideo?(wire) }
    }

    // MARK: During the duel

    private func controlFrame(_ type: UInt8, _ body: Data) {
        switch WireType(rawValue: type) {
        case .accept:
            accepted()
        case .decline:
            NSLog("%@", "[Duel] declined")
            lost()
        case .message:
            guard let message = DuelMessage.decode(body) else { return }
            DispatchQueue.main.async { [weak self] in self?.onMessage?(message) }
        default:
            break
        }
    }

    /// Sends a control message. TCP is always reliable; the flag is kept for callers.
    func send(_ message: DuelMessage, reliable: Bool = true) {
        guard let data = message.encoded() else { return }
        queue.async { [self] in
            guard isConnected, let control else { return }
            control.send(WireType.message.rawValue, data)
        }
    }

    /// Ends the duel connections and resumes discovery if the app wants it.
    func disconnect() {
        queue.async { [self] in
            closeDuel()
            if wantDiscovery { startBrowser() }
        }
    }

    private func closeDuel() {
        let c = control, v = video
        control = nil
        video = nil
        rival = nil
        token = nil
        isConnected = false
        videoAttempt += 1
        videoReady = false
        c?.cancel()
        v?.cancel()
    }

    /// The control connection dropped or the invite was declined.
    private func lost() {
        let peer = rival
        closeDuel()
        if wantDiscovery { startBrowser() }
        DispatchQueue.main.async { [weak self] in self?.onDisconnected?(peer) }
    }
}

// MARK: - Wire format

/// Frame types on both connections. Video frames use `DuelFrameKind` (1...3).
enum WireType: UInt8 {
    case hello = 0x10
    case accept = 0x11
    case decline = 0x12
    case message = 0x13
}

/// First frame on every connection: who is calling and which connection this is.
struct Hello: Codable {
    enum Kind: String, Codable { case control, video }
    var kind: Kind
    var token: String
    var id: String
    var handle: String
    var songId: String?

    func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
    static func decode(_ data: Data) -> Hello? { try? JSONDecoder().decode(Hello.self, from: data) }
}

/// One TCP connection carrying frames: 1 byte type, 4 bytes big-endian length, then the body.
final class DuelWire: @unchecked Sendable {
    let connection: NWConnection
    private let queue: DispatchQueue
    private let name: String
    private let lock = NSLock()
    private var closed = false

    /// Set before `start()`; called on the wire's queue. Change `onFrame` later with `setOnFrame`.
    var onReady: (() -> Void)?
    var onFrame: ((UInt8, Data) -> Void)?

    /// Replaces the frame handler from any thread (it is read on the wire's queue).
    func setOnFrame(_ handler: ((UInt8, Data) -> Void)?) {
        queue.async { self.onFrame = handler }
    }
    var onClosed: ((NWError?) -> Void)?

    init(_ connection: NWConnection, queue: DispatchQueue, name: String) {
        self.connection = connection
        self.queue = queue
        self.name = name
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready: self.onReady?()
            case .waiting(let error): NSLog("%@", "[Duel] \(self.name) waiting: \(error)")
            case .failed(let error): self.close(error)
            case .cancelled: self.close(nil)
            default: break
            }
        }
        connection.start(queue: queue)
        receiveHeader()
    }

    /// Queues a frame. `completion` runs once the network stack took the bytes (false if it failed).
    func send(_ type: UInt8, _ body: Data, completion: ((Bool) -> Void)? = nil) {
        var frame = Data(capacity: body.count + 5)
        frame.append(type)
        var length = UInt32(body.count).bigEndian
        frame.append(Data(bytes: &length, count: 4))
        frame.append(body)
        connection.send(content: frame, completion: .contentProcessed { error in completion?(error == nil) })
    }

    func cancel() {
        connection.cancel()
    }

    private func receiveHeader() {
        connection.receive(minimumIncompleteLength: 5, maximumLength: 5) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let error { self.close(error); return }
            guard let data, data.count == 5 else {
                if isComplete { self.close(nil) } else { self.receiveHeader() }
                return
            }
            let bytes = [UInt8](data)
            let length = bytes[1...4].reduce(0) { ($0 << 8) | Int($1) }
            if length == 0 {
                self.onFrame?(bytes[0], Data())
                self.receiveHeader()
            } else if length < 8_000_000 {
                self.receiveBody(bytes[0], length)
            } else {
                self.close(nil)
            }
        }
    }

    private func receiveBody(_ type: UInt8, _ length: Int) {
        connection.receive(minimumIncompleteLength: length, maximumLength: length) { [weak self] data, _, _, error in
            guard let self else { return }
            if let error { self.close(error); return }
            guard let data, data.count == length else { self.close(nil); return }
            self.onFrame?(type, data)
            self.receiveHeader()
        }
    }

    private func close(_ error: NWError?) {
        lock.lock()
        let first = !closed
        closed = true
        lock.unlock()
        guard first else { return }
        connection.cancel()
        onClosed?(error)
    }
}
