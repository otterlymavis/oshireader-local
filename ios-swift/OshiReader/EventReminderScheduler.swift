import Foundation
import UserNotifications

/// How long before a schedule entry its reminder fires. Per profile.
enum EventReminderSettings {
    static let off = 0
    static let allowedMinutes = [off, 10, 30, 60, 180]
    static let defaultMinutes = 30

    static let storageKey = "event_reminder_minutes"

    private static var key: String { LocalProfileStore.defaultsKey(storageKey) }

    static func current(defaults: UserDefaults = .standard) -> Int {
        guard let stored = defaults.object(forKey: key) as? Int, allowedMinutes.contains(stored) else { return defaultMinutes }
        return stored
    }

    static func save(_ minutes: Int, defaults: UserDefaults = .standard) {
        defaults.set(minutes, forKey: key)
    }
}

/// Keeps local notifications for the nearest schedule entries in step with
/// the schedule. iOS holds only 64 pending requests per app and new-post
/// alerts use up to 60, so this plans just the next few and is re-run after
/// every change, refresh and activation.
@MainActor
final class EventReminderScheduler {
    static let shared = EventReminderScheduler()
    nonisolated static let identifierPrefix = "oshireader-event-"
    nonisolated static let maximumReminders = 12
    nonisolated static let systemPendingLimit = 64

    struct Reminder: Equatable {
        let identifier: String
        let fireDate: Date
        let event: ScheduleEvent
        /// Set when this is about the ticket (its result or payment), not
        /// the event itself.
        var ticketStep: ScheduleEventKind? = nil
    }

    private let center: NotificationCenterClient
    private var generation = 0
    private var running: Task<Void, Never>?

    init(center: NotificationCenterClient = UNUserNotificationCenter.current()) {
        self.center = center
    }

    /// An automatic entry follows its keyword's alert switch, so a keyword the
    /// user keeps quiet stays quiet; the bell on the entry overrides that, and
    /// also a reminder setting of Off (`leadMinutes` 0).
    /// A lost lottery means not going, so only an explicit bell reminds of it.
    nonisolated static func isEnabled(_ event: ScheduleEvent, terms: [WatchTerm], leadMinutes: Int) -> Bool {
        // Not something the user wrote as an event, and it has no bell.
        if event.isBirthday {
            return leadMinutes > 0 && terms.contains { $0.keyword == event.keyword && $0.notify_on_new }
        }
        return event.reminder ?? (leadMinutes > 0 && event.ticketStatus != .lost && (event.isManual || terms.contains { $0.keyword == event.keyword && $0.notify_on_new }))
    }

    /// What the editor says under a ticket date: only promise a reminder that
    /// will be scheduled. A saved edit always becomes the user's own event.
    nonisolated static func ticketFooterKey(for event: ScheduleEvent, terms: [WatchTerm], leadMinutes: Int) -> String? {
        guard event.ticketStep != nil else { return nil }
        var saved = event
        saved.isManual = true
        if isEnabled(saved, terms: terms, leadMinutes: leadMinutes) { return "oshiTicketFooter" }
        return event.reminder == false ? "oshiTicketFooterBellOff" : "oshiTicketFooterOff"
    }

