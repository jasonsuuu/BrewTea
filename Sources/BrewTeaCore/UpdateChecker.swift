import Foundation

public struct AppRelease: Equatable, Sendable {
    public let version: String
    public let tagName: String
    public let name: String
    public let htmlURL: String
    public let notes: String
    public let publishedAt: Date?

    public init(version: String, tagName: String, name: String, htmlURL: String, notes: String, publishedAt: Date?) {
        self.version = version
        self.tagName = tagName
        self.name = name
        self.htmlURL = htmlURL
        self.notes = notes
        self.publishedAt = publishedAt
    }

    public func isNewer(than current: String) -> Bool {
        UpdateChecker.isVersion(version, newerThan: current)
    }
}

public enum UpdateChecker {
    /// Releases are published in the upstream WailBrew repository (also linked
    /// from Settings › About). The previous `brewtea/BrewTea` default returned
    /// HTTP 404, so every update check failed out of the box.
    public static let defaultRepository = "wickenico/WailBrew"

    public enum UpdateError: Error, LocalizedError {
        case invalidURL
        case invalidResponse
        case httpStatus(Int)
        case invalidPayload

        public var errorDescription: String? {
            switch self {
            case .invalidURL: return "无效的更新地址"
            case .invalidResponse: return "服务器响应无效"
            case .httpStatus(let code):
                switch code {
                case 404: return "服务器返回 HTTP 404（找不到发布仓库或 Release）"
                case 403, 429: return "服务器返回 HTTP \(code)（GitHub API 请求被限流，请稍后再试）"
                case 500...599: return "服务器返回 HTTP \(code)（GitHub 服务暂时不可用）"
                default: return "服务器返回 HTTP \(code)"
                }
            case .invalidPayload: return "无法解析版本信息"
            }
        }
    }

    public static func releaseURL(repository: String = defaultRepository) -> URL? {
        let trimmed = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        return URL(string: "https://api.github.com/repos/\(trimmed)/releases/latest")
    }

    /// Compares dotted version strings numerically (`2.10.0` > `2.9.1`).
    public static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let lhs = numericComponents(candidate)
        let rhs = numericComponents(current)
        let count = max(lhs.count, rhs.count)
        for i in 0..<count {
            let a = i < lhs.count ? lhs[i] : 0
            let b = i < rhs.count ? rhs[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    static func numericComponents(_ raw: String) -> [Int] {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while let first = text.first, first == "v" || first == "V" {
            text.removeFirst()
        }
        // Drop pre-release/build metadata: "2.0.0-beta.1" -> "2.0.0"
        if let cut = text.firstIndex(where: { $0 == "-" || $0 == "+" }) {
            text = String(text[..<cut])
        }
        return text.split(separator: ".").map { part in
            let digits = part.prefix { $0.isNumber }
            return Int(digits) ?? 0
        }
    }

    public static func parseRelease(data: Data) throws -> AppRelease {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UpdateError.invalidPayload
        }
        let tag = (json["tag_name"] as? String) ?? (json["name"] as? String) ?? ""
        guard !tag.isEmpty else { throw UpdateError.invalidPayload }
        let normalized = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        var published: Date?
        if let raw = json["published_at"] as? String {
            published = ISO8601DateFormatter().date(from: raw)
        }
        return AppRelease(
            version: normalized,
            tagName: tag,
            name: (json["name"] as? String) ?? "",
            htmlURL: (json["html_url"] as? String) ?? "",
            notes: (json["body"] as? String) ?? "",
            publishedAt: published
        )
    }

    public static func fetchLatest(
        repository: String = defaultRepository,
        proxy: String = "",
        session: URLSession? = nil
    ) async throws -> AppRelease {
        guard let url = releaseURL(repository: repository) else { throw UpdateError.invalidURL }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("BrewTea", forHTTPHeaderField: "User-Agent")
        let client = session ?? ProxySupport.session(proxy: proxy)
        let (data, response) = try await client.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw UpdateError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw UpdateError.httpStatus(http.statusCode) }
        return try parseRelease(data: data)
    }
}
