import Foundation

/// A plain sRGB color used as the single source of truth for BrewTea's color
/// tokens. `AppTheme` converts these values into SwiftUI `Color`s, and the
/// unit tests compute WCAG contrast ratios directly from them.
public struct ThemeRGB: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public init(red8: Int, green8: Int, blue8: Int) {
        self.red = Double(red8) / 255
        self.green = Double(green8) / 255
        self.blue = Double(blue8) / 255
    }

    private static func linearize(_ channel: Double) -> Double {
        let c = min(max(channel, 0), 1)
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    /// WCAG relative luminance.
    public var relativeLuminance: Double {
        0.2126 * Self.linearize(red) + 0.7152 * Self.linearize(green) + 0.0722 * Self.linearize(blue)
    }

    /// WCAG contrast ratio (1...21) between two opaque colors.
    public func contrast(with other: ThemeRGB) -> Double {
        let a = relativeLuminance
        let b = other.relativeLuminance
        let lighter = max(a, b)
        let darker = min(a, b)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// Composites `self` with `alpha` over an opaque `background`.
    public func blended(over background: ThemeRGB, alpha: Double) -> ThemeRGB {
        let a = min(max(alpha, 0), 1)
        return ThemeRGB(
            red: red * a + background.red * (1 - a),
            green: green * a + background.green * (1 - a),
            blue: blue * a + background.blue * (1 - a)
        )
    }
}

/// Light and dark color scales. Every foreground color used for text up to
/// 17pt is verified to reach at least 4.5:1 against the surfaces it is drawn
/// on (see `ThemePaletteTests`). Dark mode has its own scale (brighter accent
/// text, dark label on bright accent buttons) instead of reusing the light one.
public struct ThemePalette: Equatable, Sendable {
    public let accent: ThemeRGB
    public let destructive: ThemeRGB
    public let success: ThemeRGB
    public let green: ThemeRGB
    public let red: ThemeRGB
    public let blue: ThemeRGB
    public let purple: ThemeRGB
    public let teal: ThemeRGB
    public let labelOnAccent: ThemeRGB
    public let labelPrimary: ThemeRGB
    public let labelSecondary: ThemeRGB
    public let labelTertiary: ThemeRGB
    /// Opaque approximations of the window / card surfaces for contrast math.
    public let backgroundPrimary: ThemeRGB
    public let backgroundSecondary: ThemeRGB

    public static let light = ThemePalette(
        accent: ThemeRGB(red8: 168, green8: 75, blue8: 4),
        destructive: ThemeRGB(red8: 198, green8: 40, blue8: 40),
        success: ThemeRGB(red8: 18, green8: 112, blue8: 58),
        green: ThemeRGB(red8: 18, green8: 112, blue8: 58),
        red: ThemeRGB(red8: 198, green8: 40, blue8: 40),
        blue: ThemeRGB(red8: 29, green8: 78, blue8: 216),
        purple: ThemeRGB(red8: 109, green8: 40, blue8: 217),
        teal: ThemeRGB(red8: 15, green8: 118, blue8: 110),
        labelOnAccent: ThemeRGB(red8: 255, green8: 255, blue8: 255),
        labelPrimary: ThemeRGB(red8: 0, green8: 0, blue8: 0),
        labelSecondary: ThemeRGB(red8: 71, green8: 71, blue8: 71),
        labelTertiary: ThemeRGB(red8: 92, green8: 92, blue8: 92),
        backgroundPrimary: ThemeRGB(red8: 236, green8: 236, blue8: 236),
        backgroundSecondary: ThemeRGB(red8: 255, green8: 255, blue8: 255)
    )

    public static let dark = ThemePalette(
        accent: ThemeRGB(red8: 255, green8: 159, blue8: 69),
        destructive: ThemeRGB(red8: 255, green8: 107, blue8: 107),
        success: ThemeRGB(red8: 74, green8: 222, blue8: 128),
        green: ThemeRGB(red8: 74, green8: 222, blue8: 128),
        red: ThemeRGB(red8: 255, green8: 107, blue8: 107),
        blue: ThemeRGB(red8: 96, green8: 165, blue8: 250),
        purple: ThemeRGB(red8: 167, green8: 139, blue8: 250),
        teal: ThemeRGB(red8: 45, green8: 212, blue8: 191),
        labelOnAccent: ThemeRGB(red8: 26, green8: 18, blue8: 8),
        labelPrimary: ThemeRGB(red8: 255, green8: 255, blue8: 255),
        labelSecondary: ThemeRGB(red8: 199, green8: 199, blue8: 199),
        labelTertiary: ThemeRGB(red8: 169, green8: 169, blue8: 169),
        backgroundPrimary: ThemeRGB(red8: 30, green8: 30, blue8: 30),
        backgroundSecondary: ThemeRGB(red8: 30, green8: 30, blue8: 30)
    )

    public static func palette(forDarkMode dark: Bool) -> ThemePalette {
        dark ? .dark : .light
    }

    /// Foreground tokens that carry text and their minimum contrast ratio
    /// requirement against each surface.
    public var textColors: [(name: String, color: ThemeRGB)] {
        [
            ("accent", accent),
            ("destructive", destructive),
            ("success", success),
            ("red", red),
            ("blue", blue),
            ("purple", purple),
            ("teal", teal),
            ("labelPrimary", labelPrimary),
            ("labelSecondary", labelSecondary),
            ("labelTertiary", labelTertiary),
        ]
    }
}
