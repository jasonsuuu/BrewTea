import XCTest
@testable import BrewTeaCore

/// Parses real Homebrew 7.x outputs captured with `brew …` (see Tests/Fixtures/README.md).
final class FixtureTests: XCTestCase {
    private static let fixturesURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // BrewTeaCoreTests
        .deletingLastPathComponent() // Tests
        .appendingPathComponent("Fixtures")

    private func data(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> Data {
        let url = Self.fixturesURL.appendingPathComponent(name)
        return try XCTUnwrap(try? Data(contentsOf: url), "missing fixture \(name)", file: file, line: line)
    }

    func testRealFormulaInfo() throws {
        let packages = try BrewParsers.parseInstalledFormulae(from: try data("info_formula.json"))
        let dav1d = try XCTUnwrap(packages.first { $0.name == "dav1d" })
        XCTAssertFalse(dav1d.isCask)
        XCTAssertFalse(dav1d.installedVersion.isEmpty)
        XCTAssertFalse(dav1d.installedVersions.isEmpty)
        XCTAssertEqual(dav1d.fullName, "dav1d")
    }

    func testRealCaskInfo() throws {
        let casks = try BrewParsers.parseInstalledCasks(
            from: try data("info_cask.json"),
            appDir: "/Applications",
            caskroomPath: "/nonexistent-caskroom-for-fixture"
        )
        let iina = try XCTUnwrap(casks.first { $0.name == "iina" })
        XCTAssertTrue(iina.isCask)
        XCTAssertFalse(iina.installedVersion.isEmpty)
        XCTAssertFalse(iina.desc.isEmpty)
        XCTAssertNotNil(iina.installedAt)
    }

    func testRealOutdatedJSON() throws {
        let raw = String(decoding: try data("outdated.json"), as: UTF8.self)
        let report = try BrewParsers.parseOutdated(output: raw)
        XCTAssertTrue(report.formulae.isEmpty)
        XCTAssertTrue(report.casks.isEmpty)
    }

    func testRealTapInfo() throws {
        let taps = try BrewParsers.parseTapInfo(from: try data("tap_info.json"))
        let tap = try XCTUnwrap(taps.first { $0.name == "xcodesorg/made" })
        XCTAssertFalse(tap.official)
        XCTAssertTrue(tap.trusted ?? false)
        XCTAssertGreaterThanOrEqual(tap.formulaCount, 1)
    }

    func testRealServicesJSONEmpty() throws {
        let services = try BrewParsers.parseServices(from: try data("services.json"))
        XCTAssertTrue(services.isEmpty)
    }

    func testServiceSampleSchema() throws {
        let json = "[\(String(decoding: try data("services_sample.json"), as: UTF8.self))]"
        let services = try BrewParsers.parseServices(from: Data(json.utf8))
        XCTAssertEqual(services.count, 1)
        XCTAssertEqual(services.first?.name, "redis")
        XCTAssertEqual(services.first?.status, "started")
        XCTAssertTrue(services.first?.isRunning ?? false)
        XCTAssertEqual(services.first?.exitCode, 0)
    }

    func testRealRemoteFormulaPayload() throws {
        let info = try BrewParsers.parseRemoteFormulaInfo(from: try data("payload_formula.json"))
        let formula = try XCTUnwrap(info)
        XCTAssertEqual(formula.name, "wget")
        XCTAssertFalse(formula.version.isEmpty)
    }
}
