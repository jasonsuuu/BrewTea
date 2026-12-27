import SwiftUI
import AppKit
import BrewTeaCore

struct SettingsView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject var store: BrewStore
    @State private var confirmReset = false

    private var outdatedModeHint: String {
        AppSettings.outdatedModes.first(where: { $0.id == store.settings.outdatedMode })?.hint ?? ""
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: L10n.t("设置"), subtitle: L10n.t("外观、Homebrew 路径、网络镜像与安装行为"))
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let error = store.settingsError {
                        ErrorBanner(text: error) {
                            store.settingsError = nil
                        }
                    }
                    appearanceSection
                    homebrewSection
                    networkSection
                    updateSection
                    caskSection
                    notificationSection
                    aboutSection
                }
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
            }
        }
        .confirmationDialog(
            L10n.t("确定恢复默认设置？"), isPresented: $confirmReset, titleVisibility: .visible) {
            Button(L10n.t("恢复默认设置"), role: .destructive) {
                store.resetSettings()
            }
            Button(L10n.t("取消"), role: .cancel) {}
        } message: {
            Text(L10n.t("外观、网络、镜像、更新与 Cask 等选项会恢复默认值，已收藏的软件包会保留。"))
        }
    }

    // MARK: Sections

    private var appearanceSection: some View {
        // Appearance follows the system (HIG): the old in-app light/dark picker
        // was removed. `AppSettings.appearance` is kept for settings-file
        // compatibility only.
        SettingsSection(title: L10n.t("启动与刷新")) {
            SettingsRow(label: "启动时显示") {
                Picker("", selection: $store.settings.landingView) {
                    ForEach(SidebarItem.allCases) { item in
                        Text(item.title).tag(item.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 200)
            }
            SettingsRowDivider()
            SettingsToggle(
                label: "自动刷新",
                note: "按设定间隔在后台重新读取软件包列表",
                isOn: $store.settings.autoRefresh
            )
            SettingsRowDivider()
            SettingsRow(label: "自动刷新间隔") {
                Picker("", selection: $store.settings.autoRefreshMinutes) {
                    ForEach(AppSettings.autoRefreshOptions(including: store.settings.autoRefreshMinutes), id: \.self) { minutes in
                        Text(autoRefreshLabel(minutes)).tag(minutes)
                    }
                }
                .labelsHidden()
                .frame(width: 140)
                .disabled(!store.settings.autoRefresh)
            }
            .opacity(store.settings.autoRefresh ? 1 : 0.55)
        }
    }

    private var homebrewSection: some View {
        SettingsSection(title: "Homebrew") {
            SettingsValueRow(
                label: "当前版本",
                value: store.brewVersion.isEmpty ? "未检测到" : store.brewVersion,
                color: store.brewVersion.isEmpty ? theme.colors.red : .primary
            )
            SettingsRowDivider()
            SettingsValueRow(label: "安装路径", value: store.brewPath ?? "—", monospaced: true)
            SettingsRowDivider()
            SettingsValueRow(label: "安装前缀", value: store.brewPrefix.isEmpty ? "—" : store.brewPrefix, monospaced: true)
            SettingsRowDivider()
            SettingsFieldRow(
                label: "自定义 brew 路径（留空自动检测）",
                note: "例如 /opt/homebrew/bin/brew 或 /usr/local/bin/brew。修改后点击「应用并刷新」。",
                text: $store.settings.brewPath,
            )
            SettingsRowDivider()
            HStack(spacing: 8) {
                AppButton(L10n.t("应用并刷新"), role: .secondary, size: .small) {
                    Task { await store.reapplyBrewLocation() }
                }
                .disabled(store.isRefreshing)

                Button(L10n.t("恢复自动检测")) {
                    store.settings.brewPath = ""
                    Task { await store.reapplyBrewLocation() }
                }
                .disabled(store.isRefreshing)

                if store.isRefreshing {
                    ProgressView().controlSize(.small)
                }

                Spacer(minLength: 8)

                Link("安装 Homebrew", destination: URL(string: "https://brew.sh")!)
                    .font(.callout)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private var networkSection: some View {
        SettingsSection(title: L10n.t("网络与镜像")) {
            SettingsFieldRow(
                label: "HTTP 代理（可选）",
                note: "例如 http://127.0.0.1:7890。会同时设置 http_proxy / https_proxy / all_proxy，仅对 BrewTea 执行的命令生效。",
                text: $store.settings.proxy,
            )
            SettingsRowDivider()
            SettingsRow(label: "Bottle 镜像") {
                Picker("", selection: $store.settings.mirrorPreset) {
                    ForEach(AppSettings.mirrorPresets) { preset in
                        Text(preset.name).tag(preset.id)
                    }
                }
                .labelsHidden()
                .frame(width: 220)
                .disabled(!store.settings.customBottleDomain.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            SettingsRowDivider()
            SettingsFieldRow(
                label: "自定义 Bottle 地址（可选，优先于镜像选择）",
                note: "通过 HOMEBREW_BOTTLE_DOMAIN 覆盖下载地址，不会修改 Homebrew 的 Git 远程地址。",
                text: $store.settings.customBottleDomain,
            )
        }
    }

    private var updateSection: some View {
        SettingsSection(title: L10n.t("更新检查")) {
            SettingsRow(label: "可更新判定模式", note: outdatedModeHint) {
                Picker("", selection: $store.settings.outdatedMode) {
                    ForEach(AppSettings.outdatedModes, id: \.id) { mode in
                        Text(mode.name).tag(mode.id)
                    }
                }
                .labelsHidden()
                .frame(width: 250)
            }
            SettingsRowDivider()
            SettingsFieldRow(
                label: "附加 brew outdated 参数（可选）",
                note: "按 shell 规则以空格分隔，例如 --greedy、--formula 或 --cask；会追加到 brew outdated 命令末尾。BrewTea 使用 --json=v2 解析结果，因此不能同时使用 --verbose / --quiet（Homebrew 会直接报错退出）。",
                text: $store.settings.customOutdatedArgs,
                error: store.outdatedArgsProblem
            )
            SettingsRowDivider()
            HStack {
                Button(L10n.t("按当前设置检查更新")) {
                    Task { await store.refreshOutdatedOnly() }
                }
                .disabled(store.isRefreshing || !store.isBrewAvailable)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private var caskSection: some View {
        SettingsSection(title: L10n.t("Casks 与安装行为")) {
            SettingsToggle(
                label: "安装或升级后移除隔离属性（no-quarantine）",
                note: "通过 HOMEBREW_CASK_OPTS 传入 --no-quarantine；仅当应用仍带隔离属性时回退执行 xattr 并提示。",
                isOn: $store.settings.noQuarantine
            )
            SettingsRowDivider()
            SettingsToggle(
                label: "升级后自动清理旧版本",
                note: "每次升级成功后自动运行 brew cleanup。",
                isOn: $store.settings.autoCleanup
            )
            SettingsRowDivider()
            SettingsToggle(
                label: "批量升级前自动创建快照",
                note: "升级前自动导出当前 Brewfile 快照，失败时可在「Brewfile 与快照」或升级失败提示中一键恢复。",
                isOn: $store.settings.snapshotBeforeUpgrade
            )
            SettingsRowDivider()
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.t("Cask 安装目录（默认 /Applications）"))
                    .font(.system(size: 13))
                HStack(spacing: 8) {
                    TextField("默认 /Applications", text: $store.settings.caskAppDir)
                        .searchFieldStyle()
                        .font(.system(size: 12, design: .monospaced))
                    Button(L10n.t("选择…")) {
                        chooseCaskDirectory()
                    }
                    if !store.settings.caskAppDir.isEmpty {
                        Button(L10n.t("清除")) {
                            store.settings.caskAppDir = ""
                        }
                    }
                }
                Text(L10n.t("通过 HOMEBREW_CASK_OPTS 的 --appdir 参数生效，含空格的路径会自动转义。"))
                    .font(.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            SettingsRowDivider()
            SettingsFieldRow(
                label: "附加 HOMEBREW_CASK_OPTS（可选）",
                note: "以空格分隔，例如 --no-binaries。",
                text: $store.settings.customCaskOpts,
            )
        }
    }

    private var notificationSection: some View {
        SettingsSection(title: L10n.t("通知与更新")) {
            SettingsToggle(label: "后台操作完成时发送系统通知", isOn: $store.settings.notifyOnOperation)
            SettingsRowDivider()
            SettingsToggle(
                label: "自动刷新发现可更新项时发送通知（仅应用不在前台）",
                isOn: $store.settings.notifyOnAutoRefresh
            )
            SettingsRowDivider()
            SettingsToggle(
                label: "检查 BrewTea 应用更新",
                note: "启动时最多每 24 小时检查一次 GitHub Releases。",
                isOn: $store.settings.checkForAppUpdates
            )
            SettingsRowDivider()
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Button {
                        Task { await store.checkAppUpdate(manual: true) }
                    } label: {
                        HStack(spacing: 6) {
                            if store.isCheckingAppUpdate {
                                ProgressView().controlSize(.mini)
                            }
                            Text(L10n.t("立即检查应用更新"))
                        }
                    }
                    .disabled(!store.settings.checkForAppUpdates || store.isCheckingAppUpdate)

                    if let last = store.settings.lastUpdateCheck {
                        Text("上次检查：\(Fmt.relative(last))")
                            .font(.caption)
                            .foregroundStyle(theme.colors.labelSecondary)
                    }
                    Spacer(minLength: 8)
                    if let release = store.latestAppRelease, let url = URL(string: release.htmlURL) {
                        Link("查看新版本 \(release.version)", destination: url)
                            .font(.callout)
                    }
                }
                if let message = store.appUpdateMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(message.contains("失败") ? theme.colors.destructive : theme.colors.labelSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private var aboutSection: some View {
        SettingsSection(title: L10n.t("关于")) {
            SettingsValueRow(label: "应用", value: "BrewTea \(AppVersion.current)")
            SettingsRowDivider()
            SettingsValueRow(label: "系统", value: ProcessInfo.processInfo.operatingSystemVersionString)
            SettingsRowDivider()
            SettingsValueRow(label: "架构", value: archName)
            SettingsRowDivider()
            SettingsValueRow(label: "设置文件", value: SettingsStore.settingsURL.path, monospaced: true)
            SettingsRowDivider()
            HStack(spacing: 14) {
                Link("WailBrew 项目", destination: URL(string: "https://github.com/wickenico/WailBrew")!)
                Link("Homebrew 官网", destination: URL(string: "https://brew.sh")!)
                Link("Formulae 目录", destination: URL(string: "https://formulae.brew.sh")!)
                Spacer(minLength: 8)
                Button(L10n.t("恢复默认设置"), role: .destructive) {
                    confirmReset = true
                }
            }
            .font(.callout)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    // MARK: Helpers

    private func autoRefreshLabel(_ minutes: Int) -> String {
        if minutes >= 60 && minutes % 60 == 0 {
            return "\(minutes / 60) 小时"
        }
        return "\(minutes) 分钟"
    }

    private var archName: String {
        #if arch(arm64)
        return "Apple Silicon (arm64)"
        #elseif arch(x86_64)
        return "Intel (x86_64)"
        #else
        return "Unknown"
        #endif
    }

    private func chooseCaskDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择 Cask 安装目录"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: store.settings.caskAppDir.isEmpty ? "/Applications" : store.settings.caskAppDir)
        if panel.runModal() == .OK, let url = panel.url {
            store.settings.caskAppDir = url.path
        }
    }
}

// MARK: - Layout components

private struct SettingsSection<Content: View>: View {
    @Environment(\.appTheme) private var theme
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.colors.labelSecondary)
                .padding(.leading, 4)
            Panel {
                VStack(spacing: 0) {
                    content()
                }
                .padding(.vertical, 4)
            }
        }
    }
}

private struct SettingsRowDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.06))
            .frame(height: 1)
            .padding(.horizontal, 16)
    }
}

private struct SettingsRow<Content: View>: View {
    @Environment(\.appTheme) private var theme
    let label: String
    var note: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(alignment: note == nil ? .center : .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.system(size: 13))
                    .fixedSize(horizontal: false, vertical: true)
                if let note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 16)
            content()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

private struct SettingsValueRow: View {
    let label: String
    let value: String
    var monospaced: Bool = false
    var color: Color = .primary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: 13))
            Spacer(minLength: 16)
            Text(value)
                .font(monospaced ? .system(size: 12, design: .monospaced) : .system(size: 13))
                .foregroundStyle(color)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

private struct SettingsToggle: View {
    let label: String
    var note: String? = nil
    @Binding var isOn: Bool
    @Environment(\.appTheme) private var theme

    var body: some View {
        // Mirrors SettingsRow: leading label/note column that fills the row,
        // trailing control. Previously the checkbox-style Toggle centred its
        // content, misaligning every switch row.
        HStack(alignment: note == nil ? .center : .top, spacing: theme.spacing.item) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t(label))
                    .font(theme.typography.body)
                    .fixedSize(horizontal: false, vertical: true)
                if let note, !note.isEmpty {
                    Text(L10n.t(note))
                        .font(theme.typography.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityLabel(Text(L10n.t(label)))
        }
        .padding(.horizontal, theme.spacing.row)
        .padding(.vertical, theme.spacing.item - 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SettingsFieldRow: View {
    let label: String
    var note: String? = nil
    @Binding var text: String
    var error: String? = nil
    @Environment(\.appTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.compactItem - 2) {
            AppTextField(L10n.t(label), text: $text)
            if let error, !error.isEmpty {
                HStack(alignment: .top, spacing: AppSpacing.xxs.rawValue) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(theme.typography.caption)
                        .foregroundStyle(theme.colors.destructive)
                    Text(error)
                        .font(theme.typography.caption)
                        .foregroundStyle(theme.colors.destructive)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            }
            if let note, !note.isEmpty {
                Text(L10n.t(note))
                    .font(theme.typography.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, theme.spacing.row)
        .padding(.vertical, theme.spacing.item)
    }
}
