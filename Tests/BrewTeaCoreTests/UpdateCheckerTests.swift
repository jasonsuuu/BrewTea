import XCTest
@testable import BrewTeaCore

final class UpdateCheckerTests: XCTestCase {
    func testVersionComparison() {
        XCTAssertTrue(UpdateChecker.isVersion("2.0.0", newerThan: "1.9.9"))
        XCTAssertTrue(UpdateChecker.isVersion("v2.1", newerThan: "2.0.9"))
        XCTAssertTrue(UpdateChecker.isVersion("2.10.0", newerThan: "2.9.1"))
        XCTAssertFalse(UpdateChecker.isVersion("2.0.0", newerThan: "2.0.0"))
        XCTAssertFalse(UpdateChecker.isVersion("1.9.9", newerThan: "2.0.0"))
        XCTAssertFalse(UpdateChecker.isVersion("2.0.1", newerThan: "2.0.1"))
    }

    func testReleaseURL() {
        XCTAssertEqual(
            UpdateChecker.releaseURL(repository: "owner/repo")?.absoluteString,
            "https://api.github.com/repos/owner/repo/releases/latest"
        )
        XCTAssertNil(UpdateChecker.releaseURL(repository: "bad repo"))
        XCTAssertNil(UpdateChecker.releaseURL(repository: ""))
    }

    func testParseRelease() throws {
        let json = """
        {
          "tag_name": "v2.0.0",
          "name": "BrewTea 2.0",
          "html_url": "https://github.com/example/BrewTea/releases/tag/v2.0.0",
          "body": "Big update",
          "published_at": "2026-12-01T10:00:00Z"
        }
        """
        let release = try UpdateChecker.parseRelease(data: Data(json.utf8))
        XCTAssertEqual(release.version, "2.0.0")
        XCTAssertEqual(release.tagName, "v2.0.0")
        XCTAssertEqual(release.name, "BrewTea 2.0")
        XCTAssertEqual(release.notes, "Big update")
        XCTAssertNotNil(release.publishedAt)
        XCTAssertTrue(release.isNewer(than: "1.9.0"))
    }

    func testParseReleaseRejectsInvalidPayload() {
        XCTAssertThrowsError(try UpdateChecker.parseRelease(data: Data("{}".utf8)))
        XCTAssertThrowsError(try UpdateChecker.parseRelease(data: Data("not json".utf8)))
        XCTAssertThrowsError(try UpdateChecker.parseRelease(data: Data("[]".utf8)))
    }
}
