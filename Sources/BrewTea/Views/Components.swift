import SwiftUI
import AppKit
import BrewTeaCore

// MARK: - Window background

struct AppBackground: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        LinearGradient(
            colors: [theme.colors.backgroundPrimary, theme.colors.backgroundSecondary],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

// MARK: - Surfaces

struct GlassSurfaceModifier: ViewModifier {
    var radius: CGFloat? = nil
    var frosted: Bool = false
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    private var shape: UnevenRoundedRectangle {
        let resolvedRadius = radius ?? theme.card.cornerRadius
        return UnevenRoundedRectangle(
            cornerRadii: .init(
                topLeading: resolvedRadius,
                bottomLeading: resolvedRadius,
                bottomTrailing: resolvedRadius,
                topTrailing: resolvedRadius
            ),
            style: .continuous
        )
    }

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        content
            .background {
                if frosted {
                    ZStack {
                        shape.fill(.thinMaterial)
                        shape.fill(theme.colors.backgroundSecondary.opacity(dark ? theme.opacity.subtleFill : theme.opacity.full))
                    }
                } else {
                    shape.fill(theme.colors.backgroundSecondary)
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(theme.colors.separator.opacity(dark ? theme.opacity.pressedSecondary : theme.opacity.subtleFill), lineWidth: theme.border.hairline)
            }
            .shadow(color: Color.black.opacity(dark ? theme.opacity.pressedSecondary : theme.opacity.subtleFill), radius: theme.spacing.item, x: 0, y: theme.spacing.compactItem * 0.5)
    }
}

extension View {
    func glassSurface(radius: CGFloat? = nil, frosted: Bool = false) -> some View {
        modifier(GlassSurfaceModifier(radius: radius, frosted: frosted))
    }
}

/// 卡片容器：基于原生形状与系统材质，统一从主题 token 读取内边距、圆角与描边。
struct Card<Content: View>: View {
    var padding: CGFloat? = nil
    var radius: CGFloat? = nil
    @Environment(\.appTheme) private var theme
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding ?? theme.card.contentPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(radius: radius)
    }
}

struct Panel<Content: View>: View {
    var padding: CGFloat = 0
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface()
    }
}

struct SearchField: View {
    let placeholder: String
    @Binding var text: String
    var isLoading: Bool = false
    var onSubmit: (() -> Void)? = nil
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: theme.spacing.compactItem - 1) {
            Image(systemName: "magnifyingglass")
                .font(theme.typography.caption.weight(.medium))
                .foregroundStyle(theme.colors.labelSecondary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(theme.textField.font)
                .onSubmit { onSubmit?() }
            if isLoading {
                ProgressView().controlSize(.small)
            } else if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.colors.labelSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("清除搜索"))
            }
        }
        .padding(.horizontal, theme.textField.horizontalPadding)
        .padding(.vertical, theme.spacing.compactItem - 1)
        .background(Capsule(style: .continuous).fill(theme.colors.backgroundSecondary))
        .overlay(Capsule(style: .continuous).strokeBorder(theme.colors.separator.opacity(theme.opacity.subtleFill), lineWidth: theme.border.hairline))
    }
}

// MARK: - Buttons

struct GlassButtonStyle: ButtonStyle {
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        GlassButtonBody(configuration: configuration, tint: tint, prominent: false)
    }
}

struct GlassProminentButtonStyle: ButtonStyle {
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        ProminentBody(configuration: configuration, tint: tint)
    }
}

private struct ProminentBody: View {
    let configuration: ButtonStyleConfiguration
    let tint: Color?
    @Environment(\.appTheme) private var theme

    var body: some View {
        GlassButtonBody(
            configuration: configuration,
            tint: tint ?? theme.colors.accent,
            prominent: true
        )
    }
}

struct GlassIconButtonStyle: ButtonStyle {
    var size: CGFloat = 32

    func makeBody(configuration: Configuration) -> some View {
        GlassIconButtonBody(configuration: configuration, size: size)
    }
}

