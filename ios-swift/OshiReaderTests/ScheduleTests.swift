import UserNotifications
import XCTest
@testable import OshiReader

final class ScheduleExtractorTests: XCTestCase {
    private let now = parseISO8601Date("2026-12-26T12:00:00Z")!

    private func events(_ title: String, body: String? = nil, keyword: String = "アイコ", published: String = "2026-12-26T00:00:00Z", source: String? = nil) -> [ScheduleEvent] {
        ScheduleExtractor.events(from: FeedItem(
            id: "news:1", platform: "news", url: "https://example.com/1", title: title, content_text: body,
            author: nil, thumbnail_url: nil, media_type: "article", published_at: published,
            watch_term_keyword: keyword, fetched_at: published, source: source
        ), now: now)
    }

    private func japan(_ value: String) -> Date { parseISO8601Date(value + ":00+09:00")! }

    func testReadsBroadcastWithTime() throws {
        let event = try XCTUnwrap(events("アイコ 1月1日(金)午後7時放送").first)
        XCTAssertEqual(event.kind, .tv)
        XCTAssertEqual(event.date, japan("2027-01-01T19:00"))
        XCTAssertFalse(event.isAllDay)
    }

    func testReadsFullWidthDateAndDropsPublisher() throws {
        let event = try XCTUnwrap(events("アイコ写真集が２０２７年２月２２日（月）、小学館より発売決定！ - PR TIMES").first)
        XCTAssertEqual(event.kind, .release)
        XCTAssertEqual(event.date, japan("2027-02-22T00:00"))
        XCTAssertTrue(event.isAllDay)
        XCTAssertFalse(event.title.contains("PR TIMES"))
    }

    func testTicketWindowIsADeadlineAtItsClose() throws {
        let event = try XCTUnwrap(events("アイコ FC先行:12月27日(日)12:00〜1月5日(火)23:59").first)
        XCTAssertEqual(event.kind, .ticketLottery)
        XCTAssertTrue(event.isDeadline)
        XCTAssertEqual(event.opensAt, japan("2026-12-27T12:00"))
        XCTAssertEqual(event.date, japan("2027-01-05T23:59"))
    }

    func testTicketSaleResultAndPaymentKinds() {
        XCTAssertEqual(events("アイコ チケット一般発売は1月16日10時から").map(\.kind), [.ticketSale])
        XCTAssertEqual(events("アイコ 当落発表 1月8日 18:00").map(\.kind), [.ticketResult])
        let payment = events("アイコ 入金締切:1月10日(日)まで")
        XCTAssertEqual(payment.map(\.kind), [.ticketPayment])
        XCTAssertEqual(payment.first?.isDeadline, true)
    }

    func testLateNightHoursFallOnTheNextDay() {
        XCTAssertEqual(events("アイコ 12月30日25:00放送").first?.date, japan("2026-12-31T01:00"))
        XCTAssertEqual(events("アイコ 12月30日深夜1時30分放送").first?.date, japan("2026-12-31T01:30"))
    }

    func testPrefersCurtainTimeOverDoors() {
        XCTAssertEqual(events("アイコ 1/10(日) 開場17:00 開演18:00 東京公演").first?.date, japan("2027-01-10T18:00"))
    }

    func testMultiDayRunKeepsItsLastDay() {
        let event = events("アイコ 2月13日（土）、14日（日）ライブ開催").first
        XCTAssertEqual(event?.date, japan("2027-02-13T00:00"))
        XCTAssertEqual(event?.endDate, japan("2027-02-14T00:00"))
    }

    func testEachDateTakesItsNearestCue() {
        XCTAssertEqual(events("アイコ 1月10日発売、1月20日放送").map(\.kind), [.release, .tv])
    }

    func testEnglishAnnouncement() throws {
        let event = try XCTUnwrap(events("Aiko to release new album on January 9 at 6 PM KST", keyword: "Aiko").first)
        XCTAssertEqual(event.kind, .release)
        XCTAssertEqual(event.date, japan("2027-01-09T18:00"))
    }

