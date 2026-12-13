import XCTest
import SwiftUI
import UIKit
import UserNotifications
@testable import OshiReader

final class FeedMergingTests: XCTestCase {

    private var db: LocalDB!

    override func setUpWithError() throws {
        try super.setUpWithError()
        db = LocalDB.shared
        db.terms.removeAll()
        db.feedItems.removeAll()
        db.savedPages.removeAll()
        db.customUrls.removeAll()
        db.amebloBlogs.removeAll()
        db.hiddenItems.removeAll()
        db.compositions.removeAll()
        db.setSubscribedPlatforms(platforms: ["news", "tver", "youtube", "yahoonews", "custom"])

        // NotificationManager persists its notification queue, spacing anchor,
        // and item ledgers into `.standard`. Reset them so a test
        // that builds a manager on the default store can't inherit another
        // test's staggered-delivery state or have its items look "already
        // notified" because an earlier test reused the same term/item ids.
        let profileID = LocalProfileStore.shared.currentProfileIDThreadSafe
        for key in [
            "individual_notification_queue",
            "individual_notification_last_delivery",
            "notified_item_ledger",
            "rolling_notification_summaries",
            "notification_delivery_grouped_by_keyword",
        ] {
            UserDefaults.standard.removeObject(forKey: LocalProfileStore.defaultsKey(key, profileID: profileID))
        }
        // Most existing fixtures explicitly exercise individual delivery.
        // Rolling-summary fixtures opt in separately below.
        NotificationDeliverySettings(groupedByKeyword: false).save()
    }

    override func tearDownWithError() throws {
        db = nil
        try super.tearDownWithError()
    }

    @MainActor
    func testMergeSearchFallbackItemsAreDroppedByPrefixOnly() throws {
        let nowString = ISO8601DateFormatter().string(from: Date())
        let fallbackItem = FeedItem(
            id: "search:fallback",
            platform: "news",
            url: "https://example.com/search",
            title: "search: result",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "article",
            published_at: nowString,
            watch_term_keyword: "Oshi",
            fetched_at: nowString
        )
        let legitimateItem = FeedItem(
            id: "news:how-to-search:guide",
            platform: "news",
            url: "https://example.com/how-to-search-guide",
            title: "Oshi guide: search: advanced tips",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "article",
            published_at: nowString,
            watch_term_keyword: "Oshi",
            fetched_at: nowString
        )

        XCTAssertEqual(db.mergeItems(newItems: [fallbackItem]), 0)
        XCTAssertTrue(db.feedItems.isEmpty)

        XCTAssertEqual(db.mergeItems(newItems: [legitimateItem]), 1)
        XCTAssertEqual(db.queryFeed(keyword: nil, days: 0).map(\.id), [legitimateItem.id])
    }

    @MainActor
    func testFeedItemsMerge() throws {
        let nowString = ISO8601DateFormatter().string(from: Date())
        let item1 = FeedItem(
            id: "youtube:123",
            platform: "youtube",
            url: "https://youtube.com/watch?v=123",
            title: "Oshi Concert",
            content_text: "Oshi sings wonderfully",
            author: "Oshi Channel",
            thumbnail_url: nil,
            media_type: "video",
            published_at: nowString,
            watch_term_keyword: "Oshi",
            fetched_at: nowString,
            source: "youtube_scrape"
        )
        
        // Duplicate item with shorter title
        let item1Duplicate = FeedItem(
            id: "youtube:123",
            platform: "youtube",
            url: "https://youtube.com/watch?v=123",
            title: "Oshi",
            content_text: "Oshi sings wonderfully",
            author: "Oshi Channel",
            thumbnail_url: nil,
            media_type: "video",
            published_at: nowString,
            watch_term_keyword: "Oshi",
            fetched_at: nowString,
            source: "youtube_scrape"
        )
        
        let item2 = FeedItem(
            id: "tver:456",
            platform: "tver",
            url: "https://tver.jp/episodes/456",
            title: "Oshi Drama",
            content_text: "Oshi acts nicely",
            author: "Drama Channel",
            thumbnail_url: nil,
            media_type: "video",
            published_at: nowString,
            watch_term_keyword: "Oshi",
            fetched_at: nowString
        )
        
        // Merge item1
        let added1 = db.mergeItems(newItems: [item1])
        XCTAssertEqual(added1, 1)
        XCTAssertEqual(db.feedItems.count, 1)
        XCTAssertEqual(db.feedItems.first?.title, "Oshi Concert")
        
        // Merge duplicate - title should NOT be shortened because original title is longer and better
        let addedDup = db.mergeItems(newItems: [item1Duplicate])
        XCTAssertEqual(addedDup, 0) // No new item added
        XCTAssertEqual(db.feedItems.count, 1)
        XCTAssertEqual(db.feedItems.first?.title, "Oshi Concert")
        
        // Merge item2
        let added2 = db.mergeItems(newItems: [item2])
        XCTAssertEqual(added2, 1)
        XCTAssertEqual(db.feedItems.count, 2)
    }

    @MainActor
    func testMergeItemsBackfillsMissingTitleWithoutForceUnwrap() throws {
        let nowString = ISO8601DateFormatter().string(from: Date())
        let original = FeedItem(
            id: "youtube:nil-title",
            platform: "youtube",
            url: "https://youtube.com/watch?v=nil-title",
            title: nil,
            content_text: "Initial content",
            author: nil,
            thumbnail_url: nil,
            media_type: "video",
            published_at: nowString,
            watch_term_keyword: "Oshi",
            fetched_at: nowString,
            source: "youtube_scrape"
        )
        let updated = FeedItem(
            id: original.id,
            platform: original.platform,
            url: original.url,
            title: "Recovered video title",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: original.media_type,
            published_at: nowString,
            watch_term_keyword: original.watch_term_keyword,
            fetched_at: nowString,
            source: "youtube_scrape"
        )

        XCTAssertEqual(db.mergeItems(newItems: [original]), 1)
        XCTAssertEqual(db.mergeItems(newItems: [updated]), 0)

        XCTAssertEqual(db.feedItems.first?.title, "Recovered video title")
    }

    @MainActor
    func testMergeRefreshesExistingArticlePublishedDateForCurrentFeed() throws {
        let formatter = ISO8601DateFormatter()
        let oldDate = formatter.string(from: Date().addingTimeInterval(-45 * 86400))
        let newDate = formatter.string(from: Date())
        let original = FeedItem(
            id: "news:updated-article",
            platform: "news",
            url: "https://example.com/updated-article",
            title: "Oshi old article",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "article",
            published_at: oldDate,
            watch_term_keyword: "Oshi",
            fetched_at: oldDate,
            source: "google_news"
        )
        let refreshed = FeedItem(
            id: original.id,
            platform: original.platform,
            url: original.url,
            title: "Oshi updated article with fresh details",
            content_text: "Fresh source summary",
            author: nil,
            thumbnail_url: nil,
            media_type: original.media_type,
            published_at: newDate,
            watch_term_keyword: original.watch_term_keyword,
            fetched_at: newDate,
            source: "google_news"
        )

        db.setSubscribedPlatforms(platforms: ["news"])
        XCTAssertEqual(db.mergeItems(newItems: [original]), 1)
        XCTAssertTrue(db.queryFeed(keyword: "Oshi", days: 30).isEmpty)

        XCTAssertEqual(db.mergeItems(newItems: [refreshed]), 0)

        XCTAssertEqual(db.feedItems.first?.published_at, newDate)
        XCTAssertEqual(db.queryFeed(keyword: "Oshi", days: 30).map(\.id), [original.id])
    }

    @MainActor
    func testBatchedMergeMatchesSingleMergeSemantics() throws {
        let now = ISO8601DateFormatter().string(from: Date())
        let first = FeedItem(
            id: "batch:first", platform: "news", url: "https://example.com/first",
            title: "First", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: now, watch_term_keyword: "Batch", fetched_at: now
        )
        let second = FeedItem(
            id: "batch:second", platform: "news", url: "https://example.com/second",
            title: "Second", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: now, watch_term_keyword: "Batch", fetched_at: now
        )

        let added = db.mergeItemsBatched(newItemsBatches: [[first], [second]])
        XCTAssertEqual(added, 2)
        XCTAssertEqual(Set(db.feedItems.map(\.id)), Set([first.id, second.id]))
    }

    @MainActor
    func testMergePreservesNewlyAddedItemThroughFeedCap() throws {
        let formatter = ISO8601DateFormatter()
        let baseDate = Date(timeIntervalSince1970: 1_800_000_000)
        db.feedItems = (0..<600).map { index in
            FeedItem(
                id: "existing:\(index)",
                platform: "news",
                url: "https://example.com/existing/\(index)",
                title: "Existing \(index)",
                content_text: nil,
                author: nil,
                thumbnail_url: nil,
                media_type: "article",
                published_at: formatter.string(from: baseDate.addingTimeInterval(TimeInterval(-index))),
                watch_term_keyword: "Cap Oshi",
                fetched_at: formatter.string(from: baseDate)
            )
        }
        let evictedExistingID = "existing:599"
        let incoming = FeedItem(
            id: "incoming:older",
            platform: "news",
            url: "https://example.com/incoming/older",
            title: "Older incoming",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "article",
            published_at: formatter.string(from: baseDate.addingTimeInterval(-10_000)),
            watch_term_keyword: "Cap Oshi",
            fetched_at: formatter.string(from: baseDate)
        )

        XCTAssertEqual(db.mergeItems(newItems: [incoming]), 1)

        XCTAssertEqual(db.feedItems.count, 600)
        XCTAssertTrue(db.feedItems.contains { $0.id == incoming.id })
        XCTAssertFalse(db.feedItems.contains { $0.id == evictedExistingID })
    }

    @MainActor
    func testLegacyYouTubeFallbackPolicyIdentifiesOldCacheRows() {
        let now = ISO8601DateFormatter().string(from: Date())
        let unmarkedYouTube = FeedItem(
            id: "youtube:legacy",
            platform: "youtube",
            url: "https://youtube.com/watch?v=legacy",
            title: "Legacy",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "video",
            published_at: now,
            watch_term_keyword: "Legacy Oshi",
            fetched_at: now
        )
        let googleNewsYouTube = FeedItem(
            id: "youtube:gnews:legacy",
            platform: "youtube",
            url: "https://news.google.com/rss/articles/legacy",
            title: "Legacy Google News",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "video",
            published_at: now,
            watch_term_keyword: "Legacy Oshi",
            fetched_at: now,
            source: "google_news"
        )
        let paddedGoogleNewsYouTube = FeedItem(
            id: "youtube:padded-source",
            platform: "youtube",
            url: "https://youtube.com/watch?v=padded",
            title: "Padded source",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "video",
            published_at: now,
            watch_term_keyword: "Legacy Oshi",
            fetched_at: now,
            source: " Google_News "
        )
        let currentYouTube = FeedItem(
            id: "youtube:current",
            platform: "youtube",
            url: "https://youtube.com/watch?v=current",
            title: "Current",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "video",
            published_at: now,
            watch_term_keyword: "Legacy Oshi",
            fetched_at: now,
            source: "youtube_scrape"
        )

        XCTAssertTrue(FeedItemPolicy.shouldPruneLegacyYouTubeItem(unmarkedYouTube))
        XCTAssertTrue(FeedItemPolicy.shouldPruneLegacyYouTubeItem(googleNewsYouTube))
        XCTAssertTrue(FeedItemPolicy.shouldPruneLegacyYouTubeItem(paddedGoogleNewsYouTube))
        XCTAssertFalse(FeedItemPolicy.shouldPruneLegacyYouTubeItem(currentYouTube))
    }

    @MainActor
    func testMergeItemsDropsLegacyYouTubeRowsButKeepsCurrentScrapeRows() {
        let now = ISO8601DateFormatter().string(from: Date())
        db.setSubscribedPlatforms(platforms: ["youtube"])
        db.feedItems = [
            FeedItem(
                id: "youtube:cached-legacy",
                platform: "youtube",
                url: "https://youtube.com/watch?v=cached-legacy",
                title: "Cached legacy",
                content_text: nil,
                author: nil,
                thumbnail_url: nil,
                media_type: "video",
                published_at: now,
                watch_term_keyword: "YouTube Oshi",
                fetched_at: now
            )
        ]
        let incomingLegacy = FeedItem(
            id: "youtube:gnews:incoming",
            platform: "youtube",
            url: "https://news.google.com/rss/articles/incoming",
            title: "Incoming legacy",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "video",
            published_at: now,
            watch_term_keyword: "YouTube Oshi",
            fetched_at: now,
            source: "google_news"
        )
        let current = FeedItem(
            id: "youtube:current",
            platform: "youtube",
            url: "https://youtube.com/watch?v=current",
            title: "Current",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "video",
            published_at: now,
            watch_term_keyword: "YouTube Oshi",
            fetched_at: now,
            source: "youtube_scrape"
        )

        XCTAssertEqual(db.mergeItems(newItems: [incomingLegacy, current]), 1)
        XCTAssertEqual(db.feedItems.map(\.id), ["youtube:current"])
        XCTAssertEqual(db.queryFeed(keyword: nil, days: 30).map(\.id), ["youtube:current"])
    }

    @MainActor
    func testQueryFeedDedupesCanonicalURLVariants() throws {
        let now = ISO8601DateFormatter().string(from: Date())
        db.setSubscribedPlatforms(platforms: ["news"])
        _ = db.saveTerm(keyword: "Aiko")

        let trackedURL = FeedItem(
            id: "news:tracked",
            platform: "news",
            url: "http://www.example.com/story/123/?utm_source=feed&ref=home",
            title: "Aiko announces new tour",
            content_text: "Aiko announces new tour",
            author: nil,
            thumbnail_url: nil,
            media_type: "article",
            published_at: now,
            watch_term_keyword: "Aiko",
            fetched_at: now
        )
        let cleanURL = FeedItem(
            id: "news:clean",
            platform: "news",
            url: "https://example.com/story/123",
            title: "Aiko announces new tour",
            content_text: "Aiko announces new tour",
            author: nil,
            thumbnail_url: nil,
            media_type: "article",
            published_at: now,
            watch_term_keyword: "Aiko",
            fetched_at: now
        )

        _ = db.mergeItems(newItems: [trackedURL, cleanURL])

        XCTAssertEqual(db.queryFeed(keyword: "Aiko", days: 30).map(\.id), ["news:clean", "news:tracked"])
        XCTAssertEqual(db.queryFeed(keyword: nil, days: 30).map(\.id), ["news:clean"])
    }

    @MainActor
    func testQueryFeedDoesNotDedupeCaseSensitiveURLPaths() throws {
        let now = ISO8601DateFormatter().string(from: Date())
        db.setSubscribedPlatforms(platforms: ["news"])
        _ = db.saveTerm(keyword: "Aiko")

        let upperPath = FeedItem(
            id: "news:upper-path",
            platform: "news",
            url: "https://example.com/Story/Aiko",
            title: "Aiko announces north tour",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "article",
            published_at: now,
            watch_term_keyword: "Aiko",
            fetched_at: now
        )
        let lowerPath = FeedItem(
            id: "news:lower-path",
            platform: "news",
            url: "https://example.com/story/Aiko",
            title: "Aiko announces south tour",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "article",
            published_at: now,
            watch_term_keyword: "Aiko",
            fetched_at: now
        )

        _ = db.mergeItems(newItems: [upperPath, lowerPath])

        XCTAssertEqual(
            Set(db.queryFeed(keyword: "Aiko", days: 30).map(\.id)),
            Set(["news:upper-path", "news:lower-path"])
        )
    }

