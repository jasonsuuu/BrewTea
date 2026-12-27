import SwiftUI
import BrewTeaCore

struct TapsView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject var store: BrewStore
    @State private var showAddSheet = false
    @State private var pendingRemove: BrewTap?

    private var isBusy: Bool { store.operation?.isRunning == true }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(
                title: L10n.t("软件源 Taps"),
                subtitle: store.taps.isEmpty ? "第三方 Formula 与 Cask 仓库" : "共 \(store.taps.count) 个软件源 · 管理第三方 Formula 与 Cask 仓库"
            ) {
                HStack(spacing: 8) {
                    Button {
                        Task { await store.refreshTaps() }
                    } label: {
                        Label(L10n.t("刷新"), systemImage: "arrow.clockwise")
                    }
                    Button {
                        showAddSheet = true
                    } label: {
                        Label(L10n.t("添加 Tap"), systemImage: "plus")
                    }
                    .buttonStyle(GlassProminentButtonStyle())
                    .disabled(isBusy)
                }
            }
            content
        }
        .sheet(isPresented: $showAddSheet) {
            AddTapSheet()
                .environmentObject(store)
        }
        .confirmationDialog(
            "移除 Tap「\(pendingRemove?.name ?? "")」？",
            isPresented: Binding(get: { pendingRemove != nil }, set: { if !$0 { pendingRemove = nil } }),
            titleVisibility: .visible,
            presenting: pendingRemove
        ) { tap in
            Button("移除 \(tap.name)", role: .destructive) {
                store.removeTap(tap, force: false)
                pendingRemove = nil
            }
            Button(L10n.t("强制移除（--force）"), role: .destructive) {
                store.removeTap(tap, force: true)
                pendingRemove = nil
            }
            Button(L10n.t("取消"), role: .cancel) { pendingRemove = nil }
        } message: { tap in
            Text("移除后，来自「\(tap.name)」的 Formula 与 Cask 将无法再通过 Homebrew 安装或更新。强制移除会忽略仍依赖该 Tap 的软件包。")
        }
        .task {
            await store.ensureTapsLoaded()
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.taps.isEmpty {
            if store.isRefreshing && !store.hasLoadedOnce {
                ProgressView("正在读取 Taps…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                EmptyStateView(
                    icon: "point.3.connected.trianglepath.dotted",
                    title: L10n.t("还没有添加任何 Tap"),
                    message: L10n.t("Taps 是存放 Formula 与 Cask 的 Git 仓库。添加第三方 Tap 后即可安装其中的软件包，例如 homebrew/cask-fonts。"),
                    actionTitle: "添加 Tap",
                    action: { showAddSheet = true }
                )
            }
        } else {
            ScrollView {
                Panel {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(store.taps.enumerated()), id: \.element.id) { index, tap in
                            tapRow(tap)
                            if index < store.taps.count - 1 {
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

    private func tapRow(_ tap: BrewTap) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(theme.colors.purple.opacity(0.14))
                    .frame(width: 32, height: 32)
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.colors.purple)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tap.name)
                        .font(.system(size: 13, weight: .semibold))
                    if tap.official {
                        TagLabel(text: "官方", color: theme.colors.blue)
                    } else {
                        TagLabel(text: "第三方", color: .secondary)
                    }
                    if let trusted = tap.trusted {
                        if trusted {
                            TagLabel(text: "受信任", color: theme.colors.green, icon: "checkmark.shield.fill")
                        } else {
                            TagLabel(text: "未受信任", color: theme.colors.accent, icon: "exclamationmark.shield.fill")
                        }
                    }
                }
                if !tap.remote.isEmpty {
                    Text(tap.remote)
                        .font(.caption.monospaced())
                        .foregroundStyle(theme.colors.labelSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                } else {
                    Text(L10n.t("远程地址未知"))
                        .font(.caption)
                        .foregroundStyle(theme.colors.labelTertiary)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if tap.formulaCount > 0 {
                    TagLabel(text: "\(tap.formulaCount) Formula", color: theme.colors.accent)
                }
                if tap.caskCount > 0 {
                    TagLabel(text: "\(tap.caskCount) Cask", color: theme.colors.blue)
                }
            }

            if tap.trusted == false {
                Button(L10n.t("信任")) {
                    store.setTapTrust(tap, trusted: true)
                }
                .controlSize(.small)
                .disabled(isBusy)
            } else if tap.trusted == true && !tap.official {
                Button(L10n.t("取消信任")) {
                    store.setTapTrust(tap, trusted: false)
                }
                .controlSize(.small)
                .disabled(isBusy)
            }

            Button(role: .destructive) {
                pendingRemove = tap
            } label: {
                Label(L10n.t("移除"), systemImage: "trash")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(GlassIconButtonStyle(size: AppSpacing.xxxl.rawValue))
            .disabled(isBusy)
            .help(L10n.t("移除该 Tap"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

private struct AddTapSheet: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject var store: BrewStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var url = ""

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.t("添加 Tap"))
                .font(.title3.weight(.bold))
            Text(L10n.t("输入仓库名称，例如 `homebrew/cask-fonts` 或 `owner/repo`。也可以直接粘贴完整的 Git 仓库地址作为名称。"))
                .font(.callout)
                .foregroundStyle(theme.colors.labelSecondary)
                .fixedSize(horizontal: false, vertical: true)

            AppTextField("Tap 名称", text: $name, placeholder: "owner/repo")

            VStack(alignment: .leading, spacing: 6) {
                AppTextField("仓库地址（可选）", text: $url, placeholder: "https://github.com/owner/homebrew-repo")
                Text(L10n.t("仅当 Tap 不在默认位置或需要自定义远程地址时填写。"))
                    .font(.caption2)
                    .foregroundStyle(theme.colors.labelTertiary)
            }

            HStack {
                Spacer()
                Button(L10n.t("取消")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                AppButton(L10n.t("添加"), role: .secondary, size: .small) {
                    store.addTap(name: trimmedName, url: url)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmedName.isEmpty || store.operation?.isRunning == true)
            }
        }
        .padding(24)
        .frame(width: 460)
        .background(AppBackground())
    }
}