private struct GlassButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let tint: Color?
    let prominent: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @Environment(\.appTheme) private var theme
    @State private var hovering = false

    private var metrics: (font: Font, h: CGFloat, v: CGFloat) {
        // Compact macOS heights: small ≈ 28pt, regular ≈ 30pt (was ~49pt,
        // which turned unstyled header buttons into oversized pills).
        let unit = theme.spacing.compactItem
        switch controlSize {
        case .mini: return (theme.typography.caption, unit + 1, unit * 0.5)
        case .small: return (theme.textField.font, unit * 1.6, unit * 1.0)
        case .large: return (theme.typography.headline, unit * 2.2, unit * 1.1)
        default: return (theme.button.font, unit * 1.7, unit * 1.15)
        }
    }

    private var shape: Capsule { Capsule(style: .continuous) }

    @ViewBuilder
    private var backgroundFill: some View {
        if prominent, let tint {
            ZStack {
                shape.fill(tint)
                shape.fill(Color.white.opacity(hovering ? theme.opacity.prominentHover : 0))
            }
        } else if let tint {
            shape.fill(tint.opacity(hovering ? theme.opacity.pressedSecondary : theme.opacity.subtleFill))
        } else {
            ZStack {
                shape.fill(theme.colors.backgroundSecondary)
                shape.fill(theme.colors.labelPrimary.opacity(hovering ? theme.opacity.subtleFill : 0))
            }
        }
    }

    private var borderStroke: some View {
        let strokeColor: Color = prominent
            ? Color.white.opacity(theme.opacity.subtleFill)
            : (tint ?? theme.colors.separator).opacity(tint == nil ? theme.opacity.subtleFill : theme.opacity.pressedSecondary)
        return shape.strokeBorder(strokeColor, lineWidth: theme.border.hairline)
    }

    private var shadowColor: Color {
        prominent
            ? (tint ?? theme.colors.accent).opacity(theme.opacity.pressedSecondary)
            : Color.black.opacity(hovering ? theme.opacity.subtleFill : 0)
    }

    var body: some View {
        let m = metrics
        let foreground = prominent ? theme.colors.labelOnAccent : (tint ?? theme.colors.labelPrimary)
        configuration.label
            // Custom button styles otherwise render `Label` as icon-only in
            // some contexts (which hid the titles on the Logs header buttons).
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
            .font(m.font)
            .foregroundStyle(foreground)
            .padding(.horizontal, m.h)
            .padding(.vertical, m.v)
            .background(backgroundFill)
            .overlay(borderStroke)
            .shadow(color: shadowColor, radius: theme.spacing.compactItem, x: 0, y: AppSpacing.xxs.rawValue * 0.5)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? theme.opacity.full : theme.opacity.disabled)
            .animation(.easeOut(duration: theme.motion.quick), value: configuration.isPressed)
            .animation(.easeOut(duration: theme.motion.quick), value: hovering)
            .onHover { hovering = $0 }
            // 保持紧凑的视觉高度，同时把可点击区域上下各扩 6pt（约 44pt 命中区）。
            .padding(.vertical, 6)
            .contentShape(shape)
            .padding(.vertical, -6)
    }
}

private struct GlassIconButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let size: CGFloat

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.appTheme) private var theme
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(theme.typography.caption.weight(.medium))
            .foregroundStyle(theme.colors.labelPrimary)
            .frame(width: size, height: size)
            .background {
                Circle().fill(theme.colors.backgroundSecondary)
                Circle().fill(theme.colors.labelPrimary.opacity(hovering ? theme.opacity.subtleFill : 0))
            }
            .overlay {
                Circle().strokeBorder(theme.colors.separator.opacity(theme.opacity.pressedSecondary), lineWidth: theme.border.hairline)
            }
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(isEnabled ? theme.opacity.full : theme.opacity.disabled)
            .animation(.easeOut(duration: theme.motion.quick), value: configuration.isPressed)
            .animation(.easeOut(duration: theme.motion.quick), value: hovering)
            .onHover { hovering = $0 }
            .contentShape(Circle().inset(by: -6))
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .padding(.vertical, -6)
    }
}

// MARK: - Segmented control

