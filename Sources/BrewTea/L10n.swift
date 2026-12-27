import Foundation
import BrewTeaCore

/// Localization helper backed by the String Catalog in `Resources/Localizable.xcstrings`.
/// Source language is zh-Hans; English (and other locales) fall back to the key
/// when a translation is not provided yet.
///
/// - Debug builds ship the raw `.xcstrings` and are read via `StringCatalog`.
/// - Release builds get the catalog compiled by SwiftPM into `.lproj/Localizable.strings`,
///   which is resolved through `Bundle.module`.
enum L10n {
    private static let catalog: StringCatalog? = {
        guard let url = Bundle.module.url(forResource: "Localizable", withExtension: "xcstrings") else {
            return nil
        }
        return StringCatalog(contentsOf: url)
    }()

    static func t(_ key: String) -> String {
        if let catalog {
            return catalog.preferredString(key, preferredLanguages: Locale.preferredLanguages)
        }
        return NSLocalizedString(key, bundle: .module, comment: "")
    }
}