    nonisolated static func plan(
        events: [ScheduleEvent], terms: [WatchTerm], leadMinutes: Int, now: Date,
        limit: Int = maximumReminders, calendar: Calendar = .current
    ) -> [Reminder] {
        guard limit > 0 else { return [] }
        // Off still leaves the events whose own bell is on.
        let lead = leadMinutes > 0 ? leadMinutes : EventReminderSettings.defaultMinutes
        var reminders: [Reminder] = []
        for event in events where !event.isHidden && isEnabled(event, terms: terms, leadMinutes: leadMinutes) {
            var dates: [Date] = []
            if event.isAllDay {
                // No clock time to count back from: that morning.
                let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: event.day(in: calendar)) ?? event.date
                dates.append(morning)
                if event.isDeadline, let dayBefore = calendar.date(byAdding: .day, value: -1, to: morning) { dates.append(dayBefore) }
            } else {
                dates.append(event.date.addingTimeInterval(TimeInterval(-lead * 60)))
                // Entering a lottery takes longer than turning on a TV.
                if event.isDeadline { dates.append(event.date.addingTimeInterval(-24 * 3600)) }
            }
            for date in dates where date > now {
                reminders.append(Reminder(
                    identifier: "\(identifierPrefix)\(event.id)-\(Int(date.timeIntervalSince1970))", fireDate: date, event: event
                ))
            }
            // The evening before and that morning, so there is time to pay.
            if let step = event.ticketStep {
                let day = step.day.date(in: calendar)
                let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day)
                let evening = calendar.date(byAdding: .day, value: -1, to: day)
                    .flatMap { calendar.date(bySettingHour: 20, minute: 0, second: 0, of: $0) }
                for date in [evening, morning].compactMap({ $0 }) where date > now {
                    reminders.append(Reminder(
                        identifier: "\(identifierPrefix)\(event.id)-\(step.kind.rawValue)-\(Int(date.timeIntervalSince1970))",
                        fireDate: date, event: event, ticketStep: step.kind
                    ))
                }
            }
        }
        return Array(reminders.sorted { ($0.fireDate, $0.identifier) < ($1.fireDate, $1.identifier) }.prefix(limit))
    }

    /// For a reminder the user just asked for: iOS drops it without permission.
    static func requestPermissionAndReschedule() {
        Task {
            if await NotificationManager.shared.requestAuthorizationIfNeededForLocalAlerts() {
                await shared.reschedule()
            }
        }
    }

    /// Rebuilds pending reminders for the active profile. Overlapping calls
    /// run one after another and only the newest writes.
    func reschedule(
        events: [ScheduleEvent]? = nil, terms: [WatchTerm]? = nil, now: Date = Date()
    ) async {
        generation &+= 1
        let current = generation
        let previous = running
        let task = Task { @MainActor in
            await previous?.value
            guard current == generation else { return }
            await apply(events: events ?? (LocalDB.shared.scheduleEvents + LocalDB.shared.birthdayEvents(now: now)), terms: terms ?? LocalDB.shared.terms, now: now)
        }
        running = task
        await task.value
    }

    private func apply(events: [ScheduleEvent], terms: [WatchTerm], now: Date) async {
        let pending = await center.pendingNotificationRequests()
        let ours = pending.filter { $0.identifier.hasPrefix(Self.identifierPrefix) }
        let status = await center.authorizationStatus()
        let canSchedule = status == .authorized || status == .provisional || status == .ephemeral
        let reminders = canSchedule ? Self.plan(
            events: events, terms: terms, leadMinutes: EventReminderSettings.current(), now: now,
            limit: min(Self.maximumReminders, Self.systemPendingLimit - (pending.count - ours.count))
        ) : []
        let keep = Set(reminders.map(\.identifier))
        let stale = ours.map(\.identifier).filter { !keep.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        let quietHours = QuietHoursSettings.current()
        let language = I18nManager.shared.lang
        for reminder in reminders {
            let interval = reminder.fireDate.timeIntervalSince(now)
            guard interval >= 1 else { continue }
            let request = UNNotificationRequest(
                identifier: reminder.identifier,
                content: Self.content(for: reminder, language: language, isSilent: quietHours.contains(reminder.fireDate)),
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            )
            do { try await center.add(request) } catch {
                AppLogger.persistence.error("Failed to schedule an event reminder: \(error.localizedDescription)")
            }
        }
    }

    private static func content(for reminder: Reminder, language: String, isSilent: Bool) -> UNNotificationContent {
        let event = reminder.event
        let content = UNMutableNotificationContent()
        content.title = event.keyword.isEmpty ? event.kind.title(language: language) : event.keyword
        let when: String
        if let step = event.ticketStep, step.kind == reminder.ticketStep {
            when = [
                ScheduleFormat.day(step.day.date(), language: language, now: reminder.fireDate),
                step.kind.title(language: language)
            ].joined(separator: " · ")
        } else {
            when = [
                ScheduleFormat.day(event.day(), language: language, now: reminder.fireDate),
                event.isAllDay ? nil : ScheduleFormat.time(event, language: language),
                event.isBirthday ? nil : event.kind.title(language: language),
                event.isDeadline && event.kind != .ticketPayment ? ScheduleFormat.deadline(language: language) : nil
            ].compactMap { $0 }.joined(separator: " · ")
        }
        content.subtitle = when
        content.body = String(event.title.prefix(180))
        // It can't wait for quiet hours to end like a new-post alert does, so
        // it is delivered on time without a sound.
        content.sound = isSilent ? nil : .default
        content.interruptionLevel = isSilent ? .passive : .active
        if let item = event.feedItem {
            content.userInfo = [
                "feed_item_id": item.id, "url": item.url, "platform": item.platform,
                "media_type": item.media_type, "published_at": item.published_at,
                "title": event.title, "watch_term_keyword": event.keyword
            ]
        }
        return content
    }
}
