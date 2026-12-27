import Foundation

public struct BrewCommandResult: Sendable {
    public let stdout: String
    public let stderr: String
    public let exitCode: Int32
    public let duration: TimeInterval

    public var succeeded: Bool { exitCode == 0 }

    /// stdout and stderr combined in a readable form, trimmed.
    public var combinedOutput: String {
        var parts: [String] = []
        let out = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let err = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if !out.isEmpty { parts.append(out) }
        if !err.isEmpty { parts.append(err) }
        return parts.joined(separator: "\n")
    }

    public init(stdout: String, stderr: String, exitCode: Int32, duration: TimeInterval = 0) {
        self.stdout = stdout
        self.stderr = stderr
        self.exitCode = exitCode
        self.duration = duration
    }
}

public enum BrewShellError: LocalizedError, Sendable {
    case launchFailed(String)
    case timedOut(TimeInterval)
    case inactive(TimeInterval)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .launchFailed(let message): return "无法启动进程：\(message)"
        case .timedOut(let seconds): return "命令执行超时（\(Int(seconds)) 秒）"
        case .inactive(let seconds): return "命令长时间没有输出（\(Int(seconds)) 秒），已终止"
        case .cancelled: return "操作已取消"
        }
    }
}

/// Strip ANSI escape sequences (CSI, OSC, and simple two-byte escapes) from text.
public enum ANSISanitizer {
    public static func strip(_ text: String) -> String {
        guard text.contains("\u{1B}") else { return text }
        var result = ""
        result.reserveCapacity(text.count)
        var iterator = text.unicodeScalars.makeIterator()
        var pending: Unicode.Scalar?
        while let scalar = pending ?? iterator.next() {
            pending = nil
            if scalar == "\u{1B}" {
                guard let next = iterator.next() else { break }
                switch next {
                case "[":
                    // CSI: parameters / intermediate bytes until final byte 0x40...0x7E
                    while let c = iterator.next() {
                        if c.value >= 0x40 && c.value <= 0x7E { break }
                    }
                case "]":
                    // OSC: terminated by BEL or ST (ESC \)
                    while let c = iterator.next() {
                        if c.value == 0x07 { break }
                        if c == "\u{1B}" {
                            if let after = iterator.next(), after == "\\" { break }
                        }
                    }
                case "P", "X", "^", "_":
                    // DCS / SOS / PM / APC strings terminated by ST
                    while let c = iterator.next() {
                        if c == "\u{1B}" {
                            if let after = iterator.next(), after == "\\" { break }
                        }
                    }
                case "(", ")", "*", "+", "-", ".", "/", "#", "%":
                    // Character set / mode designations with one trailing byte
                    _ = iterator.next()
                default:
                    break
                }
            } else if scalar == "\r" {
                continue
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}

/// Runs a child process in its own process group, captures stdout/stderr,
/// optionally streams batched output, and supports timeouts, inactivity
/// detection and task cancellation (kills the whole process group).
public enum BrewShell {
    public static let defaultTimeout: TimeInterval = 30 * 60
    public static let defaultInactivityTimeout: TimeInterval = 10 * 60
    public static let drainGrace: TimeInterval = 1.5

    public static func run(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval? = nil,
        inactivityTimeout: TimeInterval? = nil,
        streamOutput: (@Sendable (String) -> Void)? = nil
    ) async throws -> BrewCommandResult {
        let effectiveTimeout = timeout ?? defaultTimeout
        let coordinator = ProcessRun()
        coordinator.streamHandler = streamOutput

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<BrewCommandResult, Error>) in
                coordinator.setContinuation(continuation)
                if Task.isCancelled {
                    coordinator.cancel()
                    return
                }
                do {
                    try coordinator.spawn(
                        executablePath: executablePath,
                        arguments: arguments,
                        environment: environment,
                        timeout: effectiveTimeout,
                        inactivityTimeout: inactivityTimeout
                    )
                } catch {
                    coordinator.failToLaunch(error)
                }
            }
        } onCancel: {
            coordinator.cancel()
        }
    }
}