    @MainActor
    func testQueryFeedDedupesArticleTitlePublisherSuffixes() throws {
        let formatter = ISO8601DateFormatter()
        let newer = formatter.string(from: Date(timeIntervalSince1970: 1_800_000_060))
        let older = formatter.string(from: Date(timeIntervalSince1970: 1_800_000_000))
        db.setSubscribedPlatforms(platforms: ["mdpr", "oricon"])
        _ = db.saveTerm(keyword: "Aiko")

        let mdprCopy = FeedItem(
            id: "mdpr:copy",
            platform: "mdpr",
            url: "https://mdpr.jp/news/123",
            title: "Aiko 新曲と全国ツアー開催を発表！ - モデルプレス",
            content_text: "Aiko 新曲と全国ツアー開催を発表",
            author: nil,
            thumbnail_url: nil,
            media_type: "article",
            published_at: newer,
            watch_term_keyword: "Aiko",
            fetched_at: newer
        )
        let oriconCopy = FeedItem(
            id: "oricon:copy",
            platform: "oricon",
            url: "https://oricon.co.jp/news/456/",
            title: "Aiko 新曲と全国ツアー開催を発表！（ORICON NEWS）",
            content_text: "Aiko 新曲と全国ツアー開催を発表",
            author: nil,
            thumbnail_url: nil,
            media_type: "article",
            published_at: older,
            watch_term_keyword: "Aiko",
            fetched_at: older
        )

        _ = db.mergeItems(newItems: [oriconCopy, mdprCopy])

        XCTAssertEqual(db.queryFeed(keyword: "Aiko", days: 30).map(\.id), ["mdpr:copy", "oricon:copy"])
        XCTAssertEqual(db.queryFeed(keyword: nil, days: 30).map(\.id), ["mdpr:copy"])
    }

    @MainActor
    func testFeedCapRetainsMoreDiscussionPlatformItems() throws {
        db.setSubscribedPlatforms(platforms: ["news", "5ch"])
        let formatter = ISO8601DateFormatter()
        let baseDate = Date(timeIntervalSince1970: 1_800_000_000)
        let newsItems = (0..<600).map { index in
            FeedItem(
                id: "news:cap:\(index)",
                platform: "news",
                url: "https://example.com/news/\(index)",
                title: "Aiko news \(index)",
                content_text: "Aiko news content",
                author: nil,
                thumbnail_url: nil,
                media_type: "article",
                published_at: formatter.string(from: baseDate.addingTimeInterval(TimeInterval(600 - index))),
                watch_term_keyword: "Aiko",
                fetched_at: formatter.string(from: baseDate)
            )
        }
        let fiveChItems = (0..<30).map { index in
            FeedItem(
                id: "5ch:cap:\(index)",
                platform: "5ch",
                url: "https://example.5ch.net/test/read.cgi/thread/\(index)",
                title: "Aiko thread \(index)",
                content_text: "Aiko discussion",
                author: nil,
                thumbnail_url: nil,
                media_type: "article",
                published_at: formatter.string(from: baseDate.addingTimeInterval(TimeInterval(index))),
                watch_term_keyword: "Aiko",
                fetched_at: formatter.string(from: baseDate)
            )
        }

        XCTAssertEqual(db.mergeItems(newItems: newsItems + fiveChItems), 630)

        XCTAssertEqual(db.feedItems.count, 600)
        XCTAssertEqual(db.feedItems.filter { $0.platform == "5ch" }.count, 25)
    }

    @MainActor
    func testNotificationManagerSchedulesTestNotificationAfterAuthorization() async throws {
        let center = MockNotificationCenter(status: .notDetermined, grantsAuthorization: true)
        let manager = NotificationManager(center: center)

        try await manager.sendTestNotification()

        XCTAssertEqual(center.authorizationRequestCount, 1)
        XCTAssertEqual(center.requests.count, 1)
        XCTAssertEqual(center.requests.first?.content.title, "OshiReader")
        XCTAssertEqual(center.requests.first?.content.body, "Notifications are ready.")
        XCTAssertNotNil(center.requests.first?.trigger)
    }

    @MainActor
    func testRemoteRegistrationRetriesSameTokenAfterTransientBackendFailure() async {
        let center = MockNotificationCenter(status: .authorized)
        var attempts: [String] = []
        let manager = NotificationManager(
            center: center,
            registeredTokenProvider: { nil },
            remoteRegistration: {},
            registerDeviceToken: { token in
                attempts.append(token)
                if attempts.count == 1 { throw URLError(.timedOut) }
            },
            registrationRetryDelays: [0],
            retrySleeper: { _ in }
        )

        await manager.handleRegisteredDeviceToken(Data([0x0a, 0xff]))
        while attempts.count < 2 { await Task.yield() }

        XCTAssertEqual(attempts, ["0aff", "0aff"])
        XCTAssertTrue(manager.hasRemoteDeviceToken)
        XCTAssertNil(manager.lastRemoteRegistrationError)
    }

    @MainActor
    func testRemoteRegistrationStopsAfterBoundedRetryBudget() async {
        let center = MockNotificationCenter(status: .authorized)
        var attempts = 0
        let manager = NotificationManager(
            center: center,
            registeredTokenProvider: { nil },
            remoteRegistration: {},
            registerDeviceToken: { _ in
                attempts += 1
                throw URLError(.cannotConnectToHost)
            },
            registrationRetryDelays: [0, 0],
            retrySleeper: { _ in }
        )

        await manager.handleRegisteredDeviceToken(Data([0x01]))
        while attempts < 3 { await Task.yield() }
        for _ in 0..<10 { await Task.yield() }

        XCTAssertEqual(attempts, 3)
        XCTAssertFalse(manager.hasRemoteDeviceToken)
        XCTAssertNotNil(manager.lastRemoteRegistrationError)
    }

    @MainActor
    func testInvalidatingRemoteRegistrationClearsPersistedAndInMemoryState() {
        let originalToken = KeychainHelper.read(.apnsDeviceToken)
        let originalEnvironment = KeychainHelper.read(.apnsDeviceEnvironment)
        defer {
            _ = KeychainHelper.save(.apnsDeviceToken, originalToken)
            _ = KeychainHelper.save(.apnsDeviceEnvironment, originalEnvironment)
        }
        _ = KeychainHelper.save(.apnsDeviceToken, "cached-token")
        _ = KeychainHelper.save(.apnsDeviceEnvironment, BackendClient.shared.apnsEnvironment)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(
            center: center,
            initialRegisteredDeviceToken: "cached-token",
            registeredTokenProvider: {
                BackendClient.shared.hasRegisteredAPNSDeviceForCurrentEnvironment
                    ? KeychainHelper.read(.apnsDeviceToken)
                    : nil
            },
            remoteRegistration: {}
        )
        XCTAssertTrue(manager.hasRemoteDeviceToken)

        manager.invalidateRemoteNotificationRegistration()

        XCTAssertFalse(manager.hasRemoteDeviceToken)
        XCTAssertNil(KeychainHelper.read(.apnsDeviceToken))
        XCTAssertNil(KeychainHelper.read(.apnsDeviceEnvironment))
        XCTAssertFalse(BackendClient.shared.hasRegisteredAPNSDeviceForCurrentEnvironment)
    }

    @MainActor
    func testConditionalRemoteRegistrationInvalidationPreservesNewerTokenAndEnvironment() async {
        let originalToken = KeychainHelper.read(.apnsDeviceToken)
        let originalEnvironment = KeychainHelper.read(.apnsDeviceEnvironment)
        defer {
            _ = KeychainHelper.save(.apnsDeviceToken, originalToken)
            _ = KeychainHelper.save(.apnsDeviceEnvironment, originalEnvironment)
        }
        _ = KeychainHelper.save(.apnsDeviceToken, "old-token")
        _ = KeychainHelper.save(.apnsDeviceEnvironment, "sandbox")
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(
            center: center,
            initialRegisteredDeviceToken: "old-token",
            registeredTokenProvider: { KeychainHelper.read(.apnsDeviceToken) },
            remoteRegistration: {},
            registerDeviceToken: { token in
                _ = KeychainHelper.save(.apnsDeviceToken, token)
                _ = KeychainHelper.save(.apnsDeviceEnvironment, "production")
            },
            registrationRetryDelays: []
        )

        await manager.handleRegisteredDeviceToken(Data([0xab, 0xcd]))
        let cleared = manager.invalidateRemoteNotificationRegistration(
            ifTokenMatches: "old-token",
            environment: "sandbox"
        )

        XCTAssertFalse(cleared)
        XCTAssertTrue(manager.hasRemoteDeviceToken)
        XCTAssertEqual(KeychainHelper.read(.apnsDeviceToken), "abcd")
        XCTAssertEqual(KeychainHelper.read(.apnsDeviceEnvironment), "production")
    }

    @MainActor
    func testConditionalRemoteRegistrationInvalidationClearsMatchingState() {
        let originalToken = KeychainHelper.read(.apnsDeviceToken)
        let originalEnvironment = KeychainHelper.read(.apnsDeviceEnvironment)
        defer {
            _ = KeychainHelper.save(.apnsDeviceToken, originalToken)
            _ = KeychainHelper.save(.apnsDeviceEnvironment, originalEnvironment)
        }
        _ = KeychainHelper.save(.apnsDeviceToken, "matching-token")
        _ = KeychainHelper.save(.apnsDeviceEnvironment, "sandbox")
        let manager = NotificationManager(
            center: MockNotificationCenter(status: .authorized),
            initialRegisteredDeviceToken: "matching-token",
            registeredTokenProvider: { KeychainHelper.read(.apnsDeviceToken) },
            remoteRegistration: {}
        )

        let cleared = manager.invalidateRemoteNotificationRegistration(
            ifTokenMatches: "matching-token",
            environment: "sandbox"
        )

        XCTAssertTrue(cleared)
        XCTAssertFalse(manager.hasRemoteDeviceToken)
        XCTAssertNil(KeychainHelper.read(.apnsDeviceToken))
        XCTAssertNil(KeychainHelper.read(.apnsDeviceEnvironment))
    }

    @MainActor
    func testGuaranteedPushPreflightRevalidatesCachedTokenWithoutSystemCallback() async {
        let center = MockNotificationCenter(status: .authorized)
        var registeredTokens: [String] = []
        var systemRegistrationCount = 0
        let manager = NotificationManager(
            center: center,
            initialRegisteredDeviceToken: "cached-token",
            registeredTokenProvider: { "cached-token" },
            remoteRegistration: { systemRegistrationCount += 1 },
            registerDeviceToken: { registeredTokens.append($0) },
            registrationRetryDelays: [],
            retrySleeper: { _ in }
        )

        let registered = await manager.ensureRemoteNotificationsRegistered(
            timeout: 1,
            forceRefresh: true
        )

        XCTAssertTrue(registered)
        XCTAssertEqual(registeredTokens, ["cached-token"])
        XCTAssertEqual(systemRegistrationCount, 0)
    }

    @MainActor
    func testNotificationStatusAndPreviewCategoryUseLocalizedPlusContract() async {
        let i18n = I18nManager.shared
        let originalLanguage = i18n.lang
        defer { i18n.setLanguage(originalLanguage) }
        i18n.setLanguage("ja")

        let enabledCenter = MockNotificationCenter(status: .authorized)
        let enabledManager = NotificationManager(center: enabledCenter)
        await enabledManager.refreshAuthorizationStatus()
        XCTAssertEqual(enabledManager.statusText, "有効")

        let quietCenter = MockNotificationCenter(status: .provisional)
        let quietManager = NotificationManager(center: quietCenter)
        await quietManager.refreshAuthorizationStatus()
        XCTAssertEqual(quietManager.statusText, "控えめに有効")

        let deniedCenter = MockNotificationCenter(status: .denied)
        let deniedManager = NotificationManager(center: deniedCenter)
        await deniedManager.refreshAuthorizationStatus()
        XCTAssertEqual(deniedManager.statusText, "iOS設定で無効")

        enabledManager.registerNotificationCategories()
        let category = enabledCenter.categories.first
        XCTAssertEqual(enabledCenter.categories.count, 1)
        XCTAssertEqual(category?.identifier, NotificationManager.categoryIdentifier)
        XCTAssertEqual(category?.actions.map(\.identifier), [
            NotificationManager.openActionIdentifier,
            NotificationManager.saveActionIdentifier,
        ])
        XCTAssertEqual(category?.actions.map(\.title), [i18n.t("openNotification"), i18n.t("save")])
        XCTAssertTrue(category?.options.contains(.customDismissAction) == true)
    }

    @MainActor
    func testLocalAlertPermissionHelperRequestsWhenNeeded() async throws {
        let center = MockNotificationCenter(status: .notDetermined, grantsAuthorization: true)
        let manager = NotificationManager(center: center)

        let canSchedule = await manager.requestAuthorizationIfNeededForLocalAlerts()

        XCTAssertTrue(canSchedule)
        XCTAssertEqual(center.authorizationRequestCount, 1)
        XCTAssertEqual(center.status, .authorized)
    }

    @MainActor
    func testLocalAlertPermissionHelperDoesNotRequestWhenAlreadyAllowed() async throws {
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        await manager.refreshAuthorizationStatus()

        let canSchedule = await manager.requestAuthorizationIfNeededForLocalAlerts()

        XCTAssertTrue(canSchedule)
        XCTAssertEqual(center.authorizationRequestCount, 0)
    }

    @MainActor
    func testLocalAlertPermissionHelperDoesNotRequestWhenDenied() async throws {
        let center = MockNotificationCenter(status: .denied, grantsAuthorization: true)
        let manager = NotificationManager(center: center)
        await manager.refreshAuthorizationStatus()

        let canSchedule = await manager.requestAuthorizationIfNeededForLocalAlerts()

        XCTAssertFalse(canSchedule)
        XCTAssertEqual(center.authorizationRequestCount, 0)
        XCTAssertEqual(center.status, .denied)
    }

    @MainActor
    func testConcurrentAuthorizationRequestsShareOneSystemPrompt() async throws {
        let center = MockNotificationCenter(status: .notDetermined, grantsAuthorization: true)
        let manager = NotificationManager(center: center)

        async let first = manager.requestAuthorization()
        async let second = manager.requestAuthorization()
        let results = await (first, second)

        XCTAssertTrue(results.0)
        XCTAssertTrue(results.1)
        XCTAssertEqual(center.authorizationRequestCount, 1)
    }

    @MainActor
    func testWallpaperRendererFlattensComposition() throws {
        // Solid-color stand-in for a downloaded sticker (no network).
        let sz = CGSize(width: 40, height: 40)
        let sticker = UIGraphicsImageRenderer(size: sz).image { ctx in
            UIColor.systemPink.setFill()
            ctx.fill(CGRect(origin: .zero, size: sz))
        }
        let layer = AvatarLayer(imageUrl: "stub", x: 100, y: 100, scale: 1.0, zIndex: 1)

        let composed = WallpaperRenderer.compose([(layer, sticker)])
        XCTAssertNotNil(composed, "compose should flatten layers into an image")
        XCTAssertGreaterThan(composed?.size.width ?? 0, 0)
        XCTAssertNotNil(composed?.pngData(), "composed image should encode to PNG")

        // No layers → nothing to draw.
        XCTAssertNil(WallpaperRenderer.compose([]))
    }

    @MainActor
    func testWallpaperRendererWritesUniqueFileAndRemovesOlderRenderedWallpaper() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        let png = try XCTUnwrap(image.pngData())

