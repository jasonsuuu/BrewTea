import SwiftUI

// MARK: - Native button with token styling

enum AppButtonRole {
    case secondary
    case borderless
    case destructive
    case prominent
}

enum AppButtonSize {
    case small
    case regular
}

/// 原生 Button 的轻量封装：只注入主题 token，不改变原生按钮行为与无障碍语义。
struct AppButton: View {
    let title: String
    var systemImage: String? = nil
    var role: AppButtonRole = .secondary
    var size: AppButtonSize = .small
    var action: () -> Void

    @Environment(\.appTheme) private var theme

    init(
        _ title: String,
        systemImage: String? = nil,
        role: AppButtonRole = .secondary,
        size: AppButtonSize = .small,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.size = size
        self.action = action
    }

    var body: some View {
        let content = Group {
            if let systemImage {
                Label(title, systemImage: systemImage)
                    .labelStyle(.titleAndIcon)
            } else {
                Text(title)
            }
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        switch role {
        case .borderless:
            Button(action: action) { content }
                .buttonStyle(AppBorderlessButtonStyle())
                .controlSize(size == .small ? .small : .regular)
        case .destructive:
            Button(role: .destructive, action: action) { content }
                .buttonStyle(GlassButtonStyle(tint: theme.colors.destructive))
                .controlSize(size == .small ? .small : .regular)
        case .prominent:
            Button(action: action) { content }
                .buttonStyle(GlassProminentButtonStyle(tint: theme.colors.accent))
                .controlSize(size == .small ? .small : .regular)
        case .secondary:
            Button(action: action) { content }
                .buttonStyle(GlassButtonStyle())
                .controlSize(size == .small ? .small : .regular)
        }
    }
}

private struct AppBorderlessButtonStyle: ButtonStyle {
    @Environment(\.appTheme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(theme.typography.caption.weight(.medium))
            .foregroundStyle(theme.colors.labelPrimary)
            .opacity(configuration.isPressed ? theme.opacity.labelOnAccentSecondary : theme.opacity.full)
            .padding(.horizontal, theme.spacing.compactItem)
            .padding(.vertical, AppSpacing.xs.rawValue)
            .contentShape(Capsule(style: .continuous).inset(by: -4))
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .padding(.vertical, -4)
    }
}

// MARK: - Native text field with label

/// 原生 TextField + 语义化标签，使用 token 统一字号与间距。
struct AppTextField: View {
    let label: String
    @Binding var text: String
    var placeholder: String? = nil

    @Environment(\.appTheme) private var theme

    init(_ label: String, text: Binding<String>, placeholder: String? = nil) {
        self.label = label
        self._text = text
        self.placeholder = placeholder
    }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.compactItem - 2) {
            Text(label)
                .font(theme.typography.caption.weight(.semibold))
                .foregroundStyle(theme.colors.labelSecondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField(placeholder ?? "", text: $text)
                .textFieldStyle(.roundedBorder)
                .font(theme.textField.font)
        }
    }
}

// MARK: - Count badge

enum AppBadgeStyle {
    case accent
    case neutral
}

struct AppBadge: View {
    let value: String
    var style: AppBadgeStyle = .neutral

    @Environment(\.appTheme) private var theme

    init(_ value: String, style: AppBadgeStyle = .neutral) {
        self.value = value
        self.style = style
    }

    var body: some View {
        Text(value)
            .font(theme.tag.font)
            .monospacedDigit()
            .foregroundStyle(style == .accent ? theme.colors.labelOnAccent : theme.colors.labelSecondary)
            .padding(.horizontal, theme.spacing.compactItem - 2)
            .padding(.vertical, AppSpacing.xxs.rawValue * 0.5)
            .background(Capsule(style: .continuous).fill(style == .accent ? theme.colors.accent : theme.colors.fillPrimary))
            .fixedSize()
    }
}