// MARK: - Process run coordinator

private final class ProcessRun: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<BrewCommandResult, Error>?
    private var resumed = false

    private var pid: pid_t = 0
    private var outFd: Int32 = -1
    private var errFd: Int32 = -1
    private var outSource: DispatchSourceRead?
    private var errSource: DispatchSourceRead?

    private var startedAt = Date()
    private var exitCode: Int32 = -1
    private var processExited = false
    private var eofCount = 0
    private var finished = false
    private var cancelledFlag = false
    private var timedOutFlag = false
    private var inactiveFlag = false
    private var activeTimeout: TimeInterval = 0
    private var activeInactivityTimeout: TimeInterval = 0

    private var timeoutWork: DispatchWorkItem?
    private var drainWork: DispatchWorkItem?
    private var inactivityTimer: DispatchSourceTimer?

    private let ioQueue = DispatchQueue(label: "com.brewtea.process.io", qos: .userInitiated)
    private let streamQueue = DispatchQueue(label: "com.brewtea.process.stream", qos: .userInitiated)
    private let watchQueue = DispatchQueue(label: "com.brewtea.process.watch", qos: .utility)

    private var collector: OutputCollector!
    private var lastActivity = Date()
    private let streamFlushInterval: TimeInterval = 0.05

    var streamHandler: (@Sendable (String) -> Void)? {
        get { collector?.streamHandler }
        set {
            let c = OutputCollector(flushQueue: streamQueue, flushInterval: streamFlushInterval)
            c.streamHandler = newValue
            collector = c
        }
    }

    func setContinuation(_ continuation: CheckedContinuation<BrewCommandResult, Error>) {
        lock.lock()
        if resumed {
            lock.unlock()
            continuation.resume(throwing: BrewShellError.cancelled)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    // MARK: Spawn

    func spawn(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval,
        inactivityTimeout: TimeInterval?
    ) throws {
        lock.lock()
        activeTimeout = timeout
        activeInactivityTimeout = inactivityTimeout ?? 0
        if cancelledFlag {
            lock.unlock()
            finishOnQueue(throwing: BrewShellError.cancelled)
            return
        }
        lock.unlock()

        var outPipe: [Int32] = [-1, -1]
        var errPipe: [Int32] = [-1, -1]
        guard pipe(&outPipe) == 0 else {
            throw BrewShellError.launchFailed("pipe() failed: \(String(cString: strerror(errno)))")
        }
        guard pipe(&errPipe) == 0 else {
            close(outPipe[0]); close(outPipe[1])
            throw BrewShellError.launchFailed("pipe() failed: \(String(cString: strerror(errno)))")
        }
        let devNull = open("/dev/null", O_RDONLY)
        guard devNull >= 0 else {
            close(outPipe[0]); close(outPipe[1]); close(errPipe[0]); close(errPipe[1])
            throw BrewShellError.launchFailed("open(/dev/null) failed")
        }

        // Non-blocking read ends so DispatchSourceRead never blocks a worker thread.
        for fd in [outPipe[0], errPipe[0]] {
            let flags = fcntl(fd, F_GETFL)
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, devNull, STDIN_FILENO)
        posix_spawn_file_actions_adddup2(&actions, outPipe[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, errPipe[1], STDERR_FILENO)
        for fd in [devNull, outPipe[0], outPipe[1], errPipe[0], errPipe[1]] where fd > STDERR_FILENO {
            posix_spawn_file_actions_addclose(&actions, fd)
        }

        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP))
        // pgroup 0 -> child becomes leader of a new process group (pgid == pid).
        posix_spawnattr_setpgroup(&attr, 0)

        let argvStrings = [executablePath] + arguments
        let argv: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) } + [nil]
        let envStrings = environment.map { "\($0.key)=\($0.value)" }
        let envp: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) } + [nil]
        defer {
            for ptr in argv { free(ptr) }
            for ptr in envp { free(ptr) }
        }

        var childPid: pid_t = 0
        let rc = posix_spawn(&childPid, executablePath, &actions, &attr, argv, envp)
        // Parent no longer needs the child-side ends.
        close(devNull)
        close(outPipe[1])
        close(errPipe[1])

        guard rc == 0 else {
            close(outPipe[0]); close(errPipe[0])
            throw BrewShellError.launchFailed("posix_spawn error \(rc): \(String(cString: strerror(rc)))")
        }

        let start = Date()
        lock.lock()
        startedAt = start
        lastActivity = start
        pid = childPid
        outFd = outPipe[0]
        errFd = errPipe[0]
        let alreadyCancelled = cancelledFlag
        lock.unlock()

        // Start reading pipes.
        startReader(fd: outPipe[0], channel: .stdout)
        startReader(fd: errPipe[0], channel: .stderr)
        startWaiter(pid: childPid)

        if alreadyCancelled {
            terminateGroup()
            return
        }

        scheduleTimeout(timeout)
        if let inactivityTimeout, inactivityTimeout > 0 {
            scheduleInactivity(timeout: inactivityTimeout)
        }
    }

    func failToLaunch(_ error: Error) {
        finishOnQueue(throwing: error)
    }

    // MARK: Pipes

    private func startReader(fd: Int32, channel: OutputCollector.Channel) {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: ioQueue)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while true {
                let count = read(fd, &buffer, buffer.count)
                if count > 0 {
                    let data = Data(buffer[0..<count])
                    self.recordActivity()
                    self.collector.append(data, channel: channel)
                } else if count == 0 {
                    self.markEOF(source)
                    break
                } else {
                    if errno == EAGAIN || errno == EWOULDBLOCK { break }
                    if errno == EINTR { continue }
                    self.markEOF(source)
                    break
                }
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        lock.lock()
        if channel == .stdout { outSource = source } else { errSource = source }
        lock.unlock()
        source.resume()
    }

    private func markEOF(_ source: DispatchSourceRead) {
        lock.lock()
        eofCount += 1
        let shouldFinish = processExited && eofCount >= 2 && !finished
        if eofCount >= 2 { cancelDrainLocked() }
        lock.unlock()
        // Cancel the source (its cancel handler closes the fd) so EOF does not
        // keep firing in a busy loop.
        source.cancel()
        if shouldFinish {
            finish()
        }
    }

    // MARK: Process wait

    private func startWaiter(pid: pid_t) {
        // waitpid blocks until exit; keep it off the timer queue.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var status: Int32 = 0
            while true {
                let r = waitpid(pid, &status, 0)
                if r == -1 && errno == EINTR { continue }
                break
            }
            let code: Int32
            if (status & 0x7f) == 0 {
                code = (status >> 8) & 0xff
            } else {
                code = 128 + (status & 0x7f)
            }
            self?.processDidExit(code: code)
        }
    }

    private func processDidExit(code: Int32) {
        lock.lock()
        exitCode = code
        processExited = true
        if finished {
            lock.unlock()
            return
        }
        if eofCount >= 2 {
            lock.unlock()
            finish()
            return
        }
        // Pipe may still be held open by a grandchild; give readers a short
        // grace period to drain, then forcibly finish.
        let work = DispatchWorkItem { [weak self] in
            self?.finish()
        }
        drainWork?.cancel()
        drainWork = work
        lock.unlock()
        watchQueue.asyncAfter(deadline: .now() + BrewShell.drainGrace, execute: work)
    }

    private func cancelDrainLocked() {
        drainWork?.cancel()
        drainWork = nil
    }

    // MARK: Timeouts

    private func scheduleTimeout(_ seconds: TimeInterval) {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            if self.finished || self.processExited {
                self.lock.unlock()
                return
            }
            self.timedOutFlag = true
            self.lock.unlock()
            self.terminateGroup()
        }
        lock.lock()
        timeoutWork?.cancel()
        timeoutWork = work
        lock.unlock()
        watchQueue.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func scheduleInactivity(timeout: TimeInterval) {
        let timer = DispatchSource.makeTimerSource(queue: watchQueue)
        timer.schedule(deadline: .now() + min(1.0, timeout), repeating: 1.0)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.lock.lock()
            if self.finished || self.processExited || self.timedOutFlag || self.cancelledFlag {
                self.lock.unlock()
                return
            }
            let idle = Date().timeIntervalSince(self.lastActivity)
            let exceeded = idle >= self.activeInactivityTimeout
            if exceeded { self.inactiveFlag = true }
            self.lock.unlock()
            if exceeded {
                self.terminateGroup()
            }
        }
        lock.lock()
        inactivityTimer = timer
        lock.unlock()
        timer.resume()
    }

    func recordActivity() {
        lock.lock()
        lastActivity = Date()
        lock.unlock()
    }

    // MARK: Cancellation / termination

    func cancel() {
        lock.lock()
        cancelledFlag = true
        let shouldTerminate = pid > 0 && !finished
        lock.unlock()
        if shouldTerminate {
            terminateGroup()
        } else if pid == 0 {
            // Called before spawn finished; spawn() checks the flag, but also
            // resume immediately if the continuation is already installed.
            lock.lock()
            let launched = pid > 0
            lock.unlock()
            if !launched {
                finishOnQueue(throwing: BrewShellError.cancelled)
            }
        }
    }

    private func terminateGroup() {
        lock.lock()
        let childPid = pid
        let running = childPid > 0 && !finished
        let alreadyExited = processExited
        lock.unlock()
        guard running else { return }
        if alreadyExited {
            // Leader is gone; the drain grace handles any lingering grandchild.
            return
        }
        kill(-childPid, SIGTERM)
        kill(childPid, SIGTERM)
        watchQueue.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let childPid = self.pid
            let stillRunning = !self.finished && !self.processExited && childPid > 0
            self.lock.unlock()
            if stillRunning {
                kill(-childPid, SIGKILL)
                kill(childPid, SIGKILL)
            }
        }
    }

    // MARK: Finish

    private func finish() {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        timeoutWork?.cancel()
        inactivityTimer?.cancel()
        cancelDrainLocked()
        let error: BrewShellError?
        if timedOutFlag {
            error = .timedOut(activeTimeout)
        } else if inactiveFlag {
            error = .inactive(activeInactivityTimeout)
        } else if cancelledFlag {
            error = .cancelled
        } else {
            error = nil
        }
        let exit = exitCode
        let started = startedAt
        let childPid = pid
        let outSrc = outSource
        let errSrc = errSource
        outSource = nil
        errSource = nil
        lock.unlock()

        // Best-effort cleanup of any lingering grandchildren in the process group.
        if childPid > 1 {
            kill(-childPid, SIGTERM)
        }

        // Force-close any still-open pipe descriptors so blocked readers exit.
        let collectorRef = collector!
        collectorRef.flushFinal()
        let duration = Date().timeIntervalSince(started)
        let result = collectorRef.result(exitCode: exit, duration: duration)

        outSrc?.cancel()
        errSrc?.cancel()

        if let error {
            finishOnQueue(throwing: error)
        } else {
            finishOnQueue(returning: result)
        }
    }

    private func finishOnQueue(returning result: BrewCommandResult) {
        resumeOnce { $0.resume(returning: result) }
    }

    private func finishOnQueue(throwing error: Error) {
        resumeOnce { $0.resume(throwing: error) }
    }

    private func resumeOnce(_ action: (CheckedContinuation<BrewCommandResult, Error>) -> Void) {
        lock.lock()
        if resumed {
            lock.unlock()
            return
        }
        resumed = true
        let cont = continuation
        continuation = nil
        lock.unlock()
        if let cont {
            action(cont)
        }
    }
}

