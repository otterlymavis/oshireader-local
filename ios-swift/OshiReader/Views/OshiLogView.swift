import SwiftUI
import UniformTypeIdentifiers

enum OshiMode: Hashable {
    case oshi, log, events
}

enum OshiSheet: Identifiable {
    case expense(OshiExpense, isNew: Bool)
    case event(ScheduleEvent, isNew: Bool)
    case dates(String)
    case post(FeedItem)

    var id: String {
        switch self {
        case .expense(let expense, _): return "expense:\(expense.id)"
        case .event(let event, _): return "event:\(event.id)"
        case .dates(let keyword): return "dates:\(keyword)"
        case .post(let item): return "post:\(item.id)"
        }
    }
}

extension LocalDB {
    /// Upcoming plans, birthdays included, soonest first.
    func oshiPlans(keyword: String? = nil, now: Date) -> [ScheduleEvent] {
        (scheduleEvents.filter { !$0.isHidden && $0.isForOshiPlans } + birthdayEvents(now: now))
            .filter { (keyword == nil || $0.keyword == keyword) && $0.isUpcoming(at: now) }
            .sorted(by: ScheduleEvent.precedes)
    }

    func endedOshiPlans(now: Date) -> [ScheduleEvent] {
        scheduleEvents
            .filter { !$0.isHidden && $0.isForOshiPlans && !$0.kind.isTicket && !$0.isUpcoming(at: now) }
            .sorted { ScheduleEvent.precedes($1, $0) }
    }
}

private extension I18nManager {
    func oshiName(_ keyword: String) -> String { keyword.isEmpty ? t("oshiUnassigned") : keyword }

    func daysLeft(_ days: Int) -> String {
        switch days {
        case ...0: return t("oshiToday")
        case 1: return t("oshiOneDayLeft")
        default: return tFormat("oshiDaysLeftFmt", days)
        }
    }
}

// MARK: - Per-oshi summary

/// Fan-day count, next event and this month's spending under the avatar.
struct OshiPageSummary: View {
    let keyword: String
    @ObservedObject var db: LocalDB
    let theme: ThemeManager
    let i18n: I18nManager
    @Binding var mode: OshiMode
    @Binding var sheet: OshiSheet?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let today = OshiDay(context.date)
            let supportDay = db.oshiLog.dates[keyword]?.supportDay(on: today)
            let next = db.oshiPlans(keyword: keyword, now: context.date).first { $0.ticketStatus != .lost }
            let spent = OshiLog.total(db.oshiLog.expenses(year: today.year, month: today.month).filter { $0.keyword == keyword })
            VStack(spacing: 10) {
                row(icon: "heart.fill", title: supportDay.map { i18n.tFormat("oshiSupportDayFmt", $0) } ?? i18n.t("oshiSetDates"), value: nil) {
                    sheet = .dates(keyword)
                }
                .accessibilityIdentifier("oshi.datesButton.\(keyword)")
                row(
                    icon: "calendar", title: next?.title ?? i18n.t("oshiNoNextUp"),
                    value: next.map { i18n.daysLeft($0.daysLeft(now: context.date)) }
                ) { mode = .events }
                .accessibilityIdentifier("oshi.nextEvent.\(keyword)")
                row(icon: "yensign.circle", title: i18n.t("oshiSpentThisMonth"), value: OshiExpense.yen(spent)) { mode = .log }
                    .accessibilityIdentifier("oshi.monthSpending.\(keyword)")
            }
        }
    }

    private func row(icon: String, title: String, value: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundColor(theme.colors.primary).frame(width: 24)
                Text(title).font(.subheadline).foregroundColor(theme.colors.text).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if let value {
                    Text(value).font(.subheadline.weight(.bold)).monospacedDigit().foregroundColor(theme.colors.text).fixedSize()
                }
                Image(systemName: "chevron.right").font(.caption2).foregroundColor(theme.colors.textMuted)
            }
            .padding(14)
            .background(theme.colors.card)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Spending log

struct OshiLogView: View {
    @ObservedObject var db: LocalDB
    let theme: ThemeManager
    let i18n: I18nManager
    @Binding var sheet: OshiSheet?

    /// Months away from the current one, so an open screen follows midnight.
    @State private var monthOffset = 0

