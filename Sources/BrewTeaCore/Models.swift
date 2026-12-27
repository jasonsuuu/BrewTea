import Foundation

// MARK: - Package

public struct BrewPackage: Identifiable, Hashable, Codable, Sendable {
    public let name: String
    public let fullName: String
    public let isCask: Bool
    public let installedVersion: String
    public var latestVersion: String
    public var outdated: Bool
    public let pinned: Bool
    public let desc: String
    public let homepage: String
    public let dependencies: [String]
    public let installedOnRequest: Bool
    public let autoUpdates: Bool
    public let deprecated: Bool
    public let deprecationReason: String
    public let caveats: String
    public let appPaths: [String]
    public let installedAt: Date?
    /// All installed versions reported by Homebrew (formulae may have several kegs).
    public let installedVersions: [String]
    /// Cask `depends_on.cask` entries.
    public let caskDependencies: [String]
    /// Paths that `brew uninstall --zap` would remove for a cask.
    public let zapPaths: [String]

    public var id: String { (isCask ? "cask:" : "formula:") + name }
    public var isOutdated: Bool { outdated }
    public var displayAppPath: String? { appPaths.first }

    public init(
        name: String,
        fullName: String? = nil,
        isCask: Bool,
        installedVersion: String,
        latestVersion: String,
        outdated: Bool = false,
        pinned: Bool = false,
        desc: String = "",
        homepage: String = "",
        dependencies: [String] = [],
        installedOnRequest: Bool = false,
        autoUpdates: Bool = false,
        deprecated: Bool = false,
        deprecationReason: String = "",
        caveats: String = "",
        appPaths: [String] = [],
        installedAt: Date? = nil,
        installedVersions: [String] = [],
        caskDependencies: [String] = [],
        zapPaths: [String] = []
    ) {
        self.name = name
        self.fullName = fullName ?? name
        self.isCask = isCask
        self.installedVersion = installedVersion
        self.latestVersion = latestVersion
        self.outdated = outdated
        self.pinned = pinned
        self.desc = desc
        self.homepage = homepage
        self.dependencies = dependencies
        self.installedOnRequest = installedOnRequest
        self.autoUpdates = autoUpdates
        self.deprecated = deprecated
        self.deprecationReason = deprecationReason
        self.caveats = caveats
        self.appPaths = appPaths
        self.installedAt = installedAt
        self.installedVersions = installedVersions.isEmpty ? [installedVersion] : installedVersions
        self.caskDependencies = caskDependencies
        self.zapPaths = zapPaths
    }
}

// MARK: - Outdated

public struct OutdatedItem: Identifiable, Hashable, Codable, Sendable {
    public let name: String
    public let installedVersion: String
    public let currentVersion: String
    public let pinned: Bool
    public let isCask: Bool

    public var id: String { (isCask ? "cask:" : "formula:") + name }

    public init(name: String, installedVersion: String, currentVersion: String, pinned: Bool = false, isCask: Bool) {
        self.name = name
        self.installedVersion = installedVersion
        self.currentVersion = currentVersion
        self.pinned = pinned
        self.isCask = isCask
    }
}

public struct OutdatedReport: Codable, Sendable, Equatable {
    public var formulae: [OutdatedItem]
    public var casks: [OutdatedItem]

    public static let empty = OutdatedReport(formulae: [], casks: [])

    public var all: [OutdatedItem] { formulae + casks }
    public var count: Int { formulae.count + casks.count }
    public var isEmpty: Bool { formulae.isEmpty && casks.isEmpty }

    public init(formulae: [OutdatedItem], casks: [OutdatedItem]) {
        self.formulae = formulae
        self.casks = casks
    }
}

// MARK: - Services

public struct BrewServiceItem: Identifiable, Hashable, Sendable {
    public let name: String
    public let status: String
    public let user: String
    public let file: String
    public let exitCode: Int?

    public var id: String { name }

    public var isRunning: Bool { status == "started" || status == "scheduled" }

    public init(name: String, status: String, user: String = "", file: String = "", exitCode: Int? = nil) {
        self.name = name
        self.status = status
        self.user = user
        self.file = file
        self.exitCode = exitCode
    }
}

// MARK: - Taps

public struct BrewTap: Identifiable, Hashable, Sendable {
    public let name: String
    public let remote: String
    public let formulaCount: Int
    public let caskCount: Int
    public let trusted: Bool?
    public let official: Bool

