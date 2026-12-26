import Foundation

enum OshiExpenseCategory: String, Codable, CaseIterable, Identifiable {
    case ticket, goods, media, streaming, travel, food, gift, other

    var id: String { rawValue }

    /// A category added by a newer version must not make a backup unreadable.
    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
    }

    var systemImage: String {
        switch self {
        case .ticket: return "ticket"
        case .goods: return "bag"
        case .media: return "opticaldisc"
        case .streaming: return "play.rectangle"
        case .travel: return "tram"
        case .food: return "cup.and.saucer"
        case .gift: return "gift"
        case .other: return "yensign.circle"
        }
    }

    var titleKey: String { "expenseCategory_\(rawValue)" }
}

/// Money spent on an oshi, in yen.
struct OshiExpense: Codable, Hashable, Identifiable {
    static let maximumAmount = 99_999_999

    var id: String = UUID().uuidString
    /// Empty when it isn't filed under an oshi.
    var keyword: String
    var amount: Int
    var title: String = ""
    var category: OshiExpenseCategory = .goods
    var place: String? = nil
    var day: OshiDay
    var createdAt: Date = Date()

    static func newestFirst(_ lhs: OshiExpense, _ rhs: OshiExpense) -> Bool {
        if lhs.day != rhs.day { return lhs.day > rhs.day }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
        return lhs.id < rhs.id
    }

    /// The number typed in the amount field: any script's digits, no more
    /// than the maximum has.
    static func amount(from text: String) -> Int {
        text.compactMap(\.wholeNumberValue).filter { (0...9).contains($0) }.prefix(8).reduce(0) { $0 * 10 + $1 }
    }

    static func yen(_ amount: Int) -> String {
        "¥" + amount.formatted(.number.locale(Locale(identifier: "en_US")))
    }
}

/// Personal dates for one oshi.
struct OshiDates: Codable, Hashable {
    /// The day the user became a fan.
    var since: OshiDay? = nil
    var birthday: OshiDay? = nil

    var isEmpty: Bool { since == nil && birthday == nil }

    /// "Day N": the first day counts as 1. nil when unset or in the future.
    func supportDay(on today: OshiDay) -> Int? {
        guard let since, since <= today else { return nil }
        return since.days(until: today) + 1
    }

    /// Today or the next one after it. 29 February falls on 1 March in a
    /// common year.
    func nextBirthday(from today: OshiDay) -> OshiDay? {
        guard let birthday else { return nil }
        return [today.year, today.year + 1]
            .map { OshiDay(year: $0, month: birthday.month, day: birthday.day).normalized }
            .first { $0 >= today }
    }
}

/// What the user records about supporting their oshi. Stored as one file per
/// profile, carried by backups and iCloud sync.
struct OshiLog: Codable, Equatable {
    static let maximumExpenses = 10_000

    var expenses: [OshiExpense] = []
    var dates: [String: OshiDates] = [:]

    struct Share: Equatable, Identifiable {
        let keyword: String
        let amount: Int
        var id: String { keyword }
    }

    func expenses(year: Int, month: Int) -> [OshiExpense] {
        expenses.filter { $0.day.year == year && $0.day.month == month }.sorted(by: OshiExpense.newestFirst)
    }

    static func total(_ expenses: [OshiExpense]) -> Int {
        expenses.reduce(0) { $0 + $1.amount }
    }

    /// Spending per oshi, largest first.
    static func shares(_ expenses: [OshiExpense]) -> [Share] {
        Dictionary(grouping: expenses, by: \.keyword)
            .map { Share(keyword: $0.key, amount: total($0.value)) }
            .filter { $0.amount > 0 }
            .sorted { ($1.amount, $0.keyword) < ($0.amount, $1.keyword) }
    }

    /// Makes an imported or edited log safe to show: one row per id, amounts
    /// and dates in range, oldest rows dropped past the limit.
    func sanitized() -> OshiLog {
        var seen = Set<String>()
        var rows = expenses.compactMap { row -> OshiExpense? in
            guard row.day.isValid, seen.insert(row.id).inserted else { return nil }
            var copy = row
            copy.amount = min(max(row.amount, 0), OshiExpense.maximumAmount)
            return copy
        }
        if rows.count > Self.maximumExpenses {
            rows = Array(rows.sorted(by: OshiExpense.newestFirst).prefix(Self.maximumExpenses))
        }
        let validDates = dates.mapValues {
            OshiDates(since: $0.since.flatMap { $0.isValid ? $0 : nil }, birthday: $0.birthday.flatMap { $0.isValid ? $0 : nil })
        }.filter { !$0.value.isEmpty }
        return OshiLog(expenses: rows, dates: validDates)
    }
}

// In extensions, so the memberwise initializers stay.
extension OshiExpense {
    /// Only the amount and the day are needed to keep a row.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString,
            keyword: try container.decodeIfPresent(String.self, forKey: .keyword) ?? "",
            amount: try container.decode(Int.self, forKey: .amount),
            title: try container.decodeIfPresent(String.self, forKey: .title) ?? "",
            category: try container.decodeIfPresent(OshiExpenseCategory.self, forKey: .category) ?? .other,
            place: try container.decodeIfPresent(String.self, forKey: .place),
            day: try container.decode(OshiDay.self, forKey: .day),
            createdAt: try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast
        )
    }
}

extension OshiLog {
    /// Skips entries it can't read. Failing instead would load an empty log,
    /// and the next edit would save that over every other entry.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rows = try container.decodeIfPresent([FailableDecodable<OshiExpense>].self, forKey: .expenses) ?? []
        let days = try container.decodeIfPresent([String: FailableDecodable<OshiDates>].self, forKey: .dates) ?? [:]
        self.init(expenses: rows.compactMap(\.value), dates: days.compactMapValues(\.value))
        let skipped = rows.count - expenses.count + days.count - dates.count
        if skipped > 0 { AppLogger.persistence.error("Skipped \(skipped) malformed oshi log entries") }
    }
}

extension ScheduleEvent {
    private static let birthdayPrefix = "birthday:"

    /// Made from `OshiDates` when needed, never stored with the schedule.
    var isBirthday: Bool { id.hasPrefix(Self.birthdayPrefix) }

    static func birthday(of keyword: String, on day: OshiDay, language: String) -> ScheduleEvent {
        let suffix = ["ja": "の誕生日", "zh-TW": "的生日", "zh-CN": "的生日"][language] ?? "'s birthday"
        return ScheduleEvent(
            id: birthdayPrefix + keyword, keyword: keyword, title: keyword + suffix, kind: .other,
            date: day.date(in: japanCalendar), isAllDay: true, isManual: true
        )
    }

    /// Whether it belongs on My Oshi: something to attend, a ticket step, or
    /// anything the user wrote. Broadcasts and releases found in the news
    /// stay on the feed's schedule.
    var isForOshiPlans: Bool { isManual || kind.isTicket || kind == .live || kind == .event }

    /// Counts as having been there, once it is over.
    var isAttendable: Bool {
        isManual && !isBirthday && (kind == .live || kind == .event) && ticketStatus != .lost && ticketStatus != .applied
    }

    func daysLeft(now: Date, calendar: Calendar = .current) -> Int {
        OshiDay(now, calendar: calendar).days(until: OshiDay(listedDay(now: now, calendar: calendar), calendar: calendar))
    }
}