    func testIgnoresDatesThatAreNotUpcomingEvents() {
        for title in [
            "アイコ 1月10日生まれ", "アイコ 12月24日に放送された", "アイコ 1月10日放送は中止",
            "アイコ 2勝1/2 発売", "アイコ ver 1.5 リリース", "アイコ 2027年1月に放送決定", "別の人 1月10日放送",
        ] {
            XCTAssertEqual(events(title), [], title)
        }
    }

    func testBodyDatesCountOnlyWhenTheTitleNamesTheOshi() {
        XCTAssertEqual(events("アイコ新番組のお知らせ", body: "1月10日 21:00放送").map(\.kind), [.tv])
        XCTAssertEqual(events("年末の過ごし方", body: "アイコも出演。1月10日 21:00放送"), [])
    }

    func testRelativeDayNeedsAReliablePublishDate() {
        XCTAssertEqual(events("アイコ 今夜11時から生配信").first?.date, japan("2026-12-26T23:00"))
        XCTAssertEqual(events("アイコ 今夜11時から生配信", source: "google_news_unverified_date"), [])
    }

    func testLaterDaysSurviveATimedReportInEitherOrder() throws {
        let run = try XCTUnwrap(events("アイコ 2月13日（土）、14日（日）ライブ開催").first)
        let timed = try XCTUnwrap(events("アイコ 2月13日（土）18:00開演 ライブ").first)
        for order in [[run, timed], [timed, run]] {
            let merged = order.reduce(into: [ScheduleEvent]()) { $0 = ScheduleMerger.adding($1, to: $0) }
            XCTAssertEqual(merged.count, 1)
            XCTAssertEqual(merged.first?.date, japan("2027-02-13T18:00"))
            XCTAssertEqual(merged.first?.endDate, japan("2027-02-14T18:00"))
        }
    }

    func testSmallHoursTonightAreAfterMidnight() {
        // Published 09:00 on 26 December in Japan.
        XCTAssertEqual(events("アイコ 今夜0時から配信開始").first?.date, japan("2026-12-27T00:00"))
        XCTAssertEqual(events("アイコ 今夜12時から配信開始").first?.date, japan("2026-12-27T00:00"))
        XCTAssertEqual(events("アイコ 今夜8時から生配信").first?.date, japan("2026-12-26T20:00"))
    }

    func testNamesThatStartLikeAMonthAreNotDates() {
        XCTAssertTrue(events("NCT's Mark 1st solo concert", keyword: "Mark").isEmpty)
        XCTAssertTrue(events("Jungkook 3 concert films", keyword: "Jungkook").isEmpty)
        for month in ["Mar", "Mar.", "March"] {
            XCTAssertEqual(events("Mark concert on \(month) 1st", keyword: "Mark").first?.date, japan("2027-03-01T00:00"), month)
        }
        XCTAssertEqual(events("Mark concert on Sept 9, 2027", keyword: "Mark").first?.date, japan("2027-09-09T00:00"))
    }

    func testAllDayDatesIgnoreTheDeviceCalendarsEra() {
        let stored = japan("2027-01-10T00:00")
        let event = ScheduleEvent(id: "a", keyword: "A", title: "T", kind: .release, date: stored, isAllDay: true)
        for identifier in [Calendar.Identifier.japanese, .buddhist, .gregorian] {
            var calendar = Calendar(identifier: identifier)
            calendar.timeZone = TimeZone(identifier: "America/New_York")!
            let day = event.day(in: calendar)
            XCTAssertEqual(day, parseISO8601Date("2027-01-10T00:00:00-05:00"))
            XCTAssertEqual(ScheduleEvent.allDayDate(from: day, timeZone: calendar.timeZone), stored)
        }
    }

