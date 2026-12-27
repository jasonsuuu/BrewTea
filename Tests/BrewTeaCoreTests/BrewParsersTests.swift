import XCTest
@testable import BrewTeaCore

final class BrewParsersTests: XCTestCase {
    // MARK: Installed formulae

    func testParseInstalledFormulae() throws {
        let json = """
        {
          "formulae": [
            {
              "name": "wget",
              "full_name": "wget",
              "desc": "Internet file retriever",
              "homepage": "https://www.gnu.org/software/wget/",
              "versions": { "stable": "1.25.0" },
              "installed": [
                { "version": "1.24.5", "installed_on_request": true, "time": 1700000000 }
              ],
              "pinned": false,
              "outdated": true,
              "dependencies": ["openssl@3", "libidn2"],
              "deprecated": false,
              "deprecation_reason": null,
              "caveats": "Some caveat"
            },
            {
              "name": "git",
              "versions": { "stable": "2.47.0" },
              "installed": [{ "version": "2.47.0", "installed_on_request": false }]
            }
          ]
        }
        """
        let packages = try BrewParsers.parseInstalledFormulae(from: Data(json.utf8))
        XCTAssertEqual(packages.count, 2)

        let wget = try XCTUnwrap(packages.first)
        XCTAssertEqual(wget.name, "wget")
        XCTAssertEqual(wget.fullName, "wget")
        XCTAssertFalse(wget.isCask)
        XCTAssertEqual(wget.installedVersion, "1.24.5")
        XCTAssertEqual(wget.latestVersion, "1.25.0")
        XCTAssertTrue(wget.outdated)
        XCTAssertFalse(wget.pinned)
        XCTAssertEqual(wget.desc, "Internet file retriever")
        XCTAssertEqual(wget.dependencies, ["openssl@3", "libidn2"])
        XCTAssertTrue(wget.installedOnRequest)
        XCTAssertEqual(wget.installedAt, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(wget.id, "formula:wget")

        let git = try XCTUnwrap(packages.last)
        XCTAssertEqual(git.name, "git")
        XCTAssertEqual(git.fullName, "git")
        XCTAssertEqual(git.latestVersion, "2.47.0")
        XCTAssertFalse(git.outdated)
        XCTAssertFalse(git.installedOnRequest)
        XCTAssertEqual(git.desc, "")
    }

    func testParseInstalledFormulaeThrowsOnInvalidJSON() {
        XCTAssertThrowsError(try BrewParsers.parseInstalledFormulae(from: Data("not json".utf8)))
    }

    // MARK: Installed casks

    func testParseInstalledCasks() throws {
        let json = """
        {
          "casks": [
            {
              "token": "firefox",
              "full_token": "firefox",
              "name": ["Mozilla Firefox"],
              "desc": "Web browser",
              "homepage": "https://www.mozilla.org/firefox/",
              "version": "133.0",
              "installed": "132.0",
              "outdated": true,
              "auto_updates": true,
              "artifacts": [
                { "app": ["Firefox.app"] },
                { "app": ["Firefox Helper.app"], "target": "/Applications/MyFirefox.app" }
              ]
            },
            {
              "token": "not-installed",
              "name": "Some App",
              "version": "1.0",
              "installed": ""
            },
            {
              "token": "legacy",
              "name": ["Legacy App"],
              "version": "2.0",
              "installed": ["1.9"],
              "pinned": true,
              "deprecated": true,
              "deprecation_reason": "discontinued"
            }
          ]
        }
        """
        let casks = try BrewParsers.parseInstalledCasks(from: Data(json.utf8))
        XCTAssertEqual(casks.count, 2)

        let firefox = try XCTUnwrap(casks.first)
        XCTAssertEqual(firefox.id, "cask:firefox")
        XCTAssertTrue(firefox.isCask)
        XCTAssertEqual(firefox.installedVersion, "132.0")
        XCTAssertEqual(firefox.latestVersion, "133.0")
        XCTAssertTrue(firefox.outdated)
        XCTAssertTrue(firefox.autoUpdates)
        XCTAssertEqual(firefox.appPaths, ["/Applications/Firefox.app", "/Applications/MyFirefox.app"])
        XCTAssertEqual(firefox.displayAppPath, "/Applications/Firefox.app")

        let legacy = try XCTUnwrap(casks.last)
        XCTAssertEqual(legacy.name, "legacy")
        XCTAssertEqual(legacy.installedVersion, "1.9")
        XCTAssertTrue(legacy.pinned)
        XCTAssertTrue(legacy.deprecated)
        XCTAssertEqual(legacy.deprecationReason, "discontinued")
        XCTAssertEqual(legacy.appPaths, [])
        XCTAssertNil(legacy.displayAppPath)
    }

    // MARK: Outdated

    func testParseOutdatedReport() throws {
        let output = """
        ==> Updating Homebrew...
        {
          "formulae": [
            { "name": "wget", "installed_versions": ["1.24.5"], "current_version": "1.25.0", "pinned": false },
            { "name": "pinned-formula", "installed_versions": ["1.0"], "current_version": "2.0", "pinned": true }
          ],
          "casks": [
            { "name": "firefox", "installed_versions": ["132.0"], "current_version": "133.0", "pinned": false }
          ]
        }
        """
        let report = try BrewParsers.parseOutdated(output: output)
        XCTAssertEqual(report.formulae.count, 1)
        XCTAssertEqual(report.formulae.first?.name, "wget")
        XCTAssertEqual(report.formulae.first?.installedVersion, "1.24.5")
        XCTAssertEqual(report.formulae.first?.currentVersion, "1.25.0")
        XCTAssertFalse(report.formulae.first?.isCask ?? true)
        XCTAssertEqual(report.casks.count, 1)
        XCTAssertEqual(report.casks.first?.name, "firefox")
        XCTAssertTrue(report.casks.first?.isCask ?? false)
        XCTAssertEqual(report.count, 2)
        XCTAssertEqual(report.all.map(\.id), ["formula:wget", "cask:firefox"])
    }

    func testParseOutdatedEmptyVariants() throws {
        XCTAssertTrue(try BrewParsers.parseOutdated(output: "").isEmpty)
        XCTAssertTrue(try BrewParsers.parseOutdated(output: "[]").isEmpty)
        XCTAssertTrue(try BrewParsers.parseOutdated(output: "{}").isEmpty)
        XCTAssertTrue(try BrewParsers.parseOutdated(output: #"{"formulae": [], "casks": []}"#).isEmpty)
    }

    func testParseOutdatedThrowsWithoutJSON() {
        XCTAssertThrowsError(try BrewParsers.parseOutdated(output: "Error: something went wrong"))
    }

    // MARK: Name lists

    func testParseNameListFiltersDiagnosticsAndDuplicates() {
        let text = """
        ==> Tapping homebrew/core
        warning: some warning here
        wget
        git

        wget
        ca-certificates
        """
        XCTAssertEqual(BrewParsers.parseNameList(text), ["wget", "git", "ca-certificates"])
        XCTAssertEqual(BrewParsers.parseSearchResults("ripgrep\nfd\n"), ["ripgrep", "fd"])
    }

    // MARK: Services

    func testParseServices() throws {
        let json = """
        [
          { "name": "nginx", "status": "started", "user": "jason", "file": "/opt/homebrew/opt/nginx/homebrew.mxcl.nginx.plist" },
          { "name": "redis", "status": "none", "user": null, "file": null, "exit_code": 1 }
        ]
        """
        let services = try BrewParsers.parseServices(from: Data(json.utf8))
        XCTAssertEqual(services.count, 2)
        XCTAssertEqual(services[0].name, "nginx")
        XCTAssertEqual(services[0].status, "started")
        XCTAssertTrue(services[0].isRunning)
        XCTAssertEqual(services[0].user, "jason")
        XCTAssertEqual(services[1].name, "redis")
        XCTAssertEqual(services[1].status, "none")
        XCTAssertFalse(services[1].isRunning)
        XCTAssertEqual(services[1].exitCode, 1)
        XCTAssertEqual(services[1].user, "")
        XCTAssertEqual(services[1].file, "")
    }

    func testParseServicesEmpty() throws {
        XCTAssertTrue(try BrewParsers.parseServices(from: Data("[]".utf8)).isEmpty)
        XCTAssertTrue(try BrewParsers.parseServices(from: Data("  \n".utf8)).isEmpty)
    }

    // MARK: Taps

    func testParseTapInfo() throws {
        let json = """
        [
          { "name": "homebrew/core", "remote": "https://github.com/Homebrew/homebrew-core", "official": true, "trusted": true, "formula_names": ["a", "b", "c"], "cask_tokens": [] },
          { "name": "owner/repo", "remote": "https://github.com/owner/homebrew-repo", "official": false, "trusted": false }
        ]
        """
        let taps = try BrewParsers.parseTapInfo(from: Data(json.utf8))
        XCTAssertEqual(taps.count, 2)
        XCTAssertEqual(taps[0].name, "homebrew/core")
        XCTAssertEqual(taps[0].formulaCount, 3)
        XCTAssertEqual(taps[0].caskCount, 0)
        XCTAssertEqual(taps[0].trusted, true)
        XCTAssertTrue(taps[0].official)
        XCTAssertFalse(taps[0].isThirdParty)
        XCTAssertEqual(taps[1].name, "owner/repo")
        XCTAssertEqual(taps[1].formulaCount, 0)
        XCTAssertEqual(taps[1].trusted, false)
        XCTAssertTrue(taps[1].isThirdParty)
    }

    // MARK: Remote info

    func testParseRemoteFormulaAndCaskInfo() throws {
        let formulaJSON = """
        { "formulae": [ { "name": "ripgrep", "desc": "Search tool", "homepage": "https://github.com/BurntSushi/ripgrep", "versions": { "stable": "14.1.1" }, "dependencies": ["pcre2"], "installed": [] } ] }
        """
        let formula = try XCTUnwrap(BrewParsers.parseRemoteFormulaInfo(from: Data(formulaJSON.utf8)))
        XCTAssertEqual(formula.name, "ripgrep")
        XCTAssertEqual(formula.version, "14.1.1")
        XCTAssertEqual(formula.dependencies, ["pcre2"])
        XCTAssertFalse(formula.isCask)
        XCTAssertFalse(formula.isInstalled)

        let caskJSON = """
        { "casks": [ { "token": "raycast", "name": ["Raycast"], "desc": "Launcher", "homepage": "https://raycast.com", "version": "1.90.0", "installed": "1.80.0", "auto_updates": true } ] }
        """
        let cask = try XCTUnwrap(BrewParsers.parseRemoteCaskInfo(from: Data(caskJSON.utf8)))
        XCTAssertEqual(cask.name, "raycast")
        XCTAssertEqual(cask.version, "1.90.0")
        XCTAssertTrue(cask.isCask)
        XCTAssertTrue(cask.autoUpdates)
        XCTAssertTrue(cask.isInstalled)

        XCTAssertNil(try BrewParsers.parseRemoteFormulaInfo(from: Data(#"{"formulae":[]}"#.utf8)))
        XCTAssertNil(try BrewParsers.parseRemoteCaskInfo(from: Data(#"{"casks":[]}"#.utf8)))
    }

    // MARK: Brewfile

    func testParseBrewfile() {
        let content = """
        # comment
        tap "homebrew/cask-fonts"
        tap "owner/repo", "https://github.com/owner/homebrew-repo"

        brew "wget"
        brew "homebrew/core/git"
        cask "firefox"
        mas "Xcode", id: 497799835
        vscode "ms-python.python"
        """
        let parsed = BrewParsers.parseBrewfile(content)
        XCTAssertEqual(parsed.entries.map(\.kind), ["tap", "tap", "brew", "brew", "cask", "mas"])
        XCTAssertEqual(parsed.entries.map(\.name), ["homebrew/cask-fonts", "owner/repo", "wget", "homebrew/core/git", "firefox", "Xcode"])
        XCTAssertEqual(parsed.entries.last?.masID, "497799835")
        XCTAssertEqual(parsed.otherLines, [#"vscode "ms-python.python""#])
        XCTAssertEqual(parsed.entries[1].kindLabel, "Tap")
        XCTAssertEqual(parsed.entries[2].kindLabel, "Formula")
        XCTAssertEqual(parsed.entries[4].kindLabel, "Cask")
        XCTAssertEqual(parsed.entries[5].kindLabel, "Mac App Store")
    }

    func testBuildBrewfilePreview() {
        let content = """
        tap "homebrew/cask-fonts"
        tap "owner/missing"
        brew "wget"
        brew "homebrew/core/git"
        brew "missing-tool"
        cask "firefox"
        cask "missing-app"
        mas "Xcode", id: 497799835
        """
        let preview = BrewParsers.buildBrewfilePreview(
            path: "/tmp/Brewfile",
            content: content,
            installedFormulae: ["wget", "git"],
            installedCasks: ["firefox"],
            installedTaps: ["homebrew/cask-fonts"]
        )
        XCTAssertEqual(preview.path, "/tmp/Brewfile")
        XCTAssertEqual(preview.entries.count, 8)
        XCTAssertEqual(preview.installedCount, 4)
        XCTAssertEqual(preview.missingCount, 3)
        XCTAssertEqual(preview.entries.first(where: { $0.name == "missing-app" })?.status, .missing)
        XCTAssertEqual(preview.entries.first(where: { $0.name == "Xcode" })?.status, .unknown)
    }

    func testShortName() {
        XCTAssertEqual(BrewParsers.shortName("homebrew/core/git"), "git")
        XCTAssertEqual(BrewParsers.shortName("wget"), "wget")
    }

    func testSearchNoResultsDetection() {
        XCTAssertTrue(BrewClient.isSearchNoResults("Error: No formulae or casks found for \"zzzz\"."))
        XCTAssertTrue(BrewClient.isSearchNoResults("Error: No casks found for foo."))
        XCTAssertTrue(BrewClient.isSearchNoResults("Error: No formula found for bar."))
        XCTAssertFalse(BrewClient.isSearchNoResults("Error: Failure while executing; git fetch failed"))
    }

    func testExtractJSON() {
        XCTAssertEqual(BrewParsers.extractJSONObject(from: "warning\n{\"a\":1}\n"), "{\"a\":1}")
        XCTAssertEqual(BrewParsers.extractJSONArray(from: "junk [1,2] junk"), "[1,2]")
        XCTAssertNil(BrewParsers.extractJSONObject(from: "no json here"))
    }

    // MARK: 2.0 cask details

    func testParseInstalledCasksDependenciesZapAndInstalledTime() throws {
        let json = """
        {
          "casks": [
            {
              "token": "demo",
              "name": ["Demo"],
              "version": "2.1",
              "installed": "2.0",
              "installed_time": 1798261715,
              "depends_on": {
                "macos": { ">=": ["12"] },
                "formula": ["openjdk"],
                "cask": ["docker"]
              },
              "artifacts": [
                { "app": ["Demo.app"] },
                { "zap": [
                    { "trash": ["~/Library/Application Support/Demo", "/Applications/Demo.app"] },
                    { "rm": ["/usr/local/bin/demo"] }
                ] }
              ]
            },
            {
              "token": "single-dep",
              "name": ["Single"],
              "version": "1.0",
              "installed": "1.0",
              "depends_on": { "formula": "python@3.12", "cask": "java" }
            }
          ]
        }
        """
        let casks = try BrewParsers.parseInstalledCasks(from: Data(json.utf8))
        XCTAssertEqual(casks.count, 2)
        let demo = try XCTUnwrap(casks.first)
        XCTAssertEqual(demo.dependencies, ["openjdk"])
        XCTAssertEqual(demo.caskDependencies, ["docker"])
        XCTAssertEqual(demo.zapPaths, [
            "~/Library/Application Support/Demo",
            "/Applications/Demo.app",
            "/usr/local/bin/demo",
        ])
        XCTAssertEqual(demo.installedAt, Date(timeIntervalSince1970: 1_798_261_715))

        let single = try XCTUnwrap(casks.last)
        XCTAssertEqual(single.dependencies, ["python@3.12"])
        XCTAssertEqual(single.caskDependencies, ["java"])
        XCTAssertEqual(single.zapPaths, [])
    }

    func testParseInstalledCasksCustomAppDirAndCaskroomDate() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("brewtea-caskroom-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let versionDir = tmp.appendingPathComponent("Caskroom/demo/1.2", isDirectory: true)
        try FileManager.default.createDirectory(at: versionDir, withIntermediateDirectories: true)
        let expected = Date(timeIntervalSince1970: 1_700_123_456)
        try FileManager.default.setAttributes([.modificationDate: expected], ofItemAtPath: versionDir.path)

        let json = """
        { "casks": [ { "token": "demo", "name": ["Demo"], "version": "1.2", "installed": "1.2", "artifacts": [ { "app": ["Demo.app"] } ] } ] }
        """
        let casks = try BrewParsers.parseInstalledCasks(
            from: Data(json.utf8),
            appDir: "/Volumes/My Apps",
            caskroomPath: tmp.appendingPathComponent("Caskroom").path
        )
        let demo = try XCTUnwrap(casks.first)
        XCTAssertEqual(demo.appPaths, ["/Volumes/My Apps/Demo.app"])
        let installedAt = try XCTUnwrap(demo.installedAt)
        XCTAssertEqual(installedAt.timeIntervalSince1970, expected.timeIntervalSince1970, accuracy: 1.0)
    }

    func testParseInstalledFormulaeKeepsMultipleInstalledVersions() throws {
        let json = """
        {
          "formulae": [
            {
              "name": "python@3.12",
              "versions": { "stable": "3.12.7" },
              "installed": [
                { "version": "3.12.6", "installed_on_request": true, "time": 1700000000 },
                { "version": "3.12.7", "installed_on_request": true, "time": 1700001000 }
              ]
            }
          ]
        }
        """
        let packages = try BrewParsers.parseInstalledFormulae(from: Data(json.utf8))
        let python = try XCTUnwrap(packages.first)
        XCTAssertEqual(python.installedVersion, "3.12.6")
        XCTAssertEqual(python.installedVersions, ["3.12.6", "3.12.7"])
    }

    func testRemoteCaskDependencies() throws {
        let json = """
        { "casks": [ { "token": "demo", "name": ["Demo"], "version": "1.0", "installed": "1.0", "depends_on": { "formula": ["openjdk"], "cask": ["docker"] } } ] }
        """
        let info = try XCTUnwrap(BrewParsers.parseRemoteCaskInfo(from: Data(json.utf8)))
        XCTAssertEqual(info.dependencies, ["openjdk"])
        XCTAssertEqual(info.caskDependencies, ["docker"])
    }

    // MARK: 2.0 interactive prompts, logs, snapshot diff

    func testDetectInteractivePrompt() {
        XCTAssertNotNil(BrewParsers.detectInteractivePrompt(in: "Password:"))
        XCTAssertNotNil(BrewParsers.detectInteractivePrompt(in: "==> Installing\nPassword:\n"))
        XCTAssertNotNil(BrewParsers.detectInteractivePrompt(in: "sudo: a password is required"))
        XCTAssertNotNil(BrewParsers.detectInteractivePrompt(in: "[sudo] password for jason:"))
        XCTAssertNotNil(BrewParsers.detectInteractivePrompt(in: "==> Continue? [Y/n] "))
        XCTAssertNotNil(BrewParsers.detectInteractivePrompt(in: "Do you want to continue? (y/n)"))
        XCTAssertNotNil(BrewParsers.detectInteractivePrompt(in: "Press RETURN to continue"))
        XCTAssertNil(BrewParsers.detectInteractivePrompt(in: "==> Downloading https://ghcr.io/v2/homebrew/core/wget\n==> Pouring wget--1.25.0.arm64_sequoia.bottle.tar.gz\n"))
        XCTAssertNil(BrewParsers.detectInteractivePrompt(in: ""))
    }

    func testParseServiceLogPaths() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("brewtea-svc-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let plist: [String: Any] = [
            "Label": "homebrew.mxcl.nginx",
            "StandardOutPath": "/opt/homebrew/var/log/nginx.log",
            "StandardErrorPath": "/opt/homebrew/var/log/nginx.log",
            "RunAtLoad": true,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: tmp)
        XCTAssertEqual(BrewParsers.parseServiceLogPaths(plistPath: tmp.path), ["/opt/homebrew/var/log/nginx.log"])
        XCTAssertEqual(BrewParsers.parseServiceLogPaths(plistPath: tmp.path + ".missing"), [])
        XCTAssertEqual(BrewParsers.plistRunAtLoad(plistPath: tmp.path), true)
        XCTAssertNil(BrewParsers.plistRunAtLoad(plistPath: tmp.path + ".missing"))
        let stopped: [String: Any] = ["Label": "homebrew.mxcl.redis", "RunAtLoad": false]
        let stoppedData = try PropertyListSerialization.data(fromPropertyList: stopped, format: .xml, options: 0)
        try stoppedData.write(to: tmp)
        XCTAssertEqual(BrewParsers.plistRunAtLoad(plistPath: tmp.path), false)
    }

    func testSnapshotRestoreDiff() {
        let snapshot = """
        brew "wget"
        brew "homebrew/core/git"
        cask "firefox"
        """
        let diff = BrewParsers.snapshotRestoreDiff(
            snapshotContent: snapshot,
            installedFormulae: ["wget", "extra-formula"],
            installedCasks: ["firefox", "extra-cask"],
            installedTaps: []
        )
        XCTAssertEqual(diff.added.map(\.name), ["homebrew/core/git"])
        XCTAssertEqual(diff.added.first?.status, .missing)
        XCTAssertEqual(diff.removed.map(\.kind), ["brew", "cask"])
        XCTAssertEqual(diff.removed.map(\.name), ["extra-formula", "extra-cask"])
    }
}
