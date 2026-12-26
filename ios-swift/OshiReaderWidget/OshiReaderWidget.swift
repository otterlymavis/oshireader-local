import SwiftUI
import WidgetKit

struct OshiReaderWidgetEntry: TimelineEntry {
    let date: Date
    let termKeyword: String?
    let items: [FeedItem]
}

struct OshiReaderWidgetProvider: AppIntentTimelineProvider {
    typealias Entry = OshiReaderWidgetEntry
    typealias Intent = SelectWatchTermIntent

    func placeholder(in context: Context) -> OshiReaderWidgetEntry {
        OshiReaderWidgetEntry(date: Date(), termKeyword: nil, items: [])
    }

    func snapshot(for configuration: SelectWatchTermIntent, in context: Context) async -> OshiReaderWidgetEntry {
        entry(for: configuration)
    }

    func timeline(for configuration: SelectWatchTermIntent, in context: Context) async -> Timeline<OshiReaderWidgetEntry> {
        // A widget timeline runs in its own extension process. Fetch a small
        // public-feed batch here even when the containing app is suspended.
        if !context.isPreview,
           let termID = configuration.term?.id,
           let request = WidgetSnapshotStore.read()?.refreshRequests?.first(where: { $0.term.id == termID }) {
            let cached = WidgetFeedCacheStore.read(for: request)
            if cached == nil || Date().timeIntervalSince(cached!.refreshedAt) >= 15 * 60 {
                if let fetched = await WidgetFeedLoader.fetch(request),
                   !Task.isCancelled,
                   WidgetSnapshotStore.read()?.refreshRequests?.contains(request) == true {
                    // Recheck the snapshot after networking so edits made in
                    // the app during the fetch cannot publish stale results.
                    WidgetFeedCacheStore.write(WidgetFeedCache(request: request, items: fetched, refreshedAt: Date()))
                }
            }
        }
        // This is a requested opportunity, not a guaranteed polling interval.
        let nextRefresh = Date().addingTimeInterval(30 * 60)
        return Timeline(entries: [entry(for: configuration)], policy: .after(nextRefresh))
    }

    private func entry(for configuration: SelectWatchTermIntent) -> OshiReaderWidgetEntry {
        guard let configuredTerm = configuration.term,
              let snapshot = WidgetSnapshotStore.read(),
              let term = snapshot.terms.first(where: { $0.id == configuredTerm.id }) else {
            return OshiReaderWidgetEntry(date: Date(), termKeyword: nil, items: [])
        }
        let savedItems = snapshot.itemsByTermID[term.id] ?? []
        let cachedItems = snapshot.refreshRequests?.first(where: { $0.term.id == term.id })
            .flatMap { WidgetFeedCacheStore.read(for: $0)?.items } ?? []
        let items = WidgetFeedCache.mergedItems(savedItems, cachedItems)
        return OshiReaderWidgetEntry(date: Date(), termKeyword: term.keyword, items: items)
    }
}

struct OshiReaderWidgetEntryView: View {
    let entry: OshiReaderWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let termKeyword = entry.termKeyword {
                Text(termKeyword)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if entry.items.isEmpty {
                Spacer(minLength: 0)
                Text(entry.termKeyword == nil ? ExtensionStrings.t("widgetChooseTerm") : ExtensionStrings.t("widgetNoItems"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                ForEach(entry.items.prefix(3)) { item in
                    Link(destination: widgetArticleURL(for: item) ?? URL(string: "oshireader://feed")!) {
                        HStack(alignment: .top, spacing: 6) {
                            Text(platformIcon(for: item.platform))
                                .font(.caption)
                            Text(item.title ?? item.url)
                                .font(.caption)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func platformIcon(for platform: String) -> String {
        PlatformRegistry.definition(for: PlatformRegistry.normalizeID(platform))?.icon ?? "📰"
    }
}

struct OshiReaderWidget: Widget {
    let kind = "com.otterpia.oshireader.OshiReaderWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectWatchTermIntent.self, provider: OshiReaderWidgetProvider()) { entry in
            OshiReaderWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("OshiReader")
        .description("Latest items for one of your watch terms.")
        .supportedFamilies([.systemMedium])
    }
}
