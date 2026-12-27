import XCTest
@testable import BrewTeaCore

final class OutdatedAndParsingRegressionTests: XCTestCase {
    // MARK: B1 — argument validation

    func testOutdatedArgumentProblemRejectsVerboseAndQuiet() {
        XCTAssertNotNil(BrewCommands.outdatedArgumentProblem(customArgs: "--verbose"))
        XCTAssertNotNil(BrewCommands.outdatedArgumentProblem(customArgs: "--quiet"))
        XCTAssertNotNil(BrewCommands.outdatedArgumentProblem(customArgs: "--greedy --verbose"))
        XCTAssertNotNil(BrewCommands.outdatedArgumentProblem(customArgs: "-v"))
        XCTAssertNotNil(BrewCommands.outdatedArgumentProblem(customArgs: "--quiet=true"))
        // Quoted text is still the same flag to brew.
        XCTAssertNotNil(BrewCommands.outdatedArgumentProblem(customArgs: "\"--verbose\""))

        XCTAssertNil(BrewCommands.outdatedArgumentProblem(customArgs: ""))
        XCTAssertNil(BrewCommands.outdatedArgumentProblem(customArgs: "--greedy"))
        XCTAssertNil(BrewCommands.outdatedArgumentProblem(customArgs: "--formula --cask"))
        XCTAssertNil(BrewCommands.outdatedArgumentProblem(customArgs: "--full-name"))
    }

    func testOutdatedArgumentProblemMessageIsActionable() {
        let message = BrewCommands.outdatedArgumentProblem(customArgs: "--verbose") ?? ""
        XCTAssertTrue(message.contains("--verbose"))
        XCTAssertTrue(message.contains("--json=v2"))
        XCTAssertTrue(message.contains("--greedy"))
    }

    // MARK: B10 — shellwords-compatible tokens

    func testTokensUnderstandShellQuotes() {
        XCTAssertEqual(BrewCommands.tokens("--appdir=\"/My Apps\" --verbose"), ["--appdir=/My Apps", "--verbose"])
        XCTAssertEqual(BrewCommands.tokens("--appdir='/My Apps'"), ["--appdir=/My Apps"])
        XCTAssertEqual(BrewCommands.tokens("a\\ b c"), ["a b", "c"])
        XCTAssertEqual(BrewCommands.tokens("  one   two\tthree\nfour  "), ["one", "two", "three", "four"])
        XCTAssertEqual(BrewCommands.tokens("--foo='a \"b\" c'"), ["--foo=a \"b\" c"])
        XCTAssertEqual(BrewCommands.tokens(""), [])
    }

    func testCustomCaskOptsWithSpacesSurvivesEnvironment() {
        var settings = AppSettings()
        settings.customCaskOpts = "--appdir=\"/My Apps\" --no-quarantine"
        let env = BrewEnvironment.environment(
            brewPath: "/opt/homebrew/bin/brew",
            settings: settings,
            base: ["PATH": "/usr/bin:/bin"]
        )
        XCTAssertEqual(env["HOMEBREW_CASK_OPTS"], "'--appdir=/My Apps' --no-quarantine")
        // Homebrew parses the env value with Shellwords, so it must round-trip.
        XCTAssertEqual(BrewCommands.tokens(env["HOMEBREW_CASK_OPTS"] ?? ""), ["--appdir=/My Apps", "--no-quarantine"])
    }

    // MARK: B1 — outdated parsing never reports a false "all up to date"

    func testOutdatedResultSuccessParsesStdout() throws {
        let stdout = #"{"formulae":[{"name":"wget","installed_versions":["1.24"],"current_version":"1.25"}],"casks":[]}"#
        let report = try BrewClient.parseOutdatedResult(
            stdout: stdout,
            stderr: "Warning: something on stderr",
            exitCode: 0,
            command: "brew outdated --json=v2"
        )
        XCTAssertEqual(report.formulae.map(\.name), ["wget"])
    }

    func testOutdatedResultSuccessWithCorruptJSONThrows() {
        XCTAssertThrowsError(try BrewClient.parseOutdatedResult(
            stdout: "Warning: not json at all",
            stderr: "",
            exitCode: 0,
            command: "brew outdated --json=v2"
        )) { error in
            XCTAssertTrue(error.localizedDescription.contains("解析失败"), error.localizedDescription)
        }
    }

