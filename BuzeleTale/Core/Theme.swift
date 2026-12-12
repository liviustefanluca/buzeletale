import SwiftUI

/// Visual language: black stage, neon accents, heavy rounded type.
enum Theme {
    static let background = Color.black
    static let surface = Color(white: 0.09)
    static let surfaceHigh = Color(white: 0.15)
    static let pink = Color(hex: "#FF2D6F")     // brand, CTA, PERFECT
    static let lime = Color(hex: "#C6FF3D")     // BUN, positive
    static let cyan = Color(hex: "#3DE0FF")     // ghost, info
    static let miss = Color(hex: "#FF5A36")     // RATAT
    static let gold = Color(hex: "#FFD23D")     // duel winner
    /// Verdict ladder: PERFECT green, BUN yellow-green, APROAPE yellow-orange, RATAT muted orange-red (missMuted).
    static let perfectGreen = Color(hex: "#3EE07F")
    static let goodYellowGreen = Color(hex: "#C7E84A")
    static let almostYellowOrange = Color(hex: "#FFB43A")
    /// RATAT in the ladder: a muted orange-red that doesn't shout.
    static let missMuted = Color(hex: "#C9634D")
    static let textPrimary = Color.white
    static let textSecondary = Color(white: 0.65)

    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .black, design: .rounded) }
    static func body(_ size: CGFloat = 17, weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: .rounded) }

    static func color(for judgement: Judgement) -> Color {
        switch judgement {
        case .perfect: return perfectGreen
        case .good: return goodYellowGreen
        case .almost: return almostYellowOrange
        case .miss: return missMuted
        }
    }
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }
}

extension UIColor {
    convenience init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255,
                  green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255,
                  alpha: 1)
    }
}
