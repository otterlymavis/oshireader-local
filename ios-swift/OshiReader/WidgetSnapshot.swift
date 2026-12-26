import Foundation

/// The subset of a `WatchTerm` the widget's configuration picker needs —
/// keeping this separate from `WatchTerm` means the widget extension never
/// needs the full watch-term model (source selection, collection mode, etc).
struct WidgetTermOption: Codable, Identifiable, Hashable {
    let id: String
    let keyword: String
}

/// Snapshot of feed data the host app publishes into the shared App Group
/// container so the widget extension — which can't reach `LocalDB` or the
/// app's Documents directory — has something to read.
struct WidgetSnapshot: Codable {
    let terms: [WidgetTermOption]
    let itemsByTermID: [String: [FeedItem]]
    let updatedAt: Date
    // Optional so widgets can still read snapshots from an older app build.
    var refreshRequests: [WidgetFeedRequest]? = nil
    var events: [ScheduleEvent]? = nil
}

/// A separate file per profile/term keeps widget writes from racing the
/// host's snapshot writer. The host can repeatedly merge a cached result;
/// it never drains a file that a concurrent widget request might replace.
struct WidgetFeedCache: Codable {
    let request: WidgetFeedRequest
    let items: [FeedItem]
    let refreshedAt: Date

    static func mergedItems(_ existing: [FeedItem], _ incoming: [FeedItem], limit: Int = 50) -> [FeedItem] {
        var byKey: [String: FeedItem] = [:]
        for item in existing + incoming {
            let key = "\(item.id)::\(item.watch_term_keyword)"
            if let previous = byKey[key],
               (parseISO8601Date(previous.fetched_at) ?? .distantPast) >=
                (parseISO8601Date(item.fetched_at) ?? .distantPast) { continue }
            byKey[key] = item
        }
        return Array(byKey.values.sorted(by: feedItemSortPrecedes).prefix(limit))
    }
}

enum WidgetFeedCacheStore {
    static func read(for request: WidgetFeedRequest, directory: URL? = nil) -> WidgetFeedCache? {
        guard let url = fileURL(for: request, directory: directory),
              let data = try? Data(contentsOf: url),
              let cache = try? JSONDecoder().decode(WidgetFeedCache.self, from: data),
              cache.request == request else { return nil }
        return cache
    }

    static func write(_ cache: WidgetFeedCache, directory: URL? = nil) {
        guard let url = fileURL(for: cache.request, directory: directory) else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Multiple configured widgets can refresh the same term at once.
            // Serialize read/merge/write so each keeps the other's discoveries.
            let coordinator = NSFileCoordinator()
            var coordinationError: NSError?
            coordinator.coordinate(writingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
                do {
                    let previous = read(for: cache.request, directory: directory)
                    let merged = WidgetFeedCache(
                        request: cache.request,
                        items: WidgetFeedCache.mergedItems(previous?.items ?? [], cache.items),
                        refreshedAt: max(previous?.refreshedAt ?? .distantPast, cache.refreshedAt)
                    )
                    let data = try JSONEncoder().encode(merged)
                    try data.write(to: coordinatedURL, options: [.atomic])
                } catch {
                    AppLogger.persistence.error("Failed to save widget feed: \(error.localizedDescription)")
                }
            }
            if let coordinationError { throw coordinationError }
        } catch {
            AppLogger.persistence.error("Failed to save widget feed: \(error.localizedDescription)")
        }
    }

    /// Deletes a profile's cached posts for every keyword not listed.
    static func prune(profileID: UUID, keepingTermIDs: Set<String>, directory: URL? = nil) {
        guard let container = containerURL(directory),
              let files = try? FileManager.default.contentsOfDirectory(at: container, includingPropertiesForKeys: nil) else { return }
        let kept = Set(keepingTermIDs.map { fileName(profileID: profileID, termID: $0) })
        for file in files where file.lastPathComponent.hasPrefix("\(profileID.uuidString)-") && !kept.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func containerURL(_ directory: URL?) -> URL? {
        directory ?? FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: oshiReaderAppGroupID
        )?.appendingPathComponent("widget_feeds", isDirectory: true)
    }

    private static func fileName(profileID: UUID, termID: String) -> String {
        // Encode the term ID rather than treating an imported ID as a path.
        let encoded = Data(termID.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
        return "\(profileID.uuidString)-\(encoded).json"
    }

    private static func fileURL(for request: WidgetFeedRequest, directory: URL?) -> URL? {
        containerURL(directory)?.appendingPathComponent(fileName(profileID: request.profileID, termID: request.term.id))
    }
}

enum WidgetSnapshotStore {
    private static let fileName = "widget_snapshot.json"

    private static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: oshiReaderAppGroupID)
    }

    static func write(_ snapshot: WidgetSnapshot) {
        guard let containerURL else { return }
        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: containerURL.appendingPathComponent(fileName), options: [.atomic])
        } catch {
            AppLogger.persistence.error("Failed to write widget snapshot: \(error.localizedDescription)")
        }
    }

    static func read() -> WidgetSnapshot? {
        guard let containerURL,
              let data = try? Data(contentsOf: containerURL.appendingPathComponent(fileName)) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}

/// Builds the `oshireader://article` deep link a widget tap opens, carrying
/// enough fields for `NotificationNavigationManager` to reconstruct the item
/// without a `LocalDB` lookup — mirrors the local-notification `userInfo`
/// payload so both entry points share one parser.
func widgetArticleURL(for item: FeedItem) -> URL? {
    var components = URLComponents()
    components.scheme = "oshireader"
    components.host = "article"
    var queryItems = [
        URLQueryItem(name: "feed_item_id", value: item.id),
        URLQueryItem(name: "url", value: item.url),
        URLQueryItem(name: "platform", value: item.platform),
        URLQueryItem(name: "media_type", value: item.media_type),
        URLQueryItem(name: "published_at", value: item.published_at),
        URLQueryItem(name: "watch_term_keyword", value: item.watch_term_keyword)
    ]
    let optionalFields: [(String, String?)] = [
        ("title", item.title),
        ("content_text", item.content_text),
        ("author", item.author),
        ("thumbnail_url", item.thumbnail_url),
        ("source", item.source)
    ]
    for (name, value) in optionalFields {
        if let value { queryItems.append(URLQueryItem(name: name, value: value)) }
    }
    components.queryItems = queryItems
    return components.url
}
