import Foundation

public struct MirrorPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let domain: String

    public init(id: String, name: String, domain: String) {
        self.id = id
        self.name = name
        self.domain = domain
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    // General
    public var appearance: String = "system"          // system | light | dark
    public var landingView: String = "dashboard"
    public var autoRefresh: Bool = true
    public var autoRefreshMinutes: Int = 30

    // Homebrew
    public var brewPath: String = ""

    // Network
    public var proxy: String = ""
    public var mirrorPreset: String = "official"
    public var customBottleDomain: String = ""

    // Updates
    public var outdatedMode: String = BrewCommands.outdatedModeNone
    public var customOutdatedArgs: String = ""

    // Casks
    public var noQuarantine: Bool = false
    public var autoCleanup: Bool = false
    public var caskAppDir: String = ""
    public var customCaskOpts: String = ""

    // Safety / notifications
    public var snapshotBeforeUpgrade: Bool = true
    public var notifyOnOperation: Bool = true
    public var notifyOnAutoRefresh: Bool = true
    public var checkForAppUpdates: Bool = true
    public var lastUpdateCheck: Date?
    public var lastBrewUpdate: Date?

    // Personalization
    public var favorites: [String] = []

    public init() {}

    /// Tolerant decoding: missing keys fall back to defaults so partial or
    /// older settings files never wipe the user's configuration.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        appearance = try c.decodeIfPresent(String.self, forKey: .appearance) ?? defaults.appearance
        landingView = try c.decodeIfPresent(String.self, forKey: .landingView) ?? defaults.landingView
        autoRefresh = try c.decodeIfPresent(Bool.self, forKey: .autoRefresh) ?? defaults.autoRefresh
        autoRefreshMinutes = try c.decodeIfPresent(Int.self, forKey: .autoRefreshMinutes) ?? defaults.autoRefreshMinutes
        brewPath = try c.decodeIfPresent(String.self, forKey: .brewPath) ?? defaults.brewPath
        proxy = try c.decodeIfPresent(String.self, forKey: .proxy) ?? defaults.proxy
        mirrorPreset = try c.decodeIfPresent(String.self, forKey: .mirrorPreset) ?? defaults.mirrorPreset
        customBottleDomain = try c.decodeIfPresent(String.self, forKey: .customBottleDomain) ?? defaults.customBottleDomain
        outdatedMode = try c.decodeIfPresent(String.self, forKey: .outdatedMode) ?? defaults.outdatedMode
        customOutdatedArgs = try c.decodeIfPresent(String.self, forKey: .customOutdatedArgs) ?? defaults.customOutdatedArgs
        noQuarantine = try c.decodeIfPresent(Bool.self, forKey: .noQuarantine) ?? defaults.noQuarantine
        autoCleanup = try c.decodeIfPresent(Bool.self, forKey: .autoCleanup) ?? defaults.autoCleanup
        caskAppDir = try c.decodeIfPresent(String.self, forKey: .caskAppDir) ?? defaults.caskAppDir
        customCaskOpts = try c.decodeIfPresent(String.self, forKey: .customCaskOpts) ?? defaults.customCaskOpts
        snapshotBeforeUpgrade = try c.decodeIfPresent(Bool.self, forKey: .snapshotBeforeUpgrade) ?? defaults.snapshotBeforeUpgrade
        notifyOnOperation = try c.decodeIfPresent(Bool.self, forKey: .notifyOnOperation) ?? defaults.notifyOnOperation
        notifyOnAutoRefresh = try c.decodeIfPresent(Bool.self, forKey: .notifyOnAutoRefresh) ?? defaults.notifyOnAutoRefresh
        checkForAppUpdates = try c.decodeIfPresent(Bool.self, forKey: .checkForAppUpdates) ?? defaults.checkForAppUpdates
        lastUpdateCheck = try c.decodeIfPresent(Date.self, forKey: .lastUpdateCheck)
        lastBrewUpdate = try c.decodeIfPresent(Date.self, forKey: .lastBrewUpdate)
        favorites = try c.decodeIfPresent([String].self, forKey: .favorites) ?? defaults.favorites
    }

    public static let autoRefreshMinuteOptions = [5, 10, 15, 30, 60, 120, 240]

    /// Picker options that always include the stored value, even if it was
    /// set manually to something outside the presets.
    public static func autoRefreshOptions(including value: Int) -> [Int] {
        var options = autoRefreshMinuteOptions
        if value > 0 && !options.contains(value) {
            options.append(value)
            options.sort()
        }
        return options
    }

    public static let mirrorPresets: [MirrorPreset] = [
        MirrorPreset(id: "official", name: "官方源（默认）", domain: ""),
        MirrorPreset(id: "tuna", name: "清华大学 TUNA", domain: "https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles"),
        MirrorPreset(id: "ustc", name: "中国科学技术大学 USTC", domain: "https://mirrors.ustc.edu.cn/homebrew-bottles"),
        MirrorPreset(id: "aliyun", name: "阿里云", domain: "https://mirrors.aliyun.com/homebrew/homebrew-bottles"),
        MirrorPreset(id: "bfsu", name: "北京外国语大学 BFSU", domain: "https://mirrors.bfsu.edu.cn/homebrew-bottles"),
    ]

    public static let outdatedModes: [(id: String, name: String, hint: String)] = [
        (BrewCommands.outdatedModeNone, "标准模式", "只检查普通更新"),
        (BrewCommands.outdatedModeGreedy, "包含自动更新的 Cask（--greedy）", "同时检查带自动更新能力的 Cask"),
        (BrewCommands.outdatedModeGreedyAutoUpdates, "仅自动更新的 Cask（--greedy-auto-updates）", "只额外检查自动更新的 Cask"),
    ]

    public var effectiveBottleDomain: String? {
        let custom = customBottleDomain.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        let preset = Self.mirrorPresets.first(where: { $0.id == mirrorPreset })?.domain ?? ""
        return preset.isEmpty ? nil : preset
    }

    public var caskOptions: [String] {
        BrewCommands.caskOptionsEnv(
            appDir: caskAppDir,
            noQuarantine: noQuarantine,
            customOpts: customCaskOpts
        )
    }

    public var outdatedArgs: [String] {
        BrewCommands.outdated(mode: outdatedMode, customArgs: customOutdatedArgs)
    }

    public func isFavorite(_ package: BrewPackage) -> Bool {
        favorites.contains(packageKey(package))
    }

    public func packageKey(_ package: BrewPackage) -> String {
        package.id
    }
}