    var body: some View {
        TimelineView(.everyMinute) { context in
            let today = OshiDay(context.date)
            let month = Self.month(offset: monthOffset, from: today)
            let expenses = db.oshiLog.expenses(year: month.year, month: month.month)
            List {
                if monthOffset == 0, let next = db.oshiPlans(now: context.date).first(where: { $0.ticketStatus != .lost }) {
                    Section(i18n.t("oshiNextUp")) {
                        OshiEventCard(event: next, now: context.date, db: db, theme: theme, i18n: i18n, sheet: $sheet)
                            .listRowBackground(theme.colors.card)
                    }
                }
                Section {
                    monthSwitcher(month, today: today)
                    totals(expenses, month: month)
                }
                .listRowBackground(theme.colors.card)
                .listRowSeparator(.hidden)

                Section(i18n.t("oshiEntries")) {
                    if expenses.isEmpty {
                        Text(i18n.t("oshiNoExpenses"))
                            .font(.subheadline)
                            .foregroundColor(theme.colors.textMuted)
                            .accessibilityIdentifier("oshiLog.empty")
                    }
                    ForEach(expenses) { expenseRow($0) }
                }
                .listRowBackground(theme.colors.card)

                record(now: context.date)
                    .listRowBackground(theme.colors.card)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
        .accessibilityIdentifier("oshiLog.list")
    }

    static func month(offset: Int, from today: OshiDay) -> OshiDay {
        let index = today.year * 12 + today.month - 1 + offset
        return OshiDay(year: index / 12, month: index % 12 + 1, day: 1)
    }

    private func monthSwitcher(_ month: OshiDay, today: OshiDay) -> some View {
        // Something prepaid can be dated ahead; otherwise stop at this month.
        let last = max(today, db.oshiLog.expenses.map(\.day).max() ?? today)
        let canGoForward = (month.year, month.month) < (last.year, last.month)
        return HStack {
            Button { monthOffset -= 1 } label: { Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 32) }
                .accessibilityLabel(i18n.t("oshiPreviousMonth"))
                .accessibilityIdentifier("oshiLog.previousMonth")
            Spacer()
            Text(ScheduleFormat.month(month.date(), language: i18n.lang))
                .font(.headline)
                .foregroundColor(theme.colors.text)
                .accessibilityIdentifier("oshiLog.month")
            Spacer()
            Button { monthOffset += 1 } label: { Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 32) }
                .disabled(!canGoForward)
                .accessibilityLabel(i18n.t("oshiNextMonth"))
                .accessibilityIdentifier("oshiLog.nextMonth")
        }
        // Separate taps for the two buttons inside one list row.
        .buttonStyle(.borderless)
    }

    private func totals(_ expenses: [OshiExpense], month: OshiDay) -> some View {
        let title = i18n.t(monthOffset == 0 ? "oshiSpentThisMonth" : "oshiSpentInMonth")
        let summary = OshiMonthSummary(
            title: title, total: OshiLog.total(expenses),
            shares: OshiLog.shares(expenses).map { .init(name: i18n.oshiName($0.keyword), keyword: $0.keyword, amount: $0.amount) },
            colors: theme.colors
        )
        return VStack(alignment: .leading, spacing: 0) {
            summary
            if !expenses.isEmpty {
                let picture = OshiMonthPicture(heading: ScheduleFormat.month(month.date(), language: i18n.lang), summary: summary)
                ShareLink(item: picture, preview: SharePreview(picture.heading)) {
                    Label(i18n.t("share"), systemImage: "square.and.arrow.up").font(.subheadline)
                }
                .buttonStyle(.borderless)
                .padding(.top, 14)
                .accessibilityIdentifier("oshiLog.share")
            }
        }
        .padding(.vertical, 6)
    }

