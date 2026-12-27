import Foundation

// MARK: - Models

public struct InstalledApp: Hashable, Sendable {
    public let name: String
    public let fileName: String
    public let path: String
    public let bundleID: String
    public let version: String
    public let isAppStore: Bool
    public let isSystem: Bool

    public init(name: String, fileName: String, path: String, bundleID: String, version: String, isAppStore: Bool, isSystem: Bool) {
        self.name = name
        self.fileName = fileName
        self.path = path
        self.bundleID = bundleID
        self.version = version
        self.isAppStore = isAppStore
        self.isSystem = isSystem
    }
}

public struct CaskIndexEntry: Hashable, Sendable {
    public let token: String
    public let names: [String]
    public let version: String
    public let desc: String
    public let autoUpdates: Bool

    public init(token: String, names: [String], version: String, desc: String, autoUpdates: Bool) {
        self.token = token
        self.names = names
        self.version = version
        self.desc = desc
        self.autoUpdates = autoUpdates
    }
}

public struct CaskAppArtifact: Hashable, Codable, Sendable {
    public let appName: String
    public let target: String?

    public init(appName: String, target: String? = nil) {
        self.appName = appName
        self.target = target
    }
}

public struct CaskMetadata: Hashable, Codable, Sendable {
    public let token: String
    public let names: [String]
    public let version: String
    public let desc: String
    public let autoUpdates: Bool
    public let deprecated: Bool
    public let deprecationReason: String
    public let installedVersion: String
    public let apps: [CaskAppArtifact]

    public init(
        token: String,
        names: [String] = [],
        version: String = "",
        desc: String = "",
        autoUpdates: Bool = false,
        deprecated: Bool = false,
        deprecationReason: String = "",
        installedVersion: String = "",
        apps: [CaskAppArtifact] = []
    ) {
        self.token = token
        self.names = names
        self.version = version
        self.desc = desc
        self.autoUpdates = autoUpdates
        self.deprecated = deprecated
        self.deprecationReason = deprecationReason
        self.installedVersion = installedVersion
        self.apps = apps
    }
}

public enum AdoptionCategory: String, CaseIterable, Sendable, Identifiable {
    case adoptable
    case versionDifference
    case uncertain

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .adoptable: return "可纳入管理"
        case .versionDifference: return "版本不同"
        case .uncertain: return "匹配不确定"
        }
    }
}

public enum AdoptionKind: String, Sendable {
    case sameVersion
    case autoUpdates
    case versionMismatch
    case uncertain

    public var category: AdoptionCategory {
        switch self {
        case .sameVersion, .autoUpdates: return .adoptable
        case .versionMismatch: return .versionDifference
        case .uncertain: return .uncertain
        }
    }

    public var sortOrder: Int {
        switch self {
        case .sameVersion: return 0
        case .autoUpdates: return 1
        case .versionMismatch: return 2
        case .uncertain: return 3
        }
    }
}

public struct AdoptableApp: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let path: String
    public let bundleID: String
    public let installedVersion: String
    public let token: String
    public let caskName: String
    public let caskVersion: String
    public let caskDesc: String
    public let autoUpdates: Bool
    public let kind: AdoptionKind

    public init(
        name: String,
        path: String,
        bundleID: String,
        installedVersion: String,
        token: String,
        caskName: String,
        caskVersion: String,
        caskDesc: String,
        autoUpdates: Bool,
        kind: AdoptionKind
    ) {
        self.id = path
        self.name = name
        self.path = path
        self.bundleID = bundleID
        self.installedVersion = installedVersion
        self.token = token
        self.caskName = caskName
        self.caskVersion = caskVersion
        self.caskDesc = caskDesc
        self.autoUpdates = autoUpdates
        self.kind = kind
    }

    public var category: AdoptionCategory { kind.category }

    public var explanation: String {
        let installed = installedVersion.isEmpty ? "未知版本" : installedVersion
        let latest = caskVersion.isEmpty ? "未知版本" : caskVersion
        switch kind {
        case .sameVersion:
            return "与 Cask 版本相同（\(latest)），纳入管理后现有应用会原样保留。"
        case .autoUpdates:
            if installedVersion.isEmpty {
                return "该 Cask 跟踪最新版本（\(latest)）并支持自动更新，可直接纳入管理。"
            }
            return "已安装 \(installed)，与 Cask 版本 \(latest) 不同；该应用支持自动更新，Homebrew 可忽略版本差异直接纳入管理。"
        case .versionMismatch:
            return "已安装 \(installed)，与 Cask 版本 \(latest) 不同。纳入管理时 Homebrew 可能需要重新下载或确认版本。"
        case .uncertain:
            return "仅按名称推测匹配 Cask「\(token)」（Cask 版本 \(latest)），纳入管理前请确认是同一款应用。"
        }
    }
}

