import Foundation

private enum _ISO8601Cache {
    private struct CachedValue {
        let date: Date?
    }

    private static let lock = NSLock()
    // Two generations so an overflow demotes the current set to `previous`
    // (still consulted on lookup) instead of discarding every entry — a burst
    // of unique timestamps otherwise cold-starts the cache repeatedly.
    private static var parsedDates: [String: CachedValue] = [:]
    private static var previousParsedDates: [String: CachedValue] = [:]
    private static let maxEntries = 4096

    static let withFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static let withoutFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let naiveFormatters: [DateFormatter] = [
        "yyyy-MM-dd'T'HH:mm:ss.SSSSSS",
        "yyyy-MM-dd'T'HH:mm:ss.SSS",
        "yyyy-MM-dd'T'HH:mm:ss"
    ].map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = format
        return formatter
    }

    static func cachedDate(from value: String) -> Date? {
        lock.lock()
        if let cached = parsedDates[value] {
            lock.unlock()
            return cached.date
        }
        if let cached = previousParsedDates[value] {
            if parsedDates.count >= maxEntries {
                previousParsedDates = parsedDates
                parsedDates.removeAll(keepingCapacity: true)
            }
            parsedDates[value] = cached
            lock.unlock()
            return cached.date
        }

        let result: Date?
        if let date = withFractional.date(from: value) {
            result = date
        } else if let date = withoutFractional.date(from: value) {
            result = date
        } else {
            result = naiveFormatters.lazy.compactMap { $0.date(from: value) }.first
        }
        if parsedDates.count >= maxEntries {
            previousParsedDates = parsedDates
            parsedDates.removeAll(keepingCapacity: true)
        }
        parsedDates[value] = CachedValue(date: result)
        lock.unlock()
        return result
    }
}

func parseISO8601Date(_ value: String) -> Date? {
    _ISO8601Cache.cachedDate(from: value)
}

/// ISO 8601 string (`.withInternetDateTime`, no fractional seconds) — the
/// canonical output format for every `*_at` timestamp the app writes. Pairs
/// with `parseISO8601Date` for reads; both reuse one cached formatter.
func iso8601String(from date: Date) -> String {
    _ISO8601Cache.withoutFractional.string(from: date)
}

/// How an article URL becomes a `FeedItem` id. The app and the widget must
/// produce the same id for one article, and saved posts, hidden posts and
/// backups store it, so the results must never change.
enum FeedItemIdentity {
    private static let trackingKeys: Set<String> = [
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content",
        "fbclid", "gclid", "dclid", "mc_cid", "mc_eid", "igshid"
    ]

    /// Removes common analytics parameters only for deduplication. The
    /// original URL remains untouched in FeedItem so reader navigation keeps
    /// the source-provided link.
    static func canonicalURL(_ raw: String) -> String {
        guard var components = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme != nil,
              components.host != nil else {
            return raw
        }
        components.queryItems = components.queryItems?.filter {
            !trackingKeys.contains($0.name.lowercased())
        }
        if components.queryItems?.isEmpty == true {
            components.queryItems = nil
        }
        components.fragment = nil
        components.scheme = components.scheme?.lowercased()
        components.host = components.host?.lowercased()
        if components.path.count > 1 {
            components.path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                .isEmpty ? "/" : components.path.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
        }
        return components.string ?? raw
    }

    static func stableID(_ url: String) -> String {
        stableID(fromCanonical: canonicalURL(url))
    }

    /// For callers that already computed the canonical URL (e.g. for dedup)
    /// and can skip re-parsing it.
    static func stableID(fromCanonical canonical: String) -> String {
        String(fnv1a(canonical))
    }

    /// FNV-1a: `hashValue` differs between launches and processes.
    static func fnv1a(_ value: String) -> UInt64 {
        value.utf8.reduce(14695981039346656037) { ($0 ^ UInt64($1)) &* 1099511628211 }
    }
}

/// Relative-time formatters keyed by app language code. Built on first use
/// and guarded by a lock, since callers aren't confined to one thread.
private let _relativeDateTimeFormatterLock = NSLock()
private var _relativeDateTimeFormatters: [String: RelativeDateTimeFormatter] = [:]

