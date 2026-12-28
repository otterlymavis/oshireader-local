import SwiftUI

/// "All" plus one chip per oshi, shared by the news and schedule lists.
struct OshiChipBar: View {
    let terms: [WatchTerm]
    @Binding var selection: String?
    let theme: ThemeManager
    let i18n: I18nManager

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip(i18n.t("all"), keyword: nil)
                ForEach(terms) { chip($0.keyword, keyword: $0.keyword) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
        .background(theme.colors.card)
    }

    private func chip(_ title: String, keyword: String?) -> some View {
        let isSelected = selection == keyword
        return Button { selection = keyword } label: {
            HStack(spacing: 5) {
                if let keyword {
                    Circle().fill(OshiAccent.color(for: keyword)).frame(width: 7, height: 7)
                }
                Text(title).font(.footnote.weight(isSelected ? .bold : .medium)).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(isSelected ? theme.colors.primary : theme.colors.divider)
            .foregroundColor(isSelected ? .white : theme.colors.textSub)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("oshiChip.\(keyword ?? "all")")
    }
}

/// The Schedule tab: the list, with the post it was read from beside it on iPad.
struct ScheduleTabView: View {
    @StateObject private var db = LocalDB.shared
    @StateObject private var theme = ThemeManager.shared
    @StateObject private var i18n = I18nManager.shared
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Binding var article: OpenArticle<FeedItem>
    @State private var selectedKeyword: String?
    @State private var showEventEditor = false

    var body: some View {
        ZStack {
            theme.colors.bg.ignoresSafeArea()
            if let wallpaper = db.wallpaper { WallpaperBackground(spec: wallpaper) }

            if horizontalSizeClass == .regular {
                HStack(spacing: 0) {
                    NavigationStack { listColumn }.frame(width: 380)
                    Divider().background(theme.colors.divider)
                    NavigationStack {
                        if let item = article.item {
                            ReaderView(feedItem: item)
                        } else {
                            emptyReaderPrompt
                        }
                    }
                }
            } else {
                NavigationStack(path: Binding(get: { article.path }, set: { article.setPath($0) })) {
                    listColumn
                        .navigationDestination(for: FeedItem.self) { ReaderView(feedItem: $0) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("schedule.screen")
    }

    private var listColumn: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                // A single keyword has nothing to switch between.
                if db.terms.count > 1 {
                    OshiChipBar(terms: db.terms, selection: $selectedKeyword, theme: theme, i18n: i18n)
                }
                ScheduleView(
                    db: db, theme: theme, i18n: i18n,
                    // Without the chips there is no way to clear it here.
                    keyword: db.terms.count > 1 ? selectedKeyword : nil,
                    onOpen: open, onRefresh: { await searchSchedule() }
                )
            }
            Button { showEventEditor = true } label: { AddFeedButtonLabel(background: theme.colors.primary) }
                .accessibilityLabel(i18n.t("scheduleAdd"))
                .accessibilityIdentifier("schedule.addButton")
                .padding(.trailing, 20)
                .padding(.bottom, 24)
        }
        .navigationTitle(i18n.t("tabSchedule"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                RefreshToolbarButton(identifier: "schedule.refreshButton") {
                    await ForegroundRefresher.shared.refresh(searchesSchedule: true)
                }
            }
        }
        .settingsToolbarButton()
        .sheet(isPresented: $showEventEditor) {
            ScheduleEventEditor(
                event: ScheduleEventEditor.blank(keyword: selectedKeyword ?? db.terms.first?.keyword ?? ""),
                isNew: true, terms: db.terms, i18n: i18n
            ) { db.saveScheduleEvent($0) }
        }
        .onChange(of: db.terms) { _, terms in
            if let selectedKeyword, !terms.contains(where: { $0.keyword == selectedKeyword }) {
                self.selectedKeyword = nil
            }
        }
    }

    private var emptyReaderPrompt: some View {
        VStack(spacing: 16) {
            Image(systemName: "calendar")
                .font(.system(size: 58, weight: .light))
                .foregroundColor(theme.colors.textMuted)
                .accessibilityHidden(true)
            Text(i18n.t("scheduleSelectEntry"))
                .font(.headline)
                .foregroundColor(theme.colors.textSub)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.colors.bg)
    }

    private func open(_ item: FeedItem) {
        RecentTermUsageStore.shared.markUsed(keyword: item.watch_term_keyword, terms: db.terms)
        article.open(item)
    }

    private func searchSchedule() async {
        if ProcessInfo.processInfo.arguments.contains("--uitesting") { return }
        await db.discoverSchedule(force: true)
    }
}

/// Upcoming entries grouped by day.
struct ScheduleView: View {
    enum Scope: String, CaseIterable, Identifiable {
        case all, tickets
        var id: String { rawValue }
    }

    @ObservedObject var db: LocalDB
    let theme: ThemeManager
    let i18n: I18nManager
    let keyword: String?
    let onOpen: (FeedItem) -> Void
    let onRefresh: () async -> Void

    @State private var scope: Scope = .all
    @State private var editing: ScheduleEvent?

    private struct Day: Identifiable {
        let id: Date
        let events: [ScheduleEvent]
    }

    private func days(now: Date) -> [Day] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let events = db.visibleScheduleEvents.filter {
            (keyword == nil || $0.keyword == keyword)
                && (scope == .all || $0.kind.isTicket)
                && $0.lastDay(in: calendar) >= today
        }
        return Dictionary(grouping: events) { $0.listedDay(now: now, calendar: calendar) }
            .map { Day(id: $0.key, events: $0.value) }
            .sorted { $0.id < $1.id }
    }

    var body: some View {
        // Re-evaluated each minute so finished entries dim and midnight
        // moves the headings without a data change.
        TimelineView(.everyMinute) { context in
            let days = self.days(now: context.date)
            List {
                Picker(i18n.t("scheduleScope"), selection: $scope) {
                    Text(i18n.t("all")).tag(Scope.all)
                    Text(i18n.t("scheduleTickets")).tag(Scope.tickets)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("schedule.scopePicker")

                if days.isEmpty {
                    emptyState
                } else {
                    ForEach(days) { day in
                        Section {
                            ForEach(day.events) { row($0, now: context.date) }
                        } header: {
                            Text(ScheduleFormat.day(day.id, language: i18n.lang, now: context.date))
                                .font(.headline)
                                .foregroundColor(theme.colors.text)
                                .textCase(nil)
                        }
                    }
                    Text(i18n.t("scheduleFooter"))
                        .font(.caption)
                        .foregroundColor(theme.colors.textMuted)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        // Clears the floating add button.
                        .padding(.bottom, 72)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable { await onRefresh() }
        }
        .accessibilityIdentifier("schedule.list")
        .sheet(item: $editing) { event in
            ScheduleEventEditor(event: event, terms: db.terms, i18n: i18n) { db.saveScheduleEvent($0) }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "calendar")
                .font(.system(size: 40))
                .foregroundColor(theme.colors.primary)
            Text(i18n.t("scheduleEmpty")).font(.headline).foregroundColor(theme.colors.primary)
            Text(i18n.t("scheduleEmptyBody"))
                .font(.subheadline)
                .foregroundColor(theme.colors.textMuted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityIdentifier("schedule.empty")
    }

    private func row(_ event: ScheduleEvent, now: Date) -> some View {
        let remindsMe = EventReminderScheduler.isEnabled(event, terms: db.terms, leadMinutes: EventReminderSettings.current())
        return Button { open(event) } label: {
            ScheduleRow(event: event, remindsMe: remindsMe, isPast: !event.isUpcoming(at: now), theme: theme, language: i18n.lang)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("schedule.row.\(event.id)")
        .listRowBackground(theme.colors.card)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) { removeButton(event) }
        .swipeActions(edge: .leading) { reminderButton(event, isOn: remindsMe).tint(theme.colors.primary) }
        .contextMenu {
            reminderButton(event, isOn: remindsMe)
            Button { editing = event } label: { Label(i18n.t("edit"), systemImage: "pencil") }
            removeButton(event)
        }
    }

    private func reminderButton(_ event: ScheduleEvent, isOn: Bool) -> some View {
        Button {
            db.setScheduleReminder(id: event.id, isOn: !isOn)
            if !isOn { EventReminderScheduler.requestPermissionAndReschedule() }
        } label: {
            Label(i18n.t(isOn ? "scheduleReminderOff" : "scheduleReminderOn"), systemImage: isOn ? "bell.slash" : "bell")
        }
    }

    private func removeButton(_ event: ScheduleEvent) -> some View {
        Button(role: .destructive) { db.removeScheduleEvent(id: event.id) } label: {
            Label(i18n.t("delete"), systemImage: "trash")
        }
    }

    private func open(_ event: ScheduleEvent) {
        guard let item = event.feedItem else {
            editing = event
            return
        }
        // The stored post, when the feed still has it, carries its body and
        // the id its bookmark uses.
        onOpen(db.feedItems.first { $0.url == item.url && $0.watch_term_keyword == item.watch_term_keyword } ?? item)
    }
}

private struct ScheduleRow: View {
    let event: ScheduleEvent
    let remindsMe: Bool
    let isPast: Bool
    let theme: ThemeManager
    let language: String

    private var detail: String {
        let source = event.platform.flatMap { PlatformRegistry.definition(for: $0)?.name }
        return [event.keyword, event.kind.title(language: language), event.ticketStatus?.title(language: language), ScheduleFormat.span(event, language: language), event.venue, source]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(ScheduleFormat.time(event, language: language))
                .font(event.isAllDay ? .caption : .subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundColor(event.isDeadline ? .red : theme.colors.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 48, alignment: .leading)
                .padding(.top, 1)
            RoundedRectangle(cornerRadius: 1.5)
                .fill(OshiAccent.color(for: event.keyword))
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: event.kind.systemImage)
                        .font(.caption)
                        .foregroundColor(theme.colors.textMuted)
                    Text(event.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(theme.colors.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                HStack(spacing: 6) {
                    Text(detail).font(.caption).foregroundColor(theme.colors.textMuted).lineLimit(1)
                    if event.isDeadline {
                        Text(ScheduleFormat.deadline(language: language))
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.red)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.red.opacity(0.7)))
                            .fixedSize()
                    }
                }
            }
            Spacer(minLength: 0)
            if remindsMe {
                Image(systemName: "bell.fill").font(.caption2).foregroundColor(theme.colors.primary)
                    .accessibilityLabel(I18nManager.shared.t("eventReminders"))
            }
            if let thumbnail = event.thumbnailURL.flatMap(URL.init(string:)) {
                FeedThumbnailView(url: thumbnail, size: 44)
            }
        }
        .padding(.vertical, 4)
        .opacity(isPast ? 0.5 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Adds an entry, or corrects one that was read from a post.
struct ScheduleEventEditor: View {
    let terms: [WatchTerm]
    let i18n: I18nManager
    let onSave: (ScheduleEvent) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var event: ScheduleEvent
    @State private var date: Date
    private let originalDate: Date
    private let wasAllDay: Bool
    private let isNew: Bool

    init(event: ScheduleEvent, isNew: Bool = false, terms: [WatchTerm], i18n: I18nManager, onSave: @escaping (ScheduleEvent) -> Void) {
        self.terms = terms
        self.i18n = i18n
        self.onSave = onSave
        self.isNew = isNew
        _event = State(initialValue: event)
        // The picker works in local days; an all-day date is stored in Japan's.
        let shown = event.isAllDay ? event.day() : event.date
        _date = State(initialValue: shown)
        originalDate = shown
        wasAllDay = event.isAllDay
    }

    static func blank(keyword: String) -> ScheduleEvent {
        let nextHour = Calendar.current.nextDate(after: Date(), matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? Date()
        return ScheduleEvent(id: "draft", keyword: keyword, title: "", kind: .live, date: nextHour, isAllDay: false, isManual: true)
    }

    private var trimmedTitle: String { event.title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(i18n.t("scheduleTitleField"), text: $event.title, axis: .vertical)
                        .accessibilityIdentifier("scheduleEditor.title")
                    if !terms.isEmpty {
                        Picker(i18n.t("keyword"), selection: $event.keyword) {
                            // An entry can outlive the keyword it was filed under.
                            if !terms.contains(where: { $0.keyword == event.keyword }) {
                                Text(event.keyword).tag(event.keyword)
                            }
                            ForEach(terms) { Text($0.keyword).tag($0.keyword) }
                        }
                    }
                    Picker(i18n.t("scheduleKind"), selection: $event.kind) {
                        ForEach(ScheduleEventKind.allCases) { kind in
                            Label(kind.title(language: i18n.lang), systemImage: kind.systemImage).tag(kind)
                        }
                    }
                }
                Section {
                    Toggle(i18n.t("scheduleAllDay"), isOn: $event.isAllDay)
                    DatePicker(i18n.t("scheduleDate"), selection: $date, displayedComponents: event.isAllDay ? .date : [.date, .hourAndMinute])
                    Toggle(i18n.t("scheduleIsDeadline"), isOn: $event.isDeadline)
                }
                Section {
                    TextField(i18n.t("oshiVenue"), text: Binding(
                        get: { event.venue ?? "" },
                        set: { event.venue = $0.isEmpty ? nil : $0 }
                    ))
                    .accessibilityIdentifier("scheduleEditor.venue")
                }
                Section {
                    Picker(i18n.t("oshiTicketStatus"), selection: $event.ticketStatus) {
                        Text(i18n.t("oshiTicketNone")).tag(OshiTicketStatus?.none)
                        ForEach(OshiTicketStatus.allCases) { Text($0.title(language: i18n.lang)).tag(OshiTicketStatus?.some($0)) }
                    }
                    .accessibilityIdentifier("scheduleEditor.ticketStatus")
                    if event.ticketStatus == .applied {
                        OptionalDayRow(title: i18n.t("oshiResultDay"), day: $event.ticketResultDay)
                    }
                    if event.ticketStatus == .won {
                        OptionalDayRow(title: i18n.t("oshiPaymentDay"), day: $event.paymentDueDay)
                    }
                } header: {
                    Text(i18n.t("oshiTicket"))
                } footer: {
                    if let key = EventReminderScheduler.ticketFooterKey(for: event, terms: terms, leadMinutes: EventReminderSettings.current()) {
                        Text(i18n.t(key))
                    }
                }
                Section {
                    TextField(i18n.t("scheduleLink"), text: Binding(
                        get: { event.url ?? "" },
                        set: { event.url = $0.isEmpty ? nil : $0 }
                    ))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                }
            }
            .navigationTitle(i18n.t(isNew ? "scheduleAdd" : "edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(i18n.t("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(i18n.t("save")) {
                        let result = edited()
                        onSave(result)
                        if result.ticketStep != nil { EventReminderScheduler.requestPermissionAndReschedule() }
                        dismiss()
                    }
                    .disabled(trimmedTitle.isEmpty)
                    .accessibilityIdentifier("scheduleEditor.save")
                }
            }
        }
    }

    private func edited() -> ScheduleEvent {
        var result = event
        result.title = trimmedTitle
        result.venue = event.venue.flatMap {
            let venue = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return venue.isEmpty ? nil : venue
        }
        result.url = event.url.flatMap { raw in
            let link = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let scheme = URL(string: link)?.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return nil }
            return link
        }
        if date != originalDate || event.isAllDay != wasAllDay || isNew {
            // An end or opening day read from the post no longer fits.
            result.endDate = nil
            result.opensAt = nil
            if event.isAllDay {
                result.date = ScheduleEvent.allDayDate(from: date)
            } else {
                result.date = date
            }
        }
        return result
    }
}

/// A date the user may leave out: a switch, and a picker once it is on.
struct OptionalDayRow: View {
    let title: String
    @Binding var day: OshiDay?
    var latest: Date = .distantFuture

    var body: some View {
        Toggle(title, isOn: Binding(
            get: { day != nil },
            set: { day = $0 ? OshiDay(Date()) : nil }
        ))
        if let day {
            DatePicker(title, selection: Binding(
                get: { day.date() },
                set: { self.day = OshiDay($0) }
            ), in: Date.distantPast...latest, displayedComponents: .date)
        }
    }
}
