import Foundation

public enum BrewClientError: LocalizedError, Sendable {
    case commandFailed(command: String, output: String)
    /// The command ran, but its stdout could not be parsed as the expected
    /// payload. Never silently treated as "nothing outdated".
    case parseFailed(command: String, detail: String, stderr: String)

    /// First non-empty line of command output, capped for banner display.
    static func summaryLine(from output: String, limit: Int = 160) -> String? {
        for rawLine in output.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            return line.count > limit ? String(line.prefix(limit)) + "…" : line
        }
        return nil
    }

    public var errorDescription: String? {
        switch self {
        case .commandFailed(let command, let output):
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let summary = Self.summaryLine(from: trimmed) else { return "命令失败：\(command)" }
            let lines = trimmed.split(whereSeparator: { $0 == "\n" || $0 == "\r" })
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let extra = lines.dropFirst().suffix(6)
            let head = "命令失败：\(command)：\(summary)"
            return extra.isEmpty ? head : head + "\n" + extra.joined(separator: "\n")
        case .parseFailed(let command, let detail, let stderr):
            var text = "JSON 解析失败：\(command)：\(detail)"
            if let summary = Self.summaryLine(from: stderr) {
                text += "（stderr：\(summary)）"
            }
            return text
        }
    }
}

/// Typed wrapper around the `brew` CLI.
public struct BrewClient: Sendable {
    public let executablePath: String
    public let environment: [String: String]

    public init(executablePath: String, environment: [String: String]) {
        self.executablePath = executablePath
        self.environment = environment
    }

    // MARK: Raw execution

    public func run(
        _ args: [String],
        timeout: TimeInterval? = 60,
        inactivityTimeout: TimeInterval? = nil,
        streamOutput: (@Sendable (String) -> Void)? = nil
    ) async throws -> BrewCommandResult {
        // Streaming operations (install/upgrade/...) can legitimately run for a
        // long time, so fall back to the 30 minute shell timeout and abort when
        // there has been no output for 10 minutes.
        let effectiveTimeout = timeout ?? BrewShell.defaultTimeout
        let effectiveInactivity = inactivityTimeout ?? (streamOutput != nil ? BrewShell.defaultInactivityTimeout : nil)
        return try await BrewShell.run(
            executablePath: executablePath,
            arguments: args,
            environment: environment,
            timeout: effectiveTimeout,
            inactivityTimeout: effectiveInactivity,
            streamOutput: streamOutput
        )
    }

    public func runChecked(_ args: [String], timeout: TimeInterval? = 60) async throws -> String {
        let result = try await run(args, timeout: timeout)
        guard result.succeeded else {
            throw BrewClientError.commandFailed(
                command: BrewCommands.format(args, brewPath: executablePath),
                output: result.combinedOutput
            )
        }
        return result.stdout
    }

    // MARK: Info

