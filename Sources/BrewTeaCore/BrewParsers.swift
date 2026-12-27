import Foundation

public enum BrewParseError: LocalizedError, Sendable {
    case invalidJSON(String)
    case missingField(String)

    public var errorDescription: String? {
        switch self {
        case .invalidJSON(let detail): return "无法解析 Homebrew 输出：\(detail)"
        case .missingField(let field): return "Homebrew 输出缺少字段：\(field)"
        }
    }
}

// MARK: - brew info --json=v2

private struct InfoResponse<T: Decodable>: Decodable {
    let formulae: [T]?
    let casks: [T]?
}

private struct FormulaInfo: Decodable {
    let name: String
    let full_name: String?
    let desc: String?
    let homepage: String?
    let versions: Versions?
    let installed: [Installed]?
    let pinned: Bool?
    let outdated: Bool?
    let dependencies: [String]?
    let deprecated: Bool?
    let deprecation_reason: String?
    let caveats: String?

    struct Versions: Decodable {
        let stable: String?
    }

    struct Installed: Decodable {
        let version: String?
        let installed_on_request: Bool?
        let time: Int?
    }
}

private enum JSONValue: Decodable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }
}

private struct CaskDependencies: Decodable {
    let formulae: [String]
    let casks: [String]

    enum CodingKeys: String, CodingKey {
        case formula, cask
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        formulae = Self.strings(from: try? c.decode(JSONValue.self, forKey: .formula))
        casks = Self.strings(from: try? c.decode(JSONValue.self, forKey: .cask))
    }

    init(formulae: [String], casks: [String]) {
        self.formulae = formulae
        self.casks = casks
    }

    private static func strings(from value: JSONValue?) -> [String] {
        guard let value else { return [] }
        switch value {
        case .string(let text): return [text]
        case .array(let items): return items.compactMap { item in
            if case .string(let text) = item { return text }
            return nil
        }
        case .object(let dict):
            // Some casks use a map of cask -> versions; keep the keys.
            return dict.keys.sorted()
        default:
            return []
        }
    }
}

private struct CaskArtifact: Decodable {
    let app: [String]?
    let target: String?
    let zap: [String]?

    enum CodingKeys: String, CodingKey {
        case app, target, zap
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        target = try? container.decodeIfPresent(String.self, forKey: .target)
        if let zapValue = try? container.decodeIfPresent(JSONValue.self, forKey: .zap) {
            zap = Self.collectStrings(from: zapValue)
        } else {
            zap = nil
        }
        guard let raw = try? container.decodeIfPresent(JSONValue.self, forKey: .app) else {
            app = nil
            return
        }
        app = Self.appNames(from: raw)
    }

    private static func collectStrings(from value: JSONValue) -> [String] {
        switch value {
        case .string(let text):
            return text.isEmpty ? [] : [text]
        case .array(let items):
            return items.flatMap { collectStrings(from: $0) }
        case .object(let dict):
            return dict.keys.sorted().flatMap { collectStrings(from: dict[$0]!) }
        default:
            return []
        }
    }

    private static func appNames(from value: JSONValue) -> [String]? {
        switch value {
        case .string(let name):
            return [name]
        case .object(let dict):
            if case .string(let target)? = dict["target"] { return [target] }
            return nil
        case .array(let items):
            var names: [String] = []
            for item in items {
                switch item {
                case .string(let name):
                    names.append(name)
                case .object(let dict):
                    if case .string(let target)? = dict["target"] { names.append(target) }
                default:
                    break
                }
            }
            return names.isEmpty ? nil : names
        default:
            return nil
        }
    }
}

private struct CaskInfo: Decodable {
    let token: String
    let full_token: String?
    let names: [String]
    let desc: String?
    let homepage: String?
    let version: String?
    let installed: String?
    let pinned: Bool?
    let outdated: Bool?
    let autoUpdates: Bool?
    let deprecated: Bool?
    let deprecationReason: String?
    let caveats: String?
    let artifacts: [CaskArtifact]?
    let installedTime: Double?
    let dependsOn: CaskDependencies