    private func expenseRow(_ expense: OshiExpense) -> some View {
        let category = i18n.t(expense.category.titleKey)
        let detail = [i18n.oshiName(expense.keyword), ScheduleFormat.day(expense.day.date(), language: i18n.lang, short: true), expense.place]
            .compactMap { $0 }.joined(separator: " · ")
        return Button { sheet = .expense(expense, isNew: false) } label: {
            HStack(spacing: 12) {
                Image(systemName: expense.category.systemImage)
                    .foregroundColor(OshiAccent.color(for: expense.keyword))
                    .frame(width: 26)
                    .accessibilityLabel(category)
                VStack(alignment: .leading, spacing: 3) {
                    Text(expense.title.isEmpty ? category : expense.title)
                        .font(.subheadline.weight(.semibold)).foregroundColor(theme.colors.text).lineLimit(2)
                    Text(detail).font(.caption).foregroundColor(theme.colors.textMuted).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(OshiExpense.yen(expense.amount))
                    .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundColor(theme.colors.text).fixedSize()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("oshiLog.expense.\(expense.id)")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { db.removeExpense(id: expense.id) } label: { Label(i18n.t("delete"), systemImage: "trash") }
        }
    }

    private func record(now: Date) -> some View {
        let today = OshiDay(now)
        let attended = db.scheduleEvents.filter { !$0.isHidden && $0.isAttendable && !$0.isUpcoming(at: now) }.count
        let days = db.terms.compactMap { term in db.oshiLog.dates[term.keyword]?.supportDay(on: today).map { (term.keyword, $0) } }
        return Section(i18n.t("oshiSoFar")) {
            LabeledContent(i18n.t("oshiTotalSpent"), value: OshiExpense.yen(OshiLog.total(db.oshiLog.expenses)))
            LabeledContent(i18n.t("oshiEventsAttended"), value: "\(attended)")
            ForEach(days, id: \.0) { keyword, day in
                LabeledContent(keyword, value: i18n.tFormat("oshiSupportDayFmt", day))
            }
        }
        .font(.subheadline)
        .foregroundColor(theme.colors.text)
    }
}

/// The month's total with a bar split by oshi. Also drawn into the shared picture.
struct OshiMonthSummary: View {
    struct Share: Identifiable {
        let name: String
        let keyword: String
        let amount: Int
        var id: String { keyword }
    }

    let title: String
    let total: Int
    let shares: [Share]
    let colors: AppColors

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.caption).foregroundColor(colors.textMuted)
            Text(OshiExpense.yen(total))
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundColor(colors.text)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityIdentifier("oshiLog.total")
            if total > 0 {
                GeometryReader { geometry in
                    let gaps = CGFloat(shares.count - 1) * 2
                    HStack(spacing: 2) {
                        ForEach(shares) { share in
                            Rectangle()
                                .fill(OshiAccent.color(for: share.keyword))
                                .frame(width: max(0, geometry.size.width - gaps) * CGFloat(share.amount) / CGFloat(total))
                        }
                    }
                }
                .frame(height: 12)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .accessibilityHidden(true)
                ForEach(shares) { share in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2).fill(OshiAccent.color(for: share.keyword)).frame(width: 14, height: 8)
                        Text(share.name).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(OshiExpense.yen(share.amount)).monospacedDigit()
                    }
                    .font(.subheadline)
                    .foregroundColor(colors.text)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Drawn only when the user actually shares it.
struct OshiMonthPicture: Transferable {
    let heading: String
    let summary: OshiMonthSummary

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { picture in
            guard let data = await picture.png() else { throw CocoaError(.fileWriteUnknown) }
            return data
        }
    }

    @MainActor
    func png() -> Data? {
        let renderer = ImageRenderer(content:
            VStack(alignment: .leading, spacing: 16) {
                Text(heading).font(.title2.bold()).foregroundColor(summary.colors.text)
                summary
            }
            .padding(24)
            .frame(width: 360)
            .background(summary.colors.card)
        )
        renderer.scale = 3
        return renderer.uiImage?.pngData()
    }
}

// MARK: - Events and tickets

struct OshiEventsView: View {
    @ObservedObject var db: LocalDB
    let theme: ThemeManager
    let i18n: I18nManager
    @Binding var sheet: OshiSheet?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let upcoming = db.oshiPlans(now: context.date)
            let ended = db.endedOshiPlans(now: context.date)
            List {
                Section {
                    if upcoming.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "calendar").font(.largeTitle).foregroundColor(theme.colors.primary)
                            Text(i18n.t("oshiNoNextUp")).font(.headline).foregroundColor(theme.colors.primary)
                            Text(i18n.t("oshiEventsEmptyBody"))
                                .font(.subheadline).foregroundColor(theme.colors.textMuted).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    }
                    ForEach(upcoming) {
                        OshiEventCard(event: $0, now: context.date, db: db, theme: theme, i18n: i18n, sheet: $sheet)
                    }
                } header: {
                    Text(i18n.t("oshiUpcoming"))
                } footer: {
                    Text(i18n.t("oshiEventsFooter"))
                }
                .listRowBackground(theme.colors.card)