    func testYearlessDateInAnOldPostIsNotMovedToNextYear() {
        XCTAssertEqual(events("アイコ 1月10日放送", published: "2026-01-05T00:00:00Z"), [])
    }
}

final class ScheduleMergerTests: XCTestCase {
    private func event(_ id: String, hours: Double, allDay: Bool) -> ScheduleEvent {
        let day = ScheduleEvent.japanCalendar.date(from: DateComponents(year: 2027, month: 1, day: 10))!
        return ScheduleEvent(id: id, keyword: "A", title: id, kind: .tv, date: day.addingTimeInterval(hours * 3600), isAllDay: allDay)
    }

    func testRepeatReportsCollapseAndATimeRefinesTheRow() {
        var stored = event("a", hours: 0, allDay: true)
        stored.isHidden = true
        var events = ScheduleMerger.adding(event("b", hours: 0, allDay: true), to: [stored])
        XCTAssertEqual(events.count, 1)
        events = ScheduleMerger.adding(event("c", hours: 19, allDay: false), to: events)
        XCTAssertEqual(events.count, 1)
        XCTAssertFalse(events[0].isAllDay)
        XCTAssertTrue(events[0].isHidden, "A removed event must stay removed")
        events = ScheduleMerger.adding(event("d", hours: 22, allDay: false), to: events)
        XCTAssertEqual(events.count, 2)
    }
}

final class ScheduleEventTimingTests: XCTestCase {
    func testAllDayKeepsItsDateAcrossTimeZones() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let date = ScheduleEvent.japanCalendar.date(from: DateComponents(year: 2027, month: 1, day: 10))!
        let event = ScheduleEvent(id: "a", keyword: "A", title: "t", kind: .release, date: date, isAllDay: true)
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: event.day(in: calendar)), DateComponents(year: 2027, month: 1, day: 10))
    }

    func testRunInProgressIsListedTodayAndADeadlineEndsOnTime() {
        let calendar = ScheduleEvent.japanCalendar
        let start = calendar.date(from: DateComponents(year: 2027, month: 1, day: 10))!
        let now = start.addingTimeInterval(36 * 3600)
        var run = ScheduleEvent(id: "a", keyword: "A", title: "t", kind: .live, date: start, isAllDay: true)
        XCTAssertFalse(run.isUpcoming(at: now, calendar: calendar))
        run.endDate = start.addingTimeInterval(2 * 24 * 3600)
        XCTAssertTrue(run.isUpcoming(at: now, calendar: calendar))
        XCTAssertEqual(run.listedDay(now: now, calendar: calendar), calendar.startOfDay(for: now))
        let deadline = ScheduleEvent(id: "b", keyword: "A", title: "t", kind: .ticketLottery, date: now, isAllDay: false, isDeadline: true)
        XCTAssertFalse(deadline.isUpcoming(at: now.addingTimeInterval(1), calendar: calendar))
    }
}

