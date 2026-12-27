import XCTest
@testable import BrewTeaCore

final class BrewCommandsTests: XCTestCase {
    func testGreedyFlags() {
        XCTAssertEqual(BrewCommands.greedyFlags("none"), [])
        XCTAssertEqual(BrewCommands.greedyFlags("greedy"), ["--greedy"])
        XCTAssertEqual(BrewCommands.greedyFlags("greedy-auto-updates"), ["--greedy-auto-updates"])
        XCTAssertEqual(BrewCommands.greedyFlags("unknown"), [])
    }

    func testInstall() {
        XCTAssertEqual(BrewCommands.install("wget", isCask: false), ["install", "wget"])
        XCTAssertEqual(BrewCommands.install("firefox", isCask: true), ["install", "--cask", "firefox"])
        XCTAssertEqual(BrewCommands.reinstall("wget", isCask: false), ["reinstall", "wget"])
        XCTAssertEqual(BrewCommands.reinstall("firefox", isCask: true), ["reinstall", "--cask", "firefox"])
    }

    func testUninstall() {
        XCTAssertEqual(BrewCommands.uninstall("wget", isCask: false), ["uninstall", "wget"])
        XCTAssertEqual(BrewCommands.uninstall("wget", isCask: false, zap: true), ["uninstall", "wget"])
        XCTAssertEqual(BrewCommands.uninstall("firefox", isCask: true), ["uninstall", "--cask", "firefox"])
        XCTAssertEqual(BrewCommands.uninstall("firefox", isCask: true, zap: true), ["uninstall", "--zap", "--cask", "firefox"])
        XCTAssertEqual(BrewCommands.uninstallAll(["a", "b"], isCask: false), ["uninstall", "a", "b"])
        XCTAssertEqual(BrewCommands.uninstallAll(["x", "y"], isCask: true), ["uninstall", "--cask", "x", "y"])
    }

    func testBatchPinAndDependencyQueries() {
        XCTAssertEqual(BrewCommands.pinAll(["git", "wget"]), ["pin", "git", "wget"])
        XCTAssertEqual(BrewCommands.unpinAll(["git", "wget"]), ["unpin", "git", "wget"])
        XCTAssertEqual(BrewCommands.depsTree("wget"), ["deps", "--tree", "wget"])
        XCTAssertEqual(BrewCommands.usesInstalled("openssl@3"), ["uses", "--installed", "openssl@3"])
    }

    func testUpgrade() {
        XCTAssertEqual(BrewCommands.upgrade("wget", isCask: false), ["upgrade", "wget"])
        XCTAssertEqual(BrewCommands.upgrade("firefox", isCask: true), ["upgrade", "--cask", "firefox"])
        XCTAssertEqual(BrewCommands.upgrade("firefox", isCask: true, outdatedMode: "greedy"), ["upgrade", "--cask", "--greedy", "firefox"])
        XCTAssertEqual(BrewCommands.upgrade("wget", isCask: false, outdatedMode: "greedy"), ["upgrade", "wget"])
    }

    func testUpgradeSelectedAndAll() {
        XCTAssertEqual(BrewCommands.upgradeSelected(["git", "wget"], isCask: false), ["upgrade", "git", "wget"])
        XCTAssertEqual(BrewCommands.upgradeSelected(["a", "b"], isCask: true), ["upgrade", "--cask", "a", "b"])
        XCTAssertEqual(BrewCommands.upgradeAll(outdatedMode: "none"), ["upgrade"])
        XCTAssertEqual(BrewCommands.upgradeAll(outdatedMode: "greedy"), ["upgrade", "--greedy"])
        XCTAssertEqual(BrewCommands.upgradeAll(outdatedMode: "greedy", kind: "formula"), ["upgrade", "--formula"])
        XCTAssertEqual(BrewCommands.upgradeAll(outdatedMode: "greedy", kind: "cask"), ["upgrade", "--greedy", "--cask"])
    }

    func testUpgradeSelectedCaskUsesSameGreedyFlagsAsSingle() {
        for mode in [BrewCommands.outdatedModeNone, BrewCommands.outdatedModeGreedy, BrewCommands.outdatedModeGreedyAutoUpdates] {
            let single = BrewCommands.upgrade("firefox", isCask: true, outdatedMode: mode)
            let batch = BrewCommands.upgradeSelected(["firefox", "raycast"], isCask: true, outdatedMode: mode)
            let singleFlags = single.filter { $0.hasPrefix("--") }
            let batchFlags = Array(batch.dropFirst().prefix { $0.hasPrefix("--") })
            XCTAssertEqual(batchFlags, singleFlags, mode)
        }
        XCTAssertEqual(
            BrewCommands.upgradeSelected(["firefox", "raycast"], isCask: true, outdatedMode: "greedy"),
            ["upgrade", "--cask", "--greedy", "firefox", "raycast"]
        )
        XCTAssertEqual(
            BrewCommands.upgradeSelected(["firefox"], isCask: true, outdatedMode: "greedy-auto-updates"),
            ["upgrade", "--cask", "--greedy-auto-updates", "firefox"]
        )
        // Formulae never take cask greedy flags.
        XCTAssertEqual(
            BrewCommands.upgradeSelected(["git", "wget"], isCask: false, outdatedMode: "greedy"),
            ["upgrade", "git", "wget"]
        )
    }

