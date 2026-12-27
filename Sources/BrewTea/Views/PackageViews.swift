import SwiftUI
import AppKit
import BrewTeaCore

// MARK: - Package list

struct PackageListView: View {
    @Environment(\.appTheme) private var theme
    let isCask: Bool

    @EnvironmentObject var store: BrewStore
    @State private var searchText = ""
    @State private var onlyOutdated = false
    @State private var onlyFavorites = false
    @State private var onlyAsDependency = false
    @State private var sort: PackageSort = .name
    @State private var detailPackageID: String?
    @State private var pendingUninstall: BrewPackage?
    @State private var selection: Set<String> = []
    @State private var confirmBatchUninstall = false
    @State private var confirmBatchUpgrade = false

    enum PackageSort: String, CaseIterable, Identifiable {
        case name = "名称 A→Z"
        case nameDescending = "名称 Z→A"
        case installedNewest = "最近安装"
        case outdatedFirst = "可更新优先"

        var id: String { rawValue }
    }

    private var allPackages: [BrewPackage] {
        isCask ? store.casks : store.formulae
    }

    private var filteredPackages: [BrewPackage] {
        var list = allPackages
        if onlyOutdated { list = list.filter(\.isOutdated) }
        if onlyFavorites { list = list.filter { store.isFavorite($0) } }
        if onlyAsDependency && !isCask { list = list.filter { !$0.installedOnRequest } }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !query.isEmpty {
            list = list.filter {
                $0.name.lowercased().contains(query)
                    || $0.desc.lowercased().contains(query)
                    || $0.installedVersion.lowercased().contains(query)
            }
        }
        switch sort {
        case .name:
            list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .nameDescending:
            list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedDescending }
        case .installedNewest:
            list.sort { ($0.installedAt ?? .distantPast) > ($1.installedAt ?? .distantPast) }
        case .outdatedFirst:
            list.sort { lhs, rhs in
                if lhs.isOutdated != rhs.isOutdated { return lhs.isOutdated }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
        return list
    }

    private var title: String { isCask ? "已安装 Cask" : "已安装 Formula" }
    private var subtitle: String {
        let total = allPackages.count
        let outdated = allPackages.filter(\.isOutdated).count
        if total == 0 { return isCask ? "使用 Homebrew 安装的图形界面应用" : "使用 Homebrew 安装的命令行软件包" }
        var text = "共 \(total) 个"
        if outdated > 0 { text += " · \(outdated) 个可更新" }
        if filteredPackages.count != total { text += " · 当前显示 \(filteredPackages.count) 个" }
        return text
    }

    private var isBusy: Bool { store.operation?.isRunning == true }
    private var selectedPackages: [BrewPackage] {
        allPackages.filter { selection.contains($0.id) }
    }
    private var batchPinnable: [BrewPackage] {
        selectedPackages.filter { !$0.isCask }
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: title, subtitle: subtitle)
            filterBar
            if !selection.isEmpty {
                batchBar
            }
            Divider()
            content
        }
        .onChange(of: allPackages.map(\.id)) { _, ids in
            selection = selection.intersection(Set(ids))
        }
        .confirmationDialog(
            "卸载所选的 \(selectedPackages.count) 个软件包？",
            isPresented: $confirmBatchUninstall,
            titleVisibility: .visible
        ) {
            Button(L10n.t("卸载所选"), role: .destructive) {
                let targets = selectedPackages
                selection.removeAll()
                store.uninstallSelected(targets)
            }
            Button(L10n.t("取消"), role: .cancel) {}
        } message: {
            Text(selectedPackages.map(\.name).joined(separator: "、"))
        }
        .confirmationDialog(
            "升级所选的 \(selectedPackages.filter(\.isOutdated).count) 个可更新软件包？",
            isPresented: $confirmBatchUpgrade,
            titleVisibility: .visible
        ) {
            Button(L10n.t("开始升级")) {
                let targets = selectedPackages.filter(\.isOutdated)
                selection.removeAll()
                store.upgradeSelected(targets)
            }
            Button(L10n.t("取消"), role: .cancel) {}
        } message: {
            Text(selectedPackages.filter(\.isOutdated).map(\.name).joined(separator: "、"))
        }
        .sheet(item: Binding(
            get: { detailPackageID.map { DetailSelection(id: $0) } },
            set: { detailPackageID = $0?.id }
        )) { selection in
            PackageDetailView(packageID: selection.id)
                .environmentObject(store)
        }
        .confirmationDialog(
            "卸载 \(pendingUninstall?.name ?? "")？",
            isPresented: Binding(get: { pendingUninstall != nil }, set: { if !$0 { pendingUninstall = nil } }),
            titleVisibility: .visible,
            presenting: pendingUninstall
        ) { pkg in
            Button("卸载 \(pkg.name)", role: .destructive) {
                store.uninstall(pkg, zap: false)
                pendingUninstall = nil
            }
            if pkg.isCask {
                Button(L10n.t("卸载并删除配置（--zap）"), role: .destructive) {
                    store.uninstall(pkg, zap: true)
                    pendingUninstall = nil
                }
            }
            Button(L10n.t("取消"), role: .cancel) { pendingUninstall = nil }
        } message: { pkg in
            if pkg.isCask {
                var lines = ["将移除 Cask「\(pkg.name)」。"]
                let dependents = store.reverseDependents(of: pkg.name)
                if !dependents.isEmpty {
                    lines.append("它被 \(dependents.count) 个已安装包依赖：\(dependents.prefix(5).joined(separator: "、"))\(dependents.count > 5 ? " 等" : "")。")
                }
                if !pkg.zapPaths.isEmpty {
                    lines.append("--zap 还会额外删除 \(pkg.zapPaths.count) 个残留路径（可在详情页预览）。")
                }
                return Text(lines.joined(separator: "\n"))
            } else {
                var lines = ["将移除 Formula「\(pkg.name)」。"]
                let dependents = store.reverseDependents(of: pkg.name)
                if !dependents.isEmpty {
                    lines.append("它被 \(dependents.count) 个已安装包依赖：\(dependents.prefix(5).joined(separator: "、"))\(dependents.count > 5 ? " 等" : "")。")
                }
                lines.append("其依赖不会被自动移除，可使用「维护工具 → brew autoremove」清理。")
                return Text(lines.joined(separator: "\n"))
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            SearchField(placeholder: L10n.t("搜索名称、描述或版本…"), text: $searchText)
                .frame(maxWidth: 280)

            FilterChip(
                title: L10n.t("仅可更新"),
                icon: "arrow.triangle.2.circlepath",
                count: allPackages.filter(\.isOutdated).count,
                isOn: $onlyOutdated
            )
            FilterChip(
                title: L10n.t("仅收藏"),
                icon: "star.fill",
                count: allPackages.filter { store.isFavorite($0) }.count,
                isOn: $onlyFavorites
            )
            if !isCask {
                FilterChip(
                    title: L10n.t("仅作为依赖"),
                    icon: "link",
                    count: allPackages.filter { !$0.installedOnRequest }.count,
                    isOn: $onlyAsDependency
                )
                .help(L10n.t("只显示作为其他软件包依赖被自动安装的 Formula（不属于独立安装 leaves）"))
            }

            Spacer(minLength: 8)

            Menu {
                ForEach(PackageSort.allCases) { option in
                    Button {
                        sort = option
                    } label: {
                        if sort == option {
                            Label(option.rawValue, systemImage: "checkmark")
                        } else {
                            Text(option.rawValue)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(sort.rawValue)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(theme.colors.labelPrimary.opacity(0.75))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule(style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
                .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 14)
    }

    private var batchBar: some View {
        HStack(spacing: 8) {
            Text("已选 \(selectedPackages.count) 项")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.colors.labelSecondary)
            let upgradable = selectedPackages.filter(\.isOutdated)
            Button("升级所选（\(upgradable.count)）") {
                confirmBatchUpgrade = true
            }
            .controlSize(.small)
            .disabled(upgradable.isEmpty || isBusy)
            if !isCask {
                Button(L10n.t("固定")) {
                    store.pinAll(batchPinnable)
                    selection.removeAll()
                }
                .controlSize(.small)
                .disabled(batchPinnable.isEmpty || isBusy)
                Button(L10n.t("取消固定")) {
                    store.unpinAll(batchPinnable)
                    selection.removeAll()
                }
                .controlSize(.small)
                .disabled(batchPinnable.isEmpty || isBusy)
            }
            Button(L10n.t("卸载所选软件包…"), role: .destructive) {
                confirmBatchUninstall = true
            }
            .controlSize(.small)
            .disabled(isBusy)
            Spacer()
            Button(L10n.t("取消选择")) {
                selection.removeAll()
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var content: some View {
        if allPackages.isEmpty && store.isRefreshing {
            VStack(spacing: 10) {
                ProgressView()
                Text("正在读取已安装的 \(isCask ? "Cask" : "Formula")…")
                    .font(.callout)
                    .foregroundStyle(theme.colors.labelSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if allPackages.isEmpty {
            EmptyStateView(
                icon: isCask ? "macwindow.on.rectangle" : "shippingbox",
                title: isCask ? "还没有安装任何 Cask" : "还没有安装任何 Formula",
                message: isCask ? "Cask 用于管理图形界面应用。前往「发现软件包」搜索并安装你需要的应用。" : "Formula 用于管理命令行工具与库。前往「发现软件包」搜索并安装。",
                actionTitle: "发现软件包",
                action: { store.selectedItem = .discover }
            )
        } else if filteredPackages.isEmpty {
            EmptyStateView(
                icon: "line.3.horizontal.decrease.circle",
                title: L10n.t("没有符合条件的软件包"),
                message: L10n.t("尝试清空搜索关键词或关闭筛选条件。"),
                actionTitle: "清除筛选",
                action: {
                    searchText = ""
                    onlyOutdated = false
                    onlyFavorites = false
                    onlyAsDependency = false
                }
            )
        } else {
            let list = filteredPackages
            ScrollView {
                Panel {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { index, pkg in
                            PackageRow(
                                package: pkg,
                                isFavorite: store.isFavorite(pkg),
                                isBusy: isBusy,
                                isSelectable: true,
                                isSelected: selection.contains(pkg.id),
                                onToggleSelect: {
                                    if selection.contains(pkg.id) {
                                        selection.remove(pkg.id)
                                    } else {
                                        selection.insert(pkg.id)
                                    }
                                },
                                onTap: { detailPackageID = pkg.id },
                                onUpgrade: { store.upgrade(pkg) },
                                onUninstall: { pendingUninstall = pkg },
                                onTogglePin: { pkg.pinned ? store.unpin(pkg) : store.pin(pkg) },
                                onToggleFavorite: { store.toggleFavorite(pkg) }
                            )
                            if index < list.count - 1 {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.06))
                                    .frame(height: 1)
                                    .padding(.leading, 60)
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
}

struct DetailSelection: Identifiable {
    let id: String
}

// MARK: - Row

struct PackageRow: View {
    @Environment(\.appTheme) private var theme
    let package: BrewPackage
    let isFavorite: Bool
    let isBusy: Bool
    var isSelectable: Bool = false
    var isSelected: Bool = false
    var onToggleSelect: () -> Void = {}
    let onTap: () -> Void
    let onUpgrade: () -> Void
    let onUninstall: () -> Void
    let onTogglePin: () -> Void
    let onToggleFavorite: () -> Void

    @State private var hovered = false
    @FocusState private var isFocused: Bool

    private var rowAccessibilityLabel: String {
        var parts = [package.name]
        if !package.installedVersion.isEmpty { parts.append("版本 \(package.installedVersion)") }
        if package.isOutdated { parts.append("可更新至 \(package.latestVersion)") }
        if package.pinned { parts.append("已固定") }
        if isFavorite { parts.append("已收藏") }
        return parts.joined(separator: "，")
    }

    var body: some View {
        HStack(spacing: 12) {
            if isSelectable {
                Toggle("", isOn: Binding(
                    get: { isSelected },
                    set: { _ in onToggleSelect() }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(isBusy)
                .accessibilityLabel("选择 \(package.name)")
            }
            PackageIconView(package: package, size: 32)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(package.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    if isFavorite {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.colors.accent)
                    }
                    if package.pinned {
                        TagLabel(text: "已固定", color: .secondary, icon: "pin.fill")
                    }
                    if package.deprecated {
                        TagLabel(text: "已弃用", color: theme.colors.red, icon: "exclamationmark.triangle.fill")
                    }
                    if package.autoUpdates {
                        TagLabel(text: "自动更新", color: theme.colors.blue)
                    }
                }
                Text(package.desc.isEmpty ? "暂无描述" : package.desc)
                    .font(.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            versionColumn
                .frame(width: 180, alignment: .trailing)

            HStack(spacing: 6) {
                if package.isOutdated {
                    Button("升级", action: onUpgrade)
                        .buttonStyle(GlassProminentButtonStyle())
                        .controlSize(.small)
                        .disabled(isBusy)
                }
                Menu {
                    menuItems
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 15))
                        .foregroundStyle(theme.colors.labelSecondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(isBusy)
                .accessibilityLabel("更多操作：\(package.name)")
            }
            .frame(width: 92, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? theme.colors.accent.opacity(0.08) : (hovered ? Color.primary.opacity(0.04) : Color.clear))
                .padding(.horizontal, 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(theme.colors.accent.opacity(isFocused ? 0.65 : 0), lineWidth: 1.5)
                .padding(.horizontal, 6)
        )
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture(perform: onTap)
        .focusable()
        .focused($isFocused)
        .onKeyPress(.return) {
            onTap()
            return .handled
        }
        .onKeyPress(.space) {
            guard isSelectable && !isBusy else { return .ignored }
            onToggleSelect()
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(rowAccessibilityLabel))
        .accessibilityAction(named: Text(L10n.t("查看详情"))) { onTap() }
        .accessibilityAction(named: Text(isSelected ? "取消选择" : "选择")) {
            if isSelectable { onToggleSelect() }
        }
        .accessibilityAction(named: Text(package.pinned ? "取消固定" : "固定版本")) { onTogglePin() }
        .accessibilityAction(named: Text(L10n.t("卸载"))) { onUninstall() }
        .contextMenu { menuItems }
    }

    @ViewBuilder
    private var versionColumn: some View {
        if package.isOutdated {
            HStack(spacing: 5) {
                Text(package.installedVersion)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(theme.colors.labelSecondary)
                    .strikethrough(true, color: .secondary.opacity(0.6))
                    .lineLimit(1)
                Image(systemName: "arrow.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(theme.colors.labelTertiary)
                Text(package.latestVersion.isEmpty ? "最新" : package.latestVersion)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.colors.accent)
                    .lineLimit(1)
            }
        } else {
            Text(package.installedVersion.isEmpty ? "—" : package.installedVersion)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(theme.colors.labelSecondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var menuItems: some View {
        Button("查看详情", action: onTap)
        if package.isOutdated {
            Button("升级", action: onUpgrade)
        }
        Button(package.pinned ? "取消固定" : "固定版本", action: onTogglePin)
        Button(isFavorite ? "取消收藏" : "收藏", action: onToggleFavorite)
        if let url = URL(string: package.homepage), package.homepage.hasPrefix("http") {
            Button(L10n.t("打开主页")) { NSWorkspace.shared.open(url) }
        }
        if let path = package.displayAppPath, FileManager.default.fileExists(atPath: path) {
            Button(L10n.t("在 Finder 中显示")) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
        }
        Button(L10n.t("复制名称")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(package.name, forType: .string)
        }
        Divider()
        Button(L10n.t("卸载…"), role: .destructive, action: onUninstall)
    }
}

// MARK: - Detail sheet

struct PackageDetailView: View {
    @Environment(\.appTheme) private var theme
    let packageID: String

    @EnvironmentObject var store: BrewStore
    @Environment(\.dismiss) private var dismiss
    @State private var pendingUninstall: BrewPackage?
    @State private var depsTree: String?
    @State private var loadingDepsTree = false
    @State private var usesResult: [String]?
    @State private var usesError: String?
    @State private var loadingUses = false

    private var package: BrewPackage? { store.package(withID: packageID) }
    private var isBusy: Bool { store.operation?.isRunning == true }

    var body: some View {
        VStack(spacing: 0) {
            if let package {
                header(package)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if package.deprecated {
                            deprecationBanner(package)
                        }
                        infoGrid(package)
                        if !package.caveats.isEmpty {
                            caveatsSection(package)
                        }
                        dependenciesSection(package)
                        reverseDependenciesSection(package)
                        if package.isCask, !package.appPaths.isEmpty {
                            appPathSection(package)
                        }
                        if package.isCask, !package.zapPaths.isEmpty {
                            zapPreviewSection(package)
                        }
                    }
                    .padding(20)
                }
                Divider()
                footer(package)
            } else {
                EmptyStateView(icon: "questionmark.folder", title: L10n.t("软件包不可用"), message: L10n.t("该软件包可能已被卸载。"))
            }
        }
        .frame(width: 640, height: 580)
        .background(AppBackground())
        .confirmationDialog(
            "卸载 \(pendingUninstall?.name ?? "")？",
            isPresented: Binding(get: { pendingUninstall != nil }, set: { if !$0 { pendingUninstall = nil } }),
            titleVisibility: .visible,
            presenting: pendingUninstall
        ) { pkg in
            Button("卸载 \(pkg.name)", role: .destructive) {
                store.uninstall(pkg, zap: false)
                pendingUninstall = nil
                dismiss()
            }
            if pkg.isCask {
                Button(L10n.t("卸载并删除配置（--zap）"), role: .destructive) {
                    store.uninstall(pkg, zap: true)
                    pendingUninstall = nil
                    dismiss()
                }
            }
            Button(L10n.t("取消"), role: .cancel) { pendingUninstall = nil }
        } message: { pkg in
            var lines = ["卸载操作将在后台执行并显示日志。"]
            let dependents = store.reverseDependents(of: pkg.name)
            if !dependents.isEmpty {
                lines.append("被 \(dependents.count) 个已安装包依赖：\(dependents.prefix(6).joined(separator: "、"))\(dependents.count > 6 ? " 等" : "")。")
            }
            if pkg.isCask, !pkg.zapPaths.isEmpty {
                lines.append("使用 --zap 会额外删除详情中列出的 \(pkg.zapPaths.count) 个残留路径。")
            }
            return Text(lines.joined(separator: "\n"))
        }
    }

    private func header(_ package: BrewPackage) -> some View {
        HStack(alignment: .top, spacing: 14) {
            PackageIconView(package: package, size: 56)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(package.name)
                        .font(.system(size: 20, weight: .bold))
                    TagLabel(text: package.isCask ? "Cask" : "Formula", color: package.isCask ? theme.colors.blue : theme.colors.accent)
                    if store.isFavorite(package) {
                        Image(systemName: "star.fill").foregroundStyle(theme.colors.accent)
                    }
                }
                Text(package.desc.isEmpty ? "暂无描述" : package.desc)
                    .font(.callout)
                    .foregroundStyle(theme.colors.labelSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(20)
    }

    private func deprecationBanner(_ package: BrewPackage) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(theme.colors.red)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("此软件包已被标记为弃用"))
                    .font(.callout.weight(.semibold))
                if !package.deprecationReason.isEmpty {
                    Text(package.deprecationReason)
                        .font(.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                }
            }
            Spacer()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.colors.red.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.colors.red.opacity(0.20), lineWidth: 1))
    }

    private func infoGrid(_ package: BrewPackage) -> some View {
        Card {
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 12) {
                if package.installedVersions.count > 1 {
                    infoItem("已安装版本（\(package.installedVersions.count) 个）", package.installedVersions.joined(separator: "、"), monospaced: true)
                } else {
                    infoItem("已安装版本", package.installedVersion.isEmpty ? "—" : package.installedVersion, monospaced: true)
                }
                infoItem("最新版本", package.latestVersion.isEmpty ? "—" : package.latestVersion, monospaced: true, highlight: package.isOutdated)
                infoItem("安装类型", package.isCask ? "Cask（图形应用）" : "Formula（命令行）")
                infoItem("安装状态", package.isOutdated ? "可更新" : "已是最新", highlight: package.isOutdated)
                if !package.isCask {
                    infoItem(L10n.t("安装方式"), package.installedOnRequest ? L10n.t("独立安装（leaves）") : L10n.t("仅作为依赖"))
                }
                if let installedAt = package.installedAt {
                    infoItem("安装时间", Fmt.dateTime(installedAt))
                }
                if package.pinned {
                    infoItem("版本固定", "已固定，升级时跳过")
                }
                if package.autoUpdates {
                    infoItem("自动更新", "由应用自身管理更新")
                }
                if !package.fullName.isEmpty, package.fullName != package.name {
                    infoItem("完整名称", package.fullName, monospaced: true)
                }
            }
        }
    }

    private func infoItem(_ label: String, _ value: String, monospaced: Bool = false, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(theme.colors.labelSecondary)
            Text(value)
                .font(monospaced ? .callout.monospaced() : .callout)
                .foregroundStyle(highlight ? theme.colors.accent : .primary)
                .fontWeight(highlight ? .semibold : .regular)
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
        }
    }

    private func caveatsSection(_ package: BrewPackage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.t("注意事项（Caveats）"))
                .font(.headline)
            Text(package.caveats.trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        }
    }

    private func dependenciesSection(_ package: BrewPackage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("依赖（\(package.dependencies.count + package.caskDependencies.count)）")
                    .font(.headline)
                Spacer()
                if !package.isCask {
                    Button {
                        Task { await loadDepsTree(package) }
                    } label: {
                        HStack(spacing: 5) {
                            if loadingDepsTree {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "list.bullet.indent")
                            }
                            Text(L10n.t("依赖树"))
                        }
                    }
                    .controlSize(.regular)
                    .disabled(loadingDepsTree || isBusy)
                    .help(L10n.t("运行 brew deps --tree") + " \(package.name)")
                }
            }
            if package.dependencies.isEmpty && package.caskDependencies.isEmpty {
                Text(L10n.t("没有依赖。"))
                    .font(.callout)
                    .foregroundStyle(theme.colors.labelSecondary)
            } else {
                if !package.dependencies.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(package.dependencies, id: \.self) { dep in
                            depChip(dep)
                        }
                    }
                }
                if !package.caskDependencies.isEmpty {
                    Text("依赖的 Cask（\(package.caskDependencies.count)）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.colors.labelSecondary)
                    FlowLayout(spacing: 6) {
                        ForEach(package.caskDependencies, id: \.self) { dep in
                            depChip(dep)
                        }
                    }
                }
            }
            if let depsTree {
                Text(depsTree)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            }
        }
    }

    private func depChip(_ dep: String) -> some View {
        Text(dep)
            .font(.caption.monospaced())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.primary.opacity(0.07)))
    }

    private func loadDepsTree(_ package: BrewPackage) async {
        guard !loadingDepsTree else { return }
        loadingDepsTree = true
        depsTree = await store.loadDependencyTree(for: package.name)
        loadingDepsTree = false
    }

    private func reverseDependenciesSection(_ package: BrewPackage) -> some View {
        let local = store.reverseDependents(of: package.name)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.t("被依赖情况"))
                    .font(.headline)
                Spacer()
                Button {
                    Task { await loadUses(package) }
                } label: {
                    HStack(spacing: 5) {
                        if loadingUses {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.triangle.branch")
                        }
                        Text(L10n.t("用 brew uses --installed 验证"))
                    }
                }
                .controlSize(.regular)
                .disabled(loadingUses || isBusy)
                .help(L10n.t("运行 brew uses --installed 验证被依赖情况"))
            }
            if local.isEmpty {
                Text(L10n.t("没有被其他已安装软件包依赖。"))
                    .font(.callout)
                    .foregroundStyle(theme.colors.labelSecondary)
            } else {
                Text("被 \(local.count) 个已安装包依赖：")
                    .font(.callout)
                    .foregroundStyle(theme.colors.labelSecondary)
                FlowLayout(spacing: 6) {
                    ForEach(local, id: \.self) { name in
                        depChip(name)
                    }
                }
            }
            if let usesError {
                Text(usesError)
                    .font(.caption)
                    .foregroundStyle(theme.colors.red)
                    .textSelection(.enabled)
            }
            if let usesResult {
                if usesResult.isEmpty {
                    Text(L10n.t("brew uses --installed 未返回依赖该软件包的已安装 Formula。"))
                        .font(.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                } else {
                    Text("brew uses --installed（\(usesResult.count)）：")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.colors.labelSecondary)
                    FlowLayout(spacing: 6) {
                        ForEach(usesResult, id: \.self) { name in
                            depChip(name)
                        }
                    }
                }
            }
        }
    }

    private func loadUses(_ package: BrewPackage) async {
        guard !loadingUses else { return }
        loadingUses = true
        usesError = nil
        switch await store.loadUsesInstalled(for: package.name) {
        case .success(let names):
            usesResult = names
        case .failure(let error):
            usesError = "查询失败：\(error.localizedDescription)"
        }
        loadingUses = false
    }

    private func zapPreviewSection(_ package: BrewPackage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("卸载残留预览（--zap 将额外删除以下路径）"))
                .font(.headline)
            Text("普通卸载只移除应用本身；使用 --zap 时，Homebrew 还会删除以下 \(package.zapPaths.count) 个配置、缓存或支持文件路径。")
                .font(.caption)
                .foregroundStyle(theme.colors.labelSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(package.zapPaths, id: \.self) { path in
                let exists = FileManager.default.fileExists(atPath: path)
                HStack(spacing: 8) {
                    Image(systemName: exists ? "trash" : "minus.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(exists ? theme.colors.red : theme.colors.labelSecondary)
                    Text(path)
                        .font(.caption.monospaced())
                        .foregroundStyle(exists ? theme.colors.labelPrimary : theme.colors.labelSecondary)
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Text(exists ? "存在" : "不存在")
                        .font(.caption2)
                        .foregroundStyle(theme.colors.labelSecondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
            }
        }
    }

    private func appPathSection(_ package: BrewPackage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("应用位置"))
                .font(.headline)
            ForEach(package.appPaths, id: \.self) { path in
                HStack(spacing: 8) {
                    Image(systemName: "app.badge")
                        .foregroundStyle(theme.colors.blue)
                    Text(path)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    if FileManager.default.fileExists(atPath: path) {
                        Button(L10n.t("在 Finder 中显示")) {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                        }
                        .controlSize(.small)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
            }
        }
    }

    private func footer(_ package: BrewPackage) -> some View {
        HStack(spacing: 10) {
            if let url = URL(string: package.homepage), package.homepage.hasPrefix("http") {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label(L10n.t("主页"), systemImage: "safari")
                }
            }
            Button {
                store.toggleFavorite(package)
            } label: {
                Label(store.isFavorite(package) ? "取消收藏" : "收藏", systemImage: store.isFavorite(package) ? "star.fill" : "star")
            }
            Button {
                package.pinned ? store.unpin(package) : store.pin(package)
            } label: {
                Label(package.pinned ? "取消固定" : "固定版本", systemImage: package.pinned ? "pin.slash" : "pin")
            }
            .disabled(isBusy)
            Spacer()
            Button(role: .destructive) {
                pendingUninstall = package
            } label: {
                Label(L10n.t("卸载…"), systemImage: "trash")
            }
            .buttonStyle(GlassButtonStyle(tint: theme.colors.red))
            .disabled(isBusy)
            if package.isOutdated {
                Button {
                    store.upgrade(package)
                } label: {
                    Label("升级到 \(package.latestVersion)", systemImage: "arrow.up.circle.fill")
                }
                .buttonStyle(GlassProminentButtonStyle())
                .disabled(isBusy)
            }
            AppButton(L10n.t("完成"), systemImage: "checkmark", role: .secondary) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            .help(L10n.t("关闭详情 (Esc)"))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

// MARK: - Flow layout (wrapping chips)

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var totalWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if rowWidth > 0 && rowWidth + spacing + size.width > maxWidth {
                totalHeight += rowHeight + spacing
                totalWidth = max(totalWidth, rowWidth)
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth += (rowWidth > 0 ? spacing : 0) + size.width
                rowHeight = max(rowHeight, size.height)
            }
        }
        totalHeight += rowHeight
        totalWidth = max(totalWidth, rowWidth)
        return CGSize(width: totalWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.minX + maxWidth {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