    public var id: String { name }
    public var isThirdParty: Bool { !official }

    public init(name: String, remote: String = "", formulaCount: Int = 0, caskCount: Int = 0, trusted: Bool? = nil, official: Bool = false) {
        self.name = name
        self.remote = remote
        self.formulaCount = formulaCount
        self.caskCount = caskCount
        self.trusted = trusted
        self.official = official
    }
}

// MARK: - Brewfile / Snapshots

public enum BrewfileEntryStatus: String, Sendable {
    case installed
    case missing
    case unknown
}

public struct BrewfileEntry: Identifiable, Hashable, Sendable {
    public let kind: String
    public let name: String
    public let masID: String?
    public var status: BrewfileEntryStatus

    public var id: String { kind + ":" + name + ":" + (masID ?? "") }

    public var kindLabel: String {
        switch kind {
        case "tap": return "Tap"
        case "brew": return "Formula"
        case "cask": return "Cask"
        case "mas": return "Mac App Store"
        default: return kind
        }
    }

    public init(kind: String, name: String, masID: String? = nil, status: BrewfileEntryStatus = .unknown) {
        self.kind = kind
        self.name = name
        self.masID = masID
        self.status = status
    }
}

public struct BrewfilePreview: Sendable {
    public let path: String
    public var entries: [BrewfileEntry]
    public let otherLines: [String]

    public var missingCount: Int { entries.filter { $0.status == .missing }.count }
    public var installedCount: Int { entries.filter { $0.status == .installed }.count }

    public init(path: String, entries: [BrewfileEntry], otherLines: [String]) {
        self.path = path
        self.entries = entries
        self.otherLines = otherLines
    }
}

public struct BrewSnapshot: Identifiable, Hashable, Sendable {
    public let fileName: String
    public let label: String
    public let createdAt: Date
    public let size: Int64
    public let fileURL: URL

    public var id: String { fileName }

    public init(fileName: String, label: String, createdAt: Date, size: Int64, fileURL: URL) {
        self.fileName = fileName
        self.label = label
        self.createdAt = createdAt
        self.size = size
        self.fileURL = fileURL
    }
}

// MARK: - Remote info (discover)

public struct RemotePackageInfo: Sendable, Equatable {
    public let name: String
    public let desc: String
    public let homepage: String
    public let version: String
    public let caveats: String
    public let dependencies: [String]
    public let caskDependencies: [String]
    public let deprecated: Bool
    public let deprecationReason: String
    public let isCask: Bool
    public let autoUpdates: Bool
    public let isInstalled: Bool

    public init(
        name: String,
        desc: String = "",
        homepage: String = "",
        version: String = "",
        caveats: String = "",
        dependencies: [String] = [],
        caskDependencies: [String] = [],
        deprecated: Bool = false,
        deprecationReason: String = "",
        isCask: Bool,
        autoUpdates: Bool = false,
        isInstalled: Bool = false
    ) {
        self.name = name
        self.desc = desc
        self.homepage = homepage
        self.version = version
        self.caveats = caveats
        self.dependencies = dependencies
        self.caskDependencies = caskDependencies
        self.deprecated = deprecated
        self.deprecationReason = deprecationReason
        self.isCask = isCask
        self.autoUpdates = autoUpdates
        self.isInstalled = isInstalled
    }
}

// MARK: - Trending

public struct TrendingPackage: Identifiable, Hashable, Codable, Sendable {
    public let rank: Int
    public let name: String
    public let count: Int
    public let percent: Double
    public let isCask: Bool

    public var id: String { (isCask ? "cask:" : "formula:") + name }

    public init(rank: Int, name: String, count: Int, percent: Double, isCask: Bool) {
        self.rank = rank
        self.name = name
        self.count = count
        self.percent = percent
        self.isCask = isCask
    }
}

public struct PackageSummary: Hashable, Codable, Sendable {
    public let name: String
    public let desc: String
    public let version: String
    public let homepage: String
    public let installs30d: Int

    public init(name: String, desc: String = "", version: String = "", homepage: String = "", installs30d: Int = 0) {
        self.name = name
        self.desc = desc
        self.version = version
        self.homepage = homepage
        self.installs30d = installs30d
    }
}
