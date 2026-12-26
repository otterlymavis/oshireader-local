import AppIntents
import SwiftUI
import WidgetKit

/// Which oshi a switchable schedule widget shows. Kept per size and
/// configured keyword, since a widget button can't tell its instances apart.
enum ScheduleWidgetSelection {
    static let all = "all"

    private static func key(_ scope: String) -> String { "schedule_widget_selection_\(scope)" }

    static func read(scope: String) -> String? {
        UserDefaults(suiteName: oshiReaderAppGroupID)?.string(forKey: key(scope))
    }

    static func write(_ termID: String, scope: String) {
        UserDefaults(suiteName: oshiReaderAppGroupID)?.set(termID, forKey: key(scope))
    }
}

struct SwitchScheduleOshiIntent: AppIntent {
    static var title: LocalizedStringResource = "Switch Schedule Oshi"
    static var isDiscoverable = false

    @Parameter(title: "Watch Term") var termID: String
    @Parameter(title: "Widget") var scope: String

    init() {}

    init(termID: String, scope: String) {
        self.termID = termID
        self.scope = scope
    }

    func perform() async throws -> some IntentResult {
        ScheduleWidgetSelection.write(termID, scope: scope)
        return .result()
    }
}

struct ScheduleWidgetEntry: TimelineEntry {
    let date: Date
    var terms: [WidgetTermOption] = []
    var selectedID: String = ScheduleWidgetSelection.all
    var scope: String = ""
    var events: [ScheduleEvent] = []
}

struct ScheduleWidgetProvider: AppIntentTimelineProvider {
    private static let maximumEntries = 24

    func placeholder(in context: Context) -> ScheduleWidgetEntry {
        ScheduleWidgetEntry(date: Date())
    }

    func snapshot(for configuration: SelectWatchTermIntent, in context: Context) async -> ScheduleWidgetEntry {
        entry(at: Date(), configuration: configuration, family: context.family, snapshot: WidgetSnapshotStore.read())
    }

    func timeline(for configuration: SelectWatchTermIntent, in context: Context) async -> Timeline<ScheduleWidgetEntry> {
        // Everything needed is already on disk. Lay out an entry for each
        // moment the list changes — something ends, or a day turns over — so
        // it stays right while the app isn't running.
        let now = Date()
        let snapshot = WidgetSnapshotStore.read()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let horizon = calendar.date(byAdding: .day, value: 3, to: today) ?? now.addingTimeInterval(3 * 24 * 3600)
        var moments = Set((1...3).compactMap { calendar.date(byAdding: .day, value: $0, to: today) })
        for event in snapshot?.events ?? [] where !event.isAllDay {
            let end = event.isDeadline ? event.date : max(event.endDate ?? .distantPast, event.date.addingTimeInterval(3600))
            let gone = end.addingTimeInterval(1)
            if gone > now, gone < horizon { moments.insert(gone) }
        }
        let dates = [now] + moments.sorted().prefix(Self.maximumEntries)
        let entries = dates.map { entry(at: $0, configuration: configuration, family: context.family, snapshot: snapshot) }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private func entry(
        at date: Date, configuration: SelectWatchTermIntent, family: WidgetFamily, snapshot: WidgetSnapshot?
    ) -> ScheduleWidgetEntry {
        let terms = snapshot?.terms ?? []
        let configured = configuration.term?.id
        let scope = "\(family.rawValue)_\(configured ?? ScheduleWidgetSelection.all)"
        // Only the sizes that draw the switcher may obey it.
        let switched = Self.showsSwitcher(family) ? ScheduleWidgetSelection.read(scope: scope) : nil
        let wanted = switched ?? configured ?? ScheduleWidgetSelection.all
        let selected = terms.first { $0.id == wanted }
        let events = (snapshot?.events ?? []).filter {
            $0.isUpcoming(at: date) && (selected == nil || $0.keyword == selected?.keyword)
        }
        return ScheduleWidgetEntry(
            date: date, terms: terms, selectedID: selected?.id ?? ScheduleWidgetSelection.all, scope: scope, events: events
        )
    }

    static func showsSwitcher(_ family: WidgetFamily) -> Bool {
        [.systemMedium, .systemLarge, .systemExtraLarge].contains(family)
    }
}

struct ScheduleWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ScheduleWidgetEntry