struct GlassSegmentedControl<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value

    @Namespace private var namespace
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: AppSpacing.xxs.rawValue / 2) {
            ForEach(options.indices, id: \.self) { index in
                segmentButton(options[index], isSelected: selection == options[index].0)
            }
        }
        .padding(AppSpacing.xxs.rawValue * 0.75)
        .background(Capsule(style: .continuous).fill(theme.colors.fillPrimary))
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(theme.colors.separator.opacity(theme.opacity.subtleFill), lineWidth: theme.border.hairline)
        }
    }

    private func segmentButton(_ option: (Value, String), isSelected: Bool) -> some View {
        Button {
            withAnimation(.easeOut(duration: theme.motion.quick)) {
                selection = option.0
            }
        } label: {
            Text(option.1)
                .font(theme.typography.caption.weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? theme.colors.labelPrimary : theme.colors.labelSecondary)
                .lineLimit(1)
                .padding(.horizontal, theme.spacing.item - 2)
                .padding(.vertical, theme.spacing.compactItem)
                .frame(maxWidth: .infinity)
                .background {
                    if isSelected {
                        Capsule(style: .continuous)
                            .fill(theme.colors.backgroundPrimary)
                            .shadow(color: Color.black.opacity(theme.opacity.subtleFill), radius: AppSpacing.xxs.rawValue, x: 0, y: 1)
                            .matchedGeometryEffect(id: "segment", in: namespace)
                    }
                }
                .contentShape(Capsule(style: .continuous))
                // Enlarge the vertical hit target without changing visual height.
                .padding(.vertical, 6)
                .contentShape(Rectangle())
                .padding(.vertical, -6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.1)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Filter chip

struct FilterChip: View {
    let title: String
    var icon: String? = nil
    var count: Int? = nil
    @Binding var isOn: Bool
    var tint: Color? = nil

    @Environment(\.appTheme) private var theme
    @State private var hovering = false

    private var resolvedTint: Color { tint ?? theme.colors.accent }

    private var chipFill: some View {
        let accent = resolvedTint
        let base: Color = isOn ? accent.opacity(theme.opacity.pressedSecondary) : theme.colors.backgroundSecondary
        return Capsule(style: .continuous)
            .fill(hovering && !isOn ? theme.colors.labelPrimary.opacity(theme.opacity.subtleFill) : base)
    }

    private var chipBorder: some View {
        let accent = resolvedTint
        let stroke: Color = isOn
            ? accent.opacity(theme.opacity.pressedSecondary)
            : theme.colors.separator.opacity(theme.opacity.pressedSecondary)
        return Capsule(style: .continuous).strokeBorder(stroke, lineWidth: theme.border.hairline)
    }

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: theme.motion.quick)) { isOn.toggle() }
        } label: {
            HStack(spacing: AppSpacing.xxs.rawValue + 1) {
                if let icon {
                    Image(systemName: icon)
                        .font(theme.typography.caption.weight(.semibold))
                }
                Text(title)
                    .font(theme.typography.caption.weight(isOn ? .semibold : .medium))
                if let count {
                    Text("\(count)")
                        .font(theme.typography.caption)
                        .opacity(theme.opacity.labelOnAccentSecondary)
                }
            }
            .foregroundStyle(isOn ? resolvedTint : theme.colors.labelPrimary.opacity(theme.opacity.labelOnAccentSecondary))
            .padding(.horizontal, theme.spacing.item - 1)
            .padding(.vertical, theme.spacing.compactItem)
            .background(chipFill)
            .overlay(chipBorder)
            .contentShape(Capsule(style: .continuous))
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .padding(.vertical, -6)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: theme.motion.quick), value: hovering)
        .accessibilityLabel(title)
        .accessibilityValue(L10n.t(isOn ? "已开启" : "已关闭"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Small components

/// 语义标签：圆角/字体/内边距来自主题 token，前景与描边按对比度要求加深。
struct TagLabel: View {
    let text: String
    var color: Color? = nil
    var icon: String? = nil

    @Environment(\.appTheme) private var theme

    var body: some View {
        let resolved = color ?? theme.colors.labelSecondary
        HStack(spacing: AppSpacing.xxs.rawValue / 2) {
            if let icon {
                Image(systemName: icon).font(theme.typography.caption.weight(.bold))
            }
            Text(L10n.t(text)).font(theme.tag.font)
        }
        .foregroundStyle(resolved)
        .padding(.horizontal, theme.spacing.compactItem - 1)
        .padding(.vertical, AppSpacing.xxs.rawValue * 0.5)
        .background(Capsule(style: .continuous).fill(resolved.opacity(theme.opacity.tagFill)))
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(resolved.opacity(theme.opacity.tagFill), lineWidth: theme.border.hairline)
        }
        .fixedSize()
    }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: () -> Trailing

    @Environment(\.appTheme) private var theme

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: theme.pageHeader.stackSpacing) {
            Text(L10n.t(title))
                .font(theme.typography.title.weight(.bold))
                .tracking(-0.4)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            if !subtitle.isEmpty {
                Text(L10n.t(subtitle))
                    .font(theme.pageHeader.subtitleFont)
                    .foregroundStyle(theme.colors.labelSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        // Wide windows keep the inline title + actions layout. When the
        // available width cannot hold both, actions drop to their own row
        // instead of squeezing buttons into multi-line text.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: theme.spacing.item) {
                titleBlock
                trailing()
                    .fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: theme.spacing.item) {
                titleBlock
                trailing()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .contain)
        .padding(.horizontal, theme.spacing.screenEdge + theme.spacing.compactItem)
        .padding(.top, AppSpacing.xxs.rawValue)
        .padding(.bottom, theme.spacing.screenEdge)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = { EmptyView() }
    }
}

/// 空状态：原生布局 + 主题 token，保留 BrewTea 的标题/说明/动作接口。
struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    /// Optional secondary action (e.g. 重试 alongside 清除搜索).
    var secondaryActionTitle: String? = nil
    var secondaryAction: (() -> Void)? = nil

    @Environment(\.appTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.item) {
            ZStack {
                RoundedRectangle(cornerRadius: AppRadius.xl.rawValue, style: .continuous)
                    .fill(theme.colors.fillPrimary)
                RoundedRectangle(cornerRadius: AppRadius.xl.rawValue, style: .continuous)
                    .strokeBorder(theme.colors.separator.opacity(theme.opacity.subtleFill), lineWidth: theme.border.hairline)
                Image(systemName: icon)
                    .font(.system(size: AppSpacing.xxxl.rawValue - 2, weight: .medium))
                    .foregroundStyle(theme.colors.accent)
            }
            .frame(width: AppSpacing.huge.rawValue + AppSpacing.lg.rawValue, height: AppSpacing.huge.rawValue + AppSpacing.lg.rawValue)
            Text(L10n.t(title))
                .font(theme.typography.title.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(L10n.t(message))
                .font(theme.typography.callout)
                .foregroundStyle(theme.colors.labelSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: AppSpacing.huge.rawValue * 11)
                .fixedSize(horizontal: false, vertical: true)
            if actionTitle != nil || secondaryActionTitle != nil {
                HStack(spacing: theme.spacing.compactItem) {
                    if let secondaryActionTitle, let secondaryAction {
                        AppButton(secondaryActionTitle, role: .borderless, size: .small, action: secondaryAction)
                    }
                    if let actionTitle, let action {
                        AppButton(actionTitle, role: .secondary, size: .small, action: action)
                    }
                }
                .padding(.top, theme.spacing.compactItem)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(AppSpacing.huge.rawValue)
    }
}

/// 错误横幅：原生视图 + 主题语义色与圆角 token，保留中文无障碍关闭标签。
struct ErrorBanner: View {
    let text: String
    var onDismiss: (() -> Void)? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: theme.spacing.item) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(theme.colors.destructive)
            Text(text)
                .font(theme.alert.messageFont)
                .foregroundStyle(theme.colors.labelPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                AppButton(actionTitle, role: .secondary, size: .small, action: action)
            }
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(theme.typography.caption.weight(.bold))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.colors.labelSecondary)
                .accessibilityLabel(L10n.t("关闭提示"))
            }
        }
        .padding(theme.alert.contentPadding)
        .background(
            RoundedRectangle(cornerRadius: theme.alert.cornerRadius, style: .continuous)
                .fill(theme.colors.destructive.opacity(theme.opacity.subtleFill))
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.alert.cornerRadius, style: .continuous)
                .strokeBorder(theme.colors.destructive.opacity(theme.opacity.pressedSecondary), lineWidth: theme.border.hairline)
        )
    }
}

