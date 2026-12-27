import Foundation
import AppKit
import BrewTeaCore

// MARK: - Navigation

enum SidebarItem: String, CaseIterable, Identifiable {
    case dashboard
    case formulae
    case casks
    case outdated
    case discover
    case adopt
    case taps
    case services
    case maintenance
    case brewfile
    case logs
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return L10n.t("概览")
        case .formulae: return L10n.t("已安装 Formula")
        case .casks: return L10n.t("已安装 Cask")
        case .outdated: return L10n.t("可更新")
        case .discover: return L10n.t("发现软件包")
        case .adopt: return L10n.t("可纳入管理的应用")
        case .taps: return L10n.t("软件源 Taps")
        case .services: return L10n.t("后台服务")
        case .maintenance: return L10n.t("维护工具")
        case .brewfile: return L10n.t("Brewfile 与快照")
        case .logs: return L10n.t("日志")
        case .settings: return L10n.t("设置")
        }
    }

    var icon: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.33percent"
        case .formulae: return "shippingbox"
        case .casks: return "macwindow.on.rectangle"
        case .outdated: return "arrow.triangle.2.circlepath"
        case .discover: return "magnifyingglass"
        case .adopt: return "shippingbox.and.arrow.backward"
        case .taps: return "point.3.connected.trianglepath.dotted"
        case .services: return "server.rack"
        case .maintenance: return "wrench.and.screwdriver"
        case .brewfile: return "doc.badge.gearshape"
        case .logs: return "text.alignleft"
        case .settings: return "gearshape"
        }
    }

    var section: String {
        switch self {
        case .dashboard: return L10n.t("概览")
        case .formulae, .casks, .outdated, .discover, .adopt: return L10n.t("软件包")
        case .taps, .services, .maintenance, .brewfile: return L10n.t("系统")
        case .logs, .settings: return L10n.t("其他")
        }
    }

    static let sections: [(title: String, items: [SidebarItem])] = [
        (L10n.t("概览"), [.dashboard]),
        (L10n.t("软件包"), [.formulae, .casks, .outdated, .discover, .adopt]),
        (L10n.t("系统"), [.taps, .services, .maintenance, .brewfile]),
        (L10n.t("其他"), [.logs, .settings]),
    ]
}

// MARK: - Operation types

struct OperationLine: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

struct OperationState: Identifiable {
    let id: UUID
    let title: String
    let command: String
    let startedAt: Date
    var steps: [OperationStep] = []
    var timeout: TimeInterval?
    var output: [OperationLine] = []
    var isRunning = true
    var exitCode: Int32?
    var succeeded: Bool?
    var errorMessage: String?
    var finishedAt: Date?
    var duration: TimeInterval?
}

struct OperationStep {
    let title: String
    let args: [String]
}

struct OperationOutcome {
    let succeeded: Bool
    let exitCode: Int32?
    let output: String
}

enum ServiceAction: String {
    case start, stop, restart, run

    var title: String {
        switch self {
        case .start: return "启动"
        case .stop: return "停止"
        case .restart: return "重启"
        case .run: return "运行"
        }
    }
}

enum MaintenanceTask: String, CaseIterable, Identifiable {
    case doctor, cleanup, autoremove

    var id: String { rawValue }

    var title: String {
        switch self {
        case .doctor: return "brew doctor"
        case .cleanup: return "清理旧版本"
        case .autoremove: return "移除未使用的依赖"
        }
    }

    var previewArgs: [String] {
        switch self {
        case .doctor: return ["doctor"]
        case .cleanup: return ["cleanup", "--dry-run"]
        case .autoremove: return ["autoremove", "--dry-run"]
        }
    }

    var runArgs: [String] {
        switch self {
        case .doctor: return ["doctor"]
        case .cleanup: return ["cleanup"]
        case .autoremove: return ["autoremove"]
        }
    }
}

enum AppVersion {
    static var current: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.1.0"
    }
}

enum LogLevel: String {
    case info, success, warning, error
}

struct LogEntry: Identifiable, Equatable {
    let id = UUID()
    let date: Date
    let level: LogLevel
    let message: String

    init(date: Date, level: LogLevel, message: String) {
        self.date = date
        self.level = level
        self.message = message
    }
}

