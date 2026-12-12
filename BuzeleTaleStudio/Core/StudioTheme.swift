import SwiftUI

/// Same visual language as the player app (Paper tokens): black stage, neon accents, heavy rounded type.
enum ST {
    static let stage = Color.black
    static let surface = Color(hex: "#111113")
    static let surfaceHigh = Color(hex: "#1C1C20")
    static let line = Color(hex: "#2A2A30")
    static let lineHigh = Color(hex: "#3A3A42")
    static let text = Color.white
    static let muted = Color(hex: "#A6A6AE")
    static let dim = Color(hex: "#8A8A92")
    static let pink = Color(hex: "#FF2D6F")
    static let pinkDeep = Color(hex: "#9E0038")
    static let lime = Color(hex: "#C6FF3D")
    static let cyan = Color(hex: "#3DE0FF")
    static let gold = Color(hex: "#FFD23D")
    static let miss = Color(hex: "#FF5A36")
    static let bronze = Color(hex: "#E8945A")

    static let gutter: CGFloat = 20

    static func font(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// Average score colour, out of 10.000.
    static func scoreColor(_ score: Int) -> Color {
        score >= 6_000 ? lime : (score >= 4_000 ? gold : miss)
    }

    /// Per-line sync colour.
    static func syncColor(_ pct: Int) -> Color {
        pct >= 75 ? lime : (pct >= 50 ? gold : miss)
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

private let roNumber: NumberFormatter = {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.groupingSeparator = "."
    f.usesGroupingSeparator = true
    f.maximumFractionDigits = 0
    return f
}()

extension Int {
    /// Romanian grouping: 48213 → "48.213".
    var ro: String { roNumber.string(from: NSNumber(value: self)) ?? "\(self)" }

    /// "▲ 22%" / "▼ 3%"
    var trend: String { self >= 0 ? "▲ \(self)%" : "▼ \(-self)%" }
}