        let first = try XCTUnwrap(WallpaperRenderer.writeRenderedPNGForTesting(png))
        let firstURL = WallpaperRenderer.localURL(for: first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: firstURL.path))

        let second = try XCTUnwrap(WallpaperRenderer.writeRenderedPNGForTesting(png))
        let secondURL = WallpaperRenderer.localURL(for: second)
        defer { try? FileManager.default.removeItem(at: secondURL) }

        XCTAssertNotEqual(first, second)
        XCTAssertTrue(first.hasPrefix("oshi_wallpaper_"))
        XCTAssertTrue(second.hasPrefix("oshi_wallpaper_"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: firstURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: secondURL.path))
    }

    @MainActor
    func testPerTermNotificationsOnlyScheduleForEnabledTerms() async throws {
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let oldString = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: 1_800_000_000))
        let newString = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: 1_800_000_060))

        let enabledTerm = WatchTerm(id: "enabled", keyword: "Enabled Oshi", notify_on_new: true)
        let disabledTerm = WatchTerm(id: "disabled", keyword: "Muted Oshi", notify_on_new: false)
        let items = [
            FeedItem(
                id: "youtube:enabled-1", platform: "youtube", url: "https://youtube.com/1",
                title: "Enabled first", content_text: "Enabled first details", author: nil, thumbnail_url: nil,
                media_type: "video", published_at: oldString, watch_term_keyword: enabledTerm.keyword,
                fetched_at: oldString, source: "youtube_scrape"
            ),
            FeedItem(
                id: "note:enabled-2", platform: "note", url: "https://note.com/2",
                title: "Enabled second", content_text: "Enabled second details", author: nil, thumbnail_url: nil,
                media_type: "article", published_at: newString, watch_term_keyword: enabledTerm.keyword,
                fetched_at: newString,
                source: "note_rss"
            ),
            FeedItem(
                id: "tver:muted", platform: "tver", url: "https://tver.jp/episodes/3",
                title: "Muted", content_text: nil, author: nil, thumbnail_url: nil,
                media_type: "video", published_at: newString, watch_term_keyword: disabledTerm.keyword,
                fetched_at: newString
            )
        ]

        await manager.notifyForNewItems(items, terms: [enabledTerm, disabledTerm])

        XCTAssertEqual(center.requests.count, 2)
        XCTAssertTrue(center.requests.allSatisfy { $0.content.title == "Enabled Oshi" })
        // Requests are submitted oldest-to-newest so iOS places the newest
        // delivery at the top of Notification Center.
        XCTAssertEqual(center.requests.first?.content.subtitle, "Enabled first")
        XCTAssertEqual(center.requests.first?.content.body, "Enabled first details")
        XCTAssertEqual(center.requests.last?.content.subtitle, "Enabled second")
        XCTAssertEqual(center.requests.last?.content.body, "Enabled second details")
        XCTAssertEqual(center.requests.last?.content.userInfo["source"] as? String, "note_rss")
        XCTAssertEqual(center.requests.last?.content.userInfo["item_title"] as? String, "Enabled second")
        XCTAssertEqual(
            (center.requests.last?.content.userInfo["preview_item"] as? [String: Any])?["content_text"] as? String,
            "Enabled second details"
        )
        XCTAssertEqual(center.requests.last?.content.threadIdentifier, center.requests.last?.identifier)
        XCTAssertEqual(Set(center.requests.map(\.content.threadIdentifier)).count, 2)
        XCTAssertEqual(center.requests.last?.content.targetContentIdentifier, "note:enabled-2")
        XCTAssertNil(center.requests.first?.trigger)
    }

    @MainActor
    func testNotificationBurstSchedulesEveryItemIndividually() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 22 * 60, endMinuteOfDay: 8 * 60).save()
        defer { previousQuietHours.save() }

        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let term = WatchTerm(id: "burst", keyword: "Burst Oshi", notify_on_new: true)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let items = (1...4).map { index in
            FeedItem(
                id: "news:burst-\(index)", platform: "news", url: "https://example.com/burst-\(index)",
                title: "Burst item \(index)", content_text: nil, author: nil, thumbnail_url: nil,
                media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
                fetched_at: nowString
            )
        }

        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)

        XCTAssertEqual(center.requests.count, 4)
        XCTAssertEqual(
            Set(center.requests.map(\.identifier)),
            Set((1...4).map { "oshireader-new-term-burst-news:burst-\($0)" })
        )
        XCTAssertEqual(Set(center.requests.map(\.content.subtitle)), Set((1...4).map { "Burst item \($0)" }))
        XCTAssertEqual(Set(center.requests.map(\.content.threadIdentifier)), Set(center.requests.map(\.identifier)))
        // The first fires right away; every item after that is staggered.
        XCTAssertEqual(center.requests.prefix(1).filter { $0.trigger == nil }.count, 1)
        let delayedIntervals = center.requests.dropFirst(1).compactMap {
            ($0.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval
        }
        XCTAssertEqual(delayedIntervals.count, 3)
        XCTAssertEqual(delayedIntervals[0], 15, accuracy: 0.05)
        XCTAssertEqual(delayedIntervals[1], 30, accuracy: 0.05)
        XCTAssertEqual(delayedIntervals[2], 45, accuracy: 0.05)
    }

    @MainActor
    func testNotificationBurstKeepsEveryItemIndividualWithoutSummary() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 22 * 60, endMinuteOfDay: 8 * 60).save()
        defer { previousQuietHours.save() }

        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let term = WatchTerm(id: "burst", keyword: "Burst Oshi", notify_on_new: true)
        // Staggered timestamps so newest-first order is index 27 -> 1.
        let items = (1...27).map { index in
            FeedItem(
                id: "news:burst-\(index)", platform: "news", url: "https://example.com/burst-\(index)",
                title: "Burst item \(index)", content_text: nil, author: nil, thumbnail_url: nil,
                media_type: "article",
                published_at: ISO8601DateFormatter().string(from: Date().addingTimeInterval(TimeInterval(index))),
                watch_term_keyword: term.keyword,
                fetched_at: ISO8601DateFormatter().string(from: Date())
            )
        }

        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)

        XCTAssertEqual(center.requests.count, 27)
        XCTAssertFalse(center.requests.contains { $0.identifier.hasSuffix("-summary") })
        XCTAssertEqual(
            Set(center.requests.map(\.identifier)),
            Set((1...27).map { "oshireader-new-term-burst-news:burst-\($0)" })
        )
        XCTAssertEqual(Set(center.requests.map(\.content.threadIdentifier)), Set(center.requests.map(\.identifier)))
        XCTAssertEqual(center.requests.prefix(1).filter { $0.trigger == nil }.count, 1)
        // First 1 immediate, the other 26 spaced 15s apart -> last at t+390.
        XCTAssertEqual(
            try XCTUnwrap(center.requests.last?.trigger as? UNTimeIntervalNotificationTrigger).timeInterval,
            390,
            accuracy: 0.1
        )
    }

    @MainActor
    func testNotificationSkipsItemAlreadyDeliveredEvenAfterItLeavesPending() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 22 * 60, endMinuteOfDay: 8 * 60).save()
        defer { previousQuietHours.save() }

        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let term = WatchTerm(id: "resurface", keyword: "Resurface Oshi", notify_on_new: true)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let item = FeedItem(
            id: "news:resurface-1", platform: "news", url: "https://example.com/resurface-1",
            title: "Resurfaced item", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
            fetched_at: nowString
        )

        // Delivered once already, then dropped from `pending` (as a real
        // UNUserNotificationCenter would once it fires) while still sitting in
        // Notification Center as delivered.
        let identifier = "oshireader-new-term-resurface-news:resurface-1"
        center.deliveredIdentifiers = [identifier]

        // The item falls out of the feed cap and reappears in a later ingest,
        // looking "new" to the merge again.
        await manager.notifyForNewItems([item], terms: [term], includeAttachments: false)

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 0)
    }

    @MainActor
    func testGroupedNotificationsBundleAllMatchesIntoOneBanner() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 22 * 60, endMinuteOfDay: 8 * 60).save()
        defer { previousQuietHours.save() }
        let previousDelivery = NotificationDeliverySettings.current()
        NotificationDeliverySettings(groupedByKeyword: true).save()
        defer { previousDelivery.save() }
        let previousLang = I18nManager.shared.lang
        I18nManager.shared.setLanguage("en")
        defer { I18nManager.shared.setLanguage(previousLang) }

        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let term = WatchTerm(id: "grouped", keyword: "Grouped Oshi", notify_on_new: true)
        let items = (1...3).map { index in
            FeedItem(
                id: "news:grouped-\(index)", platform: "news", url: "https://example.com/grouped-\(index)",
                title: "Grouped item \(index)", content_text: nil, author: nil, thumbnail_url: nil,
                media_type: "article",
                published_at: ISO8601DateFormatter().string(from: Date().addingTimeInterval(TimeInterval(index))),
                watch_term_keyword: term.keyword,
                fetched_at: ISO8601DateFormatter().string(from: Date())
            )
        }

        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)

        // One stable banner for the keyword, anchored on the newest item.
        XCTAssertEqual(center.requests.count, 1)
        let request = try XCTUnwrap(center.requests.first)
        XCTAssertEqual(request.identifier, "oshireader-new-term-grouped-summary-\(LocalProfileStore.shared.currentProfileIDThreadSafe.uuidString)")
        XCTAssertEqual(request.content.subtitle, "Grouped item 3")
        XCTAssertEqual(request.content.body, "3 new items")
        XCTAssertEqual(request.content.userInfo["new_count"] as? Int, 3)
    }

    @MainActor
    func testGroupedNotificationLedgerKeepsResurfacedBundledItemFromRenotifying() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 22 * 60, endMinuteOfDay: 8 * 60).save()
        defer { previousQuietHours.save() }
        let previousDelivery = NotificationDeliverySettings.current()
        NotificationDeliverySettings(groupedByKeyword: true).save()
        defer { previousDelivery.save() }

        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let term = WatchTerm(id: "grouped-ledger", keyword: "Grouped Ledger Oshi", notify_on_new: true)
        func item(_ index: Int) -> FeedItem {
            FeedItem(
                id: "news:grouped-ledger-\(index)", platform: "news", url: "https://example.com/grouped-ledger-\(index)",
                title: "Grouped ledger item \(index)", content_text: nil, author: nil, thumbnail_url: nil,
                media_type: "article",
                published_at: ISO8601DateFormatter().string(from: Date().addingTimeInterval(TimeInterval(index))),
                watch_term_keyword: term.keyword,
                fetched_at: ISO8601DateFormatter().string(from: Date())
            )
        }

        // First refresh bundles items 1 and 2 into one grouped banner.
        await manager.notifyForNewItems([item(1), item(2)], terms: [term], includeAttachments: false)
        XCTAssertEqual(center.requests.count, 1)

        // A resurfaced item must not be counted twice, while previously
        // notified, unreviewed items stay in the rolling summary.
        center.removePendingNotificationRequests(withIdentifiers: center.requests.map(\.identifier))
        await manager.notifyForNewItems([item(1), item(3)], terms: [term], includeAttachments: false)

        XCTAssertEqual(center.requests.count, 1)
        let request = try XCTUnwrap(center.requests.first)
        XCTAssertEqual(request.identifier, "oshireader-new-term-grouped-ledger-summary-\(LocalProfileStore.shared.currentProfileIDThreadSafe.uuidString)")
        XCTAssertEqual(request.content.userInfo["new_count"] as? Int, 3)
    }

    @MainActor
    func testGroupedNotificationMergesOverlappingCallInsteadOfDuplicating() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 22 * 60, endMinuteOfDay: 8 * 60).save()
        defer { previousQuietHours.save() }
        let previousDelivery = NotificationDeliverySettings.current()
        NotificationDeliverySettings(groupedByKeyword: true).save()
        defer { previousDelivery.save() }

        let center = MockNotificationCenter(status: .authorized)
        // Zero pending capacity leaves the first call's grouped entry queued
        // but never actually handed to `center.add`, simulating a second,
        // overlapping call (e.g. two un-awaited merge notifications from the
        // same refresh) landing while the first is still in flight.
        let manager = NotificationManager(center: center, maximumPendingNotificationRequests: 0)
        let term = WatchTerm(id: "grouped-overlap", keyword: "Grouped Overlap Oshi", notify_on_new: true)
        func item(_ index: Int) -> FeedItem {
            FeedItem(
                id: "news:grouped-overlap-\(index)", platform: "news", url: "https://example.com/grouped-overlap-\(index)",
                title: "Grouped overlap item \(index)", content_text: nil, author: nil, thumbnail_url: nil,
                media_type: "article",
                published_at: ISO8601DateFormatter().string(from: Date().addingTimeInterval(TimeInterval(index))),
                watch_term_keyword: term.keyword,
                fetched_at: ISO8601DateFormatter().string(from: Date())
            )
        }

        await manager.notifyForNewItems([item(1), item(2)], terms: [term], includeAttachments: false)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 1)

        // A genuinely new item 3 arrives for the same keyword before the
        // first grouped entry drains. It must extend that entry rather than
        // enqueue a second, overlapping one anchored on item 3 alone — the
        // pre-fix behavior, since the queued identifier shifts with the
        // anchor and no longer matches the still-queued entry.
        await manager.notifyForNewItems([item(3)], terms: [term], includeAttachments: false)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 1)
    }

    func testRollingSummaryIsDefaultAndPreservesExplicitIndividualChoice() throws {
        let suiteName = "FeedMergingTests.summary-preference.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertTrue(NotificationDeliverySettings.current(defaults: defaults).groupedByKeyword)
        NotificationDeliverySettings(groupedByKeyword: false).save(defaults: defaults)
        XCTAssertFalse(NotificationDeliverySettings.current(defaults: defaults).groupedByKeyword)
    }

    @MainActor
    func testRollingSummaryReplacesDeliveredBannerAndPersistsUnreadCountAcrossRelaunch() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }
        let suiteName = "FeedMergingTests.rolling-relaunch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        func makeManager() -> NotificationManager {
            NotificationManager(center: center, notificationQueueDefaults: defaults,
                                notificationQueueProfileIDProvider: { profileID }, nowProvider: { now })
        }
        let term = WatchTerm(id: "rolling-relaunch", keyword: "Rolling", notify_on_new: true)
        let items = (1...3).map { notificationItem(index: $0, term: term, now: now) }
        let identifier = "oshireader-new-term-rolling-relaunch-summary-\(profileID.uuidString)"

        await makeManager().notifyForNewItems(Array(items.prefix(2)), terms: [term], includeAttachments: false)
        XCTAssertEqual(center.requests.map(\.identifier), [identifier])
        center.removeAllPendingNotificationRequests()
        center.deliveredIdentifiers = [identifier]

        // Reload persisted unread members, even when the next refresh only
        // contains one of the old items alongside the newest one.
        await makeManager().notifyForNewItems([items[0], items[2]], terms: [term], includeAttachments: false)

        XCTAssertEqual(center.requests.map(\.identifier), [identifier])
        XCTAssertEqual(center.requests.first?.content.userInfo["new_count"] as? Int, 3)
        XCTAssertEqual(center.requests.first?.content.targetContentIdentifier, items[2].id)
        // A delayed replacement keeps the old banner until its trigger fires.
        // When it fires, the same ID replaces it rather than adding a second.
        center.deliverRequest(identifier: identifier)
        XCTAssertEqual(center.deliveredIdentifiers, [identifier])
        XCTAssertTrue(center.requests.isEmpty)
    }

    @MainActor
    func testReviewShrinksSummarySilentlyThenRemovesItWithoutReplayingReviewedPosts() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }
        let suiteName = "FeedMergingTests.rolling-review.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        func makeManager() -> NotificationManager {
            NotificationManager(center: center, notificationQueueDefaults: defaults,
                                notificationQueueProfileIDProvider: { profileID }, nowProvider: { now })
        }
        let manager = makeManager()
        let term = WatchTerm(id: "rolling-review", keyword: "Review", notify_on_new: true)
        let items = (1...2).map { notificationItem(index: $0, term: term, now: now) }
        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)
        let identifier = try XCTUnwrap(center.requests.first?.identifier)
        center.removeAllPendingNotificationRequests()
        center.deliveredIdentifiers = [identifier]

        await manager.markReviewed(itemID: items[1].id)

        let remaining = try XCTUnwrap(center.requests.first)
        XCTAssertEqual(remaining.identifier, identifier)
        XCTAssertEqual(remaining.content.userInfo["new_count"] as? Int, 1)
        XCTAssertEqual(remaining.content.targetContentIdentifier, items[0].id)
        XCTAssertNil(remaining.content.sound)
        XCTAssertEqual(remaining.content.interruptionLevel, .passive)
        XCTAssertTrue(center.deliveredIdentifiers.isEmpty)

        await manager.markReviewed(itemID: items[0].id)
        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 0)

        await makeManager().notifyForNewItems(items, terms: [term], includeAttachments: false)
        XCTAssertTrue(center.requests.isEmpty, "Reviewed posts must stay reviewed across a relaunch")
    }

    @MainActor
    func testReviewCancelsIndividualPendingDeliveredAndOverflowAlerts() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }
        let suiteName = "FeedMergingTests.individual-review.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        NotificationDeliverySettings(groupedByKeyword: false).save(defaults: defaults)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, notificationQueueDefaults: defaults,
                                          notificationQueueProfileIDProvider: { profileID },
                                          nowProvider: { now }, maximumPendingNotificationRequests: 1)
        let term = WatchTerm(id: "individual-review", keyword: "Review Individual", notify_on_new: true)
        let items = (1...3).map { notificationItem(index: $0, term: term, now: now) }
        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)
        XCTAssertEqual(center.requests.count, 1)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 2)
        let pending = try XCTUnwrap(center.requests.first)
        let pendingItemID = try XCTUnwrap(pending.content.targetContentIdentifier)
        center.deliveredIdentifiers = [pending.identifier]

        // Cancel overflow first, so clearing the pending slot cannot release
        // posts that have already been reviewed.
        for item in items where item.id != pendingItemID {
            await manager.markReviewed(itemID: item.id)
        }
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 0)
        await manager.markReviewed(itemID: pendingItemID)
        await manager.drainQueuedIndividualNotifications()

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertTrue(center.deliveredIdentifiers.isEmpty)
        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)
        XCTAssertTrue(center.requests.isEmpty)
    }

    @MainActor
    func testReviewOnlyClearsActiveProfilesSummaryAndLeavesRemoteAlerts() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }
        let suiteName = "FeedMergingTests.summary-review-profiles.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileA = UUID()
        let profileB = UUID()
        var activeProfile = profileA
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, notificationQueueDefaults: defaults,
                                          notificationQueueProfileIDProvider: { activeProfile }, nowProvider: { now })
        let term = WatchTerm(id: "same-term", keyword: "Same", notify_on_new: true)
        let item = notificationItem(index: 1, term: term, now: now)
        let identifierA = "oshireader-new-term-same-term-summary-\(profileA.uuidString)"
        let identifierB = "oshireader-new-term-same-term-summary-\(profileB.uuidString)"
        await manager.notifyForNewItems([item], terms: [term], includeAttachments: false)
        center.removeAllPendingNotificationRequests()
        center.deliveredIdentifiers = [identifierA, "hosted-push"]
        activeProfile = profileB
        await manager.notifyForNewItems([item], terms: [term], includeAttachments: false)
        XCTAssertEqual(center.requests.map(\.identifier), [identifierB])

        await manager.markReviewed(itemID: item.id)

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertEqual(Set(center.deliveredIdentifiers), Set([identifierA, "hosted-push"]))
        activeProfile = profileA
        await manager.markReviewed(itemID: item.id)
        XCTAssertEqual(center.deliveredIdentifiers, ["hosted-push"])
    }

    @MainActor
    func testReviewAndNewMatchesPreserveQuietHoursSummaryDeliveryTime() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        let quietHours = QuietHoursSettings(enabled: true, startMinuteOfDay: 1320, endMinuteOfDay: 480)
        quietHours.save()
        defer { previousQuietHours.save() }
        let suiteName = "FeedMergingTests.summary-quiet-review.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        var now = try XCTUnwrap(Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: Date()))
        let originalNow = now
        let expectedDelivery = quietHours.nextEndDate(after: now)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, notificationQueueDefaults: defaults,
                                          notificationQueueProfileIDProvider: { profileID }, nowProvider: { now })
        let term = WatchTerm(id: "quiet-summary", keyword: "Quiet Summary", notify_on_new: true)
        let items = (1...3).map { notificationItem(index: $0, term: term, now: originalNow) }
        await manager.notifyForNewItems(Array(items.prefix(2)), terms: [term], includeAttachments: false)
        now.addTimeInterval(5 * 60)
        await manager.markReviewed(itemID: items[1].id)

        var request = try XCTUnwrap(center.requests.first)
        var trigger = try XCTUnwrap(request.trigger as? UNTimeIntervalNotificationTrigger)
        XCTAssertEqual(now.addingTimeInterval(trigger.timeInterval).timeIntervalSince1970,
                       expectedDelivery.timeIntervalSince1970, accuracy: 0.01)
        XCTAssertEqual(request.content.userInfo["new_count"] as? Int, 1)
        XCTAssertNil(request.content.sound)

        now.addTimeInterval(5 * 60)
        await manager.notifyForNewItems([items[2]], terms: [term], includeAttachments: false)
        XCTAssertEqual(center.requests.count, 1)
        request = try XCTUnwrap(center.requests.first)
        trigger = try XCTUnwrap(request.trigger as? UNTimeIntervalNotificationTrigger)
        XCTAssertEqual(now.addingTimeInterval(trigger.timeInterval).timeIntervalSince1970,
                       expectedDelivery.timeIntervalSince1970, accuracy: 0.01)
        XCTAssertEqual(request.content.userInfo["new_count"] as? Int, 2)
    }

    @MainActor
    func testReviewDuringInFlightSummaryAddDoesNotRestoreReviewedAlert() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }
        let suiteName = "FeedMergingTests.in-flight-summary-review.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, notificationQueueDefaults: defaults,
                                          notificationQueueProfileIDProvider: { profileID }, nowProvider: { now })
        let term = WatchTerm(id: "in-flight", keyword: "In Flight", notify_on_new: true)
        let item = notificationItem(index: 1, term: term, now: now)
        let addStarted = expectation(description: "Summary add started")
        let reviewStarted = expectation(description: "Review started while add is suspended")
        var resumeAdd: CheckedContinuation<Void, Never>?
        center.onAdd = { _ in
            center.onAdd = nil
            addStarted.fulfill()
            await withCheckedContinuation { resumeAdd = $0 }
        }
        let notificationTask = Task {
            await manager.notifyForNewItems([item], terms: [term], includeAttachments: false)
        }
        await fulfillment(of: [addStarted], timeout: 2)
        let reviewTask = Task {
            reviewStarted.fulfill()
            await manager.markReviewed(itemID: item.id)
        }
        await fulfillment(of: [reviewStarted], timeout: 2)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 0)
        resumeAdd?.resume()
        await notificationTask.value
        await reviewTask.value

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertTrue(center.deliveredIdentifiers.isEmpty)
        await manager.notifyForNewItems([item], terms: [term], includeAttachments: false)
        XCTAssertTrue(center.requests.isEmpty)
    }

    @MainActor
    func testOverlappingReviewsDoNotRestoreLastUnreadSummary() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }
        let suiteName = "FeedMergingTests.overlapping-summary-reviews.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, notificationQueueDefaults: defaults,
                                          notificationQueueProfileIDProvider: { profileID }, nowProvider: { now })
        let term = WatchTerm(id: "overlapping-reviews", keyword: "Reviews", notify_on_new: true)
        let items = (1...2).map { notificationItem(index: $0, term: term, now: now) }
        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)
        let updateStarted = expectation(description: "First review updating remaining summary")
        let secondReviewStarted = expectation(description: "Second post reviewed during summary update")
        var resumeUpdate: CheckedContinuation<Void, Never>?
        center.onAdd = { _ in
            center.onAdd = nil
            updateStarted.fulfill()
            await withCheckedContinuation { resumeUpdate = $0 }
        }
        let firstReview = Task { await manager.markReviewed(itemID: items[1].id) }
        await fulfillment(of: [updateStarted], timeout: 2)
        let secondReview = Task {
            secondReviewStarted.fulfill()
            await manager.markReviewed(itemID: items[0].id)
        }
        await fulfillment(of: [secondReviewStarted], timeout: 2)
        resumeUpdate?.resume()
        await firstReview.value
        await secondReview.value

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertTrue(center.deliveredIdentifiers.isEmpty)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 0)
    }

    @MainActor
    func testNewVerifiedFiveChActivityCanNotifyAfterReviewingEarlierActivity() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }
        let suiteName = "FeedMergingTests.reviewed-five-ch-activity.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, notificationQueueDefaults: defaults,
                                          notificationQueueProfileIDProvider: { profileID }, nowProvider: { now })
        let term = WatchTerm(id: "reviewed-thread", keyword: "Thread", notify_on_new: true)
        func activity(at date: Date) -> FeedItem {
            FeedItem(id: "5ch:reviewed-thread", platform: "5ch", url: "https://example.5ch.net/test/read.cgi/board/123/",
                     title: "Thread replies", content_text: nil, author: nil, thumbnail_url: nil,
                     media_type: "article", published_at: iso8601String(from: date), watch_term_keyword: term.keyword,
                     fetched_at: iso8601String(from: date), source: IngestionService.fiveChVerifiedActivitySource)
        }
        let oldActivity = activity(at: now.addingTimeInterval(-60))
        await manager.notifyForNewItems([oldActivity], terms: [term], includeAttachments: false)
        XCTAssertEqual(center.requests.count, 1)
        await manager.markReviewed(itemID: oldActivity.id)
        await manager.notifyForNewItems([oldActivity], terms: [term], includeAttachments: false)
        XCTAssertTrue(center.requests.isEmpty, "The already reviewed activity must not replay")

        now.addTimeInterval(120)
        await manager.notifyForNewItems([activity(at: now.addingTimeInterval(-1))], terms: [term], includeAttachments: false)

        XCTAssertEqual(center.requests.count, 1)
        XCTAssertEqual(center.requests.first?.content.userInfo["new_count"] as? Int, 1)
        XCTAssertEqual(center.requests.first?.content.targetContentIdentifier, oldActivity.id)
    }

    @MainActor
    func testOpeningAppWithoutReviewPreservesUnreadRollingSummary() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }
        let suiteName = "FeedMergingTests.foreground-summary-unread.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, notificationQueueDefaults: defaults,
                                          notificationQueueProfileIDProvider: { profileID }, nowProvider: { now })
        let term = WatchTerm(id: "foreground-summary", keyword: "Foreground Summary", notify_on_new: true)
        let items = (1...3).map { notificationItem(index: $0, term: term, now: now) }
        await manager.notifyForNewItems(Array(items.prefix(2)), terms: [term], includeAttachments: false)

        await manager.handleAppBecameActive()
        manager.handleAppEnteredBackground()
        await manager.notifyForNewItems([items[2]], terms: [term], includeAttachments: false)

        XCTAssertEqual(center.requests.count, 1)
        XCTAssertEqual(center.requests.first?.content.userInfo["new_count"] as? Int, 3,
                       "Opening the feed must not mark its posts as reviewed")
    }

    @MainActor
    func testForegroundMatchesScheduleRollingSummaryWithoutRepeatingOnBackground() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }
        let suiteName = "FeedMergingTests.foreground-rolling.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, notificationQueueDefaults: defaults,
                                          notificationQueueProfileIDProvider: { profileID }, nowProvider: { now })
        XCTAssertTrue(NotificationDeliverySettings.current(defaults: defaults).groupedByKeyword)
        let term = WatchTerm(id: "foreground-rolling", keyword: "Foreground Rolling", notify_on_new: true)
        let items = (1...3).map { notificationItem(index: $0, term: term, now: now) }

        await manager.handleAppBecameActive()
        await manager.notifyForNewItems(Array(items.prefix(2)), terms: [term], includeAttachments: false)
        XCTAssertEqual(center.requests.count, 1)
        XCTAssertEqual(center.requests.first?.content.userInfo["new_count"] as? Int, 2)
        XCTAssertEqual(manager.catchUpItemCount, 0)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 0)

        manager.handleAppEnteredBackground()
        await manager.drainQueuedIndividualNotifications()
        XCTAssertEqual(center.requests.count, 1, "Leaving the app must not schedule the same matches twice")

        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)
        XCTAssertEqual(center.requests.count, 1)
        XCTAssertEqual(center.requests.first?.content.userInfo["new_count"] as? Int, 3,
                       "The rolling summary retains unread matches found in the foreground")
    }

    @MainActor
    func testViewFeedOnCatchUpRequestsRevealAndDismisses() async throws {
        let suiteName = "FeedMergingTests.catch-up-reveal.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let manager = NotificationManager(center: MockNotificationCenter(status: .authorized),
                                          notificationQueueDefaults: defaults,
                                          notificationQueueProfileIDProvider: { profileID }, nowProvider: { now })
        let term = WatchTerm(id: "catch-up-reveal", keyword: "Reveal", notify_on_new: true)
        await manager.notifyForNewItems([notificationItem(index: 1, term: term, now: now)], terms: [term],
                                        includeAttachments: false)
        await manager.handleAppBecameActive()
        XCTAssertEqual(manager.catchUpItemCount, 1)

        manager.revealCatchUp()
        XCTAssertEqual(manager.catchUpItemCount, 0)
        XCTAssertEqual(manager.catchUpRevealRequest, 1, "The feed scrolls even when it is already the visible tab")
        manager.dismissCatchUp()
        XCTAssertEqual(manager.catchUpRevealRequest, 1, "The close button only dismisses")
    }

    @MainActor
    func testSummaryQueuedAtActivationPostsSilentlyAfterLeavingApp() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }
        let suiteName = "FeedMergingTests.queued-summary-activation.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let hosted = UNNotificationRequest(identifier: "hosted-push", content: UNMutableNotificationContent(), trigger: nil)
        let center = MockNotificationCenter(status: .authorized, requests: [hosted])
        let manager = NotificationManager(center: center, notificationQueueDefaults: defaults,
                                          notificationQueueProfileIDProvider: { profileID }, nowProvider: { now },
                                          maximumPendingNotificationRequests: 1)
        let term = WatchTerm(id: "queued-summary", keyword: "Queued Summary", notify_on_new: true)
        let items = (1...2).map { notificationItem(index: $0, term: term, now: now) }
        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 1, "No free slot, so the summary stays queued")

        await manager.handleAppBecameActive()
        XCTAssertEqual(manager.catchUpItemCount, 2)
        center.removePendingNotificationRequests(withIdentifiers: ["hosted-push"])
        manager.handleAppEnteredBackground()
        await manager.drainQueuedIndividualNotifications()

        let summary = try XCTUnwrap(center.requests.first)
        XCTAssertEqual(summary.content.userInfo["new_count"] as? Int, 2)
        XCTAssertNil(summary.content.sound, "The catch-up notice already covered these posts")
        XCTAssertEqual(summary.content.interruptionLevel, .passive)
    }

    @MainActor
    func testReviewingDeliveredSummaryInForegroundDoesNotRaiseCatchUp() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }
        let suiteName = "FeedMergingTests.review-foreground.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, notificationQueueDefaults: defaults,
                                          notificationQueueProfileIDProvider: { profileID }, nowProvider: { now })
        let term = WatchTerm(id: "review-foreground", keyword: "Review Foreground", notify_on_new: true)
        let items = (1...3).map { notificationItem(index: $0, term: term, now: now) }
        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)
        let identifier = try XCTUnwrap(center.requests.first?.identifier)
        center.deliverRequest(identifier: identifier)

        await manager.handleAppBecameActive()
        XCTAssertEqual(manager.catchUpItemCount, 0, "A summary already delivered is not a catch-up item")
        await manager.markReviewed(itemID: items[2].id)

        let update = try XCTUnwrap(center.requests.first { $0.identifier == identifier })
        XCTAssertEqual(update.content.userInfo["new_count"] as? Int, 2)
        XCTAssertTrue(NotificationManager.isReviewUpdate(update))
        XCTAssertEqual(manager.catchUpItemCount, 0, "Opening a post must not announce new matches")

        let original = UNNotificationRequest(identifier: identifier, content: UNMutableNotificationContent(), trigger: nil)
        XCTAssertFalse(NotificationManager.isReviewUpdate(original))
    }

    @MainActor
    func testRollingSummaryDropsAgedOutPostsAndCapsItsSize() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }
        let suiteName = "FeedMergingTests.rolling-bounds.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, notificationQueueDefaults: defaults,
                                          notificationQueueProfileIDProvider: { profileID }, nowProvider: { now })
        let term = WatchTerm(id: "rolling-bounds", keyword: "Rolling Bounds", notify_on_new: true)

        let burst = (1...150).map { notificationItem(index: $0, term: term, now: now) }
        await manager.notifyForNewItems(burst, terms: [term], includeAttachments: false)
        let identifier = try XCTUnwrap(center.requests.first?.identifier)
        XCTAssertEqual(center.requests.first?.content.userInfo["new_count"] as? Int, 100)
        XCTAssertEqual(center.requests.first?.content.targetContentIdentifier, burst[149].id,
                       "The cap keeps the newest posts")
        center.deliverRequest(identifier: identifier)

        // Unopened posts age out of the summary once the merge could no
        // longer notify them, instead of inflating every later count.
        now.addTimeInterval(4 * 24 * 60 * 60)
        let fresh = notificationItem(index: 1_000, term: term, now: now)
        await manager.notifyForNewItems([fresh], terms: [term], includeAttachments: false)
        XCTAssertEqual(center.requests.first?.content.userInfo["new_count"] as? Int, 1)
        center.deliverRequest(identifier: identifier)

        now.addTimeInterval(4 * 24 * 60 * 60)
        await manager.drainQueuedIndividualNotifications()
        XCTAssertFalse(center.deliveredIdentifiers.contains(identifier),
                       "A summary whose posts have all aged out is removed")
    }

    private func notificationItem(index: Int, term: WatchTerm, now: Date) -> FeedItem {
        let timestamp = iso8601String(from: now.addingTimeInterval(TimeInterval(index)))
        return FeedItem(id: "news:\(term.id)-\(index)", platform: "news", url: "https://example.com/\(term.id)/\(index)",
                        title: "Match \(index)", content_text: nil, author: nil, thumbnail_url: nil,
                        media_type: "article", published_at: timestamp, watch_term_keyword: term.keyword,
                        fetched_at: timestamp)
    }

    @MainActor
    func testNotificationQueuePreservesOverflowUntilPendingCapacityIsAvailable() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 22 * 60, endMinuteOfDay: 8 * 60).save()
        defer { previousQuietHours.save() }

        let suiteName = "FeedMergingTests.notification-overflow.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        NotificationDeliverySettings(groupedByKeyword: false).save(defaults: defaults)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(
            center: center,
            notificationQueueDefaults: defaults,
            notificationQueueProfileIDProvider: { profileID },
            maximumPendingNotificationRequests: 3
        )
        let term = WatchTerm(id: "capacity", keyword: "Capacity Oshi", notify_on_new: true)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let items = (1...5).map { index in
            FeedItem(
                id: "news:capacity-\(index)", platform: "news", url: "https://example.com/capacity-\(index)",
                title: "Capacity item \(index)", content_text: nil, author: nil, thumbnail_url: nil,
                media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
                fetched_at: nowString
            )
        }

        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)

        XCTAssertEqual(center.requests.count, 3)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 2)

        let freedIdentifiers = center.requests.prefix(2).map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: freedIdentifiers)
        let relaunchedManager = NotificationManager(
            center: center,
            notificationQueueDefaults: defaults,
            notificationQueueProfileIDProvider: { profileID },
            maximumPendingNotificationRequests: 3
        )
        await relaunchedManager.refreshAuthorizationStatus()
        await relaunchedManager.drainQueuedIndividualNotifications()

        XCTAssertEqual(center.requests.count, 3)
        XCTAssertEqual(relaunchedManager.queuedIndividualNotificationCount, 0)
        XCTAssertEqual(
            Set(freedIdentifiers).union(center.requests.map(\.identifier)),
            Set((1...5).map { "oshireader-new-term-capacity-news:capacity-\($0)" })
        )
    }

    @MainActor
    func testNotificationQueueContinuesSpacingAcrossRefreshes() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 22 * 60, endMinuteOfDay: 8 * 60).save()
        defer { previousQuietHours.save() }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, nowProvider: { now })
        let term = WatchTerm(id: "serial", keyword: "Serial Oshi", notify_on_new: true)
        let nowString = ISO8601DateFormatter().string(from: now)
        func item(_ index: Int) -> FeedItem {
            FeedItem(
                id: "news:serial-\(index)", platform: "news", url: "https://example.com/serial-\(index)",
                title: "Serial item \(index)", content_text: nil, author: nil, thumbnail_url: nil,
                media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
                fetched_at: nowString
            )
        }

        // First refresh spends the whole immediate burst on item 1; item 2
        // already has to stagger.
        await manager.notifyForNewItems([item(1), item(2)], terms: [term], includeAttachments: false)
        // A second refresh moments later has no burst budget left (item 2's
        // staggered delivery is still pending), so items 3 and 4 continue the
        // 15s stagger instead of firing right away.
        await manager.notifyForNewItems([item(3), item(4)], terms: [term], includeAttachments: false)

        XCTAssertEqual(center.requests.count, 4)
        XCTAssertEqual(center.requests.prefix(1).filter { $0.trigger == nil }.count, 1)
        let intervals = center.requests.compactMap {
            ($0.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval
        }
        XCTAssertEqual(intervals.count, 3)
        XCTAssertEqual(intervals[0], 15, accuracy: 0.1)
        XCTAssertEqual(intervals[1] - intervals[0], 15, accuracy: 0.1)
        XCTAssertEqual(intervals[2] - intervals[1], 15, accuracy: 0.1)
    }

    @MainActor
    func testNotificationSpacingSurvivesDeliveredRequestLeavingPendingQueue() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, nowProvider: { now })
        let term = WatchTerm(id: "delivered-spacing", keyword: "Spacing", notify_on_new: true)
        func item(_ id: String) -> FeedItem {
            FeedItem(
                id: id, platform: "news", url: "https://example.com/\(id)", title: id,
                content_text: nil, author: nil, thumbnail_url: nil, media_type: "article",
                published_at: ISO8601DateFormatter().string(from: now),
                watch_term_keyword: term.keyword, fetched_at: ISO8601DateFormatter().string(from: now)
            )
        }
        await manager.notifyForNewItems([item("first")], terms: [term], includeAttachments: false)
        XCTAssertNil(try XCTUnwrap(center.requests.first).trigger)
        // Model Notification Center delivering the first request, which removes
        // it from pending requests before another refresh discovers an item.
        center.removeAllPendingNotificationRequests()
        now = now.addingTimeInterval(2)
        await manager.notifyForNewItems([item("second")], terms: [term], includeAttachments: false)
        // The just-delivered send drew down the burst budget, so the second
        // item is still spaced a full 15s after the first (2s of which has
        // already elapsed) rather than firing immediately.
        XCTAssertEqual(
            try XCTUnwrap(center.requests.last?.trigger as? UNTimeIntervalNotificationTrigger).timeInterval,
            13, accuracy: 0.01
        )
    }

    @MainActor
    func testImmediateBurstCooldownSurvivesRelaunch() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }

        let suiteName = "FeedMergingTests.notification-cooldown.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        NotificationDeliverySettings(groupedByKeyword: false).save(defaults: defaults)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()

        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        func makeManager() -> NotificationManager {
            NotificationManager(
                center: center,
                notificationQueueDefaults: defaults,
                notificationQueueProfileIDProvider: { profileID },
                nowProvider: { now }
            )
        }
        let term = WatchTerm(id: "cooldown", keyword: "Cooldown", notify_on_new: true)
        func item(_ id: String) -> FeedItem {
            FeedItem(
                id: id, platform: "news", url: "https://example.com/\(id)", title: id,
                content_text: nil, author: nil, thumbnail_url: nil, media_type: "article",
                published_at: ISO8601DateFormatter().string(from: now),
                watch_term_keyword: term.keyword, fetched_at: ISO8601DateFormatter().string(from: now)
            )
        }

        // First refresh spends the whole immediate burst with no staggered tail.
        await makeManager().notifyForNewItems([item("a")], terms: [term], includeAttachments: false)
        XCTAssertEqual(center.requests.filter { $0.trigger == nil }.count, 1)

        // Model iOS delivering it (it leaves the pending queue) and
        // terminating the app moments later.
        center.removeAllPendingNotificationRequests()
        now = now.addingTimeInterval(2)

        // A fresh manager (relaunch) reloads the persisted delivery anchor, so
        // the next refresh inside the cooldown still staggers instead of
        // releasing a second immediate burst.
        await makeManager().notifyForNewItems([item("d")], terms: [term], includeAttachments: false)
        let scheduled = try XCTUnwrap(center.requests.first {
            $0.identifier == "oshireader-new-term-cooldown-d"
        })
        XCTAssertNotNil(
            scheduled.trigger,
            "a relaunch within the cooldown window must not release a fresh instant burst"
        )
        XCTAssertEqual(
            try XCTUnwrap(scheduled.trigger as? UNTimeIntervalNotificationTrigger).timeInterval,
            13, accuracy: 0.01
        )
    }

    @MainActor
    func testDrainIgnoresAnotherProfilesPendingNotifications() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 1320, endMinuteOfDay: 480).save()
        defer { previousQuietHours.save() }

        let suiteName = "FeedMergingTests.notification-profiles.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        NotificationDeliverySettings(groupedByKeyword: false).save(defaults: defaults)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let profileA = UUID()
        let profileB = UUID()
        var activeProfile = profileA
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(
            center: center,
            notificationQueueDefaults: defaults,
            notificationQueueProfileIDProvider: { activeProfile },
            nowProvider: { now }
        )
        let term = WatchTerm(id: "shared-term", keyword: "Shared", notify_on_new: true)
        func item(_ id: String) -> FeedItem {
            FeedItem(
                id: id, platform: "news", url: "https://example.com/\(id)", title: id,
                content_text: nil, author: nil, thumbnail_url: nil, media_type: "article",
                published_at: ISO8601DateFormatter().string(from: now),
                watch_term_keyword: term.keyword, fetched_at: ISO8601DateFormatter().string(from: now)
            )
        }

        // Profile A schedules a burst plus a staggered tail.
        await manager.notifyForNewItems(
            (1...6).map { item("a\($0)") }, terms: [term], includeAttachments: false
        )
        XCTAssertEqual(center.requests.filter { $0.trigger != nil }.count, 5)

        // The active profile changes without clearing A's pending requests
        // (e.g. deleting the active profile).
        activeProfile = profileB
        now = now.addingTimeInterval(1)

        await manager.notifyForNewItems([item("b1")], terms: [term], includeAttachments: false)
        let b1 = try XCTUnwrap(center.requests.first {
            $0.identifier == "oshireader-new-term-shared-term-b1"
        })
        XCTAssertNil(
            b1.trigger,
            "profile B's first item should fire immediately despite profile A's still-pending tail"
        )
    }

    @MainActor
    func testNotificationQueueUsesRecordedAbsoluteDeliveryAcrossLaterDrains() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 22 * 60, endMinuteOfDay: 8 * 60).save()
        defer { previousQuietHours.save() }

        let baseNow = Date(timeIntervalSince1970: 1_800_000_000)
        var currentNow = baseNow
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, nowProvider: { currentNow })
        let term = WatchTerm(id: "absolute", keyword: "Absolute Oshi", notify_on_new: true)
        let nowString = ISO8601DateFormatter().string(from: baseNow)
        func item(_ index: Int) -> FeedItem {
            FeedItem(
                id: "news:absolute-\(index)", platform: "news", url: "https://example.com/absolute-\(index)",
                title: "Absolute item \(index)", content_text: nil, author: nil, thumbnail_url: nil,
                media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
                fetched_at: nowString
            )
        }

        // Item 1 spends the immediate burst; item 2 is staggered to t+15.
        await manager.notifyForNewItems(
            [item(1), item(2)], terms: [term], includeAttachments: false
        )
        let immediateIdentifiers = center.requests.filter { $0.trigger == nil }.map(\.identifier)
        XCTAssertEqual(immediateIdentifiers.count, 1)
        center.removePendingNotificationRequests(withIdentifiers: immediateIdentifiers)
        currentNow = baseNow.addingTimeInterval(3)

        await manager.notifyForNewItems([item(3)], terms: [term], includeAttachments: false)

        let third = try XCTUnwrap(center.requests.first {
            $0.identifier == "oshireader-new-term-absolute-news:absolute-3"
        })
        XCTAssertEqual(
            try XCTUnwrap(third.trigger as? UNTimeIntervalNotificationTrigger).timeInterval,
            27,
            accuracy: 0.01,
            "the new request should follow the existing request's absolute t+15 delivery at t+30"
        )
    }

    @MainActor
    func testOverlappingRefreshDoesNotLetPendingDuplicateDisplaceNewItem() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: false, startMinuteOfDay: 22 * 60, endMinuteOfDay: 8 * 60).save()
        defer { previousQuietHours.save() }

        let baseNow = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(
            center: center,
            nowProvider: { baseNow },
            maximumPendingNotificationRequests: 2
        )
        let term = WatchTerm(id: "overlap", keyword: "Overlap Oshi", notify_on_new: true)
        func item(_ index: Int, offset: TimeInterval) -> FeedItem {
            let timestamp = ISO8601DateFormatter().string(from: baseNow.addingTimeInterval(offset))
            return FeedItem(
                id: "news:overlap-\(index)", platform: "news", url: "https://example.com/overlap-\(index)",
                title: "Overlap item \(index)", content_text: nil, author: nil, thumbnail_url: nil,
                media_type: "article", published_at: timestamp, watch_term_keyword: term.keyword,
                fetched_at: timestamp
            )
        }

        let first = item(1, offset: 0)
        let pendingDuplicate = item(2, offset: 1)
        await manager.notifyForNewItems([first, pendingDuplicate], terms: [term], includeAttachments: false)
        center.removePendingNotificationRequests(withIdentifiers: [
            "oshireader-new-term-overlap-news:overlap-1"
        ])

        let newItem = item(3, offset: 2)
        await manager.notifyForNewItems(
            [pendingDuplicate, newItem],
            terms: [term],
            includeAttachments: false
        )

        XCTAssertEqual(
            Set(center.requests.map(\.identifier)),
            [
                "oshireader-new-term-overlap-news:overlap-2",
                "oshireader-new-term-overlap-news:overlap-3"
            ]
        )
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 0)
    }

    @MainActor
    func testQuietHoursQueuesEachItemForIndividualDeliveryAfterWindow() async throws {
        let previousQuietHours = QuietHoursSettings.current()
        QuietHoursSettings(enabled: true, startMinuteOfDay: 22 * 60, endMinuteOfDay: 8 * 60).save()
        defer { previousQuietHours.save() }

        let calendar = Calendar.current
        let fixedNow = try XCTUnwrap(calendar.date(
            bySettingHour: 23,
            minute: 0,
            second: 0,
            of: Date()
        ))
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center, nowProvider: { fixedNow })
        let term = WatchTerm(id: "quiet-individual", keyword: "Quiet Oshi", notify_on_new: true)
        let nowString = ISO8601DateFormatter().string(from: fixedNow)
        let items = (1...2).map { index in
            FeedItem(
                id: "news:quiet-individual-\(index)", platform: "news",
                url: "https://example.com/quiet-individual-\(index)", title: "Quiet item \(index)",
                content_text: nil, author: nil, thumbnail_url: nil, media_type: "article",
                published_at: nowString, watch_term_keyword: term.keyword, fetched_at: nowString
            )
        }

        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)

        XCTAssertEqual(center.requests.count, 2)
        XCTAssertFalse(center.requests.contains { $0.identifier == "oshireader-quiet-hours-digest" })
        let intervals = center.requests.compactMap {
            ($0.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval
        }
        XCTAssertEqual(intervals.count, 2)
        XCTAssertGreaterThan(intervals[0], 0)
        // Items held for the quiet-hours window don't spend the immediate
        // burst — they still trickle out one spacing apart after it ends.
        XCTAssertEqual(intervals[1] - intervals[0], 15, accuracy: 0.01)
    }

    @MainActor
    func testLocalNotificationShowsTranslatedPostTextButKeepsKeyword() async throws {
        let center = MockNotificationCenter(status: .authorized)
        var translationCalls: [(String, String)] = []
        let manager = NotificationManager(
            center: center,
            alertLanguageProvider: { "en" },
            translateAlertText: { text, language in
                translationCalls.append((text, language))
                return "[\(language)] \(text)"
            }
        )
        let term = WatchTerm(id: "translate", keyword: "推しの名前", notify_on_new: true)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let item = FeedItem(
            id: "news:translate", platform: "news", url: "https://example.com/translate",
            title: "新曲が公開されました", content_text: "ライブの詳細はこちら", author: nil, thumbnail_url: nil,
            media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
            fetched_at: nowString
        )

        await manager.notifyForNewItems([item], terms: [term], includeAttachments: false)

        let content = try XCTUnwrap(center.requests.first?.content)
        XCTAssertEqual(content.title, "推しの名前")
        XCTAssertEqual(content.subtitle, "[en] 新曲が公開されました")
        XCTAssertEqual(content.body, "[en] ライブの詳細はこちら")
        XCTAssertEqual(translationCalls.map(\.1), ["en", "en"])
        // The reader / preview payload keeps the original post text.
        XCTAssertEqual(content.userInfo["item_title"] as? String, "新曲が公開されました")
    }

    @MainActor
    func testSlowTranslationCannotStopAlertsFromBeingScheduled() async throws {
        let center = MockNotificationCenter(status: .authorized)
        var calls = 0
        let manager = NotificationManager(
            center: center,
            alertLanguageProvider: { "en" },
            translateAlertText: { text, _ in
                calls += 1
                try? await Task.sleep(for: .seconds(2))
                return "[en] \(text)"
            }
        )
        let term = WatchTerm(id: "slow-translate", keyword: "推し", notify_on_new: true)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let items = (1...3).map { index in
            FeedItem(
                id: "news:slow-\(index)", platform: "news", url: "https://example.com/slow-\(index)",
                title: "投稿\(index)", content_text: nil, author: nil, thumbnail_url: nil,
                media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
                fetched_at: nowString
            )
        }

        let started = Date()
        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)

        // The 3s budget allows two 2s calls at most; everything still schedules.
        XCTAssertLessThanOrEqual(calls, 2)
        XCTAssertLessThan(Date().timeIntervalSince(started), 6)
        XCTAssertFalse(center.requests.isEmpty)
        let subtitles = center.requests.map(\.content.subtitle)
        XCTAssertTrue(subtitles.contains { !$0.hasPrefix("[en]") }, "\(subtitles)")
    }

    func testNotificationTranslatorSkipsTextAlreadyInAppLanguage() throws {
        let japanese = try XCTUnwrap(NotificationAlertTranslator.targetLanguage(forAppLanguage: "ja")).natural
        let english = try XCTUnwrap(NotificationAlertTranslator.targetLanguage(forAppLanguage: "en")).natural
        let traditional = try XCTUnwrap(NotificationAlertTranslator.targetLanguage(forAppLanguage: "zh-TW")).natural

        XCTAssertNil(NotificationAlertTranslator.sourceLanguageNeedingTranslation("新曲が公開されました", target: japanese))
        XCTAssertEqual(NotificationAlertTranslator.sourceLanguageNeedingTranslation("新曲が公開されました", target: english), .japanese)
        XCTAssertNil(NotificationAlertTranslator.sourceLanguageNeedingTranslation("The new single is out today", target: english))
        XCTAssertEqual(NotificationAlertTranslator.sourceLanguageNeedingTranslation("The new single is out today", target: japanese), .english)
        // Kanji-heavy Japanese with kana must not be read as Chinese.
        XCTAssertEqual(NotificationAlertTranslator.sourceLanguageNeedingTranslation("東京公演の日程が決定しました", target: traditional), .japanese)
        // Japanese mixing in romaji names is still Japanese...
        XCTAssertEqual(NotificationAlertTranslator.detectedLanguage(of: "SixTONES新曲MV公開へ"), .japanese)
        XCTAssertEqual(NotificationAlertTranslator.detectedLanguage(of: "ちゃんみなLIVE TOUR"), .japanese)
        // ...but one kana name in an English sentence doesn't make it Japanese.
        XCTAssertEqual(NotificationAlertTranslator.detectedLanguage(of: "The new single from あいみょん was announced today"), .english)
        XCTAssertNil(NotificationAlertTranslator.sourceLanguageNeedingTranslation("   ", target: english))
        XCTAssertNil(NotificationAlertTranslator.targetLanguage(forAppLanguage: "fr"))
    }

    @MainActor
    func testFeedTranslationSettingIsPerProfileAndTravelsWithProfileSettings() throws {
        let state = FeedTranslationState.shared
        let source = UUID()
        let copy = UUID()
        defer {
            for id in [source, copy] {
                UserDefaults.standard.removeObject(forKey: LocalProfileStore.defaultsKey(FeedTranslationState.enabledKey, profileID: id))
            }
        }

        XCTAssertFalse(state.isEnabled(profileID: source))
        let revision = state.settingRevision
        state.setEnabled(true, profileID: source)
        XCTAssertEqual(state.settingRevision, revision + 1)
        XCTAssertEqual(state.isEnabled(profileID: source), FeedTranslationState.isSupported)
        XCTAssertFalse(state.isEnabled(profileID: copy))

        let settings = LocalProfileSettings.load(profileID: source)
        XCTAssertEqual(settings.translateFeed, true)
        let decoded = try JSONDecoder().decode(LocalProfileSettings.self, from: JSONEncoder().encode(settings))
        decoded.apply(to: copy)
        XCTAssertEqual(state.isEnabled(profileID: copy), FeedTranslationState.isSupported)

        // Settings exported before this key existed still decode.
        let legacy = try JSONDecoder().decode(LocalProfileSettings.self, from: Data(#"{"language":"ja"}"#.utf8))
        XCTAssertNil(legacy.translateFeed)
    }

    @MainActor
    func testFeedTranslationShowOriginalTogglesPerItem() {
        let state = FeedTranslationState.shared
        defer {
            if state.showsOriginal("a") { state.toggleOriginal("a") }
        }
        XCTAssertFalse(state.showsOriginal("a"))
        state.toggleOriginal("a")
        XCTAssertTrue(state.showsOriginal("a"))
        XCTAssertFalse(state.showsOriginal("b"))
        state.toggleOriginal("a")
        XCTAssertFalse(state.showsOriginal("a"))
    }

    func testTranslationDeadlineReturnsFastResultAndGivesUpOnSlowOne() async {
        let fast = await NotificationAlertTranslator.withDeadline(1) { "done" }
        XCTAssertEqual(fast, "done")

        let started = Date()
        let slow = await NotificationAlertTranslator.withDeadline(0.1) {
            try? await Task.sleep(for: .seconds(5))
            return "late"
        }
        XCTAssertNil(slow)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
    }

    func testNotificationTranslatorPreparesCommonSourcesOtherThanAppLanguage() {
        let identifiers: (String) -> [String] = { language in
            NotificationAlertTranslator.sourceLanguagesToPrepare(forAppLanguage: language).map(\.minimalIdentifier)
        }
        XCTAssertEqual(identifiers("ja"), ["en"])
        XCTAssertEqual(identifiers("en"), ["ja"])
        XCTAssertEqual(identifiers("zh-TW"), ["ja", "en"])
        XCTAssertEqual(identifiers("fr"), [])
    }

    @MainActor
    func testLocalNotificationUsesPlusAlertLimitsAndSuppressesDuplicateBody() async throws {
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let term = WatchTerm(id: "layout", keyword: "Layout Oshi", notify_on_new: true)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let longTitle = String(repeating: "T", count: 60)
        let longBody = String(repeating: "B", count: 110)
        let longItem = FeedItem(
            id: "news:long-layout", platform: "news", url: "https://example.com/long-layout",
            title: longTitle, content_text: longBody, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
            fetched_at: nowString
        )

        await manager.notifyForNewItems([longItem], terms: [term], includeAttachments: false)

        let content = try XCTUnwrap(center.requests.first?.content)
        XCTAssertEqual(content.title, "Layout Oshi")
        XCTAssertEqual(content.subtitle.count, 50)
        XCTAssertTrue(content.subtitle.hasSuffix("..."))
        XCTAssertEqual(content.body.count, 100)
        XCTAssertTrue(content.body.hasSuffix("..."))
        XCTAssertEqual(content.userInfo["item_title"] as? String, longTitle)
        XCTAssertEqual(content.userInfo["item_content_text"] as? String, longBody)

        let duplicateItem = FeedItem(
            id: "news:duplicate-layout", platform: "news", url: "https://example.com/duplicate-layout",
            title: "Same preview", content_text: "Same preview", author: nil, thumbnail_url: nil,
            media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
            fetched_at: nowString
        )
        await manager.notifyForNewItems([duplicateItem], terms: [term], includeAttachments: false)

        XCTAssertEqual(center.requests.last?.content.subtitle, "Same preview")
        XCTAssertEqual(center.requests.last?.content.body, "")
    }

    @MainActor
    func testBackendPushTermFallsBackLocallyWhenAPNSIsNotRegistered() async {
        PlusStore.shared.setPushDeliveryStateForTesting(.active)
        defer { PlusStore.shared.setPushDeliveryStateForTesting(.inactive) }
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let term = WatchTerm(
            id: "backend-push",
            keyword: "Push Oshi",
            notify_on_new: true,
            backendTermID: 42
        )
        let now = ISO8601DateFormatter().string(from: Date())
        let item = FeedItem(
            id: "news:push", platform: "news", url: "https://example.com/push",
            title: "Push Oshi update", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: now, watch_term_keyword: term.keyword,
            fetched_at: now
        )

        await manager.notifyForNewItems([item], terms: [term])

        XCTAssertEqual(center.requests.count, 1)
    }

    func testPaidNotificationOwnershipRequiresBindingActiveDeliveryAndRegisteredAPNS() {
        let backendTerm = WatchTerm(
            id: "backend-routing",
            keyword: "Backend Oshi",
            notify_on_new: true,
            backendTermID: 44
        )
        let localTerm = WatchTerm(
            id: "local-routing",
            keyword: "Local Oshi",
            notify_on_new: true
        )
        let mutedTerm = WatchTerm(
            id: "muted-routing",
            keyword: "Muted Oshi",
            notify_on_new: false,
            backendTermID: 45
        )

        XCTAssertFalse(NotificationManager.shouldScheduleLocalNotification(
            for: backendTerm,
            pushDeliveryState: .active,
            hasRegisteredAPNSDevice: true
        ))
        XCTAssertTrue(NotificationManager.shouldScheduleLocalNotification(
            for: backendTerm,
            pushDeliveryState: .active,
            hasRegisteredAPNSDevice: false
        ))
        XCTAssertTrue(NotificationManager.shouldScheduleLocalNotification(
            for: backendTerm,
            pushDeliveryState: .inactive,
            hasRegisteredAPNSDevice: true
        ))
        XCTAssertTrue(NotificationManager.shouldScheduleLocalNotification(
            for: backendTerm,
            pushDeliveryState: .selectionRequired,
            hasRegisteredAPNSDevice: true
        ))
        XCTAssertTrue(NotificationManager.shouldScheduleLocalNotification(
            for: localTerm,
            pushDeliveryState: .active,
            hasRegisteredAPNSDevice: true
        ))
        XCTAssertFalse(NotificationManager.shouldScheduleLocalNotification(
            for: mutedTerm,
            pushDeliveryState: .inactive,
            hasRegisteredAPNSDevice: false
        ))
    }

    @MainActor
    func testPausedBackendPushTermFallsBackToLocalNotification() async {
        PlusStore.shared.setPushDeliveryStateForTesting(.selectionRequired)
        defer { PlusStore.shared.setPushDeliveryStateForTesting(.inactive) }
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let term = WatchTerm(
            id: "paused-backend-push",
            keyword: "Fallback Oshi",
            notify_on_new: true,
            backendTermID: 43
        )
        let now = ISO8601DateFormatter().string(from: Date())
        let item = FeedItem(
            id: "news:fallback", platform: "news", url: "https://example.com/fallback",
            title: "Fallback Oshi update", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: now, watch_term_keyword: term.keyword,
            fetched_at: now
        )

        await manager.notifyForNewItems([item], terms: [term])

        XCTAssertEqual(center.requests.count, 1)
    }

    @MainActor
    func testTwitterPublicIndexItemsStayFeedOnly() async {
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let term = WatchTerm(id: "twitter-index", keyword: "Index Oshi", notify_on_new: true)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let item = FeedItem(
            id: "twitter:index-result",
            platform: "twitter",
            url: "https://news.google.com/rss/articles/index-result",
            title: "Index Oshi posted an update - x.com",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "text",
            published_at: nowString,
            watch_term_keyword: term.keyword,
            fetched_at: nowString,
            source: IngestionService.twitterPublicIndexSource
        )

        await manager.notifyForNewItems([item], terms: [term])

        XCTAssertTrue(center.requests.isEmpty)
    }

    @MainActor
    func testUnverifiedDateGoogleNewsItemsStayFeedOnly() async {
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let term = WatchTerm(id: "stale-index", keyword: "Stale Oshi", notify_on_new: true)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let item = FeedItem(
            id: "5ch:stale-thread",
            platform: "5ch",
            url: "https://news.google.com/rss/articles/stale-thread",
            title: "Stale Oshi thread",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "text",
            published_at: nowString,
            watch_term_keyword: term.keyword,
            fetched_at: nowString,
            source: IngestionService.unverifiedDateGoogleNewsSource
        )

        await manager.notifyForNewItems([item], terms: [term])

        XCTAssertTrue(center.requests.isEmpty)
    }

    @MainActor
    func testFiveChThreadCreationFallbackItemsStayFeedOnly() async {
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let term = WatchTerm(id: "5ch-created", keyword: "Created Oshi", notify_on_new: true)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let item = FeedItem(
            id: "2ch.sc:toro.2ch.sc:nogizaka:1787000000",
            platform: "5ch",
            url: "https://toro.2ch.sc/test/read.cgi/nogizaka/1787000000/",
            title: "Created Oshi thread",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "text",
            published_at: nowString,
            watch_term_keyword: term.keyword,
            fetched_at: nowString,
            source: IngestionService.fiveChThreadCreatedSource
        )

        await manager.notifyForNewItems([item], terms: [term])

        XCTAssertTrue(center.requests.isEmpty)
    }

    @MainActor
    func testLocalDigestDoesNotScheduleWithoutNotificationPermission() async throws {
        let center = MockNotificationCenter(status: .notDetermined)
        let manager = NotificationManager(center: center)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let term = WatchTerm(id: "needs-permission", keyword: "Permission Oshi", notify_on_new: true)
        let item = FeedItem(
            id: "news:needs-permission", platform: "news", url: "https://example.com/permission",
            title: "Permission", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
            fetched_at: nowString
        )

        await manager.notifyForNewItems([item], terms: [term])

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertEqual(center.authorizationRequestCount, 0)
    }

    @MainActor
    func testLocalDigestDoesNotScheduleWhenNotificationsDenied() async throws {
        let center = MockNotificationCenter(status: .denied, grantsAuthorization: false)
        let manager = NotificationManager(center: center)
        await manager.refreshAuthorizationStatus()
        let nowString = ISO8601DateFormatter().string(from: Date())
        let term = WatchTerm(id: "denied", keyword: "Denied Oshi", notify_on_new: true)
        let item = FeedItem(
            id: "news:denied", platform: "news", url: "https://example.com/denied",
            title: "Denied", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
            fetched_at: nowString
        )

        await manager.notifyForNewItems([item], terms: [term])

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertEqual(center.authorizationRequestCount, 0)
    }

    @MainActor
    func testRepeatedIndividualItemReplacesPendingNotification() async throws {
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let term = WatchTerm(id: "digest", keyword: "Digest Oshi", notify_on_new: true)
        let item = FeedItem(
            id: "news:digest", platform: "news", url: "https://example.com/digest",
            title: "Digest", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
            fetched_at: nowString
        )

        await manager.notifyForNewItems([item], terms: [term])
        let originalDelivery = try XCTUnwrap(center.requests.first?.content.userInfo["oshireader_local_scheduled_delivery_at"] as? TimeInterval)
        await manager.notifyForNewItems([item], terms: [term])

        XCTAssertEqual(center.requests.count, 1)
        XCTAssertEqual(center.requests.first?.identifier, "oshireader-new-term-digest-news:digest")
        XCTAssertEqual(center.requests.first?.content.userInfo["oshireader_local_scheduled_delivery_at"] as? TimeInterval,
                       originalDelivery, "A duplicate must not postpone the original delivery")
    }

    @MainActor
    func testRenamedTermKeepsStableNotificationIdentifier() async throws {
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let original = WatchTerm(id: "stable-term", keyword: "Original Oshi", notify_on_new: true)
        let renamed = WatchTerm(id: original.id, keyword: "Renamed Oshi", notify_on_new: true)

        let originalItem = FeedItem(
            id: "news:same-item", platform: "news", url: "https://example.com/same-item",
            title: "Original", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: nowString, watch_term_keyword: original.keyword,
            fetched_at: nowString
        )
        let renamedItem = FeedItem(
            id: "news:same-item", platform: "news", url: "https://example.com/same-item",
            title: "Renamed", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: nowString, watch_term_keyword: renamed.keyword,
            fetched_at: nowString
        )

        await manager.notifyForNewItems([originalItem], terms: [original])
        await manager.notifyForNewItems([renamedItem], terms: [renamed])

        XCTAssertEqual(center.requests.count, 1)
        XCTAssertEqual(center.requests.first?.identifier, "oshireader-new-term-stable-term-news:same-item")
    }

    @MainActor
    func testTermNotificationCanBeClearedByStableID() async {
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let term = WatchTerm(id: "term-to-clear", keyword: "Clear Oshi", notify_on_new: true)
        let items = [
            FeedItem(
                id: "news:clear-1", platform: "news", url: "https://example.com/clear-1",
                title: "One", content_text: nil, author: nil, thumbnail_url: nil,
                media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
                fetched_at: nowString
            ),
            FeedItem(
                id: "news:clear-2", platform: "news", url: "https://example.com/clear-2",
                title: "Two", content_text: nil, author: nil, thumbnail_url: nil,
                media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
                fetched_at: nowString
            )
        ]
        await manager.notifyForNewItems(items, terms: [term])
        center.deliveredIdentifiers = center.requests.map(\.identifier)

        await manager.clearNotification(forTermID: "term-to-clear")

        XCTAssertEqual(
            Set(center.removedPendingIdentifiers.last ?? []),
            Set(["oshireader-new-term-term-to-clear-news:clear-1", "oshireader-new-term-term-to-clear-news:clear-2"])
        )
        XCTAssertEqual(
            Set(center.removedDeliveredIdentifiers.last ?? []),
            Set(["oshireader-new-term-term-to-clear-news:clear-1", "oshireader-new-term-term-to-clear-news:clear-2"])
        )
    }

    @MainActor
    func testClearDuringNotificationSchedulingDropsStaleRequests() async throws {
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        center.onAuthorizationStatus = {
            manager.clearLocalNotifications()
        }
        let nowString = ISO8601DateFormatter().string(from: Date())
        let term = WatchTerm(id: "notify", keyword: "Notify Oshi", notify_on_new: true)
        let item = FeedItem(
            id: "youtube:notify-stale", platform: "youtube", url: "https://youtube.com/watch?v=notify-stale",
            title: "Stale notification", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "video", published_at: nowString, watch_term_keyword: term.keyword,
            fetched_at: nowString,
            source: "youtube_scrape"
        )

        await manager.notifyForNewItems([item], terms: [term])

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertGreaterThanOrEqual(center.removeAllPendingCount, 1)
        XCTAssertGreaterThanOrEqual(center.removeAllDeliveredCount, 1)
    }

    @MainActor
    func testMergeItemsOnlyNotifiesForNewItems() throws {
        let nowString = ISO8601DateFormatter().string(from: Date())
        let item = FeedItem(
            id: "youtube:notify-once",
            platform: "youtube",
            url: "https://youtube.com/watch?v=notify-once",
            title: "Notify once",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "video",
            published_at: nowString,
            watch_term_keyword: "Notify Oshi",
            fetched_at: nowString,
            source: "youtube_scrape"
        )

        XCTAssertEqual(db.mergeItems(newItems: [item]), 1)
        XCTAssertEqual(db.mergeItems(newItems: [item]), 0)
    }

    @MainActor
    func testMergeItemsCanHandNotificationWorkToBackgroundCoordinator() {
        let nowString = ISO8601DateFormatter().string(from: Date())
        let existing = FeedItem(
            id: "news:existing", platform: "news", url: "https://example.com/existing",
            title: "Existing", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: nowString, watch_term_keyword: "Existing",
            fetched_at: nowString
        )
        let incoming = FeedItem(
            id: "news:incoming", platform: "news", url: "https://example.com/incoming",
            title: "Incoming", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: nowString, watch_term_keyword: "Incoming",
            fetched_at: nowString
        )
        XCTAssertEqual(db.mergeItems(newItems: [existing]), 1)
        var handedOffItems = [FeedItem]()

        XCTAssertEqual(db.mergeItems(newItems: [incoming], notificationHandler: { items, _ in
            handedOffItems = items
        }), 1)

        XCTAssertEqual(handedOffItems.map(\.id), [incoming.id])
    }

    @MainActor
    func testVerifiedFiveChReplyUpdateNotifiesOnceWithoutIncreasingAddedCount() {
        let formatter = ISO8601DateFormatter()
        let oldDate = formatter.string(from: Date().addingTimeInterval(-3600))
        let newDate = formatter.string(from: Date())
        let existing = FeedItem(
            id: "2ch.sc:toro.2ch.sc:nogizaka:1787000000",
            platform: "5ch",
            url: "https://toro.2ch.sc/test/read.cgi/nogizaka/1787000000/",
            title: "Reply Oshi thread",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "text",
            published_at: oldDate,
            watch_term_keyword: "Reply Oshi",
            fetched_at: oldDate,
            source: IngestionService.fiveChVerifiedActivitySource
        )
        let updated = existing.with(
            published_at: newDate,
            fetched_at: newDate,
            source: IngestionService.fiveChVerifiedActivitySource
        )
        db.setSubscribedPlatforms(platforms: ["5ch"])
        db.feedItems = [existing]
        var handedOffItems = [FeedItem]()

        let first = db.mergeItemsResult(newItems: [updated], notificationHandler: { items, _ in
            handedOffItems.append(contentsOf: items)
        })
        let second = db.mergeItemsResult(newItems: [updated], notificationHandler: { items, _ in
            handedOffItems.append(contentsOf: items)
        })

        XCTAssertEqual(first.addedCount, 0)
        XCTAssertTrue(first.didMutate)
        XCTAssertEqual(second.addedCount, 0)
        XCTAssertFalse(second.didMutate)
        XCTAssertEqual(handedOffItems.map(\.id), [existing.id])
        XCTAssertEqual(db.feedItems.first?.published_at, newDate)
    }

    @MainActor
    func testVerifiedFiveChReplyUpdateRefreshesFeedAndNotificationPreview() {
        let formatter = ISO8601DateFormatter()
        let oldDate = formatter.string(from: Date().addingTimeInterval(-3600))
        let newDate = formatter.string(from: Date())
        let existing = FeedItem(
            id: "2ch.sc:toro.2ch.sc:nogizaka:1787000001",
            platform: "5ch",
            url: "https://toro.2ch.sc/test/read.cgi/nogizaka/1787000001/",
            title: "Preview Oshi original discussion title",
            content_text: "Original preview",
            author: "Original author",
            thumbnail_url: "https://example.com/original.jpg",
            media_type: "article",
            published_at: oldDate,
            watch_term_keyword: "Preview Oshi",
            fetched_at: oldDate,
            source: IngestionService.fiveChVerifiedActivitySource
        )
        let updated = existing.with(
            url: "https://toro.2ch.sc/test/read.cgi/nogizaka/1787000001/latest",
            title: "Preview Oshi updated",
            content_text: "Latest reply preview",
            author: "Updated author",
            thumbnail_url: "https://example.com/updated.jpg",
            media_type: "text",
            published_at: newDate,
            fetched_at: newDate,
            source: IngestionService.fiveChVerifiedActivitySource
        )
        db.setSubscribedPlatforms(platforms: ["5ch"])
        db.feedItems = [existing]
        var handedOffItems = [FeedItem]()

        let result = db.mergeItemsResult(newItems: [updated], notificationHandler: { items, _ in
            handedOffItems = items
        })

        XCTAssertEqual(result.addedCount, 0)
        XCTAssertTrue(result.didMutate)
        let merged = db.feedItems.first
        XCTAssertEqual(merged?.url, updated.url)
        XCTAssertEqual(merged?.title, updated.title)
        XCTAssertEqual(merged?.content_text, updated.content_text)
        XCTAssertEqual(merged?.author, updated.author)
        XCTAssertEqual(merged?.thumbnail_url, updated.thumbnail_url)
        XCTAssertEqual(merged?.media_type, updated.media_type)
        XCTAssertEqual(handedOffItems, merged.map { [$0] } ?? [])
    }

    @MainActor
    func testFiveChReplyUpdateRejectsOlderAndUnverifiedActivityNotifications() {
        let formatter = ISO8601DateFormatter()
        let currentDate = formatter.string(from: Date())
        let oldDate = formatter.string(from: Date().addingTimeInterval(-3600))
        let futureDate = formatter.string(from: Date().addingTimeInterval(60))
        let existing = FeedItem(
            id: "2ch.sc:toro.2ch.sc:nogizaka:1787000000",
            platform: "5ch",
            url: "https://toro.2ch.sc/test/read.cgi/nogizaka/1787000000/",
            title: "Quiet Oshi thread",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "text",
            published_at: currentDate,
            watch_term_keyword: "Quiet Oshi",
            fetched_at: currentDate,
            source: IngestionService.fiveChVerifiedActivitySource
        )
        db.setSubscribedPlatforms(platforms: ["5ch"])
        db.feedItems = [existing]
        var handedOffItems = [FeedItem]()

        _ = db.mergeItemsResult(newItems: [existing.with(
            published_at: oldDate,
            fetched_at: oldDate,
            source: IngestionService.fiveChVerifiedActivitySource
        )], notificationHandler: { items, _ in
            handedOffItems.append(contentsOf: items)
        })
        _ = db.mergeItemsResult(newItems: [existing.with(
            published_at: futureDate,
            fetched_at: currentDate,
            source: IngestionService.fiveChThreadCreatedSource
        )], notificationHandler: { items, _ in
            handedOffItems.append(contentsOf: items)
        })

        XCTAssertTrue(handedOffItems.isEmpty)
        XCTAssertEqual(db.feedItems.first?.published_at, futureDate)
    }

    @MainActor
    func testVerifiedFiveChInitialLoadDoesNotNotify() {
        let nowString = ISO8601DateFormatter().string(from: Date())
        let item = FeedItem(
            id: "2ch.sc:toro.2ch.sc:nogizaka:1787000000",
            platform: "5ch",
            url: "https://toro.2ch.sc/test/read.cgi/nogizaka/1787000000/",
            title: "Initial Oshi thread",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "text",
            published_at: nowString,
            watch_term_keyword: "Initial Oshi",
            fetched_at: nowString,
            source: IngestionService.fiveChVerifiedActivitySource
        )
        db.setSubscribedPlatforms(platforms: ["5ch"])
        var handedOffItems = [FeedItem]()

        XCTAssertEqual(db.mergeItems(newItems: [item], notificationHandler: { items, _ in
            handedOffItems.append(contentsOf: items)
        }), 1)

        XCTAssertTrue(handedOffItems.isEmpty)
    }

    @MainActor
    func testPrunedFiveChReplyUpdateDoesNotNotify() {
        let formatter = ISO8601DateFormatter()
        let futureBase = Date().addingTimeInterval(30 * 86400)
        let oldDate = formatter.string(from: Date().addingTimeInterval(-7200))
        let updatedDate = formatter.string(from: Date().addingTimeInterval(-3600))
        let targetID = "2ch.sc:toro.2ch.sc:nogizaka:1787000000"
        let target = FeedItem(
            id: targetID,
            platform: "5ch",
            url: "https://toro.2ch.sc/test/read.cgi/nogizaka/1787000000/",
            title: "Pruned Oshi thread",
            content_text: nil,
            author: nil,
            thumbnail_url: nil,
            media_type: "text",
            published_at: oldDate,
            watch_term_keyword: "Pruned Oshi",
            fetched_at: oldDate,
            source: IngestionService.fiveChVerifiedActivitySource
        )
        db.setSubscribedPlatforms(platforms: ["5ch"])
        db.feedItems = (0..<600).map { index in
            let date = formatter.string(from: futureBase.addingTimeInterval(TimeInterval(-index)))
            return FeedItem(
                id: "5ch:newer:\(index)", platform: "5ch",
                url: "https://example.com/5ch/\(index)", title: "Newer \(index)",
                content_text: nil, author: nil, thumbnail_url: nil, media_type: "text",
                published_at: date, watch_term_keyword: "Pruned Oshi", fetched_at: date,
                source: IngestionService.fiveChVerifiedActivitySource
            )
        } + [target]
        var handedOffItems = [FeedItem]()

        let result = db.mergeItemsResult(newItems: [target.with(
            published_at: updatedDate,
            fetched_at: updatedDate,
            source: IngestionService.fiveChVerifiedActivitySource
        )], notificationHandler: { items, _ in
            handedOffItems.append(contentsOf: items)
        })

        XCTAssertEqual(result.addedCount, 0)
        XCTAssertTrue(result.didMutate)
        XCTAssertFalse(db.feedItems.contains { $0.id == targetID })
        XCTAssertTrue(handedOffItems.isEmpty)
    }

    @MainActor
    func testMergeResultReportsExistingItemMutationWithoutAddition() {
        let oldDate = "2026-08-13T10:00:00Z"
        let newDate = "2026-08-14T10:00:00Z"
        let original = FeedItem(
            id: "news:refresh-existing", platform: "news", url: "https://example.com/refresh-existing",
            title: "Old", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: oldDate, watch_term_keyword: "Refresh",
            fetched_at: oldDate
        )
        let refreshed = FeedItem(
            id: original.id, platform: original.platform, url: original.url,
            title: "A much longer refreshed title", content_text: "Updated", author: nil, thumbnail_url: nil,
            media_type: original.media_type, published_at: newDate, watch_term_keyword: original.watch_term_keyword,
            fetched_at: newDate
        )
        db.feedItems = [original]

        let result = db.mergeItemsResult(newItems: [refreshed])

        XCTAssertEqual(result.addedCount, 0)
        XCTAssertTrue(result.didMutate)
        XCTAssertEqual(db.feedItems.first?.fetched_at, newDate)
    }

    func testBackgroundNotificationBatchSuppressesEntireInitialLoad() {
        let item = FeedItem(
            id: "news:bootstrap", platform: "news", url: "https://example.com/bootstrap",
            title: "Bootstrap", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: "2026-08-14T10:00:00Z",
            watch_term_keyword: "Bootstrap", fetched_at: "2026-08-14T10:00:00Z"
        )
        var batch = BackgroundRefreshNotificationBatch(feedWasEmptyAtStart: true)

        batch.capture([item])

        XCTAssertTrue(batch.survivingItems(in: [item]).isEmpty)
    }

    func testBackgroundNotificationBatchDropsItemsEvictedByLaterUnits() {
        let evicted = FeedItem(
            id: "news:evicted", platform: "news", url: "https://example.com/evicted",
            title: "Evicted", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: "2026-08-13T10:00:00Z",
            watch_term_keyword: "Cap", fetched_at: "2026-08-14T10:00:00Z"
        )
        let surviving = FeedItem(
            id: "news:surviving", platform: "news", url: "https://example.com/surviving",
            title: "Surviving", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: "2026-08-14T10:00:00Z",
            watch_term_keyword: "Cap", fetched_at: "2026-08-14T10:00:00Z"
        )
        var batch = BackgroundRefreshNotificationBatch(feedWasEmptyAtStart: false)
        batch.capture([evicted, surviving])

        XCTAssertEqual(batch.survivingItems(in: [surviving]).map(\.id), [surviving.id])
    }

    /// Simulates the merge step of a real refresh: ~20 watch terms each
    /// returning ~30 items, merged into a feed already at the 600-item cap.
    private static let perfBatchDateFormatter: ISO8601DateFormatter = ISO8601DateFormatter()

    private static func makeSyntheticRefreshBatch(runID: String, termCount: Int = 20, itemsPerTerm: Int = 30) -> [FeedItem] {
        let platforms = ["news", "tver", "youtube", "yahoonews", "custom"]
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        var items: [FeedItem] = []
        items.reserveCapacity(termCount * itemsPerTerm)
        for termIndex in 0..<termCount {
            let keyword = "Oshi \(termIndex)"
            for itemIndex in 0..<itemsPerTerm {
                let platform = platforms[itemIndex % platforms.count]
                let published = Self.perfBatchDateFormatter.string(from: base.addingTimeInterval(Double(termIndex * itemsPerTerm + itemIndex)))
                items.append(FeedItem(
                    id: "\(platform):\(runID)-\(termIndex)-\(itemIndex)",
                    platform: platform,
                    url: "https://example.com/\(runID)/\(termIndex)/\(itemIndex)",
                    title: "Synthetic item \(termIndex)-\(itemIndex)",
                    content_text: "Body text for perf test item \(termIndex)-\(itemIndex)",
                    author: nil,
                    thumbnail_url: itemIndex.isMultiple(of: 2) ? "https://example.com/thumb.jpg" : nil,
                    media_type: platform == "youtube" ? "video" : "article",
                    published_at: published,
                    watch_term_keyword: keyword,
                    fetched_at: published
                ))
            }
        }
        return items
    }

    @MainActor
    func testMergePerformanceForFullRefreshBatch() throws {
        db.feedItems = Self.makeSyntheticRefreshBatch(runID: "seed", termCount: 20, itemsPerTerm: 30)
        XCTAssertFalse(db.feedItems.isEmpty)

        // Pre-generate batches outside the measured closure — measure()
        // invokes its block 10 times by default, and building the fixture
        // data (date formatting, string interpolation) is test overhead,
        // not part of what we're actually timing.
        let batches = (0..<10).map { Self.makeSyntheticRefreshBatch(runID: "run\($0)", termCount: 20, itemsPerTerm: 30) }
        var runIndex = 0
        measure {
            let batch = batches[runIndex % batches.count]
            runIndex += 1
            _ = db.mergeItemsBatchedResult(newItemsBatches: [batch])
        }
    }

    /// queryFeed's single-slot cache means calling it back-to-back with the
    /// same arguments would only measure a cache hit. Rotating the keyword
    /// across a set of terms the feed actually contains forces a cache miss
    /// (a full computeQueryFeed run) on every call — the shape that
    /// writeWidgetSnapshotNow() hits once per watch term, uncached, on the
    /// main actor.
    @MainActor
    func testQueryFeedPerformanceForFullFeed() throws {
        db.feedItems = Self.makeSyntheticRefreshBatch(runID: "query-perf", termCount: 20, itemsPerTerm: 30)
        XCTAssertEqual(db.feedItems.count, 600)

        var runIndex = 0
        measure {
            let keyword = "Oshi \(runIndex % 20)"
            runIndex += 1
            _ = db.queryFeed(keyword: keyword, days: 0)
        }
    }

    @MainActor
    func testCancelledNotificationTaskDoesNotScheduleRequest() async {
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(center: center)
        let term = WatchTerm(id: "cancelled", keyword: "Cancelled", notify_on_new: true)
        let nowString = ISO8601DateFormatter().string(from: Date())
        let item = FeedItem(
            id: "news:cancelled", platform: "news", url: "https://example.com/cancelled",
            title: "Cancelled", content_text: nil, author: nil, thumbnail_url: nil,
            media_type: "article", published_at: nowString, watch_term_keyword: term.keyword,
            fetched_at: nowString
        )

        let task = Task { await manager.notifyForNewItems([item], terms: [term], includeAttachments: false) }
        task.cancel()
        await task.value

        XCTAssertTrue(center.requests.isEmpty)
    }

    @MainActor
    func testLegacyDigestIsRemovedDuringInitializationEvenWhenNotificationsAreDenied() throws {
        let suiteName = "FeedMergingTests.legacy-digest-migration.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        NotificationDeliverySettings(groupedByKeyword: false).save(defaults: defaults)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        QuietHoursDigestState(
            windowStart: Date().timeIntervalSince1970,
            countsByKeyword: ["Legacy Oshi": 2]
        ).save(defaults: defaults)

        let content = UNMutableNotificationContent()
        content.title = "Legacy digest"
        let legacyRequest = UNNotificationRequest(
            identifier: "oshireader-quiet-hours-digest",
            content: content,
            trigger: nil
        )
        let center = MockNotificationCenter(
            status: .denied,
            grantsAuthorization: false,
            requests: [legacyRequest]
        )

        _ = NotificationManager(
            center: center,
            notificationQueueDefaults: defaults,
            notificationQueueProfileIDProvider: { UUID() }
        )

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertNil(QuietHoursDigestState.load(defaults: defaults))
    }
    @MainActor
    func testReturningToAppConvertsPendingAndOverflowIntoOneCatchUpCount() async throws {
        let suiteName = "FeedMergingTests.catch-up.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        NotificationDeliverySettings(groupedByKeyword: false).save(defaults: defaults)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileID = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let center = MockNotificationCenter(status: .authorized)
        let manager = NotificationManager(
            center: center,
            notificationQueueDefaults: defaults,
            notificationQueueProfileIDProvider: { profileID },
            nowProvider: { now },
            maximumPendingNotificationRequests: 2
        )
        let term = WatchTerm(id: "catch-up", keyword: "Catch Up", notify_on_new: true)
        let timestamp = iso8601String(from: now)
        let items = (1...4).map { index in
            FeedItem(id: "news:catch-up-\(index)", platform: "news", url: "https://example.com/\(index)",
                     title: "Match \(index)", content_text: nil, author: nil, thumbnail_url: nil,
                     media_type: "article", published_at: timestamp, watch_term_keyword: term.keyword,
                     fetched_at: timestamp)
        }
        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)
        XCTAssertEqual(center.requests.count, 2)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 2)

        let hosted = UNNotificationRequest(identifier: "hosted-push", content: UNMutableNotificationContent(), trigger: nil)
        try await center.add(hosted)
        await manager.handleAppBecameActive()

        XCTAssertEqual(manager.catchUpItemCount, 4)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 0)
        XCTAssertEqual(center.requests.map(\.identifier), ["hosted-push"])
        await manager.handleAppBecameActive()
        XCTAssertEqual(manager.catchUpItemCount, 4, "Repeated activation must not recount the same alerts")
    }

    @MainActor
    func testForegroundMatchesScheduleOneBannerPerNewItem() async throws {
        let suiteName = "FeedMergingTests.foreground.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        NotificationDeliverySettings(groupedByKeyword: false).save(defaults: defaults)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let center = MockNotificationCenter(status: .authorized)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let profileID = UUID()
        let manager = NotificationManager(
            center: center,
            notificationQueueDefaults: defaults,
            notificationQueueProfileIDProvider: { profileID },
            nowProvider: { now }
        )
        await manager.handleAppBecameActive()
        let term = WatchTerm(id: "foreground", keyword: "Foreground", notify_on_new: true)
        let timestamp = iso8601String(from: now)
        let item = FeedItem(id: "news:foreground", platform: "news", url: "https://example.com/new",
                            title: "New", content_text: nil, author: nil, thumbnail_url: nil,
                            media_type: "article", published_at: timestamp, watch_term_keyword: term.keyword,
                            fetched_at: timestamp)

        await manager.notifyForNewItems([item], terms: [term], includeAttachments: false)
        await manager.notifyForNewItems([item], terms: [term], includeAttachments: false)

        XCTAssertEqual(center.requests.count, 1)
        XCTAssertEqual(center.requests.first?.content.title, term.keyword)
        XCTAssertEqual(manager.catchUpItemCount, 0)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 0)
    }

    @MainActor
    func testOldQueuedAlertsExpireBeforeLaterDelivery() async throws {
        let suiteName = "FeedMergingTests.stale-alerts.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        NotificationDeliverySettings(groupedByKeyword: false).save(defaults: defaults)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let center = MockNotificationCenter(status: .authorized)
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let profileID = UUID()
        let manager = NotificationManager(
            center: center,
            notificationQueueDefaults: defaults,
            notificationQueueProfileIDProvider: { profileID },
            nowProvider: { now },
            maximumPendingNotificationRequests: 1
        )
        let term = WatchTerm(id: "stale", keyword: "Stale", notify_on_new: true)
        let timestamp = iso8601String(from: now)
        let items = (1...3).map { index in
            FeedItem(id: "news:stale-\(index)", platform: "news", url: "https://example.com/\(index)",
                     title: "Old \(index)", content_text: nil, author: nil, thumbnail_url: nil,
                     media_type: "article", published_at: timestamp, watch_term_keyword: term.keyword,
                     fetched_at: timestamp)
        }
        await manager.notifyForNewItems(items, terms: [term], includeAttachments: false)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 2)
        now.addTimeInterval(25 * 60 * 60)
        center.removePendingNotificationRequests(withIdentifiers: center.requests.map(\.identifier))

        await manager.drainQueuedIndividualNotifications()

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertEqual(manager.queuedIndividualNotificationCount, 0)
        await manager.handleAppBecameActive()
        XCTAssertEqual(manager.catchUpItemCount, 0)
    }
}