struct PackageIconView: View {
    let package: BrewPackage
    var size: CGFloat = 30

    @Environment(\.appTheme) private var theme

    var body: some View {
        Group {
            if package.isCask, let path = package.displayAppPath, let icon = AppIconCache.shared.icon(forPath: path) {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                let color = package.isCask ? theme.colors.blue : theme.colors.accent
                let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                ZStack {
                    shape.fill(color.opacity(0.12))
                    Image(systemName: package.isCask ? "macwindow" : "shippingbox.fill")
                        .font(.system(size: size * 0.42, weight: .medium))
                        .foregroundStyle(color)
                }
            }
        }
        .frame(width: size, height: size)
    }
}

final class AppIconCache {
    static let shared = AppIconCache()
    private let cache = NSCache<NSString, NSImage>()

    func icon(forPath path: String) -> NSImage? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        if let cached = cache.object(forKey: path as NSString) { return cached }
        let image = NSWorkspace.shared.icon(forFile: path)
        cache.setObject(image, forKey: path as NSString)
        return image
    }
}

// MARK: - Window dragging (hidden title bar)

struct WindowDragHandle: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}

enum Fmt {
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    private static let snapshotFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func time(_ date: Date) -> String { timeFormatter.string(from: date) }
    static func dateTime(_ date: Date) -> String { dateTimeFormatter.string(from: date) }
    static func snapshotDate(_ date: Date) -> String { snapshotFormatter.string(from: date) }

