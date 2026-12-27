import XCTest
@testable import BrewTeaCore

final class EnvironmentRegressionTests: XCTestCase {
    // B10 — settings-managed keys must not leak in from the user's shell.

    private let managedProxyKeys = ["http_proxy", "https_proxy", "all_proxy", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"]

    private var pollutedBase: [String: String] {
        [
            "PATH": "/usr/bin:/bin",
            "HOMEBREW_BOTTLE_DOMAIN": "https://old-mirror.example.com/bottles",
            "HOMEBREW_CASK_OPTS": "--appdir=/Old --no-quarantine",
            "http_proxy": "http://old:1",
            "https_proxy": "http://old:1",
            "all_proxy": "http://old:1",
            "HTTP_PROXY": "http://old:1",
            "HTTPS_PROXY": "http://old:1",
            "ALL_PROXY": "http://old:1",
        ]
    }

    func testDefaultSettingsClearInheritedManagedKeys() {
        let env = BrewEnvironment.environment(
            brewPath: "/opt/homebrew/bin/brew",
            settings: AppSettings(),
            base: pollutedBase
        )
        XCTAssertNil(env["HOMEBREW_BOTTLE_DOMAIN"])
        XCTAssertNil(env["HOMEBREW_CASK_OPTS"])
        for key in managedProxyKeys {
            XCTAssertNil(env[key], "inherited \(key) should be cleared when proxy setting is empty")
        }
        // Unrelated inherited variables are kept.
        XCTAssertEqual(env["PATH"]?.contains("/usr/bin"), true)
    }

    func testExplicitSettingsWriteManagedKeysOverrideInheritedValues() {
        var settings = AppSettings()
        settings.mirrorPreset = "tuna"
        settings.proxy = "http://127.0.0.1:7890"
        settings.caskAppDir = "/Applications/My Apps"
        settings.noQuarantine = true
        let env = BrewEnvironment.environment(
            brewPath: "/opt/homebrew/bin/brew",
            settings: settings,
            base: pollutedBase
        )
        XCTAssertEqual(env["HOMEBREW_BOTTLE_DOMAIN"], "https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles")
        XCTAssertEqual(env["HOMEBREW_CASK_OPTS"], "--appdir='/Applications/My Apps' --no-quarantine")
        for key in managedProxyKeys {
            XCTAssertEqual(env[key], "http://127.0.0.1:7890", key)
        }
    }

    func testSwitchingBackToOfficialClearsPreviousMirror() {
        var settings = AppSettings()
        settings.mirrorPreset = "official"
        settings.customBottleDomain = "   "
        let env = BrewEnvironment.environment(
            brewPath: "/opt/homebrew/bin/brew",
            settings: settings,
            base: pollutedBase
        )
        XCTAssertNil(env["HOMEBREW_BOTTLE_DOMAIN"])
    }
}
