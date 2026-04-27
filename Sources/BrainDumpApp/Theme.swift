import SwiftUI
import AppKit

/// Glass palette — translucent, premium, adapts to light/dark.
/// Uses system semantic colors where possible so materials blend correctly.
enum Theme {
    // Text
    static var t1: Color { .primary }
    static var t2: Color { .secondary }
    static var t3: Color { .secondary.opacity(0.75) }
    static var tm: Color { .secondary.opacity(0.55) }

    // Surfaces
    static var bg:   Color { .clear }
    static var bg2:  Color { Color.primary.opacity(0.03) }
    static var bg3:  Color { Color.primary.opacity(0.06) }
    static var bgH:  Color { Color.primary.opacity(0.07) }
    static var bdr:  Color { Color.primary.opacity(0.09) }
    static var bdr2: Color { Color.primary.opacity(0.05) }

    // Accent
    static let accent  = Color(red: 0.35, green: 0.56, blue: 0.92)
    static let accentL = Color(red: 0.48, green: 0.72, blue: 0.98)
    static var accentG: Color { accent.opacity(0.14) }
    static var accentB: Color { accent.opacity(0.28) }

    // Semantic
    static let green = Color(red: 0.22, green: 0.80, blue: 0.58)
    static let amber = Color(red: 0.96, green: 0.72, blue: 0.20)
    static let red   = Color(red: 0.95, green: 0.47, blue: 0.48)
    static let pink  = Color(red: 1.00, green: 0.45, blue: 0.70)

    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// 8 distinct hues balanced on translucent material. Projects pick
    /// deterministically from their name, so color is stable across launches.
    static let projectPalette: [Color] = [
        Color(red: 0.35, green: 0.56, blue: 0.92),
        Color(red: 0.92, green: 0.54, blue: 0.34),
        Color(red: 0.40, green: 0.76, blue: 0.50),
        Color(red: 0.72, green: 0.45, blue: 0.88),
        Color(red: 0.95, green: 0.72, blue: 0.20),
        Color(red: 0.32, green: 0.76, blue: 0.82),
        Color(red: 0.96, green: 0.51, blue: 0.66),
        Color(red: 0.55, green: 0.60, blue: 0.86),
    ]

    static func projectColor(for name: String) -> Color {
        let s = name.lowercased()
        var h = 5381
        for c in s.unicodeScalars { h = ((h << 5) &+ h) &+ Int(c.value) }
        return projectPalette[abs(h) % projectPalette.count]
    }
}

enum NSTheme {
    static let accent    = NSColor(red: 0.35, green: 0.56, blue: 0.92, alpha: 1)
    static let accentL   = NSColor(red: 0.48, green: 0.72, blue: 0.98, alpha: 1)
    static let label     = NSColor.labelColor
    static let secondary = NSColor.secondaryLabelColor
    static let tertiary  = NSColor.tertiaryLabelColor
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >>  8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self = Color(red: r, green: g, blue: b, opacity: alpha)
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >>  8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: alpha)
    }
}