public enum SettingsStore {
    public static var directory: URL {
        if let override = ProcessInfo.processInfo.environment["BREWTEA_CONFIG_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("BrewTea", isDirectory: true)
    }

    public static var settingsURL: URL {
        directory.appendingPathComponent("settings.json")
    }

    public static var backupURL: URL {
        directory.appendingPathComponent("settings.json.bak")
    }

    public struct LoadResult: Sendable {
        public let settings: AppSettings
        /// Set when the on-disk settings file could not be decoded and was
        /// copied here before falling back to defaults.
        public let corruptBackupURL: URL?
    }

    public static func load() -> AppSettings {
        loadWithDiagnostics().settings
    }

    public static func loadWithDiagnostics() -> LoadResult {
        guard let data = try? Data(contentsOf: settingsURL) else {
            return LoadResult(settings: AppSettings(), corruptBackupURL: nil)
        }
        if let settings = try? JSONDecoder().decode(AppSettings.self, from: data) {
            return LoadResult(settings: settings, corruptBackupURL: nil)
        }
        let backup = backupURL
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: backup, options: .atomic)
        return LoadResult(settings: AppSettings(), corruptBackupURL: backup)
    }

    @discardableResult
    public static func save(_ settings: AppSettings) -> Bool {
        saveReportingError(settings) == nil
    }

    /// Returns `nil` on success, or a human readable error description.
    public static func saveReportingError(_ settings: AppSettings) -> String? {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(settings)
            try data.write(to: settingsURL, options: .atomic)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
