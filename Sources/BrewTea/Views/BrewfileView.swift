import SwiftUI
import AppKit
import BrewTeaCore

extension BrewfilePreview: Identifiable {
    public var id: String { path }
}

struct BrewfileView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject var store: BrewStore

    @State private var preview: BrewfilePreview?
    @State private var previewError: String?
    @State private var isPreparingPreview = false
    @State private var showSnapshotPrompt = false
    @State private var snapshotLabel = ""
    @State private var restorePreview: SnapshotRestoreRequest?
    @State private var pendingDelete: BrewSnapshot?

    private var isBusy: Bool { store.operation?.isRunning == true }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: L10n.t("Brewfile 与快照"), subtitle: L10n.t("导出、导入标准 Brewfile，或为当前 Homebrew 环境创建可恢复的快照"))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    exportImportRow
                    snapshotsCard
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        .onAppear { store.refreshSnapshots() }
        .sheet(item: $preview) { item in
            BrewfileImportSheet(preview: item)
                .environmentObject(store)
        }
        .sheet(isPresented: $showSnapshotPrompt) {
            snapshotPrompt
        }
        .sheet(item: $restorePreview) { request in
            SnapshotRestoreSheet(request: request)
                .environmentObject(store)
        }
        .alert("无法预览 Brewfile", isPresented: Binding(get: { previewError != nil }, set: { if !$0 { previewError = nil } })) {
            Button(L10n.t("好")) { previewError = nil }
        } message: {
            Text(previewError ?? "")
        }
        .confirmationDialog(
            "删除快照「\(pendingDelete?.fileName ?? "")」？",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { snapshot in
            Button(L10n.t("删除"), role: .destructive) {
                store.deleteSnapshot(snapshot)
                pendingDelete = nil
            }
            Button(L10n.t("取消"), role: .cancel) { pendingDelete = nil }
        } message: { _ in
            Text(L10n.t("删除后无法恢复。"))
        }
    }

    // MARK: Export / Import

    private var exportImportRow: some View {
        HStack(alignment: .top, spacing: 16) {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.colors.blue)
                            .frame(width: 32, height: 32)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.colors.blue.opacity(0.12)))
                        Text(L10n.t("导出 Brewfile"))
                            .font(.headline)
                        Spacer()
                    }
                    Text(L10n.t("将当前已安装的 Formula、Cask 与 Taps 导出为标准 Brewfile（brew bundle dump），便于迁移或纳入版本管理。"))
                        .font(.callout)
                        .foregroundStyle(theme.colors.labelSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        exportBrewfile()
                    } label: {
                        Label(L10n.t("导出 Brewfile 到文件…"), systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(GlassProminentButtonStyle(tint: theme.colors.blue))
                    .disabled(isBusy)
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.colors.green)
                            .frame(width: 32, height: 32)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.colors.green.opacity(0.12)))
                        Text(L10n.t("导入 Brewfile"))
                            .font(.headline)
                        Spacer()
                    }
                    Text(L10n.t("选择已有的 Brewfile，预览将要安装的软件包后，通过 brew bundle install 一键恢复环境。"))
                        .font(.callout)
                        .foregroundStyle(theme.colors.labelSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        Task { await chooseBrewfile() }
                    } label: {
                        HStack(spacing: 6) {
                            if isPreparingPreview {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "square.and.arrow.down")
                            }
                            Text(isPreparingPreview ? "正在刷新列表…" : "浏览 Brewfile…")
                        }
                    }
                    .buttonStyle(GlassProminentButtonStyle(tint: theme.colors.green))
                    .disabled(isBusy || isPreparingPreview)
                    .help(L10n.t("预览前会先刷新已安装列表，确保安装状态准确"))
                }
            }
        }
    }

    private func exportBrewfile() {
        let panel = NSSavePanel()
        panel.title = "导出 Brewfile"
        panel.message = "选择 Brewfile 的保存位置"
        panel.nameFieldStringValue = "Brewfile"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        if panel.runModal() == .OK, let url = panel.url {
            store.exportBrewfile(to: url)
        }
    }

    private func chooseBrewfile() async {
        let panel = NSOpenPanel()
        panel.title = "选择 Brewfile 文件"
        panel.message = "选择要导入的 Brewfile"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        isPreparingPreview = true
        defer { isPreparingPreview = false }
        // Make sure the installed list is fresh so "已安装/待安装" is accurate.
        if store.isRefreshing {
            while store.isRefreshing {
                try? await Task.sleep(nanoseconds: 120_000_000)
                if Task.isCancelled { return }
            }
        } else {
            await store.refresh(silent: true)
        }
        switch store.makeBrewfilePreview(at: url) {
        case .success(let result):
            preview = result
        case .failure(let error):
            previewError = error.localizedDescription
        }
    }

    // MARK: Snapshots

    private var snapshotsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("快照"))
                            .font(.headline)
                        Text("快照保存在 \(SnapshotStore.directory.path)")
                            .font(.caption)
                            .foregroundStyle(theme.colors.labelSecondary)
                            .textSelection(.enabled)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button {
                        snapshotLabel = ""
                        showSnapshotPrompt = true
                    } label: {
                        Label(L10n.t("新建快照"), systemImage: "camera")
                    }
                    .buttonStyle(GlassProminentButtonStyle())
                    .disabled(isBusy)
                }

                if store.snapshots.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 22))
                            .foregroundStyle(theme.colors.labelTertiary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("还没有保存过快照"))
                                .font(.callout.weight(.medium))
                            Text(L10n.t("点击「新建快照」，将当前已安装的软件包保存为带时间戳的 Brewfile，随时可以一键恢复。"))
                                .font(.caption)
                                .foregroundStyle(theme.colors.labelSecondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 8)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(store.snapshots.enumerated()), id: \.element.id) { index, snapshot in
                            snapshotRow(snapshot)
                            if index < store.snapshots.count - 1 {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.06))
                                    .frame(height: 1)
                            }
                        }
                    }
                }
            }
        }
    }

    private func snapshotRow(_ snapshot: BrewSnapshot) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(theme.colors.teal.opacity(0.12))
                    .frame(width: 32, height: 32)
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.colors.teal)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(snapshot.label.isEmpty ? "未命名快照" : snapshot.label)
                        .font(.system(size: 13, weight: .semibold))
                    if store.snapshots.first?.id == snapshot.id {
                        TagLabel(text: "最新", color: theme.colors.teal)
                    }
                }
                Text("\(Fmt.snapshotDate(snapshot.createdAt)) · \(Fmt.bytes(snapshot.size)) · \(snapshot.fileName)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(theme.colors.labelSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button(L10n.t("恢复…")) {
                restorePreview = SnapshotRestoreRequest(snapshot: snapshot, diff: store.makeSnapshotRestorePreview(for: snapshot))
            }
            .controlSize(.small)
            .disabled(isBusy)

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([snapshot.fileURL])
            } label: {
                Label(L10n.t("在 Finder 中显示"), systemImage: "folder")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(GlassIconButtonStyle(size: AppSpacing.xxxl.rawValue))
            .help(L10n.t("在 Finder 中显示"))

            Button(role: .destructive) {
                pendingDelete = snapshot
            } label: {
                Label(L10n.t("删除"), systemImage: "trash")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(GlassIconButtonStyle(size: AppSpacing.xxxl.rawValue))
            .help(L10n.t("删除快照"))
            .disabled(isBusy)
        }
        .padding(.vertical, 8)
    }

    private var snapshotPrompt: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("新建快照"))
                .font(.title3.weight(.bold))
            Text(L10n.t("将当前已安装的 Formula、Cask 与 Taps 保存为带时间戳的 Brewfile。"))
                .font(.callout)
                .foregroundStyle(theme.colors.labelSecondary)
            AppTextField("备注标签（可选），例如：升级前", text: $snapshotLabel)
            HStack {
                Spacer()
                Button(L10n.t("取消")) { showSnapshotPrompt = false }
                    .keyboardShortcut(.cancelAction)
                AppButton(L10n.t("创建快照"), role: .secondary, size: .small) {
                    let label = snapshotLabel
                    showSnapshotPrompt = false
                    store.createSnapshot(label: label)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(isBusy)
            }
        }
        .padding(24)
        .frame(width: 420)
        .background(AppBackground())
    }
}