// MARK: - Output collection

private final class OutputCollector: @unchecked Sendable {
    enum Channel {
        case stdout
        case stderr
    }

    /// Keep at most this many bytes per channel in memory (last N bytes win).
    static let maxCapturedBytes = 400_000

    private let lock = NSLock()
    private var stdoutData = Data()
    private var stderrData = Data()
    private var pendingOut = Data()
    private var pendingErr = Data()
    private var streamLines: [String] = []
    private var flushScheduled = false

    private let flushQueue: DispatchQueue
    private let flushInterval: TimeInterval
    var streamHandler: (@Sendable (String) -> Void)?

    init(flushQueue: DispatchQueue, flushInterval: TimeInterval) {
        self.flushQueue = flushQueue
        self.flushInterval = flushInterval
    }

    func append(_ data: Data, channel: Channel) {
        lock.lock()
        switch channel {
        case .stdout:
            Self.appendCapped(&stdoutData, data)
            if streamHandler != nil {
                pendingOut.append(data)
                let (rest, lines) = Self.extractLines(pendingOut)
                pendingOut = rest
                streamLines.append(contentsOf: lines)
            }
        case .stderr:
            Self.appendCapped(&stderrData, data)
            if streamHandler != nil {
                pendingErr.append(data)
                let (rest, lines) = Self.extractLines(pendingErr)
                pendingErr = rest
                streamLines.append(contentsOf: lines)
            }
        }
        let shouldSchedule = streamHandler != nil && !streamLines.isEmpty && !flushScheduled
        if shouldSchedule { flushScheduled = true }
        lock.unlock()
        if shouldSchedule {
            flushQueue.asyncAfter(deadline: .now() + flushInterval) { [weak self] in
                self?.flushPending()
            }
        }
    }

