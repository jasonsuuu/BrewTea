import Foundation

public enum BrewEnvironment {
    public static let candidatePaths = [
        "/opt/homebrew/bin/brew",
        "/usr/local/bin/brew",
        "/home/linuxbrew/.linuxbrew/bin/brew",
    ]

    /// Resolve a usable `brew` executable. A custom path wins when it exists;
    /// otherwise the login shell and well-known install locations are probed.
    public static func locate(customPath: String = "") -> String? {
        let custom = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty, FileManager.default.isExecutableFile(atPath: custom) {
            return custom
        }
        if let found = cachedAutoDetected { return found }
        let detected = detectAutomatically()
        cachedAutoDetected = detected
        return detected
    }

    private static var cachedAutoDetected: String?
    private static let detectLock = NSLock()

    public static func resetAutoDetectionCache() {
        detectLock.lock()
        cachedAutoDetected = nil
        detectLock.unlock()
    }

    private static func detectAutomatically() -> String? {
        detectLock.lock()
        defer { detectLock.unlock() }
        for candidate in candidatePaths where FileManager.default.isExecutableFile(atPath: candidate) {
            return candidate
        }
        if let viaShell = loginShellBrewPath(), FileManager.default.isExecutableFile(atPath: viaShell) {
            return viaShell
        }
        return nil
    }

    private final class ShellOutputBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: String?

        func set(_ text: String) {
            lock.lock()
            value = text
            lock.unlock()
        }

        func get() -> String? {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    /// Ask the user's login shell where `brew` lives, so custom prefixes
    /// (non-standard HOMEBREW_PREFIX in .zprofile) are still found. Output is
    /// drained concurrently and the whole process group is killed on timeout
    /// so a hanging profile or a chatty subprocess can't block or deadlock us.
    public static func loginShellBrewPath() -> String? {
        let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
        let outputBox = ShellOutputBox()
        let semaphore = DispatchSemaphore(value: 0)
        let task = Task.detached(priority: .utility) {
            let result = try? await BrewShell.run(
                executablePath: shell,
                arguments: ["-lc", "command -v brew"],
                environment: ProcessInfo.processInfo.environment,
                timeout: 6,
                inactivityTimeout: 6
            )
            if let stdout = result?.stdout, !stdout.isEmpty {
                outputBox.set(stdout)
            }
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 7) == .timedOut {
            task.cancel()
            _ = semaphore.wait(timeout: .now() + 4)
        }
        guard let raw = outputBox.get() else { return nil }
        let output = ANSISanitizer.strip(raw)
        for line in output.split(separator: "\n").reversed() {
            let candidate = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if candidate.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    /// `<HOMEBREW_PREFIX>/Caskroom` derived from the brew executable path.
    public static func caskroomPath(brewPath: String) -> String {
        URL(fileURLWithPath: brewPath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Caskroom")
            .path
    }

    /// Environment for every brew child process. Inherits the base environment
    /// and overlays the settings that affect Homebrew behaviour.
    public static func environment(
        brewPath: String,
        settings: AppSettings,
        base: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        var env = base
        let brewDir = URL(fileURLWithPath: brewPath).deletingLastPathComponent().path
        let priority = [brewDir, "/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        let baseParts = (base["PATH"] ?? "").split(separator: ":").map(String.init)
        var seen = Set(baseParts)
        var additions: [String] = []
        for part in priority where !seen.contains(part) {
            seen.insert(part)
            additions.append(part)
        }
        let pathParts = additions + baseParts
        env["PATH"] = pathParts.joined(separator: ":")

        env["LANG"] = "en_US.UTF-8"
        env["LC_ALL"] = "en_US.UTF-8"
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        env["HOMEBREW_NO_ENV_HINTS"] = "1"
        env["HOMEBREW_NO_ANALYTICS"] = "1"
        env["HOMEBREW_COLOR"] = "0"
        env["NO_COLOR"] = "1"

        // Keys managed by BrewTea settings are always reset first so a value
        // inherited from the user's shell (e.g. an old mirror in ~/.zshrc or
        // HOMEBREW_CASK_OPTS) cannot leak through after the setting is cleared.
        let managedProxyKeys = ["http_proxy", "https_proxy", "all_proxy", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"]
        for key in managedProxyKeys {
            env.removeValue(forKey: key)
        }
        env.removeValue(forKey: "HOMEBREW_BOTTLE_DOMAIN")
        env.removeValue(forKey: "HOMEBREW_CASK_OPTS")

        let proxy = settings.proxy.trimmingCharacters(in: .whitespacesAndNewlines)
        if !proxy.isEmpty {
            for key in managedProxyKeys {
                env[key] = proxy
            }
        }

        if let domain = settings.effectiveBottleDomain {
            env["HOMEBREW_BOTTLE_DOMAIN"] = domain
        }

        let caskOpts = settings.caskOptions
        if !caskOpts.isEmpty {
            env["HOMEBREW_CASK_OPTS"] = caskOpts.joined(separator: " ")
        }
        return env
    }
}