// MARK: - Snapshot restore preview sheet

private struct SnapshotRestoreRequest: Identifiable {
    let id = UUID()
    let snapshot: BrewSnapshot
    let diff: Result<BrewParsers.SnapshotRestoreDiff, Error>
}

private struct SnapshotRestoreSheet: View {
    @Environment(\.appTheme) private var theme
    let request: SnapshotRestoreRequest
    @EnvironmentObject var store: BrewStore
    @Environment(\.dismiss) private var dismiss
    @State private var cleanup = false

    private var diff: BrewParsers.SnapshotRestoreDiff? {
        if case .success(let value) = request.diff { return value }
        return nil
    }

    private var errorText: String? {
        if case .failure(let error) = request.diff { return error.localizedDescription }
        return nil
    }

    private var snapshotName: String {
        request.snapshot.label.isEmpty ? request.snapshot.fileName : request.snapshot.label
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("恢复快照「\(snapshotName)」", systemImage: "clock.arrow.circlepath")
                    .font(.title3.weight(.bold))
                Spacer()
                Button(L10n.t("取消")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            Text("将执行 \(BrewCommands.format(BrewCommands.brewfileInstall(path: request.snapshot.fileURL.path, cleanup: cleanup)))")
                .font(.caption.monospaced())
                .foregroundStyle(theme.colors.labelSecondary)
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)

            if let errorText {
                ErrorBanner(text: "无法生成恢复预览：\(errorText)")
                Spacer()
                HStack {
                    Spacer()
                    Button(L10n.t("仍然恢复")) {
                        let snapshot = request.snapshot
                        dismiss()
                        store.restoreSnapshot(snapshot, cleanup: cleanup)
                    }
                    .buttonStyle(GlassProminentButtonStyle())
                }
            } else if let diff {
                HStack(spacing: 8) {
                    TagLabel(text: "将新增安装 \(diff.added.count)", color: theme.colors.accent, icon: "arrow.down")
                    TagLabel(text: "仅快照中有 \(diff.removed.count)", color: .secondary)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        entrySection(
                            title: L10n.t("将安装（当前缺失）"),
                            entries: diff.added,
                            emptyText: "当前已安装列表已包含快照中的全部条目。",
                            color: theme.colors.accent
                        )
                        entrySection(
                            title: L10n.t("快照中没有（当前已安装）"),
                            entries: diff.removed,
                            emptyText: "当前没有快照之外的软件包。",
                            color: .secondary
                        )
                    }
                }
                .frame(maxHeight: 300)

                Toggle("恢复时移除快照中未列出的软件包（--force-cleanup）", isOn: $cleanup)
                    .toggleStyle(.checkbox)
                    .disabled(diff.removed.isEmpty)
                Text(cleanup && !diff.removed.isEmpty
                     ? "开启后，上方的 \(diff.removed.count) 个软件包将被卸载。"
                     : "默认只安装缺失项，不会卸载快照之外的软件包。")
                    .font(.caption)
                    .foregroundStyle(theme.colors.labelSecondary)

                HStack {
                    Spacer()
                    Button(cleanup ? "恢复并移除未列出的软件包" : "恢复快照") {
                        let snapshot = request.snapshot
                        let cleanupFlag = cleanup
                        dismiss()
                        store.restoreSnapshot(snapshot, cleanup: cleanupFlag)
                    }
                    .buttonStyle(GlassProminentButtonStyle())
                    .disabled(store.operation?.isRunning == true)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22)
        .frame(width: 580, height: 540)
        .background(AppBackground())
    }