public struct AdoptionScanResult: Sendable, Equatable {
    public let candidates: [AdoptableApp]
    public let homebrewManagedCount: Int
    public let appStoreApps: [String]
    public let systemAppCount: Int
    public let unmatchedApps: [String]

    public init(
        candidates: [AdoptableApp] = [],
        homebrewManagedCount: Int = 0,
        appStoreApps: [String] = [],
        systemAppCount: Int = 0,
        unmatchedApps: [String] = []
    ) {
        self.candidates = candidates
        self.homebrewManagedCount = homebrewManagedCount
        self.appStoreApps = appStoreApps
        self.systemAppCount = systemAppCount
        self.unmatchedApps = unmatchedApps
    }

    public static let empty = AdoptionScanResult()

    public func count(for category: AdoptionCategory?) -> Int {
        guard let category else { return candidates.count }
        return candidates.filter { $0.category == category }.count
    }

    public func candidates(in category: AdoptionCategory?) -> [AdoptableApp] {
        guard let category else { return candidates }
        return candidates.filter { $0.category == category }
    }
}

// MARK: - Cask catalog (Homebrew API cache payload)

public enum CaskCatalog {
    public static func defaultPayloadURL() -> URL? {
        let fm = FileManager.default
        var roots: [URL] = []
        if let cache = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
            roots.append(cache.appendingPathComponent("Homebrew/api", isDirectory: true))
        }
        roots.append(fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/Homebrew/api", isDirectory: true))
        for root in roots {
            let internalDir = root.appendingPathComponent("internal", isDirectory: true)
            guard let files = try? fm.contentsOfDirectory(at: internalDir, includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            let candidates = files.filter { $0.lastPathComponent.hasPrefix("packages.") && $0.lastPathComponent.hasSuffix(".jws.json.payload") }
            let sorted = candidates.sorted { lhs, rhs in
                let l = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let r = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return l > r
            }
            if let newest = sorted.first { return newest }
        }
        return nil
    }

    public static func load(payloadURL: URL? = nil) -> [String: CaskIndexEntry]? {
        guard let url = payloadURL ?? defaultPayloadURL(), let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) else { return nil }
        return parse(payloadData: data)
    }

    /// The payload file is NDJSON: line 1 is the JWS envelope, line 2 holds the actual JSON payload.
    /// Parsing is deliberately tolerant (string or array names, numeric versions,
    /// malformed entries skipped) because the payload format evolves.
    public static func parse(payloadData data: Data) -> [String: CaskIndexEntry]? {
        let payload: Data.SubSequence
        if let newline = data.firstIndex(of: 0x0A) {
            payload = data[data.index(after: newline)...]
        } else {
            payload = data[...]
        }
        let trimmed = String(decoding: payload, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let root = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) as? [String: Any],
              let casks = root["casks"] as? [String: Any] else {
            return nil
        }
        var result: [String: CaskIndexEntry] = [:]
        result.reserveCapacity(casks.count)
        for (token, raw) in casks {
            guard let entry = raw as? [String: Any] else { continue }
            var names: [String] = []
            if let list = entry["names"] as? [Any] {
                names = list.compactMap { $0 as? String }
            } else if let single = entry["names"] as? String {
                names = [single]
            } else if let list = entry["name"] as? [Any] {
                names = list.compactMap { $0 as? String }
            } else if let single = entry["name"] as? String {
                names = [single]
            }
            var version = ""
            if let text = entry["version"] as? String {
                version = text
            } else if let number = entry["version"] as? NSNumber {
                version = number.stringValue
            }
            var autoUpdates = false
            if let flag = entry["auto_updates"] as? Bool {
                autoUpdates = flag
            } else if let flag = entry["auto_updates"] as? NSNumber {
                autoUpdates = flag.boolValue
            }
            result[token] = CaskIndexEntry(
                token: token,
                names: names,
                version: version,
                desc: entry["desc"] as? String ?? "",
                autoUpdates: autoUpdates
            )
        }
        return result
    }

