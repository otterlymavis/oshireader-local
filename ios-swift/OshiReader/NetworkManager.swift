import Foundation

private let _bloggerImageRegex = try? NSRegularExpression(
    pattern: #"src="(https?://[^"]+\.(?:png|jpg|jpeg|gif))""#,
    options: .caseInsensitive
)
private let _japaneseScriptRegex = try? NSRegularExpression(pattern: "\\p{Hiragana}|\\p{Katakana}|\\p{Han}")
private let _bloggerThumbSuffixRegex = try? NSRegularExpression(pattern: "/s72-c$")
private enum _ScraperRegex {
    static let titleTag = try? NSRegularExpression(
        pattern: #"<title[^>]*>([^<]{1,240})</title>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    static let metaDescription: [NSRegularExpression] = [
        #"<meta[^>]+name=["']description["'][^>]+content=["']([^"']{1,360})["'][^>]*>"#,
        #"<meta[^>]+content=["']([^"']{1,360})["'][^>]+name=["']description["'][^>]*>"#,
        #"<meta[^>]+property=["']og:description["'][^>]+content=["']([^"']{1,360})["'][^>]*>"#,
        #"<meta[^>]+content=["']([^"']{1,360})["'][^>]+property=["']og:description["'][^>]*>"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
}

struct IrasutoyaImage: Codable, Identifiable, Hashable {
    var id: String { url }
    let url: String
    let thumb: String
    let title: String
}

/// Shared session for repeated per-refresh fetches (feed ingestion, custom
/// URL cards). A dedicated `URLCache` lets `URLSession` revalidate unchanged
/// responses via ETag/Last-Modified instead of re-downloading in full on
/// every refresh, and a higher per-host connection cap avoids requests
/// queuing when multiple watch terms hit the same platform concurrently.
enum IngestionNetworking {
    static let session: URLSession = {
        let cacheDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("IngestionURLCache", isDirectory: true)
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024, diskCapacity: 64 * 1024 * 1024, directory: cacheDirectory)
        // Revalidate rather than serve straight from cache — this session
        // exists to skip re-downloading unchanged bodies via a 304, not to
        // skip the network request itself and risk missing new items.
        configuration.requestCachePolicy = .reloadRevalidatingCacheData
        configuration.httpMaximumConnectionsPerHost = 8
        return URLSession(configuration: configuration)
    }()
}

struct CustomURLScrapeReport {
    let items: [FeedItem]
    let failedCount: Int

    var completed: Bool { failedCount == 0 }
}

/// Direct-to-source network helpers that aren't part of feed ingestion:
/// custom-URL card scraping, the Irasutoya avatar picker, and the Google
/// Translate helper. Feed ingestion lives in `IngestionService`.
class NetworkManager {
    static let shared = NetworkManager()
    private static let customURLConcurrencyLimit = 4

    private init() {}

