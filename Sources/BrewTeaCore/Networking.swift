import Foundation

/// Builds URLSession configurations that honor the user's HTTP/SOCKS proxy.
public enum ProxySupport {
    /// Parses `http://host:port`, `socks5://host:port` or bare `host:port`.
    public static func proxyComponents(_ raw: String) -> (scheme: String, host: String, port: Int)? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard let components = URLComponents(string: text),
              let host = components.host, !host.isEmpty else {
            return nil
        }
        let scheme = (components.scheme ?? "http").lowercased()
        let port = components.port ?? (scheme.hasPrefix("socks") ? 1080 : (scheme == "https" ? 443 : 80))
        return (scheme, host, port)
    }

    public static func connectionProxyDictionary(proxy: String) -> [AnyHashable: Any]? {
        guard let parts = proxyComponents(proxy) else { return nil }
        if parts.scheme.hasPrefix("socks") {
            return [
                "SOCKSEnable": 1,
                "SOCKSProxy": parts.host,
                "SOCKSPort": parts.port,
            ]
        }
        return [
            "HTTPEnable": 1,
            "HTTPProxy": parts.host,
            "HTTPPort": parts.port,
            "HTTPSEnable": 1,
            "HTTPSProxy": parts.host,
            "HTTPSPort": parts.port,
        ]
    }

    public static func applyProxy(_ proxy: String, to configuration: URLSessionConfiguration) {
        if let dict = connectionProxyDictionary(proxy: proxy) {
            configuration.connectionProxyDictionary = dict
        }
    }

    public static func session(proxy: String) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 120
        applyProxy(proxy, to: configuration)
        return URLSession(configuration: configuration)
    }
}
