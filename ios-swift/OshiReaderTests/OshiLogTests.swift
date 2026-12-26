import XCTest
@testable import OshiReader

final class OshiLogTests: XCTestCase {
    private func expense(_ id: String, _ keyword: String, _ amount: Int, _ day: OshiDay) -> OshiExpense {
        OshiExpense(id: id, keyword: keyword, amount: amount, day: day)
    }

    func testMonthTotalsAndSharesAreLargestFirst() {
        let october = OshiDay(year: 2026, month: 10, day: 8)
        let log = OshiLog(expenses: [
            expense("a", "れん", 7_900, october), expense("b", "みお", 9_800, october),
            expense("c", "みお", 4_700, OshiDay(year: 2026, month: 10, day: 31)),
            expense("d", "みお", 500, OshiDay(year: 2026, month: 11, day: 1)),
            expense("e", "みお", 500, OshiDay(year: 2025, month: 10, day: 8)),
        ])
        let rows = log.expenses(year: 2026, month: 10)
        XCTAssertEqual(rows.map(\.id).first, "c")
        XCTAssertEqual(OshiLog.total(rows), 22_400)
        XCTAssertEqual(OshiLog.shares(rows), [.init(keyword: "みお", amount: 14_500), .init(keyword: "れん", amount: 7_900)])
        XCTAssertEqual(OshiExpense.yen(22_400), "¥22,400")
    }

    func testAmountFieldAcceptsDigitsOnlyAndStaysInRange() {
        XCTAssertEqual(OshiExpense.amount(from: "¥9,800"), 9_800)
        XCTAssertEqual(OshiExpense.amount(from: "１２００"), 1_200)
        XCTAssertEqual(OshiExpense.amount(from: ""), 0)
        XCTAssertEqual(OshiExpense.amount(from: "999999999999999999999"), OshiExpense.maximumAmount)
    }

    func testFanDaysCountTheFirstDay() {
        let dates = OshiDates(since: OshiDay(year: 2024, month: 10, day: 8))
        XCTAssertEqual(dates.supportDay(on: OshiDay(year: 2024, month: 10, day: 8)), 1)
        XCTAssertEqual(dates.supportDay(on: OshiDay(year: 2026, month: 10, day: 8)), 731)
        XCTAssertNil(dates.supportDay(on: OshiDay(year: 2024, month: 10, day: 7)))
    }

    func testNextBirthdayIsTodayThenNextYearAndHandlesLeapDay() {
        let dates = OshiDates(birthday: OshiDay(year: 2000, month: 12, day: 14))
        XCTAssertEqual(dates.nextBirthday(from: OshiDay(year: 2026, month: 12, day: 14)), OshiDay(year: 2026, month: 12, day: 14))
        XCTAssertEqual(dates.nextBirthday(from: OshiDay(year: 2026, month: 12, day: 15)), OshiDay(year: 2027, month: 12, day: 14))
        let leap = OshiDates(birthday: OshiDay(year: 2000, month: 2, day: 29))
        XCTAssertEqual(leap.nextBirthday(from: OshiDay(year: 2027, month: 1, day: 1)), OshiDay(year: 2027, month: 3, day: 1))
        XCTAssertEqual(leap.nextBirthday(from: OshiDay(year: 2028, month: 1, day: 1)), OshiDay(year: 2028, month: 2, day: 29))
    }

    func testDayIgnoresTheDeviceCalendarsEra() {
        var calendar = Calendar(identifier: .japanese)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let day = OshiDay(year: 2026, month: 12, day: 26)
        XCTAssertEqual(OshiDay(day.date(in: calendar), calendar: calendar), day)
    }

    func testMonthNavigationCrossesYears() {
        let today = OshiDay(year: 2026, month: 1, day: 31)
        XCTAssertEqual(OshiLogView.month(offset: -1, from: today), OshiDay(year: 2025, month: 12, day: 1))
        XCTAssertEqual(OshiLogView.month(offset: 12, from: today), OshiDay(year: 2027, month: 1, day: 1))
    }