    static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        // Follow the system locale instead of pinning zh_CN (README promises
        // an English base on English systems).
        formatter.locale = Locale.autoupdatingCurrent
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func bytes(_ value: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: value)
    }

    static func grouped(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        if seconds < 60 { return String(format: L10n.t("%.1f 秒"), seconds) }
        let total = Int(seconds.rounded())
        return String(format: L10n.t("%lld 分 %lld 秒"), total / 60, total % 60)
    }
}

extension View {
    func searchFieldStyle() -> some View {
        modifier(SearchFieldStyleModifier())
    }
}

private struct SearchFieldStyleModifier: ViewModifier {
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, theme.textField.horizontalPadding)
            .padding(.vertical, theme.spacing.item - 1)
            .background(Capsule(style: .continuous).fill(theme.colors.backgroundSecondary))
            .overlay(Capsule(style: .continuous).strokeBorder(theme.colors.separator.opacity(theme.opacity.subtleFill), lineWidth: theme.border.hairline))
    }
}

// MARK: - Shared confirmations

/// 共用的「全部升级」确认弹窗：概览与可更新页面使用同一文案与操作语义，
/// 明确列出数量并说明升级前会自动创建快照。
struct UpgradeAllConfirmationModifier: ViewModifier {
    let count: Int
    @Binding var isPresented: Bool
    let onConfirm: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            String(format: L10n.t("升级全部 %lld 个可更新软件包？"), count),
            isPresented: $isPresented,
            titleVisibility: .visible
        ) {
            Button(L10n.t("全部升级")) { onConfirm() }
            Button(L10n.t("取消"), role: .cancel) {}
        } message: {
            Text(Self.message(count: count))
        }
    }

    static func message(count: Int) -> String {
        let lead = String(format: L10n.t("将依次执行 brew upgrade 升级全部 %lld 个可更新的 Formula 与 Cask。"), count)
        let snapshot = count > 1
            ? L10n.t("升级前会自动创建快照，若升级失败可在「可更新」页面从该快照恢复。")
            : ""
        let time = L10n.t("过程可能需要一些时间，期间请勿退出 BrewTea。")
        return [lead, snapshot, time].filter { !$0.isEmpty }.joined(separator: "")
    }
}

extension View {
    /// 应用共用的「全部升级」确认弹窗。
    func upgradeAllConfirmation(count: Int, isPresented: Binding<Bool>, onConfirm: @escaping () -> Void) -> some View {
        modifier(UpgradeAllConfirmationModifier(count: count, isPresented: isPresented, onConfirm: onConfirm))
    }
}
