import SwiftUI
import BrewTeaCore

struct OutdatedView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject var store: BrewStore
    @State private var selection: Set<String> = []
    @State private var confirmAll = false
    @State private var confirmSelected = false
    @State private var detailID: String?
    @State private var confirmRestoreFailed = false

    private var packages: [BrewPackage] { store.outdatedPackages }
    private var selectedPackages: [BrewPackage] { packages.filter { selection.contains($0.id) } }
    private var isBusy: Bool { store.operation?.isRunning == true }

    private var subtitle: String {
        var parts: [String] = []
        if store.outdatedCount == 0 {
            parts.append("所有软件包均为最新版本")
        } else {
            let formulae = packages.filter { !$0.isCask }.count
            let casks = packages.filter(\.isCask).count
            var detail: [String] = []
            if formulae > 0 { detail.append("\(formulae) 个 Formula") }
            if casks > 0 { detail.append("\(casks) 个 Cask") }
            parts.append("共 \(store.outdatedCount) 个可更新（\(detail.joined(separator: "、"))）")
        }
        if let cached = store.snapshotCacheDate {
            parts.append("显示缓存（\(Fmt.relative(cached))），正在后台刷新…")
        } else if let last = store.lastRefresh {
            parts.append("上次检查：\(Fmt.relative(last))")
        }
        if let brewUpdated = store.settings.lastBrewUpdate {
            parts.append("上次 brew update：\(Fmt.relative(brewUpdated))")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: L10n.t("可更新"), subtitle: subtitle) {
                HStack(spacing: theme.spacing.compactItem) {
                    AppButton(
                        "升级所选\(selection.isEmpty ? "" : "（\(selection.count)）")",
                        systemImage: "checkmark.circle",
                        role: .secondary,
                        size: .small
                    ) {
                        confirmSelected = true
                    }
                    .disabled(selection.isEmpty || isBusy)

                    AppButton(L10n.t("全部升级"), systemImage: "arrow.up.circle.fill", role: .prominent, size: .small) {
                        confirmAll = true
                    }
                    .disabled(packages.isEmpty || isBusy)

                    Menu {
                        Button {
                            Task { await store.refresh() }
                        } label: {
                            Label(L10n.t("检查更新"), systemImage: "arrow.clockwise")
                        }
                        .disabled(store.isRefreshing || isBusy)
                        Button {
                            store.updateHomebrewAndCheck()
                        } label: {
                            Label(L10n.t("更新 Homebrew 并检查更新"), systemImage: "arrow.down.circle")
                        }
                        .disabled(store.isRefreshing || isBusy)
                    } label: {
                        HStack(spacing: AppSpacing.xxs.rawValue + 1) {
                            Image(systemName: "ellipsis.circle")
                            Text(L10n.t("更多"))
                        }
                        .font(theme.typography.body.weight(.medium))
                        .lineLimit(1)
                        .foregroundStyle(theme.colors.labelPrimary)
                        .padding(.horizontal, theme.spacing.compactItem * 1.5)
                        .padding(.vertical, theme.spacing.compactItem * 0.75)
                        .background(Capsule(style: .continuous).fill(theme.colors.backgroundSecondary))
                        .overlay(Capsule(style: .continuous).strokeBorder(theme.colors.separator.opacity(theme.opacity.subtleFill), lineWidth: theme.border.hairline))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(store.isRefreshing || isBusy)
                    .help(L10n.t("检查更新、更新 Homebrew 并检查更新"))
                    .accessibilityLabel(Text(L10n.t("更多操作")))
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            if let argsProblem = store.outdatedArgsProblem {
                ErrorBanner(text: "已跳过检查更新：\(argsProblem)", actionTitle: "前往设置") {
                    store.selectedItem = .settings
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 10)
            }
            if let failedSnapshot = store.failedUpgradeSnapshot {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(theme.colors.red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("上次升级未成功完成"))
                            .font(.callout.weight(.semibold))
                        Text("已保留升级前快照 \(failedSnapshot.fileName)，可一键恢复到升级前的软件包环境。")
                            .font(.caption)
                            .foregroundStyle(theme.colors.labelSecondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    Button(L10n.t("忽略")) {
                        store.dismissFailedUpgradeSnapshot()
                    }
                    .controlSize(.small)
                    Button(L10n.t("从快照恢复")) {
                        confirmRestoreFailed = true
                    }
                    .buttonStyle(GlassProminentButtonStyle(tint: theme.colors.red))
                    .controlSize(.small)
                    .disabled(isBusy)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.colors.red.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.colors.red.opacity(0.18), lineWidth: 1))
                .padding(.horizontal, 24)
                .padding(.bottom, 10)
            }
            content
        }
        .confirmationDialog(
            L10n.t("从升级前快照恢复环境？"),
            isPresented: $confirmRestoreFailed,
            titleVisibility: .visible
        ) {
            Button(L10n.t("恢复环境"), role: .destructive) {
                store.restoreFailedUpgradeSnapshot()
            }
            Button(L10n.t("取消"), role: .cancel) {}
        } message: {
            if let snapshot = store.failedUpgradeSnapshot {
                Text("将执行 brew bundle install --file=\(snapshot.fileName) --force-cleanup：安装快照中缺失的软件包，并移除快照之外当前已安装的软件包。")
            }
        }
        .onChange(of: packages.map(\.id)) { _, ids in
            selection = selection.intersection(Set(ids))
        }
        .sheet(item: Binding(
            get: { detailID.map { DetailSelection(id: $0) } },
            set: { detailID = $0?.id }
        )) { item in
            PackageDetailView(packageID: item.id)
                .environmentObject(store)
        }
        .upgradeAllConfirmation(count: packages.count, isPresented: $confirmAll) {
            selection.removeAll()
            store.upgradeAllOutdated()
        }
        .confirmationDialog(
            "升级所选的 \(selectedPackages.count) 个软件包？",
            isPresented: $confirmSelected,
            titleVisibility: .visible
        ) {
            Button(L10n.t("开始升级")) {
                let targets = selectedPackages
                selection.removeAll()
                store.upgradeSelected(targets)
            }
            Button(L10n.t("取消"), role: .cancel) {}
        } message: {
            Text(selectedPackages.map(\.name).joined(separator: "、"))
        }
    }

    @ViewBuilder
    private var content: some View {
        if packages.isEmpty {
            if store.isRefreshing && !store.hasLoadedOnce {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(L10n.t("正在检查更新…")).font(.callout).foregroundStyle(theme.colors.labelSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                EmptyStateView(
                    icon: "checkmark.seal.fill",
                    title: L10n.t("所有软件包均为最新版本"),
                    message: L10n.t("没有发现可用的更新。点击「检查更新」可重新运行 brew outdated 获取最新状态。"),
                    actionTitle: "检查更新",
                    action: { Task { await store.refresh() } }
                )
            }
        } else {
            ScrollView {
                Panel {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        let formulae = packages.filter { !$0.isCask }
                        let casks = packages.filter(\.isCask)
                        if !formulae.isEmpty {
                            Section {
                                ForEach(Array(formulae.enumerated()), id: \.element.id) { index, pkg in
                                    outdatedRow(pkg)
                                    if index < formulae.count - 1 {
                                        rowDivider
                                    }
                                }
                            } header: {
                                sectionHeader("Formula", count: formulae.count)
                            }
                        }
                        if !casks.isEmpty {
                            Section {
                                ForEach(Array(casks.enumerated()), id: \.element.id) { index, pkg in
                                    outdatedRow(pkg)
                                    if index < casks.count - 1 {
                                        rowDivider
                                    }
                                }
                            } header: {
                                sectionHeader("Cask", count: casks.count)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }
        }
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.06))
            .frame(height: 1)
            .padding(.leading, 68)
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.colors.labelSecondary)
            Text("\(count)")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(theme.colors.labelSecondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func outdatedRow(_ pkg: BrewPackage) -> some View {
        let isSelected = selection.contains(pkg.id)
        return HStack(spacing: 12) {
            Toggle("", isOn: Binding(
                get: { selection.contains(pkg.id) },
                set: { newValue in
                    if newValue { selection.insert(pkg.id) } else { selection.remove(pkg.id) }
                }
            ))
            .labelsHidden()
            .toggleStyle(.checkbox)
            .disabled(isBusy)
            .accessibilityLabel("选择 \(pkg.name)")

            PackageIconView(package: pkg, size: 32)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(pkg.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    if store.isFavorite(pkg) {
                        Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(theme.colors.accent)
                    }
                }
                Text(pkg.desc.isEmpty ? "暂无描述" : pkg.desc)
                    .font(.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Text(pkg.installedVersion)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(theme.colors.labelSecondary)
                    .strikethrough(true, color: .secondary.opacity(0.6))
                Image(systemName: "arrow.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(theme.colors.labelTertiary)
                Text(pkg.latestVersion)
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.colors.accent)
            }
            .frame(width: 180, alignment: .trailing)

            Button(L10n.t("升级")) {
                store.upgrade(pkg)
            }
            .buttonStyle(GlassButtonStyle())
            .controlSize(.small)
            .disabled(isBusy)
            .frame(width: 70)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(isSelected ? theme.colors.accent.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { detailID = pkg.id }
        .focusable()
        .onKeyPress(.return) {
            detailID = pkg.id
            return .handled
        }
        .accessibilityAction(named: Text(L10n.t("查看详情"))) { detailID = pkg.id }
    }
}
