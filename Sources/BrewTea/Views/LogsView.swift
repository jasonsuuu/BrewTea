import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct LogsView: View {
    @EnvironmentObject var store: BrewStore
    @Environment(\.appTheme) private var theme
    @State private var levelFilter: LogLevel?
    @State private var confirmClear = false
    @State private var isAtBottom = true
    @State private var didInitialScroll = false

    private var filtered: [LogEntry] {
        guard let levelFilter else { return store.logs }
        return store.logs.filter { $0.level == levelFilter }
    }

    private var levelOptions: [(LogLevel?, String)] {
        [(nil, "全部"), (.some(.info), "信息"), (.some(.success), "成功"), (.some(.warning), "警告"), (.some(.error), "错误")]
    }

    private var subtitle: String {
        guard store.totalLogCount > 0 else { return "操作记录按天保存在本地，重启后仍可查看" }
        var text = "共 \(store.totalLogCount) 条记录 · 每日文件保存，保留 30 天"
        if store.hasOlderLogs {
            text += " · 当前显示最近 \(store.logs.count) 条"
        }
        return text
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: L10n.t("日志"), subtitle: subtitle) {
                HStack(spacing: theme.spacing.compactItem) {
                    GlassSegmentedControl(options: levelOptions, selection: $levelFilter)
                        .frame(width: 272)

                    AppButton(L10n.t("复制"), systemImage: "doc.on.doc", role: .secondary, size: .small) {
                        copyLogs()
                    }
                    .disabled(store.logs.isEmpty)
                    .help(L10n.t("复制当前显示的日志"))

                    AppButton(L10n.t("导出"), systemImage: "square.and.arrow.up", role: .secondary, size: .small) {
                        exportLogs()
                    }
                    .disabled(store.logs.isEmpty)
                    .help(L10n.t("导出当前显示的日志到文本文件"))

                    AppButton(L10n.t("清空"), systemImage: "trash", role: .destructive, size: .small) {
                        confirmClear = true
                    }
                    .disabled(store.logs.isEmpty)
                    .help(L10n.t("清空全部日志及磁盘上的日志文件"))
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            if store.logs.isEmpty {
                EmptyStateView(
                    icon: "text.alignleft",
                    title: L10n.t("暂无日志"),
                    message: L10n.t("安装、卸载、升级、清理等操作会自动记录到这里，方便回溯发生了什么。")
                )
            } else if filtered.isEmpty {
                EmptyStateView(
                    icon: "line.3.horizontal.decrease.circle",
                    title: L10n.t("没有匹配的日志"),
                    message: L10n.t("尝试切换其他日志级别。"),
                    actionTitle: "显示全部",
                    action: { levelFilter = nil }
                )
            } else {
                logList
            }
        }
        .confirmationDialog(
            L10n.t("清空全部日志？"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(L10n.t("清空日志"), role: .destructive) {
                store.clearLogs()
            }
            Button(L10n.t("取消"), role: .cancel) {}
        } message: {
            Text(L10n.t("会同时删除已保存到磁盘的每日日志文件。"))
        }
    }

    private var logList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Panel {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if store.hasOlderLogs {
                            HStack {
                                Spacer()
                                AppButton(L10n.t("加载更早的日志"), systemImage: "arrow.up.circle", role: .borderless, size: .small) {
                                    store.loadOlderLogs()
                                }
                                Spacer()
                            }
                            .padding(.vertical, 6)
                        }
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { index, entry in
                            logRow(entry)
                            if index < filtered.count - 1 {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.06))
                                    .frame(height: 1)
                            }
                        }
                        Color.clear.frame(height: 1).id("log-bottom")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                let visibleBottom = geometry.contentOffset.y + geometry.containerSize.height
                return visibleBottom >= geometry.contentSize.height - 32
            } action: { _, atBottom in
                guard didInitialScroll else { return }
                isAtBottom = atBottom
            }
            .task(id: filtered.isEmpty ? "empty" : "list") {
                guard !didInitialScroll else { return }
                // Wait for the first layout pass so scrollTo reaches the real
                // bottom, then land on the newest entry.
                try? await Task.sleep(nanoseconds: 80_000_000)
                guard !Task.isCancelled, !didInitialScroll else { return }
                didInitialScroll = true
                proxy.scrollTo("log-bottom", anchor: .bottom)
            }
            .onChange(of: filtered.count) { _, _ in
                // Only follow new entries when the user is already at the
                // bottom; scrolling up to read history must not be hijacked.
                guard didInitialScroll, isAtBottom else { return }
                withAnimation(.easeOut(duration: theme.motion.quick)) {
                    proxy.scrollTo("log-bottom", anchor: .bottom)
                }
            }
        }
    }

    private func copyLogs() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(store.logsText(), forType: .string)
    }

    private func exportLogs() {
        let panel = NSSavePanel()
        panel.title = "导出日志"
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        panel.nameFieldStringValue = "brewtea-logs-\(formatter.string(from: Date())).log"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? store.logsText().write(to: url, atomically: true, encoding: .utf8)
    }

    private func logRow(_ entry: LogEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(Fmt.snapshotDate(entry.date))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(theme.colors.labelTertiary)
            Image(systemName: icon(entry.level))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color(entry.level))
                .frame(width: 14)
            Text(entry.message)
                .font(.system(size: 12.5))
                .foregroundStyle(entry.level == .error ? theme.colors.red : theme.colors.labelPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
    }

    private func icon(_ level: LogLevel) -> String {
        switch level {
        case .info: return "info.circle"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private func color(_ level: LogLevel) -> Color {
        switch level {
        case .info: return theme.colors.blue
        case .success: return theme.colors.green
        case .warning: return theme.colors.accent
        case .error: return theme.colors.red
        }
    }
}