    func testCaskOptionsEnvEscapingAndNoQuarantine() {
        XCTAssertEqual(
            BrewCommands.caskOptionsEnv(appDir: "/Applications/My Apps", noQuarantine: false, customOpts: ""),
            ["--appdir='/Applications/My Apps'"]
        )
        XCTAssertEqual(
            BrewCommands.caskOptionsEnv(appDir: "", noQuarantine: true, customOpts: ""),
            ["--no-quarantine"]
        )
        XCTAssertEqual(
            BrewCommands.caskOptionsEnv(appDir: "/Volumes/Apps", noQuarantine: true, customOpts: "--no-quarantine --require-sha"),
            ["--appdir=/Volumes/Apps", "--no-quarantine", "--require-sha"]
        )
        XCTAssertEqual(
            BrewCommands.caskOptionsEnv(appDir: "/Volumes/Apps", noQuarantine: false, customOpts: "--appdir=/Other --no-quarantine"),
            ["--appdir=/Volumes/Apps", "--no-quarantine"]
        )
        XCTAssertEqual(
            BrewCommands.caskOptionsEnv(appDir: "/tmp/它是 'Apps'", noQuarantine: false, customOpts: ""),
            ["--appdir='/tmp/它是 '\\''Apps'\\'''"]
        )
    }

    func testOutdated() {
        XCTAssertEqual(BrewCommands.outdated(mode: "none"), ["outdated", "--json=v2"])
        XCTAssertEqual(BrewCommands.outdated(mode: "greedy"), ["outdated", "--json=v2", "--greedy"])
        XCTAssertEqual(BrewCommands.outdated(mode: "none", customArgs: "--verbose  --debug"), ["outdated", "--json=v2", "--verbose", "--debug"])
    }

    func testTapAndTrust() {
        XCTAssertEqual(BrewCommands.tap(name: "homebrew/cask-fonts"), ["tap", "homebrew/cask-fonts"])
        XCTAssertEqual(BrewCommands.tap(name: "owner/repo", url: " https://example.com/repo.git "), ["tap", "owner/repo", "https://example.com/repo.git"])
        XCTAssertEqual(BrewCommands.untap(name: "owner/repo"), ["untap", "owner/repo"])
        XCTAssertEqual(BrewCommands.untap(name: "owner/repo", force: true), ["untap", "--force", "owner/repo"])
        XCTAssertEqual(BrewCommands.trust(name: "owner/repo"), ["trust", "owner/repo"])
        XCTAssertEqual(BrewCommands.untrust(name: "owner/repo"), ["untrust", "--tap", "owner/repo"])
        XCTAssertEqual(BrewCommands.service("start", name: "nginx"), ["services", "start", "nginx"])
    }

    func testBrewfileCommands() {
        XCTAssertEqual(BrewCommands.brewfileDump(path: "/tmp/Brewfile"), ["bundle", "dump", "--file=/tmp/Brewfile", "--force"])
        XCTAssertEqual(BrewCommands.brewfileInstall(path: "/tmp/Brewfile", cleanup: false), ["bundle", "install", "--file=/tmp/Brewfile"])
        XCTAssertEqual(BrewCommands.brewfileInstall(path: "/tmp/Brewfile", cleanup: true), ["bundle", "install", "--file=/tmp/Brewfile", "--force-cleanup"])
    }

    func testFormatAndShellEscape() {
        XCTAssertEqual(BrewCommands.shellEscape("wget"), "wget")
        XCTAssertEqual(BrewCommands.shellEscape("--file=/tmp/a.Brewfile"), "--file=/tmp/a.Brewfile")
        XCTAssertEqual(BrewCommands.shellEscape("hello world"), "'hello world'")
        XCTAssertEqual(BrewCommands.shellEscape("it's"), "'it'\\''s'")
        XCTAssertEqual(BrewCommands.shellEscape(""), "''")
        XCTAssertEqual(
            BrewCommands.format(["upgrade", "--cask", "My App"], brewPath: "/opt/homebrew/bin/brew"),
            "/opt/homebrew/bin/brew upgrade --cask 'My App'"
        )
    }
}