    private func flushPending() {
        lock.lock()
        flushScheduled = false
        let lines = streamLines
        streamLines.removeAll(keepingCapacity: true)
        let handler = streamHandler
        lock.unlock()
        guard let handler, !lines.isEmpty else { return }
        handler(lines.joined(separator: "\n"))
    }

    /// Delivers any buffered partial lines; called once when the process ends.
    func flushFinal() {
        lock.lock()
        let outLine = Self.clean(String(decoding: pendingOut, as: UTF8.self))
        let errLine = Self.clean(String(decoding: pendingErr, as: UTF8.self))
        pendingOut = Data()
        pendingErr = Data()
        var final = streamLines
        streamLines.removeAll()
        if !outLine.isEmpty { final.append(outLine) }
        if !errLine.isEmpty { final.append(errLine) }
        let handler = streamHandler
        lock.unlock()
        guard let handler, !final.isEmpty else { return }
        handler(final.joined(separator: "\n"))
    }

    func result(exitCode: Int32, duration: TimeInterval) -> BrewCommandResult {
        lock.lock()
        defer { lock.unlock() }
        return BrewCommandResult(
            stdout: String(decoding: stdoutData, as: UTF8.self),
            stderr: String(decoding: stderrData, as: UTF8.self),
            exitCode: exitCode,
            duration: duration
        )
    }

