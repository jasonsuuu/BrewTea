import Foundation

/// Fetches Homebrew's public install analytics (formulae.brew.sh) for trending lists.
public struct TrendingClient: Sendable {
    public enum Period: String, CaseIterable, Sendable {
        case days30 = "30d"
        case days90 = "90d"
        case year = "365d"

        public var label: String {
            switch self {
            case .days30: return "30 天"
            case .days90: return "90 天"
            case .year: return "365 天"
            }
        }
    }

    public enum Metric: String, CaseIterable, Sendable {
        case all = "install"
        case onRequest = "install-on-request"

        public var label: String {
            switch self {
            case .all: return "全部安装（含依赖）"
            case .onRequest: return "仅直接安装"
            }
        }

        public var shortLabel: String {
            switch self {
            case .all: return "全部安装"
            case .onRequest: return "仅直接安装"
            }
        }

        public var detailLabel: String {
            switch self {
            case .all: return "全部安装（含依赖）"
            case .onRequest: return "直接安装（不含依赖）"
            }
        }
    }

    public init() {}

    private static let cacheLock = NSLock()
    private static var cache: [String: (date: Date, items: [TrendingPackage])] = [:]
    public static let cacheLifetime: TimeInterval = 600

    private static func cached(_ key: String) -> [TrendingPackage]? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard let entry = cache[key], Date().timeIntervalSince(entry.date) < cacheLifetime else { return nil }
        return entry.items
    }

    private static func store(_ key: String, _ items: [TrendingPackage]) {
        cacheLock.lock()
        cache[key] = (Date(), items)
        cacheLock.unlock()
    }

    public static func analyticsURL(isCask: Bool, period: Period, metric: Metric) -> URL? {
        let metricPath = isCask ? "cask-install" : metric.rawValue
        return URL(string: "https://formulae.brew.sh/api/analytics/\(metricPath)/\(period.rawValue).json")
    }

    // MARK: Disk cache

    public static func cacheKey(isCask: Bool, period: Period, metric: Metric, limit: Int) -> String {
        "\(isCask ? "cask" : "formula")_\(metric.rawValue)_\(period.rawValue)_\(limit)"
    }

    public static var defaultCacheDirectory: URL {
        SettingsStore.directory.appendingPathComponent("cache/trending", isDirectory: true)
    }

    public static func diskCacheURL(forKey key: String, directory: URL = defaultCacheDirectory) -> URL {
        let safe = key.map { ch -> Character in
            ch.isLetter || ch.isNumber || ch == "-" || ch == "_" ? ch : "_"
        }
        return directory.appendingPathComponent(String(safe) + ".json")
    }

    private struct DiskEntry: Codable {
        let savedAt: Date
        let items: [TrendingPackage]
    }

    public static func saveDiskCache(_ items: [TrendingPackage], key: String, directory: URL = defaultCacheDirectory, date: Date = Date()) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let entry = DiskEntry(savedAt: date, items: items)
            let data = try JSONEncoder().encode(entry)
            try data.write(to: diskCacheURL(forKey: key, directory: directory), options: .atomic)
        } catch {
            // Cache writes are best-effort.
        }
    }

    public static func loadDiskCache(
        key: String,
        directory: URL = defaultCacheDirectory,
        now: Date = Date(),
        maxAge: TimeInterval = cacheLifetime
    ) -> [TrendingPackage]? {
        guard let data = try? Data(contentsOf: diskCacheURL(forKey: key, directory: directory)),
              let entry = try? JSONDecoder().decode(DiskEntry.self, from: data) else {
            return nil
        }
        guard now.timeIntervalSince(entry.savedAt) < maxAge else { return nil }
        return entry.items
    }

    /// Fetches trending packages. Results are cached in memory and on disk for
    /// `cacheLifetime`; pass `force: true` for a manual refresh.
    public func fetchTrending(
        isCask: Bool,
        period: Period = .days30,
        metric: Metric = .all,
        limit: Int = 30,
        proxy: String = "",
        force: Bool = false,
        session: URLSession? = nil
    ) async throws -> [TrendingPackage] {
        let cacheKey = Self.cacheKey(isCask: isCask, period: period, metric: metric, limit: limit)
        if !force {
            if let hit = Self.cached(cacheKey) { return hit }
            if let disk = Self.loadDiskCache(key: cacheKey) {
                Self.store(cacheKey, disk)
                return disk
            }
        }
        guard let url = Self.analyticsURL(isCask: isCask, period: period, metric: metric) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        request.setValue("BrewTea/2.0 (macOS)", forHTTPHeaderField: "User-Agent")
        let activeSession = session ?? ProxySupport.session(proxy: proxy)
        let (data, response) = try await activeSession.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        let items = try Self.parseAnalytics(data: data, isCask: isCask, limit: limit)
        Self.store(cacheKey, items)
        Self.saveDiskCache(items, key: cacheKey)
        return items
    }

    struct AnalyticsResponse: Decodable {
        struct Item: Decodable {
            let number: Int?
            let formula: String?
            let cask: String?
            let count: String?
            let percent: String?
        }

        let start_date: String?
        let end_date: String?
        let items: [Item]?
    }

    public static func parseAnalytics(data: Data, isCask: Bool, limit: Int) throws -> [TrendingPackage] {
        let response = try JSONDecoder().decode(AnalyticsResponse.self, from: data)
        let items = response.items ?? []
        var packages: [TrendingPackage] = []
        for (index, item) in items.enumerated() {
            let name = (isCask ? item.cask : item.formula) ?? item.formula ?? item.cask ?? ""
            guard !name.isEmpty else { continue }
            let count = parseCount(item.count)
            let percent = Double((item.percent ?? "").replacingOccurrences(of: ",", with: "")) ?? 0
            let rank = item.number ?? (index + 1)
            packages.append(TrendingPackage(rank: rank, name: name, count: count, percent: percent, isCask: isCask))
        }
        packages.sort { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.name < rhs.name
        }
        return Array(packages.prefix(limit)).enumerated().map { index, pkg in
            TrendingPackage(rank: index + 1, name: pkg.name, count: pkg.count, percent: pkg.percent, isCask: pkg.isCask)
        }
    }

    private static func parseCount(_ raw: String?) -> Int {
        guard let raw else { return 0 }
        let digits = raw.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        return Int(digits) ?? 0
    }
}
