import Foundation
import SwiftUI

enum ScheduleEventKind: String, Codable, CaseIterable, Identifiable {
    case tv, radio, live, stream, release, event
    case ticketLottery, ticketSale, ticketResult, ticketPayment
    case other

    var id: String { rawValue }

    var isTicket: Bool {
        switch self {
        case .ticketLottery, .ticketSale, .ticketResult, .ticketPayment: return true
        default: return false
        }
    }

    var systemImage: String {
        switch self {
        case .tv: return "tv"
        case .radio: return "radio"
        case .live: return "music.mic"
        case .stream: return "play.rectangle"
        case .release: return "opticaldisc"
        case .event: return "person.3"
        case .ticketLottery, .ticketSale: return "ticket"
        case .ticketResult: return "checkmark.seal"
        case .ticketPayment: return "creditcard"
        case .other: return "calendar"
        }
    }

    /// Kept here rather than in `I18nManager` because the widget needs it too.
    func title(language: String) -> String {
        let names: [String: String]
        switch self {
        case .tv: names = ["en": "TV", "ja": "テレビ", "zh-TW": "電視", "zh-CN": "电视"]
        case .radio: names = ["en": "Radio", "ja": "ラジオ", "zh-TW": "廣播", "zh-CN": "广播"]
        case .live: names = ["en": "Live", "ja": "ライブ", "zh-TW": "演唱會", "zh-CN": "演唱会"]
        case .stream: names = ["en": "Stream", "ja": "配信", "zh-TW": "直播", "zh-CN": "直播"]
        case .release: names = ["en": "Release", "ja": "リリース", "zh-TW": "發行", "zh-CN": "发行"]
        case .event: names = ["en": "Event", "ja": "イベント", "zh-TW": "活動", "zh-CN": "活动"]
        case .ticketLottery: names = ["en": "Lottery entry", "ja": "先行・抽選受付", "zh-TW": "抽選登記", "zh-CN": "抽选登记"]
        case .ticketSale: names = ["en": "General sale", "ja": "一般発売", "zh-TW": "公開售票", "zh-CN": "公开售票"]
        case .ticketResult: names = ["en": "Lottery results", "ja": "当落発表", "zh-TW": "抽選結果", "zh-CN": "抽选结果"]
        case .ticketPayment: names = ["en": "Payment due", "ja": "入金締切", "zh-TW": "付款截止", "zh-CN": "付款截止"]
        case .other: names = ["en": "Other", "ja": "その他", "zh-TW": "其他", "zh-CN": "其他"]
        }
        return names[language] ?? names["en"] ?? rawValue
    }
}

