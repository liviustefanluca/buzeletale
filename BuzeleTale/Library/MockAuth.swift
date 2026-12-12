import Foundation
import Observation

/// Demo-only account session. Sign-in is social only (TikTok, Google, Meta) and always succeeds
/// after a short, believable delay. The @handle lives in `Services.profile` like before; this only
/// remembers that someone signed in and with which provider.
///
/// Flow: `signIn(with:)` fakes the provider round trip and returns the handle we already know, or
/// nil the first time, when the UI asks the player to pick one and calls `claim(handle:)`.
/// `complete(provider:)` flips the session once the welcome animation is done.
@MainActor
@Observable
final class AuthSession {
    enum Provider: String, CaseIterable, Identifiable {
        case tiktok, google, meta
        var id: String { rawValue }

        var title: String {
            switch self {
            case .tiktok: "TikTok"
            case .google: "Google"
            case .meta: "Meta"
            }
        }
    }

    /// What the provider "sent back": shown on the pick-a-handle step.
    struct Account: Equatable {
        let provider: Provider
        let displayName: String
        let suggestions: [String]
    }

    private(set) var isSignedIn: Bool
    private(set) var provider: Provider?

    @ObservationIgnored private let defaults: UserDefaults
    private static let signedInKey = "buzeletale.auth.signedIn"
    private static let providerKey = "buzeletale.auth.provider"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        Self.applyAutoLogin(defaults)
        isSignedIn = defaults.bool(forKey: Self.signedInKey)
        provider = defaults.string(forKey: Self.providerKey).flatMap(Provider.init(rawValue:))
    }

    /// Fakes the provider round trip. Returns the saved handle, or nil if the player still needs one.
    func signIn(with provider: Provider) async -> (account: Account, handle: String?) {
        await fakeNetwork(seconds: 1.1)
        let account = Account(provider: provider, displayName: "Ana Pop", suggestions: Self.suggestions())
        return (account, Services.profile.handle)
    }

    /// First sign-in only: saves the chosen handle. A short pause sells the "is it free?" check.
    func claim(handle: String) async -> String {
        await fakeNetwork(seconds: 0.7)
        Services.profile.handle = handle
        return Services.profile.handle ?? Self.fallbackHandle
    }

    /// Call once the welcome animation is done.
    func complete(provider: Provider) {
        self.provider = provider
        defaults.set(provider.rawValue, forKey: Self.providerKey)
        defaults.set(true, forKey: Self.signedInKey)
        isSignedIn = true
    }

    /// Replays the whole flow on stage. Keeps the handle and the leaderboard.
    func signOut() {
        isSignedIn = false
        provider = nil
        defaults.set(false, forKey: Self.signedInKey)
        defaults.removeObject(forKey: Self.providerKey)
    }

    // MARK: Private

    /// Stage setup for a second phone: launching with `-autoLoginHandle iulian [-autoLoginProvider tiktok]`
    /// (for example `devicectl device process launch ... -- -autoLoginHandle iulian`) signs in with that
    /// handle and saves it, so later plain launches stay signed in.
    private static func applyAutoLogin(_ defaults: UserDefaults) {
        guard let handle = defaults.string(forKey: "autoLoginHandle"), !handle.isEmpty else { return }
        let provider = defaults.string(forKey: "autoLoginProvider").flatMap(Provider.init(rawValue:)) ?? .tiktok
        Services.profile.handle = handle
        defaults.set(provider.rawValue, forKey: providerKey)
        defaults.set(true, forKey: signedInKey)
    }

    private func fakeNetwork(seconds: Double = 0.9) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    private static let fallbackHandle = "buzatul"

    /// Free-looking handles for the pick step, first one pre-filled.
    private static func suggestions() -> [String] {
        let pool = ["ana.pupic", "anapop.live", "buze.ana", "mwah.ana", "ana.sincron", "pupic_pro"]
        return Array(pool.prefix(3))
    }
}
