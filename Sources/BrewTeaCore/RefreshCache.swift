import Foundation

/// Disk snapshot of the last successful refresh so the first screen can be
/// populated immediately on launch before Homebrew responds.
public struct RefreshCachePayload: Codable, Sendable {
    public let savedAt: Date
    public let brewVersion: String
    public let brewPrefix: String
    public let formulae: [BrewPackage]
    public let casks: [BrewPackage]
    public let outdatedReport: OutdatedReport?

    public init(
        savedAt: Date = Date(),
        brewVersion: String,
        brewPrefix: String,
        formulae: [BrewPackage],
        casks: [BrewPackage],
        outdatedReport: OutdatedReport?
    ) {
        self.savedAt = savedAt
        self.brewVersion = brewVersion
        self.brewPrefix = brewPrefix
        self.formulae = formulae
        self.casks = casks
        self.outdatedReport = outdatedReport
    }
}

public enum RefreshCache {
    public static let defaultMaxAge: TimeInterval = 24 * 3600

    public static func defaultURL(directory: URL = SettingsStore.directory) -> URL {
        directory.appendingPathComponent("cache/refresh.json", isDirectory: false)
    }

    public static func save(_ payload: RefreshCachePayload, url: URL = defaultURL()) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            let data = try encoder.encode(payload)
            try data.write(to: url, options: .atomic)
        } catch {
            // Cache writes are best-effort.
        }
    }

    public static func load(
        url: URL = defaultURL(),
        maxAge: TimeInterval = defaultMaxAge,
        now: Date = Date()
    ) -> RefreshCachePayload? {
        guard let data = try? Data(contentsOf: url),
              let payload = try? JSONDecoder().decode(RefreshCachePayload.self, from: data) else {
            return nil
        }
        guard now.timeIntervalSince(payload.savedAt) <= maxAge else { return nil }
        return payload
    }

    public static func clear(url: URL = defaultURL()) {
        try? FileManager.default.removeItem(at: url)
    }
}
