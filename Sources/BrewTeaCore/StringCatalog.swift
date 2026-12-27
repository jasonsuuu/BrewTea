import Foundation

/// Reads a compiled-agnostic Xcode String Catalog (`.xcstrings`) at runtime so
/// SwiftPM builds can localize without Xcode's `.strings` compilation step.
public struct StringCatalog: Sendable {
    private let translations: [String: [String: String]]

    public struct UnsupportedFormat: Error {}

    public init(data: Data) throws {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let strings = root["strings"] as? [String: Any] else {
            throw UnsupportedFormat()
        }
        var result: [String: [String: String]] = [:]
        for (key, rawEntry) in strings {
            guard let entry = rawEntry as? [String: Any],
                  let localizations = entry["localizations"] as? [String: Any] else { continue }
            var values: [String: String] = [:]
            for (language, rawLocalization) in localizations {
                guard let localization = rawLocalization as? [String: Any],
                      let unit = localization["stringUnit"] as? [String: Any],
                      let value = unit["value"] as? String else { continue }
                values[language] = value
            }
            if !values.isEmpty {
                result[key] = values
            }
        }
        self.translations = result
    }

    public init?(contentsOf url: URL) {
        guard let data = try? Data(contentsOf: url), let catalog = try? StringCatalog(data: data) else {
            return nil
        }
        self = catalog
    }

    public var keyCount: Int { translations.count }

    public var languages: Set<String> {
        Set(translations.values.flatMap { $0.keys })
    }

    /// Maps identifiers like `en-US`, `zh-Hans-CN`, `zh-Hant-TW` to catalog keys
    /// (`en`, `zh-Hans`, `zh-Hant`).
    public static func normalizeLanguage(_ identifier: String) -> String {
        let parts = identifier.split(separator: "-").map(String.init)
        guard let first = parts.first else { return identifier }
        let base = first.lowercased()
        if base == "zh" {
            if let script = parts.dropFirst().first(where: { $0.count == 4 }) {
                return "zh-\(script.prefix(1).uppercased() + script.dropFirst().lowercased())"
            }
            return "zh-Hans"
        }
        return base
    }

    public func string(_ key: String, language: String) -> String? {
        translations[key]?[language]
    }

    /// Resolves `key` for the first preferred language that has a translation,
    /// falling back to the source language, then to the key itself.
    public func preferredString(
        _ key: String,
        preferredLanguages: [String],
        sourceLanguage: String = "zh-Hans"
    ) -> String {
        guard let entry = translations[key] else { return key }
        for identifier in preferredLanguages {
            let normalized = Self.normalizeLanguage(identifier)
            if let value = entry[normalized] { return value }
            let base = normalized.split(separator: "-").first.map(String.init) ?? normalized
            if let value = entry[base] { return value }
        }
        return entry[sourceLanguage] ?? key
    }
}
