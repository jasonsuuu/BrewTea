import Foundation

/// Single source of truth for the arguments passed to `brew`.
public enum BrewCommands {
    public static let outdatedModeNone = "none"
    public static let outdatedModeGreedy = "greedy"
    public static let outdatedModeGreedyAutoUpdates = "greedy-auto-updates"

    public static func greedyFlags(_ mode: String) -> [String] {
        switch mode {
        case outdatedModeGreedy: return ["--greedy"]
        case outdatedModeGreedyAutoUpdates: return ["--greedy-auto-updates"]
        default: return []
        }
    }

    public static func install(_ name: String, isCask: Bool) -> [String] {
        var args = ["install"]
        if isCask { args.append("--cask") }
        args.append(name)
        return args
    }

    public static func reinstall(_ name: String, isCask: Bool) -> [String] {
        var args = ["reinstall"]
        if isCask { args.append("--cask") }
        args.append(name)
        return args
    }

    public static func adoptCask(token: String) -> [String] {
        ["install", "--cask", "--adopt", token]
    }

    public static func adoptCasks(tokens: [String]) -> [String] {
        ["install", "--cask", "--adopt"] + tokens
    }

    public static func uninstall(_ name: String, isCask: Bool, zap: Bool = false) -> [String] {
        var args = ["uninstall"]
        if isCask {
            if zap { args.append("--zap") }
            args.append("--cask")
        }
        args.append(name)
        return args
    }

    public static func upgrade(_ name: String, isCask: Bool, outdatedMode: String = outdatedModeNone) -> [String] {
        var args = ["upgrade"]
        if isCask {
            args.append("--cask")
            args.append(contentsOf: greedyFlags(outdatedMode))
        }
        args.append(name)
        return args
    }

    public static func upgradeSelected(_ names: [String], isCask: Bool, outdatedMode: String = outdatedModeNone) -> [String] {
        var args = ["upgrade"]
        if isCask {
            args.append("--cask")
            // Batch cask upgrades must use the same greedy flags as single ones,
            // otherwise auto-updating / :latest casks are silently skipped.
            args.append(contentsOf: greedyFlags(outdatedMode))
        }
        return args + names
    }

    /// `kind == nil` upgrades everything, "formula" / "cask" restrict the run.
    public static func upgradeAll(outdatedMode: String, kind: String? = nil) -> [String] {
        var args = ["upgrade"]
        if kind != "formula" {
            args.append(contentsOf: greedyFlags(outdatedMode))
        }
        if let kind { args.append("--\(kind)") }
        return args
    }

    public static func outdated(mode: String, customArgs: String = "") -> [String] {
        var args = ["outdated", "--json=v2"]
        args.append(contentsOf: greedyFlags(mode))
        args.append(contentsOf: tokens(customArgs))
        return args
    }

    /// Flags that make Homebrew abort when combined with `--json=v2`
    /// (`brew outdated --json=v2 --verbose` exits 1 with a usage error).
    public static let outdatedIncompatibleFlags: Set<String> = ["--verbose", "-v", "--quiet", "-q"]

    /// Returns a user-facing explanation when `customArgs` contains flags
    /// that cannot be combined with `brew outdated --json=v2`, or `nil` when
    /// the arguments are acceptable. Used both for inline validation in
    /// Settings and before running a refresh so the failure is explained
    /// instead of surfacing as a raw command error.
    public static func outdatedArgumentProblem(customArgs: String) -> String? {
        let tokens = tokens(customArgs)
        let offending = tokens.compactMap { token -> String? in
            let flag = token.split(separator: "=", maxSplits: 1).first.map(String.init) ?? token
            return outdatedIncompatibleFlags.contains(flag) ? flag : nil
        }
        guard !offending.isEmpty else { return nil }
        let unique = offending.reduce(into: [String]()) { partial, flag in
            if !partial.contains(flag) { partial.append(flag) }
        }
        return "不能用 \(unique.joined(separator: "、"))：BrewTea 通过 brew outdated --json=v2 解析结果，Homebrew 不允许 --verbose / --quiet 与 --json=v2 同时使用（会直接报错退出）。请删除这些参数；如需附加参数可使用 --greedy、--formula 或 --cask。"
    }