private final class PromptBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: String?

    func set(_ value: String) {
        lock.lock()
        if storage == nil { storage = value }
        lock.unlock()
    }

    var prompt: String? {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

// MARK: - Store

@MainActor
final class BrewStore: ObservableObject {
    @Published var settings: AppSettings {
        didSet {
            guard oldValue != settings else { return }
            scheduleSettingsSave()
            if oldValue.autoRefresh != settings.autoRefresh || oldValue.autoRefreshMinutes != settings.autoRefreshMinutes {
                scheduleAutoRefresh()
            }
            if oldValue.customOutdatedArgs != settings.customOutdatedArgs {
                outdatedArgsProblem = BrewCommands.outdatedArgumentProblem(customArgs: settings.customOutdatedArgs)
            }
        }
    }

    /// Non-nil when `settings.customOutdatedArgs` contains flags that cannot be
    /// combined with `brew outdated --json=v2` (e.g. `--verbose`). The UI shows
    /// this inline in Settings and skips the outdated call instead of failing
    /// the whole refresh with a raw command error.
    @Published private(set) var outdatedArgsProblem: String?

    @Published var settingsError: String?
    @Published var selectedItem: SidebarItem = .dashboard
    @Published private(set) var brewPath: String?
    @Published private(set) var brewPrefix: String = ""
    @Published private(set) var brewVersion: String = ""
    @Published private(set) var formulae: [BrewPackage] = []
    @Published private(set) var casks: [BrewPackage] = []
    @Published private(set) var outdatedReport: OutdatedReport = .empty
    @Published private(set) var taps: [BrewTap] = []
    @Published private(set) var services: [BrewServiceItem] = []
    @Published private(set) var leaves: Set<String> = []
    @Published private(set) var isRefreshing = false
    @Published private(set) var hasLoadedOnce = false
    @Published private(set) var lastRefresh: Date?
    /// Set when the UI is showing data restored from the on-disk refresh cache
    /// before the first live Homebrew response arrives.
    @Published private(set) var snapshotCacheDate: Date?
    @Published var refreshError: String?
    @Published var operation: OperationState?
    @Published var showOperationSheet = false
    @Published private(set) var logs: [LogEntry] = []
    /// Newest page of the 30-day log store; `loadOlderLogs()` extends it.
    @Published private(set) var hasOlderLogs = false
    @Published private(set) var snapshots: [BrewSnapshot] = []
    @Published var maintenanceOutputs: [MaintenanceTask: String] = [:]
    @Published var previewRunning: MaintenanceTask?
    @Published private(set) var adoptResult: AdoptionScanResult = .empty
    @Published private(set) var isScanningAdoptable = false
    @Published private(set) var hasScannedAdoptable = false
    @Published var adoptScanError: String?
    @Published private(set) var adoptScanProgress: String?
    /// Set when a multi-package upgrade that had a pre-upgrade snapshot fails,
    /// enabling a one-click restore from the UI.
    @Published var failedUpgradeSnapshot: BrewSnapshot?
    @Published private(set) var isCheckingAppUpdate = false
    @Published private(set) var appUpdateMessage: String?
    @Published private(set) var latestAppRelease: AppRelease?

    private static let logPageSize = 300
    private static let logMemoryLimit = 5000
    private var allLogs: [LogEntry] = []
    private var pendingRefresh = false
    private var operationTask: Task<Void, Never>?
    private var autoRefreshTask: Task<Void, Never>?
    private var settingsSaveTask: Task<Void, Never>?
    private var secondaryTask: Task<Void, Never>?
    private var tapsFreshAt: Date?
    private var servicesFreshAt: Date?
    private var leavesFreshAt: Date?
    private var lastOperationRefreshAfter = true
    private var lastOperationOnComplete: (@MainActor (OperationOutcome) async -> Void)?
    private var outdatedReportValid = false

    init() {
        let loaded = SettingsStore.loadWithDiagnostics()
        settings = loaded.settings
        outdatedArgsProblem = BrewCommands.outdatedArgumentProblem(customArgs: loaded.settings.customOutdatedArgs)
        let restored = LogStore.load(days: LogStore.retentionDays, limit: Self.logMemoryLimit).map { record in
            LogEntry(date: record.date, level: LogLevel(rawValue: record.level) ?? .info, message: record.message)
        }
        allLogs = restored
        logs = Array(restored.suffix(Self.logPageSize))
        hasOlderLogs = allLogs.count > logs.count
        if let backup = loaded.corruptBackupURL {
            let message = "设置文件损坏，已备份到 \(backup.lastPathComponent) 并恢复默认设置。"
            settingsError = message
            addLog(message, level: .warning)
        }
    }

    // MARK: Derived state

    var outdatedPackages: [BrewPackage] { (formulae + casks).filter(\.isOutdated) }
    var outdatedCount: Int { outdatedPackages.count }
    var isBrewAvailable: Bool { brewPath != nil }

    var servicesRunningCount: Int { services.filter(\.isRunning).count }
    var adoptableApps: [AdoptableApp] { adoptResult.candidates }
    var runningOperation: OperationState? { operation?.isRunning == true ? operation : nil }

    func package(withID id: String) -> BrewPackage? {
        (formulae + casks).first { $0.id == id }
    }

    func isFavorite(_ package: BrewPackage) -> Bool {
        settings.isFavorite(package)
    }

    func makeClient() -> BrewClient? {
        guard let path = brewPath ?? BrewEnvironment.locate(customPath: settings.brewPath) else { return nil }
        return BrewClient(executablePath: path, environment: BrewEnvironment.environment(brewPath: path, settings: settings))
    }

    // MARK: Lifecycle

    func startup() async {
        if let landing = SidebarItem(rawValue: settings.landingView) {
            selectedItem = landing
        }
        refreshSnapshots()
        loadCachedRefreshSnapshot()
        await refresh()
        scheduleAutoRefresh()
        if settings.checkForAppUpdates, shouldAutoCheckAppUpdate {
            await checkAppUpdate(manual: false)
        }
    }

    private var shouldAutoCheckAppUpdate: Bool {
        guard let last = settings.lastUpdateCheck else { return true }
        return Date().timeIntervalSince(last) > 24 * 60 * 60
    }

    func checkAppUpdate(manual: Bool = true) async {
        guard !isCheckingAppUpdate else { return }
        if !manual && !settings.checkForAppUpdates { return }
        isCheckingAppUpdate = true
        defer { isCheckingAppUpdate = false }
        do {
            let release = try await UpdateChecker.fetchLatest(proxy: settings.proxy)
            if release.isNewer(than: AppVersion.current) {
                latestAppRelease = release
                appUpdateMessage = "发现新版本 \(release.version)（当前 \(AppVersion.current)）"
            } else {
                latestAppRelease = nil
                appUpdateMessage = "当前已是最新版本（\(AppVersion.current)）"
            }
            settings.lastUpdateCheck = Date()
        } catch {
            // Surface failures in Settings (manual and automatic) and do not
            // stamp lastUpdateCheck, so the next launch retries instead of
            // silently suppressing checks for 24 hours.
            appUpdateMessage = "检查更新失败：\(error.localizedDescription)"
            if manual {
                addLog("检查 BrewTea 更新失败：\(error.localizedDescription)", level: .warning)
            }
        }
    }

    /// Populates the first screen from the last successful refresh so the UI
    /// is usable immediately while the live refresh runs in the background.
    private func loadCachedRefreshSnapshot() {
        if let resolved = BrewEnvironment.locate(customPath: settings.brewPath) {
            brewPath = resolved
        }
        guard let payload = RefreshCache.load() else { return }
        brewVersion = payload.brewVersion
        brewPrefix = payload.brewPrefix
        formulae = payload.formulae
        casks = payload.casks
        if let report = payload.outdatedReport {
            outdatedReport = report
            outdatedReportValid = true
        }
        applyOutdated()
        snapshotCacheDate = payload.savedAt
        lastRefresh = payload.savedAt
        hasLoadedOnce = true
        updateDockBadge()
    }

    private func saveRefreshCache() {
        guard brewPath != nil, hasLoadedOnce else { return }
        let payload = RefreshCachePayload(
            savedAt: Date(),
            brewVersion: brewVersion,
            brewPrefix: brewPrefix,
            formulae: formulae,
            casks: casks,
            outdatedReport: outdatedReportValid ? outdatedReport : nil
        )
        RefreshCache.save(payload)
    }

    private func scheduleAutoRefresh() {
        autoRefreshTask?.cancel()
        autoRefreshTask = nil
        guard settings.autoRefresh else { return }
        let interval = TimeInterval(max(5, settings.autoRefreshMinutes) * 60)
        autoRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if Task.isCancelled { break }
                guard let self else { break }
                let hasRunningOperation = self.operation?.isRunning ?? false
                if !hasRunningOperation {
                    let knownOutdated = Set(self.outdatedPackages.map(\.id))
                    await self.refresh(silent: true)
                    let fresh = self.outdatedPackages.filter { !knownOutdated.contains($0.id) }
                    let appInactive = NSApp?.isActive != true
                    if appInactive, self.settings.notifyOnAutoRefresh, !fresh.isEmpty {
                        let names = fresh.prefix(3).map(\.name).joined(separator: "、")
                        let suffix = fresh.count > 3 ? " 等 \(fresh.count) 个" : ""
                        Notifier.notify(title: "发现可更新项", body: "\(names)\(suffix)")
                    }
                }
            }
        }
    }

    func reapplyBrewLocation() async {
        BrewEnvironment.resetAutoDetectionCache()
        await refresh()
    }

    // MARK: Settings persistence

    private func scheduleSettingsSave() {
        settingsSaveTask?.cancel()
        settingsSaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            self?.persistSettingsNow()
        }
    }

    func persistSettingsNow() {
        settingsSaveTask?.cancel()
        settingsSaveTask = nil
        if let error = SettingsStore.saveReportingError(settings) {
            let message = "保存设置失败：\(error)"
            if settingsError != message {
                settingsError = message
                addLog(message, level: .error)
            }
        } else if settingsError?.hasPrefix("保存设置失败") == true {
            settingsError = nil
        }
    }

    // MARK: Refresh

    private enum RefreshOutcome: Sendable {
        case version(String?)
        case prefix(String?)
        case formulae(Result<[BrewPackage], Error>)
        case casks(Result<[BrewPackage], Error>)
        case outdated(Result<OutdatedReport, Error>)
    }

    private enum SecondaryOutcome: Sendable {
        case taps(Result<[BrewTap], Error>)
        case services(Result<[BrewServiceItem], Error>)
        case leaves(Result<[String], Error>)
    }

    /// Loads the core data needed for the first screen (version, prefix,
    /// installed formulae/casks, outdated report). Taps, services and leaves
    /// are loaded afterwards without blocking the first screen.
    func refresh(silent: Bool = false) async {
        if isRefreshing {
            // Coalesce concurrent refreshes: run once more after the current
            // one finishes instead of silently dropping the request.
            pendingRefresh = true
            return
        }
        guard let resolved = BrewEnvironment.locate(customPath: settings.brewPath) else {
            brewPath = nil
            snapshotCacheDate = nil
            refreshError = "未检测到 Homebrew。请先安装 Homebrew（https://brew.sh），或在「设置」中指定 brew 的路径。"
            hasLoadedOnce = true
            return
        }
        brewPath = resolved
        isRefreshing = true
        if !silent { refreshError = nil }

        let client = makeClient(explicitPath: resolved)
        let mode = settings.outdatedMode
        let customOutdatedArgs = settings.customOutdatedArgs
        let argsProblem = BrewCommands.outdatedArgumentProblem(customArgs: customOutdatedArgs)
        outdatedArgsProblem = argsProblem
        let appDir = settings.caskAppDir.trimmingCharacters(in: .whitespacesAndNewlines)
        let caskroom = BrewEnvironment.caskroomPath(brewPath: resolved)

        await withTaskGroup(of: RefreshOutcome.self) { group in
            group.addTask {
                .version(try? await client.brewVersion())
            }
            group.addTask {
                .prefix(try? await client.prefix())
            }
            group.addTask {
                do { return .formulae(.success(try await client.installedFormulae())) }
                catch { return .formulae(.failure(error)) }
            }
            group.addTask {
                do {
                    let list = try await client.installedCasks(
                        appDir: appDir.isEmpty ? "/Applications" : appDir,
                        caskroomPath: caskroom
                    )
                    return .casks(.success(list))
                } catch {
                    return .casks(.failure(error))
                }
            }
            if argsProblem == nil {
                group.addTask {
                    do { return .outdated(.success(try await client.outdated(mode: mode, customArgs: customOutdatedArgs))) }
                    catch { return .outdated(.failure(error)) }
                }
            }

            var problems: [String] = []
            for await outcome in group {
                switch outcome {
                case .version(let version):
                    if let version { brewVersion = version }
                case .prefix(let prefix):
                    if let prefix { brewPrefix = prefix }
                case .formulae(.success(let list)):
                    formulae = list
                case .formulae(.failure(let error)):
                    problems.append("读取已安装 Formula 失败：\(shortError(error))")
                case .casks(.success(let list)):
                    casks = list
                case .casks(.failure(let error)):
                    problems.append("读取已安装 Cask 失败：\(shortError(error))")
                case .outdated(.success(let report)):
                    outdatedReport = report
                    outdatedReportValid = true
                case .outdated(.failure(let error)):
                    outdatedReportValid = false
                    problems.append("检查更新失败：\(shortError(error))")
                }
                applyOutdated()
            }
            refreshError = problems.isEmpty ? nil : problems.joined(separator: "\n")
            if problems.isEmpty {
                snapshotCacheDate = nil
            }
        }

        isRefreshing = false
        hasLoadedOnce = true
        lastRefresh = Date()
        updateDockBadge()
        if refreshError == nil {
            saveRefreshCache()
        }

        scheduleSecondaryLoad(client: client)

        if pendingRefresh {
            pendingRefresh = false
            await refresh(silent: true)
        }
    }

    private func makeClient(explicitPath: String) -> BrewClient {
        BrewClient(
            executablePath: explicitPath,
            environment: BrewEnvironment.environment(brewPath: explicitPath, settings: settings)
        )
    }

    private func scheduleSecondaryLoad(client: BrewClient) {
        secondaryTask?.cancel()
        secondaryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await self?.loadSecondaryData(client: client)
        }
    }

    private func loadSecondaryData(client: BrewClient) async {
        await withTaskGroup(of: SecondaryOutcome.self) { group in
            group.addTask {
                do { return .taps(.success(try await client.taps())) }
                catch { return .taps(.failure(error)) }
            }
            group.addTask {
                do { return .services(.success(try await client.services())) }
                catch { return .services(.failure(error)) }
            }
            group.addTask {
                do { return .leaves(.success(try await client.leaves())) }
                catch { return .leaves(.failure(error)) }
            }
            for await outcome in group {
                if Task.isCancelled { break }
                switch outcome {
                case .taps(.success(let list)):
                    taps = list
                    tapsFreshAt = Date()
                case .taps(.failure):
                    break
                case .services(.success(let list)):
                    services = list
                    servicesFreshAt = Date()
                case .services(.failure):
                    break
                case .leaves(.success(let list)):
                    leaves = Set(list)
                    leavesFreshAt = Date()
                case .leaves(.failure):
                    break
                }
            }
        }
    }

    /// Secondary data is refreshed on demand when a page needs it and the
    /// cached copy is older than `maxAge`.
    func ensureTapsLoaded(maxAge: TimeInterval = 120) async {
        if let at = tapsFreshAt, Date().timeIntervalSince(at) < maxAge, !taps.isEmpty { return }
        guard let client = makeClient() else { return }
        if let list = try? await client.taps() {
            taps = list
            tapsFreshAt = Date()
        }
    }

    func ensureServicesLoaded(maxAge: TimeInterval = 30) async {
        if let at = servicesFreshAt, Date().timeIntervalSince(at) < maxAge { return }
        guard let client = makeClient() else { return }
        if let list = try? await client.services() {
            services = list
            servicesFreshAt = Date()
        }
    }

    func ensureLeavesLoaded(maxAge: TimeInterval = 300) async {
        if let at = leavesFreshAt, Date().timeIntervalSince(at) < maxAge, !leaves.isEmpty { return }
        guard let client = makeClient() else { return }
        if let list = try? await client.leaves() {
            leaves = Set(list)
            leavesFreshAt = Date()
        }
    }

    private func shortError(_ error: Error) -> String {
        let text = error.localizedDescription
        let line = text.split(separator: "\n").first.map(String.init) ?? text
        if line.count > 180 { return String(line.prefix(180)) + "…" }
        return line
    }

    private func applyOutdated() {
        let formulaMap = Dictionary(outdatedReport.formulae.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let caskMap = Dictionary(outdatedReport.casks.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })

        formulae = formulae.map { pkg in
            var updated = pkg
            if let item = formulaMap[pkg.name] {
                updated.outdated = true
                if !item.currentVersion.isEmpty { updated.latestVersion = item.currentVersion }
            } else if outdatedReportValid {
                updated.outdated = false
            }
            return updated
        }
        casks = casks.map { pkg in
            var updated = pkg
            if let item = caskMap[pkg.name] {
                updated.outdated = true
                if !item.currentVersion.isEmpty { updated.latestVersion = item.currentVersion }
            } else if outdatedReportValid {
                updated.outdated = false
            }
            return updated
        }
    }

    func refreshOutdatedOnly() async {
        guard let client = makeClient() else { return }
        if let problem = BrewCommands.outdatedArgumentProblem(customArgs: settings.customOutdatedArgs) {
            outdatedArgsProblem = problem
            refreshError = "检查更新已跳过：\(problem)"
            addLog("检查更新已跳过：\(problem)", level: .warning)
            return
        }
        outdatedArgsProblem = nil
        do {
            let report = try await client.outdated(mode: settings.outdatedMode, customArgs: settings.customOutdatedArgs)
            outdatedReport = report
            outdatedReportValid = true
            applyOutdated()
            lastRefresh = Date()
            updateDockBadge()
            saveRefreshCache()
            if refreshError?.hasPrefix("检查更新") == true { refreshError = nil }
            addLog("检查更新完成：\(report.count) 个可更新", level: .info)
        } catch {
            outdatedReportValid = false
            applyOutdated()
            updateDockBadge()
            addLog("检查更新失败：\(error.localizedDescription)", level: .error)
            refreshError = "检查更新失败：\(error.localizedDescription)"
        }
    }

    func refreshServices() async {
        guard let client = makeClient() else { return }
        if let list = try? await client.services() {
            services = list
            servicesFreshAt = Date()
        }
    }

    func refreshTaps() async {
        guard let client = makeClient() else { return }
        if let list = try? await client.taps() {
            taps = list
            tapsFreshAt = Date()
        }
    }

    private func updateDockBadge() {
        let count = outdatedCount
        NSApp?.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
    }

    // MARK: Operations

    func startOperation(
        title: String,
        args: [String],
        timeout: TimeInterval? = nil,
        refreshAfter: Bool = true,
        onComplete: (@MainActor (OperationOutcome) async -> Void)? = nil
    ) {
        startOperationSequence(
            title: title,
            steps: [OperationStep(title: title, args: args)],
            timeout: timeout,
            refreshAfter: refreshAfter,
            onComplete: onComplete
        )
    }

    func startOperationSequence(
        title: String,
        steps: [OperationStep],
        timeout: TimeInterval? = nil,
        refreshAfter: Bool = true,
        onComplete: (@MainActor (OperationOutcome) async -> Void)? = nil
    ) {
        guard !steps.isEmpty else { return }
        if operation?.isRunning == true {
            showOperationSheet = true
            addLog("已有操作正在运行，请等待完成或取消。", level: .warning)
            return
        }
        guard let client = makeClient() else {
            refreshError = "未找到 Homebrew，无法执行操作。"
            return
        }

        let id = UUID()
        let commandPreview = steps.map { BrewCommands.format($0.args) }.joined(separator: " && ")
        operation = OperationState(
            id: id,
            title: title,
            command: commandPreview,
            startedAt: Date(),
            steps: steps,
            timeout: timeout
        )
        showOperationSheet = true
        let startedAt = Date()
        lastOperationRefreshAfter = refreshAfter
        lastOperationOnComplete = onComplete
        addLog("▶ \(title)：\(commandPreview)", level: .info)

        operationTask = Task { [weak self] in
            guard let self else { return }
            var stepOutputs: [String] = []
            var overallSuccess = true
            var lastExit: Int32?
            var errorMessage: String?
            var executedAnyStep = false
            let promptBox = PromptBox()

            for (index, step) in steps.enumerated() {
                if Task.isCancelled { break }
                executedAnyStep = true
                if index > 0 {
                    self.appendOperationLine("", id: id)
                    self.appendOperationLine("==> \(step.title)", id: id)
                }
                do {
                    let result = try await client.run(step.args, timeout: timeout) { line in
                        if let prompt = BrewParsers.detectInteractivePrompt(in: line) {
                            promptBox.set(prompt)
                            Task { @MainActor [weak self] in
                                self?.cancelOperation()
                            }
                        }
                        Task { @MainActor [weak self] in
                            self?.appendOperationLine(line, id: id)
                        }
                    }
                    if !result.combinedOutput.isEmpty { stepOutputs.append(result.combinedOutput) }
                    lastExit = result.exitCode
                    if let prompt = promptBox.prompt ?? BrewParsers.detectInteractivePrompt(in: result.combinedOutput) {
                        promptBox.set(prompt)
                        overallSuccess = false
                        errorMessage = Self.interactivePromptMessage(prompt)
                        self.appendOperationLine(errorMessage ?? "", id: id)
                        break
                    }
                    if !result.succeeded {
                        overallSuccess = false
                        break
                    }
                } catch {
                    overallSuccess = false
                    errorMessage = error.localizedDescription
                    lastExit = nil
                    self.appendOperationLine(error.localizedDescription, id: id)
                    break
                }
            }

            if let prompt = promptBox.prompt {
                overallSuccess = false
                errorMessage = Self.interactivePromptMessage(prompt)
            } else if Task.isCancelled && errorMessage == nil {
                errorMessage = BrewShellError.cancelled.localizedDescription
                overallSuccess = false
            }

            let duration = Date().timeIntervalSince(startedAt)
            self.finishOperation(id: id, success: overallSuccess, exitCode: lastExit, errorMessage: errorMessage, duration: duration)

            let output = stepOutputs.joined(separator: "\n")
            if overallSuccess {
                self.addLog("✔ \(title) 完成（\(String(format: "%.1f", duration))s）", level: .success)
            } else {
                let reason = errorMessage ?? "退出码 \(lastExit ?? -1)"
                self.addLog("✘ \(title) 失败：\(reason)", level: .error)
            }
            let appInactive = NSApp?.isActive != true || !self.showOperationSheet
            if self.settings.notifyOnOperation && appInactive {
                let body: String
                if overallSuccess {
                    body = "\(title) 已完成（\(String(format: "%.1f", duration))s）"
                } else {
                    body = "\(title) 失败：\(errorMessage ?? "退出码 \(lastExit ?? -1)")"
                }
                Notifier.notify(title: overallSuccess ? "操作完成" : "操作失败", body: body)
            }

            // Always reconcile state after any step actually ran: success,
            // failure and cancellation can all leave the system changed.
            if refreshAfter && executedAnyStep {
                await self.refresh(silent: overallSuccess)
            }
            if let onComplete {
                await onComplete(OperationOutcome(succeeded: overallSuccess, exitCode: lastExit, output: output))
            }
            if self.operation?.id == id {
                self.operationTask = nil
            }
        }
    }

    private static func interactivePromptMessage(_ prompt: String) -> String {
        "命令需要交互输入（检测到 \(prompt)），已自动终止。请在终端中手动运行该命令，或确认已配置免密 sudo。"
    }

    func retryOperation() {
        guard let op = operation, !op.isRunning, !op.steps.isEmpty else { return }
        startOperationSequence(
            title: op.title,
            steps: op.steps,
            timeout: op.timeout,
            refreshAfter: lastOperationRefreshAfter,
            onComplete: lastOperationOnComplete
        )
    }

    private func appendOperationLine(_ line: String, id: UUID) {
        guard var op = operation, op.id == id, op.isRunning else { return }
        op.output.append(OperationLine(text: line))
        if op.output.count > 6000 {
            op.output.removeFirst(op.output.count - 6000)
        }
        operation = op
    }

    private func finishOperation(id: UUID, success: Bool, exitCode: Int32?, errorMessage: String?, duration: TimeInterval) {
        guard var op = operation, op.id == id else { return }
        op.isRunning = false
        op.succeeded = success
        op.exitCode = exitCode
        op.errorMessage = errorMessage
        op.finishedAt = Date()
        op.duration = duration
        operation = op
    }

    func cancelOperation() {
        operationTask?.cancel()
    }

    func dismissOperationSheet() {
        showOperationSheet = false
    }

    // MARK: Package actions

    func install(name: String, isCask: Bool) {
        let args = BrewCommands.install(name, isCask: isCask)
        startOperation(title: "安装 \(name)", args: args, timeout: nil, refreshAfter: true) { [weak self] outcome in
            guard let self, outcome.succeeded, isCask else { return }
            await self.postInstallCask(name: name)
        }
    }

    func install(_ package: BrewPackage) {
        install(name: package.name, isCask: package.isCask)
    }

    func reinstall(name: String, isCask: Bool) {
        let args = BrewCommands.reinstall(name, isCask: isCask)
        startOperation(title: "重新安装 \(name)", args: args, timeout: nil, refreshAfter: true) { [weak self] outcome in
            guard let self, outcome.succeeded, isCask else { return }
            await self.postInstallCask(name: name)
        }
    }

    func uninstall(_ package: BrewPackage, zap: Bool) {
        let args = BrewCommands.uninstall(package.name, isCask: package.isCask, zap: zap)
        startOperation(title: "卸载 \(package.name)", args: args, timeout: nil, refreshAfter: true)
    }

    func upgrade(_ package: BrewPackage) {
        let args = BrewCommands.upgrade(package.name, isCask: package.isCask, outdatedMode: settings.outdatedMode)
        startOperation(title: "升级 \(package.name)", args: args, timeout: nil, refreshAfter: true) { [weak self] outcome in
            guard let self, outcome.succeeded else { return }
            await self.postUpgrade(casks: package.isCask ? [package.name] : [])
        }
    }

    func upgradeSelected(_ packages: [BrewPackage]) {
        let selectedFormulae = packages.filter { !$0.isCask }.map(\.name)
        let selectedCasks = packages.filter { $0.isCask }.map(\.name)
        guard !selectedFormulae.isEmpty || !selectedCasks.isEmpty else { return }
        var steps: [OperationStep] = []
        if !selectedFormulae.isEmpty {
            steps.append(OperationStep(title: "升级 Formula", args: BrewCommands.upgradeSelected(selectedFormulae, isCask: false)))
        }
        if !selectedCasks.isEmpty {
            steps.append(OperationStep(
                title: "升级 Cask",
                args: BrewCommands.upgradeSelected(selectedCasks, isCask: true, outdatedMode: settings.outdatedMode)
            ))
        }
        let snapshot = packages.count > 1 ? makePreUpgradeSnapshot(label: "升级前自动快照") : nil
        if let snapshot {
            steps.insert(OperationStep(title: "创建升级前快照", args: BrewCommands.brewfileDump(path: snapshot.fileURL.path)), at: 0)
            failedUpgradeSnapshot = nil
        }
        startOperationSequence(title: "升级 \(packages.count) 个软件包", steps: steps, timeout: nil, refreshAfter: true) { [weak self] outcome in
            guard let self else { return }
            if snapshot != nil {
                self.refreshSnapshots()
                self.handlePreUpgradeOutcome(snapshot: snapshot, outcome: outcome)
            }
            guard outcome.succeeded else { return }
            await self.postUpgrade(casks: selectedCasks)
        }
    }

    func upgradeAllOutdated() {
        let outdated = outdatedPackages
        let hasFormulae = outdated.contains { !$0.isCask }
        let hasCasks = outdated.contains { $0.isCask }
        var steps: [OperationStep] = []
        if hasFormulae {
            steps.append(OperationStep(title: "升级全部 Formula", args: BrewCommands.upgradeAll(outdatedMode: settings.outdatedMode, kind: "formula")))
        }
        if hasCasks {
            steps.append(OperationStep(title: "升级全部 Cask", args: BrewCommands.upgradeAll(outdatedMode: settings.outdatedMode, kind: "cask")))
        }
        guard !steps.isEmpty else { return }
        let snapshot = outdated.count > 1 ? makePreUpgradeSnapshot(label: "升级前自动快照") : nil
        if let snapshot {
            steps.insert(OperationStep(title: "创建升级前快照", args: BrewCommands.brewfileDump(path: snapshot.fileURL.path)), at: 0)
            failedUpgradeSnapshot = nil
        }
        let caskNames = outdated.filter(\.isCask).map(\.name)
        startOperationSequence(title: "升级全部可更新软件包", steps: steps, timeout: nil, refreshAfter: true) { [weak self] outcome in
            guard let self else { return }
            if snapshot != nil {
                self.refreshSnapshots()
                self.handlePreUpgradeOutcome(snapshot: snapshot, outcome: outcome)
            }
            guard outcome.succeeded else { return }
            await self.postUpgrade(casks: caskNames)
        }
    }

    private func makePreUpgradeSnapshot(label: String) -> BrewSnapshot? {
        guard settings.snapshotBeforeUpgrade else { return nil }
        do {
            try SnapshotStore.ensureDirectory()
        } catch {
            addLog("无法创建升级前快照目录：\(error.localizedDescription)", level: .warning)
            return nil
        }
        let fileName = SnapshotStore.makeFileName(label: label)
        let url = SnapshotStore.fileURL(for: fileName)
        return BrewSnapshot(fileName: fileName, label: label, createdAt: Date(), size: 0, fileURL: url)
    }

    private func handlePreUpgradeOutcome(snapshot: BrewSnapshot?, outcome: OperationOutcome) {
        guard let snapshot else { return }
        if outcome.succeeded {
            addLog("升级前快照已保存：\(snapshot.fileName)", level: .info)
        } else if FileManager.default.fileExists(atPath: snapshot.fileURL.path) {
            failedUpgradeSnapshot = snapshot
            addLog("升级失败，已保留升级前快照 \(snapshot.fileName)，可在操作窗口或「可更新」页面一键恢复。", level: .warning)
        }
    }

    func restoreFailedUpgradeSnapshot() {
        guard let snapshot = failedUpgradeSnapshot else { return }
        restoreSnapshot(snapshot, cleanup: true)
        failedUpgradeSnapshot = nil
    }

    func dismissFailedUpgradeSnapshot() {
        failedUpgradeSnapshot = nil
    }

    func reverseDependents(of name: String) -> [String] {
        (formulae + casks)
            .filter { pkg in
                pkg.name != name && (pkg.dependencies.contains(name) || pkg.caskDependencies.contains(name))
            }
            .map(\.name)
            .sorted()
    }

    func loadDependencyTree(for name: String) async -> String {
        guard let client = makeClient() else { return "未找到 Homebrew" }
        do {
            let result = try await client.run(BrewCommands.depsTree(name), timeout: 60)
            let text = result.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? (result.succeeded ? "没有依赖。" : "命令失败（退出码 \(result.exitCode)）") : text
        } catch {
            return "查询依赖树失败：\(error.localizedDescription)"
        }
    }

    func loadUsesInstalled(for name: String) async -> Result<[String], Error> {
        guard let client = makeClient() else {
            return .failure(BrewClientError.commandFailed(command: "brew uses --installed", output: "未找到 Homebrew"))
        }
        do {
            let result = try await client.run(BrewCommands.usesInstalled(name), timeout: 120)
            if !result.succeeded, result.combinedOutput.contains("Error") {
                return .failure(BrewClientError.commandFailed(command: "brew uses --installed \(name)", output: result.combinedOutput))
            }
            return .success(BrewParsers.parseNameList(result.stdout))
        } catch {
            return .failure(error)
        }
    }

    private func postUpgrade(casks names: [String]) async {
        for name in names {
            await postInstallCask(name: name)
        }
        if settings.autoCleanup {
            await autoCleanupIfNeeded()
        }
    }

    /// `--no-quarantine` is normally applied through `HOMEBREW_CASK_OPTS`.
    /// Only if the app still carries a quarantine attribute do we fall back to
    /// `xattr` and warn the user that the Homebrew option didn't take effect.
    private func postInstallCask(name: String) async {
        guard settings.noQuarantine, let client = makeClient() else { return }
        let paths = casks.first(where: { $0.name == name })?.appPaths ?? []
        guard !paths.isEmpty else { return }
        let env = BrewEnvironment.environment(brewPath: client.executablePath, settings: settings)
        var removedAny = false
        for path in paths where FileManager.default.fileExists(atPath: path) {
            let check = try? await BrewShell.run(
                executablePath: "/usr/bin/xattr",
                arguments: ["-p", "com.apple.quarantine", path],
                environment: env,
                timeout: 20
            )
            guard check?.succeeded == true else { continue }
            addLog("HOMEBREW_CASK_OPTS 的隔离选项未生效，回退移除隔离属性：\(path)", level: .warning)
            do {
                let result = try await BrewShell.run(
                    executablePath: "/usr/bin/xattr",
                    arguments: ["-dr", "com.apple.quarantine", path],
                    environment: env,
                    timeout: 60
                )
                if result.succeeded {
                    removedAny = true
                    addLog("已回退移除隔离属性：\(path)", level: .info)
                } else if !result.combinedOutput.lowercased().contains("no such xattr") {
                    addLog("移除隔离属性失败（\(path)）：\(result.combinedOutput)", level: .warning)
                }
            } catch {
                addLog("移除隔离属性失败（\(path)）：\(error.localizedDescription)", level: .warning)
            }
        }
        if removedAny {
            addLog("已完成 Cask 安装后处理（xattr 回退）：\(name)", level: .success)
        }
    }

    private func autoCleanupIfNeeded() async {
        guard settings.autoCleanup, let client = makeClient() else { return }
        addLog("自动清理旧版本…", level: .info)
        if let result = try? await client.run(["cleanup"], timeout: 300) {
            if result.succeeded {
                addLog("自动清理完成", level: .success)
            } else {
                addLog("自动清理失败：\(shortError(BrewClientError.commandFailed(command: "brew cleanup", output: result.combinedOutput)))", level: .warning)
            }
        }
    }

    func pin(_ package: BrewPackage) {
        startOperation(title: "固定 \(package.name)", args: BrewCommands.pin(package.name), timeout: 90, refreshAfter: true)
    }

    func unpin(_ package: BrewPackage) {
        startOperation(title: "取消固定 \(package.name)", args: BrewCommands.unpin(package.name), timeout: 90, refreshAfter: true)
    }

    func pinAll(_ packages: [BrewPackage]) {
        let names = packages.filter { !$0.isCask }.map(\.name)
        guard !names.isEmpty else { return }
        startOperation(title: "固定 \(names.count) 个软件包", args: BrewCommands.pinAll(names), timeout: 120, refreshAfter: true)
    }

    func unpinAll(_ packages: [BrewPackage]) {
        let names = packages.filter { !$0.isCask }.map(\.name)
        guard !names.isEmpty else { return }
        startOperation(title: "取消固定 \(names.count) 个软件包", args: BrewCommands.unpinAll(names), timeout: 120, refreshAfter: true)
    }

    func uninstallSelected(_ packages: [BrewPackage]) {
        let formulaNames = packages.filter { !$0.isCask }.map(\.name)
        let caskNames = packages.filter(\.isCask).map(\.name)
        guard !formulaNames.isEmpty || !caskNames.isEmpty else { return }
        var steps: [OperationStep] = []
        if !formulaNames.isEmpty {
            steps.append(OperationStep(title: "卸载 \(formulaNames.count) 个 Formula", args: BrewCommands.uninstallAll(formulaNames, isCask: false)))
        }
        if !caskNames.isEmpty {
            steps.append(OperationStep(title: "卸载 \(caskNames.count) 个 Cask", args: BrewCommands.uninstallAll(caskNames, isCask: true)))
        }
        startOperationSequence(title: "卸载 \(packages.count) 个软件包", steps: steps, timeout: nil, refreshAfter: true)
    }

    func toggleFavorite(_ package: BrewPackage) {
        if let index = settings.favorites.firstIndex(of: package.id) {
            settings.favorites.remove(at: index)
        } else {
            settings.favorites.append(package.id)
        }
    }

    // MARK: Discover

    func searchCatalog(query: String, isCask: Bool) async throws -> [String] {
        guard let client = makeClient() else {
            throw BrewClientError.commandFailed(command: "brew search", output: "未找到 Homebrew")
        }
        return try await client.search(query: query, isCask: isCask)
    }

    func loadRemoteInfo(name: String, isCask: Bool) async throws -> RemotePackageInfo? {
        guard let client = makeClient() else { return nil }
        return try await client.remoteInfo(name: name, isCask: isCask)
    }

    // MARK: Adopt existing apps

    func scanAdoptableApps() async {
        guard !isScanningAdoptable else { return }
        guard let client = makeClient() else {
            adoptScanError = "未检测到 Homebrew，无法扫描应用。"
            hasScannedAdoptable = true
            return
        }
        isScanningAdoptable = true
        adoptScanProgress = "准备扫描…"
        if adoptScanError != nil { adoptScanError = nil }
        do {
            let appDir = settings.caskAppDir.trimmingCharacters(in: .whitespacesAndNewlines)
            let result = try await AppAdoptionScanner.scan(
                client: client,
                appDir: appDir.isEmpty ? "/Applications" : appDir
            ) { [weak self] message in
                Task { @MainActor [weak self] in
                    self?.adoptScanProgress = message
                }
            }
            adoptResult = result
            hasScannedAdoptable = true
            addLog("扫描可纳入管理的应用：\(result.candidates.count) 个候选，\(result.homebrewManagedCount) 个已由 Homebrew 管理", level: .info)
        } catch {
            adoptScanError = "扫描失败：\(error.localizedDescription)"
            hasScannedAdoptable = true
        }
        adoptScanProgress = nil
        isScanningAdoptable = false
    }

    func adopt(_ app: AdoptableApp) {
        let args = BrewCommands.adoptCask(token: app.token)
        startOperation(title: "纳入管理 \(app.name)", args: args, timeout: nil, refreshAfter: true) { [weak self] outcome in
            guard let self, outcome.succeeded else { return }
            await self.postInstallCask(name: app.token)
            await self.scanAdoptableApps()
        }
    }

    /// Batch adoption is only offered for apps whose installed version matches
    /// the cask, so a single Homebrew invocation can adopt all of them.
    func adoptBatch(_ apps: [AdoptableApp]) {
        guard !apps.isEmpty else { return }
        if apps.count == 1 {
            adopt(apps[0])
            return
        }
        let tokens = apps.map(\.token)
        let args = BrewCommands.adoptCasks(tokens: tokens)
        startOperation(title: "批量纳入 \(apps.count) 个应用", args: args, timeout: nil, refreshAfter: true) { [weak self] outcome in
            guard let self, outcome.succeeded else { return }
            for token in tokens {
                await self.postInstallCask(name: token)
            }
            await self.scanAdoptableApps()
        }
    }

    // MARK: Taps

    func addTap(name: String, url: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        startOperation(title: "添加 Tap \(trimmed)", args: BrewCommands.tap(name: trimmed, url: url), timeout: nil, refreshAfter: true)
    }

    func removeTap(_ tap: BrewTap, force: Bool) {
        startOperation(title: "移除 Tap \(tap.name)", args: BrewCommands.untap(name: tap.name, force: force), timeout: 180, refreshAfter: true)
    }

    func setTapTrust(_ tap: BrewTap, trusted: Bool) {
        startOperation(
            title: trusted ? "信任 Tap \(tap.name)" : "取消信任 Tap \(tap.name)",
            args: trusted ? BrewCommands.trust(name: tap.name) : BrewCommands.untrust(name: tap.name),
            timeout: 120,
            refreshAfter: false
        ) { [weak self] _ in
            await self?.refreshTaps()
        }
    }

    // MARK: Services

    func serviceAction(_ action: ServiceAction, on name: String) {
        startOperation(
            title: "\(action.title)服务 \(name)",
            args: BrewCommands.service(action.rawValue, name: name),
            timeout: 180,
            refreshAfter: false
        ) { [weak self] _ in
            await self?.refreshServices()
        }
    }

    func loadServiceInfo(name: String) async -> String {
        guard let client = makeClient() else { return "未找到 Homebrew" }
        do {
            return try await client.serviceInfo(name: name)
        } catch {
            return error.localizedDescription
        }
    }

    func cleanupServices() {
        startOperation(title: "清理失效服务", args: BrewCommands.servicesCleanup(), timeout: 120, refreshAfter: false) { [weak self] _ in
            await self?.refreshServices()
        }
    }

    /// A service is considered auto-start when launchd reports it as started /
    /// scheduled, or its plist has `RunAtLoad` enabled.
    func serviceAutoStart(_ service: BrewServiceItem) -> Bool {
        if service.isRunning { return true }
        return BrewParsers.plistRunAtLoad(plistPath: service.file) ?? false
    }

    /// Log files written by the launchd service (plist StandardOut/ErrorPath
    /// plus files in `~/Library/Logs/Homebrew/<name>`).
    func serviceLogFiles(for service: BrewServiceItem) -> [URL] {
        let fm = FileManager.default
        var urls: [URL] = []
        var seen = Set<String>()
        func add(_ url: URL) {
            let path = url.standardizedFileURL.path
            if seen.insert(path).inserted && fm.fileExists(atPath: path) {
                urls.append(url)
            }
        }
        for path in BrewParsers.parseServiceLogPaths(plistPath: service.file) {
            add(URL(fileURLWithPath: path))
        }
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Logs/Homebrew/\(service.name)", isDirectory: true)
        if let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
            for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let isRegular = (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
                if isRegular { add(file) }
            }
        }
        return urls
    }

    func serviceLogDirectory(for service: BrewServiceItem) -> URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Logs/Homebrew/\(service.name)", isDirectory: true)
    }

    // MARK: Maintenance

    func runDoctor() {
        startOperation(title: "brew doctor", args: ["doctor"], timeout: 180, refreshAfter: false) { [weak self] outcome in
            self?.maintenanceOutputs[.doctor] = outcome.output.isEmpty ? "(无输出)" : outcome.output
        }
    }

    func runCleanupPreview() {
        Task { await runPreview(.cleanup) }
    }

    func runAutoremovePreview() {
        Task { await runPreview(.autoremove) }
    }

    private func runPreview(_ task: MaintenanceTask) async {
        guard previewRunning == nil, let client = makeClient() else { return }
        previewRunning = task
        defer { previewRunning = nil }
        do {
            let result = try await client.run(task.previewArgs, timeout: 180)
            let text = result.combinedOutput
            maintenanceOutputs[task] = text.isEmpty ? (result.succeeded ? "没有需要处理的内容。" : "命令失败（退出码 \(result.exitCode)）") : text
        } catch {
            maintenanceOutputs[task] = "预览失败：\(error.localizedDescription)"
        }
    }

    func runDoctorOrPreview() {
        runDoctor()
    }

    func runCleanup() {
        startOperation(title: "清理旧版本", args: ["cleanup"], timeout: 600, refreshAfter: true) { [weak self] outcome in
            self?.maintenanceOutputs[.cleanup] = outcome.output.isEmpty ? "(无输出)" : outcome.output
        }
    }

    func runAutoremove() {
        startOperation(title: "移除未使用的依赖", args: ["autoremove"], timeout: 600, refreshAfter: true) { [weak self] outcome in
            self?.maintenanceOutputs[.autoremove] = outcome.output.isEmpty ? "(无输出)" : outcome.output
        }
    }

    func updateHomebrew() {
        startOperation(title: "更新 Homebrew", args: ["update"], timeout: 600, refreshAfter: true) { [weak self] outcome in
            guard let self, outcome.succeeded else { return }
            self.settings.lastBrewUpdate = Date()
        }
    }

    func updateHomebrewAndCheck() {
        startOperation(title: "更新 Homebrew 并检查更新", args: ["update"], timeout: 600, refreshAfter: false) { [weak self] outcome in
            guard let self, outcome.succeeded else { return }
            self.settings.lastBrewUpdate = Date()
            await self.refreshOutdatedOnly()
        }
    }

    // MARK: Brewfile & snapshots

    func exportBrewfile(to url: URL) {
        startOperation(title: "导出 Brewfile", args: BrewCommands.brewfileDump(path: url.path), timeout: 180, refreshAfter: false) { [weak self] outcome in
            if outcome.succeeded {
                self?.addLog("已导出 Brewfile 到 \(url.path)", level: .success)
            }
        }
    }

    func makeBrewfilePreview(at url: URL) -> Result<BrewfilePreview, Error> {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
            guard size <= 2 * 1024 * 1024 else {
                throw NSError(domain: "BrewTea", code: 1, userInfo: [NSLocalizedDescriptionKey: "Brewfile 过大（超过 2 MB），已拒绝读取。"])
            }
            let content = try String(contentsOf: url, encoding: .utf8)
            let formulaNames = Set(formulae.map { $0.name.lowercased() })
            let caskNames = Set(casks.map { $0.name.lowercased() })
            let tapNames = Set(taps.map { $0.name.lowercased() })
            return .success(BrewParsers.buildBrewfilePreview(
                path: url.path,
                content: content,
                installedFormulae: formulaNames,
                installedCasks: caskNames,
                installedTaps: tapNames
            ))
        } catch {
            return .failure(error)
        }
    }

    /// Computes what restoring `snapshot` would add (missing locally) and which
    /// locally installed packages are not part of the snapshot.
    func makeSnapshotRestorePreview(for snapshot: BrewSnapshot) -> Result<BrewParsers.SnapshotRestoreDiff, Error> {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: snapshot.fileURL.path)
            let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
            guard size <= 2 * 1024 * 1024 else {
                throw NSError(domain: "BrewTea", code: 1, userInfo: [NSLocalizedDescriptionKey: "快照文件过大（超过 2 MB），已拒绝读取。"])
            }
            let content = try String(contentsOf: snapshot.fileURL, encoding: .utf8)
            let diff = BrewParsers.snapshotRestoreDiff(
                snapshotContent: content,
                installedFormulae: Set(formulae.map { $0.name.lowercased() }),
                installedCasks: Set(casks.map { $0.name.lowercased() }),
                installedTaps: Set(taps.map { $0.name.lowercased() })
            )
            return .success(diff)
        } catch {
            return .failure(error)
        }
    }

    func importBrewfile(path: String, cleanup: Bool) {
        startOperation(title: "导入 Brewfile", args: BrewCommands.brewfileInstall(path: path, cleanup: cleanup), timeout: nil, refreshAfter: true)
    }

    func refreshSnapshots() {
        snapshots = SnapshotStore.list()
    }

    func createSnapshot(label: String) {
        do {
            try SnapshotStore.ensureDirectory()
        } catch {
            refreshError = "无法创建快照目录：\(error.localizedDescription)"
            return
        }
        let fileName = SnapshotStore.makeFileName(label: label)
        let url = SnapshotStore.fileURL(for: fileName)
        startOperation(title: "创建快照", args: BrewCommands.brewfileDump(path: url.path), timeout: 180, refreshAfter: false) { [weak self] outcome in
            guard let self else { return }
            if outcome.succeeded {
                self.refreshSnapshots()
                self.addLog("已创建快照：\(fileName)", level: .success)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    func restoreSnapshot(_ snapshot: BrewSnapshot, cleanup: Bool) {
        let name = snapshot.label.isEmpty ? snapshot.fileName : snapshot.label
        startOperation(
            title: "恢复快照 \(name)",
            args: BrewCommands.brewfileInstall(path: snapshot.fileURL.path, cleanup: cleanup),
            timeout: nil,
            refreshAfter: true
        )
    }

    func deleteSnapshot(_ snapshot: BrewSnapshot) {
        do {
            try SnapshotStore.delete(snapshot)
            refreshSnapshots()
            addLog("已删除快照：\(snapshot.fileName)", level: .info)
        } catch {
            refreshError = "删除快照失败：\(error.localizedDescription)"
        }
    }

    // MARK: Logs

    var totalLogCount: Int { allLogs.count }

    func addLog(_ message: String, level: LogLevel = .info) {
        let entry = LogEntry(date: Date(), level: level, message: message)
        allLogs.append(entry)
        if allLogs.count > Self.logMemoryLimit {
            allLogs.removeFirst(allLogs.count - Self.logMemoryLimit)
        }
        logs.append(entry)
        if logs.count > Self.logMemoryLimit {
            logs.removeFirst(logs.count - Self.logMemoryLimit)
        }
        if allLogs.count > logs.count {
            hasOlderLogs = true
        }
        LogStore.append(date: entry.date, level: level.rawValue, message: message)
    }

    /// Loads the next older page of persisted logs into `logs`.
    func loadOlderLogs() {
        guard hasOlderLogs else { return }
        let newCount = min(allLogs.count, logs.count + Self.logPageSize)
        logs = Array(allLogs.suffix(newCount))
        hasOlderLogs = allLogs.count > logs.count
    }

    func clearLogs() {
        allLogs.removeAll()
        logs.removeAll()
        hasOlderLogs = false
        LogStore.clear()
    }

    /// Plain-text export of exactly the log entries currently loaded in the
    /// UI, so copy / export match what the Logs page shows.
    func logsText() -> String {
        let records = logs.map { PersistedLogRecord(date: $0.date, level: $0.level.rawValue, message: $0.message) }
        return LogStore.format(records)
    }

    // MARK: Settings helpers

    func resetSettings() {
        let favorites = settings.favorites
        var fresh = AppSettings()
        fresh.favorites = favorites
        settingsSaveTask?.cancel()
        settingsSaveTask = nil
        settings = fresh
        settingsError = nil
        persistSettingsNow()
        BrewEnvironment.resetAutoDetectionCache()
        if let landing = SidebarItem(rawValue: fresh.landingView) {
            selectedItem = landing
        }
        scheduleAutoRefresh()
        Task { [weak self] in
            await self?.refresh()
        }
    }
}
