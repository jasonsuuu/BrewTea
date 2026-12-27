import XCTest
@testable import BrewTeaCore

final class SettingsAndStoresTests: XCTestCase {
    func testDefaultSettings() {
        let s = AppSettings()
        XCTAssertEqual(s.appearance, "system")
        XCTAssertEqual(s.landingView, "dashboard")
        XCTAssertTrue(s.autoRefresh)
        XCTAssertEqual(s.autoRefreshMinutes, 30)
        XCTAssertEqual(s.outdatedMode, BrewCommands.outdatedModeNone)
        XCTAssertNil(s.effectiveBottleDomain)
        XCTAssertEqual(s.caskOptions, [])
        XCTAssertEqual(s.outdatedArgs, ["outdated", "--json=v2"])
    }

    func testMirrorPresetAndCustomOverride() {
        var s = AppSettings()
        s.mirrorPreset = "tuna"
        XCTAssertEqual(s.effectiveBottleDomain, "https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles")
        s.customBottleDomain = " https://mirror.example.com/bottles "
        XCTAssertEqual(s.effectiveBottleDomain, "https://mirror.example.com/bottles")
        s.customBottleDomain = "   "
        s.mirrorPreset = "official"
        XCTAssertNil(s.effectiveBottleDomain)
    }

    func testCaskOptions() {
        var s = AppSettings()
        s.caskAppDir = "/Volumes/Apps"
        s.customCaskOpts = "--no-binaries  --require-sha"
        XCTAssertEqual(s.caskOptions, ["--appdir=/Volumes/Apps", "--no-binaries", "--require-sha"])

        // An explicit --appdir in custom opts is ignored when caskAppDir is set.
        s.customCaskOpts = "--appdir=/Other --no-quarantine"
        XCTAssertEqual(s.caskOptions, ["--appdir=/Volumes/Apps", "--no-quarantine"])

        s.caskAppDir = ""
        XCTAssertEqual(s.caskOptions, ["--appdir=/Other", "--no-quarantine"])
    }

    func testCaskOptionsNoQuarantineAndSpacedAppDir() {
        var s = AppSettings()
        s.noQuarantine = true
        s.caskAppDir = "/Applications/My Apps"
        XCTAssertEqual(s.caskOptions, ["--appdir='/Applications/My Apps'", "--no-quarantine"])
        let env = BrewEnvironment.environment(
            brewPath: "/opt/homebrew/bin/brew",
            settings: s,
            base: ["PATH": "/usr/bin:/bin"]
        )
        XCTAssertEqual(env["HOMEBREW_CASK_OPTS"], "--appdir='/Applications/My Apps' --no-quarantine")

        // Custom opts already containing --no-quarantine don't duplicate it.
        s.noQuarantine = true
        s.customCaskOpts = "--no-quarantine"
        XCTAssertEqual(s.caskOptions.filter { $0 == "--no-quarantine" }.count, 1)

        // Without any cask options the env key is omitted entirely.
        let plain = BrewEnvironment.environment(brewPath: "/opt/homebrew/bin/brew", settings: AppSettings(), base: ["PATH": "/usr/bin"])
        XCTAssertNil(plain["HOMEBREW_CASK_OPTS"])
    }

    func testAutoRefreshOptionsIncludeArbitraryStoredValue() {
        XCTAssertEqual(AppSettings.autoRefreshOptions(including: 30), [5, 10, 15, 30, 60, 120, 240])
        XCTAssertEqual(AppSettings.autoRefreshOptions(including: 45), [5, 10, 15, 30, 45, 60, 120, 240])
        XCTAssertEqual(AppSettings.autoRefreshOptions(including: 300), [5, 10, 15, 30, 60, 120, 240, 300])
        // Invalid values are ignored instead of being added.
        XCTAssertEqual(AppSettings.autoRefreshOptions(including: 0), AppSettings.autoRefreshMinuteOptions)
    }

    func testOutdatedArgsFromSettings() {
        var s = AppSettings()
        s.outdatedMode = "greedy"
        s.customOutdatedArgs = "--verbose"
        XCTAssertEqual(s.outdatedArgs, ["outdated", "--json=v2", "--greedy", "--verbose"])
    }