    private static func appendCapped(_ target: inout Data, _ data: Data) {
        target.append(data)
        guard target.count > maxCapturedBytes else { return }
        // Trim to the last maxCapturedBytes, starting at a line boundary when possible.
        let cut = target.count - maxCapturedBytes
        var start = cut
        let newline = 0x0A
        var idx = cut
        let end = target.endIndex
        while idx < end {
            if target[idx] == newline { start = idx + 1; break }
            idx += 1
        }
        target = target.subdata(in: start..<end)
    }

    private static func extractLines(_ buffer: Data) -> (Data, [String]) {
        var lines: [String] = []
        var start = buffer.startIndex
        var idx = buffer.startIndex
        while idx < buffer.endIndex {
            let byte = buffer[idx]
            if byte == 0x0A || byte == 0x0D {
                let chunk = buffer.subdata(in: start..<idx)
                let line = clean(String(decoding: chunk, as: UTF8.self))
                if !line.isEmpty { lines.append(line) }
                start = buffer.index(after: idx)
            }
            idx = buffer.index(after: idx)
        }
        let rest = buffer.subdata(in: start..<buffer.endIndex)
        return (rest, lines)
    }

    private static func clean(_ line: String) -> String {
        ANSISanitizer.strip(line).trimmingCharacters(in: .whitespaces)
    }
}