    private func entrySection(title: String, entries: [BrewfileEntry], emptyText: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(theme.colors.labelSecondary)
                Text("\(entries.count)").font(.caption2.weight(.semibold)).foregroundStyle(theme.colors.labelSecondary)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }
            if entries.isEmpty {
                Text(emptyText).font(.caption).foregroundStyle(theme.colors.labelTertiary)
            } else {
                ForEach(entries) { entry in
                    HStack(spacing: 8) {
                        Text(entry.kindLabel)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.colors.labelSecondary)
                            .frame(width: 64, alignment: .leading)
                        Text(entry.name)
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.05)))
    }
}

// MARK: - Import preview sheet

private struct BrewfileImportSheet: View {
    @Environment(\.appTheme) private var theme
    let preview: BrewfilePreview
    @EnvironmentObject var store: BrewStore
    @Environment(\.dismiss) private var dismiss
    @State private var cleanup = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.t("导入 Brewfile"))
                    .font(.title3.weight(.bold))
                Spacer()
                Button(L10n.t("取消")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            Text(preview.path)
                .font(.caption.monospaced())
                .foregroundStyle(theme.colors.labelSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)

            HStack(spacing: 8) {
                TagLabel(text: "共 \(preview.entries.count) 项", color: theme.colors.blue)
                TagLabel(text: "已安装 \(preview.installedCount)", color: theme.colors.green, icon: "checkmark")
                TagLabel(text: "待安装 \(preview.missingCount)", color: theme.colors.accent, icon: "arrow.down")
                if !preview.otherLines.isEmpty {
                    TagLabel(text: "其他条目 \(preview.otherLines.count)", color: .secondary)
                }
            }

            if preview.entries.contains(where: { $0.kind == "mas" }) {
                Text(L10n.t("Mac App Store 条目无法在本机直接校验安装状态，状态列显示为「无法检测」，将由 brew bundle 通过 mas 工具检查并安装。"))
                    .font(.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if preview.entries.isEmpty && preview.otherLines.isEmpty {
                EmptyStateView(icon: "doc", title: L10n.t("Brewfile 为空"), message: L10n.t("该文件中没有可识别的条目。"))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(preview.entries) { entry in
                            HStack(spacing: 8) {
                                Image(systemName: statusIcon(entry.status))
                                    .foregroundStyle(statusColor(entry.status))
                                    .frame(width: 16)
                                Text(entry.kindLabel)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.colors.labelSecondary)
                                    .frame(width: 64, alignment: .leading)
                                Text(entry.name)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 8)
                                Text(statusText(entry))
                                    .font(.caption)
                                    .foregroundStyle(statusColor(entry.status))
                            }
                            .padding(.vertical, 5)
                            Rectangle()
                                .fill(Color.primary.opacity(0.06))
                                .frame(height: 1)
                        }
                        if !preview.otherLines.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(L10n.t("其他条目（由 brew bundle 原样处理）"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(theme.colors.labelSecondary)
                                ForEach(Array(preview.otherLines.prefix(20).enumerated()), id: \.offset) { _, line in
                                    Text(line)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(theme.colors.labelSecondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                if preview.otherLines.count > 20 {
                                    Text("… 还有 \(preview.otherLines.count - 20) 行")
                                        .font(.caption2)
                                        .foregroundStyle(theme.colors.labelTertiary)
                                }
                            }
                            .padding(.top, 8)
                        }
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
            }

            Toggle("导入时移除未在 Brewfile 中列出的软件包（--force-cleanup）", isOn: $cleanup)
                .toggleStyle(.checkbox)
                .disabled(preview.entries.isEmpty)
            Text(L10n.t("开启后将使本机安装的软件包与 Brewfile 完全一致，多出的 Formula、Cask 与 Taps 会被移除。"))
                .font(.caption)
                .foregroundStyle(theme.colors.labelSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button(L10n.t("开始导入")) {
                    let path = preview.path
                    let cleanupFlag = cleanup
                    dismiss()
                    store.importBrewfile(path: path, cleanup: cleanupFlag)
                }
                .buttonStyle(GlassProminentButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(store.operation?.isRunning == true)
            }
        }
        .padding(22)
        .frame(width: 580, height: 540)
        .background(AppBackground())
    }

    private func statusIcon(_ status: BrewfileEntryStatus) -> String {
        switch status {
        case .installed: return "checkmark.circle.fill"
        case .missing: return "arrow.down.circle.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    private func statusColor(_ status: BrewfileEntryStatus) -> Color {
        switch status {
        case .installed: return theme.colors.green
        case .missing: return theme.colors.accent
        case .unknown: return .secondary
        }
    }

    private func statusText(_ entry: BrewfileEntry) -> String {
        if entry.kind == "mas", entry.status == .unknown {
            return "无法直接检测（需 App Store 确认）"
        }
        switch entry.status {
        case .installed: return "已安装"
        case .missing: return "待安装"
        case .unknown: return "由 brew bundle 检查"
        }
    }
}
