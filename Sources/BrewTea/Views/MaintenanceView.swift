import SwiftUI
import BrewTeaCore

struct MaintenanceView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject var store: BrewStore
    @State private var confirmCleanup = false
    @State private var confirmAutoremove = false

    private var isBusy: Bool { store.operation?.isRunning == true }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: L10n.t("维护工具"), subtitle: L10n.t("更新 Homebrew、诊断环境、清理缓存与孤立依赖"))
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) {
                    updateCard
                    doctorCard
                    cleanupCard
                    autoremoveCard
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        .confirmationDialog(
            L10n.t("执行 brew cleanup？"), isPresented: $confirmCleanup, titleVisibility: .visible) {
            Button(L10n.t("开始清理")) { store.runCleanup() }
            Button(L10n.t("取消"), role: .cancel) {}
        } message: {
            Text(L10n.t("将删除旧版本的缓存、旧日志与残留文件，可能需要一些时间。建议先点击「预览」确认将清理的内容。"))
        }
        .confirmationDialog(
            L10n.t("执行 brew autoremove？"), isPresented: $confirmAutoremove, titleVisibility: .visible) {
            Button(L10n.t("开始移除")) { store.runAutoremove() }
            Button(L10n.t("取消"), role: .cancel) {}
        } message: {
            Text(L10n.t("将移除不再被任何已安装软件包依赖的孤立依赖。建议先点击「预览」确认列表。"))
        }
    }

    // MARK: Cards

    private var updateCard: some View {
        toolCard(
            icon: "arrow.down.circle.fill",
            color: theme.colors.blue,
            title: L10n.t("更新 Homebrew"),
            description: "运行 brew update，拉取最新的 Formula 与 Cask 定义并更新 Homebrew 自身。"
        ) {
            Button {
                store.updateHomebrew()
            } label: {
                Label(L10n.t("运行 brew update"), systemImage: "play.fill")
            }
            .buttonStyle(GlassButtonStyle(tint: theme.colors.blue))
            .disabled(isBusy)
            if let version = store.brewVersion.isEmpty ? nil : store.brewVersion {
                Text("当前版本：\(version)")
                    .font(.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
            }
        }
    }

    private var doctorCard: some View {
        toolCard(
            icon: "stethoscope",
            color: theme.colors.green,
            title: "brew doctor",
            description: "检查 Homebrew 环境是否存在潜在问题，并给出修复建议。"
        ) {
            Button {
                store.runDoctor()
            } label: {
                Label(L10n.t("运行 brew doctor"), systemImage: "play.fill")
            }
            .buttonStyle(GlassButtonStyle(tint: theme.colors.green))
            .disabled(isBusy)

            if let output = store.maintenanceOutputs[.doctor] {
                if store.showOperationSheet, store.operation?.title == "brew doctor" {
                    // 输出已在操作面板中展示，避免同屏重复两块相同日志。
                    Text(L10n.t("brew doctor 的输出显示在操作面板中，关闭面板后可在此查看最近一次结果。"))
                        .font(theme.typography.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    OutputBox(text: output)
                }
            }
        }
    }

    private var cleanupCard: some View {
        toolCard(
            icon: "trash.fill",
            color: theme.colors.accent,
            title: L10n.t("清理旧版本"),
            description: "运行 brew cleanup，删除旧版本的下载缓存、旧日志与残留文件以释放磁盘空间。"
        ) {
            HStack(spacing: 8) {
                Button {
                    store.runCleanupPreview()
                } label: {
                    if store.previewRunning == .cleanup {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(L10n.t("预览中…"))
                        }
                    } else {
                        Label(L10n.t("预览"), systemImage: "eye")
                    }
                }
                .disabled(isBusy || store.previewRunning != nil)
                .help(previewHelp(for: .cleanup))

                Button {
                    confirmCleanup = true
                } label: {
                    Label(L10n.t("执行清理"), systemImage: "trash")
                }
                .buttonStyle(GlassButtonStyle(tint: theme.colors.accent))
                .disabled(isBusy)
            }
            if let output = store.maintenanceOutputs[.cleanup] {
                OutputBox(text: output)
            }
        }
    }

    private var autoremoveCard: some View {
        toolCard(
            icon: "cube.transparent.fill",
            color: theme.colors.purple,
            title: L10n.t("移除未使用的依赖"),
            description: "运行 brew autoremove，移除不再被任何已安装软件包依赖的孤立依赖。"
        ) {
            HStack(spacing: 8) {
                Button {
                    store.runAutoremovePreview()
                } label: {
                    if store.previewRunning == .autoremove {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(L10n.t("预览中…"))
                        }
                    } else {
                        Label(L10n.t("预览"), systemImage: "eye")
                    }
                }
                .disabled(isBusy || store.previewRunning != nil)
                .help(previewHelp(for: .autoremove))

                Button {
                    confirmAutoremove = true
                } label: {
                    Label(L10n.t("执行移除"), systemImage: "trash")
                }
                .buttonStyle(GlassButtonStyle(tint: theme.colors.purple))
                .disabled(isBusy)
            }
            if let output = store.maintenanceOutputs[.autoremove] {
                OutputBox(text: output)
            }
        }
    }

    /// 预览互斥：上一次预览仍在运行时再次点击，不静默忽略而是通过 tooltip 说明原因。
    private func previewHelp(for task: MaintenanceTask) -> String {
        if let running = store.previewRunning, running != task {
            return String(format: L10n.t("「%@」预览正在运行，完成后才能再次预览。"), running.title)
        }
        return L10n.t("预览将执行的命令与将清理的列表，不会修改系统。")
    }

    private func toolCard<Content: View>(
        icon: String,
        color: Color,
        title: String,
        description: String,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(color)
                        .frame(width: 32, height: 32)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(color.opacity(0.12)))
                    Text(title)
                        .font(.headline)
                    Spacer()
                }
                Text(description)
                    .font(.callout)
                    .foregroundStyle(theme.colors.labelSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                content()
            }
        }
    }
}

struct OutputBox: View {
    let text: String
    var maxHeight: CGFloat = 200

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: maxHeight)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }
}
