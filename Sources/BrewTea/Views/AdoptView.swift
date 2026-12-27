import SwiftUI
import AppKit
import BrewTeaCore

struct AdoptView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject var store: BrewStore
    @State private var query = ""
    @State private var category: AdoptionCategory?
    @State private var showUnmatched = false
    @State private var selected: Set<String> = []
    @State private var pendingAdoption: AdoptRequest?

    private var result: AdoptionScanResult { store.adoptResult }
    private var isBusy: Bool { store.operation?.isRunning == true }

    private var batchCandidates: [AdoptableApp] {
        result.candidates.filter { $0.kind == .sameVersion && selected.contains($0.id) }
    }

    private var filteredApps: [AdoptableApp] {
        let list = result.candidates(in: category)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return list }
        return list.filter {
            $0.name.lowercased().contains(q)
                || $0.token.lowercased().contains(q)
                || $0.caskName.lowercased().contains(q)
                || $0.caskDesc.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: L10n.t("可纳入管理的应用"), subtitle: L10n.t("扫描已安装的应用，把匹配的 Cask 纳入 Homebrew 管理")) {
                HStack(spacing: 8) {
                    Button {
                        let apps = batchCandidates
                        guard !apps.isEmpty else { return }
                        pendingAdoption = AdoptRequest(apps: apps, isBatch: true)
                    } label: {
                        Label("批量纳入所选\(selected.isEmpty ? "" : "（\(batchCandidates.count)）")", systemImage: "checkmark.circle")
                    }
                    .disabled(batchCandidates.isEmpty || isBusy || store.isScanningAdoptable)
                    .help(L10n.t("仅同版本的 Cask 支持批量纳入管理"))

                    Button {
                        Task { await store.scanAdoptableApps() }
                    } label: {
                        HStack(spacing: 6) {
                            if store.isScanningAdoptable {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text(store.isScanningAdoptable ? "扫描中…" : "重新扫描")
                        }
                    }
                    .disabled(store.isScanningAdoptable || isBusy)
                }
            }
            toolbar
            content
        }
        .task {
            if !store.hasScannedAdoptable {
                await store.scanAdoptableApps()
            }
        }
        .onChange(of: result.candidates.map(\.id)) { _, ids in
            selected = selected.intersection(Set(ids))
        }
        .sheet(item: $pendingAdoption) { request in
            AdoptConfirmSheet(request: request, targetDir: targetAppDir)
                .environmentObject(store)
        }
    }

    private var targetAppDir: String {
        let custom = store.settings.caskAppDir.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? "/Applications" : custom
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 8) {
            SearchField(placeholder: L10n.t("搜索应用或 Cask"), text: $query)
                .frame(maxWidth: 300)

            FilterChip(
                title: L10n.t("全部"),
                count: result.candidates.count,
                isOn: Binding(get: { category == nil }, set: { if !$0 { category = nil } })
            )
            FilterChip(
                title: L10n.t("可纳入管理"),
                count: result.count(for: .adoptable),
                isOn: Binding(get: { category == .adoptable }, set: { category = $0 ? .adoptable : nil }),
                tint: theme.colors.green
            )
            FilterChip(
                title: L10n.t("版本不同"),
                count: result.count(for: .versionDifference),
                isOn: Binding(get: { category == .versionDifference }, set: { category = $0 ? .versionDifference : nil }),
                tint: theme.colors.accent
            )
            FilterChip(
                title: L10n.t("匹配不确定"),
                count: result.count(for: .uncertain),
                isOn: Binding(get: { category == .uncertain }, set: { category = $0 ? .uncertain : nil }),
                tint: Color.secondary
            )
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 14)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if store.isScanningAdoptable && !store.hasScannedAdoptable {
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text(L10n.t("正在扫描已安装的应用与 Cask…"))
                    .font(.callout)
                    .foregroundStyle(theme.colors.labelSecondary)
                Text(store.adoptScanProgress ?? "会读取 /Applications 与 Homebrew 本地缓存，并对候选 Cask 验证应用文件。")
                    .font(.caption)
                    .foregroundStyle(theme.colors.labelTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = store.adoptScanError, store.adoptableApps.isEmpty {
            EmptyStateView(
                icon: "exclamationmark.triangle",
                title: L10n.t("扫描失败"),
                message: error,
                actionTitle: "重试",
                action: { Task { await store.scanAdoptableApps() } }
            )
        } else if result.candidates.isEmpty {
            EmptyStateView(
                icon: "shippingbox.and.arrow.backward",
                title: L10n.t("没有可纳入管理的应用"),
                message: L10n.t("当前扫描到的应用中，没有与 Homebrew Cask 匹配且尚未被管理的应用。安装新应用后可以重新扫描。"),
                actionTitle: "重新扫描",
                action: { Task { await store.scanAdoptableApps() } }
            )
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if let error = store.adoptScanError {
                        ErrorBanner(text: error, onDismiss: { store.adoptScanError = nil })
                    }
                    if store.isScanningAdoptable, let progress = store.adoptScanProgress {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(progress)
                                .font(.caption)
                                .foregroundStyle(theme.colors.labelSecondary)
                        }
                        .padding(.horizontal, 4)
                    }
                    if filteredApps.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                                .font(.system(size: 24))
                                .foregroundStyle(theme.colors.labelTertiary)
                            Text(L10n.t("没有符合条件的应用"))
                                .font(.callout.weight(.medium))
                            Text(L10n.t("尝试清空搜索关键词或切换其他分类。"))
                                .font(.caption)
                                .foregroundStyle(theme.colors.labelSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    } else {
                        ForEach(filteredApps) { app in
                            AdoptableAppCard(
                                app: app,
                                isBusy: isBusy,
                                isSelected: selected.contains(app.id),
                                onToggleSelection: {
                                    if selected.contains(app.id) {
                                        selected.remove(app.id)
                                    } else {
                                        selected.insert(app.id)
                                    }
                                }
                            ) {
                                pendingAdoption = AdoptRequest(apps: [app], isBatch: false)
                            }
                        }
                    }
                    footer
                        .padding(.top, 6)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
            }
        }
    }

    // MARK: Footer

    private var summaryLine: String {
        var text = "已由 Homebrew 管理：\(result.homebrewManagedCount) 个 · 由 App Store 管理：\(result.appStoreApps.count) 个"
        if !result.appStoreApps.isEmpty {
            let names = result.appStoreApps.prefix(6).joined(separator: "、")
            let suffix = result.appStoreApps.count > 6 ? " 等" : ""
            text += "（\(names)\(suffix)）"
        }
        return text
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle()
                .fill(Color.primary.opacity(0.07))
                .frame(height: 1)
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: "checkmark.seal")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.colors.labelSecondary)
                Text(summaryLine)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.colors.labelSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            if !result.unmatchedApps.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) { showUnmatched.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .rotationEffect(.degrees(showUnmatched ? 90 : 0))
                            Text("没有匹配 Cask 的应用：\(result.unmatchedApps.count)")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(theme.colors.labelSecondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showUnmatched {
                        FlowLayout(spacing: 6) {
                            ForEach(result.unmatchedApps, id: \.self) { name in
                                Text(name)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(theme.colors.labelSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.05)))
                            }
                        }
                        .padding(.top, 8)
                        .padding(.leading, 15)
                    }
                }
            }
        }
    }
}