    public static func catalog(fromTokens tokens: [String]) -> [String: CaskIndexEntry] {
        var result: [String: CaskIndexEntry] = [:]
        result.reserveCapacity(tokens.count)
        for token in tokens {
            result[token] = CaskIndexEntry(token: token, names: [], version: "", desc: "", autoUpdates: false)
        }
        return result
    }
}

// MARK: - Version helpers

public enum AppVersion {
    /// Strips build metadata after a comma: `5.8.0,50800.0.2612221313` -> `5.8.0`.
    public static func primary(_ version: String) -> String {
        let first = version.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? version
        return first.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func normalize(_ version: String) -> String {
        var value = primary(version).lowercased()
        if value.hasPrefix("v"), value.count > 1, value.dropFirst().first?.isNumber == true {
            value.removeFirst()
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func numericComponents(_ value: String) -> [Int]? {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy({ $0.isNumber }), let number = Int(part) else { return nil }
            numbers.append(number)
        }
        return numbers
    }

    public static func matches(_ lhs: String, _ rhs: String) -> Bool {
        let a = normalize(lhs)
        let b = normalize(rhs)
        guard !a.isEmpty, !b.isEmpty, a != "latest", b != "latest" else { return false }
        if a == b { return true }
        guard let pa = numericComponents(a), let pb = numericComponents(b) else { return false }
        let count = max(pa.count, pb.count)
        for index in 0..<count {
            let x = index < pa.count ? pa[index] : 0
            let y = index < pb.count ? pb[index] : 0
            if x != y { return false }
        }
        return true
    }
}

// MARK: - Matching engine

public enum AppAdoption {
    public static func normalize(_ value: String) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: value.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        return String(view)
    }

    public static func stripAppExtension(_ name: String) -> String {
        var trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasSuffix(".app") {
            trimmed = String(trimmed.dropLast(4))
        }
        return trimmed
    }

    private static func lastComponent(_ path: String) -> String {
        (path as NSString).lastPathComponent
    }

    private static func nameKeys(for app: InstalledApp) -> Set<String> {
        var keys = Set<String>()
        for candidate in [stripAppExtension(app.fileName), app.name] {
            let normalized = normalize(candidate)
            if normalized.count >= 3 { keys.insert(normalized) }
        }
        return keys
    }

    public static func normalizePath(_ path: String) -> String {
        var expanded = path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if expanded == "~" {
            expanded = home
        } else if expanded.hasPrefix("~/") {
            expanded = home + String(expanded.dropFirst(1))
        }
        return URL(fileURLWithPath: expanded).resolvingSymlinksInPath().standardizedFileURL.path.lowercased()
    }

    /// Tokens worth fetching metadata for, ranked by name closeness to `app`.
    public static func candidateTokens(for app: InstalledApp, catalog: [String: CaskIndexEntry], limit: Int? = nil) -> [String] {
        let keys = nameKeys(for: app)
        guard !keys.isEmpty else { return [] }
        var scored: [(token: String, score: Int)] = []
        for (token, entry) in catalog {
            let tokenNorm = normalize(token)
            guard tokenNorm.count >= 3 else { continue }
            var score = 0
            for key in keys where key.count >= 3 {
                if tokenNorm == key {
                    score = max(score, 100)
                } else if tokenNorm.hasPrefix(key) {
                    score = max(score, 60 - min(30, tokenNorm.count - key.count))
                } else if key.hasPrefix(tokenNorm) && tokenNorm.count >= 4 {
                    score = max(score, 50 - min(30, key.count - tokenNorm.count))
                }
                for name in entry.names {
                    let nameNorm = normalize(name)
                    guard nameNorm.count >= 3 else { continue }
                    if nameNorm == key {
                        score = max(score, 90)
                    } else if nameNorm.hasPrefix(key) {
                        score = max(score, 55 - min(30, nameNorm.count - key.count))
                    } else if key.hasPrefix(nameNorm) && nameNorm.count >= 4 {
                        score = max(score, 45 - min(30, key.count - nameNorm.count))
                    }
                }
            }
            if score > 0 { scored.append((token, score)) }
        }
        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.token.count != rhs.token.count { return lhs.token.count < rhs.token.count }
            return lhs.token < rhs.token
        }
        let tokens = scored.map(\.token)
        if let limit { return Array(tokens.prefix(limit)) }
        return tokens
    }

