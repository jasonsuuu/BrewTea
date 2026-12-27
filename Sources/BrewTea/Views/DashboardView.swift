import SwiftUI
import BrewTeaCore

struct DashboardView: View {
    @EnvironmentObject var store: BrewStore
    @Environment(\.appTheme) private var theme
    @State private var confirmAll = false

    private var subtitle: String {
        if store.isRefreshing && !store.hasLoadedOnce { return "正在读取 Homebrew 数据…" }
        var parts = ["Homebrew 软件包总览"]
        if store.brewVersion.isEmpty == false { parts.append(store.brewVersion) }
        if let cached = store.snapshotCacheDate {
            parts.append("显示缓存数据（\(Fmt.relative(cached))），正在后台刷新…")
        } else if let last = store.lastRefresh {
            parts.append("更新于 \(Fmt.relative(last))")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing.section) {
                PageHeader(title: L10n.t("概览"), subtitle: subtitle) {
                    HStack(spacing: theme.spacing.compactItem) {
                        AppButton(L10n.t("发现软件包"), systemImage: "magnifyingglass", role: .borderless, size: .small) {
                            store.selectedItem = .discover
                        }
                        AppButton(L10n.t("更新 Homebrew"), systemImage: "arrow.down.circle", role: .borderless, size: .small) {
                            store.updateHomebrew()
                        }
                        .disabled(store.operation?.isRunning == true)
                    }
                }

                statsGrid
                    .padding(.horizontal, theme.spacing.screenEdge)

                HStack(alignment: .top, spacing: theme.spacing.section) {
                    outdatedCard
                        .frame(maxHeight: .infinity)
                    environmentCard
                        .frame(maxHeight: .infinity)
                        .frame(width: 320)
                }
                .padding(.horizontal, theme.spacing.screenEdge)

                HStack(alignment: .top, spacing: theme.spacing.section) {
                    favoritesCard
                        .frame(maxHeight: .infinity)
                    quickActionsCard
                        .frame(maxHeight: .infinity)
                        .frame(width: 320)
                }
                .padding(.horizontal, theme.spacing.screenEdge)
            }
            .padding(.bottom, theme.spacing.screenEdge)
        }
        .task {
            await store.ensureLeavesLoaded()
        }
        .upgradeAllConfirmation(count: store.outdatedCount, isPresented: $confirmAll) {
            store.upgradeAllOutdated()
        }
    }

    // MARK: Stats

    private var statsGrid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: theme.spacing.item), count: 4),
            spacing: theme.spacing.item
        ) {
            StatCard(
                title: L10n.t("已安装 Formula"),
                value: "\(store.formulae.count)",
                subtitle: leavesSubtitle,
                icon: "shippingbox.fill",
                color: theme.colors.accent
            ) { store.selectedItem = .formulae }

            StatCard(
                title: L10n.t("已安装 Cask"),
                value: "\(store.casks.count)",
                subtitle: store.casks.isEmpty ? "暂无图形应用" : "图形界面应用",
                icon: "macwindow.on.rectangle",
                color: theme.colors.blue
            ) { store.selectedItem = .casks }

            StatCard(
                title: L10n.t("可更新"),
                value: "\(store.outdatedCount)",
                subtitle: store.outdatedCount > 0 ? "点击查看并升级" : "全部为最新版本",
                icon: "arrow.triangle.2.circlepath",
                color: store.outdatedCount > 0 ? theme.colors.accent : theme.colors.green
            ) { store.selectedItem = .outdated }

            StatCard(
                title: L10n.t("后台服务"),
                value: "\(store.servicesRunningCount)",
                subtitle: "共 \(store.services.count) 个服务",
                icon: "server.rack",
                color: theme.colors.teal
            ) { store.selectedItem = .services }
        }
    }

    private var leavesSubtitle: String {
        if store.formulae.isEmpty { return "暂无已安装的 Formula" }
        return "\(store.leaves.count) 个独立安装（leaves）"
    }

    // MARK: Outdated

    private var outdatedCard: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.spacing.item) {
                HStack {
                    Label(L10n.t("可更新软件包"), systemImage: "arrow.triangle.2.circlepath")
                        .font(theme.typography.headline)
                    if store.outdatedCount > 0 {
                        AppBadge("\(store.outdatedCount)", style: .accent)
                    }
                    Spacer()
                    if store.outdatedCount > 0 {
                        AppButton(L10n.t("全部升级"), systemImage: "arrow.up.circle", role: .secondary, size: .small) {
                            confirmAll = true
                        }
                        .disabled(store.operation?.isRunning == true || store.outdatedArgsProblem != nil)
                    }
                    AppButton(L10n.t("检查更新"), role: .borderless, size: .small) {
                        Task { await store.refresh() }
                    }
                    .disabled(store.isRefreshing)
                }

                if store.outdatedPackages.isEmpty {
                    HStack(spacing: theme.spacing.item - 2) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.title3)
                            .foregroundStyle(theme.colors.success)
                        VStack(alignment: .leading, spacing: AppSpacing.xxs.rawValue / 2) {
                            Text(L10n.t("全部软件包均为最新版本"))
                                .font(theme.typography.callout.weight(.medium))
                            Text(store.lastRefresh.map { "上次检查：\(Fmt.relative($0))" } ?? "尚未检查")
                                .font(theme.typography.caption)
                                .foregroundStyle(theme.colors.labelSecondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, theme.spacing.compactItem)
                } else {
                    VStack(spacing: 0) {
                        ForEach(store.outdatedPackages.prefix(6)) { pkg in
                            HStack(spacing: theme.spacing.item - 2) {
                                PackageIconView(package: pkg, size: AppSpacing.xxxl.rawValue - 6)
                                Text(pkg.name)
                                    .font(theme.typography.callout.weight(.medium))
                                    .lineLimit(1)
                                Spacer(minLength: theme.spacing.compactItem)
                                Text(pkg.installedVersion)
                                    .font(theme.typography.caption.monospacedDigit())
                                    .foregroundStyle(theme.colors.labelSecondary)
                                Image(systemName: "arrow.right")
                                    .font(theme.typography.caption)
                                    .foregroundStyle(theme.colors.labelSecondary)
                                Text(pkg.latestVersion.isEmpty ? "最新" : pkg.latestVersion)
                                    .font(theme.typography.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(theme.colors.accent)
                                    .frame(minWidth: 60, alignment: .leading)
                                AppButton(L10n.t("升级"), role: .borderless, size: .small) {
                                    store.upgrade(pkg)
                                }
                                .disabled(store.operation?.isRunning == true)
                            }
                            .padding(.vertical, theme.spacing.compactItem - 2)
                            if pkg.id != store.outdatedPackages.prefix(6).last?.id {
                                Divider()
                            }
                        }
                    }
                    if store.outdatedCount > 6 {
                        Button("查看全部 \(store.outdatedCount) 个可更新软件包") {
                            store.selectedItem = .outdated
                        }
                        .buttonStyle(.link)
                        .font(theme.typography.callout)
                    }
                }
            }
        }
    }

    // MARK: Environment

    private var environmentCard: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.spacing.compactItem + 2) {
                HStack {
                    Label(L10n.t("Homebrew 环境"), systemImage: "terminal")
                        .font(theme.typography.headline)
                    Spacer()
                    HStack(spacing: AppSpacing.xxs.rawValue) {
                        Circle()
                            .fill(store.isBrewAvailable ? theme.colors.success : theme.colors.destructive)
                            .frame(width: theme.spacing.compactItem - 2, height: theme.spacing.compactItem - 2)
                        TagLabel(
                            text: store.isBrewAvailable ? "已连接" : "未找到",
                            color: store.isBrewAvailable ? theme.colors.success : theme.colors.destructive
                        )
                    }
                }
                infoRow("版本", store.brewVersion.isEmpty ? "—" : store.brewVersion)
                infoRow("安装路径", store.brewPath ?? "—", monospaced: true)
                infoRow("安装前缀", store.brewPrefix.isEmpty ? "—" : store.brewPrefix, monospaced: true)
                infoRow("处理器", architecture)
                infoRow("Taps", "\(store.taps.count) 个软件源")
                infoRow("brew update", store.settings.lastBrewUpdate.map { Fmt.relative($0) } ?? "尚未执行")
            }
        }
    }

    private var architecture: String {
        #if arch(arm64)
        return "Apple Silicon (arm64)"
        #else
        return "Intel (x86_64)"
        #endif
    }

    private func infoRow(_ label: String, _ value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.compactItem) {
            Text(label)
                .font(theme.typography.caption)
                .foregroundStyle(theme.colors.labelSecondary)
                .frame(width: AppSpacing.xxxl.rawValue + AppSpacing.md.rawValue, alignment: .leading)
            Text(value)
                .font(monospaced ? theme.typography.caption.monospaced() : theme.typography.caption)
                .foregroundStyle(theme.colors.labelPrimary)
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
    }

    // MARK: Favorites

    private var favoritePackages: [BrewPackage] {
        (store.formulae + store.casks).filter { store.isFavorite($0) }
    }

    private var favoritesCard: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.spacing.compactItem + 2) {
                Label(L10n.t("我的收藏"), systemImage: "star.fill")
                    .font(theme.typography.headline)
                    .foregroundStyle(theme.colors.labelPrimary)
                if favoritePackages.isEmpty {
                    Text(L10n.t("还没有收藏的软件包。在 Formula 或 Cask 列表中点击星标即可收藏常用软件。"))
                        .font(theme.typography.callout)
                        .foregroundStyle(theme.colors.labelSecondary)
                        .padding(.vertical, theme.spacing.compactItem)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 180), spacing: theme.spacing.compactItem)],
                        alignment: .leading,
                        spacing: theme.spacing.compactItem
                    ) {
                        ForEach(favoritePackages) { pkg in
                            Button {
                                store.selectedItem = pkg.isCask ? .casks : .formulae
                            } label: {
                                HStack(spacing: theme.spacing.compactItem) {
                                    PackageIconView(package: pkg, size: theme.spacing.screenEdge + 4)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(pkg.name)
                                            .font(theme.typography.callout.weight(.medium))
                                            .lineLimit(1)
                                        Text(pkg.outdated ? "可更新至 \(pkg.latestVersion)" : pkg.installedVersion)
                                            .font(theme.typography.caption)
                                            .foregroundStyle(pkg.outdated ? theme.colors.accent : theme.colors.labelSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(theme.spacing.compactItem)
                                .background(
                                    RoundedRectangle(cornerRadius: theme.button.cornerRadius, style: .continuous)
                                        .fill(theme.colors.fillPrimary)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: Quick actions

    private var quickActionsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.spacing.compactItem + 2) {
                Label(L10n.t("快捷操作"), systemImage: "bolt.fill")
                    .font(theme.typography.headline)
                LazyVGrid(
                    columns: [GridItem(.flexible()), GridItem(.flexible())],
                    spacing: theme.spacing.compactItem
                ) {
                    quickButton("刷新列表", "arrow.clockwise") {
                        Task { await store.refresh() }
                    }
                    quickButton("更新 Homebrew", "arrow.down.circle") {
                        store.updateHomebrew()
                    }
                    quickButton("brew doctor", "stethoscope") {
                        store.selectedItem = .maintenance
                    }
                    quickButton("清理旧版本", "trash") {
                        store.selectedItem = .maintenance
                    }
                }
            }
        }
    }

    private func quickButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        AppButton(title, systemImage: icon, role: .borderless, size: .small, action: action)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct StatCard: View {
    let title: String
    let value: String
    let subtitle: String
    let icon: String
    let color: Color
    let action: () -> Void
    @Environment(\.appTheme) private var theme

    var body: some View {
        Button(action: action) {
            Card(padding: theme.spacing.item + 2) {
                VStack(alignment: .leading, spacing: theme.spacing.compactItem) {
                    HStack {
                        Text(title)
                            .font(theme.typography.caption.weight(.medium))
                            .foregroundStyle(theme.colors.labelSecondary)
                        Spacer()
                        Image(systemName: icon)
                            .font(theme.typography.caption.weight(.semibold))
                            .foregroundStyle(color)
                            .frame(width: AppSpacing.xxxl.rawValue - 6, height: AppSpacing.xxxl.rawValue - 6)
                            .background(
                                RoundedRectangle(cornerRadius: theme.button.cornerRadius, style: .continuous)
                                    .fill(color.opacity(theme.opacity.pressedSecondary))
                            )
                    }
                    Text(value)
                        .font(.system(size: AppSpacing.huge.rawValue - 12, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.colors.labelPrimary)
                    Text(subtitle)
                        .font(theme.typography.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
