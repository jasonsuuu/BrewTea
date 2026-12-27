import XCTest
@testable import BrewTeaCore

final class TrendingStateTests: XCTestCase {
    private func items(_ name: String, count: Int = 1) -> [TrendingPackage] {
        [TrendingPackage(rank: 1, name: name, count: count, percent: 10, isCask: false)]
    }

    func testFreshStateShowsLoadingForAnyKey() {
        let state = TrendingState()
        XCTAssertEqual(state.view(for: "a"), .loading)
        XCTAssertTrue(state.shouldStart(key: "a", force: false))
    }

    func testFinishBindsItemsToKey() {
        var state = TrendingState()
        state.begin(key: "30d")
        XCTAssertEqual(state.view(for: "30d"), .loading)
        XCTAssertTrue(state.finish(key: "30d", items: items("wget")))
        XCTAssertEqual(state.view(for: "30d"), .loaded(key: "30d", items: items("wget")))
        // A different key never renders data loaded for another key.
        XCTAssertEqual(state.view(for: "90d"), .loading)
        XCTAssertTrue(state.shouldStart(key: "90d", force: false))
    }

    func testLateResultForSupersededKeyIsIgnored() {
        var state = TrendingState()
        state.begin(key: "30d")
        // User switches to 90d while 30d is still in flight.
        state.begin(key: "90d")
        XCTAssertFalse(state.finish(key: "30d", items: items("stale")))
        XCTAssertEqual(state.view(for: "90d"), .loading)
        XCTAssertNil(state.loadedKey)
        XCTAssertTrue(state.finish(key: "90d", items: items("gh", count: 1_096_578)))
        XCTAssertEqual(state.view(for: "90d"), .loaded(key: "90d", items: items("gh", count: 1_096_578)))
    }

    func testCancellationClearsLoadingAndAllowsRetry() {
        var state = TrendingState()
        state.begin(key: "30d")
        state.cancel(key: "30d")
        XCTAssertNil(state.loadingKey)
        XCTAssertEqual(state.view(for: "30d"), .loading)
        XCTAssertTrue(state.shouldStart(key: "30d", force: false))
        state.begin(key: "30d")
        XCTAssertTrue(state.finish(key: "30d", items: []))
        XCTAssertEqual(state.view(for: "30d"), .empty)
        // Empty result still counts as loaded; explicit force is required.
        XCTAssertFalse(state.shouldStart(key: "30d", force: false))
        XCTAssertTrue(state.shouldStart(key: "30d", force: true))
    }

    func testCancelOfOldKeyDoesNotClearNewRequest() {
        var state = TrendingState()
        state.begin(key: "30d")
        state.begin(key: "90d")
        state.cancel(key: "30d")
        XCTAssertEqual(state.loadingKey, "90d")
        XCTAssertEqual(state.view(for: "90d"), .loading)
    }

    func testAlreadyLoadingKeyIsNotStartedTwice() {
        var state = TrendingState()
        state.begin(key: "a")
        XCTAssertFalse(state.shouldStart(key: "a", force: false))
        XCTAssertFalse(state.shouldStart(key: "a", force: true))
    }

    func testFailureOnlyAppliesToActiveKeyAndCanBeRetried() {
        var state = TrendingState()
        state.begin(key: "a")
        state.begin(key: "b")
        XCTAssertFalse(state.fail(key: "a", message: "stale failure"))
        XCTAssertEqual(state.loadingKey, "b")
        XCTAssertTrue(state.fail(key: "b", message: "offline"))
        XCTAssertEqual(state.view(for: "b"), .failed("offline"))
        XCTAssertEqual(state.view(for: "a"), .loading)
        XCTAssertTrue(state.shouldStart(key: "b", force: false))
        state.begin(key: "b")
        XCTAssertEqual(state.view(for: "b"), .loading)
        XCTAssertTrue(state.finish(key: "b", items: items("ok")))
        XCTAssertEqual(state.view(for: "b"), .loaded(key: "b", items: items("ok")))
    }

    // MARK: Search

    func testSearchClearsStaleResultsWhileNewKeyIsPending() {
        var state = CatalogSearchState()
        state.schedule(key: "git|false", debounce: true)
        state.beginSearch(key: "git|false")
        XCTAssertTrue(state.isSearching)
        XCTAssertTrue(state.finish(key: "git|false", results: ["git", "github"]))
        XCTAssertEqual(state.display(for: "git|false"), .results(["git", "github"]))

        // New keyword: old hits must not show under the new query.
        state.schedule(key: "node|false", debounce: true)
        XCTAssertEqual(state.display(for: "node|false"), .loading)
        XCTAssertTrue(state.isSearching)
        XCTAssertFalse(state.isSettled(for: "node|false"))
        // And a late answer for the old key is ignored.
        XCTAssertFalse(state.finish(key: "git|false", results: ["git"]))
        XCTAssertEqual(state.display(for: "node|false"), .loading)
    }

    func testSearchEmptyResultIsBoundToKey() {
        var state = CatalogSearchState()
        state.schedule(key: "zzz|false", debounce: false)
        XCTAssertTrue(state.finish(key: "zzz|false", results: []))
        XCTAssertEqual(state.display(for: "zzz|false"), .empty(key: "zzz|false"))
        XCTAssertTrue(state.isSettled(for: "zzz|false"))
        XCTAssertEqual(state.display(for: "other|false"), .loading)
        state.reset()
        XCTAssertEqual(state.display(for: "zzz|false"), .idle)
    }

    func testSearchFailureIsBoundToKey() {
        var state = CatalogSearchState()
        state.schedule(key: "a|false", debounce: false)
        state.beginSearch(key: "a|false")
        XCTAssertTrue(state.fail(key: "a|false", message: "boom"))
        XCTAssertEqual(state.display(for: "a|false"), .failed("boom"))
        XCTAssertEqual(state.display(for: "b|false"), .loading)
        XCTAssertFalse(state.isSearching)
        // Late success after a failure for the same key is ignored.
        XCTAssertFalse(state.finish(key: "a|false", results: ["x"]))
    }
}