    enum CodingKeys: String, CodingKey {
        case token, full_token, name, desc, homepage, version, installed
        case pinned, outdated, auto_updates, deprecated, deprecation_reason, caveats, artifacts
        case installed_time, depends_on
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        token = try c.decode(String.self, forKey: .token)
        full_token = try c.decodeIfPresent(String.self, forKey: .full_token)
        if let array = try? c.decodeIfPresent([String].self, forKey: .name) {
            names = array
        } else if let single = try? c.decodeIfPresent(String.self, forKey: .name) {
            names = [single]
        } else {
            names = []
        }
        desc = try c.decodeIfPresent(String.self, forKey: .desc)
        homepage = try c.decodeIfPresent(String.self, forKey: .homepage)
        version = try c.decodeIfPresent(String.self, forKey: .version)
        if let single = try? c.decodeIfPresent(String.self, forKey: .installed) {
            installed = single
        } else if let array = try? c.decodeIfPresent([String].self, forKey: .installed) {
            installed = array.first
        } else {
            installed = nil
        }
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned)
        outdated = try c.decodeIfPresent(Bool.self, forKey: .outdated)
        autoUpdates = try c.decodeIfPresent(Bool.self, forKey: .auto_updates)
        deprecated = try c.decodeIfPresent(Bool.self, forKey: .deprecated)
        deprecationReason = try c.decodeIfPresent(String.self, forKey: .deprecation_reason)
        caveats = try c.decodeIfPresent(String.self, forKey: .caveats)
        if let decoded = try? c.decodeIfPresent([CaskArtifact].self, forKey: .artifacts) {
            artifacts = decoded
        } else {
            artifacts = nil
        }
        if let time = try? c.decodeIfPresent(Double.self, forKey: .installed_time) {
            installedTime = time
        } else if let timeString = try? c.decodeIfPresent(String.self, forKey: .installed_time) {
            installedTime = Double(timeString)
        } else {
            installedTime = nil
        }
        if let deps = try? c.decodeIfPresent(CaskDependencies.self, forKey: .depends_on) {
            dependsOn = deps
        } else {
            dependsOn = CaskDependencies(formulae: [], casks: [])
        }
    }
}

private struct OutdatedRaw: Decodable {
    struct Entry: Decodable {
        let name: String
        let installed_versions: [String]?
        let current_version: String?
        let pinned: Bool?
    }

    let formulae: [Entry]?
    let casks: [Entry]?
}

public enum BrewParsers {

    // MARK: JSON extraction

    /// Homebrew sometimes prints warnings around the JSON payload; carve it out.
    public static func extractJSONObject(from text: String) -> String? {
        extractJSON(from: text, open: "{", close: "}")
    }

    public static func extractJSONArray(from text: String) -> String? {
        extractJSON(from: text, open: "[", close: "]")
    }

    private static func extractJSON(from text: String, open: Character, close: Character) -> String? {
        // Brace/bracket matching that understands JSON strings and escapes,
        // preferring the first balanced range that actually parses as JSON.
        // This keeps stray `{` / `}` in warning lines from truncating or
        // swallowing the real payload.
        var searchStart = text.startIndex
        var firstBalanced: String?
        while searchStart < text.endIndex,
              let start = text[searchStart...].firstIndex(of: open) {
            if let end = matchingClose(in: text, from: start, open: open, close: close) {
                let candidate = String(text[start...end])
                if (try? JSONSerialization.jsonObject(with: Data(candidate.utf8), options: [.fragmentsAllowed])) != nil {
                    return candidate
                }
                if firstBalanced == nil { firstBalanced = candidate }
            }
            searchStart = text.index(after: start)
        }
        return firstBalanced
    }