final class EventReminderPlanTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(_ id: String, inHours hours: Double, manual: Bool = true, deadline: Bool = false, reminder: Bool? = nil) -> ScheduleEvent {
        ScheduleEvent(id: id, keyword: "A", title: id, kind: .live, date: now.addingTimeInterval(hours * 3600), isAllDay: false, isDeadline: deadline, isManual: manual, reminder: reminder)
    }

    private func plan(_ events: [ScheduleEvent], notify: Bool = false, lead: Int = 30, limit: Int = 12) -> [EventReminderScheduler.Reminder] {
        EventReminderScheduler.plan(events: events, terms: [WatchTerm(keyword: "A", notify_on_new: notify)], leadMinutes: lead, now: now, limit: limit)
    }

    func testAutomaticEventsFollowTheKeywordUnlessOverridden() {
        XCTAssertTrue(plan([event("a", inHours: 5, manual: false)]).isEmpty)
        XCTAssertEqual(plan([event("a", inHours: 5, manual: false)], notify: true).count, 1)
        XCTAssertEqual(plan([event("a", inHours: 5, manual: false, reminder: true)]).count, 1)
        XCTAssertTrue(plan([event("a", inHours: 5, reminder: false)], notify: true).isEmpty)
    }

    func testDeadlineAlsoRemindsADayAhead() {
        XCTAssertEqual(plan([event("a", inHours: 48, deadline: true)]).map(\.fireDate), [
            now.addingTimeInterval(24 * 3600), now.addingTimeInterval(47.5 * 3600),
        ])
    }

    func testKeepsOnlyTheNearestAndSkipsPastOrOff() {
        let events = (1...30).map { event("e\($0)", inHours: Double(31 - $0)) }
        XCTAssertEqual(plan(events, limit: 3).map(\.event.id), ["e30", "e29", "e28"])
        XCTAssertTrue(plan(events, limit: -2).isEmpty)
        XCTAssertTrue(plan(events, lead: 0).isEmpty)
        XCTAssertTrue(plan([event("found", inHours: 5, manual: false)], notify: true, lead: 0).isEmpty)
        XCTAssertEqual(plan([event("bell", inHours: 5, manual: false, reminder: true)], lead: 0).map(\.fireDate),
                       [now.addingTimeInterval(4.5 * 3600)], "A bell overrides Off")
        XCTAssertTrue(plan([event("soon", inHours: 0.2)]).isEmpty)
    }
}

final class ScheduleStoreTests: XCTestCase {
    private let db = LocalDB.shared
    private var savedData: Data?

    // Several tests here write to disk (backup import, keyword deletion), so
    // put back the stored profile, not just the in-memory values.
    @MainActor
    override func setUp() async throws {
        savedData = try db.exportBackupData()
        db.terms = [WatchTerm(id: "schedule-term", keyword: "アイコ")]
        db.feedItems = []
        db.scheduleEvents = []
    }

    @MainActor
    override func tearDown() async throws {
        if let savedData { try db.importBackupData(savedData) }
        db.flushPendingWrites()
    }

    private func item(_ title: String, platform: String = "news") -> FeedItem {
        let stamp = iso8601String(from: Date())
        return FeedItem(id: "\(platform):x", platform: platform, url: "https://example.com/x", title: title, content_text: nil, author: nil,
                        thumbnail_url: nil, media_type: "article", published_at: stamp, watch_term_keyword: "アイコ", fetched_at: stamp)
    }

    private var announcement: String {
        let parts = ScheduleEvent.japanCalendar.dateComponents([.year, .month, .day], from: Date().addingTimeInterval(5 * 24 * 3600))
        return "アイコ \(parts.year!)年\(parts.month!)月\(parts.day!)日 20:00放送"
    }

    @MainActor
    func testRemovedEventStaysRemovedAndOutlivesItsPost() async {
        db.feedItems = [item(announcement)]
        await db.updateSchedule()
        XCTAssertEqual(db.visibleScheduleEvents.count, 1)
        db.feedItems = []
        await db.updateSchedule()
        XCTAssertEqual(db.visibleScheduleEvents.count, 1)
        db.removeScheduleEvent(id: db.scheduleEvents[0].id)
        await db.updateSchedule(extraItems: [item(announcement)])
        XCTAssertTrue(db.visibleScheduleEvents.isEmpty)
    }

    @MainActor
    func testScanDoesNotAdvanceDataRevision() async {
        let revision = db.dataRevision
        await db.updateSchedule(extraItems: [item(announcement)])
        XCTAssertEqual(db.scheduleEvents.count, 1)
        XCTAssertEqual(db.dataRevision, revision)
    }

    @MainActor
    func testForumPostsAreNotScheduled() async {
        await db.updateSchedule(extraItems: [item(announcement, platform: "5ch")])
        XCTAssertTrue(db.scheduleEvents.isEmpty)
    }

