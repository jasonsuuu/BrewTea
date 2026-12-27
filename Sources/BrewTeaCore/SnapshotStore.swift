import Foundation

/// Brewfile snapshots: timestamped backups of installed formulae, casks and taps.
public enum SnapshotStore {
    public static var directory: URL {
        SettingsStore.directory.appendingPathComponent("snapshots", isDirectory: true)
    }

    public static func sanitizeLabel(_ label: String) -> String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = trimmed.replacingOccurrences(of: #"[^\p{L}\p{N}._-]+"#, with: "-", options: .regularExpression)
        return cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return f
    }()

    public static func makeFileName(label: String, date: Date = Date()) -> String {
        let stamp = formatter.string(from: date)
        let clean = sanitizeLabel(label)
        return clean.isEmpty ? "\(stamp).Brewfile" : "\(stamp)--\(clean).Brewfile"
    }

    public static func fileURL(for fileName: String) -> URL {
        directory.appendingPathComponent(fileName)
    }

    private static func parse(fileName: String) -> (date: Date, label: String)? {
        let pattern = #"^(\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2})(?:--(.+))?\.Brewfile$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: fileName, range: NSRange(fileName.startIndex..<fileName.endIndex, in: fileName)),
              let stampRange = Range(match.range(at: 1), in: fileName) else {
            return nil
        }
        let stamp = String(fileName[stampRange])
        guard let date = formatter.date(from: stamp) else { return nil }
        var label = ""
        if match.range(at: 2).location != NSNotFound, let labelRange = Range(match.range(at: 2), in: fileName) {
            label = String(fileName[labelRange])
        }
        return (date, label)
    }

    public static func list() -> [BrewSnapshot] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else {
            return []
        }
        var snapshots: [BrewSnapshot] = []
        for url in files where url.lastPathComponent.hasSuffix(".Brewfile") {
            let fileName = url.lastPathComponent
            guard let parsed = parse(fileName: fileName) else { continue }
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            snapshots.append(BrewSnapshot(
                fileName: fileName,
                label: parsed.label,
                createdAt: parsed.date,
                size: Int64(values?.fileSize ?? 0),
                fileURL: url
            ))
        }
        return snapshots.sorted { $0.createdAt > $1.createdAt }
    }

    public static func delete(_ snapshot: BrewSnapshot) throws {
        try FileManager.default.removeItem(at: snapshot.fileURL)
    }

    public static func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
}