    private static func artifactScore(fileNorm: String, displayNorm: String, cask: CaskMetadata) -> Int {
        var best = 0
        for artifact in cask.apps {
            let appNorm = normalize(stripAppExtension(lastComponent(artifact.appName)))
            if !appNorm.isEmpty {
                if appNorm == fileNorm { best = max(best, 2) } else if appNorm == displayNorm { best = max(best, 1) }
            }
            if let target = artifact.target, !target.isEmpty {
                let targetNorm = normalize(stripAppExtension(lastComponent(target)))
                if !targetNorm.isEmpty {
                    if targetNorm == fileNorm { best = max(best, 3) } else if targetNorm == displayNorm { best = max(best, 2) }
                }
            }
        }
        return best
    }

    private static func nameScore(keys: Set<String>, cask: CaskMetadata) -> Int {
        var caskKeys = cask.names.map { normalize($0) }
        caskKeys.append(normalize(cask.token))
        var best = 0
        for caskKey in caskKeys where caskKey.count >= 3 {
            for key in keys where key.count >= 3 {
                if caskKey == key {
                    best = max(best, 100)
                } else if caskKey.hasPrefix(key) || key.hasPrefix(caskKey) {
                    best = max(best, 50 - min(30, abs(caskKey.count - key.count)))
                }
            }
        }
        return best
    }

    public static func classify(installedVersion: String, caskVersion: String, autoUpdates: Bool) -> AdoptionKind {
        let caskPrimary = AppVersion.primary(caskVersion)
        let installed = installedVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if AppVersion.matches(installed, caskPrimary) { return .sameVersion }
        if caskPrimary.isEmpty || caskPrimary.lowercased() == "latest" || autoUpdates { return .autoUpdates }
        return .versionMismatch
    }

    public static func resolve(app: InstalledApp, candidateTokens: [String], metadata: [String: CaskMetadata]) -> AdoptableApp? {
        let casks = candidateTokens.compactMap { metadata[$0] }
        guard !casks.isEmpty else { return nil }
        let keys = nameKeys(for: app)
        let fileNorm = normalize(stripAppExtension(app.fileName))
        let displayNorm = normalize(app.name)

        struct Candidate {
            let cask: CaskMetadata
            let artifact: Int
            let name: Int
        }

        let candidates: [Candidate] = casks.map { cask in
            Candidate(
                cask: cask,
                artifact: artifactScore(fileNorm: fileNorm, displayNorm: displayNorm, cask: cask),
                name: nameScore(keys: keys, cask: cask)
            )
        }

        func pick(_ list: [Candidate]) -> Candidate? {
            list.sorted { lhs, rhs in
                if lhs.artifact != rhs.artifact { return lhs.artifact > rhs.artifact }
                if lhs.name != rhs.name { return lhs.name > rhs.name }
                if lhs.cask.deprecated != rhs.cask.deprecated { return !lhs.cask.deprecated }
                if lhs.cask.token.count != rhs.cask.token.count { return lhs.cask.token.count < rhs.cask.token.count }
                return lhs.cask.token < rhs.cask.token
            }.first
        }

        func make(_ cask: CaskMetadata, kind: AdoptionKind) -> AdoptableApp {
            AdoptableApp(
                name: app.name,
                path: app.path,
                bundleID: app.bundleID,
                installedVersion: app.version,
                token: cask.token,
                caskName: cask.names.first ?? cask.token,
                caskVersion: cask.version,
                caskDesc: cask.desc,
                autoUpdates: cask.autoUpdates,
                kind: kind
            )
        }

        if let best = pick(candidates.filter { $0.artifact > 0 }) {
            let kind = classify(installedVersion: app.version, caskVersion: best.cask.version, autoUpdates: best.cask.autoUpdates)
            return make(best.cask, kind: kind)
        }
        if let best = pick(candidates.filter { $0.name >= 80 }) {
            return make(best.cask, kind: .uncertain)
        }
        if let best = pick(candidates.filter { $0.name > 0 }) {
            return make(best.cask, kind: .uncertain)
        }
        return nil
    }

