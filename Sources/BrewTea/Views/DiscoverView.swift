import SwiftUI
import AppKit
import BrewTeaCore

struct DiscoverView: View {
    @EnvironmentObject var store: BrewStore
    @Environment(\.appTheme) private var theme

    @State private var isCask = false
    @State private var query = ""
    @State private var searchState = CatalogSearchState()
    @State private var searchToken = 0
    @State private var summaries: [String: PackageSummary] = [:]
    @State private var fetchingSummaries = false
    @State private var reinstallTarget: String?

    @State private var period: TrendingClient.Period = .days30
    @State private var metric: TrendingClient.Metric = .all
    @State private var trendingState = TrendingState()
    @State private var trendingToken = 0

    @State private var selectedName: String?
    @State private var detail: RemotePackageInfo?
    @State private var detailLoading = false
    @State private var detailError: String?

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isBusy: Bool { store.operation?.isRunning == true }

    private var installedNames: Set<String> {
        Set((isCask ? store.casks : store.formulae).map { $0.name.lowercased() })
    }

    private var searchKey: String { "\(trimmedQuery)|\(isCask)" }
    private var trendingKey: String { "\(isCask)|\(metric.rawValue)|\(period.rawValue)" }
    private var trendingIsLoading: Bool { trendingState.loadingKey == trendingKey }
    private var isSearching: Bool { searchState.isSearching }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: L10n.t("发现软件包"), subtitle: L10n.t("搜索 Homebrew 仓库中的 Formula 与 Cask，或查看社区热门安装排行")) {
                GlassSegmentedControl(
                    options: [(false, "Formula"), (true, "Cask")],
                    selection: $isCask
                )
                .frame(width: 172)
            }
            searchBar
            HStack(alignment: .top, spacing: 14) {
                listPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                detailPane
                    .frame(width: 300)
                    .frame(maxHeight: .infinity)
                    .glassSurface(radius: 16)
                    .padding(.trailing, 24)
                    .padding(.bottom, 20)
            }
        }
        .task(id: searchKey) {
            await runSearch()
        }
        .task(id: "\(trendingKey)|\(trimmedQuery.isEmpty)") {
            await loadTrendingIfNeeded()
        }
        .task(id: "\(selectedName ?? "")|\(isCask)") {
            await loadDetail()
        }
        .onChange(of: isCask) { _, _ in
            selectedName = nil
            detail = nil
            detailError = nil
            reinstallTarget = nil
        }
        .confirmationDialog(
            "重新安装「\(reinstallTarget ?? "")」？",
            isPresented: Binding(get: { reinstallTarget != nil }, set: { if !$0 { reinstallTarget = nil } }),
            titleVisibility: .visible,
            presenting: reinstallTarget
        ) { name in
            Button(L10n.t("重新安装")) {
                reinstallTarget = nil
                store.reinstall(name: name, isCask: isCask)
            }
            Button(L10n.t("取消"), role: .cancel) { reinstallTarget = nil }
        } message: { name in
            Text("将执行 \(BrewCommands.format(BrewCommands.reinstall(name, isCask: isCask)))，会重新下载并覆盖当前安装，你对应用或配置所做的本地修改可能丢失。")
        }
    }

    // MARK: Search bar

    private var searchField: some View {
        SearchField(
            placeholder: isCask ? "搜索 Cask，例如 firefox" : "搜索 Formula，例如 wget",
            text: $query,
            isLoading: isSearching
        )
    }

    private var metricOptions: [(TrendingClient.Metric, String)] {
        TrendingClient.Metric.allCases.map { ($0, $0.shortLabel) }
    }

    private var periodOptions: [(TrendingClient.Period, String)] {
        TrendingClient.Period.allCases.map { ($0, $0.label) }
    }

    private var trendingRefreshButton: some View {
        Button {
            Task { await loadTrending(force: true) }
        } label: {
            Image(systemName: "arrow.clockwise")
        }
        .buttonStyle(GlassIconButtonStyle(size: AppSpacing.xxxl.rawValue))
        .disabled(trendingIsLoading)
        .help(L10n.t("忽略缓存，重新获取热门排行"))
        .accessibilityLabel(Text(L10n.t("刷新热门排行")))
    }

    private var searchBar: some View {
        ViewThatFits(in: .horizontal) {
            wideSearchBar
            compactSearchBar
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 14)
    }

    /// Inline layout for ≥1220pt windows: search field keeps a comfortable
    /// width and the two segmented controls stay labelled.
    private var wideSearchBar: some View {
        HStack(spacing: 10) {
            searchField
                .frame(minWidth: 200, idealWidth: 320, maxWidth: 360)
            if trimmedQuery.isEmpty {
                Spacer(minLength: 8)
                if !isCask {
                    Text(L10n.t("统计方式"))
                        .font(.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                        .fixedSize()
                    GlassSegmentedControl(options: metricOptions, selection: $metric)
                        .frame(width: 176)
                        .fixedSize(horizontal: true, vertical: false)
                    Text(L10n.t("时间范围"))
                        .font(.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                        .fixedSize()
                }
                GlassSegmentedControl(options: periodOptions, selection: $period)
                    .frame(width: 176)
                    .fixedSize(horizontal: true, vertical: false)
                trendingRefreshButton
                if trendingIsLoading {
                    ProgressView().controlSize(.small)
                }
            } else {
                Spacer(minLength: 8)
                Text("在 Homebrew 仓库中搜索「\(trimmedQuery)」")
                    .font(.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Stacked layout for 1000pt windows (and narrower): the search field gets
    /// its own full-width row, controls wrap underneath instead of squeezing
    /// the field and placeholder.
    private var compactSearchBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                searchField
                    .frame(maxWidth: .infinity)
                if trimmedQuery.isEmpty {
                    trendingRefreshButton
                }
                if trendingIsLoading {
                    ProgressView().controlSize(.small)
                }
            }
            if trimmedQuery.isEmpty {
                HStack(spacing: 8) {
                    if isCask {
                        GlassSegmentedControl(options: periodOptions, selection: $period)
                            .frame(width: 220)
                        Spacer(minLength: 0)
                    } else {
                        GlassSegmentedControl(options: metricOptions, selection: $metric)
                            .frame(maxWidth: .infinity)
                        GlassSegmentedControl(options: periodOptions, selection: $period)
                            .frame(maxWidth: .infinity)
                    }
                }
            } else {
                Text("在 Homebrew 仓库中搜索「\(trimmedQuery)」")
                    .font(.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
                    .lineLimit(1)
            }
        }
    }

    // MARK: List pane

    @ViewBuilder
    private var listPane: some View {
        if trimmedQuery.isEmpty {
            trendingList
        } else {
            switch searchState.display(for: searchKey) {
            case .failed(let message):
                EmptyStateView(
                    icon: "exclamationmark.triangle",
                    title: L10n.t("搜索失败"),
                    message: message,
                    actionTitle: "重试",
                    action: { Task { await runSearch(force: true) } }
                )
            case .loading, .idle:
                VStack(spacing: 10) {
                    ProgressView()
                    Text(L10n.t("正在搜索…"))
                        .font(.callout)
                        .foregroundStyle(theme.colors.labelSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .empty(let key):
                let keyword = Self.queryPart(of: key)
                EmptyStateView(
                    icon: "magnifyingglass",
                    title: "没有找到匹配的 \(isCask ? "Cask" : "Formula")",
                    message: "没有找到与「\(keyword)」匹配的 \(isCask ? "Cask" : "Formula")。请检查拼写，或换一个更短的关键词。",
                    actionTitle: "清除搜索",
                    action: { query = "" },
                    secondaryActionTitle: "重试",
                    secondaryAction: { Task { await runSearch(force: true) } }
                )
            case .results(let names):
                searchResults(names)
            }
        }
    }

    private static func queryPart(of key: String) -> String {
        key.split(separator: "|", maxSplits: 1).first.map(String.init) ?? ""
    }

    private func searchResults(_ names: [String]) -> some View {
        ScrollView {
            Panel {
                LazyVStack(spacing: 0) {
                    sectionTitle("搜索结果 · \(names.count) 个")
                    ForEach(Array(names.enumerated()), id: \.element) { index, name in
                        searchRow(name)
                        if index < names.count - 1 {
                            rowDivider
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        HStack {
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.colors.labelSecondary)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.06))
            .frame(height: 1)
            .padding(.leading, 56)
    }

    /// Row-level actions are secondary (outline/hover) buttons: the only
    /// prominent action on this screen is the detail pane's install button.
    @ViewBuilder
    private func installButton(name: String, installed: Bool) -> some View {
        if installed {
            Button(L10n.t("重装")) {
                reinstallTarget = name
            }
            .buttonStyle(GlassButtonStyle())
            .controlSize(.small)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(isBusy)
            .help(L10n.t("重新安装会覆盖当前应用，点击后会先确认"))
        } else {
            Button(L10n.t("安装")) {
                store.install(name: name, isCask: isCask)
            }
            .buttonStyle(GlassButtonStyle())
            .controlSize(.small)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(isBusy)
        }
    }

    private func searchRow(_ name: String) -> some View {
        let installed = installedNames.contains(name.lowercased())
        let selected = selectedName == name
        let summary = summaries[name]
        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill((isCask ? theme.colors.blue : theme.colors.accent).opacity(0.12))
                    .frame(width: 28, height: 28)
                Image(systemName: isCask ? "macwindow" : "shippingbox.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isCask ? theme.colors.blue : theme.colors.accent)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    if installed {
                        TagLabel(text: "已安装", color: theme.colors.green, icon: "checkmark")
                    }
                }
                if let desc = summary?.desc, !desc.isEmpty {
                    Text(desc)
                        .font(.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                        .lineLimit(1)
                } else if isSearching || fetchingSummaries {
                    Text(L10n.t("正在获取简介…"))
                        .font(.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let summary, summary.installs30d > 0 {
                Text("30 天 \(Fmt.grouped(summary.installs30d)) 次安装")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(theme.colors.labelSecondary)
                    .lineLimit(1)
            }
            if selected {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.colors.labelSecondary)
            }
            installButton(name: name, installed: installed)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? theme.colors.accent.opacity(0.08) : Color.clear)
                .padding(.horizontal, 6)
        )
        .contentShape(Rectangle())
        .onTapGesture { selectedName = name }
    }

    /// Caption is derived from the key the rows were actually loaded for, so
    /// the heading can never describe a different period/metric than the list.
    private func trendingCaption(for key: String) -> String {
        let parts = key.split(separator: "|", maxSplits: 2).map(String.init)
        let cask = parts.count > 0 ? parts[0] == "true" : isCask
        let metricRaw = parts.count > 1 ? parts[1] : metric.rawValue
        let periodRaw = parts.count > 2 ? parts[2] : period.rawValue
        let captionPeriod = TrendingClient.Period(rawValue: periodRaw) ?? period
        let captionMetric = TrendingClient.Metric(rawValue: metricRaw) ?? metric
        if cask {
            return "近 \(captionPeriod.label) Cask 安装量排行 · 数据来自 Homebrew 公开统计"
        }
        return "近 \(captionPeriod.label) \(captionMetric.detailLabel)排行 · 数据来自 Homebrew 公开统计"
    }

    @ViewBuilder
    private var trendingList: some View {
        switch trendingState.view(for: trendingKey) {
        case .loading:
            VStack(spacing: 10) {
                ProgressView()
                Text(L10n.t("正在获取 Homebrew 安装统计…"))
                    .font(.callout)
                    .foregroundStyle(theme.colors.labelSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            EmptyStateView(
                icon: "wifi.exclamationmark",
                title: L10n.t("无法加载热门排行"),
                message: message,
                actionTitle: "重试",
                action: { Task { await loadTrending(force: true) } }
            )
        case .empty:
            EmptyStateView(
                icon: "chart.bar",
                title: L10n.t("暂无排行数据"),
                message: L10n.t("无法从 formulae.brew.sh 获取安装统计。可以直接在上方搜索框中搜索软件包。"),
                actionTitle: "重试",
                action: { Task { await loadTrending(force: true) } }
            )
        case .loaded(let loadedKey, let items):
            ScrollView {
                Panel {
                    LazyVStack(spacing: 0) {
                        sectionTitle(trendingCaption(for: loadedKey))
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            trendingRow(item)
                            if index < items.count - 1 {
                                rowDivider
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

    private func trendingRow(_ item: TrendingPackage) -> some View {
        let installed = installedNames.contains(item.name.lowercased())
        let selected = selectedName == item.name
        return HStack(spacing: 10) {
            Text("\(item.rank)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(item.rank <= 3 ? theme.colors.accent : theme.colors.labelSecondary)
                .frame(width: 26, alignment: .trailing)
            Text(item.name)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            if installed {
                TagLabel(text: "已安装", color: theme.colors.green, icon: "checkmark")
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(Fmt.grouped(item.count)) 次安装")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(theme.colors.labelSecondary)
                if item.percent > 0 {
                    Text(String(format: "占比 %.2f%%", item.percent))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(theme.colors.labelTertiary)
                }
            }
            installButton(name: item.name, installed: installed)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? theme.colors.accent.opacity(0.08) : Color.clear)
                .padding(.horizontal, 6)
        )
        .contentShape(Rectangle())
        .onTapGesture { selectedName = item.name }
    }

    // MARK: Detail pane

    @ViewBuilder
    private var detailPane: some View {
        if let name = selectedName {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill((isCask ? theme.colors.blue : theme.colors.accent).opacity(0.12))
                                .frame(width: 40, height: 40)
                            Image(systemName: isCask ? "macwindow" : "shippingbox.fill")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(isCask ? theme.colors.blue : theme.colors.accent)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name)
                                .font(.system(size: 16, weight: .bold))
                                .lineLimit(2)
                            Text(isCask ? "Cask" : "Formula")
                                .font(.caption)
                                .foregroundStyle(theme.colors.labelSecondary)
                        }
                    }

                    if detailLoading {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(L10n.t("正在加载详情…")).font(.callout).foregroundStyle(theme.colors.labelSecondary)
                        }
                        .padding(.vertical, 8)
                    } else if let detail {
                        if detail.deprecated {
                            ErrorBanner(text: detail.deprecationReason.isEmpty ? "此软件包已被弃用。" : "已弃用：\(detail.deprecationReason)")
                        }
                        if !detail.desc.isEmpty {
                            Text(detail.desc)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if !detail.version.isEmpty {
                            detailRow("最新版本", detail.version, monospaced: true)
                        }
                        if detail.isCask && detail.autoUpdates {
                            detailRow("更新方式", "应用自动更新")
                        }
                        if detail.isInstalled || installedNames.contains(name.lowercased()) {
                            detailRow("状态", "已安装")
                        } else {
                            detailRow("状态", "未安装")
                        }
                        if let url = URL(string: detail.homepage), detail.homepage.hasPrefix("http") {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                Label(L10n.t("打开主页"), systemImage: "safari")
                                    .labelStyle(.titleAndIcon)
                            }
                            .controlSize(.small)
                        }
                        if !detail.dependencies.isEmpty || !detail.caskDependencies.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                if !detail.dependencies.isEmpty {
                                    Text("依赖（\(detail.dependencies.count)）")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(theme.colors.labelSecondary)
                                    FlowLayout(spacing: 5) {
                                        ForEach(detail.dependencies, id: \.self) { dep in
                                            Text(dep)
                                                .font(.caption2.monospaced())
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(Color.primary.opacity(0.07)))
                                        }
                                    }
                                }
                                if !detail.caskDependencies.isEmpty {
                                    Text("依赖的 Cask（\(detail.caskDependencies.count)）")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(theme.colors.labelSecondary)
                                    FlowLayout(spacing: 5) {
                                        ForEach(detail.caskDependencies, id: \.self) { dep in
                                            Text(dep)
                                                .font(.caption2.monospaced())
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(Color.primary.opacity(0.07)))
                                        }
                                    }
                                }
                            }
                        }
                        if !detail.caveats.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(L10n.t("注意事项"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(theme.colors.labelSecondary)
                                Text(detail.caveats.trimmingCharacters(in: .whitespacesAndNewlines))
                                    .font(.system(size: 11, design: .monospaced))
                                    .textSelection(.enabled)
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
                            }
                        }
                    } else if let detailError {
                        Text(detailError)
                            .font(.caption)
                            .foregroundStyle(theme.colors.labelSecondary)
                    } else {
                        Text(L10n.t("没有可显示的详情。"))
                            .font(.caption)
                            .foregroundStyle(theme.colors.labelSecondary)
                    }

                    Spacer(minLength: 8)

                    let isInstalled = installedNames.contains(name.lowercased())
                    Button {
                        if isInstalled {
                            reinstallTarget = name
                        } else {
                            store.install(name: name, isCask: isCask)
                        }
                    } label: {
                        Label(isInstalled ? "重新安装 \(name)" : "安装 \(name)", systemImage: "arrow.down.circle.fill")
                            .labelStyle(.titleAndIcon)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassProminentButtonStyle())
                    .disabled(isBusy)
                }
                .padding(16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(theme.colors.labelTertiary)
                Text(L10n.t("选择左侧的软件包"))
                    .font(.callout)
                    .foregroundStyle(theme.colors.labelSecondary)
                Text(L10n.t("查看描述、版本、依赖与注意事项"))
                    .font(.caption)
                    .foregroundStyle(theme.colors.labelTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(16)
        }
    }

    private func detailRow(_ label: String, _ value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.caption)
                .foregroundStyle(theme.colors.labelSecondary)
            Spacer()
            Text(value)
                .font(monospaced ? .caption.monospaced() : .caption)
                .fontWeight(.medium)
                .textSelection(.enabled)
        }
    }

    // MARK: Loading

    private func runSearch(force: Bool = false) async {
        searchToken += 1
        let token = searchToken
        let q = trimmedQuery
        let casks = isCask
        let key = "\(q)|\(casks)"
        guard !q.isEmpty else {
            searchState.reset()
            summaries = [:]
            fetchingSummaries = false
            return
        }
        if force {
            searchState.schedule(key: key, debounce: false)
            searchState.beginSearch(key: key)
        } else {
            // While the debounce is pending the old results are already gone
            // (state is `.pending`), so the list shows a loading state rather
            // than hits for the previous keyword.
            searchState.schedule(key: key, debounce: true)
            summaries = [:]
            fetchingSummaries = false
            do {
                try await Task.sleep(nanoseconds: 350_000_000)
            } catch {
                return
            }
            guard token == searchToken, !Task.isCancelled else { return }
            searchState.beginSearch(key: key)
        }
        summaries = [:]
        fetchingSummaries = false
        do {
            let found = try await store.searchCatalog(query: q, isCask: casks)
            guard token == searchToken, !Task.isCancelled else { return }
            guard searchState.finish(key: key, results: found) else { return }
            if !found.isEmpty {
                fetchingSummaries = true
                let fetched = await PackageSummaryClient().fetchSummaries(
                    names: found,
                    isCask: casks,
                    proxy: store.settings.proxy
                )
                guard token == searchToken, !Task.isCancelled else { return }
                summaries = fetched
                fetchingSummaries = false
            }
        } catch {
            guard token == searchToken, !Task.isCancelled else { return }
            fetchingSummaries = false
            _ = searchState.fail(key: key, message: error.localizedDescription)
        }
    }

    private func loadTrendingIfNeeded() async {
        guard trimmedQuery.isEmpty else { return }
        let key = trendingKey
        if !trendingState.shouldStart(key: key, force: false) { return }
        await loadTrending(force: false)
    }

    private func loadTrending(force: Bool) async {
        let key = trendingKey
        guard trendingState.shouldStart(key: key, force: force) else { return }
        trendingToken += 1
        let token = trendingToken
        trendingState.begin(key: key)
        let casks = isCask
        let period = period
        let metric = metric
        let proxy = store.settings.proxy
        defer {
            // A cancelled task clears its own loading marker (only if no newer
            // request has superseded it) so the key never gets stuck loading.
            if token == trendingToken {
                trendingState.cancel(key: key)
            }
        }
        do {
            let items = try await TrendingClient().fetchTrending(
                isCask: casks,
                period: period,
                metric: metric,
                limit: 30,
                proxy: proxy,
                force: force
            )
            guard token == trendingToken, !Task.isCancelled else { return }
            trendingState.finish(key: key, items: items)
        } catch {
            guard token == trendingToken, !Task.isCancelled else { return }
            if error is CancellationError { return }
            let proxyHint = proxy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n当前已配置网络代理，请确认代理可用。"
            let message = "\(error.localizedDescription)\(proxyHint)\n可直接搜索软件包，安装不受影响。"
            trendingState.fail(key: key, message: message)
        }
    }

    private func loadDetail() async {
        guard let name = selectedName else {
            detail = nil
            detailError = nil
            return
        }
        detail = nil
        detailError = nil
        detailLoading = true
        defer { detailLoading = false }
        do {
            let info = try await store.loadRemoteInfo(name: name, isCask: isCask)
            if Task.isCancelled { return }
            detail = info
            if info == nil {
                detailError = "无法获取该软件包的详细信息。"
            }
        } catch {
            if Task.isCancelled { return }
            detailError = error.localizedDescription
        }
    }
}
