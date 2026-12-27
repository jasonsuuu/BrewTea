import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct OperationSheetView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject var store: BrewStore
    @State private var confirmRestore = false

    var body: some View {
        Group {
            if let op = store.operation {
                VStack(spacing: 0) {
                    header(op)
                    Divider()
                    outputView(op)
                    Divider()
                    footer(op)
                }
                .frame(width: 740, height: 540)
                .background(AppBackground())
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 36))
                        .foregroundStyle(theme.colors.labelTertiary)
                    Text(L10n.t("没有正在执行或最近完成的操作"))
                        .foregroundStyle(theme.colors.labelSecondary)
                    AppButton(L10n.t("关闭"), role: .secondary, size: .small) { store.dismissOperationSheet() }
                        .keyboardShortcut(.defaultAction)
                }
                .frame(width: 360, height: 200)
                .background(AppBackground())
            }
        }
        .confirmationDialog(
            L10n.t("从升级前快照恢复环境？"),
            isPresented: $confirmRestore,
            titleVisibility: .visible
        ) {
            Button(L10n.t("恢复环境"), role: .destructive) {
                store.restoreFailedUpgradeSnapshot()
                store.dismissOperationSheet()
            }
            Button(L10n.t("取消"), role: .cancel) {}
        } message: {
            if let snapshot = store.failedUpgradeSnapshot {
                Text("将执行 brew bundle install --file=\(snapshot.fileName) --force-cleanup：安装快照中缺失的软件包，并移除快照之外当前已安装的软件包，使环境回到升级前状态。")
            }
        }
    }

    // MARK: Header

    private func header(_ op: OperationState) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(statusColor(op).opacity(0.15))
                    .frame(width: 36, height: 36)
                if op.isRunning {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: op.succeeded == true ? "checkmark" : "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(statusColor(op))
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(op.title)
                    .font(.headline)
                Text(op.command)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.colors.labelSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if op.isRunning {
                    Text(L10n.t("正在执行…"))
                        .font(.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                } else if let duration = op.duration {
                    Text("耗时 \(Fmt.duration(duration))")
                        .font(.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                }
                Text(Fmt.time(op.startedAt) + " 开始")
                    .font(.caption2)
                    .foregroundStyle(theme.colors.labelTertiary)
            }
        }
        .padding(16)
    }

    // MARK: Output

    private func outputView(_ op: OperationState) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if op.output.isEmpty {
                        if op.isRunning {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text(L10n.t("等待 Homebrew 输出…"))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(theme.colors.labelSecondary)
                            }
                            .padding(.vertical, 4)
                        } else {
                            Text(L10n.t("(无输出)"))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(theme.colors.labelTertiary)
                        }
                    }
                    ForEach(op.output) { line in
                        Text(line.text.isEmpty ? " " : line.text)
                            .font(.system(size: 12, weight: lineWeight(line.text), design: .monospaced))
                            .foregroundStyle(lineColor(line.text))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Color.clear.frame(height: 1).id("op-bottom")
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .controlBackgroundColor))
            .onAppear { proxy.scrollTo("op-bottom", anchor: .bottom) }
            .onChange(of: op.output.count) { _, _ in
                proxy.scrollTo("op-bottom", anchor: .bottom)
            }
        }
    }

    private func lineColor(_ text: String) -> Color {
        let lower = text.lowercased()
        if lower.hasPrefix("error:") || lower.hasPrefix("fatal:") || lower.contains("error:") {
            return theme.colors.red
        }
        if lower.hasPrefix("warning:") || lower.contains("warning:") {
            return theme.colors.accent
        }
        if text.hasPrefix("==>") {
            return theme.colors.accent
        }
        if text.hasPrefix("✔") || text.hasPrefix("🍺") {
            return theme.colors.green
        }
        return .primary
    }

    private func lineWeight(_ text: String) -> Font.Weight {
        if text.hasPrefix("==>") { return .semibold }
        return .regular
    }

    // MARK: Footer

    private func footer(_ op: OperationState) -> some View {
        HStack(spacing: 12) {
            if op.isRunning {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .foregroundStyle(theme.colors.labelSecondary)
                    Text(L10n.t("正在运行，可关闭此窗口让操作在后台继续。"))
                        .font(.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                }
            } else if op.succeeded == true {
                Label(L10n.t("操作成功完成"), systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(theme.colors.green)
            } else {
                Label(failureText(op), systemImage: "xmark.octagon.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(theme.colors.red)
                    .lineLimit(2)
                    .help(failureText(op))
            }

            Spacer()

            if op.isRunning {
                AppButton(L10n.t("在后台继续"), role: .borderless, size: .small) {
                    store.dismissOperationSheet()
                }
                AppButton(L10n.t("取消操作"), systemImage: "stop.fill", role: .destructive, size: .small) {
                    store.cancelOperation()
                }
                .keyboardShortcut(.cancelAction)
            } else {
                if op.succeeded != true {
                    if store.failedUpgradeSnapshot != nil {
                        AppButton(L10n.t("从快照恢复"), systemImage: "clock.arrow.circlepath", role: .secondary, size: .small) {
                            confirmRestore = true
                        }
                        .help(L10n.t("使用升级前自动快照恢复环境"))
                    }
                    AppButton(L10n.t("重试"), systemImage: "arrow.clockwise", role: .secondary, size: .small) {
                        store.retryOperation()
                    }
                    .disabled(op.steps.isEmpty)
                }
                AppButton(L10n.t("复制输出"), systemImage: "doc.on.doc", role: .borderless, size: .small) {
                    copyOutput(op)
                }
                AppButton(L10n.t("导出输出"), systemImage: "square.and.arrow.up", role: .borderless, size: .small) {
                    exportOutput(op)
                }
                AppButton(L10n.t("完成"), role: .secondary, size: .small) {
                    store.dismissOperationSheet()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
    }

    private func failureText(_ op: OperationState) -> String {
        if let message = op.errorMessage, !message.isEmpty {
            return message
        }
        if let code = op.exitCode {
            return "操作失败（退出码 \(code)）"
        }
        return "操作未成功完成"
    }

    private func outputText(_ op: OperationState) -> String {
        op.output.map(\.text).joined(separator: "\n")
    }

    private func copyOutput(_ op: OperationState) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(outputText(op), forType: .string)
    }

    private func exportOutput(_ op: OperationState) {
        let panel = NSSavePanel()
        panel.title = "导出操作输出"
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        panel.nameFieldStringValue = "brewtea-\(formatter.string(from: op.startedAt)).log"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let header = "# \(op.title)\n# \(op.command)\n# 开始：\(Fmt.time(op.startedAt))\n\n"
        try? (header + outputText(op)).write(to: url, atomically: true, encoding: .utf8)
    }

    private func statusColor(_ op: OperationState) -> Color {
        if op.isRunning { return theme.colors.accent }
        return op.succeeded == true ? theme.colors.green : theme.colors.red
    }
}
