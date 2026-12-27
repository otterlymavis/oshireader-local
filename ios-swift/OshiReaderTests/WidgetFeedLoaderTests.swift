import Foundation
import XCTest
@testable import OshiReader

final class WidgetFeedLoaderTests: XCTestCase {
    private let now = parseISO8601Date("2026-12-19T12:00:00Z")!

    private func request(
        platforms: [String] = ["barks"],
        term: WatchTerm = WatchTerm(keyword: "Aiko"),
        hidden: Set<String> = []
    ) -> WidgetFeedRequest {
        WidgetFeedRequest(profileID: UUID(), term: term, platforms: platforms, hiddenItemKeys: hidden)
    }

    private func feed(_ items: [(String, String, String?)]) -> Data {
        let body = items.map { title, link, date in
            """
            <item><title><![CDATA[\(title)]]></title><link><![CDATA[\(link)]]></link>
            <description>Aiko mentioned only in the description</description>
            \(date.map { "<pubDate>\($0)</pubDate>" } ?? "")</item>
            """
        }.joined()
        return Data("<rss version=\"2.0\"><channel>\(body)</channel></rss>".utf8)
    }

    private func loader(_ data: Data, status: Int = 200) -> WidgetFeedLoader.ResponseLoader {
        { request in
            (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    func testRequestBudgetRotatesPublishersAndKeepsEnabledGeneralNews() {
        let input = request(platforms: ["news", "barks", "natalie", "hochi", "aera", "realsound"])
        let first = WidgetFeedLoader.sourceRequests(for: input, now: now)
        let next = WidgetFeedLoader.sourceRequests(for: input, now: now.addingTimeInterval(15 * 60))

        XCTAssertEqual(first.count, 3)
        XCTAssertEqual(first.first?.platform, "news")
        XCTAssertEqual(next.first?.platform, "news")
        XCTAssertNotEqual(first.map(\.platform), next.map(\.platform))
        XCTAssertEqual(Set(first.map(\.platform)).count, 3)
    }

    func testRequestPlannerRespectsSubscriptionSelectionActivityAndMediaMode() {
        let selected = WatchTerm(keyword: "Aiko", source_mode: .selected, selected_platforms: ["barks", "natalie"])
        let requests = WidgetFeedLoader.sourceRequests(
            for: request(platforms: ["news", "barks", "hochi"], term: selected), now: now
        )
        XCTAssertEqual(requests.map(\.platform), ["barks"])

        let inactive = WatchTerm(keyword: "Aiko", is_active: false)
        let media = WatchTerm(keyword: "Aiko", collection_mode: "media_only")
        XCTAssertTrue(WidgetFeedLoader.sourceRequests(for: request(term: inactive), now: now).isEmpty)
        XCTAssertTrue(WidgetFeedLoader.sourceRequests(for: request(term: media), now: now).isEmpty)
        XCTAssertTrue(WidgetFeedLoader.sourceRequests(for: request(platforms: ["youtube", "custom"]), now: now).isEmpty)
    }

    func testAliasMatchesTitleAndKeepsPrimaryWatchTermWithoutUnboundedQueries() async {
        let term = WatchTerm(keyword: "Aiko", aliases: ["Aiko", "愛子", "ThirdAlias"])
        let input = request(platforms: ["news"], term: term)
        let planned = WidgetFeedLoader.sourceRequests(for: input, now: now)
        let query = URLComponents(url: planned[0].url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "q" }?.value
        XCTAssertTrue(query?.contains("愛子") == true)
        XCTAssertFalse(query?.contains("ThirdAlias") == true)
        let data = feed([
            ("愛子 concert announced", "https://example.com/alias", "2026-12-19T10:00:00Z"),
            ("Unrelated title", "https://example.com/unrelated", "2026-12-19T11:00:00Z"),
            ("ThirdAlias concert", "https://example.com/extra", "2026-12-19T11:00:00Z")
        ])

        let result = await WidgetFeedLoader.fetch(input, now: now, loader: loader(data))

        XCTAssertEqual(result?.map(\.url), ["https://example.com/alias"])
        XCTAssertEqual(result?.first?.watch_term_keyword, "Aiko")
        XCTAssertEqual(result?.first?.source, "google_news_unverified_date")
    }

    func testRejectsMissingOldFutureAndUnrelatedEntriesAndSortsNewestFirst() async {
        let data = feed([
            ("Aiko yesterday", "https://example.com/yesterday", "2026-12-18T12:00:00Z"),
            ("Aiko future", "https://example.com/future", "2026-12-19T12:06:00Z"),
            ("Aiko no date", "https://example.com/no-date", nil),
            ("Aiko old", "https://example.com/old", "2026-01-01T12:00:00Z"),
            ("Aiko today", "https://example.com/today", "2026-12-19T11:00:00Z"),
            ("Other singer", "https://example.com/other", "2026-12-19T11:30:00Z")
        ])

        let result = await WidgetFeedLoader.fetch(request(), now: now, loader: loader(data))

        XCTAssertEqual(result?.map(\.url), ["https://example.com/today", "https://example.com/yesterday"])
    }

    func testIDsMatchHostIngestionAndHiddenItemsStayHiddenAcrossTrackingURLs() async throws {
        let input = request()
        let data = feed([
            ("Aiko concert", "https://example.com/concert?utm_source=widget#top", "2026-12-19T11:00:00Z"),
            ("Aiko concert", "https://example.com/concert", "2026-12-19T11:00:00Z")
        ])
        let responseLoader = loader(data)
        let widget = await WidgetFeedLoader.fetch(input, now: now, loader: responseLoader)
        let currentDate = now
        let host = await IngestionService(requestExecutor: responseLoader, now: { currentDate })
            .ingest(term: input.term, platforms: ["barks"])

        XCTAssertEqual(widget?.count, 1)
        XCTAssertEqual(widget?.first?.id, host.first?.id)
        let hiddenKey = "\(try XCTUnwrap(widget?.first?.id))::Aiko"
        let hiddenResult = await WidgetFeedLoader.fetch(request(hidden: [hiddenKey]), now: now, loader: responseLoader)
        XCTAssertEqual(hiddenResult, [])
    }

    /// Exact values: saved posts, hidden posts and backups store these ids, so a
    /// change here would make every known post look new.
    func testPostIDsKeepTheirStoredValues() async {
        let data = feed([("Aiko concert", "HTTPS://Example.com/concert/?id=7&utm_source=x#top", "2026-12-19T11:00:00Z")])
        let input = request()
        let responseLoader = loader(data)
        let currentDate = now
        let widget = await WidgetFeedLoader.fetch(input, now: now, loader: responseLoader)
        let host = await IngestionService(requestExecutor: responseLoader, now: { currentDate })
            .ingest(term: input.term, platforms: ["barks"])

        XCTAssertEqual(widget?.map(\.id), ["barks:4950450235115894742"])
        XCTAssertEqual(host.map(\.id), ["barks:4950450235115894742"])
        XCTAssertEqual(FeedItemIdentity.fnv1a("Aiko"), 3330768762578821193)
    }

    func testDistinguishesSuccessfulEmptyFeedFromTransportAndInvalidPayloadFailures() async {
        let empty = await WidgetFeedLoader.fetch(request(), now: now, loader: loader(feed([])))
        let httpFailure = await WidgetFeedLoader.fetch(request(), now: now, loader: loader(feed([]), status: 503))
        let invalid = await WidgetFeedLoader.fetch(request(), now: now, loader: loader(Data("<html>blocked</html>".utf8)))
        let malformed = await WidgetFeedLoader.fetch(request(), now: now, loader: loader(Data("<rss><channel>".utf8)))

        XCTAssertEqual(empty, [])
        XCTAssertNil(httpFailure)
        XCTAssertNil(invalid)
        XCTAssertNil(malformed)
    }

    func testPartialFailureStillReturnsSuccessfulPublisherItems() async {
        let data = feed([("Aiko concert", "https://example.com/concert", "2026-12-19T11:00:00Z")])
        let result = await WidgetFeedLoader.fetch(request(platforms: ["barks", "hochi"]), now: now) { request in
            XCTAssertLessThanOrEqual(request.timeoutInterval, 8)
            if request.url?.host == "barks.jp" { throw URLError(.timedOut) }
            return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }

        XCTAssertEqual(result?.count, 1)
        XCTAssertEqual(result?.first?.platform, "hochi")
    }

    func testOversizedResponseIsRejectedAndRealSoundDateMatchesHostCorrection() async {
        let oversized = await WidgetFeedLoader.fetch(request(), now: now,
            loader: loader(Data(repeating: 32, count: WidgetFeedLoader.maximumResponseBytes + 1)))
        XCTAssertNil(oversized)

        let data = feed([("Aiko interview", "https://realsound.jp/2026/12/interview.html", "2026-12-19T20:00:00Z")])
        let result = await WidgetFeedLoader.fetch(request(platforms: ["realsound"]), now: now, loader: loader(data))
        XCTAssertEqual(result?.first?.published_at, "2026-12-19T11:00:00Z")
    }
}