private final class MockNotificationCenter: NotificationCenterClient {
    private(set) var status: UNAuthorizationStatus
    private let grantsAuthorization: Bool
    var onAuthorizationStatus: (() async -> Void)?
    var onAdd: ((UNNotificationRequest) async -> Void)?
    private(set) var authorizationRequestCount = 0
    private(set) var requests: [UNNotificationRequest] = []
    private(set) var categories: Set<UNNotificationCategory> = []
    private(set) var removedPendingIdentifiers: [[String]] = []
    private(set) var removedDeliveredIdentifiers: [[String]] = []
    private(set) var removeAllPendingCount = 0
    private(set) var removeAllDeliveredCount = 0

    init(
        status: UNAuthorizationStatus,
        grantsAuthorization: Bool = true,
        requests: [UNNotificationRequest] = []
    ) {
        self.status = status
        self.grantsAuthorization = grantsAuthorization
        self.requests = requests
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await onAuthorizationStatus?()
        return status
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        authorizationRequestCount += 1
        if grantsAuthorization {
            status = .authorized
        }
        return grantsAuthorization
    }

    func add(_ request: UNNotificationRequest) async throws {
        await onAdd?(request)
        requests.removeAll { $0.identifier == request.identifier }
        if request.trigger == nil { deliveredIdentifiers.removeAll { $0 == request.identifier } }
        requests.append(request)
    }

    func deliverRequest(identifier: String) {
        guard requests.contains(where: { $0.identifier == identifier }) else { return }
        requests.removeAll { $0.identifier == identifier }
        deliveredIdentifiers.removeAll { $0 == identifier }
        deliveredIdentifiers.append(identifier)
    }

    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {
        self.categories = categories
    }

    func removeAllPendingNotificationRequests() {
        removeAllPendingCount += 1
        requests.removeAll()
    }

    func removeAllDeliveredNotifications() {
        removeAllDeliveredCount += 1
        deliveredIdentifiers.removeAll()
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        removedPendingIdentifiers.append(identifiers)
        requests.removeAll { identifiers.contains($0.identifier) }
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        removedDeliveredIdentifiers.append(identifiers)
        deliveredIdentifiers.removeAll { identifiers.contains($0) }
    }

    var deliveredIdentifiers: [String] = []

    func pendingNotificationRequests() async -> [UNNotificationRequest] {
        requests
    }

    func deliveredNotificationIdentifiers() async -> [String] {
        deliveredIdentifiers
    }
}