    public static func metadataTokens(
        for installedApps: [InstalledApp],
        managedPaths: Set<String>,
        managedTokens: Set<String> = [],
        catalog: [String: CaskIndexEntry],
        perAppLimit: Int = 6
    ) -> [String] {
        let managed = Set(managedPaths.map(normalizePath))
        var seen = Set<String>()
        var tokens: [String] = []
        for app in installedApps {
            if app.isSystem || app.isAppStore { continue }
            if managed.contains(normalizePath(app.path)) { continue }
            for token in candidateTokens(for: app, catalog: catalog, limit: perAppLimit) {
                if managedTokens.contains(token) { continue }
                if seen.insert(token).inserted { tokens.append(token) }
            }
        }
        return tokens
    }

    public static func buildResult(
        installedApps: [InstalledApp],
        managedPaths: Set<String>,
        managedTokens: Set<String> = [],
        catalog: [String: CaskIndexEntry],
        metadata: [CaskMetadata]
    ) -> AdoptionScanResult {
        let managed = Set(managedPaths.map(normalizePath))
        let metadataByToken = Dictionary(metadata.map { ($0.token, $0) }, uniquingKeysWith: { first, _ in first })
        var managedCount = 0
        var systemCount = 0
        var appStoreApps: [String] = []
        var unmatchedApps: [String] = []
        var candidates: [AdoptableApp] = []

        for app in installedApps {
            if app.isSystem {
                systemCount += 1
                continue
            }
            if managed.contains(normalizePath(app.path)) {
                managedCount += 1
                continue
            }
            if app.isAppStore {
                appStoreApps.append(app.name)
                continue
            }
            let tokens = candidateTokens(for: app, catalog: catalog, limit: 6)
            if let match = resolve(app: app, candidateTokens: tokens, metadata: metadataByToken) {
                if managedTokens.contains(match.token) {
                    managedCount += 1
                    continue
                }
                candidates.append(match)
            } else {
                unmatchedApps.append(app.name)
            }
        }

        candidates.sort { lhs, rhs in
            if lhs.kind.sortOrder != rhs.kind.sortOrder { return lhs.kind.sortOrder < rhs.kind.sortOrder }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        appStoreApps.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        unmatchedApps.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

        return AdoptionScanResult(
            candidates: candidates,
            homebrewManagedCount: managedCount,
            appStoreApps: appStoreApps,
            systemAppCount: systemCount,
            unmatchedApps: unmatchedApps
        )
    }
}

// MARK: - Metadata disk cache

public enum CaskMetadataCache {
    private struct Entry: Codable {
        let savedAt: Date
        let metadata: CaskMetadata
    }

    private struct Snapshot: Codable {
        var entries: [String: Entry]
    }

    public static let defaultLifetime: TimeInterval = 24 * 3600

    public static func defaultURL() -> URL {
        SettingsStore.directory.appendingPathComponent("cache/cask-metadata.json", isDirectory: false)
    }

    public static func load(url: URL = defaultURL(), now: Date = Date(), maxAge: TimeInterval = defaultLifetime) -> [String: CaskMetadata] {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            return [:]
        }
        var result: [String: CaskMetadata] = [:]
        for (token, entry) in snapshot.entries where now.timeIntervalSince(entry.savedAt) < maxAge {
            result[token] = entry.metadata
        }
        return result
    }

    /// Merges newly fetched metadata into the cache, pruning expired entries.
    public static func save(_ metadata: [CaskMetadata], url: URL = defaultURL(), date: Date = Date(), maxAge: TimeInterval = defaultLifetime) {
        var snapshot = Snapshot(entries: [:])
        if let data = try? Data(contentsOf: url),
           let existing = try? JSONDecoder().decode(Snapshot.self, from: data) {
            snapshot = existing
        }
        snapshot.entries = snapshot.entries.filter { date.timeIntervalSince($0.value.savedAt) < maxAge }
        for item in metadata {
            snapshot.entries[item.token] = Entry(savedAt: date, metadata: item)
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: url, options: .atomic)
        } catch {
            // Cache writes are best-effort.
        }
    }
}

// MARK: - Scanner (filesystem + brew)