    private static func matchingClose(
        in text: String,
        from start: String.Index,
        open: Character,
        close: Character
    ) -> String.Index? {
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < text.endIndex {
            let ch = text[index]
            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
            } else if ch == "\"" {
                inString = true
            } else if ch == open {
                depth += 1
            } else if ch == close {
                depth -= 1
                if depth == 0 { return index }
            }
            index = text.index(after: index)
        }
        return nil
    }

    // MARK: Installed formulae

    public static func parseInstalledFormulae(from data: Data) throws -> [BrewPackage] {
        let response: InfoResponse<FormulaInfo>
        do {
            response = try JSONDecoder().decode(InfoResponse<FormulaInfo>.self, from: data)
        } catch {
            throw BrewParseError.invalidJSON("brew info（formulae）: \(error.localizedDescription)")
        }
        return (response.formulae ?? []).map { formula in
            let installed = formula.installed?.first
            let installedVersion = installed?.version ?? formula.versions?.stable ?? ""
            let installedVersions = (formula.installed ?? []).compactMap(\.version).filter { !$0.isEmpty }
            return BrewPackage(
                name: formula.name,
                fullName: formula.full_name ?? formula.name,
                isCask: false,
                installedVersion: installedVersion,
                latestVersion: formula.versions?.stable ?? installedVersion,
                outdated: formula.outdated ?? false,
                pinned: formula.pinned ?? false,
                desc: formula.desc ?? "",
                homepage: formula.homepage ?? "",
                dependencies: formula.dependencies ?? [],
                installedOnRequest: installed?.installed_on_request ?? false,
                autoUpdates: false,
                deprecated: formula.deprecated ?? false,
                deprecationReason: formula.deprecation_reason ?? "",
                caveats: formula.caveats ?? "",
                appPaths: [],
                installedAt: installed?.time.map { Date(timeIntervalSince1970: TimeInterval($0)) },
                installedVersions: installedVersions
            )
        }
    }

    // MARK: Installed casks

    /// Parse `brew info --json=v2 --installed --cask`. `appDir` is used when
    /// the cask artifacts don't carry an explicit target; `caskroomPath` lets
    /// us recover installed dates from Caskroom directory mtimes when the JSON
    /// has no `installed_time`.
    public static func parseInstalledCasks(
        from data: Data,
        appDir: String = "/Applications",
        caskroomPath: String? = nil
    ) throws -> [BrewPackage] {
        let response: InfoResponse<CaskInfo>
        do {
            response = try JSONDecoder().decode(InfoResponse<CaskInfo>.self, from: data)
        } catch {
            throw BrewParseError.invalidJSON("brew info（casks）: \(error.localizedDescription)")
        }
        let normalizedAppDir = appDir.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "/Applications"
            : (appDir.hasSuffix("/") ? String(appDir.dropLast()) : appDir)
        return (response.casks ?? []).compactMap { cask in
            let installedVersion = cask.installed ?? ""
            guard !installedVersion.isEmpty else { return nil }
            var appPaths: [String] = []
            var zapPaths: [String] = []
            for artifact in cask.artifacts ?? [] {
                if let zap = artifact.zap { zapPaths.append(contentsOf: zap) }
                guard let apps = artifact.app, !apps.isEmpty else { continue }
                if let target = artifact.target, !target.isEmpty {
                    appPaths.append(target)
                } else {
                    for name in apps {
                        appPaths.append(name.hasPrefix("/") ? name : normalizedAppDir + "/" + name)
                    }
                }
            }
            let installedAt = cask.installedTime.map { Date(timeIntervalSince1970: $0) }
                ?? caskroomPath.flatMap { caskModifiedDate(token: cask.token, version: installedVersion, caskroomPath: $0) }
            return BrewPackage(
                name: cask.token,
                fullName: cask.full_token ?? cask.token,
                isCask: true,
                installedVersion: installedVersion,
                latestVersion: cask.version ?? installedVersion,
                outdated: cask.outdated ?? false,
                pinned: cask.pinned ?? false,
                desc: cask.desc ?? "",
                homepage: cask.homepage ?? "",
                dependencies: cask.dependsOn.formulae,
                installedOnRequest: true,
                autoUpdates: cask.autoUpdates ?? false,
                deprecated: cask.deprecated ?? false,
                deprecationReason: cask.deprecationReason ?? "",
                caveats: cask.caveats ?? "",
                appPaths: appPaths,
                installedAt: installedAt,
                caskDependencies: cask.dependsOn.casks,
                zapPaths: zapPaths
            )
        }
    }

    /// Modification date of `<caskroom>/<token>/<version>`, falling back to
    /// the token directory and then to `<caskroom>/<token>` for legacy layouts.
    public static func caskModifiedDate(token: String, version: String, caskroomPath: String) -> Date? {
        let fm = FileManager.default
        let base = URL(fileURLWithPath: caskroomPath).appendingPathComponent(token, isDirectory: true)
        var candidates: [URL] = []
        if !version.isEmpty {
            candidates.append(base.appendingPathComponent(version, isDirectory: true))
        }
        candidates.append(base)
        for url in candidates {
            if let attrs = try? fm.attributesOfItem(atPath: url.path),
               let date = attrs[.modificationDate] as? Date {
                return date
            }
        }
        return nil
    }

    // MARK: Outdated

    public static func parseOutdated(output: String) throws -> OutdatedReport {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "[]" || trimmed == "{}" {
            return .empty
        }
        guard let json = extractJSONObject(from: trimmed) else {
            throw BrewParseError.invalidJSON("brew outdated 输出中没有 JSON")
        }
        let raw: OutdatedRaw
        do {
            raw = try JSONDecoder().decode(OutdatedRaw.self, from: Data(json.utf8))
        } catch {
            throw BrewParseError.invalidJSON("brew outdated: \(error.localizedDescription)")
        }
        func build(_ entries: [OutdatedRaw.Entry]?, isCask: Bool) -> [OutdatedItem] {
            (entries ?? []).compactMap { entry in
                guard !(entry.pinned ?? false) else { return nil }
                return OutdatedItem(
                    name: entry.name,
                    installedVersion: entry.installed_versions?.first ?? "",
                    currentVersion: entry.current_version ?? "",
                    pinned: entry.pinned ?? false,
                    isCask: isCask
                )
            }
        }
        return OutdatedReport(
            formulae: build(raw.formulae, isCask: false),
            casks: build(raw.casks, isCask: true)
        )
    }

    // MARK: Name lists

    private static func isDiagnosticLine(_ line: String) -> Bool {
        let lower = line.lowercased()
        return lower.hasPrefix("warning:") || lower.hasPrefix("error:") || lower.hasPrefix("==>")
    }

    /// One bare name per line (`brew tap`, `brew leaves`, `brew search`).
    public static func parseNameList(_ text: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for rawLine in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            guard !line.contains(" "), !line.contains("\t") else { continue }
            guard !isDiagnosticLine(line) else { continue }
            if seen.insert(line).inserted { result.append(line) }
        }
        return result
    }

    public static func parseSearchResults(_ text: String) -> [String] {
        parseNameList(text)
    }

    // MARK: Services

    public static func parseServices(from data: Data) throws -> [BrewServiceItem] {
        let text = String(decoding: data, as: UTF8.self)
        guard let json = extractJSONArray(from: text) else {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [] }
            throw BrewParseError.invalidJSON("brew services 输出中没有 JSON")
        }
        struct Raw: Decodable {
            let name: String?
            let status: String?
            let user: String?
            let file: String?
            let exit_code: Int?
        }
        let raw: [Raw]
        do {
            raw = try JSONDecoder().decode([Raw].self, from: Data(json.utf8))
        } catch {
            throw BrewParseError.invalidJSON("brew services: \(error.localizedDescription)")
        }
        return raw.compactMap { entry in
            guard let name = entry.name, !name.isEmpty else { return nil }
            return BrewServiceItem(
                name: name,
                status: entry.status ?? "unknown",
                user: entry.user ?? "",
                file: entry.file ?? "",
                exitCode: entry.exit_code
            )
        }
    }

    // MARK: Taps

    public static func parseTapInfo(from data: Data) throws -> [BrewTap] {
        struct Raw: Decodable {
            let name: String
            let remote: String?
            let official: Bool?
            let trusted: Bool?
            let formula_names: [String]?
            let cask_tokens: [String]?
        }
        let raw: [Raw]
        do {
            raw = try JSONDecoder().decode([Raw].self, from: data)
        } catch {
            throw BrewParseError.invalidJSON("brew tap-info: \(error.localizedDescription)")
        }
        return raw.map { entry in
            BrewTap(
                name: entry.name,
                remote: entry.remote ?? "",
                formulaCount: entry.formula_names?.count ?? 0,
                caskCount: entry.cask_tokens?.count ?? 0,
                trusted: entry.trusted,
                official: entry.official ?? false
            )
        }
    }

    // MARK: Remote info

    public static func parseRemoteFormulaInfo(from data: Data) throws -> RemotePackageInfo? {
        let response: InfoResponse<FormulaInfo>
        do {
            response = try JSONDecoder().decode(InfoResponse<FormulaInfo>.self, from: data)
        } catch {
            throw BrewParseError.invalidJSON("brew info: \(error.localizedDescription)")
        }
        guard let formula = response.formulae?.first else { return nil }
        return RemotePackageInfo(
            name: formula.name,
            desc: formula.desc ?? "",
            homepage: formula.homepage ?? "",
            version: formula.versions?.stable ?? "",
            caveats: formula.caveats ?? "",
            dependencies: formula.dependencies ?? [],
            deprecated: formula.deprecated ?? false,
            deprecationReason: formula.deprecation_reason ?? "",
            isCask: false,
            autoUpdates: false,
            isInstalled: !(formula.installed ?? []).isEmpty
        )
    }

    public static func parseRemoteCaskInfo(from data: Data) throws -> RemotePackageInfo? {
        let response: InfoResponse<CaskInfo>
        do {
            response = try JSONDecoder().decode(InfoResponse<CaskInfo>.self, from: data)
        } catch {
            throw BrewParseError.invalidJSON("brew info: \(error.localizedDescription)")
        }
        guard let cask = response.casks?.first else { return nil }
        return RemotePackageInfo(
            name: cask.token,
            desc: cask.desc ?? "",
            homepage: cask.homepage ?? "",
            version: cask.version ?? "",
            caveats: cask.caveats ?? "",
            dependencies: cask.dependsOn.formulae,
            caskDependencies: cask.dependsOn.casks,
            deprecated: cask.deprecated ?? false,
            deprecationReason: cask.deprecationReason ?? "",
            isCask: true,
            autoUpdates: cask.autoUpdates ?? false,
            isInstalled: cask.installed != nil
        )
    }

    // MARK: Brewfile

    private static let entryRegex = try! NSRegularExpression(pattern: #"^([a-z_]+)\s*\(?\s*["']([^"']+)["']"#)
    private static let masIDRegex = try! NSRegularExpression(pattern: #"\bid:\s*(\d+)"#)

    public static func parseBrewfile(_ content: String) -> (entries: [BrewfileEntry], otherLines: [String]) {
        var entries: [BrewfileEntry] = []
        var otherLines: [String] = []
        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = entryRegex.firstMatch(in: line, range: range),
                  let kindRange = Range(match.range(at: 1), in: line),
                  let nameRange = Range(match.range(at: 2), in: line) else {
                otherLines.append(line)
                continue
            }
            let kind = String(line[kindRange])
            let name = String(line[nameRange]).trimmingCharacters(in: .whitespaces)
            var masID: String?
            if let idMatch = masIDRegex.firstMatch(in: line, range: range),
               let idRange = Range(idMatch.range(at: 1), in: line) {
                masID = String(line[idRange])
            }
            switch kind {
            case "tap", "brew", "cask", "mas":
                entries.append(BrewfileEntry(kind: kind, name: name, masID: masID))
            default:
                otherLines.append(line)
            }
        }
        return (entries, otherLines)
    }

    public static func shortName(_ name: String) -> String {
        guard let idx = name.lastIndex(of: "/") else { return name }
        return String(name[name.index(after: idx)...])
    }

    public static func buildBrewfilePreview(
        path: String,
        content: String,
        installedFormulae: Set<String>,
        installedCasks: Set<String>,
        installedTaps: Set<String>
    ) -> BrewfilePreview {
        let parsed = parseBrewfile(content)
        let entries = parsed.entries.map { entry -> BrewfileEntry in
            var updated = entry
            switch entry.kind {
            case "tap":
                updated.status = installedTaps.contains(entry.name.lowercased()) ? .installed : .missing
            case "brew":
                let name = shortName(entry.name).lowercased()
                updated.status = installedFormulae.contains(name) ? .installed : .missing
            case "cask":
                updated.status = installedCasks.contains(entry.name.lowercased()) ? .installed : .missing
            default:
                updated.status = .unknown
            }
            return updated
        }
        return BrewfilePreview(path: path, entries: entries, otherLines: parsed.otherLines)
    }

    // MARK: Interactive prompt detection

    private static let promptPatterns: [(pattern: String, label: String)] = [
        (#"(?im)^\s*password:\s*$"#, "Password:"),
        (#"(?im)^\s*\[sudo\] password for\b"#, "sudo password"),
        (#"(?im)sudo:\s+a password is required"#, "sudo password"),
        (#"(?im)enter your password"#, "enter your password"),
        (#"(?im)enter passphrase"#, "enter passphrase"),
        (#"(?im)press (return|enter|any key) to continue"#, "press return to continue"),
        (#"(?im)do you want to continue"#, "do you want to continue"),
        (#"(?im)are you sure you want to continue"#, "are you sure you want to continue"),
        (#"(?im)\[y/n\]"#, "[y/n]"),
        (#"(?im)\(y/n\)"#, "(y/n)"),
        (#"(?im)overwrite\b.*\?\s*\["#, "overwrite?"),
        (#"(?im)type your password"#, "type your password"),
    ]

    /// Returns a description of the interactive prompt found in command
    /// output, or `nil` when the output looks non-interactive.
    public static func detectInteractivePrompt(in text: String) -> String? {
        guard !text.isEmpty else { return nil }
        for entry in promptPatterns {
            if text.range(of: entry.pattern, options: .regularExpression) != nil {
                return entry.label
            }
        }
        return nil
    }

    // MARK: Service logs

    /// Read `StandardOutPath` / `StandardErrorPath` from a launchd plist.
    public static func parseServiceLogPaths(plistPath: String) -> [String] {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: plistPath)),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else {
            return []
        }
        var paths: [String] = []
        for key in ["StandardOutPath", "StandardErrorPath"] {
            if let path = dict[key] as? String, !path.isEmpty, !paths.contains(path) {
                paths.append(path)
            }
        }
        return paths
    }

    /// Whether the launchd plist registers the service to start at login
    /// (`RunAtLoad`). Returns `nil` if the plist can't be read.
    public static func plistRunAtLoad(plistPath: String) -> Bool? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: plistPath)),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else {
            return nil
        }
        return dict["RunAtLoad"] as? Bool ?? false
    }

    // MARK: Snapshot restore preview

    public struct SnapshotRestoreDiff: Sendable {
        /// Entries in the snapshot that are not installed right now (would be installed).
        public let added: [BrewfileEntry]
        /// Installed formulae/casks/taps that the snapshot doesn't contain.
        public let removed: [BrewfileEntry]
    }

    public static func snapshotRestoreDiff(
        snapshotContent: String,
        installedFormulae: Set<String>,
        installedCasks: Set<String>,
        installedTaps: Set<String>
    ) -> SnapshotRestoreDiff {
        let preview = buildBrewfilePreview(
            path: "",
            content: snapshotContent,
            installedFormulae: installedFormulae,
            installedCasks: installedCasks,
            installedTaps: installedTaps
        )
        let added = preview.entries.filter { $0.status == .missing }
        var snapshotFormulae = Set<String>()
        var snapshotCasks = Set<String>()
        var snapshotTaps = Set<String>()
        for entry in preview.entries {
            switch entry.kind {
            case "tap": snapshotTaps.insert(entry.name.lowercased())
            case "brew": snapshotFormulae.insert(shortName(entry.name).lowercased())
            case "cask": snapshotCasks.insert(entry.name.lowercased())
            default: break
            }
        }
        var removed: [BrewfileEntry] = []
        for name in installedTaps.sorted() where !snapshotTaps.contains(name.lowercased()) {
            removed.append(BrewfileEntry(kind: "tap", name: name))
        }
        for name in installedFormulae.sorted() where !snapshotFormulae.contains(name.lowercased()) {
            removed.append(BrewfileEntry(kind: "brew", name: name))
        }
        for name in installedCasks.sorted() where !snapshotCasks.contains(name.lowercased()) {
            removed.append(BrewfileEntry(kind: "cask", name: name))
        }
        return SnapshotRestoreDiff(added: added, removed: removed)
    }
}