private struct AdoptRequest: Identifiable {
    let id = UUID()
    let apps: [AdoptableApp]
    let isBatch: Bool
}

private struct AdoptConfirmSheet: View {
    @Environment(\.appTheme) private var theme
    let request: AdoptRequest
    let targetDir: String

    @EnvironmentObject var store: BrewStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmedUncertain = false

    private var hasUncertain: Bool {
        request.apps.contains { $0.kind == .uncertain }
    }

    private var canAdopt: Bool {
        !hasUncertain || confirmedUncertain
    }

    private var command: String {
        if request.apps.count > 1 {
            return BrewCommands.format(BrewCommands.adoptCasks(tokens: request.apps.map(\.token)))
        }
        return BrewCommands.format(BrewCommands.adoptCask(token: request.apps[0].token))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(request.isBatch ? "批量纳入 \(request.apps.count) 个应用" : "纳入管理「\(request.apps[0].name)」", systemImage: "shippingbox.and.arrow.backward")
                    .font(.title3.weight(.bold))
                Spacer()
                Button(L10n.t("取消")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            Text(L10n.t("将执行 Homebrew 的 adopt 安装：把已存在的应用登记为 Cask 管理，不会删除应用本身。请确认以下信息："))
                .font(.callout)
                .foregroundStyle(theme.colors.labelSecondary)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(request.apps) { app in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text(app.name)
                                    .font(.callout.weight(.semibold))
                                TagLabel(text: app.category.title, color: app.kind == .uncertain ? .secondary : theme.colors.accent)
                                Spacer()
                            }
                            detailLine("已安装版本", app.installedVersion.isEmpty ? "未知" : app.installedVersion, monospaced: true)
                            detailLine("Cask 版本", app.caskVersion.isEmpty ? "未知" : app.caskVersion, monospaced: true)
                            detailLine("应用路径", app.path, monospaced: true)
                            detailLine("目标目录", targetDir, monospaced: true)
                            detailLine("Cask Token", app.token, monospaced: true)
                            if app.kind == .uncertain || app.kind == .versionMismatch {
                                Text(app.explanation)
                                    .font(.caption)
                                    .foregroundStyle(theme.colors.labelSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
                    }
                }
            }
            .frame(maxHeight: 280)

            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.t("将执行的命令"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.colors.labelSecondary)
                Text(command)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
            }