public enum AppAdoptionScanner {
    public static func defaultDirectories() -> [URL] {
        let fm = FileManager.default
        return [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true),
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
        ]
    }

    /// Cask tokens currently present in `<HOMEBREW_PREFIX>/Caskroom`.
    public static func caskroomTokens(caskroomPath: String) -> Set<String> {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: caskroomPath) else { return [] }
        var tokens = Set<String>()
        for name in items where !name.hasPrefix(".") {
            var isDirectory: ObjCBool = false
            let full = (caskroomPath as NSString).appendingPathComponent(name)
            if fm.fileExists(atPath: full, isDirectory: &isDirectory), isDirectory.boolValue {
                tokens.insert(name)
            }
        }
        return tokens
    }

    public static func scanInstalledApps(directories: [URL]? = nil) -> [InstalledApp] {
        let fm = FileManager.default
        var apps: [InstalledApp] = []
        var seen = Set<String>()
        for directory in directories ?? defaultDirectories() {
            guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for url in items where url.pathExtension.lowercased() == "app" {
                let path = url.standardizedFileURL.path
                guard seen.insert(path.lowercased()).inserted else { continue }
                guard let app = readApp(at: url) else { continue }
                apps.append(app)
            }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func readApp(at url: URL) -> InstalledApp? {
        guard let bundle = Bundle(url: url), let info = bundle.infoDictionary else { return nil }
        let fileName = url.lastPathComponent
        let stem = (fileName as NSString).deletingPathExtension
        let display = (info["CFBundleDisplayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let bundleName = (info["CFBundleName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = !display.isEmpty ? display : (!bundleName.isEmpty ? bundleName : stem)
        let shortVersion = (info["CFBundleShortVersionString"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let buildVersion = (info["CFBundleVersion"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let version = !shortVersion.isEmpty ? shortVersion : buildVersion
        let bundleID = (info["CFBundleIdentifier"] as? String) ?? ""
        let receiptPath = url.appendingPathComponent("Contents/_MASReceipt/receipt").path
        let isAppStore = FileManager.default.fileExists(atPath: receiptPath)
        let isSystem = bundleID.hasPrefix("com.apple.")
        return InstalledApp(
            name: name,
            fileName: fileName,
            path: url.standardizedFileURL.path,
            bundleID: bundleID,
            version: version,
            isAppStore: isAppStore,
            isSystem: isSystem
        )
    }

    public static func scan(
        client: BrewClient,
        payloadURL: URL? = nil,
        directories: [URL]? = nil,
        caskroomPath: String? = nil,
        appDir: String? = nil,
        metadataCacheURL: URL? = nil,
        metadataCacheLifetime: TimeInterval = CaskMetadataCache.defaultLifetime,
        progress: (@Sendable (String) -> Void)? = nil
    ) async throws -> AdoptionScanResult {
        progress?("读取已安装的 Cask…")
        let resolvedCaskroom = caskroomPath ?? BrewEnvironment.caskroomPath(brewPath: client.executablePath)
        let resolvedAppDir = (appDir?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? appDir!
            : "/Applications"
        let installedCasks = try await client.installedCasks(appDir: resolvedAppDir, caskroomPath: resolvedCaskroom)
        let managedPaths = Set(installedCasks.flatMap(\.appPaths))
        let managedTokens = caskroomTokens(caskroomPath: resolvedCaskroom).union(installedCasks.map(\.name))

        progress?("扫描已安装的应用…")
        var scanDirectories = directories ?? defaultDirectories()
        if resolvedAppDir != "/Applications" {
            let custom = URL(fileURLWithPath: resolvedAppDir, isDirectory: true)
            if !scanDirectories.contains(custom) {
                scanDirectories.insert(custom, at: 0)
            }
        }
        let installedApps = scanInstalledApps(directories: scanDirectories)

        progress?("加载 Cask 目录…")
        let catalog: [String: CaskIndexEntry]
        if let loaded = CaskCatalog.load(payloadURL: payloadURL) {
            catalog = loaded
        } else {
            let tokens = try await client.allCaskTokens()
            catalog = CaskCatalog.catalog(fromTokens: tokens)
        }

        let tokens = AppAdoption.metadataTokens(
            for: installedApps,
            managedPaths: managedPaths,
            managedTokens: managedTokens,
            catalog: catalog
        )
        let cacheURL = metadataCacheURL ?? CaskMetadataCache.defaultURL()
        let cached = CaskMetadataCache.load(url: cacheURL, maxAge: metadataCacheLifetime)
        var metadataByToken = cached.filter { tokens.contains($0.key) }
        let missing = tokens.filter { metadataByToken[$0] == nil }
        if !missing.isEmpty {
            progress?("获取 Cask 元数据（0/\(missing.count)）…")
            let fetched = try await client.caskMetadata(tokens: missing) { completed, total in
                progress?("获取 Cask 元数据（\(completed)/\(total)）…")
            }
            if !fetched.isEmpty {
                CaskMetadataCache.save(fetched, url: cacheURL, maxAge: metadataCacheLifetime)
                for item in fetched { metadataByToken[item.token] = item }
            }
        }

        progress?("匹配应用…")
        return AppAdoption.buildResult(
            installedApps: installedApps,
            managedPaths: managedPaths,
            managedTokens: managedTokens,
            catalog: catalog,
            metadata: Array(metadataByToken.values)
        )
    }
}

// MARK: - brew info --json=v2 --cask parsing

extension BrewParsers {
    public static func parseCaskMetadata(from data: Data) throws -> [CaskMetadata] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let casks = root["casks"] as? [[String: Any]] else {
            return []
        }
        return casks.compactMap { raw -> CaskMetadata? in
            guard let token = raw["token"] as? String else { return nil }
            var names: [String] = []
            if let list = raw["name"] as? [String] {
                names = list
            } else if let single = raw["name"] as? String {
                names = [single]
            }
            var installed = ""
            if let single = raw["installed"] as? String {
                installed = single
            } else if let list = raw["installed"] as? [String] {
                installed = list.first ?? ""
            }

            var apps: [CaskAppArtifact] = []
            var seen = Set<String>()
            for artifact in raw["artifacts"] as? [[String: Any]] ?? [] {
                guard let appValue = artifact["app"] else { continue }
                let outerTarget = artifact["target"] as? String
                let items: [Any] = (appValue as? [Any]) ?? [appValue]
                for item in items {
                    var appName = ""
                    var target = outerTarget
                    if let string = item as? String {
                        appName = string
                    } else if let dict = item as? [String: Any] {
                        if let nestedTarget = dict["target"] as? String {
                            appName = nestedTarget
                            if target == nil { target = nestedTarget }
                        }
                    }
                    guard !appName.isEmpty else { continue }
                    let key = appName.lowercased() + "|" + (target ?? "").lowercased()
                    guard seen.insert(key).inserted else { continue }
                    apps.append(CaskAppArtifact(appName: appName, target: target))
                }
            }

            return CaskMetadata(
                token: token,
                names: names,
                version: raw["version"] as? String ?? "",
                desc: raw["desc"] as? String ?? "",
                autoUpdates: raw["auto_updates"] as? Bool ?? false,
                deprecated: raw["deprecated"] as? Bool ?? false,
                deprecationReason: raw["deprecation_reason"] as? String ?? "",
                installedVersion: installed,
                apps: apps
            )
        }
    }
}

// MARK: - BrewClient support

extension BrewClient {
    public func caskMetadata(
        tokens: [String],
        chunkSize: Int = 60,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async throws -> [CaskMetadata] {
        guard !tokens.isEmpty else { return [] }
        var seen = Set<String>()
        let unique = tokens.filter { seen.insert($0).inserted }
        var all: [CaskMetadata] = []
        var index = 0
        while index < unique.count {
            let end = min(index + max(1, chunkSize), unique.count)
            let chunk = Array(unique[index..<end])
            let args = ["info", "--json=v2", "--cask"] + chunk
            let result = try await run(args, timeout: 120)
            let parsed = (try? BrewParsers.parseCaskMetadata(from: Data(result.stdout.utf8))) ?? []
            if parsed.isEmpty {
                if result.succeeded {
                    // brew silently skips unknown tokens; keep going.
                } else if result.combinedOutput.lowercased().contains("no cask") || result.combinedOutput.contains("No available cask") {
                    // nothing usable in this chunk
                } else {
                    throw BrewClientError.commandFailed(command: BrewCommands.format(args), output: result.combinedOutput)
                }
            }
            all.append(contentsOf: parsed)
            index = end
            onProgress?(min(index, unique.count), unique.count)
        }
        return all
    }

    public func allCaskTokens() async throws -> [String] {
        let result = try await run(["search", "--cask", "/^./"], timeout: 180)
        guard result.succeeded else {
            throw BrewClientError.commandFailed(command: "brew search --cask /^./", output: result.combinedOutput)
        }
        return BrewParsers.parseNameList(result.stdout)
    }
}
