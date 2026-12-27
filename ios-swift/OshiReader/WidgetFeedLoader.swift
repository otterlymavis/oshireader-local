import Foundation

/// Everything a widget wake needs; never read the app's private profile store.
struct WidgetFeedRequest: Codable, Equatable {
    let profileID: UUID
    let term: WatchTerm
    let platforms: [String]
    let hiddenItemKeys: Set<String>
}

enum WidgetFeedLoader {
    typealias ResponseLoader = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    static let maximumResponseBytes = 1024 * 1024
    private static let maximumItems = 25
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 8
        configuration.httpMaximumConnectionsPerHost = 3
        return URLSession(configuration: configuration)
    }()

    struct SourceRequest {
        let platform: String
        let url: URL
        let source: String
    }

    /// `nil` means every attempted feed failed. A successful empty feed is `[]`.
    static func fetch(
        _ request: WidgetFeedRequest,
        now: Date = Date(),
        loader: ResponseLoader? = nil
    ) async -> [FeedItem]? {
        let sources = sourceRequests(for: request, now: now)
        guard !sources.isEmpty else { return [] }
        let load = loader ?? loadData
        return await withTaskGroup(of: [FeedItem]?.self) { group in
            for source in sources {
                group.addTask {
                    guard !Task.isCancelled else { return nil }
                    var urlRequest = URLRequest(url: source.url, timeoutInterval: 8)
                    urlRequest.cachePolicy = .reloadRevalidatingCacheData
                    urlRequest.setValue(
                        source.platform == "natalie" ? "curl/8.7.1" :
                            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
                        forHTTPHeaderField: "User-Agent"
                    )
                    urlRequest.setValue(
                        PlatformRegistry.definition(for: source.platform)?.newsLocale.acceptLanguage ?? "ja,en;q=0.9",
                        forHTTPHeaderField: "Accept-Language"
                    )
                    do {
                        let (data, response) = try await load(urlRequest)
                        guard !Task.isCancelled,
                              let http = response as? HTTPURLResponse,
                              (200..<300).contains(http.statusCode),
                              data.count <= maximumResponseBytes else { return nil }
                        let delegate = RSSParserDelegate(sourceURL: response.url ?? source.url)
                        let parser = XMLParser(data: data)
                        parser.shouldProcessNamespaces = true
                        parser.delegate = delegate
                        guard parser.parse(), delegate.recognizedFeedRoot else { return nil }
                        return Self.items(from: delegate.items, source: source, request: request, now: now)
                    } catch {
                        return nil
                    }
                }
            }
            var successful = false
            var items = [FeedItem]()
            for await result in group {
                if let result {
                    successful = true
                    items.append(contentsOf: result)
                }
            }
            guard successful else { return nil }
            var seen = Set<String>()
            return Array(items.sorted(by: feedItemSortPrecedes)
                .filter { seen.insert($0.id).inserted }.prefix(maximumItems))
        }
    }

    /// Three parallel feed requests keep a widget reload small. Rotate direct
    /// publisher feeds so a large subscription list gets coverage over time.
    static func sourceRequests(for request: WidgetFeedRequest, now: Date) -> [SourceRequest] {
        guard request.term.is_active,
              request.term.collection_mode != WatchTerm.mediaOnlyCollectionMode,
              !request.term.keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        var platforms = Set(PlatformRegistry.normalizeIDs(request.platforms))
        if request.term.source_mode == .selected {
            let selected = Set(PlatformRegistry.normalizeIDs(request.term.selected_platforms))
            if !selected.isEmpty { platforms.formIntersection(selected) }
        }
        var result = [SourceRequest]()
        if platforms.contains("news"), let url = newsURL(keywords: searchKeywords(request.term)) {
            result.append(SourceRequest(platform: "news", url: url, source: "google_news_unverified_date"))
        }
        let direct = platforms.sorted().flatMap { platform in
            (PublicRSSFeeds.urls[platform] ?? []).compactMap { value -> SourceRequest? in
                guard let url = URL(string: value) else { return nil }
                return SourceRequest(platform: platform, url: url, source: "dedicated_rss")
            }
        }
        if !direct.isEmpty {
            let slot = max(0, Int(now.timeIntervalSince1970 / (15 * 60)))
            for offset in 0..<min(3 - result.count, direct.count) {
                result.append(direct[(slot + offset) % direct.count])
            }
        }
        return result
    }

    private static func searchKeywords(_ term: WatchTerm) -> [String] {
        var seen = Set<String>()
        return Array(([term.keyword] + term.aliases).compactMap { value -> String? in
            let keyword = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !keyword.isEmpty, seen.insert(keyword).inserted else { return nil }
            return keyword
        }.prefix(2))
    }

    private static func newsURL(keywords: [String]) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "news.google.com"
        components.path = "/rss/search"
        let query = keywords.count == 1 ? keywords[0] : "(\(keywords.joined(separator: " OR ")))"
        components.queryItems = [
            URLQueryItem(name: "q", value: "\(query) when:180d"),
            URLQueryItem(name: "hl", value: "ja"),
            URLQueryItem(name: "gl", value: "JP"),
            URLQueryItem(name: "ceid", value: "JP:ja")
        ]
        return components.url
    }

    private static func items(
        from entries: [RssItem],
        source: SourceRequest,
        request: WidgetFeedRequest,
        now: Date
    ) -> [FeedItem] {
        let keywords = searchKeywords(request.term)
        return entries.compactMap { entry in
            guard let title = cleanDisplayText(entry.title),
                  keywords.contains(where: { keywordMatches(loweredHaystack: title.lowercased(), keyword: $0) }),
                  let url = URL(string: entry.link),
                  ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
                  url.host != nil,
                  let publishedAt = entry.pubDate,
                  var publishedDate = parseISO8601Date(publishedAt) else { return nil }
            // Same publisher-specific timestamp correction as host ingestion.
            if source.platform == "realsound", publishedAt.hasSuffix("Z") {
                publishedDate = publishedDate.addingTimeInterval(-9 * 60 * 60)
            }
            guard publishedDate <= now.addingTimeInterval(5 * 60),
                  publishedDate >= now.addingTimeInterval(-180 * 24 * 60 * 60) else { return nil }
            let id = "\(source.platform):\(stableID(entry.link))"
            let keyword = request.term.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !request.hiddenItemKeys.contains("\(id)::\(keyword)") else { return nil }
            return FeedItem(
                id: id, platform: source.platform, url: entry.link,
                title: title, content_text: cleanDisplayText(entry.description),
                author: entry.author, thumbnail_url: entry.thumbnailUrl,
                media_type: "article", published_at: iso8601String(from: publishedDate),
                watch_term_keyword: keyword, fetched_at: iso8601String(from: now), source: source.source
            )
        }
    }

    // Keep URL identity identical to IngestionService, so host import merges
    // widget discoveries with the same item from a later full refresh.
    private static func stableID(_ value: String) -> String {
        let canonical = canonicalURL(value)
        var hash: UInt64 = 14695981039346656037
        for byte in canonical.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return String(hash)
    }

    private static func canonicalURL(_ raw: String) -> String {
        guard var components = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme != nil, components.host != nil else { return raw }
        let trackingKeys: Set<String> = [
            "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content",
            "fbclid", "gclid", "dclid", "mc_cid", "mc_eid", "igshid"
        ]
        components.queryItems = components.queryItems?.filter { !trackingKeys.contains($0.name.lowercased()) }
        if components.queryItems?.isEmpty == true { components.queryItems = nil }
        components.fragment = nil
        components.scheme = components.scheme?.lowercased()
        components.host = components.host?.lowercased()
        if components.path.count > 1 {
            components.path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                .isEmpty ? "/" : components.path.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
        }
        return components.string ?? raw
    }

    private static func loadData(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        // Stop an oversized/error response immediately instead of allowing an
        // unconsumed stream to keep downloading after this reload returns.
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              response.expectedContentLength <= Int64(maximumResponseBytes) else {
            throw URLError(.badServerResponse)
        }
        var data = Data()
        for try await byte in bytes {
            guard !Task.isCancelled else { throw CancellationError() }
            guard data.count < maximumResponseBytes else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return (data, response)
    }
}

enum PublicRSSFeeds {
    static let urls: [String: [String]] = [
        // Publisher feeds already used by the backend-free target remain
        // primary; the shared Plus RSS-first routes below use the same URLs.
        "aera": [
            "https://dot.asahi.com/list/feed/rss4provider-all",
        ],
        "hochi": [
            "https://hochi.news/rss/index.xml",
        ],
        "realsound": [
            "https://realsound.jp/atom.xml",
        ],
        "cinemacafe": [
            "https://www.cinemacafe.net/rss20/index.rdf",
        ],
        "billboardjapan": [
            "https://www.billboard-japan.com/d_news/doc.xml",
        ],
        "soompi": [
            "https://www.soompi.com/feed",
        ],
        "natalie": [
            "https://natalie.mu/music/feed/news",
        ],
        "barks": [
            "https://barks.jp/feed/",
        ],
        "kpopofficial": [
            "https://kpopofficial.com/feed/",
        ],
    ]

}