    private var language: String { SharedAppLanguage.current }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline: inline
            case .accessoryRectangular: rectangular
            default: home
            }
        }
        .widgetURL(URL(string: "oshireader://schedule"))
    }

    // MARK: Lock Screen

    private func when(_ event: ScheduleEvent) -> String {
        let day = event.listedDay(now: entry.date)
        let time = ScheduleFormat.time(event, language: language)
        return Calendar.current.isDate(day, inSameDayAs: entry.date) && !event.isAllDay
            ? time
            : ScheduleFormat.day(day, language: language, now: entry.date, short: true) + (event.isAllDay ? "" : " " + time)
    }

    @ViewBuilder
    private var inline: some View {
        if let event = entry.events.first {
            Label("\(when(event)) \(event.title)", systemImage: event.kind.systemImage)
        } else {
            Text(ExtensionStrings.t("widgetNoEvents"))
        }
    }

    @ViewBuilder
    private var rectangular: some View {
        if let event = entry.events.first {
            VStack(alignment: .leading, spacing: 1) {
                Label(when(event), systemImage: event.kind.systemImage).font(.headline).widgetAccentable()
                Text(event.title).font(.caption).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(ExtensionStrings.t("widgetNoEvents")).font(.caption)
        }
    }

    // MARK: Home Screen

    /// Height available, in event rows. A day heading takes about half of one.
    private var capacity: Double {
        switch family {
        case .systemSmall: return 3
        case .systemMedium: return 3
        default: return 8
        }
    }

    private var days: [(day: Date, events: [ScheduleEvent])] {
        var events: [(day: Date, event: ScheduleEvent)] = entry.events.map { ($0.listedDay(now: entry.date), $0) }
        events.sort { lhs, rhs in
            lhs.day == rhs.day ? ScheduleEvent.precedes(lhs.event, rhs.event) : lhs.day < rhs.day
        }
        var used = 0.0
        var result: [(day: Date, events: [ScheduleEvent])] = []
        for (day, event) in events {
            let isSameDay = result.last?.day == day
            used += family == .systemMedium || isSameDay ? 1 : 1.5
            guard used <= capacity else { break }
            if isSameDay {
                result[result.count - 1].events.append(event)
            } else {
                result.append((day: day, events: [event]))
            }
        }
        return result
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 5) {
            header
            if entry.events.isEmpty {
                Spacer(minLength: 0)
                Text(ExtensionStrings.t("widgetNoEvents")).font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(days, id: \.day) { group in
                    // Medium has no room for headings; its rows carry the day.
                    if family != .systemMedium {
                        Text(ScheduleFormat.day(group.day, language: language, now: entry.date))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    ForEach(group.events) { event in
                        if family == .systemSmall {
                            row(event)
                        } else {
                            Link(destination: event.feedItem.flatMap(widgetArticleURL) ?? URL(string: "oshireader://schedule")!) { row(event) }
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "calendar").foregroundStyle(.pink)
            Text(entry.terms.first { $0.id == entry.selectedID }?.keyword ?? ExtensionStrings.t("widgetScheduleName"))
                .fontWeight(.semibold)
                .lineLimit(1)
            Spacer(minLength: 4)
            if ScheduleWidgetProvider.showsSwitcher(family), !entry.terms.isEmpty {
                switchButton(ScheduleWidgetSelection.all, label: ExtensionStrings.t("widgetAll"), color: .gray)
                ForEach(switcherTerms) { term in
                    switchButton(term.id, label: String(term.keyword.prefix(1)), color: OshiAccent.color(for: term.keyword))
                        .accessibilityLabel(term.keyword)
                }
            }
        }
        .font(.caption)
    }

    /// The first few, always including the one on show.
    private var switcherTerms: [WidgetTermOption] {
        let limit = family == .systemExtraLarge ? 10 : 4
        let first = Array(entry.terms.prefix(limit))
        guard let selected = entry.terms.first(where: { $0.id == entry.selectedID }), !first.contains(selected) else { return first }
        return Array(first.dropLast()) + [selected]
    }

    private func switchButton(_ id: String, label: String, color: Color) -> some View {
        let isSelected = entry.selectedID == id
        return Button(intent: SwitchScheduleOshiIntent(termID: id, scope: entry.scope)) {
            Text(label)
                .font(.caption2.weight(.bold))
                .lineLimit(1)
                .foregroundStyle(isSelected ? Color.white : color)
                .padding(.horizontal, 6)
                .frame(minWidth: 24, minHeight: 24)
                .background(Capsule().fill(isSelected ? color : color.opacity(0.15)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func row(_ event: ScheduleEvent) -> some View {
        HStack(alignment: .top, spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(OshiAccent.color(for: event.keyword))
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.caption.weight(.semibold)).lineLimit(1)
                HStack(spacing: 4) {
                    Text(family == .systemMedium ? when(event) : ScheduleFormat.time(event, language: language))
                        .foregroundStyle(event.isDeadline ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                    Text(event.kind.title(language: language)).foregroundStyle(.secondary)
                    if event.isDeadline, event.kind != .ticketPayment {
                        Text(ScheduleFormat.deadline(language: language)).foregroundStyle(.red)
                    }
                }
                .font(.caption2)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.primary)
    }
}

struct OshiScheduleWidget: Widget {
    let kind = "com.otterpia.oshireader.OshiScheduleWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectWatchTermIntent.self, provider: ScheduleWidgetProvider()) { entry in
            ScheduleWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(ExtensionStrings.t("widgetScheduleName"))
        .description(ExtensionStrings.t("widgetScheduleDescription"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge, .accessoryRectangular, .accessoryInline])
    }
}