    // MARK: - Google Translate Helper
    func translateToJapanese(_ text: String) async -> String {
        let isJapanese = _japaneseScriptRegex.flatMap {
            $0.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        } != nil
        if isJapanese { return text }

        let query = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
        let urlString = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=ja&dt=t&q=\(query)"
        guard let url = URL(string: urlString) else { return text }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
               let firstArray = json.first as? [Any] {
                var translatedText = ""
                for chunk in firstArray {
                    if let chunkArray = chunk as? [Any], let string = chunkArray.first as? String {
                        translatedText += string
                    }
                }
                return translatedText.isEmpty ? text : translatedText
            }
        } catch {
            AppLogger.network.error("Translation failed: \(error.localizedDescription)")
        }
        return text
    }

    // MARK: - Irasutoya popular / search
    func getPopularIrasutoya() async throws -> [IrasutoyaImage] {
        let feed1 = "https://www.irasutoya.com/feeds/posts/default?alt=json&max-results=20"
        let categoryQuery = "人物".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "人物"
        let categoryUrl = "https://www.irasutoya.com/feeds/posts/default/-/\(categoryQuery)?alt=json&max-results=15"

        async let fetch1 = fetchBloggerFeed(feed1)
        async let fetch2 = fetchBloggerFeed(categoryUrl)
        let items1 = try await fetch1
        let items2 = (try? await fetch2) ?? []

        var combined = [IrasutoyaImage]()
        var seen = Set<String>()
        for item in items1 + items2 where !seen.contains(item.url) && combined.count < 30 {
            seen.insert(item.url)
            combined.append(item)
        }
        return combined
    }

    func searchIrasutoya(query: String) async throws -> [IrasutoyaImage] {
        let jaQuery = await translateToJapanese(query)
        let escaped = jaQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? jaQuery

        let feedUrl1 = "https://www.irasutoya.com/feeds/posts/default?alt=json&q=\(escaped)&max-results=36&start-index=1"
        let feedUrl2 = "https://www.irasutoya.com/feeds/posts/default?alt=json&q=\(escaped)&max-results=36&start-index=37"

        let items1 = (try? await fetchBloggerFeed(feedUrl1)) ?? []
        let items2 = (try? await fetchBloggerFeed(feedUrl2)) ?? []

        var combined = [IrasutoyaImage]()
        var seen = Set<String>()

        for item in items1 + items2 {
            if !seen.contains(item.url) && combined.count < 72 {
                seen.insert(item.url)
                combined.append(item)
            }
        }
        return combined
    }

    private func fetchBloggerFeed(_ urlString: String) async throws -> [IrasutoyaImage] {
        guard let url = URL(string: urlString) else { return [] }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.5 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            return []
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let feed = json["feed"] as? [String: Any],
              let entries = feed["entry"] as? [[String: Any]] else {
            return []
        }

        var list = [IrasutoyaImage]()
        for entry in entries {
            let titleContainer = entry["title"] as? [String: Any]
            let title = titleContainer?["$t"] as? String ?? ""

            let links = entry["link"] as? [[String: Any]] ?? []
            let altLink = links.first(where: { ($0["rel"] as? String) == "alternate" })?["href"] as? String ?? ""

            var thumb = ""
            if let mediaThumb = entry["media$thumbnail"] as? [String: Any] {
                thumb = mediaThumb["url"] as? String ?? ""
            }
            if thumb.isEmpty, let contentContainer = entry["content"] as? [String: Any],
               let contentHtml = contentContainer["$t"] as? String {
                if let regex = _bloggerImageRegex,
                   let match = regex.firstMatch(in: contentHtml, range: NSRange(contentHtml.startIndex..., in: contentHtml)) {
                    if let range = Range(match.range(at: 1), in: contentHtml) {
                        thumb = String(contentHtml[range])
                    }
                }
            }

            if !altLink.isEmpty && !thumb.isEmpty {
                // Upscale small Blogger thumbnails for the editor picker.
                var upscaled = thumb
                    .replacingOccurrences(of: "/s72-c/", with: "/s400-c/")
                    .replacingOccurrences(of: "/s1600/", with: "/s400/")
                if let regex = _bloggerThumbSuffixRegex {
                    upscaled = regex.stringByReplacingMatches(
                        in: upscaled,
                        range: NSRange(upscaled.startIndex..., in: upscaled),
                        withTemplate: "/s400-c"
                    )
                }
                list.append(IrasutoyaImage(url: altLink, thumb: upscaled, title: title))
            }
        }
        return list
    }

    // MARK: - Custom URL Scraping
    func scrapeCustomUrls(_ urls: [CustomUrl]) async -> [FeedItem] {
        await scrapeCustomUrlsReport(urls).items
    }

    func scrapeCustomUrlsReport(_ urls: [CustomUrl], requestTimeout: TimeInterval = 12) async -> CustomURLScrapeReport {
        guard !urls.isEmpty else { return CustomURLScrapeReport(items: [], failedCount: 0) }

        return await withTaskGroup(of: (item: FeedItem?, succeeded: Bool).self) { group in
            var iterator = urls.makeIterator()
            var running = 0
            var results = [FeedItem]()
            var failedCount = 0

            func add(_ entry: CustomUrl) {
                group.addTask {
                    await self.scrapeCustomUrl(entry, requestTimeout: requestTimeout)
                }
                running += 1
            }

            while running < Self.customURLConcurrencyLimit, let entry = iterator.next() {
                add(entry)
            }
            for await result in group {
                running -= 1
                guard result.succeeded else {
                    failedCount += 1
                    if let entry = iterator.next() { add(entry) }
                    continue
                }
                if let item = result.item {
                    results.append(item)
                }
                if let entry = iterator.next() { add(entry) }
            }
            return CustomURLScrapeReport(items: results, failedCount: failedCount)
        }
    }

    private func scrapeCustomUrl(_ entry: CustomUrl, requestTimeout: TimeInterval = 12) async -> (item: FeedItem?, succeeded: Bool) {
        let normalized = normalizedCustomUrl(entry.url)
        guard let url = URL(string: normalized) else { return (nil, false) }

        let nowString = iso8601String(from: Date())
        var title = entry.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        var description: String?
        var publishedAt: String?

        do {
            var request = URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData)
            request.timeoutInterval = requestTimeout
            request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")

            let (data, response) = try await IngestionNetworking.session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return (nil, false)
            }
            if let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .shiftJIS) {
                title = extractTagContent(named: "title", from: html) ?? title
                description = extractMetaDescription(from: html)
                publishedAt = Self.customURLPublishedDate(in: html)
            }
        } catch {
            AppLogger.scraping.error("Custom URL scrape failed for \(entry.url): \(error.localizedDescription)")
            return (nil, false)
        }

        return (FeedItem(
            id: entry.id,
            platform: "custom",
            url: normalized,
            title: title?.isEmpty == false ? title : normalized,
            content_text: description?.isEmpty == false ? description : nil,
            author: URL(string: normalized)?.host,
            thumbnail_url: nil,
            media_type: "article",
            published_at: publishedAt ?? entry.added_at,
            watch_term_keyword: "",
            fetched_at: nowString,
            source: publishedAt == nil ? "custom_url" : "custom_url_published"
        ), true)
    }

    /// Trust explicit publication metadata only, never modification time or
    /// HTTP/index dates. Undated bookmarks keep their separately labeled added date.
    static func customURLPublishedDate(in html: String, now: Date = Date()) -> String? {
        guard let tags = try? NSRegularExpression(pattern: #"<meta\b[^>]*>"#, options: .caseInsensitive),
              let attributes = try? NSRegularExpression(pattern: #"([\w:-]+)\s*=\s*["']([^"']*)["']"#, options: .caseInsensitive) else { return nil }
        var dates = [Date]()
        for match in tags.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let range = Range(match.range, in: html) else { continue }
            let tag = String(html[range])
            var values = [String: String]()
            for attribute in attributes.matches(in: tag, range: NSRange(tag.startIndex..., in: tag)) {
                guard let key = Range(attribute.range(at: 1), in: tag),
                      let value = Range(attribute.range(at: 2), in: tag) else { continue }
                values[String(tag[key]).lowercased()] = String(tag[value])
            }
            let names = [values["property"], values["name"], values["itemprop"]].compactMap { $0?.lowercased() }
            guard names.contains(where: { ["article:published_time", "datepublished", "pubdate"].contains($0) }),
                  let content = values["content"],
                  let date = parseISO8601Date(content),
                  date <= now.addingTimeInterval(24 * 60 * 60) else { continue }
            dates.append(date)
        }
        return dates.min().map { iso8601String(from: $0) }
    }

    private func normalizedCustomUrl(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return trimmed
        }
        return "https://\(trimmed)"
    }

    private func extractTagContent(named tag: String, from html: String) -> String? {
        guard tag.lowercased() == "title",
              let regex = _ScraperRegex.titleTag,
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return cleanDisplayText(String(html[range]))
    }

    private func extractMetaDescription(from html: String) -> String? {
        for regex in _ScraperRegex.metaDescription {
            guard let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  let range = Range(match.range(at: 1), in: html) else {
                continue
            }
            return cleanDisplayText(String(html[range]))
        }
        return nil
    }
}
