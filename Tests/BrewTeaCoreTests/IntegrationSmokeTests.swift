import XCTest
@testable import BrewTeaCore

/// Read-only smoke tests against the real `brew` binary on the host.
/// Skipped unless `BREWTEA_INTEGRATION=1` is set in the environment.
final class IntegrationSmokeTests: XCTestCase {
    private func requireIntegration() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["BREWTEA_INTEGRATION"] == "1",
            "Set BREWTEA_INTEGRATION=1 to run integration smoke tests"
        )
    }

    private func makeClient() throws -> BrewClient {
        let path = try XCTUnwrap(BrewEnvironment.locate(customPath: ""), "brew not found")
        let settings = AppSettings()
        return BrewClient(
            executablePath: path,
            environment: BrewEnvironment.environment(brewPath: path, settings: settings)
        )
    }

    func testReadOnlyBrewEnvironmentAndLists() async throws {
        try requireIntegration()
        let client = try makeClient()
        let version = try await client.brewVersion()
        XCTAssertTrue(version.lowercased().contains("homebrew"))
        let prefix = try await client.prefix()
        XCTAssertFalse(prefix.isEmpty)
        let formulae = try await client.installedFormulae()
        XCTAssertFalse(formulae.isEmpty)
        let casks = try await client.installedCasks()
        XCTAssertTrue(casks.allSatisfy(\.isCask))
        _ = try await client.outdated(mode: BrewCommands.outdatedModeNone)
        let taps = try await client.taps()
        XCTAssertFalse(taps.isEmpty)
        let services = try await client.services()
        XCTAssertTrue(services.allSatisfy { !$0.name.isEmpty })
    }

    func testCaskOptionsEnvironmentEscaping() throws {
        try requireIntegration()
        // Pure env check, no brew execution: the spaced appdir must stay a single shell token.
        var settings = AppSettings()
        settings.caskAppDir = "/Volumes/My Disk/Applications"
        settings.noQuarantine = true
        let env = BrewEnvironment.environment(brewPath: "/opt/homebrew/bin/brew", settings: settings)
        let opts = try XCTUnwrap(env["HOMEBREW_CASK_OPTS"])
        XCTAssertTrue(opts.contains("--no-quarantine"))
        XCTAssertTrue(opts.contains("--appdir='/Volumes/My Disk/Applications'") || opts.contains("--appdir=/Volumes/My\\ Disk/Applications"))
    }
}
