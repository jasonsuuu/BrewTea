import XCTest
@testable import BrewTeaCore

final class ThemePaletteTests: XCTestCase {
    private let requiredRatio = 4.5

    /// WCAG 2.x AA for normal-size text (≤17pt): every foreground token must
    /// reach 4.5:1 on cards, on the window background, and on its own tinted
    /// tag/banner backgrounds, in both light and dark palettes.
    func testAllTextColorsMeetAAOnSurfaces() {
        for palette in [ThemePalette.light, ThemePalette.dark] {
            for surface in [palette.backgroundPrimary, palette.backgroundSecondary] {
                for entry in palette.textColors {
                    let ratio = entry.color.contrast(with: surface)
                    XCTAssertGreaterThanOrEqual(
                        ratio, requiredRatio,
                        "\(entry.name) contrast \(ratio) on surface \(surface)"
                    )
                }
            }
        }
    }

    func testAccentButtonLabelContrast() {
        for palette in [ThemePalette.light, ThemePalette.dark] {
            let ratio = palette.labelOnAccent.contrast(with: palette.accent)
            XCTAssertGreaterThanOrEqual(ratio, requiredRatio, "labelOnAccent on accent: \(ratio)")
            // Prominent buttons are hovered by overlaying white at the hover
            // opacity; text must stay readable then too.
            let hovered = ThemeRGB(red8: 255, green8: 255, blue8: 255)
                .blended(over: palette.accent, alpha: 0.10)
            XCTAssertGreaterThanOrEqual(palette.labelOnAccent.contrast(with: hovered), requiredRatio)
        }
    }

    func testTagAndBannerTintsKeepContrast() {
        for palette in [ThemePalette.light, ThemePalette.dark] {
            let surface = palette.backgroundSecondary
            for entry in palette.textColors where !["labelPrimary", "labelSecondary", "labelTertiary"].contains(entry.name) {
                // TagLabel fills with color at 12% over the surface.
                let tagBG = entry.color.blended(over: surface, alpha: 0.12)
                XCTAssertGreaterThanOrEqual(
                    entry.color.contrast(with: tagBG), requiredRatio,
                    "\(entry.name) tag contrast \(entry.color.contrast(with: tagBG))"
                )
                // ErrorBanner uses destructive at 6% over the surface.
                let bannerBG = palette.destructive.blended(over: surface, alpha: 0.06)
                XCTAssertGreaterThanOrEqual(
                    palette.destructive.contrast(with: bannerBG), requiredRatio
                )
            }
            // Selected row: accent at 8% over the card.
            let selected = palette.accent.blended(over: surface, alpha: 0.08)
            XCTAssertGreaterThanOrEqual(palette.accent.contrast(with: selected), requiredRatio)
        }
    }

    func testDarkPaletteIsDistinctFromLight() {
        XCTAssertNotEqual(ThemePalette.light.accent, ThemePalette.dark.accent)
        XCTAssertNotEqual(ThemePalette.light.labelOnAccent, ThemePalette.dark.labelOnAccent)
        XCTAssertNotEqual(ThemePalette.light.labelSecondary, ThemePalette.dark.labelSecondary)
        // Dark mode uses a bright accent with a dark label on filled buttons.
        XCTAssertLessThan(ThemePalette.dark.labelOnAccent.relativeLuminance, ThemePalette.dark.accent.relativeLuminance)
        XCTAssertGreaterThan(ThemePalette.light.labelOnAccent.relativeLuminance, ThemePalette.light.accent.relativeLuminance)
    }

    func testContrastMathMatchesKnownValues() {
        let white = ThemeRGB(red8: 255, green8: 255, blue8: 255)
        let black = ThemeRGB(red8: 0, green8: 0, blue8: 0)
        XCTAssertEqual(white.contrast(with: black), 21, accuracy: 0.01)
        XCTAssertEqual(white.contrast(with: white), 1, accuracy: 0.001)
        // The old brand orange (#E67014) failed against white; confirm the new
        // accent is meaningfully darker.
        let oldOrange = ThemeRGB(red8: 0xE6, green8: 0x70, blue8: 0x14)
        XCTAssertLessThan(oldOrange.contrast(with: white), 3.3)
        XCTAssertGreaterThan(ThemePalette.light.accent.contrast(with: white), 5.0)
    }
}
