import SwiftUI
import AppKit
import BrewTeaCore

struct ServicesView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject var store: BrewStore
    @State private var infoService: BrewServiceItem?
    @State private var pendingCleanup = false
    @State private var logNotice: String?

    private var isBusy: Bool { store.operation?.isRunning == true }

    private var subtitle: String {
        if store.services.isEmpty { return "由 Homebrew 管理的 launchd 后台服务" }
        return "运行中 \(store.servicesRunningCount) 个 · 共 \(store.services.count) 个服务"
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: L10n.t("后台服务"), subtitle: subtitle) {
                HStack(spacing: theme.spacing.compactItem) {
                    AppButton(L10n.t("清理失效服务"), systemImage: "broom", role: .borderless, size: .small) {
                        pendingCleanup = true
                    }
                    .disabled(isBusy)
                    .help(L10n.t("执行 brew services cleanup，移除已卸载软件的失效 launchd 配置"))

                    AppButton(L10n.t("刷新"), systemImage: "arrow.clockwise", role: .secondary, size: .small) {
                        Task { await store.refreshServices() }
                    }
                    .disabled(store.isRefreshing)
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            content
        }
        .sheet(item: $infoService) { service in
            ServiceInfoSheet(service: service)
                .environmentObject(store)
        }
        .confirmationDialog(
            L10n.t("确定清理失效服务？"),
            isPresented: $pendingCleanup,
            titleVisibility: .visible
        ) {
            Button(L10n.t("执行 brew services cleanup")) {
                store.cleanupServices()
            }
            Button(L10n.t("取消"), role: .cancel) {}
        } message: {
            Text(L10n.t("将移除那些对应 Formula 已不存在、但仍注册在 launchd 中的服务配置。不会停止仍在运行的有效服务。"))
        }
        .alert("服务日志", isPresented: Binding(get: { logNotice != nil }, set: { if !$0 { logNotice = nil } })) {
            Button(L10n.t("好")) { logNotice = nil }
        } message: {
            Text(logNotice ?? "")
        }
        .task {
            await store.ensureServicesLoaded()
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.services.isEmpty {
            if store.isRefreshing && !store.hasLoadedOnce {
                ProgressView("正在读取后台服务…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                EmptyStateView(
                    icon: "server.rack",
                    title: L10n.t("没有 Homebrew 后台服务"),
                    message: L10n.t("已安装的 Formula 如果提供后台服务（例如 nginx、redis、postgresql），会显示在这里，可一键启动、停止或重启。"),
                    actionTitle: "刷新",
                    action: { Task { await store.refreshServices() } }
                )
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Panel {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(store.services.enumerated()), id: \.element.id) { index, service in
                                serviceRow(service)
                                if index < store.services.count - 1 {
                                    Rectangle()
                                        .fill(Color.primary.opacity(0.06))
                                        .frame(height: 1)
                                        .padding(.leading, 60)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    sudoNotice
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }
        }
    }

    private var sudoNotice: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.shield")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.colors.labelSecondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("关于需要管理员权限的服务（sudo）"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.colors.labelSecondary)
                Text(L10n.t("监听特权端口或需要 root 权限的服务（例如 80 端口的 nginx）必须通过终端执行 sudo brew services start <名称>。BrewTea 以当前用户身份运行 brew services，不会弹出或收集 sudo 密码；若服务启动失败或状态为「错误」，请在终端中手动运行并确认。"))
                    .font(.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.035)))
    }

    private func openServiceLogs(_ service: BrewServiceItem) {
        let files = store.serviceLogFiles(for: service)
        if let first = files.first {
            NSWorkspace.shared.open(first)
            return
        }
        let dir = store.serviceLogDirectory(for: service)
        if FileManager.default.fileExists(atPath: dir.path) {
            NSWorkspace.shared.open(dir)
            return
        }
        logNotice = "未找到 \(service.name) 的日志文件。\n已检查 launchd 配置中的 StandardOutPath / StandardErrorPath，以及目录：\n\(dir.path)\n若服务无法启动，可查看「服务信息」或系统「控制台」。"
    }

    private func serviceRow(_ service: BrewServiceItem) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(statusColor(service.status).opacity(0.14))
                    .frame(width: 32, height: 32)
                Image(systemName: "server.rack")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(statusColor(service.status))
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(service.name)
                        .font(.system(size: 13, weight: .semibold))
                    TagLabel(text: statusLabel(service.status), color: statusColor(service.status), icon: service.isRunning ? "circle.fill" : nil)
                    if store.serviceAutoStart(service) {
                        TagLabel(text: service.isRunning ? "开机自启" : "登录时自启", color: service.isRunning ? theme.colors.green : theme.colors.accent, icon: "power")
                    }
                    if let code = service.exitCode, code != 0 {
                        TagLabel(text: "退出码 \(code)", color: theme.colors.red)
                    }
                }
                Text(service.file.isEmpty ? "launchd 服务" : service.file)
                    .font(.caption.monospaced())
                    .foregroundStyle(theme.colors.labelSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if service.status == "error" {
                    Text("服务处于错误状态。可能需要管理员权限（sudo）或端口被占用，请在终端运行 brew services info \(service.name) 排查。")
                        .font(.caption2)
                        .foregroundStyle(theme.colors.red.opacity(0.85))
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            if !service.user.isEmpty {
                Text(service.user)
                    .font(.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                if service.isRunning {
                    Button(L10n.t("停止")) {
                        store.serviceAction(.stop, on: service.name)
                    }
                    .controlSize(.small)
                    .disabled(isBusy)
                    Button(L10n.t("重启")) {
                        store.serviceAction(.restart, on: service.name)
                    }
                    .controlSize(.small)
                    .disabled(isBusy)
                } else {
                    Button(L10n.t("启动")) {
                        store.serviceAction(.start, on: service.name)
                    }
                    .buttonStyle(GlassButtonStyle())
                    .controlSize(.small)
                    .lineLimit(1)
                    .disabled(isBusy)
                }

                Menu {
                    Button(L10n.t("启动并注册开机自启")) { store.serviceAction(.start, on: service.name) }
                    Button(L10n.t("仅运行一次（不注册）")) { store.serviceAction(.run, on: service.name) }
                    Button(L10n.t("重启")) { store.serviceAction(.restart, on: service.name) }
                    Button(L10n.t("停止并取消注册")) { store.serviceAction(.stop, on: service.name) }
                    Divider()
                    Button(L10n.t("查看日志")) { openServiceLogs(service) }
                    Button(L10n.t("在 Finder 中显示日志目录")) {
                        let dir = store.serviceLogDirectory(for: service)
                        if FileManager.default.fileExists(atPath: dir.path) {
                            NSWorkspace.shared.open(dir)
                        } else {
                            logNotice = "未找到日志目录：\n\(dir.path)"
                        }
                    }
                    Button(L10n.t("查看服务信息")) { infoService = service }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 15))
                        .foregroundStyle(theme.colors.labelSecondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(isBusy)
            }
            .frame(minWidth: 150, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "started", "scheduled": return theme.colors.green
        case "error": return theme.colors.red
        default: return theme.colors.labelSecondary
        }
    }

    private func statusLabel(_ status: String) -> String {
        switch status {
        case "started": return "运行中"
        case "stopped": return "已停止"
        case "error": return "错误"
        case "scheduled": return "已计划"
        case "none": return "未运行"
        default: return status
        }
    }
}

private struct ServiceInfoSheet: View {
    @Environment(\.appTheme) private var theme
    let service: BrewServiceItem
    @EnvironmentObject var store: BrewStore
    @Environment(\.dismiss) private var dismiss
    @State private var infoText = ""
    @State private var loading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(service.name, systemImage: "server.rack")
                    .font(.title3.weight(.bold))
                Spacer()
                Button(L10n.t("完成")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            if loading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("正在读取服务信息…")).font(.callout).foregroundStyle(theme.colors.labelSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    Text(infoText.isEmpty ? "(无输出)" : infoText)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassSurface(radius: 12)
                }
            }
        }
        .padding(20)
        .frame(width: 560, height: 420)
        .background(AppBackground())
        .task {
            infoText = await store.loadServiceInfo(name: service.name)
            loading = false
        }
    }
}
