import SwiftUI
import BrewTeaCore

struct SidebarView: View {
    @EnvironmentObject var store: BrewStore
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @State private var hovered: SidebarItem?

    var body: some View {
        VStack(spacing: 0) {
            brandHeader
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(SidebarItem.sections.enumerated()), id: \.element.title) { index, section in
                        // 「概览」分组标题与同名条目重复，单独以顶级条目呈现。
                        if !(section.items.count == 1 && section.items.first == .dashboard) {
                            Text(section.title)
                                .font(theme.typography.caption.weight(.semibold))
                                .foregroundStyle(theme.colors.labelSecondary)
                                .padding(.horizontal, theme.spacing.item)
                                .padding(.top, index == 0 ? AppSpacing.xxs.rawValue : theme.spacing.screenEdge - AppSpacing.sm.rawValue)
                                .padding(.bottom, AppSpacing.xxs.rawValue)
                        }
                        ForEach(section.items) { item in
                            sidebarButton(item)
                                .padding(.top, item == .dashboard ? AppSpacing.xs.rawValue : 0)
                        }
                    }
                }
                .padding(.horizontal, theme.spacing.compactItem)
                .padding(.bottom, theme.spacing.item)
            }
            .scrollIndicators(.hidden)
            footer
        }
        .background {
            let shape = sidebarShape
            ZStack {
                shape.fill(.thinMaterial)
                shape.fill(theme.colors.backgroundSecondary.opacity(scheme == .dark ? theme.opacity.subtleFill : theme.opacity.full))
            }
        }
        .clipShape(sidebarShape)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(theme.colors.separator)
                .frame(width: theme.border.hairline)
        }
    }

    private var sidebarShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            cornerRadii: .init(
                topLeading: 0,
                bottomLeading: 0,
                bottomTrailing: AppRadius.continuous.rawValue,
                topTrailing: AppRadius.continuous.rawValue
            ),
            style: .continuous
        )
    }

    private var brandHeader: some View {
        HStack(spacing: theme.spacing.item - 2) {
            TeaCupLogo(size: AppSpacing.xxxl.rawValue)
            VStack(alignment: .leading, spacing: 1) {
                Text("BrewTea")
                    .font(.system(size: 15, weight: .bold))
                Text(L10n.t("Homebrew 管理器"))
                    .font(theme.typography.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, theme.spacing.item + 4)
        .padding(.top, AppSpacing.massive.rawValue - 2)
        .padding(.bottom, AppSpacing.xs.rawValue)
    }

    private func sidebarButton(_ item: SidebarItem) -> some View {
        let selected = store.selectedItem == item
        return Button {
            store.selectedItem = item
        } label: {
            HStack(spacing: theme.spacing.compactItem + 1) {
                Image(systemName: item.icon)
                    .font(theme.typography.caption.weight(.medium))
                    .foregroundStyle(selected ? theme.colors.accent : theme.colors.labelSecondary)
                    .frame(width: AppSpacing.lg.rawValue + 2)
                Text(item.title)
                    .font(theme.typography.body.weight(selected ? .semibold : .regular))
                    .foregroundStyle(theme.colors.labelPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                badge(for: item, selected: selected)
            }
            .padding(.horizontal, theme.spacing.item - 2)
            .padding(.vertical, theme.spacing.compactItem - 1)
            .background {
                if selected {
                    Capsule(style: .continuous)
                        .fill(theme.colors.backgroundPrimary)
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(theme.colors.separator.opacity(theme.opacity.subtleFill), lineWidth: theme.border.hairline)
                        }
                } else if hovered == item {
                    Capsule(style: .continuous).fill(theme.colors.labelPrimary.opacity(theme.opacity.subtleFill))
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hovered = item
            } else if hovered == item {
                hovered = nil
            }
        }
        .accessibilityIdentifier("sidebar-\(item.rawValue)")
        .accessibilityLabel(Text(item.title))
        .accessibilityValue(Text(badgeValue(for: item)))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func badgeValue(for item: SidebarItem) -> String {
        switch item {
        case .outdated: return store.outdatedCount > 0 ? "\(store.outdatedCount) 个可更新" : ""
        case .adopt: return store.hasScannedAdoptable && !store.adoptableApps.isEmpty ? "\(store.adoptableApps.count) 个" : ""
        case .formulae: return store.formulae.isEmpty ? "" : "\(store.formulae.count) 个"
        case .casks: return store.casks.isEmpty ? "" : "\(store.casks.count) 个"
        case .services: return store.servicesRunningCount > 0 ? "\(store.servicesRunningCount) 个运行中" : ""
        default: return ""
        }
    }

    @ViewBuilder
    private func badge(for item: SidebarItem, selected: Bool) -> some View {
        switch item {
        case .outdated:
            if store.outdatedCount > 0 {
                AppBadge("\(store.outdatedCount)", style: .accent)
                    .accessibilityHidden(true)
            }
        case .adopt:
            if store.hasScannedAdoptable && !store.adoptableApps.isEmpty {
                countLabel(store.adoptableApps.count, selected: selected)
            }
        case .formulae:
            if !store.formulae.isEmpty {
                countLabel(store.formulae.count, selected: selected)
            }
        case .casks:
            if !store.casks.isEmpty {
                countLabel(store.casks.count, selected: selected)
            }
        case .services:
            if store.servicesRunningCount > 0 {
                countLabel(store.servicesRunningCount, selected: selected)
            }
        default:
            EmptyView()
        }
    }

    private func countLabel(_ count: Int, selected: Bool) -> some View {
        Text("\(count)")
            .font(theme.typography.caption)
            .foregroundStyle(theme.colors.labelSecondary.opacity(selected ? theme.opacity.full : theme.opacity.labelOnAccentSecondary))
            .monospacedDigit()
            .accessibilityHidden(true)
    }

    private var footer: some View {
        HStack(spacing: AppSpacing.xs.rawValue) {
            Circle()
                .fill(store.isBrewAvailable ? theme.colors.success : theme.colors.destructive)
                .frame(width: AppSpacing.sm.rawValue - 1, height: AppSpacing.sm.rawValue - 1)
            if let version = store.brewVersion.isEmpty ? nil : store.brewVersion {
                Text(version)
                    .font(theme.typography.caption.weight(.medium))
                    .foregroundStyle(theme.colors.labelSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else if store.isBrewAvailable {
                Text(L10n.t("Homebrew 已就绪"))
                    .font(theme.typography.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
            } else {
                Text(store.hasLoadedOnce ? "未检测到 Homebrew" : "正在检测 Homebrew…")
                    .font(theme.typography.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, theme.spacing.item + 4)
        .padding(.vertical, theme.spacing.item)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(theme.colors.separator)
                .frame(height: theme.border.hairline)
        }
    }
}

private struct TeaCupLogo: View {
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(Color.white)
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            CupGlyph()
                .stroke(Color(red: 0.07, green: 0.07, blue: 0.08), style: StrokeStyle(lineWidth: size * 0.05, lineCap: .round, lineJoin: .round))
                .padding(size * 0.01)
        }
        .frame(width: size, height: size)
        .shadow(color: Color.black.opacity(0.06), radius: 1.5, x: 0, y: 0.5)
    }
}

private struct CupGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 1024
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }
        var path = Path()

        path.move(to: p(326, 452))
        path.addCurve(to: p(512, 678), control1: p(326, 592), control2: p(400, 678))
        path.addCurve(to: p(698, 452), control1: p(624, 678), control2: p(698, 592))

        path.move(to: p(294, 452))
        path.addLine(to: p(730, 452))

        path.move(to: p(700, 498))
        path.addCurve(to: p(692, 608), control1: p(812, 486), control2: p(808, 612))

        path.move(to: p(242, 744))
        path.addCurve(to: p(782, 744), control1: p(342, 774), control2: p(682, 774))

        path.move(to: p(430, 376))
        path.addCurve(to: p(430, 262), control1: p(384, 338), control2: p(476, 300))

        path.move(to: p(592, 376))
        path.addCurve(to: p(592, 262), control1: p(546, 338), control2: p(638, 300))

        return path
    }
}
