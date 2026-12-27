import SwiftUI
import AppKit
import BrewTeaCore

@main
struct BrewTeaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = BrewStore()

    var body: some Scene {
        WindowGroup("BrewTea") {
            ThemedRootView()
                .environmentObject(store)
                .frame(minWidth: 1000, minHeight: 640)
        }
        .defaultSize(width: 1220, height: 780)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) {
                Button(L10n.t("设置…")) {
                    store.selectedItem = .settings
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(replacing: .sidebar) {
                SidebarToggleCommand()
            }
            CommandMenu("Homebrew") {
                Button(L10n.t("刷新软件包列表")) {
                    Task { await store.refresh() }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button(L10n.t("检查更新")) {
                    Task { await store.refreshOutdatedOnly() }
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])

                Button(L10n.t("更新 Homebrew")) {
                    store.updateHomebrew()
                }

                Divider()

                Button(L10n.t("发现软件包")) {
                    store.selectedItem = .discover
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Divider()

                Button(L10n.t("概览")) { store.selectedItem = .dashboard }
                    .keyboardShortcut("1", modifiers: .command)
                Button(L10n.t("已安装 Formula")) { store.selectedItem = .formulae }
                    .keyboardShortcut("2", modifiers: .command)
                Button(L10n.t("已安装 Cask")) { store.selectedItem = .casks }
                    .keyboardShortcut("3", modifiers: .command)
                Button(L10n.t("可更新")) { store.selectedItem = .outdated }
                    .keyboardShortcut("4", modifiers: .command)
                Button(L10n.t("可纳入管理的应用")) { store.selectedItem = .adopt }
                    .keyboardShortcut("5", modifiers: .command)
                Button(L10n.t("软件源 Taps")) { store.selectedItem = .taps }
                    .keyboardShortcut("6", modifiers: .command)
                Button(L10n.t("后台服务")) { store.selectedItem = .services }
                    .keyboardShortcut("7", modifiers: .command)
                Button(L10n.t("维护工具")) { store.selectedItem = .maintenance }
                    .keyboardShortcut("8", modifiers: .command)
                Button(L10n.t("Brewfile 与快照")) { store.selectedItem = .brewfile }
                    .keyboardShortcut("9", modifiers: .command)
                Button(L10n.t("日志")) { store.selectedItem = .logs }
                    .keyboardShortcut("0", modifiers: .command)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        // 仅用于自动化视觉验收（浅色/深色截图）：BREWTEA_FORCE_APPEARANCE=dark|light。
        // 未设置时完全跟随系统外观，不提供应用内外观切换入口。
        switch ProcessInfo.processInfo.environment["BREWTEA_FORCE_APPEARANCE"]?.lowercased() {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

/// 解析实际生效的浅色/深色外观，并注入对应的 AppTheme 调色板。
/// 默认跟随系统（window 的 colorScheme），不再强制 preferredColorScheme。
struct ThemedRootView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        RootView()
            .environment(\.appTheme, AppTheme.theme(for: colorScheme))
    }
}

/// 「显示」菜单中的边栏开关，与 RootView 通过同一个 AppStorage 键保持同步与持久化。
struct SidebarToggleCommand: View {
    @AppStorage("BrewTea.showSidebar") private var showSidebar = true

    var body: some View {
        Button(showSidebar ? "隐藏边栏" : "显示边栏") {
            showSidebar.toggle()
        }
        .keyboardShortcut("s", modifiers: [.command, .control])
    }
}

struct RootView: View {
    @EnvironmentObject var store: BrewStore
    @Environment(\.appTheme) private var theme
    @AppStorage("BrewTea.showSidebar") private var showSidebar = true

    var body: some View {
        ZStack {
            AppBackground()
            HStack(spacing: 0) {
                if showSidebar {
                    SidebarView()
                        .frame(width: 236)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .ignoresSafeArea()
        }
        .tint(theme.colors.accent)
        .buttonStyle(GlassButtonStyle())
        .sheet(isPresented: $store.showOperationSheet) {
            OperationSheetView()
                .environmentObject(store)
        }
        .task {
            await store.startup()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            store.persistSettingsNow()
        }
    }

    private var topBar: some View {
        HStack(spacing: theme.spacing.compactItem + 2) {
            Button {
                withAnimation(.easeOut(duration: theme.motion.quick)) { showSidebar.toggle() }
            } label: {
                Image(systemName: "sidebar.leading")
            }
            .buttonStyle(GlassIconButtonStyle(size: AppSpacing.xxxl.rawValue))
            .accessibilityLabel(L10n.t(showSidebar ? "隐藏侧边栏" : "显示侧边栏"))
            .help(L10n.t(showSidebar ? "隐藏侧边栏" : "显示侧边栏"))

            Spacer()

            if let op = store.runningOperation {
                Button {
                    store.showOperationSheet = true
                } label: {
                    HStack(spacing: theme.spacing.compactItem - 2) {
                        ProgressView().controlSize(.mini)
                        Text(op.title)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(GlassButtonStyle(tint: theme.colors.accent))
                .controlSize(.small)
                .help(L10n.t("查看正在执行的操作"))
            } else if store.isRefreshing {
                HStack(spacing: theme.spacing.compactItem - 2) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("读取中…"))
                        .font(theme.typography.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                }
            }

            Button {
                Task { await store.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(GlassIconButtonStyle(size: AppSpacing.xxxl.rawValue))
            .accessibilityLabel(L10n.t("刷新软件包列表 (⌘R)"))
            .disabled(store.isRefreshing)
            .help(L10n.t("刷新软件包列表 (⌘R)"))
        }
        .padding(.leading, showSidebar ? theme.spacing.screenEdge + 6 : AppSpacing.massive.rawValue + theme.spacing.screenEdge + 6)
        .padding(.trailing, theme.spacing.screenEdge + 2)
        .padding(.top, theme.spacing.item)
        .padding(.bottom, theme.spacing.item)
        .background(WindowDragHandle())
    }

    @ViewBuilder
    private var detailContent: some View {
        VStack(spacing: 0) {
            topBar
            if let error = store.refreshError {
                ErrorBanner(text: error, onDismiss: { store.refreshError = nil })
                    .padding(.horizontal, 24)
                    .padding(.bottom, 10)
            }
            if !store.hasLoadedOnce && store.isRefreshing {
                VStack(spacing: theme.spacing.item) {
                    ProgressView()
                        .controlSize(.large)
                    Text(L10n.t("正在读取 Homebrew 环境…"))
                        .font(theme.typography.callout)
                        .foregroundStyle(theme.colors.labelSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !store.isBrewAvailable && store.hasLoadedOnce {
                BrewMissingView()
            } else {
                pageContent
                    .focusSection()
            }
        }
    }

    @ViewBuilder
    private var pageContent: some View {
        switch store.selectedItem {
        case .dashboard:
            DashboardView()
        case .formulae:
            PackageListView(isCask: false)
        case .casks:
            PackageListView(isCask: true)
        case .outdated:
            OutdatedView()
        case .discover:
            DiscoverView()
        case .adopt:
            AdoptView()
        case .taps:
            TapsView()
        case .services:
            ServicesView()
        case .maintenance:
            MaintenanceView()
        case .brewfile:
            BrewfileView()
        case .logs:
            LogsView()
        case .settings:
            SettingsView()
        }
    }
}

struct BrewMissingView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject var store: BrewStore

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(theme.colors.accent.opacity(0.10))
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(theme.colors.accent)
            }
            .frame(width: 72, height: 72)
            Text(L10n.t("未检测到 Homebrew"))
                .font(.title2.weight(.bold))
            Text(L10n.t("BrewTea 需要 Homebrew 才能管理软件包。请先在终端安装 Homebrew，或在设置中指定已有 brew 可执行文件的路径。"))
                .font(.callout)
                .foregroundStyle(theme.colors.labelSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            HStack(spacing: 8) {
                Button(L10n.t("重新检测")) {
                    Task { await store.reapplyBrewLocation() }
                }
                .buttonStyle(GlassProminentButtonStyle())
                .disabled(store.isRefreshing)

                Button(L10n.t("打开 brew.sh")) {
                    if let url = URL(string: "https://brew.sh") {
                        NSWorkspace.shared.open(url)
                    }
                }

                Button(L10n.t("前往设置")) {
                    store.selectedItem = .settings
                }
            }
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("在终端运行以下命令安装 Homebrew："))
                    .font(.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
                Text("/bin/bash -c \"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\"")
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
            }
            .padding(14)
            .frame(maxWidth: 560, alignment: .leading)
            .glassSurface(radius: 14)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}
