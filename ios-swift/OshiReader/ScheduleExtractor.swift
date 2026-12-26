import Foundation

/// Reads dated announcements ("1月30日(土)19時放送決定", "FC先行 12/20 12:00〜12/28
/// 23:59") out of a post's own text, on the device.
///
/// Precision over recall: a date only counts with a cue word close to it in
/// the same sentence, because most dates in a news story aren't something to
/// attend. Times are read as Japan time (Korea shares the offset).
enum ScheduleExtractor {
    private static let maximumTextLength = 3_000
    private static let maximumEventsPerItem = 6
    private static let maximumLeadTime: TimeInterval = 400 * 24 * 3600
    private static let cueDistanceBefore = 24
    private static let cueDistanceAfter = 32

    // MARK: - Patterns

    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static let japaneseDate = regex(
        #"(?<![\d/.])(?:(20\d{2})\s*([年/.\-])\s*)?(1[0-2]|0?[1-9])\s*([月/.\-])\s*(3[01]|[12]\d|0?[1-9])(?![\d/.:])\s*(日(?!間|目|連続))?\s*(?:\(\s*([月火水木金土日]|mon|tue|wed|thu|fri|sat|sun)[^)]{0,8}\))?"#,
        [.caseInsensitive]
    )
    /// Whole month names or their abbreviations only: "Mark 1st" isn't March.
    private static let englishDate = regex(
        #"\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)(?:(?<=Jan)uary|(?<=Feb)ruary|(?<=Mar)ch|(?<=Apr)il|(?<=Jun)e|(?<=Jul)y|(?<=Aug)ust|(?<=Sep)t(?:ember)?|(?<=Oct)ober|(?<=Nov)ember|(?<=Dec)ember)?\.?\s+(3[01]|[12]\d|0?[1-9])(?:st|nd|rd|th)?\b(?:,?\s+(20\d{2}))?"#
    )
    private static let relativeDay = regex(#"(今日|本日|今夜|今晩|明日|あす)"#)
    /// A clock time close after a date: "19時", "19:00", "よる9時半", "25:00".
    private static let timeAfter = regex(
        #"^[^\d。!?~〜]{0,8}?(午前|午後|深夜|夜|よる|朝|am|pm)?\s*(\d{1,2})(?::([0-5]\d)|時(?!間)(?:([0-5]?\d)分|(半))?)"#,
        [.caseInsensitive]
    )
    /// Doors and start are often both listed; the start is what matters.
    private static let curtainTime = regex(#"(?:開演|スタート)\s*[:/]?\s*()(\d{1,2})(?::([0-5]\d)|時(?!間)(?:([0-5]?\d)分|(半))?)"#)
    private static let englishTimeAfter = regex(#"^[^\d.!?]{0,8}?(\d{1,2})(?::([0-5]\d))?\s*([ap])\.?m\b"#, [.caseInsensitive])
    private static let englishTimeBefore = regex(#"(\d{1,2})(?::([0-5]\d))?\s*([ap])\.?m\.?\s*(?:KST|JST)?\s*(?:on\s+)?$"#, [.caseInsensitive])
    private static let rangeConnector = regex(#"^\s*(?:から|[~〜–—\-])\s*$"#)
    private static let rangeDayOnly = regex(#"^\s*(?:から|[~〜–—\-])\s*(3[01]|[12]\d|0?[1-9])日(?!間)"#)
    /// "13日(土)、14日(日)": back-to-back dates of one run.
    private static let listedNextDay = regex(#"^\s*[、・,]\s*(3[01]|[12]\d|0?[1-9])日(?!間)"#)
    private static let rangeTimeOnly = regex(#"^\s*(?:から|[~〜–—\-])\s*()(\d{1,2})(?::([0-5]\d)|時(?!間)(?:([0-5]?\d)分|(半))?)"#)
    private static let until = regex(#"^[^\d。!?]{0,4}?(?:まで|締切|締め切り|〆切|必着)"#)
    private static let notAnEvent = regex(#"^\s*(?:現在|時点|付|生まれ|に死去|に逝去)"#)
    private static let cancelled = regex(#"中止|延期|欠席|休演|見合わせ|cancell?ed|postponed"#, [.caseInsensitive])
    private static let publisherSuffix = regex(#"(?:\s+[-|]\s+[^-|]{1,40})?(?:\s+[-|])?\s*$"#)

    private static let cueKinds: [(ScheduleEventKind, [String])] = [
        (.ticketPayment, ["入金締切", "入金期限", "入金期間", "支払期限", "支払い期限", "支払期間", "支払い期間", "payment due"]),
        (.ticketResult, ["当落発表", "当落", "抽選結果", "当選発表", "結果発表"]),
        (.ticketLottery, ["抽選先行", "先行抽選", "最速先行", "FC先行", "ファンクラブ先行", "会員先行", "オフィシャル先行", "プレイガイド先行", "先行受付", "先行予約", "先行販売", "先行発売", "チケット先行", "先行は", "先行が", "抽選受付", "抽選申込", "受付期間", "申込期間", "エントリー", "presale", "pre-sale", "lottery"]),
        (.ticketSale, ["一般発売", "一般販売", "チケット発売", "チケット販売", "general sale", "tickets go on sale"]),
        (.stream, ["公開生配信", "独占生配信", "生配信", "ライブ配信", "無料配信", "見逃し配信", "アーカイブ配信", "プレミア公開", "生放送", "配信", "livestream", "live stream", "premiere"]),
        (.radio, ["ラジオ", "オールナイトニッポン", "radiko"]),
        (.tv, ["放送", "放映", "オンエア", "地上波", "出演", "airs", "broadcast"]),
        (.live, ["ライブ", "ライヴ", "コンサート", "ツアー", "公演", "開演", "ワンマン", "フェス", "concert", "tour"]),
        (.event, ["公開収録", "イベント", "ファンミーティング", "ファンミ", "握手会", "サイン会", "お渡し会", "特典会", "トークショー", "舞台挨拶", "舞台あいさつ", "開催", "集結", "登壇", "fan meeting", "fanmeeting"]),
        (.release, ["配信開始", "配信リリース", "先行配信", "リリース", "発売", "公開", "解禁", "刊行", "release", "drops"]),
    ]
    private static let kindByCue: [String: ScheduleEventKind] = Dictionary(
        cueKinds.flatMap { kind, words in words.map { ($0.lowercased(), kind) } },
        uniquingKeysWith: { first, _ in first }
    )
    private static let cue = regex(
        kindByCue.keys.sorted { ($0.count, $0) > ($1.count, $1) }
            .map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|"),
        [.caseInsensitive]
    )

    // MARK: - Entry point

    static func events(from item: FeedItem, aliases: [String] = [], now: Date = Date()) -> [ScheduleEvent] {
        guard let title = cleanDisplayText(item.title), !item.watch_term_keyword.isEmpty else { return [] }
        let headline = replacing(publisherSuffix, in: title)
        let body = String((cleanDisplayText(item.content_text) ?? "").prefix(maximumTextLength))
        // Named in the title, not just the body: a post that only mentions the
        // oshi in passing usually has somebody else's dates in it.
        let haystack = title.lowercased()
        guard ([item.watch_term_keyword] + aliases).contains(where: {
            keywordMatches(loweredHaystack: haystack, keyword: $0)
        }) else { return [] }

        let published = parseISO8601Date(item.published_at) ?? now
        // A search index's date can be the day it was crawled, which would
        // move "tonight" to the wrong day.
        let trustsPublishedDay = item.source?.contains("google_news") != true
        var found: [ScheduleEvent] = []
        // The title first: when both give the same day, its row wins.
        for text in [headline, body] where !text.isEmpty {
            for sentence in sentences(in: normalized(text)) {
                for draft in drafts(in: sentence, published: published, allowsRelative: trustsPublishedDay) {
                    guard isWorthKeeping(draft, now: now) else { continue }
                    found = ScheduleMerger.adding(makeEvent(draft, item: item, title: headline), to: found)
                    if found.count == maximumEventsPerItem { return found }
                }
            }
        }
        return found
    }

    private struct Draft {
        var kind: ScheduleEventKind
        var date: Date
        var endDate: Date?
        var opensAt: Date?
        var isAllDay: Bool
        var isDeadline: Bool
    }

    private static func isWorthKeeping(_ draft: Draft, now: Date) -> Bool {
        let last = max(draft.date, draft.endDate ?? .distantPast)
        let today = ScheduleEvent.japanCalendar.startOfDay(for: now)
        return last >= today && draft.date <= now.addingTimeInterval(maximumLeadTime)
    }

    private static func makeEvent(_ draft: Draft, item: FeedItem, title: String) -> ScheduleEvent {
        ScheduleEvent(
            id: ScheduleMerger.automaticID(keyword: item.watch_term_keyword, kind: draft.kind, date: draft.date, isAllDay: draft.isAllDay),
            keyword: item.watch_term_keyword, title: title, kind: draft.kind,
            date: draft.date, endDate: draft.endDate, opensAt: draft.opensAt,
            isAllDay: draft.isAllDay, isDeadline: draft.isDeadline,
            url: item.url, platform: item.platform, thumbnailURL: item.thumbnail_url
        )
    }

    // MARK: - Parsing

    /// Full-width digits, brackets and punctuation to ASCII. Katakana is left
    /// alone (a blanket full-to-half transform would break the cue words).
    private static func normalized(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if (0xFF01...0xFF5E).contains(scalar.value), let ascii = UnicodeScalar(scalar.value - 0xFEE0) {
                scalars.append(ascii)
            } else {
                scalars.append(scalar.value == 0x3000 ? " " : scalar)
            }
        }
        return String(scalars)
    }

    private static func sentences(in text: String) -> [String] {
        text.split(whereSeparator: { "。!?\n".contains($0) }).map(String.init)
    }

    private struct DateHit {
        var start: Int
        var end: Int
        var day: Date
        var time: (hour: Int, minute: Int)?
    }

    private static func drafts(in sentence: String, published: Date, allowsRelative: Bool) -> [Draft] {
        guard sentence.rangeOfCharacter(from: .decimalDigits) != nil,
              matches(cancelled, sentence).isEmpty else { return [] }
        let cues = matches(cue, sentence)
        guard !cues.isEmpty else { return [] }
        let text = sentence as NSString
        let hits = dateHits(in: sentence, published: published, allowsRelative: allowsRelative)
        var drafts: [Draft] = []
        var index = 0
        while index < hits.count {
            let hit = hits[index]
            var endHit: DateHit?
            var unitEnd = hit.end
            var endTime: (hour: Int, minute: Int)?
            let tail = text.substring(from: hit.end)
            let closesWithNextHit = index + 1 < hits.count && hits[index + 1].start >= hit.end
                && !matches(rangeConnector, text.substring(with: NSRange(location: hit.end, length: hits[index + 1].start - hit.end))).isEmpty
            if closesWithNextHit {
                endHit = hits[index + 1]
                unitEnd = hits[index + 1].end
            } else if let match = matches(rangeDayOnly, tail).first ?? matches(listedNextDay, tail).first, let day = Int(group(match, 1, tail) ?? "") {
                var parts = ScheduleEvent.japanCalendar.dateComponents([.year, .month], from: hit.day)
                parts.day = day
                let isListed = matches(rangeDayOnly, tail).isEmpty
                if let date = ScheduleEvent.japanCalendar.date(from: parts), date > hit.day,
                   !isListed || date.timeIntervalSince(hit.day) <= 24 * 3600 {
                    unitEnd = hit.end + match.range.length
                    let rest = text.substring(from: unitEnd)
                    let time = matches(timeAfter, rest).first
                    endHit = DateHit(start: hit.end, end: unitEnd, day: date, time: time.flatMap { clock($0, rest) })
                    unitEnd += time?.range.length ?? 0
                }
            } else if hit.time != nil, let match = matches(rangeTimeOnly, tail).first {
                endTime = clock(match, tail)
                unitEnd = hit.end + match.range.length
            }
            let segmentStart = index > 0 ? hits[index - 1].end : 0
            index += closesWithNextHit ? 2 : 1
            let segmentEnd = index < hits.count ? max(unitEnd, hits[index].start) : text.length

            let after = text.substring(from: unitEnd)
            guard matches(notAnEvent, after).isEmpty else { continue }
            guard var kind = nearestKind(cues, in: text, unit: hit.start..<unitEnd, segment: segmentStart..<segmentEnd) else { continue }
            if kind == .release, sentence.contains("チケット") { kind = .ticketSale }
            if kind == .tv || kind == .stream, ["ラジオ", "radiko", "オールナイトニッポン"].contains(where: sentence.contains) { kind = .radio }
            if kind == .event, ["ライブ", "公演", "ツアー", "コンサート"].contains(where: sentence.contains) { kind = .live }

            let isUntil = !matches(until, after).isEmpty
            let isAllDay = hit.time == nil && endHit?.time == nil
            let start = instant(hit.day, hit.time)
            if kind.isTicket, kind != .ticketResult, let endHit {
                drafts.append(Draft(
                    kind: kind, date: closing(endHit, isAllDay: isAllDay), opensAt: start,
                    isAllDay: isAllDay, isDeadline: true
                ))
            } else {
                var end = endHit.map { isAllDay ? $0.day : closing($0, isAllDay: false) }
                if let endTime {
                    end = instant(hit.day, endTime)
                    if let value = end, value <= start { end = value.addingTimeInterval(24 * 3600) }
                }
                let isDeadline = endHit == nil && (isUntil || kind == .ticketPayment)
                if isDeadline, endTime != nil, let end {
                    drafts.append(Draft(kind: kind, date: end, opensAt: start, isAllDay: false, isDeadline: true))
                } else {
                    drafts.append(Draft(kind: kind, date: start, endDate: end, isAllDay: isAllDay, isDeadline: isDeadline))
                }
            }
        }
        return drafts
    }

    private static func instant(_ day: Date, _ time: (hour: Int, minute: Int)?) -> Date {
        // Hours past 24 are broadcast notation for the small hours of the next
        // day, which plain addition already gives (Japan has no clock changes).
        day.addingTimeInterval(TimeInterval((time?.hour ?? 0) * 3600 + (time?.minute ?? 0) * 60))
    }

    /// A window with an opening time but only a closing day runs to that
    /// day's end.
    private static func closing(_ hit: DateHit, isAllDay: Bool) -> Date {
        isAllDay ? hit.day : instant(hit.day, hit.time ?? (23, 59))
    }

    private static func nearestKind(
        _ cues: [NSTextCheckingResult], in text: NSString, unit: Range<Int>, segment: Range<Int>
    ) -> ScheduleEventKind? {
        var best: (distance: Int, length: Int, kind: ScheduleEventKind)?
        for match in cues {
            let start = match.range.location, end = NSMaxRange(match.range)
            guard start >= segment.lowerBound, end <= segment.upperBound,
                  let kind = kindByCue[text.substring(with: match.range).lowercased()] else { continue }
            let distance: Int
            if start >= unit.upperBound {
                distance = start - unit.upperBound
                guard distance <= cueDistanceAfter else { continue }
            } else if end <= unit.lowerBound {
                distance = unit.lowerBound - end
                guard distance <= cueDistanceBefore else { continue }
            } else {
                distance = 0
            }
            if best == nil || (distance, -match.range.length) < (best!.distance, -best!.length) {
                best = (distance, match.range.length, kind)
            }
        }
        return best?.kind
    }

    private static func dateHits(in sentence: String, published: Date, allowsRelative: Bool) -> [DateHit] {
        let text = sentence as NSString
        var hits: [DateHit] = []

        for match in matches(japaneseDate, sentence) {
            guard let month = Int(group(match, 3, sentence) ?? ""), let day = Int(group(match, 5, sentence) ?? "") else { continue }
            let year = group(match, 1, sentence).flatMap(Int.init)
            let weekday = group(match, 7, sentence).flatMap(weekdayNumber)
            let separator = group(match, 4, sentence)
            var end = NSMaxRange(match.range)
            let tail = text.substring(from: end)
            let time = matches(timeAfter, tail).first
            // "1/2" and "1.5" are usually not dates; ask for corroboration.
            let isExplicit: Bool
            switch separator {
            case "月": isExplicit = group(match, 6, sentence) != nil
            case "/": isExplicit = year != nil || weekday != nil || time != nil
            default: isExplicit = year != nil || (separator == "." && weekday != nil)
            }
            guard isExplicit, let date = resolve(year: year, month: month, day: day, weekday: weekday, published: published) else { continue }
            let clockTime = time.flatMap { clock($0, tail) }
            if clockTime != nil { end += time!.range.length }
            hits.append(DateHit(start: match.range.location, end: end, day: date, time: clockTime))
        }

        for match in matches(englishDate, sentence) {
            guard let month = group(match, 1, sentence).flatMap(monthNumber),
                  let day = Int(group(match, 2, sentence) ?? ""),
                  let date = resolve(year: group(match, 3, sentence).flatMap(Int.init), month: month, day: day, weekday: nil, published: published) else { continue }
            var start = match.range.location, end = NSMaxRange(match.range)
            let tail = text.substring(from: end), head = text.substring(to: start)
            var time: (hour: Int, minute: Int)?
            if let found = matches(englishTimeAfter, tail).first {
                time = englishClock(found, tail)
                end += found.range.length
            } else if let found = matches(englishTimeBefore, head).first {
                time = englishClock(found, head)
                start = found.range.location
            }
            hits.append(DateHit(start: start, end: end, day: date, time: time))
        }

        if allowsRelative {
            for match in matches(relativeDay, sentence) {
                let word = text.substring(with: match.range)
                let tail = text.substring(from: NSMaxRange(match.range))
                guard let found = matches(timeAfter, tail).first, var time = clock(found, tail) else { continue }
                if ["今夜", "今晩"].contains(word) {
                    // "今夜0時" and "今夜1時" are past midnight; "今夜8時" is 20:00.
                    if time.hour < 5 { time.hour += 24 } else if time.hour < 12 { time.hour += 12 } else if time.hour == 12 { time.hour = 24 }
                }
                let today = ScheduleEvent.japanCalendar.startOfDay(for: published)
                let day = ["明日", "あす"].contains(word) ? today.addingTimeInterval(24 * 3600) : today
                hits.append(DateHit(
                    start: match.range.location, end: NSMaxRange(match.range) + found.range.length, day: day, time: time
                ))
            }
        }

        hits.sort { $0.start < $1.start }
        // "開場17:00 開演18:00": prefer the curtain time over the first clock.
        for index in hits.indices {
            let limit = index + 1 < hits.count ? hits[index + 1].start : text.length
            guard limit > hits[index].start else { continue }
            let span = text.substring(with: NSRange(location: hits[index].start, length: limit - hits[index].start))
            if let match = matches(curtainTime, span).first, let time = clock(match, span) { hits[index].time = time }
        }
        return hits
    }

    /// Picks the year an unmarked "1月10日" means: the one its weekday fits,
    /// otherwise the nearest that isn't long gone when the post was written.
    private static func resolve(year: Int?, month: Int, day: Int, weekday: Int?, published: Date) -> Date? {
        let calendar = ScheduleEvent.japanCalendar
        func date(_ year: Int) -> Date? {
            let parts = DateComponents(year: year, month: month, day: day)
            guard let value = calendar.date(from: parts),
                  calendar.component(.day, from: value) == day else { return nil }
            return value
        }
        if let year { return date(year) }
        let publishedYear = calendar.component(.year, from: published)
        let candidates = (publishedYear - 1...publishedYear + 1).compactMap(date)
        func distance(_ value: Date) -> TimeInterval { abs(value.timeIntervalSince(published)) }
        if let weekday,
           let match = candidates.filter({ calendar.component(.weekday, from: $0) == weekday }).min(by: { distance($0) < distance($1) }) {
            return match
        }
        let grace: TimeInterval = 60 * 24 * 3600
        let horizon: TimeInterval = 300 * 24 * 3600
        return candidates.first {
            let offset = $0.timeIntervalSince(published)
            return offset >= -grace && offset <= horizon
        } ?? candidates.min { distance($0) < distance($1) }
    }

    // MARK: - Small helpers

    private static func clock(_ match: NSTextCheckingResult, _ text: String) -> (hour: Int, minute: Int)? {
        guard var hour = Int(group(match, 2, text) ?? ""), hour <= 29 else { return nil }
        let minute = group(match, 5, text) != nil ? 30 : Int(group(match, 3, text) ?? group(match, 4, text) ?? "0") ?? 0
        switch group(match, 1, text)?.lowercased() {
        case "午後", "pm", "夜", "よる":
            if hour < 12 { hour += 12 } else if hour == 12, group(match, 1, text) != "午後" { hour = 24 }
        case "深夜":
            if hour < 6 { hour += 24 }
        default: break
        }
        return (hour, minute)
    }

    private static func englishClock(_ match: NSTextCheckingResult, _ text: String) -> (hour: Int, minute: Int)? {
        guard let hour = Int(group(match, 1, text) ?? ""), (1...12).contains(hour) else { return nil }
        let isAfternoon = group(match, 3, text)?.lowercased() == "p"
        return (hour % 12 + (isAfternoon ? 12 : 0), Int(group(match, 2, text) ?? "0") ?? 0)
    }

    private static func weekdayNumber(_ value: String) -> Int? {
        ["日": 1, "月": 2, "火": 3, "水": 4, "木": 5, "金": 6, "土": 7,
         "sun": 1, "mon": 2, "tue": 3, "wed": 4, "thu": 5, "fri": 6, "sat": 7][value.lowercased()]
    }

    private static func monthNumber(_ value: String) -> Int? {
        ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            .firstIndex(of: value).map { $0 + 1 }
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> [NSTextCheckingResult] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static func group(_ match: NSTextCheckingResult, _ index: Int, _ text: String) -> String? {
        guard index < match.numberOfRanges, let range = Range(match.range(at: index), in: text), !range.isEmpty else { return nil }
        return String(text[range])
    }

    private static func replacing(_ regex: NSRegularExpression, in text: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
    }
}

/// Folds repeat reports of one announcement into a single row. Dozens of
/// outlets cover the same broadcast, so same oshi + kind + day is one entry
/// unless two reports give different times.
enum ScheduleMerger {
    static func automaticID(keyword: String, kind: ScheduleEventKind, date: Date, isAllDay: Bool) -> String {
        let parts = ScheduleEvent.japanCalendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let day = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let time = isAllDay ? "day" : String(format: "%02d%02d", parts.hour ?? 0, parts.minute ?? 0)
        return "auto:\(keyword)|\(kind.rawValue)|\(day)|\(time)"
    }

    /// Puts an all-day row's end (midnight in Japan) at a show's clock time, so
    /// the last day still counts once the row has a time.
    private static func timed(_ day: Date, like date: Date) -> Date {
        let calendar = ScheduleEvent.japanCalendar
        return calendar.startOfDay(for: day).addingTimeInterval(date.timeIntervalSince(calendar.startOfDay(for: date)))
    }

    /// Drops what matters least once there are more than `limit` rows: past
    /// rows, then the furthest found ones, then removed ones (a scan may bring
    /// those back), then past rows the user typed. Never an upcoming one of theirs.
    static func capped(_ events: [ScheduleEvent], limit: Int, now: Date) -> [ScheduleEvent] {
        guard events.count > limit else { return events }
        let droppable = events.indices.compactMap { index -> (index: Int, rank: Int, order: TimeInterval)? in
            let event = events[index]
            let time = event.date.timeIntervalSince1970
            let isPast = !event.isUpcoming(at: now)
            if event.isManual { return isPast ? (index, 3, time) : nil }
            if isPast { return (index, 0, time) }
            return (index, event.isHidden ? 2 : 1, -time)
        }.sorted { ($0.rank, $0.order, $0.index) < ($1.rank, $1.order, $1.index) }
        let dropped = Set(droppable.prefix(events.count - limit).map(\.index))
        return events.indices.filter { !dropped.contains($0) }.map { events[$0] }
    }

    static func adding(_ incoming: ScheduleEvent, to events: [ScheduleEvent]) -> [ScheduleEvent] {
        let sameDay = events.indices.filter {
            events[$0].keyword == incoming.keyword && events[$0].kind == incoming.kind
                && events[$0].day(in: ScheduleEvent.japanCalendar) == incoming.day(in: ScheduleEvent.japanCalendar)
        }
        if events.contains(where: { $0.id == incoming.id }) { return events }
        guard !sameDay.isEmpty else { return events + [incoming] }
        // An untimed report can still say the run goes on for another day.
        if incoming.isAllDay, let end = incoming.endDate {
            let automatic = sameDay.filter { !events[$0].isManual }
            if automatic.count == 1, let index = automatic.first, events[index].endDate == nil {
                var result = events
                result[index].endDate = events[index].isAllDay ? end : timed(end, like: events[index].date)
                return result
            }
        }
        if incoming.isAllDay || sameDay.contains(where: { !events[$0].isAllDay && events[$0].date == incoming.date }) {
            return events
        }
        var result = events
        // A report with a time refines the untimed row, keeping the user's
        // choices on it. A row the user typed is never rewritten.
        if let index = sameDay.first(where: { events[$0].isAllDay && !events[$0].isManual }) {
            result[index].date = incoming.date
            // It may leave out the later days the untimed report gave.
            result[index].endDate = incoming.endDate ?? events[index].endDate.map { timed($0, like: incoming.date) }
            result[index].opensAt = incoming.opensAt ?? events[index].opensAt
            result[index].isAllDay = false
            result[index].isDeadline = incoming.isDeadline
            result[index].title = incoming.title
            result[index].url = incoming.url
            result[index].platform = incoming.platform
            result[index].thumbnailURL = incoming.thumbnailURL ?? result[index].thumbnailURL
            return result
        }
        return result + [incoming]
    }
}