    func testEnvironmentOverlay() {
        var s = AppSettings()
        s.proxy = "http://127.0.0.1:7890"
        s.mirrorPreset = "ustc"
        s.caskAppDir = "/Applications/Custom"
        let env = BrewEnvironment.environment(
            brewPath: "/opt/homebrew/bin/brew",
            settings: s,
            base: ["PATH": "/usr/bin:/bin", "HOME": "/Users/test"]
        )
        XCTAssertEqual(env["HOME"], "/Users/test")
        XCTAssertTrue(env["PATH"]?.hasPrefix("/opt/homebrew/bin:") ?? false)
        XCTAssertTrue(env["PATH"]?.contains("/usr/bin") ?? false)
        XCTAssertEqual(env["LANG"], "en_US.UTF-8")
        XCTAssertEqual(env["LC_ALL"], "en_US.UTF-8")
        XCTAssertEqual(env["HOMEBREW_NO_AUTO_UPDATE"], "1")
        XCTAssertEqual(env["HOMEBREW_NO_ANALYTICS"], "1")
        XCTAssertEqual(env["HOMEBREW_COLOR"], "0")
        XCTAssertEqual(env["NO_COLOR"], "1")
        XCTAssertNil(env["HOMEBREW_NONINTERACTIVE"])
        for key in ["http_proxy", "https_proxy", "all_proxy", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"] {
            XCTAssertEqual(env[key], "http://127.0.0.1:7890", key)
        }
        XCTAssertEqual(env["HOMEBREW_BOTTLE_DOMAIN"], "https://mirrors.ustc.edu.cn/homebrew-bottles")
        XCTAssertEqual(env["HOMEBREW_CASK_OPTS"], "--appdir=/Applications/Custom")
    }

    func testEnvironmentOmitsOptionalKeysWhenUnset() {
        let env = BrewEnvironment.environment(brewPath: "/usr/local/bin/brew", settings: AppSettings(), base: ["PATH": "/usr/bin"])
        XCTAssertNil(env["http_proxy"])
        XCTAssertNil(env["HOMEBREW_BOTTLE_DOMAIN"])
        XCTAssertNil(env["HOMEBREW_CASK_OPTS"])
        XCTAssertTrue(env["PATH"]?.hasPrefix("/usr/local/bin:") ?? false)
    }

    func testLocateCustomPath() {
        XCTAssertEqual(BrewEnvironment.locate(customPath: "/bin/sh"), "/bin/sh")
        XCTAssertEqual(BrewEnvironment.locate(customPath: "  /bin/sh  "), "/bin/sh")
        BrewEnvironment.resetAutoDetectionCache()
        // A missing custom path falls back to auto-detection, which is nil or an executable file.
        if let found = BrewEnvironment.locate(customPath: "/definitely/not/brew") {
            XCTAssertTrue(FileManager.default.isExecutableFile(atPath: found))
            XCTAssertNotEqual(found, "/definitely/not/brew")
        }
    }

    // MARK: Snapshot store

    func testSnapshotSanitizeAndFileName() {
        XCTAssertEqual(SnapshotStore.sanitizeLabel("  升级前  "), "升级前")
        XCTAssertEqual(SnapshotStore.sanitizeLabel("升级前 upgrade"), "升级前-upgrade")
        XCTAssertEqual(SnapshotStore.sanitizeLabel("--hello world!!--"), "hello-world")
        XCTAssertEqual(SnapshotStore.sanitizeLabel("v1.2.3"), "v1.2.3")

        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let plain = SnapshotStore.makeFileName(label: "", date: date)
        XCTAssertTrue(plain.hasSuffix(".Brewfile"))
        XCTAssertNil(plain.range(of: "--"))
        let labeled = SnapshotStore.makeFileName(label: "before update", date: date)
        XCTAssertTrue(labeled.hasSuffix("--before-update.Brewfile"))
        XCTAssertTrue(labeled.hasPrefix("2023-"))
    }