/// App language code → formatter locale. A code not listed here (a language
/// added to `I18nManager` later) is used as a locale identifier directly, so
/// it still follows the app language instead of the device's.
enum AppLocale {
    private static let identifiers = [
        "en": "en_US",
        "ja": "ja_JP",
        "zh-TW": "zh_Hant_TW",
        "zh-CN": "zh_Hans_CN"
    ]

    static func locale(for language: String) -> Locale {
        Locale(identifier: identifiers[language] ?? language)
    }
}

func relativeTimeString(
    from date: Date,
    relativeTo reference: Date = Date(),
    language: String? = nil
) -> String {
    // No language means the device's current locale, read now rather than
    // once at launch so a system language change is picked up.
    let locale = language.map(AppLocale.locale(for:)) ?? .current
    _relativeDateTimeFormatterLock.lock()
    defer { _relativeDateTimeFormatterLock.unlock() }
    let formatter: RelativeDateTimeFormatter
    if let cached = _relativeDateTimeFormatters[locale.identifier] {
        formatter = cached
    } else {
        formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.locale = locale
        _relativeDateTimeFormatters[locale.identifier] = formatter
    }
    return formatter.localizedString(for: date, relativeTo: reference)
}

/// Whether `keyword` matches `loweredHaystack`, which the caller must have
/// already lowercased. A single-token keyword matches as a substring; a
/// whitespace-separated multi-token keyword matches when every token is
/// present. Shared by ingestion-time filtering (`IngestionService`) and
/// query-time strict matching (`LocalDB`) so the two rules never diverge.
func keywordMatches(loweredHaystack: String, keyword: String) -> Bool {
    let needle = keyword.lowercased()
    if needle.isEmpty { return true }
    if loweredHaystack.contains(needle) { return true }
    let parts = keyword.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
    guard parts.count > 1 else { return false }
    return parts.allSatisfy { loweredHaystack.contains($0.lowercased()) }
}

private enum _DisplayTextRegex {
    static let htmlTags = try! NSRegularExpression(pattern: "<[^>]+>")
    static let whitespace = try! NSRegularExpression(pattern: "\\s+")
    static let htmlEntityReplacements = [
        "&amp;": "&",
        "&quot;": "\"",
        "&#39;": "'",
        "&apos;": "'",
        "&nbsp;": " ",
        "&lt;": "<",
        "&gt;": ">"
    ]
}