    func testSanitizingDropsDuplicatesAndBadDates() {
        let day = OshiDay(year: 2026, month: 10, day: 8)
        let log = OshiLog(
            expenses: [expense("a", "A", -5, day), expense("a", "A", 9, day), expense("b", "A", 9, OshiDay(year: 2026, month: 13, day: 1))],
            dates: ["A": OshiDates(since: OshiDay(year: 2026, month: 2, day: 30)), "B": OshiDates(birthday: day)]
        ).sanitized()
        XCTAssertEqual(log.expenses.map(\.id), ["a"])
        XCTAssertEqual(log.expenses.first?.amount, 0)
        XCTAssertEqual(Array(log.dates.keys), ["B"])
    }

    func testUnknownCategoryFromANewerVersionStillDecodes() throws {
        XCTAssertEqual(try JSONDecoder().decode([OshiExpenseCategory].self, from: Data(#"["goods","hologram"]"#.utf8)), [.goods, .other])
    }

    func testUnreadableEntriesAreSkippedNotTheWholeLog() throws {
        let json = """
        {"expenses":[
          {"id":"good","keyword":"A","amount":100,"title":"T","category":"goods","day":{"year":2026,"month":10,"day":8},"createdAt":0},
          {"id":"bad","keyword":"A","amount":"many","day":{"year":2026,"month":10,"day":8}},
          {"amount":300,"day":{"year":2026,"month":10,"day":9}}
        ],"dates":{"A":{"since":{"year":2024,"month":1,"day":2}},"B":{"since":"soon"}}}
        """
        let log = try JSONDecoder().decode(OshiLog.self, from: Data(json.utf8))
        XCTAssertEqual(log.expenses.map(\.amount), [100, 300])
        XCTAssertEqual(log.dates, ["A": OshiDates(since: OshiDay(year: 2024, month: 1, day: 2))])
        XCTAssertEqual(try JSONDecoder().decode(OshiLog.self, from: Data("{}".utf8)), OshiLog())
        XCTAssertEqual(try JSONDecoder().decode(OshiLog.self, from: JSONEncoder().encode(log)).expenses.map(\.id), log.expenses.map(\.id))
    }

    // MARK: - Reminders

    func testEditorOnlyPromisesRemindersThatAreScheduled() {
        func key(_ event: ScheduleEvent, lead: Int = 30) -> String? {
            EventReminderScheduler.ticketFooterKey(for: event, terms: [], leadMinutes: lead)
        }
        var event = concert(.won)
        XCTAssertEqual(key(event), "oshiTicketFooter")
        XCTAssertEqual(key(event, lead: 0), "oshiTicketFooterOff")
        event.reminder = false
        XCTAssertEqual(key(event), "oshiTicketFooterBellOff")
        XCTAssertTrue(steps(event).isEmpty)
        event.reminder = true
        XCTAssertEqual(key(event, lead: 0), "oshiTicketFooter")
        event.reminder = nil
        event.isManual = false
        XCTAssertEqual(key(event), "oshiTicketFooter", "Saving makes it the user's own event")
        XCTAssertNil(key(concert(.paid)))
    }

    func testBirthdayFollowsTheKeywordsNotificationSwitch() {
        let birthday = ScheduleEvent.birthday(of: "A", on: OshiDay(year: 2026, month: 12, day: 14), language: "en")
        func enabled(notify: Bool, lead: Int = 30) -> Bool {
            EventReminderScheduler.isEnabled(birthday, terms: [WatchTerm(keyword: "A", notify_on_new: notify)], leadMinutes: lead)
        }
        XCTAssertTrue(enabled(notify: true))
        XCTAssertFalse(enabled(notify: false))
        XCTAssertFalse(enabled(notify: true, lead: 0))
    }

    func testWidgetSkipsEventsTheUserIsNotGoingTo() {
        var lost = concert(.lost)
        lost.date = Date().addingTimeInterval(24 * 3600)
        var won = ScheduleEvent(id: "w", keyword: "A", title: "Sunday", kind: .live, date: Date().addingTimeInterval(48 * 3600), isAllDay: false)
        won.ticketStatus = .won
        XCTAssertEqual(LocalDB.widgetEvents(from: [lost, won], now: Date()).map(\.id), ["w"])
    }

    private var tokyo: Calendar { ScheduleEvent.japanCalendar }

    private func concert(_ status: OshiTicketStatus?) -> ScheduleEvent {
        var event = ScheduleEvent(
            id: "c", keyword: "A", title: "Tour", kind: .live, date: OshiDay(year: 2026, month: 10, day: 31).date(in: tokyo),
            isAllDay: true, isManual: true
        )
        event.ticketStatus = status
        event.ticketResultDay = OshiDay(year: 2026, month: 10, day: 9)
        event.paymentDueDay = OshiDay(year: 2026, month: 10, day: 13)
        return event
    }

    private func steps(_ event: ScheduleEvent, lead: Int = 30) -> [EventReminderScheduler.Reminder] {
        EventReminderScheduler.plan(
            events: [event], terms: [], leadMinutes: lead, now: OshiDay(year: 2026, month: 10, day: 1).date(in: tokyo), calendar: tokyo
        )
    }

    func testTicketRemindersFollowTheStatus() {
        func at(_ day: Int, _ hour: Int) -> Date { OshiDay(year: 2026, month: 10, day: day).date(in: tokyo).addingTimeInterval(Double(hour) * 3600) }
        let applied = steps(concert(.applied))
        XCTAssertEqual(applied.map(\.fireDate), [at(8, 20), at(9, 9), at(31, 9)])
        XCTAssertEqual(applied.map(\.ticketStep), [.ticketResult, .ticketResult, nil])
        XCTAssertEqual(steps(concert(.won)).map(\.fireDate), [at(12, 20), at(13, 9), at(31, 9)])
        XCTAssertEqual(steps(concert(.paid)).map(\.fireDate), [at(31, 9)])
        XCTAssertTrue(steps(concert(.lost)).isEmpty)
        XCTAssertTrue(steps(concert(.won), lead: 0).isEmpty)
    }
}

final class OshiLogStoreTests: XCTestCase {
    private let db = LocalDB.shared
    private var savedData: Data?

    @MainActor
    override func setUp() async throws {
        savedData = try db.exportBackupData()
        db.terms = [WatchTerm(id: "log-term", keyword: "みお")]
        db.scheduleEvents = []
        db.oshiLog = OshiLog()
    }

    @MainActor
    override func tearDown() async throws {
        if let savedData { try db.importBackupData(savedData) }
        db.flushPendingWrites()
    }

    private var expense: OshiExpense { OshiExpense(id: "x", keyword: "みお", amount: 9_800, title: "Tour", day: OshiDay(Date())) }

    @MainActor
    func testEditingUpdatesInPlaceAndOnlySyncNotices() {
        let dataRevision = db.dataRevision, syncRevision = db.syncRevision
        db.saveExpense(expense)
        var edited = expense
        edited.amount = 5_500
        db.saveExpense(edited)
        XCTAssertEqual(db.oshiLog.expenses.map(\.amount), [5_500])
        XCTAssertEqual(db.dataRevision, dataRevision, "Must not discard a running refresh")
        XCTAssertGreaterThan(db.syncRevision, syncRevision)
        db.removeExpense(id: "x")
        XCTAssertTrue(db.oshiLog.expenses.isEmpty)
    }

    @MainActor
    func testBackupRoundTripAndOlderBackupKeepsTheLog() throws {
        db.saveExpense(expense)
        db.setOshiDates(OshiDates(since: OshiDay(year: 2024, month: 10, day: 8)), keyword: "みお")
        let log = db.oshiLog
        let data = try db.exportBackupData()
        db.oshiLog = OshiLog()
        try db.importBackupData(data)
        XCTAssertEqual(db.oshiLog.dates, log.dates)
        XCTAssertEqual(db.oshiLog.expenses.map(\.id), ["x"])

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["oshi_log"] = nil
        try db.importBackupData(JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(db.oshiLog.expenses.map(\.id), ["x"], "An older device's data must not wipe the log")
    }

    /// What a build without My Oshi plans sends back after a sync.
    private func olderBuildSnapshot(of data: Data, reminder: Bool? = nil) throws -> Data {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["oshi_log"] = nil
        let events = object["schedule_events"] as? [[String: Any]] ?? []
        object["schedule_events"] = events.map { event in
            var copy = event
            for key in ["venue", "ticketStatus", "ticketResultDay", "paymentDueDay"] { copy[key] = nil }
            if let reminder { copy["reminder"] = reminder }
            return copy
        }
        return try JSONSerialization.data(withJSONObject: object)
    }

    @MainActor
    func testTicketDetailsSurviveASyncWithAnOlderDevice() throws {
        var event = ScheduleEvent(id: "manual:1", keyword: "みお", title: "Tour", kind: .live, date: Date().addingTimeInterval(864_000), isAllDay: false, isManual: true)
        event.venue = "Zepp Haneda"
        event.ticketStatus = .won
        event.paymentDueDay = OshiDay(year: 2027, month: 1, day: 5)
        db.scheduleEvents = [event]
        let keptLocalData = try db.importBackupData(olderBuildSnapshot(of: db.exportBackupData(), reminder: true))
        let merged = try XCTUnwrap(db.scheduleEvents.first)
        XCTAssertEqual(merged.reminder, true, "The other device's own edit is adopted")
        XCTAssertEqual(merged.ticketStatus, .won)
        XCTAssertEqual(merged.venue, "Zepp Haneda")
        XCTAssertEqual(merged.paymentDueDay, event.paymentDueDay)
        XCTAssertTrue(keptLocalData)
    }

    @MainActor
    func testClearedTicketFromACurrentDeviceIsNotRestored() throws {
        var event = ScheduleEvent(id: "manual:1", keyword: "みお", title: "Tour", kind: .live, date: Date().addingTimeInterval(864_000), isAllDay: false, isManual: true)
        db.scheduleEvents = [event]
        let cleared = try db.exportBackupData()
        event.ticketStatus = .won
        db.scheduleEvents = [event]
        XCTAssertFalse(try db.importBackupData(cleared))
        XCTAssertNil(db.scheduleEvents.first?.ticketStatus)
    }

    /// iCloud sync uploads again exactly when the import reports kept data.
    @MainActor
    func testImportReportsKeptLogSoSyncUploadsIt() throws {
        let revision = db.syncRevision
        XCTAssertFalse(try db.importBackupData(olderBuildSnapshot(of: db.exportBackupData())), "Nothing here to keep")
        db.saveExpense(expense)
        let data = try db.exportBackupData()
        XCTAssertFalse(try db.importBackupData(data), "Exact copy adopted")
        XCTAssertTrue(try db.importBackupData(olderBuildSnapshot(of: data)))
        XCTAssertGreaterThan(db.syncRevision, revision)
    }

    @MainActor
    func testOneBadExpenseDoesNotBlockARestore() throws {
        db.saveExpense(expense)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: db.exportBackupData()) as? [String: Any])
        var log = try XCTUnwrap(object["oshi_log"] as? [String: Any])
        log["expenses"] = try XCTUnwrap(log["expenses"] as? [Any]) + [["id": "bad"]]
        object["oshi_log"] = log
        try db.importBackupData(JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(db.oshiLog.expenses.map(\.id), ["x"])
    }

    @MainActor
    func testUnfollowingKeepsSpendingButStopsBirthdays() {
        db.saveExpense(expense)
        db.setOshiDates(OshiDates(birthday: OshiDay(year: 2000, month: 12, day: 14)), keyword: "みお")
        XCTAssertEqual(db.birthdayEvents().count, 1)
        db.deleteTerm(id: "log-term")
        XCTAssertTrue(db.birthdayEvents().isEmpty)
        XCTAssertEqual(db.oshiLog.expenses.count, 1)
    }

    @MainActor
    func testTicketDetailsSurviveOnAnAutomaticEvent() throws {
        let found = ScheduleEvent(id: "auto:1", keyword: "みお", title: "Tour", kind: .live, date: Date().addingTimeInterval(864_000), isAllDay: false)
        db.scheduleEvents = [found]
        var edited = found
        edited.ticketStatus = .won
        edited.venue = "Zepp Haneda"
        edited.paymentDueDay = OshiDay(year: 2027, month: 1, day: 5)
        db.saveScheduleEvent(edited)
        let saved = try XCTUnwrap(db.oshiPlans(now: Date()).first)
        XCTAssertTrue(saved.isManual)
        XCTAssertEqual(saved.ticketStatus, .won)
        XCTAssertEqual(saved.venue, "Zepp Haneda")
        XCTAssertEqual(saved.paymentDueDay, edited.paymentDueDay)
    }
}