    public static func pin(_ name: String) -> [String] { ["pin", name] }
    public static func unpin(_ name: String) -> [String] { ["unpin", name] }
    public static func pinAll(_ names: [String]) -> [String] { ["pin"] + names }
    public static func unpinAll(_ names: [String]) -> [String] { ["unpin"] + names }

    public static func uninstallAll(_ names: [String], isCask: Bool) -> [String] {
        var args = ["uninstall"]
        if isCask { args.append("--cask") }
        return args + names
    }

    public static func tap(name: String, url: String = "") -> [String] {
        var args = ["tap", name]
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { args.append(trimmed) }
        return args
    }

    public static func untap(name: String, force: Bool = false) -> [String] {
        force ? ["untap", "--force", name] : ["untap", name]
    }

    public static func trust(name: String) -> [String] { ["trust", name] }

    public static func untrust(name: String) -> [String] { ["untrust", "--tap", name] }

    public static func service(_ action: String, name: String) -> [String] {
        ["services", action, name]
    }

    public static func servicesCleanup() -> [String] { ["services", "cleanup"] }

    /// `HOMEBREW_CASK_OPTS` value: options are shellword-escaped so paths with
    /// spaces or special characters survive Homebrew's parser intact.
    public static func caskOptionsEnv(appDir: String, noQuarantine: Bool, customOpts: String) -> [String] {
        var opts: [String] = []
        let dir = appDir.trimmingCharacters(in: .whitespacesAndNewlines)
        let customTokens = tokens(customOpts)
        if !dir.isEmpty {
            opts.append("--appdir=\(shellEscape(dir))")
        }
        let customHasNoQuarantine = customTokens.contains("--no-quarantine")
        if noQuarantine && !customHasNoQuarantine {
            opts.append("--no-quarantine")
        }
        for token in customTokens {
            if !dir.isEmpty && token.hasPrefix("--appdir") { continue }
            // Tokens were split with shellword rules; re-escape so a value
            // containing spaces stays a single option when Homebrew parses
            // HOMEBREW_CASK_OPTS with Shellwords.
            opts.append(shellEscape(token))
        }
        return opts
    }

    public static func depsTree(_ name: String) -> [String] { ["deps", "--tree", name] }
    public static func usesInstalled(_ name: String) -> [String] { ["uses", "--installed", name] }

    public static func brewfileDump(path: String) -> [String] {
        ["bundle", "dump", "--file=\(path)", "--force"]
    }

    public static func brewfileInstall(path: String, cleanup: Bool) -> [String] {
        var args = ["bundle", "install", "--file=\(path)"]
        if cleanup { args.append("--force-cleanup") }
        return args
    }

    /// Splits a user-entered argument string using shellword rules: whitespace
    /// separates tokens, single/double quotes group text, and backslash escapes
    /// the next character outside single quotes (so `--appdir="/My Apps"` stays
    /// one token). Unterminated quotes consume the rest of the input.
    public static func tokens(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var hasToken = false
        var inSingle = false
        var inDouble = false
        var escape = false
        for ch in text {
            if escape {
                current.append(ch)
                hasToken = true
                escape = false
                continue
            }
            if inSingle {
                hasToken = true
                if ch == "'" { inSingle = false } else { current.append(ch) }
                continue
            }
            if inDouble {
                hasToken = true
                if ch == "\"" {
                    inDouble = false
                } else if ch == "\\" {
                    escape = true
                } else {
                    current.append(ch)
                }
                continue
            }
            switch ch {
            case "'":
                inSingle = true
                hasToken = true
            case "\"":
                inDouble = true
                hasToken = true
            case "\\":
                escape = true
                hasToken = true
            case " ", "\t", "\n", "\r":
                if hasToken {
                    result.append(current)
                    current = ""
                    hasToken = false
                }
            default:
                current.append(ch)
                hasToken = true
            }
        }
        if escape { current.append("\\") }
        if hasToken { result.append(current) }
        return result
    }

    /// Copy-pasteable shell representation, e.g. `brew install --cask foo`.
    public static func format(_ args: [String], brewPath: String = "brew") -> String {
        ([brewPath] + args).map(shellEscape).joined(separator: " ")
    }

    public static func shellEscape(_ arg: String) -> String {
        if arg.isEmpty { return "''" }
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_./=:@+,%")
        if arg.unicodeScalars.allSatisfy({ safe.contains($0) }) { return arg }
        return "'" + arg.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
