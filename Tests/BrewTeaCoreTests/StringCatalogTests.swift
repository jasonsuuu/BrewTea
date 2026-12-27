import XCTest
@testable import BrewTeaCore

final class StringCatalogTests: XCTestCase {
    private let sample = """
    {
      "sourceLanguage": "zh-Hans",
      "strings": {
        "概览": {
          "extractionState": "manual",
          "localizations": {
            "zh-Hans": { "stringUnit": { "state": "translated", "value": "概览" } },
            "en": { "stringUnit": { "state": "translated", "value": "Overview" } }
          }
        },
        "刷新": {
          "extractionState": "manual",
          "localizations": {
            "zh-Hans": { "stringUnit": { "state": "translated", "value": "刷新" } },
            "en": { "stringUnit": { "state": "translated", "value": "Refresh" } }
          }
        },
        "仅在中文存在": {
          "extractionState": "manual",
          "localizations": {
            "zh-Hans": { "stringUnit": { "state": "translated", "value": "仅在中文存在" } }
          }
        }
      },
      "version": "1.0"
    }
    """

    func testNormalizeLanguage() {
        XCTAssertEqual(StringCatalog.normalizeLanguage("en-US"), "en")
        XCTAssertEqual(StringCatalog.normalizeLanguage("EN"), "en")
        XCTAssertEqual(StringCatalog.normalizeLanguage("zh-Hans-CN"), "zh-Hans")
        XCTAssertEqual(StringCatalog.normalizeLanguage("zh-Hant-TW"), "zh-Hant")
        XCTAssertEqual(StringCatalog.normalizeLanguage("zh-CN"), "zh-Hans")
        XCTAssertEqual(StringCatalog.normalizeLanguage("ja-JP"), "ja")
    }

    func testPreferredStringResolution() throws {
        let catalog = try StringCatalog(data: Data(sample.utf8))
        XCTAssertEqual(catalog.keyCount, 3)
        XCTAssertEqual(catalog.languages, ["zh-Hans", "en"])
        XCTAssertEqual(catalog.preferredString("概览", preferredLanguages: ["en-US"]), "Overview")
        XCTAssertEqual(catalog.preferredString("刷新", preferredLanguages: ["zh-Hans-CN"]), "刷新")
        // Missing translation falls back to source language, then key.
        XCTAssertEqual(catalog.preferredString("仅在中文存在", preferredLanguages: ["en-US"]), "仅在中文存在")
        XCTAssertEqual(catalog.preferredString("不存在", preferredLanguages: ["en-US"]), "不存在")
        // Unknown language falls back to source.
        XCTAssertEqual(catalog.preferredString("概览", preferredLanguages: ["ja-JP"]), "概览")
        // Empty preference list falls back to source.
        XCTAssertEqual(catalog.preferredString("概览", preferredLanguages: []), "概览")
    }

    func testSecondPreferredLanguageUsedWhenFirstUnavailable() throws {
        let catalog = try StringCatalog(data: Data(sample.utf8))
        XCTAssertEqual(
            catalog.preferredString("仅在中文存在", preferredLanguages: ["ja-JP", "en-GB"]),
            "仅在中文存在"
        )
    }

    func testInvalidDataThrows() {
        XCTAssertThrowsError(try StringCatalog(data: Data("[]".utf8)))
        XCTAssertThrowsError(try StringCatalog(data: Data("not json".utf8)))
    }

    func testBundledAppCatalogIsValid() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // BrewTeaCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // package root
        let url = root.appendingPathComponent("Sources/BrewTea/Resources/Localizable.xcstrings")
        let catalog = try XCTUnwrap(StringCatalog(contentsOf: url))
        XCTAssertGreaterThan(catalog.keyCount, 300)
        XCTAssertTrue(catalog.languages.contains("zh-Hans"))
        XCTAssertTrue(catalog.languages.contains("en"))
        // Navigation titles have English translations.
        XCTAssertEqual(catalog.string("概览", language: "en"), "Overview")
        XCTAssertEqual(catalog.string("设置", language: "en"), "Settings")
    }
}