            if hasUncertain || request.apps.contains(where: { $0.kind == .versionMismatch }) {
                ErrorBanner(text: hasUncertain
                    ? "包含匹配不确定的应用（仅按名称推测），请先确认是同一款应用后再纳入管理。"
                    : "包含版本不同的应用，Homebrew 可能会重新下载或要求确认版本。")
            }

            if hasUncertain {
                Toggle("我已确认这些应用与对应 Cask 是同一款应用，并了解纳入管理的后果", isOn: $confirmedUncertain)
                    .toggleStyle(.checkbox)
                    .font(.callout)
            }

            HStack {
                Spacer()
                Button(L10n.t("取消")) { dismiss() }
                AppButton(request.isBatch ? "确认批量纳入" : "确认纳入管理", role: .secondary, size: .small) {
                    let apps = request.apps
                    dismiss()
                    if request.isBatch {
                        store.adoptBatch(apps)
                    } else if let app = apps.first {
                        store.adopt(app)
                    }
                }
                .disabled(!canAdopt)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
        .background(AppBackground())
    }

    private func detailLine(_ label: String, _ value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(theme.colors.labelSecondary)
                .frame(width: 78, alignment: .leading)
            Text(value)
                .font(monospaced ? .caption.monospaced() : .caption)
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
    }
}

private struct AdoptableAppCard: View {
    @Environment(\.appTheme) private var theme
    let app: AdoptableApp
    let isBusy: Bool
    let isSelected: Bool
    let onToggleSelection: () -> Void
    let onAdopt: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    private var statusColor: Color {
        switch app.category {
        case .adoptable: return theme.colors.green
        case .versionDifference: return theme.colors.accent
        case .uncertain: return Color.secondary
        }
    }

    private var statusIcon: String {
        switch app.category {
        case .adoptable: return "checkmark.circle.fill"
        case .versionDifference: return "arrow.triangle.2.circlepath"
        case .uncertain: return "questionmark.circle.fill"
        }
    }

    private var caskLine: String {
        app.caskDesc.isEmpty ? app.caskName : "\(app.caskName) · \(app.caskDesc)"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if app.kind == .sameVersion {
                Toggle("", isOn: Binding(
                    get: { isSelected },
                    set: { _ in onToggleSelection() }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(isBusy)
                .padding(.top, 2)
                .help(L10n.t("勾选后可与其他同版本应用批量纳入管理"))
                .accessibilityLabel("选择 \(app.name) 用于批量纳入")
            } else {
                Color.clear.frame(width: 14, height: 1)
            }
            iconView
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .center, spacing: 8) {
                    Text(app.name)
                        .font(.system(size: 14.5, weight: .semibold))
                        .lineLimit(1)
                    Text(app.installedVersion.isEmpty ? "未知版本" : app.installedVersion)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(theme.colors.labelSecondary)
                        .lineLimit(1)
                    TagLabel(text: app.category.title, color: statusColor, icon: statusIcon)
                    Spacer(minLength: 8)
                    Button(app.kind == .uncertain ? "确认后纳入" : "纳入管理", action: onAdopt)
                        .buttonStyle(app.kind == .uncertain ? GlassButtonStyle() : GlassButtonStyle(tint: theme.colors.accent))
                        .controlSize(.small)
                        .disabled(isBusy)
                        .help("查看确认信息并执行 brew install --cask --adopt \(app.token)")
                }
                Text(app.explanation)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.colors.labelSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "shippingbox")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.colors.accent)
                    Text(caskLine)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.colors.labelPrimary.opacity(0.8))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text(app.token)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.colors.labelSecondary)
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.06)))
                        .textSelection(.enabled)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    hovering ? statusColor.opacity(0.30) : Color.primary.opacity(scheme == .dark ? 0.11 : 0.07),
                    lineWidth: 1
                )
        )
        .shadow(color: Color.black.opacity(scheme == .dark ? 0.25 : 0.04), radius: 8, x: 0, y: 2)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
    }

    @ViewBuilder
    private var iconView: some View {
        if let icon = AppIconCache.shared.icon(forPath: app.path) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 46, height: 46)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(theme.colors.accent.opacity(0.10))
                Image(systemName: "app.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(theme.colors.accent)
            }
            .frame(width: 46, height: 46)
        }
    }
}
