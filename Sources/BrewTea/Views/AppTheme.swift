import SwiftUI
import AppKit
import BrewTeaCore

// MARK: - Raw scales

/// 间距刻度（pt）：全 App 唯一来源，界面代码不写死间距数字。
enum AppSpacing: CGFloat, Sendable {
    case xxs = 4
    case xs = 6
    case sm = 8
    case md = 12
    case lg = 16
    case xl = 20
    case xxl = 24
    case xxxl = 32
    case huge = 40
    case massive = 48
}

enum AppRadius: CGFloat, Sendable {
    case md = 8
    case lg = 12
    case xl = 16
    case continuous = 20
}

enum AppBorder: CGFloat, Sendable {
    case hairline = 1
}

// MARK: - Semantic theme

/// BrewTea 自有 token 层：以 `ThemePalette`（BrewTeaCore，单一样色来源，含浅色/深色调色板）
/// 为底，统一浅色简约风的颜色、间距、圆角、字体与动效。颜色由 RootView 根据当前
/// `colorScheme` 注入 `AppTheme.theme(for:)`；背景/分隔线仍使用随系统自适应的语义色。
struct AppTheme {
    struct Colors {
        var accent: Color
        var destructive: Color
        var success: Color
        var green: Color
        var red: Color
        var blue: Color
        var purple: Color
        var teal: Color
        var labelOnAccent: Color
        var labelPrimary: Color
        var labelSecondary: Color
        var labelTertiary: Color

        var backgroundPrimary: Color { Color(nsColor: .windowBackgroundColor) }
        var backgroundSecondary: Color { Color(nsColor: .controlBackgroundColor) }
        var fillPrimary: Color { Color.primary.opacity(0.055) }
        var separator: Color { Color(nsColor: .separatorColor) }

        init(_ palette: ThemePalette) {
            func color(_ rgb: ThemeRGB) -> Color {
                Color(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue, opacity: 1)
            }
            accent = color(palette.accent)
            destructive = color(palette.destructive)
            success = color(palette.success)
            green = color(palette.green)
            red = color(palette.red)
            blue = color(palette.blue)
            purple = color(palette.purple)
            teal = color(palette.teal)
            labelOnAccent = color(palette.labelOnAccent)
            labelPrimary = color(palette.labelPrimary)
            labelSecondary = color(palette.labelSecondary)
            labelTertiary = color(palette.labelTertiary)
        }
    }

    struct SpacingTokens {
        var screenEdge: CGFloat
        var section: CGFloat
        var item: CGFloat
        var compactItem: CGFloat
        /// Horizontal inset for settings rows and cards.
        var row: CGFloat
    }

    struct ButtonTokens {
        var cornerRadius: CGFloat
        var font: Font
    }

    struct TextFieldTokens {
        var horizontalPadding: CGFloat
        var font: Font
    }

    struct CardTokens {
        var cornerRadius: CGFloat
        var contentPadding: CGFloat
    }

    struct AlertTokens {
        var contentPadding: CGFloat
        var cornerRadius: CGFloat
        var messageFont: Font
    }

    struct TagTokens {
        var font: Font
    }

    struct PageHeaderTokens {
        var stackSpacing: CGFloat
        var subtitleFont: Font
    }

    struct TypographyTokens {
        var body: Font
        var callout: Font
        var caption: Font
        var headline: Font
        var title: Font
    }

    struct OpacityTokens {
        var full: Double
        var disabled: Double
        var subtleFill: Double
        var pressedSecondary: Double
        var labelOnAccentSecondary: Double
        /// Tinted background for tags (kept low so tag text stays ≥4.5:1).
        var tagFill: Double
        /// White overlay on prominent buttons while hovered.
        var prominentHover: Double
    }

    struct BorderTokens {
        var hairline: CGFloat
    }

    struct MotionTokens {
        var quick: TimeInterval
    }

    var colors: Colors
    var spacing: SpacingTokens
    var button: ButtonTokens
    var textField: TextFieldTokens
    var card: CardTokens
    var alert: AlertTokens
    var tag: TagTokens
    var pageHeader: PageHeaderTokens
    var typography: TypographyTokens
    var opacity: OpacityTokens
    var border: BorderTokens
    var motion: MotionTokens

    private static func make(palette: ThemePalette) -> AppTheme {
        AppTheme(
            colors: Colors(palette),
            spacing: SpacingTokens(
                screenEdge: AppSpacing.xxl.rawValue,
                section: AppSpacing.xl.rawValue,
                item: AppSpacing.md.rawValue,
                compactItem: AppSpacing.sm.rawValue,
                row: AppSpacing.lg.rawValue
            ),
            button: ButtonTokens(
                cornerRadius: AppRadius.md.rawValue,
                font: .system(size: 13, weight: .medium)
            ),
            textField: TextFieldTokens(
                horizontalPadding: AppSpacing.md.rawValue,
                font: .system(size: 13)
            ),
            card: CardTokens(
                cornerRadius: AppRadius.lg.rawValue,
                contentPadding: AppSpacing.lg.rawValue
            ),
            alert: AlertTokens(
                contentPadding: AppSpacing.md.rawValue,
                cornerRadius: AppRadius.lg.rawValue,
                messageFont: .callout
            ),
            tag: TagTokens(font: .system(size: 10.5, weight: .semibold)),
            pageHeader: PageHeaderTokens(
                stackSpacing: AppSpacing.xxs.rawValue,
                subtitleFont: .system(size: 13)
            ),
            typography: TypographyTokens(
                body: .system(size: 13),
                callout: .callout,
                caption: .caption,
                headline: .headline,
                title: .title2
            ),
            opacity: OpacityTokens(
                full: 1,
                disabled: 0.45,
                subtleFill: 0.06,
                pressedSecondary: 0.16,
                labelOnAccentSecondary: 0.72,
                tagFill: 0.12,
                prominentHover: 0.10
            ),
            border: BorderTokens(hairline: AppBorder.hairline.rawValue),
            motion: MotionTokens(quick: 0.16)
        )
    }

    static let light = AppTheme.make(palette: .light)
    static let dark = AppTheme.make(palette: .dark)

    /// Backwards-compatible default (light scale).
    static let system = AppTheme.light

    static func theme(for scheme: ColorScheme) -> AppTheme {
        scheme == .dark ? dark : light
    }
}

// MARK: - Environment injection

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue = AppTheme.system
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}
