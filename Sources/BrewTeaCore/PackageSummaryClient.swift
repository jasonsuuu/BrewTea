import Foundation

/// Fetches lightweight summaries (description, version, install count) from
/// the formulae.brew.sh JSON API to enrich search results.
public struct PackageSummaryClient: Sendable {
    public init() {}

    public static func summaryURL(name: String, isCask: Bool) -> URL? {
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        return URL(string: "https://formulae.brew.sh/api/\(isCask ? "cask" : "formula")/\(encoded).json")
    }

    /// Parses either the formula or cask JSON shape.
    public static func parseSummary(data: Data, name: String, isCask: Bool) -> PackageSummary? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let resolvedName = (root["token"] as? String) ?? (root["name"] as? String) ?? name
        let desc = root["desc"] as? String ?? ""
        let homepage = root["homepage"] as? String ?? ""
        var version = ""
        if let versions = root["versions"] as? [String: Any], let stable = versions["stable"] as? String {
            version = stable
        } else if let single = root["version"] as? String {
            version = single
        }
        var installs = 0
        if let analytics = root["analytics"] as? [String: Any],
           let install = analytics["install"] as? [String: Any],
           let period = install["30d"] as? [String: Any] {
            for (key, value) in period {
                // Keys look like "wget" or "wget --HEAD"; only count the plain install.
                guard !key.contains(" ") else { continue }
                if let number = value as? Int {
                    installs += number
                } else if let number = value as? Double {
                    installs += Int(number)
                }
            }
        }
        return PackageSummary(
            name: resolvedName,
            desc: desc,
            version: version,
            homepage: homepage,
            installs30d: installs
        )
    }

    public func fetchSummary(name: String, isCask: Bool, proxy: String = "", session: URLSession? = nil) async -> PackageSummary? {
        guard let url = Self.summaryURL(name: name, isCask: isCask) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("BrewTea/2.0 (macOS)", forHTTPHeaderField: "User-Agent")
        let activeSession = session ?? ProxySupport.session(proxy: proxy)
        do {
            let (data, response) = try await activeSession.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
            return Self.parseSummary(data: data, name: name, isCask: isCask)
        } catch {
            return nil
        }
    }

    /// Fetches summaries in small batches, skipping names that fail.
    public func fetchSummaries(
        names: [String],
        isCask: Bool,
        proxy: String = "",
        session: URLSession? = nil,
        concurrency: Int = 6
    ) async -> [String: PackageSummary] {
        guard !names.isEmpty else { return [:] }
        let activeSession = session ?? ProxySupport.session(proxy: proxy)
        var result: [String: PackageSummary] = [:]
        var index = 0
        let batchSize = max(1, concurrency)
        while index < names.count {
            let batch = Array(names[index..<min(index + batchSize, names.count)])
            await withTaskGroup(of: PackageSummary?.self) { group in
                for name in batch {
                    group.addTask {
                        await self.fetchSummary(name: name, isCask: isCask, proxy: proxy, session: activeSession)
                    }
                }
                for await summary in group {
                    if let summary { result[summary.name] = summary }
                }
            }
            index += batchSize
        }
        return result
    }
}
