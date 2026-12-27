import Foundation

/// Pure state machine for the Discover › Trending leaderboard.
///
/// SwiftUI cancels the `.task(id:)` of the previous selection when the user
/// switches period / metric / cask quickly. The old implementation guarded
/// with a shared `trendingLoading` flag and kept the previous rows, which
/// caused two bugs: switching while a load was in flight could leave the
/// screen stuck on "no data" forever, and stale rows were rendered under the
/// new caption. This state machine binds rows to the key they were loaded
/// for, ignores results for keys that are no longer active, and shows a
/// loading state whenever the requested key has no matching data yet.
public struct TrendingState: Equatable, Sendable {
    public enum ViewState: Equatable, Sendable {
        case loading
        case failed(String)
        case empty
        case loaded(key: String, items: [TrendingPackage])
    }

    public private(set) var loadedKey: String?
    public private(set) var items: [TrendingPackage] = []
    public private(set) var loadingKey: String?
    public private(set) var failedKey: String?
    public private(set) var errorMessage: String?

    public init() {}

    /// What the UI should render for the currently requested `key`.
    public func view(for key: String) -> ViewState {
        if loadingKey == key { return .loading }
        if failedKey == key { return .failed(errorMessage ?? "") }
        if loadedKey == key {
            return items.isEmpty ? .empty : .loaded(key: key, items: items)
        }
        // The key changed and its data has not arrived yet: never show rows
        // that belong to a different key under the new caption.
        return .loading
    }

    /// Whether a new request for `key` should be started. Requests for a key
    /// that is already loaded (unless forced) or already in flight are skipped;
    /// a previously failed key is retried.
    public func shouldStart(key: String, force: Bool) -> Bool {
        if loadingKey == key { return false }
        if !force, loadedKey == key { return false }
        return true
    }

    /// Marks `key` as the request in flight. A pending failure for the same
    /// key is cleared so the UI shows loading instead of the stale error.
    public mutating func begin(key: String) {
        loadingKey = key
        if failedKey == key {
            failedKey = nil
            errorMessage = nil
        }
    }

    /// Applies a successful result. Returns `false` (and changes nothing) when
    /// `key` is no longer the request in flight — e.g. a cancelled or
    /// superseded task finishing late.
    @discardableResult
    public mutating func finish(key: String, items: [TrendingPackage]) -> Bool {
        guard loadingKey == key else { return false }
        loadingKey = nil
        loadedKey = key
        self.items = items
        failedKey = nil
        errorMessage = nil
        return true
    }

    /// Applies a failure for the active request. Late failures for a
    /// superseded key are ignored.
    @discardableResult
    public mutating func fail(key: String, message: String) -> Bool {
        guard loadingKey == key else { return false }
        loadingKey = nil
        failedKey = key
        errorMessage = message
        if loadedKey == key {
            loadedKey = nil
            items = []
        }
        return true
    }

    /// Clears the in-flight marker when a task is cancelled. Data loaded for
    /// another key is kept but will not be shown for the current key.
    public mutating func cancel(key: String) {
        if loadingKey == key { loadingKey = nil }
    }
}

/// Pure state machine for Discover › Catalog search. Results are bound to
/// the query/cask key they were produced for; switching the keyword clears the
/// previous hits immediately and a late response for an old key is ignored.
public struct CatalogSearchState: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        case pending(key: String)
        case searching(key: String)
        case finished(key: String, results: [String])
        case failed(key: String, message: String)
    }

    public enum Display: Equatable, Sendable {
        case idle
        case loading
        case results([String])
        case empty(key: String)
        case failed(String)
    }

    public private(set) var phase: Phase = .idle

    public init() {}

    public var isSearching: Bool {
        switch phase {
        case .pending, .searching: return true
        default: return false
        }
    }

    /// Whether the results for `key` are settled (success or failure).
    public func isSettled(for key: String) -> Bool {
        switch phase {
        case .finished(let k, _), .failed(let k, _): return k == key
        default: return false
        }
    }

    /// Called when the query changes. With `debounce` the state waits before
    /// the request starts; old results are dropped right away in both cases.
    public mutating func schedule(key: String, debounce: Bool) {
        phase = debounce ? .pending(key: key) : .searching(key: key)
    }

    public mutating func beginSearch(key: String) {
        phase = .searching(key: key)
    }

    @discardableResult
    public mutating func finish(key: String, results: [String]) -> Bool {
        guard case .searching(let active) = phase, active == key else { return false }
        phase = .finished(key: key, results: results)
        return true
    }

    @discardableResult
    public mutating func fail(key: String, message: String) -> Bool {
        guard case .searching(let active) = phase, active == key else { return false }
        phase = .failed(key: key, message: message)
        return true
    }

    /// Clears the result list for the current key while summaries are fetched
    /// or the search is retried.
    public mutating func reset() {
        phase = .idle
    }

    public func display(for key: String) -> Display {
        switch phase {
        case .idle:
            return .idle
        case .pending(let k), .searching(let k):
            return k == key ? .loading : .loading
        case .finished(let k, let results):
            guard k == key else { return .loading }
            return results.isEmpty ? .empty(key: k) : .results(results)
        case .failed(let k, let message):
            guard k == key else { return .loading }
            return .failed(message)
        }
    }
}