    func testOutdatedResultSuccessWithEmptyStdoutThrows() {
        XCTAssertThrowsError(try BrewClient.parseOutdatedResult(
            stdout: "  \n",
            stderr: "Warning: stdout was swallowed",
            exitCode: 0,
            command: "brew outdated --json=v2"
        )) { error in
            XCTAssertTrue(error.localizedDescription.contains("stdout 为空"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("Warning: stdout was swallowed"), error.localizedDescription)
        }
    }

    func testOutdatedResultFailureIncludesStderrFirstLine() {
        let stderr = "Error: invalid option: --verbose\n\nUsage: brew outdated [options]\nmore"
        let error = BrewClientError.commandFailed(command: "brew outdated --json=v2 --verbose", output: stderr)
        let description = error.localizedDescription
        let firstLine = description.components(separatedBy: "\n").first ?? ""
        XCTAssertTrue(firstLine.contains("brew outdated --json=v2 --verbose"), firstLine)
        XCTAssertTrue(firstLine.contains("Error: invalid option: --verbose"), firstLine)
    }

    func testOutdatedResultFailureWithStdoutJSONStillFails() {
        XCTAssertThrowsError(try BrewClient.parseOutdatedResult(
            stdout: #"{"formulae":[],"casks":[]}"#,
            stderr: "Error: something broke",
            exitCode: 1,
            command: "brew outdated --json=v2"
        ))
    }

    func testOutdatedClientUsesScriptExecutable() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("brewtea-fake-brew-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        func makeScript(name: String, body: String) throws -> String {
            let url = dir.appendingPathComponent(name)
            try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            return url.path
        }

        let good = try makeScript(
            name: "brew-good",
            body: #"printf '%s' 'Warning: {ignored}\n{"formulae":[{"name":"wget","installed_versions":["1.0"],"current_version":"2.0"}],"casks":[]}'"#
        )
        let goodClient = BrewClient(executablePath: good, environment: ["PATH": "/usr/bin:/bin"])
        let report = try await goodClient.outdated(mode: "none")
        XCTAssertEqual(report.formulae.map(\.name), ["wget"])
        XCTAssertEqual(report.formulae.first?.currentVersion, "2.0")

        let corrupt = try makeScript(name: "brew-corrupt", body: #"printf '%s' 'not-json'; exit 0"#)
        let corruptClient = BrewClient(executablePath: corrupt, environment: ["PATH": "/usr/bin:/bin"])
        do {
            _ = try await corruptClient.outdated(mode: "none")
            XCTFail("corrupt JSON must not be reported as an empty outdated list")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("解析失败"), error.localizedDescription)
        }

        let failing = try makeScript(name: "brew-failing", body: #"printf 'Error: invalid option --verbose\n' >&2; exit 1"#)
        let failingClient = BrewClient(executablePath: failing, environment: ["PATH": "/usr/bin:/bin"])
        do {
            _ = try await failingClient.outdated(mode: "none")
            XCTFail("non-zero exit must throw")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("Error: invalid option --verbose"), error.localizedDescription)
        }
    }

    // MARK: B13 — balanced JSON extraction

    func testExtractJSONIgnoresUnbalancedBracesInWarnings() {
        let text = "Warning: formula {broken in warning\n{\"formulae\":[{\"name\":\"wget\"}],\"casks\":[]}\nWarning: trailing }"
        XCTAssertEqual(
            BrewParsers.extractJSONObject(from: text),
            #"{"formulae":[{"name":"wget"}],"casks":[]}"#
        )
    }

    func testExtractJSONKeepsBracesInsideStrings() {
        let json = #"{"desc":"uses { and } chars","nested":{"a":"}"},"list":[1,2]}"#
        XCTAssertEqual(BrewParsers.extractJSONObject(from: "prefix \(json) suffix"), json)
        XCTAssertEqual(
            BrewParsers.extractJSONArray(from: "junk [ {\"k\":\"[x]\"}, {\"k\":\"y\"} ] junk"),
            #"[ {"k":"[x]"}, {"k":"y"} ]"#
        )
    }

    func testExtractJSONSkipsBalancedNonJSONBraceBlock() {
        let text = "{not json} \n[{\"name\":\"wget\"}]"
        XCTAssertEqual(BrewParsers.extractJSONArray(from: text), #"[{"name":"wget"}]"#)
    }

    func testParseOutdatedWithWarningContainingBraces() throws {
        let output = "Warning: {config} missing\n{\"formulae\":[{\"name\":\"git\",\"installed_versions\":[\"2.40\"],\"current_version\":\"2.45\"}],\"casks\":[]}"
        let report = try BrewParsers.parseOutdated(output: output)
        XCTAssertEqual(report.formulae.map(\.name), ["git"])
    }

    // MARK: B8 — update checker default repository

    func testDefaultRepositoryPointsToPublishedRepository() {
        XCTAssertEqual(UpdateChecker.defaultRepository, "wickenico/WailBrew")
        XCTAssertEqual(
            UpdateChecker.releaseURL()?.absoluteString,
            "https://api.github.com/repos/wickenico/WailBrew/releases/latest"
        )
    }

    func testUpdateErrorStatusMessagesAreSpecific() {
        XCTAssertTrue(UpdateChecker.UpdateError.httpStatus(404).localizedDescription.contains("404"))
        XCTAssertTrue(UpdateChecker.UpdateError.httpStatus(404).localizedDescription.contains("找不到"))
        XCTAssertTrue(UpdateChecker.UpdateError.httpStatus(403).localizedDescription.contains("限流"))
        XCTAssertTrue(UpdateChecker.UpdateError.httpStatus(429).localizedDescription.contains("限流"))
    }
}
