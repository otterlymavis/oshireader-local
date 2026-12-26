import XCTest
@testable import OshiReader

final class WidgetFeedCacheTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func request(profileID: UUID = UUID(), term: WatchTerm = WatchTerm(keyword: "Oshi"),
                         platforms: [String] = ["news"], hidden: Set<String> = []) -> WidgetFeedRequest {
        WidgetFeedRequest(profileID: profileID, term: term, platforms: platforms, hiddenItemKeys: hidden)
    }

    private func item(id: String, date: Date) -> FeedItem {
        FeedItem(id: id, platform: "news", url: "https://example.com/\(id)", title: "Oshi news",
                 content_text: nil, author: nil, thumbnail_url: nil, media_type: "article",
                 published_at: iso8601String(from: date), watch_term_keyword: "Oshi",
                 fetched_at: iso8601String(from: date))
    }

    func testCacheRejectsDifferentProfileAndChangedSourceOrHiddenChoices() throws {
        let original = request()
        let cache = WidgetFeedCache(request: original, items: [item(id: "news:1", date: Date())], refreshedAt: Date())
        WidgetFeedCacheStore.write(cache, directory: directory)
        XCTAssertEqual(WidgetFeedCacheStore.read(for: original, directory: directory)?.items, cache.items)
        XCTAssertNil(WidgetFeedCacheStore.read(for: request(term: original.term), directory: directory))
        XCTAssertNil(WidgetFeedCacheStore.read(for: request(profileID: original.profileID, term: original.term,
                                                         platforms: ["youtube"]), directory: directory))
        XCTAssertNil(WidgetFeedCacheStore.read(for: request(profileID: original.profileID, term: original.term,
                                                         hidden: ["news:1::Oshi"]), directory: directory))
        var renamed = original.term
        renamed.keyword = "Another Oshi"
        XCTAssertNil(WidgetFeedCacheStore.read(for: request(profileID: original.profileID, term: renamed), directory: directory))
    }

    func testOldSnapshotStillDecodesWithoutRefreshRequests() throws {
        let json = #"{"terms":[{"id":"one","keyword":"Oshi"}],"itemsByTermID":{},"updatedAt":0}"#
        let snapshot = try JSONDecoder().decode(WidgetSnapshot.self, from: Data(json.utf8))
        XCTAssertNil(snapshot.refreshRequests)
        XCTAssertEqual(snapshot.terms.first?.keyword, "Oshi")
    }

    func testConcurrentWidgetWritesKeepEveryDiscoveryAndNewestRefreshTime() throws {
        let input = request()
        let now = Date()
        DispatchQueue.concurrentPerform(iterations: 8) { index in
            WidgetFeedCacheStore.write(WidgetFeedCache(
                request: input,
                items: [item(id: "news:\(index)", date: now.addingTimeInterval(Double(index)))],
                refreshedAt: now.addingTimeInterval(Double(index))
            ), directory: directory)
        }
        let cached = try XCTUnwrap(WidgetFeedCacheStore.read(for: input, directory: directory))
        XCTAssertEqual(cached.items.count, 8)
        XCTAssertEqual(cached.refreshedAt.timeIntervalSince1970, now.addingTimeInterval(7).timeIntervalSince1970, accuracy: 0.001)
    }

    func testMergeRetainsSavedItemsAndShowsNewestFirstWithoutDuplicates() {
        let old = item(id: "news:old", date: Date(timeIntervalSince1970: 100))
        let new = item(id: "news:new", date: Date(timeIntervalSince1970: 200))
        let items = WidgetFeedCache.mergedItems([old], [new, old])
        XCTAssertEqual(items.map(\.id), [new.id, old.id])
        XCTAssertEqual(WidgetFeedCache.mergedItems(items, [], limit: 1), [new])
    }

    func testPruneDeletesOnlyThatProfilesUnlistedKeywords() {
        let profile = UUID()
        let kept = request(profileID: profile, term: WatchTerm(id: "kept", keyword: "A"))
        let gone = request(profileID: profile, term: WatchTerm(id: "gone", keyword: "B"))
        let other = request(term: WatchTerm(id: "gone", keyword: "B"))
        for request in [kept, gone, other] {
            WidgetFeedCacheStore.write(WidgetFeedCache(request: request, items: [], refreshedAt: Date()), directory: directory)
        }
        WidgetFeedCacheStore.prune(profileID: profile, keepingTermIDs: ["kept"], directory: directory)
        XCTAssertNotNil(WidgetFeedCacheStore.read(for: kept, directory: directory))
        XCTAssertNil(WidgetFeedCacheStore.read(for: gone, directory: directory))
        XCTAssertNotNil(WidgetFeedCacheStore.read(for: other, directory: directory))
        WidgetFeedCacheStore.prune(profileID: profile, keepingTermIDs: [], directory: directory)
        XCTAssertNil(WidgetFeedCacheStore.read(for: kept, directory: directory))
    }

    @MainActor
    func testFullFeedKeepsNewerPostsAndRequestsCarryOnlyTheirOwnHiddenKeys() throws {
        let db = LocalDB.shared
        let saved = (db.terms, db.feedItems, db.hiddenItems, db.subscribedPlatforms)
        defer {
            db.terms = saved.0
            db.feedItems = saved.1
            db.hiddenItems = saved.2
            db.setSubscribedPlatforms(platforms: saved.3)
        }
        db.setSubscribedPlatforms(platforms: ["news"])
        db.terms = [WatchTerm(id: "one", keyword: "Oshi"), WatchTerm(id: "two", keyword: "My::Oshi")]
        db.hiddenItems = ["news:h1::Oshi", "news:h2::My::Oshi", "news:h3::Gone"]
        let requests = db.widgetFeedRequests()
        XCTAssertEqual(requests.last?.hiddenItemKeys, ["news:h2::My::Oshi"])
        XCTAssertEqual(requests.first?.hiddenItemKeys, ["news:h1::Oshi", "news:h2::My::Oshi"], "Ambiguous keys go to both")

        let now = Date()
        db.feedItems = (0..<600).map { item(id: "news:\($0)", date: now.addingTimeInterval(Double(-$0) * 60)) }
        let before = db.feedItems
        WidgetFeedCacheStore.write(WidgetFeedCache(
            request: try XCTUnwrap(requests.first),
            items: [item(id: "news:old", date: now.addingTimeInterval(-90 * 24 * 3600))], refreshedAt: now
        ), directory: directory)
        db.importWidgetFeedItems(directory: directory)
        XCTAssertEqual(db.feedItems, before)
    }

    @MainActor
    func testWidgetDiscoveriesEnterAppFeedOnceAndChangedSourcesRejectCache() throws {
        let db = LocalDB.shared
        let oldTerms = db.terms
        let oldFeed = db.feedItems
        let oldHidden = db.hiddenItems
        let oldPlatforms = db.subscribedPlatforms
        defer {
            db.terms = oldTerms
            db.feedItems = oldFeed
            db.hiddenItems = oldHidden
            db.setSubscribedPlatforms(platforms: oldPlatforms)
        }
        db.terms = [WatchTerm(keyword: "Oshi")]
        db.feedItems = []
        db.hiddenItems = []
        db.setSubscribedPlatforms(platforms: ["news"])
        let request = try XCTUnwrap(db.widgetFeedRequests().first)
        let new = item(id: "news:widget", date: Date())
        WidgetFeedCacheStore.write(WidgetFeedCache(request: request, items: [new], refreshedAt: Date()), directory: directory)
        XCTAssertEqual(db.importWidgetFeedItems(directory: directory), 1)
        XCTAssertEqual(db.queryFeed(keyword: "Oshi", days: 0).map(\.id), [new.id])
        XCTAssertEqual(db.importWidgetFeedItems(directory: directory), 0)
        let enriched = new.with(title: "Oshi full headline", content_text: "Full article body",
                                fetched_at: iso8601String(from: Date().addingTimeInterval(60)),
                                source: "host_refresh")
        db.feedItems = [enriched]
        XCTAssertEqual(db.importWidgetFeedItems(directory: directory), 0)
        XCTAssertEqual(db.feedItems, [enriched], "An older widget cache must not overwrite newer host metadata")
        db.feedItems = []
        db.setSubscribedPlatforms(platforms: ["youtube"])
        XCTAssertEqual(db.importWidgetFeedItems(directory: directory), 0)
        XCTAssertTrue(db.feedItems.isEmpty)
    }
}
