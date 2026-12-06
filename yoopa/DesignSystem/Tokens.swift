import SwiftUI

extension Color {
    /// Creates an sRGB color from a `#RRGGBB` string. Malformed strings produce a clear color.
    init(hex: String, opacity: Double = 1) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let value = UInt32(digits, radix: 16) ?? 0
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: digits.count == 6 ? opacity : 0
        )
    }
}

// Declared on ShapeStyle so the tokens work as `.ypText` in foregroundStyle/fill/background and as `Color.ypText`.
extension ShapeStyle where Self == Color {
    // Surfaces
    static var ypBackground: Color { Color(hex: "#0B0B0E") }
    static var ypMapBase: Color { Color(hex: "#101015") }
    static var ypSurface: Color { Color(hex: "#16161C") }
    static var ypSurface2: Color { Color(hex: "#1D1D24") }
    static var ypSurface3: Color { Color(hex: "#24242C") }
    static var ypAvatar: Color { Color(hex: "#2B2B33") }
    static var ypSidebar: Color { Color(hex: "#16161C", opacity: 0.97) }
    /// Rows inside the permissions sidebar sit on a slightly lighter card.
    static var ypSidebarCard: Color { Color(hex: "#1C1C23") }
    /// Dark base behind GlassGlow blobs.
    static var ypGlassBase: Color { Color(hex: "#17171C") }
    static var ypTabBar: Color { Color(hex: "#101015", opacity: 0.96) }

    // Text
    static var ypText: Color { Color(hex: "#F4F2EF") }
    static var ypSecondaryText: Color { Color(hex: "#A3A1AC") }
    static var ypOnGlass: Color { Color(hex: "#E4E2EA") }

    // Brand
    static var ypOrange: Color { Color(hex: "#FF7A1A") }
    static var ypOrangeText: Color { Color(hex: "#FF9A4D") }
    static var ypTeal: Color { Color(hex: "#14C8B4") }
    static var ypTealText: Color { Color(hex: "#4FE3D0") }
    static var ypPink: Color { Color(hex: "#FF4FA3") }
    static var ypPinkText: Color { Color(hex: "#FF79BA") }

    // Controls
    static var ypToggleOff: Color { Color(hex: "#3A3A44") }
    static var ypToggleOn: Color { .ypTeal }
}

enum YoopaRadius {
    static let card: CGFloat = 20
    static let statTile: CGFloat = 18
    static let iconTileLarge: CGFloat = 16
    static let iconTile: CGFloat = 14
    static let sheet: CGFloat = 28
    static let glowCard: CGFloat = 26
}

enum YoopaLayout {
    /// The HTML frames are 390×844 with content starting 52pt from the top of the screen,
    /// which is 5pt below a 47pt status bar.
    static let topPadding: CGFloat = 5
    static let horizontalPadding: CGFloat = 20
    static let tabBarHeight: CGFloat = 80
    static let designHeight: CGFloat = 844
}
