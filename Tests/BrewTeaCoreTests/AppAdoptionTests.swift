import XCTest
@testable import BrewTeaCore

final class AppAdoptionTests: XCTestCase {
    // MARK: Catalog

    func testParseCatalogPayloadSkipsJWSEnvelopeLine() throws {
        let payload = #"{"metadata":{},"formulae":{"wget":{"name":"wget"}},"casks":{"clash-verge-rev":{"names":["Clash Verge Rev"],"version":"2.6.0","auto_updates":true,"desc":"Proxy client"},"wpsoffice-cn":{"names":["WPS Office"],"version":"12.1.30324"}}}"#
        let data = Data((#"{"protected":"abc","signature":"def"}"# + "\n" + payload).utf8)
        let catalog = try XCTUnwrap(CaskCatalog.parse(payloadData: data))
        XCTAssertEqual(catalog.count, 2)
        let clash = try XCTUnwrap(catalog["clash-verge-rev"])
        XCTAssertEqual(clash.names, ["Clash Verge Rev"])
        XCTAssertEqual(clash.version, "2.6.0")
        XCTAssertTrue(clash.autoUpdates)
        XCTAssertEqual(clash.desc, "Proxy client")
        let wps = try XCTUnwrap(catalog["wpsoffice-cn"])
        XCTAssertFalse(wps.autoUpdates)
        XCTAssertEqual(wps.names, ["WPS Office"])
        XCTAssertNil(CaskCatalog.parse(payloadData: Data("garbage".utf8)))
    }

    func testCatalogFromTokens() {
        let catalog = CaskCatalog.catalog(fromTokens: ["wget", "iina"])
        XCTAssertEqual(Set(catalog.keys), ["wget", "iina"])
        XCTAssertEqual(catalog["iina"]?.version, "")
    }

    // MARK: Version helpers

    func testVersionMatching() {
        XCTAssertTrue(AppVersion.matches("5.8.0", "5.8.0,50800.0.2612221313"))
        XCTAssertTrue(AppVersion.matches("1.5", "1.5.0"))
        XCTAssertTrue(AppVersion.matches("v2.6.0", "2.6.0"))
        XCTAssertTrue(AppVersion.matches("2.6.0", "2.6.0"))
        XCTAssertFalse(AppVersion.matches("4.15.16", "5.8.0"))
        XCTAssertFalse(AppVersion.matches("4.2.0", "4.2.1"))
        XCTAssertFalse(AppVersion.matches("latest", "latest"))
        XCTAssertFalse(AppVersion.matches("", "1.0"))
        XCTAssertFalse(AppVersion.matches("1.5.2-beta", "1.5.2"))
        XCTAssertEqual(AppVersion.primary("7.7.5.1119"), "7.7.5.1119")
        XCTAssertEqual(AppVersion.primary("5.8.0,50800.0.2612221313"), "5.8.0")
    }

    func testClassify() {
        XCTAssertEqual(AppAdoption.classify(installedVersion: "2.6.0", caskVersion: "2.6.0", autoUpdates: true), .sameVersion)
        XCTAssertEqual(AppAdoption.classify(installedVersion: "2.6.0", caskVersion: "2.7.0", autoUpdates: true), .autoUpdates)
        XCTAssertEqual(AppAdoption.classify(installedVersion: "4.2.0", caskVersion: "4.2.1", autoUpdates: false), .versionMismatch)
        XCTAssertEqual(AppAdoption.classify(installedVersion: "1.0", caskVersion: "latest", autoUpdates: true), .autoUpdates)
    }

    // MARK: Cask metadata parsing

    func testParseCaskMetadataWithMixedArtifacts() throws {
        let json = """
        {
          "formulae": [],
          "casks": [
            {
              "token": "cleanmymac",
              "name": ["CleanMyMac"],
              "desc": "Cleanup tool",
              "version": "5.8.0,50800.0.2612221313",
              "auto_updates": true,
              "artifacts": [
                { "uninstall": [{ "quit": "com.macpaw.CleanMyMac5" }] },
                { "app": ["CleanMyMac_5.app", { "target": "CleanMyMac.app" }], "target": "/Applications/CleanMyMac.app" }
              ]
            },
            {
              "token": "wechat",
              "name": ["WeChat"],
              "version": "4.2.1",
              "artifacts": [ { "app": ["WeChat.app"] } ]
            },
            {
              "token": "legacy-cask",
              "name": "Legacy",
              "installed": ["1.9"],
              "deprecated": true,
              "deprecation_reason": "discontinued"
            }
          ]
        }
        """
        let casks = try BrewParsers.parseCaskMetadata(from: Data(json.utf8))
        XCTAssertEqual(casks.map(\.token), ["cleanmymac", "wechat", "legacy-cask"])

        let clean = casks[0]
        XCTAssertEqual(clean.names, ["CleanMyMac"])
        XCTAssertEqual(clean.version, "5.8.0,50800.0.2612221313")
        XCTAssertTrue(clean.autoUpdates)
        XCTAssertEqual(clean.desc, "Cleanup tool")
        XCTAssertEqual(clean.apps.count, 2)
        XCTAssertEqual(clean.apps[0].appName, "CleanMyMac_5.app")
        XCTAssertEqual(clean.apps[0].target, "/Applications/CleanMyMac.app")
        XCTAssertEqual(clean.apps[1].appName, "CleanMyMac.app")

        let wechat = casks[1]
        XCTAssertEqual(wechat.apps, [CaskAppArtifact(appName: "WeChat.app", target: nil)])

        let legacy = casks[2]
        XCTAssertTrue(legacy.deprecated)
        XCTAssertEqual(legacy.deprecationReason, "discontinued")
        XCTAssertEqual(legacy.installedVersion, "1.9")

        XCTAssertEqual(try BrewParsers.parseCaskMetadata(from: Data(#"{"formulae":[]}"#.utf8)), [])
    }

    // MARK: Candidate tokens & matching

    private func makeCatalog() -> [String: CaskIndexEntry] {
        CaskCatalog.catalog(fromTokens: []).merging([
            "clash-verge-rev": CaskIndexEntry(token: "clash-verge-rev", names: ["Clash Verge Rev"], version: "2.6.0", desc: "", autoUpdates: true),
            "wpsoffice-cn": CaskIndexEntry(token: "wpsoffice-cn", names: ["WPS Office"], version: "12.1.30324", desc: "", autoUpdates: false),
            "cleanmymac": CaskIndexEntry(token: "cleanmymac", names: ["CleanMyMac"], version: "5.8.0,50800.0.2612221313", desc: "", autoUpdates: true),
            "netease-music": CaskIndexEntry(token: "netease-music", names: ["NetEase Music"], version: "3.1.15", desc: "", autoUpdates: true),
            "quark": CaskIndexEntry(token: "quark", names: ["Quark"], version: "7.7.5.1119", desc: "", autoUpdates: true),
            "wechat": CaskIndexEntry(token: "wechat", names: ["WeChat"], version: "4.2.1", desc: "", autoUpdates: false),
            "stats": CaskIndexEntry(token: "stats", names: ["Stats"], version: "3.1.4", desc: "", autoUpdates: true),
        ]) { _, new in new }
    }

    func testCandidateTokensRanksExactMatchesFirst() {
        let catalog = makeCatalog()
        let clash = InstalledApp(name: "Clash Verge", fileName: "Clash Verge.app", path: "/Applications/Clash Verge.app", bundleID: "io.github.clash-verge-rev.clash-verge-rev", version: "2.6.0", isAppStore: false, isSystem: false)
        let tokens = AppAdoption.candidateTokens(for: clash, catalog: catalog, limit: 3)
        XCTAssertEqual(tokens.first, "clash-verge-rev")

        let wps = InstalledApp(name: "WPS Office", fileName: "wpsoffice.app", path: "/Applications/wpsoffice.app", bundleID: "com.kingsoft.wpsoffice.mac", version: "12.1.30324", isAppStore: false, isSystem: false)
        XCTAssertEqual(AppAdoption.candidateTokens(for: wps, catalog: catalog, limit: 3).first, "wpsoffice-cn")

        let clean = InstalledApp(name: "CleanMyMac X", fileName: "CleanMyMac-X.app", path: "/Applications/CleanMyMac-X.app", bundleID: "com.macpaw.zh.CleanMyMac4", version: "4.15.16", isAppStore: false, isSystem: false)
        XCTAssertEqual(AppAdoption.candidateTokens(for: clean, catalog: catalog, limit: 3).first, "cleanmymac")

        let unknown = InstalledApp(name: "Totally Unknown", fileName: "Totally Unknown.app", path: "/Applications/Totally Unknown.app", bundleID: "com.example.unknown", version: "1.0", isAppStore: false, isSystem: false)
        XCTAssertTrue(AppAdoption.candidateTokens(for: unknown, catalog: catalog).isEmpty)
    }

    func testBuildResultClassifiesApps() throws {
        let catalog = makeCatalog()
        let metadataJSON = """
        {
          "casks": [
            { "token": "clash-verge-rev", "name": ["Clash Verge Rev"], "version": "2.6.0", "auto_updates": true, "desc": "Proxy", "artifacts": [{ "app": ["Clash Verge.app"], "target": "/Applications/Clash Verge.app" }] },
            { "token": "wpsoffice-cn", "name": ["WPS Office"], "version": "12.1.30324", "desc": "Office", "artifacts": [{ "app": ["wpsoffice.app"], "target": "/Applications/wpsoffice.app" }] },
            { "token": "cleanmymac", "name": ["CleanMyMac"], "version": "5.8.0,50800.0.2612221313", "auto_updates": true, "desc": "Cleaner", "artifacts": [{ "app": ["CleanMyMac_5.app", { "target": "CleanMyMac.app" }], "target": "/Applications/CleanMyMac.app" }] },
            { "token": "netease-music", "name": ["NetEase Music"], "version": "3.1.15", "auto_updates": true, "artifacts": [{ "app": ["NeteaseMusic.app"] }] },
            { "token": "quark", "name": ["Quark"], "version": "7.7.5.1119", "auto_updates": true, "artifacts": [{ "app": ["Quark.app"] }] },
            { "token": "wechat", "name": ["WeChat"], "version": "4.2.1", "artifacts": [{ "app": ["WeChat.app"] }] },
            { "token": "stats", "name": ["Stats"], "version": "3.1.4", "auto_updates": true, "artifacts": [{ "app": ["Stats.app"] }] }
          ]
        }
        """
        let metadata = try BrewParsers.parseCaskMetadata(from: Data(metadataJSON.utf8))
        let apps: [InstalledApp] = [
            InstalledApp(name: "Clash Verge", fileName: "Clash Verge.app", path: "/Applications/Clash Verge.app", bundleID: "io.github.clash-verge-rev.clash-verge-rev", version: "2.6.0", isAppStore: false, isSystem: false),
            InstalledApp(name: "WPS Office", fileName: "wpsoffice.app", path: "/Applications/wpsoffice.app", bundleID: "com.kingsoft.wpsoffice.mac", version: "12.1.30324", isAppStore: false, isSystem: false),
            InstalledApp(name: "CleanMyMac X", fileName: "CleanMyMac-X.app", path: "/Applications/CleanMyMac-X.app", bundleID: "com.macpaw.zh.CleanMyMac4", version: "4.15.16", isAppStore: false, isSystem: false),
            InstalledApp(name: "NeteaseMusic", fileName: "NeteaseMusic.app", path: "/Applications/NeteaseMusic.app", bundleID: "com.netease.163music", version: "3.1.15", isAppStore: false, isSystem: false),
            InstalledApp(name: "Quark", fileName: "Quark.app", path: "/Applications/Quark.app", bundleID: "com.quark.desktop", version: "7.7.5.1119", isAppStore: false, isSystem: false),
            InstalledApp(name: "WeChat", fileName: "WeChat.app", path: "/Applications/WeChat.app", bundleID: "com.tencent.xinWeChat", version: "4.2.0", isAppStore: false, isSystem: false),
            InstalledApp(name: "Stats", fileName: "Stats.app", path: "/Applications/Stats.app", bundleID: "eu.exelban.Stats", version: "3.1.4", isAppStore: false, isSystem: false),
            InstalledApp(name: "Pixelmator Pro", fileName: "Pixelmator Pro.app", path: "/Applications/Pixelmator Pro.app", bundleID: "com.pixelmatorteam.pixelmator.x", version: "3.6", isAppStore: true, isSystem: false),
            InstalledApp(name: "Safari", fileName: "Safari.app", path: "/Applications/Safari.app", bundleID: "com.apple.Safari", version: "18.0", isAppStore: false, isSystem: true),
            InstalledApp(name: "Random Tool", fileName: "Random Tool.app", path: "/Applications/Random Tool.app", bundleID: "com.example.random", version: "1.0", isAppStore: false, isSystem: false),
        ]

        let result = AppAdoption.buildResult(
            installedApps: apps,
            managedPaths: ["/Applications/Stats.app"],
            catalog: catalog,
            metadata: metadata
        )

        XCTAssertEqual(result.candidates.count, 6)
        XCTAssertEqual(result.homebrewManagedCount, 1)
        XCTAssertEqual(result.appStoreApps, ["Pixelmator Pro"])
        XCTAssertEqual(result.systemAppCount, 1)
        XCTAssertEqual(result.unmatchedApps, ["Random Tool"])

        let byName = Dictionary(uniqueKeysWithValues: result.candidates.map { ($0.name, $0) })
        XCTAssertEqual(byName["Clash Verge"]?.kind, .sameVersion)
        XCTAssertEqual(byName["Clash Verge"]?.category, .adoptable)
        XCTAssertEqual(byName["Clash Verge"]?.token, "clash-verge-rev")
        XCTAssertEqual(byName["WPS Office"]?.kind, .sameVersion)
        XCTAssertEqual(byName["WPS Office"]?.token, "wpsoffice-cn")
        XCTAssertEqual(byName["NeteaseMusic"]?.kind, .sameVersion)
        XCTAssertEqual(byName["Quark"]?.kind, .sameVersion)
        XCTAssertEqual(byName["WeChat"]?.kind, .versionMismatch)
        XCTAssertEqual(byName["WeChat"]?.category, .versionDifference)
        XCTAssertEqual(byName["CleanMyMac X"]?.kind, .uncertain)
        XCTAssertEqual(byName["CleanMyMac X"]?.category, .uncertain)
        XCTAssertEqual(byName["CleanMyMac X"]?.token, "cleanmymac")
        XCTAssertEqual(byName["CleanMyMac X"]?.caskName, "CleanMyMac")
        XCTAssertNil(byName["Stats"])

        XCTAssertEqual(result.count(for: nil), 6)
        XCTAssertEqual(result.count(for: .adoptable), 4)
        XCTAssertEqual(result.count(for: .versionDifference), 1)
        XCTAssertEqual(result.count(for: .uncertain), 1)

        XCTAssertFalse(try XCTUnwrap(byName["CleanMyMac X"]).explanation.isEmpty)
        XCTAssertTrue(try XCTUnwrap(byName["CleanMyMac X"]).explanation.contains("cleanmymac"))
        XCTAssertTrue(try XCTUnwrap(byName["WeChat"]).explanation.contains("4.2.0"))
        XCTAssertTrue(try XCTUnwrap(byName["WeChat"]).explanation.contains("4.2.1"))
    }

    func testArtifactTargetRenameAndAutoUpdates() throws {
        let catalog: [String: CaskIndexEntry] = [
            "clash-verge-rev": CaskIndexEntry(token: "clash-verge-rev", names: ["Clash Verge Rev"], version: "2.7.0", desc: "", autoUpdates: true),
        ]
        let metadata = try BrewParsers.parseCaskMetadata(from: Data("""
        { "casks": [ { "token": "clash-verge-rev", "name": ["Clash Verge Rev"], "version": "2.7.0", "auto_updates": true, "artifacts": [{ "app": ["Clash Verge.app"], "target": "/Applications/Clash Verge.app" }] } ] }
        """.utf8))
        let app = InstalledApp(name: "Clash Verge", fileName: "Clash Verge.app", path: "/Applications/Clash Verge.app", bundleID: "io.github.clash-verge-rev.clash-verge-rev", version: "2.6.0", isAppStore: false, isSystem: false)
        let tokens = AppAdoption.candidateTokens(for: app, catalog: catalog, limit: 6)
        let match = try XCTUnwrap(AppAdoption.resolve(app: app, candidateTokens: tokens, metadata: Dictionary(uniqueKeysWithValues: metadata.map { ($0.token, $0) })))
        XCTAssertEqual(match.kind, .autoUpdates)
        XCTAssertEqual(match.category, .adoptable)
        XCTAssertTrue(match.explanation.contains("2.6.0"))
        XCTAssertTrue(match.explanation.contains("2.7.0"))
    }

    func testMetadataTokensSkipsManagedAppStoreAndSystemApps() {
        let catalog = makeCatalog()
        let apps = [
            InstalledApp(name: "Stats", fileName: "Stats.app", path: "/Applications/Stats.app", bundleID: "eu.exelban.Stats", version: "3.1.4", isAppStore: false, isSystem: false),
            InstalledApp(name: "Safari", fileName: "Safari.app", path: "/Applications/Safari.app", bundleID: "com.apple.Safari", version: "18.0", isAppStore: false, isSystem: true),
            InstalledApp(name: "WeChat", fileName: "WeChat.app", path: "/Applications/WeChat.app", bundleID: "com.tencent.xinWeChat", version: "4.2.0", isAppStore: true, isSystem: false),
            InstalledApp(name: "Quark", fileName: "Quark.app", path: "/Applications/Quark.app", bundleID: "com.quark.desktop", version: "7.7.5.1119", isAppStore: false, isSystem: false),
        ]
        let tokens = AppAdoption.metadataTokens(for: apps, managedPaths: ["/Applications/Stats.app"], catalog: catalog)
        XCTAssertEqual(tokens, ["quark"])
    }

    func testNormalizePathExpandsTildeAndCase() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path.lowercased()
        XCTAssertEqual(AppAdoption.normalizePath("~/Applications/Foo.app"), home + "/applications/foo.app")
    }

    func testInstalledAppCategoryTitles() {
        XCTAssertEqual(AdoptionCategory.adoptable.title, "可纳入管理")
        XCTAssertEqual(AdoptionCategory.versionDifference.title, "版本不同")
        XCTAssertEqual(AdoptionCategory.uncertain.title, "匹配不确定")
    }

    // MARK: 2.0 payload tolerance, cache, Caskroom managed detection

    func testCatalogPayloadTolerance() throws {
        let payload = #"{"casks":{"weird":{"names":"Weird App","version":123,"auto_updates":1,"desc":"Number version"},"good":{"names":["Good"],"version":"1.0"},"broken":null,"broken2":"nope"}}"#
        let catalog = try XCTUnwrap(CaskCatalog.parse(payloadData: Data(payload.utf8)))
        XCTAssertEqual(catalog["weird"]?.names, ["Weird App"])
        XCTAssertEqual(catalog["weird"]?.version, "123")
        XCTAssertTrue(catalog["weird"]?.autoUpdates ?? false)
        XCTAssertEqual(catalog["good"]?.version, "1.0")
        XCTAssertNil(catalog["broken"])
        XCTAssertNil(catalog["broken2"])
        XCTAssertEqual(catalog.count, 2)
    }

    func testCaskMetadataCacheTTLAndMerge() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("brewtea-metacache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = tmp.appendingPathComponent("cache/cask-metadata.json")
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let first = CaskMetadata(token: "demo", names: ["Demo"], version: "1.0", apps: [CaskAppArtifact(appName: "Demo.app")])
        let second = CaskMetadata(token: "other", names: ["Other"], version: "2.0")
        CaskMetadataCache.save([first], url: url, date: base, maxAge: 3600)

        let fresh = CaskMetadataCache.load(url: url, now: base.addingTimeInterval(1800), maxAge: 3600)
        XCTAssertEqual(fresh["demo"], first)
        XCTAssertTrue(CaskMetadataCache.load(url: url, now: base.addingTimeInterval(3700), maxAge: 3600).isEmpty)

        // Saving later prunes the expired entries and merges the new one.
        CaskMetadataCache.save([second], url: url, date: base.addingTimeInterval(4000), maxAge: 3600)
        let after = CaskMetadataCache.load(url: url, now: base.addingTimeInterval(4100), maxAge: 3600)
        XCTAssertNil(after["demo"])
        XCTAssertEqual(after["other"], second)
    }

    func testCaskroomTokensAndManagedTokenDetection() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("brewtea-caskroom2-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let caskroom = tmp.appendingPathComponent("Caskroom", isDirectory: true)
        try FileManager.default.createDirectory(at: caskroom.appendingPathComponent("demo/1.0"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: caskroom.appendingPathComponent("second/2.0"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: caskroom.appendingPathComponent(".metadata"))
        XCTAssertEqual(AppAdoptionScanner.caskroomTokens(caskroomPath: caskroom.path), ["demo", "second"])

        let catalog = makeCatalog()
        let metadata = [CaskMetadata(
            token: "wechat",
            names: ["WeChat"],
            version: "4.2.1",
            apps: [CaskAppArtifact(appName: "WeChat.app", target: "/Volumes/My Apps/WeChat.app")]
        )]
        let app = InstalledApp(
            name: "WeChat",
            fileName: "WeChat.app",
            path: "/Volumes/My Apps/WeChat.app",
            bundleID: "com.tencent.xinWeChat",
            version: "4.2.1",
            isAppStore: false,
            isSystem: false
        )
        let result = AppAdoption.buildResult(
            installedApps: [app],
            managedPaths: [],
            managedTokens: ["wechat"],
            catalog: catalog,
            metadata: metadata
        )
        XCTAssertEqual(result.candidates.count, 0)
        XCTAssertEqual(result.homebrewManagedCount, 1)
        XCTAssertTrue(result.unmatchedApps.isEmpty)

        let tokens = AppAdoption.metadataTokens(
            for: [app],
            managedPaths: [],
            managedTokens: ["wechat"],
            catalog: catalog
        )
        XCTAssertFalse(tokens.contains("wechat"))
    }
}