                if !ended.isEmpty {
                    Section(i18n.t("oshiEnded")) {
                        ForEach(ended) {
                            OshiEventCard(event: $0, now: context.date, db: db, theme: theme, i18n: i18n, sheet: $sheet)
                        }
                    }
                    .listRowBackground(theme.colors.card)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
        .accessibilityIdentifier("oshiEvents.list")
    }
}

struct OshiEventCard: View {
    let event: ScheduleEvent
    let now: Date
    let db: LocalDB
    let theme: ThemeManager
    let i18n: I18nManager
    @Binding var sheet: OshiSheet?

    private var isPast: Bool { !event.isUpcoming(at: now) }

    private var detail: String {
        [
            i18n.oshiName(event.keyword),
            ScheduleFormat.span(event, language: i18n.lang) ?? ScheduleFormat.day(event.day(), language: i18n.lang, now: now),
            event.isAllDay ? nil : ScheduleFormat.time(event, language: i18n.lang),
            event.venue
        ].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { edit() } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: event.isBirthday ? "birthday.cake" : event.kind.systemImage)
                        .foregroundColor(OshiAccent.color(for: event.keyword))
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(event.title).font(.subheadline.weight(.semibold)).foregroundColor(theme.colors.text).lineLimit(2)
                            Spacer(minLength: 0)
                            if !isPast {
                                Text(i18n.daysLeft(event.daysLeft(now: now)))
                                    .font(.subheadline.weight(.bold)).monospacedDigit().foregroundColor(theme.colors.text).fixedSize()
                            }
                        }
                        Text(detail).font(.caption).foregroundColor(theme.colors.textMuted).lineLimit(2)
                        if let status = event.ticketStatus { ticketLine(status) }
                    }
                    .multilineTextAlignment(.leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("oshiEvent.\(event.id)")

            if !event.isBirthday {
                Menu { actions } label: {
                    Image(systemName: "ellipsis").foregroundColor(theme.colors.textMuted).frame(minWidth: 32, minHeight: 32)
                }
                .accessibilityLabel(i18n.t("oshiMoreActions"))
                .accessibilityIdentifier("oshiEvent.menu.\(event.id)")
            }
        }
        .padding(.vertical, 4)
        .opacity(isPast ? 0.6 : 1)
    }

    private func ticketLine(_ status: OshiTicketStatus) -> some View {
        let tint: Color = status == .won ? .red : (status == .lost ? theme.colors.textMuted : theme.colors.primary)
        return VStack(alignment: .leading, spacing: 4) {
            Text(status.title(language: i18n.lang))
                .font(.caption2.weight(.bold))
                .foregroundColor(tint)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(tint.opacity(0.7)))
            if let step = event.ticketStep, !isPast {
                // Not a `Label`: a list indents its text by the row icon's width.
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: step.kind == .ticketPayment ? "exclamationmark.circle" : "envelope")
                    Text("\(i18n.t(step.kind == .ticketPayment ? "oshiPaymentDay" : "oshiResultDay")) \(ScheduleFormat.day(step.day.date(), language: i18n.lang, now: now))")
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(step.kind == .ticketPayment ? .red : theme.colors.textSub)
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        Picker(i18n.t("oshiTicketStatus"), selection: Binding(
            get: { event.ticketStatus },
            set: { status in
                guard status != event.ticketStatus else { return }
                var copy = event
                copy.ticketStatus = status
                db.saveScheduleEvent(copy)
            }
        )) {
            Text(i18n.t("oshiTicketNone")).tag(OshiTicketStatus?.none)
            ForEach(OshiTicketStatus.allCases) { Text($0.title(language: i18n.lang)).tag(OshiTicketStatus?.some($0)) }
        }
        .pickerStyle(.menu)
        Button {
            sheet = .expense(OshiExpense(
                keyword: event.keyword, amount: 0, title: event.title, category: .ticket, place: event.venue, day: OshiDay(Date())
            ), isNew: true)
        } label: { Label(i18n.t("oshiAddExpense"), systemImage: "yensign.circle") }
        if let item = event.feedItem {
            Button {
                sheet = .post(db.feedItems.first { $0.url == item.url && $0.watch_term_keyword == item.watch_term_keyword } ?? item)
            } label: { Label(i18n.t("oshiOpenPost"), systemImage: "doc.text") }
        }
        Button { edit() } label: { Label(i18n.t("edit"), systemImage: "pencil") }
        Button(role: .destructive) { db.removeScheduleEvent(id: event.id) } label: { Label(i18n.t("delete"), systemImage: "trash") }
    }

    private func edit() {
        sheet = event.isBirthday ? .dates(event.keyword) : .event(event, isNew: false)
    }
}