func cleanDisplayText(_ value: String?) -> String? {
    guard var text = value else { return nil }
    var range = NSRange(text.startIndex..., in: text)
    text = _DisplayTextRegex.htmlTags.stringByReplacingMatches(in: text, range: range, withTemplate: "")
    for (needle, replacement) in _DisplayTextRegex.htmlEntityReplacements {
        text = text.replacingOccurrences(of: needle, with: replacement)
    }
    range = NSRange(text.startIndex..., in: text)
    text = _DisplayTextRegex.whitespace.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

// MARK: - WatchTerm
enum SourceMode: String, Codable, Hashable {
    case all
    case selected
}

struct WatchTerm: Identifiable, Codable, Hashable {
    static let allInfoCollectionMode = "all_info"
    static let mediaOnlyCollectionMode = "media_only"

    let id: String
    var keyword: String
    var collection_mode: String // "all_info" | "media_only"
    var source_mode: SourceMode
    var selected_platforms: [String]
    var is_active: Bool
    var notify_on_new: Bool
    var backendTermID: Int?
    var aliases: [String]
    let created_at: String

    enum CodingKeys: String, CodingKey {
        case id, keyword, collection_mode, source_mode, selected_platforms, is_active, notify_on_new, backendTermID, aliases, created_at
    }

    init(id: String = UUID().uuidString, keyword: String, collection_mode: String = Self.allInfoCollectionMode, source_mode: SourceMode = .all, selected_platforms: [String] = [], is_active: Bool = true, notify_on_new: Bool = false, backendTermID: Int? = nil, aliases: [String] = [], created_at: String = _ISO8601Cache.withoutFractional.string(from: Date())) {
        self.id = id
        self.keyword = keyword
        self.collection_mode = Self.normalizedCollectionMode(collection_mode)
        self.source_mode = source_mode == .selected && selected_platforms.isEmpty ? .all : source_mode
        self.selected_platforms = source_mode == .selected ? selected_platforms : []
        self.is_active = is_active
        self.notify_on_new = notify_on_new
        self.backendTermID = backendTermID
        self.aliases = aliases
        self.created_at = created_at
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Decodes ID as String or Int coerced to String
        if let stringId = try? container.decode(String.self, forKey: .id) {
            self.id = stringId
        } else if let intId = try? container.decode(Int.self, forKey: .id) {
            self.id = String(intId)
        } else {
            self.id = UUID().uuidString
        }
        self.keyword = try container.decode(String.self, forKey: .keyword)
        self.collection_mode = Self.normalizedCollectionMode(
            try container.decodeIfPresent(String.self, forKey: .collection_mode)
        )
        let decodedMode = try container.decodeIfPresent(SourceMode.self, forKey: .source_mode) ?? .all
        let decodedPlatforms = try container.decodeIfPresent([String].self, forKey: .selected_platforms) ?? []
        self.source_mode = decodedMode == .selected && decodedPlatforms.isEmpty ? .all : decodedMode
        self.selected_platforms = decodedMode == .selected ? decodedPlatforms : []
        self.is_active = try container.decodeIfPresent(Bool.self, forKey: .is_active) ?? true
        self.notify_on_new = try container.decodeIfPresent(Bool.self, forKey: .notify_on_new) ?? false
        self.backendTermID = try container.decodeIfPresent(Int.self, forKey: .backendTermID)
        self.aliases = try container.decodeIfPresent([String].self, forKey: .aliases) ?? []
        self.created_at = try container.decodeIfPresent(String.self, forKey: .created_at) ?? _ISO8601Cache.withoutFractional.string(from: Date())
    }

    private static func normalizedCollectionMode(_ value: String?) -> String {
        switch value?.trimmingCharacters(in: .whitespacesAndNewlines) {
        case mediaOnlyCollectionMode:
            return mediaOnlyCollectionMode
        default:
            return allInfoCollectionMode
        }
    }
}

// MARK: - SourceItem
struct SourceItem: Codable, Hashable, Identifiable {
    let id: String
    let platform: String
    let url: String
    let published_at: String
    let author: String?
    let title: String?
    let content_text: String?
    let media_type: String?
    let thumbnail_url: String?
    var source: String? = nil
}

// MARK: - Local Flat FeedItem
struct FeedItem: Codable, Hashable, Identifiable {
    let id: String
    let platform: String
    let url: String
    let title: String?
    let content_text: String?
    let author: String?
    let thumbnail_url: String?
    let media_type: String
    let published_at: String
    let watch_term_keyword: String
    let fetched_at: String
    var source: String? = nil

    /// Returns a copy with the given fields overridden. Omitted parameters
    /// keep this item's current value; for `Optional`-typed fields, pass
    /// `.some(nil)` to explicitly clear them (a bare `nil` argument means
    /// "leave unchanged," not "set to nil").
    func with(
        id: String? = nil,
        platform: String? = nil,
        url: String? = nil,
        title: String?? = nil,
        content_text: String?? = nil,
        author: String?? = nil,
        thumbnail_url: String?? = nil,
        media_type: String? = nil,
        published_at: String? = nil,
        watch_term_keyword: String? = nil,
        fetched_at: String? = nil,
        source: String?? = nil
    ) -> FeedItem {
        FeedItem(
            id: id ?? self.id,
            platform: platform ?? self.platform,
            url: url ?? self.url,
            title: title ?? self.title,
            content_text: content_text ?? self.content_text,
            author: author ?? self.author,
            thumbnail_url: thumbnail_url ?? self.thumbnail_url,
            media_type: media_type ?? self.media_type,
            published_at: published_at ?? self.published_at,
            watch_term_keyword: watch_term_keyword ?? self.watch_term_keyword,
            fetched_at: fetched_at ?? self.fetched_at,
            source: source ?? self.source
        )
    }
}

/// Sorts by published date (newest first), then by id and watch term keyword,
/// then by URL, so ordering is fully deterministic across refreshes.
func feedItemSortPrecedes(_ lhs: FeedItem, _ rhs: FeedItem) -> Bool {
    let lhsDate = parseISO8601Date(lhs.published_at) ?? .distantPast
    let rhsDate = parseISO8601Date(rhs.published_at) ?? .distantPast
    if lhsDate != rhsDate { return lhsDate > rhsDate }
    if lhs.id != rhs.id { return lhs.id < rhs.id }
    if lhs.watch_term_keyword != rhs.watch_term_keyword { return lhs.watch_term_keyword < rhs.watch_term_keyword }
    return lhs.url < rhs.url
}

// MARK: - SavedPage
struct SavedPage: Codable, Hashable, Identifiable {
    let id: String
    let url: String
    let title: String?
    let platform: String
    let saved_at: String
    var source: String? = nil
}

// MARK: - CustomUrl
struct CustomUrl: Codable, Hashable, Identifiable {
    let id: String
    let url: String
    let title: String?
    let added_at: String
}

// MARK: - Ameblo blog source
struct AmebloBlog: Codable, Hashable, Identifiable {
    static let maximumCount = 20

    let id: String
    let url: String
    let amebaID: String
    let title: String?
    let added_at: String

    init?(url rawURL: String, title: String? = nil, addedAt: String = _ISO8601Cache.withoutFractional.string(from: Date())) {
        guard let normalized = Self.normalizeURL(rawURL) else { return nil }
        self.id = "ameblo:\(normalized.amebaID)"
        self.url = normalized.url
        self.amebaID = normalized.amebaID
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = trimmedTitle?.isEmpty == false ? trimmedTitle : nil
        self.added_at = addedAt
    }

    var rssURL: URL? {
        URL(string: "https://rssblog.ameba.jp/\(amebaID)/rss20.xml")
    }

    static func normalizeURL(_ rawURL: String) -> (url: String, amebaID: String)? {
        guard var components = URLComponents(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = components.host?.lowercased(),
              host == "ameblo.jp" || host == "www.ameblo.jp" else { return nil }
        let pathParts = components.path.split(separator: "/").map(String.init)
        guard pathParts.count == 1,
              let amebaID = pathParts.first,
              amebaID.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else { return nil }
        components.scheme = "https"
        components.host = "ameblo.jp"
        components.path = "/\(amebaID)"
        components.query = nil
        components.fragment = nil
        guard let normalizedURL = components.string else { return nil }
        return (normalizedURL, amebaID)
    }
}

enum AmebloBlogAddResult: Equatable {
    case added
    case invalidURL
    case duplicate
    case limitReached
}

enum CustomUrlAddResult: Equatable {
    case added
    case invalidURL
    case duplicate
    case limitReached
}

// MARK: - AvatarLayer
struct AvatarLayer: Codable, Hashable, Identifiable {
    let id: String
    let imageUrl: String
    var x: Double
    var y: Double
    var scale: Double
    var cropX: Double?
    var cropY: Double?
    var cropScale: Double?
    var rotation: Double?
    var zIndex: Int
    
    init(id: String = UUID().uuidString, imageUrl: String, x: Double, y: Double, scale: Double = 1.0, cropX: Double? = 0.0, cropY: Double? = 0.0, cropScale: Double? = 1.0, rotation: Double? = 0.0, zIndex: Int) {
        self.id = id
        self.imageUrl = imageUrl
        self.x = x
        self.y = y
        self.scale = scale
        self.cropX = cropX
        self.cropY = cropY
        self.cropScale = cropScale
        self.rotation = rotation
        self.zIndex = zIndex
    }
}

// MARK: - Credential
struct Credential: Codable, Hashable {
    let platform: String
    let has_bearer_token: Bool
    let has_api_key: Bool
    let updated_at: String?
}

// MARK: - ScraperLog
struct ScraperLog: Codable, Hashable {
    let name: String
    let count: Int
    let error: String?
    let ms: Int
}

// MARK: - ScrapeRun
struct ScrapeRun: Codable, Hashable {
    let keyword: String
    let ran_at: String
    let logs: [ScraperLog]
}

/// Wraps one element so a malformed entry doesn't fail the whole collection:
/// the error is swallowed and `value` is nil.
struct FailableDecodable<Wrapped: Decodable>: Decodable {
    let value: Wrapped?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        value = try? container.decode(Wrapped.self)
    }
}

// MARK: - Local backup
struct LocalBackup: Codable {
    static let currentVersion = 2

    let version: Int
    let exported_at: String
    let terms: [WatchTerm]
    let feed_items: [FeedItem]
    let saved_pages: [SavedPage]
    let custom_urls: [CustomUrl]
    let ameblo_blogs: [AmebloBlog]
    let subscribed_platforms: [String]
    let wallpaper: String?
    let sources_order: [String]?
    let oshi_avatars: [String: String]
    let compositions: [String: [AvatarLayer]]
    let hidden_items: [String]
    /// nil in a backup from a build without the schedule.
    let schedule_events: [ScheduleEvent]?
    /// nil in a backup from a build without the spending log.
    let oshi_log: OshiLog?

    init(
        exportedAt: String,
        terms: [WatchTerm],
        feedItems: [FeedItem],
        savedPages: [SavedPage],
        customUrls: [CustomUrl],
        amebloBlogs: [AmebloBlog] = [],
        subscribedPlatforms: [String],
        wallpaper: String?,
        sourcesOrder: [String]?,
        oshiAvatars: [String: String],
        compositions: [String: [AvatarLayer]],
        hiddenItems: [String],
        scheduleEvents: [ScheduleEvent]? = nil,
        oshiLog: OshiLog? = nil
    ) {
        self.version = Self.currentVersion
        self.exported_at = exportedAt
        self.terms = terms
        self.feed_items = feedItems
        self.saved_pages = savedPages
        self.custom_urls = customUrls
        self.ameblo_blogs = amebloBlogs
        self.subscribed_platforms = subscribedPlatforms
        self.wallpaper = wallpaper
        self.sources_order = sourcesOrder
        self.oshi_avatars = oshiAvatars
        self.compositions = compositions
        self.hidden_items = hiddenItems
        self.schedule_events = scheduleEvents
        self.oshi_log = oshiLog
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 0
        guard version <= Self.currentVersion else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: container, debugDescription: "Unsupported backup version")
        }
        self.version = version
        self.exported_at = try container.decodeIfPresent(String.self, forKey: .exported_at) ?? ""
        self.terms = try container.decodeIfPresent([WatchTerm].self, forKey: .terms) ?? []
        self.feed_items = try container.decodeIfPresent([FeedItem].self, forKey: .feed_items) ?? []
        self.saved_pages = try container.decodeIfPresent([SavedPage].self, forKey: .saved_pages) ?? []
        self.custom_urls = try container.decodeIfPresent([CustomUrl].self, forKey: .custom_urls) ?? []
        self.ameblo_blogs = try container.decodeIfPresent([AmebloBlog].self, forKey: .ameblo_blogs) ?? []
        self.subscribed_platforms = try container.decodeIfPresent([String].self, forKey: .subscribed_platforms) ?? []
        self.wallpaper = try container.decodeIfPresent(String.self, forKey: .wallpaper)
        self.sources_order = try container.decodeIfPresent([String].self, forKey: .sources_order)
        self.oshi_avatars = try container.decodeIfPresent([String: String].self, forKey: .oshi_avatars) ?? [:]
        self.compositions = try container.decodeIfPresent([String: [AvatarLayer]].self, forKey: .compositions) ?? [:]
        self.hidden_items = try container.decodeIfPresent([String].self, forKey: .hidden_items) ?? []
        self.schedule_events = try container.decodeIfPresent([ScheduleEvent].self, forKey: .schedule_events)
        self.oshi_log = try container.decodeIfPresent(OshiLog.self, forKey: .oshi_log)
    }

    private enum CodingKeys: String, CodingKey {
        case version, exported_at, terms, feed_items, saved_pages, custom_urls, ameblo_blogs
        case subscribed_platforms, wallpaper, sources_order, oshi_avatars, compositions, hidden_items, schedule_events, oshi_log
    }
}
