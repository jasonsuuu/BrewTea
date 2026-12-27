import Foundation

public struct PersistedLogRecord: Codable, Sendable, Equatable {
    public let date: Date
    public let level: String
    public let message: String

    public init(date: Date, level: String, message: String) {
        self.date = date
        self.level = level
        self.message = message
    }
}

/// Persists BrewTea logs as daily NDJSON files under
/// `SettingsStore.directory/logs/yyyy-MM-dd.jsonl`, pruning old files.
public enum LogStore {
    public static let retentionDays = 30
    private static let lock = NSLock()

    public static var defaultDirectory: URL {
        SettingsStore.directory.appendingPathComponent("logs", isDirectory: true)
    }

    private static func dayFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    public static func fileURL(for date: Date, directory: URL = defaultDirectory) -> URL {
        directory.appendingPathComponent(dayFormatter().string(from: date) + ".jsonl")
    }

    public static func append(
        date: Date = Date(),
        level: String,
        message: String,
        directory: URL = defaultDirectory
    ) {
        lock.lock()
        defer { lock.unlock() }
        let fm = FileManager.default
        let url = fileURL(for: date, directory: directory)
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            var line = try encoder.encode(PersistedLogRecord(date: date, level: level, message: message))
            line.append(0x0A)
            if fm.fileExists(atPath: url.path) {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: line)
            } else {
                try line.write(to: url, options: .atomic)
            }
            pruneLocked(directory: directory, now: date)
        } catch {
            // Log persistence is best-effort and must never break operations.
        }
    }

    private static func pruneLocked(directory: URL, now: Date, retentionDays: Int = retentionDays) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        let cutoff = now.addingTimeInterval(-TimeInterval(retentionDays) * 86400)
        let cutoffName = dayFormatter().string(from: cutoff)
        for file in files where file.pathExtension == "jsonl" {
            let name = file.deletingPathExtension().lastPathComponent
            if name.count == 10, name < cutoffName {
                try? fm.removeItem(at: file)
            }
        }
    }

    public static func prune(directory: URL = defaultDirectory, now: Date = Date(), retentionDays: Int = retentionDays) {
        lock.lock()
        defer { lock.unlock() }
        pruneLocked(directory: directory, now: now, retentionDays: retentionDays)
    }

    private static func readFilesLocked(directory: URL) -> [PersistedLogRecord] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [] }
        let decoder = JSONDecoder()
        var records: [PersistedLogRecord] = []
        let sorted = files.filter { $0.pathExtension == "jsonl" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in sorted {
            guard let data = try? Data(contentsOf: file), let text = String(data: data, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") {
                if let record = try? decoder.decode(PersistedLogRecord.self, from: Data(line.utf8)) {
                    records.append(record)
                }
            }
        }
        return records
    }

    /// Loads persisted records ordered by date. `days` limits how far back to
    /// read (by file day); `limit` keeps only the newest N records.
    public static func load(
        days: Int = retentionDays,
        limit: Int = 2000,
        directory: URL = defaultDirectory,
        now: Date = Date()
    ) -> [PersistedLogRecord] {
        lock.lock()
        defer { lock.unlock() }
        let records = readFilesLocked(directory: directory)
            .filter { now.timeIntervalSince($0.date) <= TimeInterval(days) * 86400 }
            .sorted { $0.date < $1.date }
        if records.count > limit {
            return Array(records.suffix(limit))
        }
        return records
    }

    public static func clear(directory: URL = defaultDirectory) {
        lock.lock()
        defer { lock.unlock() }
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension == "jsonl" {
            try? fm.removeItem(at: file)
        }
    }

    /// Formats records as plain text (oldest first). Shared by the full-disk
    /// export and the in-memory export so both stay identical.
    public static func format(_ records: [PersistedLogRecord]) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return records.sorted { $0.date < $1.date }.map { record in
            "[\(formatter.string(from: record.date))] [\(record.level.uppercased())] \(record.message)"
        }.joined(separator: "\n")
    }

    public static func exportText(directory: URL = defaultDirectory) -> String {
        lock.lock()
        defer { lock.unlock() }
        return format(readFilesLocked(directory: directory))
    }
}
