import XCTest
@testable import BrewTeaCore

private final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    func append(_ chunk: String) {
        let parts = chunk.split(separator: "\n", omittingEmptySubsequences: false).map(String.init).filter { !$0.isEmpty }
        lock.lock()
        storage.append(contentsOf: parts)
        chunkCount += 1
        lock.unlock()
    }

    private(set) var chunkCount = 0

    var lines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

final class BrewShellTests: XCTestCase {
    private let baseEnv = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]

    func testRunEcho() async throws {
        let result = try await BrewShell.run(
            executablePath: "/bin/echo",
            arguments: ["hello", "brewtea"],
            environment: baseEnv
        )
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines), "hello brewtea")
        XCTAssertEqual(result.stderr, "")
        XCTAssertGreaterThanOrEqual(result.duration, 0)
    }

    func testNonZeroExitAndStderr() async throws {
        let result = try await BrewShell.run(
            executablePath: "/bin/sh",
            arguments: ["-c", "echo oops >&2; exit 3"],
            environment: baseEnv
        )
        XCTAssertFalse(result.succeeded)
        XCTAssertEqual(result.exitCode, 3)
        XCTAssertTrue(result.stderr.contains("oops"))
        XCTAssertTrue(result.combinedOutput.contains("oops"))
    }

    func testStreamingOutput() async throws {
        let collector = LineCollector()
        let result = try await BrewShell.run(
            executablePath: "/bin/sh",
            arguments: ["-c", "printf 'one\\ntwo\\nthree\\n'"],
            environment: baseEnv,
            streamOutput: { line in collector.append(line) }
        )
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(collector.lines, ["one", "two", "three"])
        XCTAssertEqual(result.stdout, "one\ntwo\nthree\n")
    }

    func testLaunchFailure() async {
        do {
            _ = try await BrewShell.run(executablePath: "/nonexistent/binary", arguments: [], environment: baseEnv)
            XCTFail("Expected launch failure")
        } catch let error as BrewShellError {
            guard case .launchFailed = error else {
                XCTFail("Expected launchFailed, got \(error)")
                return
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testTimeout() async {
        let start = Date()
        do {
            _ = try await BrewShell.run(
                executablePath: "/bin/sleep",
                arguments: ["10"],
                environment: baseEnv,
                timeout: 0.4
            )
            XCTFail("Expected timeout")
        } catch let error as BrewShellError {
            guard case .timedOut = error else {
                XCTFail("Expected timedOut, got \(error)")
                return
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testCancellation() async throws {
        let task = Task {
            try await BrewShell.run(
                executablePath: "/bin/sleep",
                arguments: ["10"],
                environment: baseEnv
            )
        }
        try await Task.sleep(nanoseconds: 250_000_000)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch let error as BrewShellError {
            XCTAssertEqual(error.errorDescription, BrewShellError.cancelled.errorDescription)
        } catch {
            // Process termination can surface as a non-zero exit code depending on timing.
            let nsError = error as NSError
            XCTAssertEqual(nsError.domain, NSURLErrorDomain)
        }
    }

    // MARK: Process group / drain grace / inactivity

    func testGrandchildHoldingPipeDoesNotHang() async throws {
        // The shell exits immediately, but the background `sleep` inherits the
        // stdout pipe and keeps it open. We must still return promptly.
        let start = Date()
        let result = try await BrewShell.run(
            executablePath: "/bin/sh",
            arguments: ["-c", "sleep 30 & echo hi; exit 0"],
            environment: baseEnv
        )
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines), "hi")
        XCTAssertLessThan(elapsed, 5)
    }

    func testCancelKillsGrandchildrenAndReturnsQuickly() async {
        let start = Date()
        let task = Task {
            try await BrewShell.run(
                executablePath: "/bin/sh",
                arguments: ["-c", "sleep 30 & sleep 30 & wait"],
                environment: baseEnv
            )
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch let error as BrewShellError {
            guard case .cancelled = error else {
                XCTFail("Expected cancelled, got \(error)")
                return
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testTimeoutKillsGrandchildrenAndReturnsQuickly() async {
        let start = Date()
        do {
            _ = try await BrewShell.run(
                executablePath: "/bin/sh",
                arguments: ["-c", "sleep 30 & sleep 30 & wait"],
                environment: baseEnv,
                timeout: 0.4
            )
            XCTFail("Expected timeout")
        } catch let error as BrewShellError {
            guard case .timedOut = error else {
                XCTFail("Expected timedOut, got \(error)")
                return
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testInactivityTimeout() async {
        let start = Date()
        do {
            _ = try await BrewShell.run(
                executablePath: "/bin/sh",
                arguments: ["-c", "echo start; sleep 10"],
                environment: baseEnv,
                timeout: 30,
                inactivityTimeout: 0.6,
                streamOutput: { _ in }
            )
            XCTFail("Expected inactivity termination")
        } catch let error as BrewShellError {
            guard case .inactive = error else {
                XCTFail("Expected inactive, got \(error)")
                return
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testStreamingIsBatched() async throws {
        let collector = LineCollector()
        let script = "for i in $(seq 1 80); do echo line-$i; done"
        let result = try await BrewShell.run(
            executablePath: "/bin/sh",
            arguments: ["-c", script],
            environment: baseEnv,
            streamOutput: { chunk in collector.append(chunk) }
        )
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(collector.lines.count, 80)
        XCTAssertEqual(collector.lines.first, "line-1")
        XCTAssertEqual(collector.lines.last, "line-80")
        XCTAssertLessThan(collector.chunkCount, 80)
    }

    func testANSISanitizerStripsCSIAndOSC() {
        let raw = "\u{1B}]0;window title\u{07}\u{1B}[1;31mred\u{1B}[0m plain \u{1B}(Btext\u{1B}]8;;\u{1B}\\link"
        XCTAssertEqual(ANSISanitizer.strip(raw), "red plain textlink")
        XCTAssertEqual(ANSISanitizer.strip("no escapes"), "no escapes")
    }
}