    public func brewVersion() async throws -> String {
        let out = try await runChecked(["--version"], timeout: 20)
        return out.split(separator: "\n").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func prefix() async throws -> String {
        let out = try await runChecked(["--prefix"], timeout: 20)
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func installedFormulae() async throws -> [BrewPackage] {
        let result = try await run(["info", "--json=v2", "--installed", "--formula"], timeout: 180)
        // brew exits non-zero for partially broken installs but still emits JSON.
        if let packages = try? BrewParsers.parseInstalledFormulae(from: Data(result.stdout.utf8)) {
            return packages.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        throw BrewClientError.commandFailed(
            command: "brew info --json=v2 --installed --formula",
            output: result.combinedOutput
        )
    }

    public func installedCasks(appDir: String = "/Applications", caskroomPath: String? = nil) async throws -> [BrewPackage] {
        let result = try await run(["info", "--json=v2", "--installed", "--cask"], timeout: 180)
        if let casks = try? BrewParsers.parseInstalledCasks(from: Data(result.stdout.utf8), appDir: appDir, caskroomPath: caskroomPath) {
            return casks.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        throw BrewClientError.commandFailed(
            command: "brew info --json=v2 --installed --cask",
            output: result.combinedOutput
        )
    }

    public func outdated(mode: String, customArgs: String = "") async throws -> OutdatedReport {
        let args = BrewCommands.outdated(mode: mode, customArgs: customArgs)
        let result = try await run(args, timeout: 180)
        return try Self.parseOutdatedResult(
            stdout: result.stdout,
            stderr: result.stderr,
            exitCode: result.exitCode,
            command: BrewCommands.format(args)
        )
    }

    /// Parses `brew outdated --json=v2` strictly from stdout. A non-zero exit
    /// code always fails (with the stderr summary), and a successful run with
    /// empty or corrupt stdout fails too — it must never be reported as
    /// "everything is up to date".
    public static func parseOutdatedResult(
        stdout: String,
        stderr: String,
        exitCode: Int32,
        command: String
    ) throws -> OutdatedReport {
        if exitCode != 0 {
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? stdout : stderr
            throw BrewClientError.commandFailed(command: command, output: detail)
        }
        let out = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !out.isEmpty else {
            throw BrewClientError.parseFailed(
                command: command,
                detail: "命令成功结束但 stdout 为空，无法确认可更新列表",
                stderr: stderr
            )
        }
        do {
            return try BrewParsers.parseOutdated(output: out)
        } catch {
            throw BrewClientError.parseFailed(
                command: command,
                detail: error.localizedDescription,
                stderr: stderr
            )
        }
    }

    public func leaves() async throws -> [String] {
        let out = try await runChecked(["leaves"], timeout: 60)
        return BrewParsers.parseNameList(out)
    }

    public func services() async throws -> [BrewServiceItem] {
        let result = try await run(["services", "list", "--json"], timeout: 45)
        let trimmed = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if result.succeeded { return [] }
            throw BrewClientError.commandFailed(command: "brew services list --json", output: result.combinedOutput)
        }
        do {
            return try BrewParsers.parseServices(from: Data(result.stdout.utf8))
        } catch {
            if result.succeeded && result.stdout.contains("No services") { return [] }
            throw BrewClientError.commandFailed(command: "brew services list --json", output: result.combinedOutput)
        }
    }

    public func taps() async throws -> [BrewTap] {
        let result = try await run(["tap"], timeout: 45)
        guard result.succeeded else {
            throw BrewClientError.commandFailed(command: "brew tap", output: result.combinedOutput)
        }
        let names = BrewParsers.parseNameList(result.stdout)
        guard !names.isEmpty else { return [] }
        // tap-info gives us remote, counts and trust state in one call.
        if let infoResult = try? await run(["tap-info", "--json"] + names, timeout: 60),
           let json = BrewParsers.extractJSONArray(from: infoResult.stdout),
           let detailed = try? BrewParsers.parseTapInfo(from: Data(json.utf8)),
           !detailed.isEmpty {
            let detailedByName = Dictionary(uniqueKeysWithValues: detailed.map { ($0.name, $0) })
            return names.map { name in
                detailedByName[name] ?? BrewTap(name: name)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        return names.map { BrewTap(name: $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func search(query: String, isCask: Bool) async throws -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let args = ["search", isCask ? "--cask" : "--formula", trimmed]
        let result = try await run(args, timeout: 45)
        if !result.succeeded {
            if Self.isSearchNoResults(result.combinedOutput) {
                return []
            }
            throw BrewClientError.commandFailed(command: BrewCommands.format(args), output: result.combinedOutput)
        }
        return BrewParsers.parseSearchResults(result.stdout)
    }

    public static func isSearchNoResults(_ output: String) -> Bool {
        let lower = output.lowercased()
        return lower.contains("no formulae") || lower.contains("no formula ")
            || lower.contains("no casks") || lower.contains("no cask ")
    }

    public func remoteInfo(name: String, isCask: Bool) async throws -> RemotePackageInfo? {
        let args = ["info", "--json=v2", isCask ? "--cask" : "--formula", name]
        let result = try await run(args, timeout: 60)
        let data = Data(result.stdout.utf8)
        if isCask {
            if let info = try? BrewParsers.parseRemoteCaskInfo(from: data) { return info }
        } else {
            if let info = try? BrewParsers.parseRemoteFormulaInfo(from: data) { return info }
        }
        if result.succeeded { return nil }
        throw BrewClientError.commandFailed(command: BrewCommands.format(args), output: result.combinedOutput)
    }

    public func serviceInfo(name: String) async throws -> String {
        let result = try await run(["services", "info", name], timeout: 30)
        return result.combinedOutput
    }
}
