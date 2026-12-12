import SwiftUI
import UIKit

/// A network the artist links from their page.
enum SocialPlatform: String, Codable, CaseIterable, Identifiable {
    case instagram, tiktok, youtube, spotify, appleMusic, facebook, x, soundcloud, website, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .instagram: "Instagram"
        case .tiktok: "TikTok"
        case .youtube: "YouTube"
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        case .facebook: "Facebook"
        case .x: "X"
        case .soundcloud: "SoundCloud"
        case .website: "Site oficial"
        case .other: "Alt link"
        }
    }

    var icon: String {
        switch self {
        case .instagram: "camera"
        case .tiktok: "music.note"
        case .youtube: "play.rectangle.fill"
        case .spotify: "dot.radiowaves.right"
        case .appleMusic: "music.quarternote.3"
        case .facebook: "person.2.fill"
        case .x: "at"
        case .soundcloud: "cloud.fill"
        case .website: "globe"
        case .other: "link"
        }
    }

    var placeholder: String {
        switch self {
        case .instagram, .tiktok, .x: "@nume"
        case .youtube: "@canal sau link"
        case .spotify, .appleMusic, .soundcloud: "link spre profil"
        case .facebook: "pagina ta"
        case .website: "site.ro"
        case .other: "https://…"
        }
    }
}

struct SocialLink: Codable, Identifiable, Equatable {
    var id = UUID()
    var platform: SocialPlatform
    var value: String
}

/// What fans see on the artist's page in BuzeleTale. Edited in Cont → Profil public; kept on the device.
struct ArtistProfile: Codable, Equatable {
    var displayName = "The Motans"
    var bio = "Proiectul lui Denis Roabeș. Pop alternativ din Chișinău."
    var city = "Chișinău"
    var links: [SocialLink] = [
        SocialLink(platform: .instagram, value: "@themotans"),
        SocialLink(platform: .spotify, value: "The Motans"),
    ]
    var pinnedSongId: String? = "poem"

    static let bioLimit = 160
    static let maxLinks = 12

    /// Links with something filled in, in the order the artist set.
    var visibleLinks: [SocialLink] {
        links.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private static let key = "studio.profile.v2"
    private static var photoURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("profile-photo.jpg")
    }

    static func load() -> ArtistProfile {
        guard let data = UserDefaults.standard.data(forKey: key),
              let p = try? JSONDecoder().decode(ArtistProfile.self, from: data) else { return ArtistProfile() }
        return p
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    static func loadPhoto() -> UIImage? {
        (try? Data(contentsOf: photoURL)).flatMap(UIImage.init(data:))
    }

    static func savePhoto(_ image: UIImage?) {
        let url = photoURL
        guard let image, let data = image.jpegData(compressionQuality: 0.85) else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url)
    }
}

extension UIImage {
    /// Square crop, longest side `side` px: profile photos and covers stay small in memory.
    func squared(_ side: CGFloat = 800) -> UIImage {
        let s = min(size.width, size.height)
        let crop = CGRect(x: (size.width - s) / 2, y: (size.height - s) / 2, width: s, height: s)
        let target = CGSize(width: min(side, s), height: min(side, s))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(x: -crop.minX * target.width / s, y: -crop.minY * target.height / s,
                            width: size.width * target.width / s, height: size.height * target.height / s))
        }
    }
}