/// A calendar date with no time zone: "10 January" stays the 10th wherever
/// the phone is.
struct OshiDay: Codable, Hashable, Comparable {
    var year: Int
    var month: Int
    var day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on in the calendar's time zone. Always a Gregorian
    /// year: `Calendar.current` can be 和暦.
    init(_ date: Date, calendar: Calendar = .current) {
        let parts = Self.gregorian(calendar.timeZone).dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    private static func gregorian(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private static let utc = gregorian(TimeZone(secondsFromGMT: 0)!)

    /// Start of this day in the calendar's time zone.
    func date(in calendar: Calendar = .current) -> Date {
        Self.gregorian(calendar.timeZone).date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    /// 29 February in a common year becomes 1 March.
    var normalized: OshiDay { OshiDay(date(in: Self.utc), calendar: Self.utc) }

    var isValid: Bool { (1...9999).contains(year) && (1...12).contains(month) && (1...31).contains(day) && normalized == self }

    func days(until other: OshiDay) -> Int {
        Self.utc.dateComponents([.day], from: date(in: Self.utc), to: other.date(in: Self.utc)).day ?? 0
    }

    static func < (lhs: OshiDay, rhs: OshiDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

/// Where the user stands with a ticket for an entry.
enum OshiTicketStatus: String, Codable, CaseIterable, Identifiable {
    case applied, won, paid, lost

    var id: String { rawValue }

    func title(language: String) -> String {
        let names: [String: String]
        switch self {
        case .applied: names = ["en": "Applied", "ja": "応募中", "zh-TW": "已登記", "zh-CN": "已登记"]
        case .won: names = ["en": "Won", "ja": "当選", "zh-TW": "中選", "zh-CN": "中签"]
        case .paid: names = ["en": "Paid", "ja": "入金済み", "zh-TW": "已付款", "zh-CN": "已付款"]
        case .lost: names = ["en": "Not selected", "ja": "落選", "zh-TW": "未中選", "zh-CN": "未中签"]
        }
        return names[language] ?? names["en"] ?? rawValue
    }
}

/// One dated entry on the schedule: read from a post by `ScheduleExtractor`
/// or typed in by the user.
struct ScheduleEvent: Codable, Hashable, Identifiable {
    let id: String
    var keyword: String
    var title: String
    var kind: ScheduleEventKind
    /// When it starts — or, for a deadline, when it closes. An all-day entry
    /// holds midnight in Japan and must be read through `day(in:)`.
    var date: Date
    var endDate: Date? = nil
    /// First day of an entry window whose close is `date`.
    var opensAt: Date? = nil
    var isAllDay: Bool
    var isDeadline: Bool = false
    var url: String? = nil
    var platform: String? = nil
    var thumbnailURL: String? = nil
    var isManual: Bool = false
    /// Removed by the user. The row is kept so a later scan of the same post
    /// can't bring it back.
    var isHidden: Bool = false
    /// The user's own bell choice; nil follows the keyword's alert setting.
    var reminder: Bool? = nil
    var venue: String? = nil
    var ticketStatus: OshiTicketStatus? = nil
    /// When the lottery result comes out.
    var ticketResultDay: OshiDay? = nil
    /// The last day to pay for a ticket that was won.
    var paymentDueDay: OshiDay? = nil

    /// Whether it carries fields a build without My Oshi plans doesn't know.
    var hasPlanDetails: Bool {
        venue != nil || ticketStatus != nil || ticketResultDay != nil || paymentDueDay != nil
    }

    mutating func copyPlanDetails(from other: ScheduleEvent) {
        venue = other.venue
        ticketStatus = other.ticketStatus
        ticketResultDay = other.ticketResultDay
        paymentDueDay = other.paymentDueDay
    }

    /// The date the user has to act on next: the result while waiting for it,
    /// the payment once the ticket is won.
    var ticketStep: (kind: ScheduleEventKind, day: OshiDay)? {
        switch ticketStatus {
        case .applied: return ticketResultDay.map { (.ticketResult, $0) }
        case .won: return paymentDueDay.map { (.ticketPayment, $0) }
        case .paid, .lost, nil: return nil
        }
    }

    static let japanCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? TimeZone(secondsFromGMT: 9 * 3600)!
        return calendar
    }()

    private static func gregorian(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// The stored form of an all-day date picked on this phone.
    static func allDayDate(from picked: Date, timeZone: TimeZone = .current) -> Date {
        let parts = gregorian(timeZone).dateComponents([.year, .month, .day], from: picked)
        return japanCalendar.date(from: parts) ?? picked
    }

    /// Start of the calendar day this belongs under. "1月10日" means the 10th
    /// wherever the phone is, so an all-day date is moved across by its
    /// year/month/day instead of by its instant.
    func day(in calendar: Calendar = .current) -> Date {
        Self.day(of: date, isAllDay: isAllDay, in: calendar)
    }

    private static func day(of date: Date, isAllDay: Bool, in calendar: Calendar) -> Date {
        guard isAllDay else { return calendar.startOfDay(for: date) }
        // Always through a Gregorian year: `Calendar.current` may be the
        // Japanese or Buddhist calendar, where 2027 is another year entirely.
        let parts = japanCalendar.dateComponents([.year, .month, .day], from: date)
        return gregorian(calendar.timeZone).date(from: parts).map(calendar.startOfDay(for:)) ?? calendar.startOfDay(for: date)
    }

    func lastDay(in calendar: Calendar = .current) -> Date {
        max(day(in: calendar), endDate.map { Self.day(of: $0, isAllDay: isAllDay, in: calendar) } ?? .distantPast)
    }

    /// The day the timeline lists it under: a run already in progress is
    /// under today, not under a first day that has scrolled away.
    func listedDay(now: Date = Date(), calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let first = day(in: calendar)
        return first < today && lastDay(in: calendar) >= today ? today : first
    }

    /// Whether it still belongs on a glanceable "coming up" list.
    func isUpcoming(at now: Date, calendar: Calendar = .current) -> Bool {
        guard !isAllDay else { return lastDay(in: calendar) >= calendar.startOfDay(for: now) }
        if isDeadline { return date >= now }
        return max(endDate ?? .distantPast, date.addingTimeInterval(3600)) >= now
    }

    /// The post behind this entry, in the shape the reader and the
    /// `oshireader://article` link already understand.
    var feedItem: FeedItem? {
        guard let url, !url.isEmpty else { return nil }
        let stamp = iso8601String(from: Date())
        return FeedItem(
            // From the URL, not `id`: that holds the keyword, which can make
            // the reader's percent-encoded cache file name too long.
            id: "schedule:\(OshiAccent.hash(url))", platform: platform ?? "web", url: url, title: title,
            content_text: nil, author: nil, thumbnail_url: thumbnailURL,
            media_type: "article", published_at: stamp,
            watch_term_keyword: keyword, fetched_at: stamp
        )
    }

    static func precedes(_ lhs: ScheduleEvent, _ rhs: ScheduleEvent) -> Bool {
        if lhs.date != rhs.date { return lhs.date < rhs.date }
        return lhs.id < rhs.id
    }
}

/// Labels shared by the timeline and the widget.
enum ScheduleFormat {
    private static let lock = NSLock()
    private static var formatters: [String: DateFormatter] = [:]
    private static let locales = ["en": "en_US", "ja": "ja_JP", "zh-TW": "zh_Hant_TW", "zh-CN": "zh_Hans_CN"]

    private static func string(_ date: Date, language: String, format: String? = nil, template: String? = nil) -> String {
        lock.lock()
        defer { lock.unlock() }
        let zone = TimeZone.current
        let key = "\(language)|\(format ?? "")|\(template ?? "")|\(zone.identifier)"
        let formatter: DateFormatter
        if let cached = formatters[key] {
            formatter = cached
        } else {
            formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: locales[language] ?? language)
            formatter.timeZone = zone
            if let format { formatter.dateFormat = format }
            if let template { formatter.setLocalizedDateFormatFromTemplate(template) }
            formatters[key] = formatter
        }
        return formatter.string(from: date)
    }

    static func time(_ event: ScheduleEvent, language: String) -> String {
        guard !event.isAllDay else {
            return ["ja": "終日", "zh-TW": "整天", "zh-CN": "全天"][language] ?? "All day"
        }
        return string(event.date, language: language, format: "HH:mm")
    }

    /// `short` drops the date after "Today" / "Tomorrow", for tight spaces.
    static func day(_ day: Date, language: String, now: Date = Date(), short: Bool = false) -> String {
        let calendar = Calendar.current
        let label = string(day, language: language, template: "MdEEE")
        if calendar.isDate(day, inSameDayAs: now) {
            return (["ja": "今日", "zh-TW": "今天", "zh-CN": "今天"][language] ?? "Today") + (short ? "" : " " + label)
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(day, inSameDayAs: tomorrow) {
            return (["ja": "明日", "zh-TW": "明天", "zh-CN": "明天"][language] ?? "Tomorrow") + (short ? "" : " " + label)
        }
        return label
    }

    static func month(_ date: Date, language: String) -> String {
        string(date, language: language, template: "yMMMM")
    }

    /// "10/3 – 10/9" for a window or a run; nil for a single moment.
    static func span(_ event: ScheduleEvent, language: String) -> String? {
        let calendar = Calendar.current
        func startOf(_ date: Date) -> Date {
            var copy = event
            copy.date = date
            return copy.day(in: calendar)
        }
        let first = startOf(event.opensAt ?? event.date)
        let last = event.opensAt == nil ? event.lastDay(in: calendar) : event.day(in: calendar)
        guard first < last else { return nil }
        return string(first, language: language, template: "Md") + " – " + string(last, language: language, template: "Md")
    }

    static func deadline(language: String) -> String {
        ["ja": "締切", "zh-TW": "截止", "zh-CN": "截止"][language] ?? "Deadline"
    }
}

/// A stable colour per oshi, the same in the app and the widget.
enum OshiAccent {
    private static let palette: [Color] = [
        .purple, .blue, .pink, .orange, .teal, .indigo, .green, .red, .brown, .cyan, .mint, .yellow,
        Color(red: 0.55, green: 0.2, blue: 0.35), Color(red: 0.35, green: 0.45, blue: 0.2), Color(red: 0.2, green: 0.3, blue: 0.5)
    ]

    static func color(for keyword: String) -> Color {
        palette[Int(hash(keyword) % UInt64(palette.count))]
    }

    /// FNV-1a: `hashValue` differs between launches and processes.
    static func hash(_ value: String) -> UInt64 {
        value.utf8.reduce(14695981039346656037) { ($0 ^ UInt64($1)) &* 1099511628211 }
    }
}