    @MainActor
    func testEditingAnAutomaticEventSurvivesTheNextScan() async throws {
        await db.updateSchedule(extraItems: [item(announcement)])
        var edited = try XCTUnwrap(db.visibleScheduleEvents.first)
        edited.title = "Mine"
        edited.date = edited.date.addingTimeInterval(24 * 3600)
        db.saveScheduleEvent(edited)
        await db.updateSchedule(extraItems: [item(announcement)])
        XCTAssertEqual(db.visibleScheduleEvents.map(\.title), ["Mine"])
    }

    @MainActor
    func testBackupRoundTripAndOlderBackupWithoutSchedule() async throws {
        await db.updateSchedule(extraItems: [item(announcement)])
        let events = db.scheduleEvents
        let data = try db.exportBackupData()
        db.scheduleEvents = []
        try db.importBackupData(data)
        XCTAssertEqual(db.scheduleEvents.map(\.id), events.map(\.id))

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["schedule_events"] = nil
        try db.importBackupData(JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(db.scheduleEvents.map(\.id), events.map(\.id), "An older device's data must not wipe the schedule")
    }

    @MainActor
    func testDeletingAKeywordRemovesFoundEventsButKeepsTypedOnes() async {
        await db.updateSchedule(extraItems: [item(announcement)])
        db.saveScheduleEvent(ScheduleEvent(id: "draft", keyword: "アイコ", title: "Mine", kind: .live, date: Date().addingTimeInterval(9 * 24 * 3600), isAllDay: false, isManual: true))
        XCTAssertEqual(db.scheduleEvents.count, 2)
        db.deleteTerm(id: "schedule-term")
        XCTAssertEqual(db.scheduleEvents.map(\.title), ["Mine"])
    }

    @MainActor
    func testEditingTheScheduleDoesNotDiscardARunningRefresh() async throws {
        await db.updateSchedule(extraItems: [item(announcement)])
        let refreshRevision = db.dataRevision, syncRevision = db.syncRevision
        db.setScheduleReminder(id: try XCTUnwrap(db.scheduleEvents.first).id, isOn: true)
        XCTAssertGreaterThan(db.syncRevision, syncRevision, "iCloud sync must still notice")
        let result = db.mergeItemsResult(newItems: [item("アイコ news")], sourceRevision: refreshRevision)
        XCTAssertEqual(result.addedCount, 1)
    }

    @MainActor
    func testFullScheduleStillMakesARestorableBackup() async throws {
        let soon = Date().addingTimeInterval(24 * 3600)
        db.scheduleEvents = (0..<LocalDB.maximumScheduleEvents).map {
            ScheduleEvent(id: "auto:\($0)", keyword: "アイコ", title: "E\($0)", kind: .tv, date: soon.addingTimeInterval(Double($0) * 3600), isAllDay: false)
        }
        var edited = db.scheduleEvents[0]
        edited.title = "Mine"
        db.saveScheduleEvent(edited)
        XCTAssertEqual(db.scheduleEvents.count, LocalDB.maximumScheduleEvents)
        XCTAssertTrue(db.visibleScheduleEvents.contains { $0.title == "Mine" })
        XCTAssertTrue(db.scheduleEvents.contains { $0.id == "auto:0" && $0.isHidden })
        try db.importBackupData(db.exportBackupData())
        XCTAssertEqual(db.scheduleEvents.count, LocalDB.maximumScheduleEvents)
    }

    @MainActor
    func testWidgetKeepsEventsOfAQuietKeyword() {
        let now = Date()
        func event(_ id: String, _ keyword: String, _ hours: Double) -> ScheduleEvent {
            ScheduleEvent(id: id, keyword: keyword, title: id, kind: .tv, date: now.addingTimeInterval(hours * 3600), isAllDay: false)
        }
        let events = (1...100).map { event("busy\($0)", "A", Double($0)) } + [event("quiet", "B", 500)]
        let shown = LocalDB.widgetEvents(from: events, now: now)
        XCTAssertEqual(shown.count, 81)
        XCTAssertEqual(shown.last?.id, "quiet")
    }
}