// MARK: - Editors

struct OshiExpenseEditor: View {
    let isNew: Bool
    let terms: [WatchTerm]
    let i18n: I18nManager
    let onSave: (OshiExpense) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var expense: OshiExpense
    @State private var amountText: String
    @FocusState private var isAmountFocused: Bool

    init(expense: OshiExpense, isNew: Bool, terms: [WatchTerm], i18n: I18nManager, onSave: @escaping (OshiExpense) -> Void) {
        self.isNew = isNew
        self.terms = terms
        self.i18n = i18n
        self.onSave = onSave
        _expense = State(initialValue: expense)
        _amountText = State(initialValue: expense.amount > 0 ? String(expense.amount) : "")
    }

    private var amount: Int { OshiExpense.amount(from: amountText) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("¥").font(.title.bold())
                        TextField(i18n.t("oshiAmount"), text: $amountText)
                            .font(.title.bold())
                            .keyboardType(.numberPad)
                            .focused($isAmountFocused)
                            .onChange(of: amountText) { _, text in
                                let digits = OshiExpense.amount(from: text)
                                let clean = digits > 0 ? String(digits) : ""
                                if clean != text { amountText = clean }
                            }
                            .accessibilityIdentifier("expenseEditor.amount")
                    }
                    TextField(i18n.t("oshiExpenseNote"), text: $expense.title)
                        .accessibilityIdentifier("expenseEditor.title")
                }
                Section {
                    Picker(i18n.t("oshiCategory"), selection: $expense.category) {
                        ForEach(OshiExpenseCategory.allCases) { Label(i18n.t($0.titleKey), systemImage: $0.systemImage).tag($0) }
                    }
                    Picker(i18n.t("oshiModeOshi"), selection: $expense.keyword) {
                        // An entry can outlive the keyword it was filed under.
                        if !expense.keyword.isEmpty, !terms.contains(where: { $0.keyword == expense.keyword }) {
                            Text(expense.keyword).tag(expense.keyword)
                        }
                        ForEach(terms) { Text($0.keyword).tag($0.keyword) }
                        Text(i18n.oshiName("")).tag("")
                    }
                    DatePicker(i18n.t("scheduleDate"), selection: Binding(
                        get: { expense.day.date() },
                        set: { expense.day = OshiDay($0) }
                    ), displayedComponents: .date)
                    TextField(i18n.t("oshiPlace"), text: Binding(
                        get: { expense.place ?? "" },
                        set: { expense.place = $0.isEmpty ? nil : $0 }
                    ))
                }
            }
            .navigationTitle(i18n.t(isNew ? "oshiAddExpense" : "oshiEditExpense"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(i18n.t("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(i18n.t("save")) {
                        var result = expense
                        result.amount = amount
                        result.title = expense.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(result)
                        dismiss()
                    }
                    .disabled(amount == 0)
                    .accessibilityIdentifier("expenseEditor.save")
                }
            }
            .onAppear { if isNew { isAmountFocused = true } }
        }
    }
}

struct OshiDatesEditor: View {
    let keyword: String
    /// Whether a birthday reminder would actually be scheduled.
    let remindsBirthday: Bool
    let i18n: I18nManager
    let onSave: (OshiDates) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var dates: OshiDates

    init(keyword: String, dates: OshiDates, remindsBirthday: Bool, i18n: I18nManager, onSave: @escaping (OshiDates) -> Void) {
        self.keyword = keyword
        self.remindsBirthday = remindsBirthday
        self.i18n = i18n
        self.onSave = onSave
        _dates = State(initialValue: dates)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(keyword) {
                    OptionalDayRow(title: i18n.t("oshiSince"), day: $dates.since, latest: Date())
                }
                Section {
                    OptionalDayRow(title: i18n.t("oshiBirthday"), day: $dates.birthday)
                } footer: {
                    if dates.birthday != nil { Text(i18n.t(remindsBirthday ? "oshiBirthdayFooter" : "oshiBirthdayFooterOff")) }
                }
            }
            .navigationTitle(i18n.t("oshiDatesTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(i18n.t("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(i18n.t("save")) {
                        onSave(dates)
                        if dates.birthday != nil, remindsBirthday { EventReminderScheduler.requestPermissionAndReschedule() }
                        dismiss()
                    }
                    .accessibilityIdentifier("datesEditor.save")
                }
            }
        }
    }
}