    func testSnapshotListAndDelete() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("brewtea-tests-\(UUID().uuidString)", isDirectory: true)
        setenv("BREWTEA_CONFIG_DIR", tmp.path, 1)
        defer {
            unsetenv("BREWTEA_CONFIG_DIR")
            try? FileManager.default.removeItem(at: tmp)
        }
        try SnapshotStore.ensureDirectory()
        let earlier = SnapshotStore.fileURL(for: "2024-01-01_10-00-00--first.Brewfile")
        let later = SnapshotStore.fileURL(for: "2024-06-01_12-30-00.Brewfile")
        let ignored = SnapshotStore.fileURL(for: "notes.txt")
        try Data("brew \"wget\"\n".utf8).write(to: earlier)
        try Data("brew \"git\"\n".utf8).write(to: later)
        try Data("hello".utf8).write(to: ignored)

        let list = SnapshotStore.list()
        XCTAssertEqual(list.map(\.fileName), [later.lastPathComponent, earlier.lastPathComponent])
        XCTAssertEqual(list[0].label, "")
        XCTAssertEqual(list[1].label, "first")
        XCTAssertEqual(list[0].size, Int64("brew \"git\"\n".utf8.count))

        try SnapshotStore.delete(list[0])
        XCTAssertEqual(SnapshotStore.list().map(\.fileName), [earlier.lastPathComponent])
    }

    // MARK: Trending analytics

    func testParseAnalyticsFormula() throws {
        let json = """
        {
          "start_date": "2024-01-01",
          "end_date": "2024-01-30",
          "items": [
            { "number": 1, "formula": "wget", "count": "1,234,567", "percent": "12.3" },
            { "number": 2, "formula": "git", "count": "900,000", "percent": "9.0" },
            { "number": 3, "formula": "jq", "count": "1,234,567", "percent": "12.3" }
          ]
        }
        """
        let result = try TrendingClient.parseAnalytics(data: Data(json.utf8), isCask: false, limit: 2)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0].name, "jq")
        XCTAssertEqual(result[0].rank, 1)
        XCTAssertEqual(result[0].count, 1_234_567)
        XCTAssertEqual(result[0].percent, 12.3, accuracy: 0.001)
        XCTAssertFalse(result[0].isCask)
        XCTAssertEqual(result[1].name, "wget")
        XCTAssertEqual(result[1].rank, 2)
    }

    func testParseAnalyticsCask() throws {
        let json = """
        { "items": [ { "cask": "firefox", "count": "500", "percent": "5.5" }, { "cask": "raycast", "count": "800", "percent": "8.0" } ] }
        """
        let result = try TrendingClient.parseAnalytics(data: Data(json.utf8), isCask: true, limit: 10)
        XCTAssertEqual(result.map(\.name), ["raycast", "firefox"])
        XCTAssertTrue(result.allSatisfy(\.isCask))
        XCTAssertEqual(result[0].rank, 1)
        XCTAssertEqual(result[1].rank, 2)
    }

    func testParseAnalyticsEmptyAndInvalid() throws {
        XCTAssertTrue(try TrendingClient.parseAnalytics(data: Data(#"{"items":[]}"#.utf8), isCask: false, limit: 5).isEmpty)
        XCTAssertThrowsError(try TrendingClient.parseAnalytics(data: Data("nope".utf8), isCask: false, limit: 5))
    }

    func testAnalyticsURLsForMetric() {
        XCTAssertEqual(
            TrendingClient.analyticsURL(isCask: false, period: .days30, metric: .all)?.absoluteString,
            "https://formulae.brew.sh/api/analytics/install/30d.json"
        )
        XCTAssertEqual(
            TrendingClient.analyticsURL(isCask: false, period: .days90, metric: .onRequest)?.absoluteString,
            "https://formulae.brew.sh/api/analytics/install-on-request/90d.json"
        )
        XCTAssertEqual(
            TrendingClient.analyticsURL(isCask: false, period: .year, metric: .onRequest)?.absoluteString,
            "https://formulae.brew.sh/api/analytics/install-on-request/365d.json"
        )
        XCTAssertEqual(
            TrendingClient.analyticsURL(isCask: true, period: .days30, metric: .onRequest)?.absoluteString,
            "https://formulae.brew.sh/api/analytics/cask-install/30d.json"
        )
        XCTAssertEqual(TrendingClient.Metric.allCases.map(\.shortLabel), ["全部安装", "仅直接安装"])
        XCTAssertEqual(TrendingClient.Metric.allCases.map(\.detailLabel), ["全部安装（含依赖）", "直接安装（不含依赖）"])
    }

    func testTrendingDiskCacheTTL() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("brewtea-trending-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let key = TrendingClient.cacheKey(isCask: false, period: .days30, metric: .all, limit: 30)
        XCTAssertEqual(key, "formula_install_30d_30")
        let items = [TrendingPackage(rank: 1, name: "wget", count: 1234, percent: 12.3, isCask: false)]
        let savedAt = Date(timeIntervalSince1970: 1_700_000_000)
        TrendingClient.saveDiskCache(items, key: key, directory: tmp, date: savedAt)
        XCTAssertTrue(FileManager.default.fileExists(atPath: TrendingClient.diskCacheURL(forKey: key, directory: tmp).path))
        XCTAssertEqual(TrendingClient.loadDiskCache(key: key, directory: tmp, now: savedAt.addingTimeInterval(300)), items)
        XCTAssertNil(TrendingClient.loadDiskCache(key: key, directory: tmp, now: savedAt.addingTimeInterval(601)))
        XCTAssertNil(TrendingClient.loadDiskCache(key: "missing_key", directory: tmp))
    }

    func testTrendingKeySanitizedFileName() {
        let url = TrendingClient.diskCacheURL(forKey: "cask|install-on-request|365d|30")
        XCTAssertTrue(url.lastPathComponent.hasSuffix(".json"))
        XCTAssertFalse(url.lastPathComponent.contains("|"))
    }

    func testProxySupportDictionaries() {
        let http = ProxySupport.connectionProxyDictionary(proxy: "http://127.0.0.1:7890")
        XCTAssertEqual(http?["HTTPProxy"] as? String, "127.0.0.1")
        XCTAssertEqual(http?["HTTPPort"] as? Int, 7890)
        XCTAssertEqual(http?["HTTPSPort"] as? Int, 7890)
        XCTAssertEqual(http?["HTTPEnable"] as? Int, 1)

        let bare = ProxySupport.connectionProxyDictionary(proxy: "proxy.local:8080")
        XCTAssertEqual(bare?["HTTPProxy"] as? String, "proxy.local")
        XCTAssertEqual(bare?["HTTPPort"] as? Int, 8080)

        let socks = ProxySupport.connectionProxyDictionary(proxy: "socks5://127.0.0.1:1080")
        XCTAssertEqual(socks?["SOCKSProxy"] as? String, "127.0.0.1")
        XCTAssertEqual(socks?["SOCKSPort"] as? Int, 1080)
        XCTAssertEqual(socks?["SOCKSEnable"] as? Int, 1)

        XCTAssertNil(ProxySupport.connectionProxyDictionary(proxy: ""))
        XCTAssertNil(ProxySupport.connectionProxyDictionary(proxy: "   "))
    }

    func testPackageSummaryParsing() throws {
        let formulaJSON = """
        {
          "name": "wget",
          "desc": "Internet file retriever",
          "homepage": "https://www.gnu.org/software/wget/",
          "versions": { "stable": "1.25.0" },
          "analytics": { "install": { "30d": { "wget": 29466, "wget --HEAD": 28 } } }
        }
        """
        let formula = try XCTUnwrap(PackageSummaryClient.parseSummary(data: Data(formulaJSON.utf8), name: "wget", isCask: false))
        XCTAssertEqual(formula.name, "wget")
        XCTAssertEqual(formula.desc, "Internet file retriever")
        XCTAssertEqual(formula.version, "1.25.0")
        XCTAssertEqual(formula.installs30d, 29466)

        let caskJSON = """
        {
          "token": "firefox",
          "desc": "Web browser",
          "version": "162.0.2",
          "analytics": { "install": { "30d": { "firefox": 73111 } } }
        }
        """
        let cask = try XCTUnwrap(PackageSummaryClient.parseSummary(data: Data(caskJSON.utf8), name: "firefox", isCask: true))
        XCTAssertEqual(cask.name, "firefox")
        XCTAssertEqual(cask.version, "162.0.2")
        XCTAssertEqual(cask.installs30d, 73111)
        XCTAssertEqual(PackageSummaryClient.summaryURL(name: "firefox", isCask: true)?.absoluteString, "https://formulae.brew.sh/api/cask/firefox.json")
        XCTAssertEqual(PackageSummaryClient.summaryURL(name: "wget", isCask: false)?.absoluteString, "https://formulae.brew.sh/api/formula/wget.json")
        XCTAssertNil(PackageSummaryClient.parseSummary(data: Data("garbage".utf8), name: "x", isCask: false))
    }

    // MARK: Settings persistence

    func testSettingsTolerantDecoding() throws {
        let partial = Data(#"{"landingView":"discover","autoRefresh":false,"favorites":["formula:wget"]}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: partial)
        XCTAssertEqual(decoded.landingView, "discover")
        XCTAssertFalse(decoded.autoRefresh)
        XCTAssertEqual(decoded.favorites, ["formula:wget"])
        XCTAssertEqual(decoded.appearance, "system")
        XCTAssertEqual(decoded.autoRefreshMinutes, 30)
        XCTAssertEqual(decoded.outdatedMode, BrewCommands.outdatedModeNone)
    }

    func testSettingsSaveAndLoad() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("brewtea-settings-\(UUID().uuidString)", isDirectory: true)
        setenv("BREWTEA_CONFIG_DIR", tmp.path, 1)
        defer {
            unsetenv("BREWTEA_CONFIG_DIR")
            try? FileManager.default.removeItem(at: tmp)
        }
        var s = AppSettings()
        s.appearance = "dark"
        s.proxy = "http://localhost:8080"
        s.favorites = ["formula:wget", "cask:firefox"]
        XCTAssertTrue(SettingsStore.save(s))
        XCTAssertEqual(SettingsStore.load(), s)

        s.favorites = []
        XCTAssertTrue(SettingsStore.save(s))
        XCTAssertEqual(SettingsStore.load().favorites, [])
    }

    func testCorruptSettingsAreBackedUpAndDefaultsLoaded() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("brewtea-corrupt-\(UUID().uuidString)", isDirectory: true)
        setenv("BREWTEA_CONFIG_DIR", tmp.path, 1)
        defer {
            unsetenv("BREWTEA_CONFIG_DIR")
            try? FileManager.default.removeItem(at: tmp)
        }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let broken = Data("{ not valid json !!!".utf8)
        try broken.write(to: SettingsStore.settingsURL)

        let result = SettingsStore.loadWithDiagnostics()
        XCTAssertEqual(result.settings, AppSettings())
        XCTAssertEqual(result.corruptBackupURL, SettingsStore.backupURL)
        XCTAssertEqual(try Data(contentsOf: SettingsStore.backupURL), broken)
        // The backup is only written when decoding fails.
        XCTAssertTrue(SettingsStore.save(result.settings))
        XCTAssertNil(SettingsStore.loadWithDiagnostics().corruptBackupURL)
    }

    func testSettingsSaveReportsErrorWhenDirectoryIsAFile() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("brewtea-savefail-\(UUID().uuidString)")
        try Data("not a directory".utf8).write(to: tmp)
        setenv("BREWTEA_CONFIG_DIR", tmp.path, 1)
        defer {
            unsetenv("BREWTEA_CONFIG_DIR")
            try? FileManager.default.removeItem(at: tmp)
        }
        XCTAssertFalse(SettingsStore.save(AppSettings()))
        XCTAssertNotNil(SettingsStore.saveReportingError(AppSettings()))
    }

    // MARK: Persistent logs

    func testLogStoreDailyFilesRetentionExportAndClear() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("brewtea-logs-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12))!
        let older = now.addingTimeInterval(-40 * 86400)
        let t1 = now.addingTimeInterval(-120)
        let t2 = now.addingTimeInterval(-60)
        let t3 = now.addingTimeInterval(-30)

        LogStore.append(date: t1, level: "success", message: "first entry", directory: tmp)
        LogStore.append(date: t2, level: "error", message: "second entry", directory: tmp)
        LogStore.append(date: t3, level: "warning", message: "third entry", directory: tmp)
        // Appending an old record last keeps the newer files (prune only removes older-than-cutoff files).
        LogStore.append(date: older, level: "info", message: "old entry", directory: tmp)

        let loaded = LogStore.load(days: 7, limit: 100, directory: tmp, now: now)
        XCTAssertEqual(loaded.map(\.message), ["first entry", "second entry", "third entry"])
        XCTAssertEqual(loaded.first?.level, "success")

        let all = LogStore.exportText(directory: tmp)
        XCTAssertTrue(all.contains("[SUCCESS] first entry"))
        XCTAssertTrue(all.contains("[ERROR] second entry"))
        XCTAssertTrue(all.contains("old entry"))

        LogStore.prune(directory: tmp, now: now, retentionDays: 30)
        let remainingFiles = try FileManager.default.contentsOfDirectory(atPath: tmp.path).filter { $0.hasSuffix(".jsonl") }
        XCTAssertEqual(remainingFiles.count, 1)
        XCTAssertFalse(LogStore.exportText(directory: tmp).contains("old entry"))

        let limited = LogStore.load(days: 7, limit: 2, directory: tmp, now: now)
        XCTAssertEqual(limited.map(\.message), ["second entry", "third entry"])

        LogStore.clear(directory: tmp)
        XCTAssertTrue(LogStore.load(days: 30, directory: tmp, now: now).isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: tmp.path).isEmpty)
    }

    // MARK: Startup refresh cache

    func testRefreshCacheRoundTripAndTTL() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("brewtea-refresh-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = RefreshCache.defaultURL(directory: tmp)
        let now = Date()
        let formula = BrewPackage(
            name: "wget",
            isCask: false,
            installedVersion: "1.24.5",
            latestVersion: "1.25.0",
            outdated: true,
            dependencies: ["openssl@3"],
            installedVersions: ["1.24.5", "1.24.4"]
        )
        let cask = BrewPackage(
            name: "firefox",
            isCask: true,
            installedVersion: "130.0",
            latestVersion: "131.0",
            outdated: true,
            installedAt: now.addingTimeInterval(-3600),
            zapPaths: ["/Applications/Firefox.app"]
        )
        let report = OutdatedReport(
            formulae: [OutdatedItem(name: "wget", installedVersion: "1.24.5", currentVersion: "1.25.0", isCask: false)],
            casks: [OutdatedItem(name: "firefox", installedVersion: "130.0", currentVersion: "131.0", isCask: true)]
        )
        let payload = RefreshCachePayload(
            savedAt: now,
            brewVersion: "Homebrew 4.6.0",
            brewPrefix: "/opt/homebrew",
            formulae: [formula],
            casks: [cask],
            outdatedReport: report
        )

        XCTAssertNil(RefreshCache.load(url: url, now: now))
        RefreshCache.save(payload, url: url)

        let loaded = RefreshCache.load(url: url, now: now.addingTimeInterval(60))
        XCTAssertEqual(loaded?.savedAt, now)
        XCTAssertEqual(loaded?.brewVersion, "Homebrew 4.6.0")
        XCTAssertEqual(loaded?.brewPrefix, "/opt/homebrew")
        XCTAssertEqual(loaded?.formulae, [formula])
        XCTAssertEqual(loaded?.casks, [cask])
        XCTAssertEqual(loaded?.outdatedReport, report)

        XCTAssertNil(RefreshCache.load(url: url, now: now.addingTimeInterval(RefreshCache.defaultMaxAge + 1)))

        RefreshCache.clear(url: url)
        XCTAssertNil(RefreshCache.load(url: url, now: now))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
