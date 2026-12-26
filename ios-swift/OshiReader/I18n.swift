import Foundation

class I18nManager: ObservableObject {
    static let shared = I18nManager()
    private var profileID: UUID?
    
    @Published var lang: String = "ja"
    
    private init() {
        let activeProfileID = LocalProfileStore.shared.activeProfileID
        self.profileID = activeProfileID
        self.lang = UserDefaults.standard.string(
            forKey: LocalProfileStore.defaultsKey("selected_lang", profileID: activeProfileID)
        ) ?? SharedAppLanguage.deviceDefault()
        SharedAppLanguage.write(lang)
    }

    func setLanguage(_ language: String) {
        self.lang = language
        UserDefaults.standard.set(language, forKey: storageKey("selected_lang"))
        SharedAppLanguage.write(language)
    }

    @MainActor
    func configure(profileID: UUID) {
        self.profileID = profileID
        self.lang = UserDefaults.standard.string(forKey: storageKey("selected_lang")) ?? SharedAppLanguage.deviceDefault()
        SharedAppLanguage.write(lang)
    }

    private func storageKey(_ key: String) -> String {
        LocalProfileStore.scopedDefaultsKey(key, profileID: profileID)
    }
    
    private let translations: [String: [String: String]] = [
        "oshiModeOshi": [
            "en": "Oshi",
            "ja": "推し",
            "zh-TW": "推",
            "zh-CN": "推"
        ],
        "oshiModeLog": [
            "en": "Log",
            "ja": "記録",
            "zh-TW": "記錄",
            "zh-CN": "记录"
        ],
        "oshiModeEvents": [
            "en": "Events",
            "ja": "予定",
            "zh-TW": "行程",
            "zh-CN": "日程"
        ],
        "oshiAddExpense": [
            "en": "Log spending",
            "ja": "支出を記録",
            "zh-TW": "記錄支出",
            "zh-CN": "记录支出"
        ],
        "oshiEditExpense": [
            "en": "Edit spending",
            "ja": "支出を編集",
            "zh-TW": "編輯支出",
            "zh-CN": "编辑支出"
        ],
        "oshiSupportDayFmt": [
            "en": "Day %d as a fan",
            "ja": "推して%d日目",
            "zh-TW": "推的第 %d 天",
            "zh-CN": "推的第 %d 天"
        ],
        "oshiSetDates": [
            "en": "Set fan day and birthday",
            "ja": "推し始めた日・誕生日を設定",
            "zh-TW": "設定入坑日與生日",
            "zh-CN": "设置入坑日和生日"
        ],
        "oshiDatesTitle": [
            "en": "Dates",
            "ja": "記念日",
            "zh-TW": "紀念日",
            "zh-CN": "纪念日"
        ],
        "oshiSince": [
            "en": "Fan since",
            "ja": "推し始めた日",
            "zh-TW": "入坑日",
            "zh-CN": "入坑日"
        ],
        "oshiBirthday": [
            "en": "Birthday",
            "ja": "誕生日",
            "zh-TW": "生日",
            "zh-CN": "生日"
        ],
        "oshiNextUp": [
            "en": "Next up",
            "ja": "つぎの楽しみ",
            "zh-TW": "接下來的期待",
            "zh-CN": "接下来的期待"
        ],
        "oshiNoNextUp": [
            "en": "No events planned",
            "ja": "予定はまだありません",
            "zh-TW": "目前沒有行程",
            "zh-CN": "目前没有日程"
        ],
        "oshiSpentThisMonth": [
            "en": "Spent this month",
            "ja": "今月つかった額",
            "zh-TW": "本月支出",
            "zh-CN": "本月支出"
        ],
        "oshiSpentInMonth": [
            "en": "Spent",
            "ja": "つかった額",
            "zh-TW": "支出",
            "zh-CN": "支出"
        ],
        "oshiEntries": [
            "en": "Entries",
            "ja": "書きこみ",
            "zh-TW": "紀錄明細",
            "zh-CN": "记录明细"
        ],
        "oshiNoExpenses": [
            "en": "Nothing logged this month. Tap + to add a ticket, goods or anything else.",
            "ja": "この月の記録はまだありません。＋からチケットやグッズの支出を追加できます。",
            "zh-TW": "這個月還沒有紀錄。點一下 + 新增門票、周邊等支出。",
            "zh-CN": "这个月还没有记录。点按 + 添加门票、周边等支出。"
        ],
        "oshiSoFar": [
            "en": "So far",
            "ja": "これまでの推し活",
            "zh-TW": "至今的推活",
            "zh-CN": "至今的推活"
        ],
        "oshiTotalSpent": [
            "en": "Total spent",
            "ja": "合計金額",
            "zh-TW": "總支出",
            "zh-CN": "总支出"
        ],
        "oshiEventsAttended": [
            "en": "Events attended",
            "ja": "参加したイベント",
            "zh-TW": "參加過的活動",
            "zh-CN": "参加过的活动"
        ],
        "oshiUnassigned": [
            "en": "No oshi",
            "ja": "推し指定なし",
            "zh-TW": "未指定",
            "zh-CN": "未指定"
        ],
        "oshiPreviousMonth": [
            "en": "Previous month",
            "ja": "前の月",
            "zh-TW": "上個月",
            "zh-CN": "上个月"
        ],
        "oshiNextMonth": [
            "en": "Next month",
            "ja": "次の月",
            "zh-TW": "下個月",
            "zh-CN": "下个月"
        ],
        "oshiAmount": [
            "en": "Amount (yen)",
            "ja": "金額（円）",
            "zh-TW": "金額（日圓）",
            "zh-CN": "金额（日元）"
        ],
        "oshiExpenseNote": [
            "en": "What was it for?",
            "ja": "ひとこと",
            "zh-TW": "用途",
            "zh-CN": "用途"
        ],
        "oshiPlace": [
            "en": "Place",
            "ja": "場所",
            "zh-TW": "地點",
            "zh-CN": "地点"
        ],
        "oshiCategory": [
            "en": "Category",
            "ja": "カテゴリ",
            "zh-TW": "類別",
            "zh-CN": "类别"
        ],
        "oshiDaysLeftFmt": [
            "en": "%d days left",
            "ja": "あと%d日",
            "zh-TW": "還有 %d 天",
            "zh-CN": "还有 %d 天"
        ],
        "oshiOneDayLeft": [
            "en": "1 day left",
            "ja": "あと1日",
            "zh-TW": "還有 1 天",
            "zh-CN": "还有 1 天"
        ],
        "oshiToday": [
            "en": "Today",
            "ja": "今日",
            "zh-TW": "今天",
            "zh-CN": "今天"
        ],
        "oshiUpcoming": [
            "en": "Coming up",
            "ja": "これからの予定",
            "zh-TW": "即將到來",
            "zh-CN": "即将到来"
        ],
        "oshiEnded": [
            "en": "Past events",
            "ja": "おわった予定",
            "zh-TW": "已結束",
            "zh-CN": "已结束"
        ],
        "oshiEventsEmptyBody": [
            "en": "Add a concert or fan meeting to count down to it and track its ticket. Concerts found in your news also appear here.",
            "ja": "ライブやイベントを追加すると、カウントダウンや当落・入金の管理ができます。ニュースで見つかったライブもここに表示されます。",
            "zh-TW": "新增演唱會或見面會，即可倒數並追蹤抽選與付款。新聞中找到的演唱會也會顯示在這裡。",
            "zh-CN": "添加演唱会或见面会，即可倒数并跟踪抽选和付款。新闻中找到的演唱会也会显示在这里。"
        ],
        "oshiEventsFooter": [
            "en": "TV, streams and releases are in Feed → Schedule.",
            "ja": "テレビ・配信・リリースは「フィード」→「スケジュール」にあります。",
            "zh-TW": "電視、直播與發行請見「動態」→「行程」。",
            "zh-CN": "电视、直播和发行请见“动态”→“日程”。"
        ],
        "oshiVenue": [
            "en": "Venue",
            "ja": "会場",
            "zh-TW": "場地",
            "zh-CN": "场地"
        ],
        "oshiTicket": [
            "en": "Ticket",
            "ja": "チケット",
            "zh-TW": "門票",
            "zh-CN": "门票"
        ],
        "oshiTicketStatus": [
            "en": "Ticket status",
            "ja": "当落・入金状況",
            "zh-TW": "票務狀態",
            "zh-CN": "票务状态"
        ],
        "oshiTicketNone": [
            "en": "Not set",
            "ja": "未設定",
            "zh-TW": "未設定",
            "zh-CN": "未设置"
        ],
        "oshiResultDay": [
            "en": "Results on",
            "ja": "当落発表日",
            "zh-TW": "抽選結果公布日",
            "zh-CN": "抽选结果公布日"
        ],
        "oshiPaymentDay": [
            "en": "Pay by",
            "ja": "入金期限",
            "zh-TW": "付款期限",
            "zh-CN": "付款期限"
        ],
        "oshiTicketFooter": [
            "en": "You'll be reminded the evening before and that morning.",
            "ja": "前日の夜と当日の朝にお知らせします。",
            "zh-TW": "會在前一天晚上與當天早上提醒你。",
            "zh-CN": "会在前一天晚上和当天早上提醒你。"
        ],
        "oshiTicketFooterBellOff": [
            "en": "This event's bell is off, so you won't be reminded. Turn it on in Feed → Schedule.",
            "ja": "この予定のベルがオフのため、お知らせしません。「フィード」→「スケジュール」でオンにできます。",
            "zh-TW": "此行程的鈴鐺已關閉，不會提醒你。可在「動態」→「行程」中開啟。",
            "zh-CN": "此日程的铃铛已关闭，不会提醒你。可在“动态”→“日程”中打开。"
        ],
        "oshiBirthdayFooter": [
            "en": "You'll be reminded at 9:00 on the day.",
            "ja": "当日の朝9時にお知らせします。",
            "zh-TW": "會在當天早上 9 點提醒你。",
            "zh-CN": "会在当天早上 9 点提醒你。"
        ],
        "oshiBirthdayFooterOff": [
            "en": "To be reminded, turn on this keyword's notifications and event reminders in Settings.",
            "ja": "お知らせを受け取るには、「設定」でこのキーワードの通知と予定のリマインダーをオンにしてください。",
            "zh-TW": "若要收到提醒，請在「設定」中開啟此關鍵字的通知與行程提醒。",
            "zh-CN": "若要收到提醒，请在“设置”中打开此关键词的通知和日程提醒。"
        ],
        "oshiTicketFooterOff": [
            "en": "Event reminders are off in Settings → Notifications, so only events with their bell on will remind you.",
            "ja": "「設定」→「通知」で予定のリマインダーがオフのため、ベルをオンにした予定だけお知らせします。",
            "zh-TW": "「設定」→「通知」中的行程提醒已關閉，只有開啟鈴鐺的行程會提醒你。",
            "zh-CN": "“设置”→“通知”中的日程提醒已关闭，只有打开铃铛的日程会提醒你。"
        ],
        "oshiMoreActions": [
            "en": "More",
            "ja": "その他の操作",
            "zh-TW": "更多",
            "zh-CN": "更多"
        ],
        "oshiOpenPost": [
            "en": "Open post",
            "ja": "記事を開く",
            "zh-TW": "開啟貼文",
            "zh-CN": "打开帖子"
        ],
        "expenseCategory_ticket": [
            "en": "Tickets",
            "ja": "チケット",
            "zh-TW": "門票",
            "zh-CN": "门票"
        ],
        "expenseCategory_goods": [
            "en": "Goods",
            "ja": "グッズ",
            "zh-TW": "周邊",
            "zh-CN": "周边"
        ],
        "expenseCategory_media": [
            "en": "CD / DVD",
            "ja": "CD・DVD",
            "zh-TW": "CD / DVD",
            "zh-CN": "CD / DVD"
        ],
        "expenseCategory_streaming": [
            "en": "Streaming",
            "ja": "配信",
            "zh-TW": "線上直播",
            "zh-CN": "线上直播"
        ],
        "expenseCategory_travel": [
            "en": "Travel",
            "ja": "遠征・交通",
            "zh-TW": "交通住宿",
            "zh-CN": "交通住宿"
        ],
        "expenseCategory_food": [
            "en": "Café & food",
            "ja": "カフェ・飲食",
            "zh-TW": "咖啡廳與餐飲",
            "zh-CN": "咖啡厅和餐饮"
        ],
        "expenseCategory_gift": [
            "en": "Gifts",
            "ja": "プレゼント",
            "zh-TW": "禮物",
            "zh-CN": "礼物"
        ],
        "expenseCategory_other": [
            "en": "Other",
            "ja": "その他",
            "zh-TW": "其他",
            "zh-CN": "其他"
        ],
        "feedMode": [
            "en": "View",
            "ja": "表示",
            "zh-TW": "檢視",
            "zh-CN": "视图"
        ],
        "feedModeNews": [
            "en": "News",
            "ja": "ニュース",
            "zh-TW": "新聞",
            "zh-CN": "新闻"
        ],
        "feedModeSchedule": [
            "en": "Schedule",
            "ja": "スケジュール",
            "zh-TW": "行程",
            "zh-CN": "日程"
        ],
        "scheduleScope": [
            "en": "Show",
            "ja": "表示内容",
            "zh-TW": "顯示",
            "zh-CN": "显示"
        ],
        "scheduleTickets": [
            "en": "Tickets",
            "ja": "チケット",
            "zh-TW": "票務",
            "zh-CN": "票务"
        ],
        "scheduleEmpty": [
            "en": "Nothing coming up yet",
            "ja": "予定はまだありません",
            "zh-TW": "目前沒有行程",
            "zh-CN": "目前没有日程"
        ],
        "scheduleEmptyBody": [
            "en": "Shows, streams, releases and ticket dates found in your news appear here. Tap + to add your own.",
            "ja": "ニュースから見つかった出演・配信・発売・チケットの日程がここに表示されます。＋で自分の予定も追加できます。",
            "zh-TW": "從新聞中找到的演出、直播、發行與售票日期會顯示在這裡。點一下 + 可自行新增。",
            "zh-CN": "从新闻中找到的演出、直播、发行和售票日期会显示在这里。点按 + 可自行添加。"
        ],
        "scheduleFooter": [
            "en": "Dates are read automatically from posts and can be wrong. Check the original before you go or buy.",
            "ja": "日程は投稿から自動で読み取っているため、誤りがある場合があります。お出かけや購入の前に元の記事をご確認ください。",
            "zh-TW": "日期由系統自動從貼文讀取，可能有誤。出發或購票前請先確認原文。",
            "zh-CN": "日期由系统自动从帖子中读取，可能有误。出发或购票前请先确认原文。"
        ],
        "scheduleAdd": [
            "en": "Add event",
            "ja": "予定を追加",
            "zh-TW": "新增行程",
            "zh-CN": "添加日程"
        ],
        "scheduleTitleField": [
            "en": "Title",
            "ja": "タイトル",
            "zh-TW": "標題",
            "zh-CN": "标题"
        ],
        "scheduleKind": [
            "en": "Type",
            "ja": "種類",
            "zh-TW": "類型",
            "zh-CN": "类型"
        ],
        "scheduleAllDay": [
            "en": "All day",
            "ja": "終日",
            "zh-TW": "整天",
            "zh-CN": "全天"
        ],
        "scheduleDate": [
            "en": "Date",
            "ja": "日時",
            "zh-TW": "日期",
            "zh-CN": "日期"
        ],
        "scheduleIsDeadline": [
            "en": "This is a deadline",
            "ja": "締切として扱う",
            "zh-TW": "這是截止時間",
            "zh-CN": "这是截止时间"
        ],
        "scheduleLink": [
            "en": "Link (optional)",
            "ja": "リンク（任意）",
            "zh-TW": "連結（選填）",
            "zh-CN": "链接（选填）"
        ],
        "scheduleReminderOn": [
            "en": "Remind me",
            "ja": "リマインドする",
            "zh-TW": "提醒我",
            "zh-CN": "提醒我"
        ],
        "scheduleReminderOff": [
            "en": "Turn off reminder",
            "ja": "リマインドをオフ",
            "zh-TW": "關閉提醒",
            "zh-CN": "关闭提醒"
        ],
        "eventReminders": [
            "en": "Event reminders",
            "ja": "予定のリマインド",
            "zh-TW": "行程提醒",
            "zh-CN": "日程提醒"
        ],
        "eventReminderMinutesFmt": [
            "en": "%d min before",
            "ja": "%d分前",
            "zh-TW": "%d 分鐘前",
            "zh-CN": "%d 分钟前"
        ],
        "eventReminderHoursFmt": [
            "en": "%d hr before",
            "ja": "%d時間前",
            "zh-TW": "%d 小時前",
            "zh-CN": "%d 小时前"
        ],
        "eventRemindersFooter": [
            "en": "Applies to events you add and to keywords with alerts on; use the bell on an event to change just that one. Deadlines also remind you a day ahead. During quiet hours, reminders arrive without sound.",
            "ja": "自分で追加した予定と、通知をオンにしたキーワードの予定が対象です。予定ごとの変更はベルから行えます。締切は前日にもお知らせします。サイレント時間中は音を鳴らさずに届きます。",
            "zh-TW": "適用於您新增的行程，以及已開啟通知的關鍵字；可用行程上的鈴鐺個別調整。截止時間會在前一天另外提醒。勿擾時段內的提醒不會發出聲音。",
            "zh-CN": "适用于您添加的日程，以及已开启通知的关键词；可用日程上的铃铛单独调整。截止时间会在前一天另外提醒。免打扰时段内的提醒不会发出声音。"
        ],
        "dateAdded": [
            "en": "Added",
            "ja": "追加日",
            "zh-TW": "加入日期",
            "zh-CN": "添加日期"
        ],
        "appTitle": [
            "en": "oshireader",
            "ja": "推しリーダー",
            "zh-TW": "oshireader",
            "zh-CN": "oshireader"
        ],
        "tabFeed": [
            "en": "Feed",
            "ja": "フィード",
            "zh-TW": "動態",
            "zh-CN": "动态"
        ],
        "catchUpSummaryFmt": [
            "en": "%d new matches in your feed",
            "ja": "フィードに新着%d件",
            "zh-TW": "動態中有 %d 則新內容",
            "zh-CN": "动态中有 %d 条新内容"
        ],
        "viewFeed": [
            "en": "View feed",
            "ja": "フィードを見る",
            "zh-TW": "查看動態",
            "zh-CN": "查看动态"
        ],
        "notificationTranslationHeader": [
            "en": "Notification translation",
            "ja": "通知の翻訳",
            "zh-TW": "通知翻譯",
            "zh-CN": "通知翻译"
        ],
        "notificationTranslationFooter": [
            "en": "Translates notifications on-device into the app language. Download languages above for background translation.",
            "ja": "通知を端末内でアプリの言語に翻訳します。バックグラウンド翻訳には上の言語をダウンロードしてください。",
            "zh-TW": "在裝置上將通知翻譯成 App 語言。如需在背景翻譯，請先下載上方的語言。",
            "zh-CN": "在设备上将通知翻译成 App 语言。如需在后台翻译，请先下载上方的语言。"
        ],
        "translateFeed": [
            "en": "Translate feed",
            "ja": "フィードを翻訳",
            "zh-TW": "翻譯動態",
            "zh-CN": "翻译动态"
        ],
        "hideOldDiscussionThreads": [
            "en": "Hide old discussion threads",
            "ja": "古い掲示板スレッドを非表示",
            "zh-TW": "隱藏舊討論串",
            "zh-CN": "隐藏旧讨论帖"
        ],
        "hideOldDiscussionThreadsFooter": [
            "en": "5ch and GirlsChannel often only show when a thread started. On: threads older than the feed's date range are hidden and don't send alerts. Off: they stay in the feed, since an old thread can still have new replies.",
            "ja": "5ch・ガールズちゃんねるはスレッドの作成日しか分からないことがあります。オン：フィードの期間より古いスレッドを非表示にし、通知もしません。オフ：古いスレッドにも新しい書き込みがあるため、フィードに表示します。",
            "zh-TW": "5ch 與 GirlsChannel 通常只顯示討論串的建立日期。開啟時，早於動態日期範圍的討論串會被隱藏，也不會通知。關閉時，舊討論串可能仍有新回覆，因此會保留在動態中。",
            "zh-CN": "5ch 和 GirlsChannel 通常只显示讨论帖的创建日期。开启后，早于动态日期范围的讨论帖会被隐藏，也不会通知。关闭后，旧讨论帖可能仍有新回复，因此会保留在动态中。"
        ],
        "translateFeedFooter": [
            "en": "Translates titles and snippets into the app language. Long-press for the original.",
            "ja": "タイトルと本文をアプリの言語に翻訳します。長押しで原文を表示。",
            "zh-TW": "將標題與摘要翻譯成 App 語言。長按卡片可查看原文。",
            "zh-CN": "将标题和摘要翻译成 App 语言。长按卡片可查看原文。"
        ],
        "feedTranslationFooter": [
            "en": "Download languages above for on-device translation.",
            "ja": "端末内で翻訳するには、上の言語をダウンロードしてください。",
            "zh-TW": "下載上方的語言後，即可在裝置上翻譯。",
            "zh-CN": "下载上方的语言后，即可在设备上翻译。"
        ],
        "translationLanguagesHeader": [
            "en": "Translation languages",
            "ja": "翻訳する言語",
            "zh-TW": "翻譯語言",
            "zh-CN": "翻译语言"
        ],
        "translatedTag": [
            "en": "Translated",
            "ja": "翻訳済み",
            "zh-TW": "已翻譯",
            "zh-CN": "已翻译"
        ],
        "showOriginal": [
            "en": "Show original",
            "ja": "原文を表示",
            "zh-TW": "顯示原文",
            "zh-CN": "显示原文"
        ],
        "showTranslation": [
            "en": "Show translation",
            "ja": "翻訳を表示",
            "zh-TW": "顯示翻譯",
            "zh-CN": "显示翻译"
        ],
        "translationStatusReady": [
            "en": "Ready",
            "ja": "準備完了",
            "zh-TW": "已就緒",
            "zh-CN": "已就绪"
        ],
        "translationStatusUnsupported": [
            "en": "Not available",
            "ja": "利用不可",
            "zh-TW": "不支援",
            "zh-CN": "不支持"
        ],
        "translationDownload": [
            "en": "Download",
            "ja": "ダウンロード",
            "zh-TW": "下載",
            "zh-CN": "下载"
        ],
        "tabSaved": [
            "en": "Saved",
            "ja": "ブックマーク",
            "zh-TW": "已儲存",
            "zh-CN": "已保存"
        ],
        "tabOshi": [
            "en": "My Oshi",
            "ja": "推しリスト",
            "zh-TW": "我的推",
            "zh-CN": "我的推"
        ],
        "tabSearch": [
            "en": "Search",
            "ja": "検索",
            "zh-TW": "搜尋",
            "zh-CN": "搜索"
        ],
        "tabSettings": [
            "en": "Settings",
            "ja": "設定",
            "zh-TW": "設定",
            "zh-CN": "设置"
        ],
        "all": [
            "en": "All",
            "ja": "すべて",
            "zh-TW": "全部",
            "zh-CN": "全部"
        ],
        "filter": [
            "en": "Filter",
            "ja": "フィルター",
            "zh-TW": "篩選",
            "zh-CN": "筛选"
        ],
        "allInfo": [
            "en": "All Info",
            "ja": "全情報",
            "zh-TW": "全部內容",
            "zh-CN": "全部内容"
        ],
        "mediaOnly": [
            "en": "Media Only",
            "ja": "メディア",
            "zh-TW": "僅媒體",
            "zh-CN": "仅媒体"
        ],
        "period": [
            "en": "Period",
            "ja": "期間",
            "zh-TW": "時間範圍",
            "zh-CN": "时间范围"
        ],
        "allTime": [
            "en": "All Time",
            "ja": "全期間",
            "zh-TW": "不限",
            "zh-CN": "不限"
        ],
        "days3": [
            "en": "3 Days",
            "ja": "3日間",
            "zh-TW": "3 天",
            "zh-CN": "3 天"
        ],
        "month1": [
            "en": "1 Month",
            "ja": "1ヶ月",
            "zh-TW": "1 個月",
            "zh-CN": "1 个月"
        ],
        "months3": [
            "en": "3 Months",
            "ja": "3ヶ月",
            "zh-TW": "3 個月",
            "zh-CN": "3 个月"
        ],
        "months6": [
            "en": "6 Months",
            "ja": "6ヶ月",
            "zh-TW": "6 個月",
            "zh-CN": "6 个月"
        ],
        "keyword": [
            "en": "Keyword",
            "ja": "キーワード",
            "zh-TW": "關鍵字",
            "zh-CN": "关键词"
        ],
        "feedEmpty": [
            "en": "Feed is Empty",
            "ja": "フィードが空です",
            "zh-TW": "尚無內容",
            "zh-CN": "暂无内容"
        ],
        "feedEmptyBody": [
            "en": "Register watch keywords in Settings to track your Oshi.",
            "ja": "「設定」タブからキーワードを登録するとここに情報が表示されます",
            "zh-TW": "在「設定」中新增關鍵字，開始追蹤你的推。",
            "zh-CN": "在“设置”中添加关键词，开始追踪你的推。"
        ],
        "feedFilteredEmpty": [
            "en": "No Results Match Filters",
            "ja": "条件に一致する結果がありません",
            "zh-TW": "沒有符合篩選條件的結果",
            "zh-CN": "没有符合筛选条件的结果"
        ],
        "feedFilteredEmptyBody": [
            "en": "Stored results exist, but the current keyword, source, media, or time filter is hiding them.",
            "ja": "保存済みの結果はありますが、現在のキーワード、ソース、メディア、期間フィルターで非表示になっています。",
            "zh-TW": "已有儲存的結果，但被目前的關鍵字、來源、媒體或時間篩選隱藏了。",
            "zh-CN": "已有保存的结果，但被当前的关键词、来源、媒体或时间筛选隐藏了。"
        ],
        "clearFilters": [
            "en": "Clear Filters",
            "ja": "フィルターを解除",
            "zh-TW": "清除篩選",
            "zh-CN": "清除筛选"
        ],
        "sourceStatusTitle": [
            "en": "Source Status",
            "ja": "ソースの状態",
            "zh-TW": "來源狀態",
            "zh-CN": "来源状态"
        ],
        "refreshStatusRefreshing": [
            "en": "Refreshing on device…",
            "ja": "端末上で更新中…",
            "zh-TW": "正在裝置上重新整理…",
            "zh-CN": "正在设备上刷新…"
        ],
        "refreshStatusNever": [
            "en": "Not refreshed yet",
            "ja": "まだ更新されていません",
            "zh-TW": "尚未重新整理",
            "zh-CN": "尚未刷新"
        ],
        "refreshStatusJustNow": [
            "en": "just now",
            // Every ja status template is "{time}に…"; "たった今に更新" reads
            // wrong, "数秒前に更新" doesn't.
            "ja": "数秒前",
            "zh-TW": "剛剛",
            "zh-CN": "刚刚"
        ],
        "refreshStatusIncompleteCached": [
            "en": "Refresh incomplete {time} · showing cached items",
            "ja": "{time}の更新は未完了・キャッシュを表示中",
            "zh-TW": "{time}重新整理未完成 · 顯示快取內容",
            "zh-CN": "{time}刷新未完成 · 显示缓存内容"
        ],
        "refreshStatusFailedCached": [
            "en": "Refresh failed {time} · showing cached items",
            "ja": "{time}の更新に失敗・キャッシュを表示中",
            "zh-TW": "{time}重新整理失敗 · 顯示快取內容",
            "zh-CN": "{time}刷新失败 · 显示缓存内容"
        ],
        "refreshStatusUpdatedNewIncomplete": [
            "en": "Updated {time} · {count} new · some sources incomplete",
            "ja": "{time}に更新・新着{count}件・一部のソースは未完了",
            "zh-TW": "{time}已更新 · {count} 則新內容 · 部分來源未完成",
            "zh-CN": "{time}已更新 · {count} 条新内容 · 部分来源未完成"
        ],
        "refreshStatusCheckedIncomplete": [
            "en": "Checked {time} · some sources incomplete",
            "ja": "{time}に確認・一部のソースは未完了",
            "zh-TW": "{time}已檢查 · 部分來源未完成",
            "zh-CN": "{time}已检查 · 部分来源未完成"
        ],
        "refreshStatusUpdatedNew": [
            "en": "Updated {time} · {count} new",
            "ja": "{time}に更新・新着{count}件",
            "zh-TW": "{time}已更新 · {count} 則新內容",
            "zh-CN": "{time}已更新 · {count} 条新内容"
        ],
        "refreshStatusCheckedCurrent": [
            "en": "Checked {time} · feed is current",
            "ja": "{time}に確認・フィードは最新です",
            "zh-TW": "{time}已檢查 · 動態已是最新",
            "zh-CN": "{time}已检查 · 动态已是最新"
        ],
        "backgroundRefreshNeverRun": [
            "en": "Background refresh: hasn't run yet — iOS schedules it, timing varies",
            "ja": "バックグラウンド更新：まだ実行されていません（タイミングはiOSが決定します）",
            "zh-TW": "背景重新整理：尚未執行（由 iOS 安排，時間不固定）",
            "zh-CN": "后台刷新：尚未运行（由 iOS 安排，时间不固定）"
        ],
        "backgroundRefreshLastRun": [
            "en": "Background refresh: last ran {time}",
            "ja": "バックグラウンド更新：前回の実行 {time}",
            "zh-TW": "背景重新整理：上次執行 {time}",
            "zh-CN": "后台刷新：上次运行 {time}"
        ],
        "dataAndProfilesSection": [
            "en": "Data & Profiles",
            "ja": "データとプロフィール",
            "zh-TW": "資料與個人檔案",
            "zh-CN": "数据与个人资料"
        ],
        "sourceStatusBadgeOK": [
            "en": "Working",
            "ja": "正常",
            "zh-TW": "正常",
            "zh-CN": "正常"
        ],
        "sourceStatusBadgeEmpty": [
            "en": "No results yet",
            "ja": "まだ結果なし",
            "zh-TW": "尚無結果",
            "zh-CN": "暂无结果"
        ],
        "sourceStatusBadgeFiltered": [
            "en": "Filtered out",
            "ja": "フィルターで除外",
            "zh-TW": "已過濾",
            "zh-CN": "已过滤"
        ],
        "sourceStatusBadgeFailed": [
            "en": "Failed",
            "ja": "失敗",
            "zh-TW": "失敗",
            "zh-CN": "失败"
        ],
        "sourceStatusBadgeUnknown": [
            "en": "Unknown",
            "ja": "不明",
            "zh-TW": "未知",
            "zh-CN": "未知"
        ],
        "noSourceHistoryYet": [
            "en": "No source history yet",
            "ja": "ソース履歴はまだありません",
            "zh-TW": "尚無來源記錄",
            "zh-CN": "暂无来源记录"
        ],
        "sourceItemsQueries": [
            "en": "{items} current items · {queries} queries",
            "ja": "最新の項目 {items}件 · {queries}クエリ",
            "zh-TW": "{items} 則近期結果 · {queries} 次查詢",
            "zh-CN": "{items} 条近期结果 · {queries} 次查询"
        ],
        "sourceStaleItemsQueries": [
            "en": "{items} older matches · no current result · {queries} queries",
            "ja": "古い一致 {items}件 · 最新結果なし · {queries}クエリ",
            "zh-TW": "{items} 則較舊結果 · 無近期結果 · {queries} 次查詢",
            "zh-CN": "{items} 条较旧结果 · 无近期结果 · {queries} 次查询"
        ],
        "sourceNoMatchingItemsQueries": [
            "en": "No matching items · {queries} queries",
            "ja": "一致する項目なし · {queries}クエリ",
            "zh-TW": "無相符結果 · {queries} 次查詢",
            "zh-CN": "无匹配结果 · {queries} 次查询"
        ],
        "sourceFailureQueries": [
            "en": "{failure} · {queries} queries",
            "ja": "{failure} · {queries}クエリ",
            "zh-TW": "{failure} · {queries} 次查詢",
            "zh-CN": "{failure} · {queries} 次查询"
        ],
        "sourceCooldown": [
            "en": "Skipped — repeated failures, retrying later",
            "ja": "スキップ — 連続失敗のため後で再試行します",
            "zh-TW": "已略過：連續失敗，稍後會重試",
            "zh-CN": "已跳过：连续失败，稍后会重试"
        ],
        "notChecked": [
            "en": "Not checked",
            "ja": "未確認",
            "zh-TW": "尚未檢查",
            "zh-CN": "尚未检查"
        ],
        "sourceLastFailure": [
            "en": " · last {failure}",
            "ja": " · 前回 {failure}",
            "zh-TW": " · 上次 {failure}",
            "zh-CN": " · 上次 {failure}"
        ],
        "sourceHistorySummary": [
            "en": "{current} · 10d: {received} current, {stale} stale, {empty} empty, {failed} failed · {total} returned items · checked {checked}{lastFailure}",
            "ja": "{current} · 10日間: 最新 {received}、古い {stale}、空 {empty}、失敗 {failed} · 取得 {total}件 · 確認 {checked}{lastFailure}",
            "zh-TW": "{current} · 近 10 天：近期 {received}、過舊 {stale}、無結果 {empty}、失敗 {failed} · 共傳回 {total} 則 · 檢查 {checked} 次{lastFailure}",
            "zh-CN": "{current} · 近 10 天：近期 {received}、过旧 {stale}、无结果 {empty}、失败 {failed} · 共返回 {total} 条 · 检查 {checked} 次{lastFailure}"
        ],
        "cancel": [
            "en": "Cancel",
            "ja": "キャンセル",
            "zh-TW": "取消",
            "zh-CN": "取消"
        ],
        "delete": [
            "en": "Delete",
            "ja": "削除",
            "zh-TW": "刪除",
            "zh-CN": "删除"
        ],
        "save": [
            "en": "Save",
            "ja": "保存",
            "zh-TW": "儲存",
            "zh-CN": "保存"
        ],
        "unsave": [
            "en": "Unsave",
            "ja": "保存解除",
            "zh-TW": "取消儲存",
            "zh-CN": "取消保存"
        ],
        "ok": [
            "en": "OK",
            "ja": "OK",
            "zh-TW": "好",
            "zh-CN": "好"
        ],
        "edit": [
            "en": "Edit",
            "ja": "編集",
            "zh-TW": "編輯",
            "zh-CN": "编辑"
        ],
        "addAlias": [
            "en": "+ alias",
            "ja": "+ 別名",
            "zh-TW": "+ 別名",
            "zh-CN": "+ 别名"
        ],
        "aliases": [
            "en": "Aliases",
            "ja": "別名",
            "zh-TW": "別名",
            "zh-CN": "别名"
        ],
        "editAvatar": [
            "en": "Edit avatar",
            "ja": "アバターを編集",
            "zh-TW": "編輯頭像",
            "zh-CN": "编辑头像"
        ],
        "aliasLimitReached": [
            "en": "You can add up to 5 aliases per keyword.",
            "ja": "キーワードごとに追加できる別名は5件までです。",
            "zh-TW": "每個關鍵字最多可新增 5 個別名。",
            "zh-CN": "每个关键词最多可添加 5 个别名。"
        ],
        "customUrlLimitReached": [
            "en": "You can add up to 200 custom URLs.",
            "ja": "追加できるカスタムURLは200件までです。",
            "zh-TW": "最多可新增 200 個自訂網址。",
            "zh-CN": "最多可添加 200 个自定义网址。"
        ],
        "shareAddFailedTitle": [
            "en": "Couldn't Add Shared Link",
            "ja": "共有したリンクを追加できませんでした",
            "zh-TW": "無法新增分享的連結",
            "zh-CN": "无法添加分享的链接"
        ],
        "oshiEmpty": [
            "en": "Add your Oshi!",
            "ja": "推しを追加しよう！",
            "zh-TW": "新增你的推吧！",
            "zh-CN": "添加你的推吧！"
        ],
        "oshiEmptyBody": [
            "en": "Register a keyword in Settings and profile canvas will appear here.",
            "ja": "「設定」からキーワードを登録するとアバタープロフィールが表示されます",
            "zh-TW": "在「設定」中新增關鍵字後，推的頭像畫布就會出現在這裡。",
            "zh-CN": "在“设置”中添加关键词后，推的头像画布就会显示在这里。"
        ],
        "clearSearch": [
            "en": "Clear search",
            "ja": "検索をクリア",
            "zh-TW": "清除搜尋",
            "zh-CN": "清除搜索"
        ],
        "settingsTitle": [
            "en": "Settings",
            "ja": "設定",
            "zh-TW": "設定",
            "zh-CN": "设置"
        ],
        "clearWallpaper": [
            "en": "Clear Wallpaper",
            "ja": "壁紙をクリア",
            "zh-TW": "清除壁紙",
            "zh-CN": "清除壁纸"
        ],
        "language": [
            "en": "Language",
            "ja": "言語",
            "zh-TW": "語言",
            "zh-CN": "语言"
        ],
        "watchTerms": [
            "en": "Keywords",
            "ja": "キーワード管理",
            "zh-TW": "關鍵字管理",
            "zh-CN": "关键词管理"
        ],
        "hidePost": [
            "en": "Hide Post",
            "ja": "投稿を非表示",
            "zh-TW": "隱藏貼文",
            "zh-CN": "隐藏内容"
        ],
        "hidePostConfirm": [
            "en": "Hide Post",
            "ja": "非表示にする",
            "zh-TW": "隱藏貼文",
            "zh-CN": "隐藏"
        ],
        "hidePostTitleFmt": [
            "en": "Hide “%@”?",
            "ja": "「%@」を非表示にしますか？",
            "zh-TW": "隱藏「%@」？",
            "zh-CN": "隐藏“%@”？"
        ],
        "hidePostMessage": [
            "en": "This hides only this post from your feed. The keyword stays followed.",
            "ja": "この投稿だけをフィードから非表示にします。キーワードのフォローは継続されます。",
            "zh-TW": "只會從動態中隱藏這篇貼文，關鍵字仍會繼續追蹤。",
            "zh-CN": "只会从动态中隐藏这条内容，关键词仍会继续追踪。"
        ],
        "stopFollowing": [
            "en": "Stop Following",
            "ja": "フォロー解除",
            "zh-TW": "停止追蹤",
            "zh-CN": "停止追踪"
        ],
        "stopFollowingTitleFmt": [
            "en": "Stop following “%@”?",
            "ja": "「%@」のフォローを解除しますか？",
            "zh-TW": "停止追蹤「%@」？",
            "zh-CN": "停止追踪“%@”？"
        ],
        "stopFollowingMessage": [
            "en": "This removes the keyword and its cached posts from this device.",
            "ja": "この端末からキーワードと保存済みの投稿を削除します。",
            "zh-TW": "將從此裝置移除這個關鍵字及其快取的貼文。",
            "zh-CN": "将从此设备移除这个关键词及其缓存的内容。"
        ],
        "addKeyword": [
            "en": "Add Keyword",
            "ja": "キーワード追加",
            "zh-TW": "新增關鍵字",
            "zh-CN": "添加关键词"
        ],
        "inputKeyword": [
            "en": "Enter keyword...",
            "ja": "キーワードを入力...",
            "zh-TW": "關鍵字（例如：偶像名稱）",
            "zh-CN": "关键词（例如：偶像名字）"
        ],
        "invalidUrl": [
            "en": "Invalid URL",
            "ja": "無効なURL",
            "zh-TW": "無效的網址",
            "zh-CN": "无效的网址"
        ],
        "customUrlDuplicate": [
            "en": "This URL has already been added.",
            "ja": "このURLはすでに追加されています。",
            "zh-TW": "此網址已新增過。",
            "zh-CN": "此网址已添加过。"
        ],
        "readerLoadingPage": [
            "en": "Loading page...",
            "ja": "ページを読み込み中...",
            "zh-TW": "正在載入頁面…",
            "zh-CN": "正在加载页面…"
        ],
        "readerLoadFailed": [
            "en": "Page could not be loaded.",
            "ja": "ページを読み込めませんでした。",
            "zh-TW": "無法載入頁面。",
            "zh-CN": "无法加载页面。"
        ],
        "readerSignInRequired": [
            "en": "X requires sign-in to show this content.",
            "ja": "Xはこの内容を表示するにはログインが必要です。",
            "zh-TW": "需要登入 X 才能顯示此內容。",
            "zh-CN": "需要登录 X 才能显示此内容。"
        ],
        "readerSignInButton": [
            "en": "Sign in",
            "ja": "ログイン",
            "zh-TW": "登入",
            "zh-CN": "登录"
        ],
        "readerSignInReturnMessage": [
            "en": "After signing in, return to reload results.",
            "ja": "ログイン後、戻ると検索結果を再読み込みします。",
            "zh-TW": "登入後返回，即可重新載入結果。",
            "zh-CN": "登录后返回，即可重新加载结果。"
        ],
        "readerSignInReturnButton": [
            "en": "Back to search",
            "ja": "検索に戻る",
            "zh-TW": "返回搜尋",
            "zh-CN": "返回搜索"
        ],
        "readerCouldNotDisplay": [
            "en": "This page couldn't be displayed in the app.",
            "ja": "このページはアプリ内で表示できませんでした。",
            "zh-TW": "此頁面無法在 App 內顯示。",
            "zh-CN": "此页面无法在 App 内显示。"
        ],
        "readerOpenInBrowser": [
            "en": "Open in Browser",
            "ja": "ブラウザで開く",
            "zh-TW": "在瀏覽器中開啟",
            "zh-CN": "在浏览器中打开"
        ],
        "readerModeText": [
            "en": "Reader Text Mode",
            "ja": "リーダーテキスト表示",
            "zh-TW": "純文字閱讀模式",
            "zh-CN": "纯文本阅读模式"
        ],
        "readerModeWeb": [
            "en": "Original Web Mode",
            "ja": "オリジナルウェブ表示",
            "zh-TW": "原始網頁模式",
            "zh-CN": "原始网页模式"
        ],
        "readerGoBack": [
            "en": "Back",
            "ja": "戻る",
            "zh-TW": "返回",
            "zh-CN": "返回"
        ],
        "readerPreviousArticle": [
            "en": "Previous Article",
            "ja": "前の記事",
            "zh-TW": "上一篇文章",
            "zh-CN": "上一篇文章"
        ],
        "readerNextArticle": [
            "en": "Next Article",
            "ja": "次の記事",
            "zh-TW": "下一篇文章",
            "zh-CN": "下一篇文章"
        ],
        "image": [
            "en": "Image",
            "ja": "画像",
            "zh-TW": "圖片",
            "zh-CN": "图片"
        ],
        "imageActions": [
            "en": "Image",
            "ja": "画像",
            "zh-TW": "圖片",
            "zh-CN": "图片"
        ],
        "share": [
            "en": "Share",
            "ja": "共有",
            "zh-TW": "分享",
            "zh-CN": "分享"
        ],
        "photosAccessRequired": [
            "en": "Photos access is required to save images.",
            "ja": "画像を保存するには写真へのアクセスが必要です。",
            "zh-TW": "需要照片存取權限才能儲存圖片。",
            "zh-CN": "需要照片访问权限才能保存图片。"
        ],
        "readerTitle": [
            "en": "Reader",
            "ja": "リーダー",
            "zh-TW": "閱讀器",
            "zh-CN": "阅读器"
        ],
        "saveSelectedImages": [
            "en": "Save (%d)",
            "ja": "保存（%d）",
            "zh-TW": "儲存（%d）",
            "zh-CN": "保存（%d）"
        ],
        "imageNoSelectedImages": [
            "en": "No images selected.",
            "ja": "画像が選択されていません。",
            "zh-TW": "未選取圖片。",
            "zh-CN": "未选择图片。"
        ],
        "imageSelectionError": [
            "en": "Image selection is unavailable. Please try again.",
            "ja": "画像選択を利用できません。もう一度お試しください。",
            "zh-TW": "無法選取圖片，請再試一次。",
            "zh-CN": "无法选择图片，请重试。"
        ],
        "savedImagesToPhotos": [
            "en": "Saved %d image(s) to Photos.",
            "ja": "%d 枚の画像を保存しました。",
            "zh-TW": "已將 %d 張圖片儲存到照片。",
            "zh-CN": "已将 %d 张图片保存到照片。"
        ],
        "imageNoneSaved": [
            "en": "No images could be saved.",
            "ja": "画像を保存できませんでした。",
            "zh-TW": "沒有圖片可以儲存。",
            "zh-CN": "没有图片可以保存。"
        ],
        "editAvatarFor": [
            "en": "Edit avatar for %@",
            "ja": "%@のアバターを編集",
            "zh-TW": "編輯 %@ 的頭像",
            "zh-CN": "编辑 %@ 的头像"
        ],
        "openAvatarEditorHint": [
            "en": "Double-tap to open the avatar editor",
            "ja": "ダブルタップしてアバターエディタを開く",
            "zh-TW": "點兩下以開啟頭像編輯器",
            "zh-CN": "双击打开头像编辑器"
        ],
        "zoomIn": [
            "en": "Zoom +",
            "ja": "拡大",
            "zh-TW": "放大",
            "zh-CN": "放大"
        ],
        "zoomOut": [
            "en": "Zoom -",
            "ja": "縮小",
            "zh-TW": "縮小",
            "zh-CN": "缩小"
        ],
        "cropModeBtn": [
            "en": "Crop",
            "ja": "切り取り",
            "zh-TW": "裁切",
            "zh-CN": "裁剪"
        ],
        "moveModeBtn": [
            "en": "Move",
            "ja": "移動",
            "zh-TW": "移動",
            "zh-CN": "移动"
        ],
        "fitToCanvas": [
            "en": "Fit",
            "ja": "合わせる",
            "zh-TW": "符合畫布",
            "zh-CN": "适应画布"
        ],
        "scaleUp": [
            "en": "Scale Up",
            "ja": "大きくする",
            "zh-TW": "放大圖層",
            "zh-CN": "放大图层"
        ],
        "scaleDown": [
            "en": "Scale Down",
            "ja": "小さくする",
            "zh-TW": "縮小圖層",
            "zh-CN": "缩小图层"
        ],
        "rotateLeft": [
            "en": "Rotate Left",
            "ja": "左に回転",
            "zh-TW": "向左旋轉",
            "zh-CN": "向左旋转"
        ],
        "rotateRight": [
            "en": "Rotate Right",
            "ja": "右に回転",
            "zh-TW": "向右旋轉",
            "zh-CN": "向右旋转"
        ],
        "popularStickers": [
            "en": "Popular ✨",
            "ja": "おすすめ ✨",
            "zh-TW": "熱門 ✨",
            "zh-CN": "热门 ✨"
        ],
        "searchStickers": [
            "en": "Search Irasutoya...",
            "ja": "いらすとやで検索...",
            "zh-TW": "搜尋 Irasutoya…",
            "zh-CN": "搜索 Irasutoya…"
        ],

        // MARK: - Settings section headers
        "platformSettings": [
            "en": "Source Platforms",
            "ja": "配信プラットフォーム設定",
            "zh-TW": "來源平台",
            "zh-CN": "来源平台"
        ],
        "selectAll": [
            "en": "Select All",
            "ja": "すべて選択",
            "zh-TW": "全選",
            "zh-CN": "全选"
        ],
        "deselectAll": [
            "en": "Deselect All",
            "ja": "選択解除",
            "zh-TW": "取消全選",
            "zh-CN": "取消全选"
        ],
        "notificationsSection": [
            "en": "Notifications",
            "ja": "通知",
            "zh-TW": "通知",
            "zh-CN": "通知"
        ],
        "localAlertBackgroundRefresh": [
            "en": "Background Refresh",
            "ja": "バックグラウンド更新",
            "zh-TW": "背景重新整理",
            "zh-CN": "后台刷新"
        ],
        "backgroundRefreshAvailable": [
            "en": "Available",
            "ja": "利用可能",
            "zh-TW": "可用",
            "zh-CN": "可用"
        ],
        "backgroundRefreshDenied": [
            "en": "Off in iOS Settings",
            "ja": "iOS設定でオフ",
            "zh-TW": "已在 iOS 設定中關閉",
            "zh-CN": "已在 iOS 设置中关闭"
        ],
        "backgroundRefreshRestricted": [
            "en": "Restricted by iOS",
            "ja": "iOSにより制限中",
            "zh-TW": "受 iOS 限制",
            "zh-CN": "受 iOS 限制"
        ],
        "autoRefreshInterval": [
            "en": "Auto-Refresh",
            "ja": "自動更新",
            "zh-TW": "自動重新整理",
            "zh-CN": "自动刷新"
        ],
        "autoRefreshOff": [
            "en": "Off",
            "ja": "オフ",
            "zh-TW": "關閉",
            "zh-CN": "关闭"
        ],
        "autoRefreshMinutesFmt": [
            "en": "Every %d min",
            "ja": "%d分ごと",
            "zh-TW": "每 %d 分鐘",
            "zh-CN": "每 %d 分钟"
        ],
        "autoRefreshFooter": [
            "en": "Refreshes the feed on this interval while the app is open. iOS controls refreshes while the app is closed.",
            "ja": "アプリを開いている間、この間隔でフィードを更新します。アプリを閉じている間の更新はiOSが制御します。",
            "zh-TW": "App 開啟時，會依此間隔重新整理動態。App 關閉時何時更新由 iOS 決定。",
            "zh-CN": "App 打开时，会按此间隔刷新动态。App 关闭时何时更新由 iOS 决定。"
        ],
        "notificationSetupHint": [
            "en": "Allow notifications to receive alerts for new matches.",
            "ja": "新しい一致の通知を受け取るには、通知を許可してください。",
            "zh-TW": "允許通知後，有新的相符內容時會提醒你。",
            "zh-CN": "允许通知后，有新的匹配内容时会提醒你。"
        ],
        "enableNotifications": [
            "en": "Enable Notifications",
            "ja": "通知を有効にする",
            "zh-TW": "啟用通知",
            "zh-CN": "启用通知"
        ],
        "openIOSSettings": [
            "en": "Open iOS Settings",
            "ja": "iOS設定を開く",
            "zh-TW": "開啟 iOS 設定",
            "zh-CN": "打开 iOS 设置"
        ],
        "notificationStatusEnabled": [
            "en": "Enabled",
            "ja": "有効",
            "zh-TW": "已啟用",
            "zh-CN": "已启用"
        ],
        "notificationStatusQuiet": [
            "en": "Quietly enabled",
            "ja": "控えめに有効",
            "zh-TW": "已啟用（靜默傳送）",
            "zh-CN": "已启用（静默推送）"
        ],
        "notificationStatusDisabled": [
            "en": "Disabled in iOS Settings",
            "ja": "iOS設定で無効",
            "zh-TW": "已在 iOS 設定中停用",
            "zh-CN": "已在 iOS 设置中停用"
        ],
        "notificationStatusTemporary": [
            "en": "Temporarily enabled",
            "ja": "一時的に有効",
            "zh-TW": "暫時啟用",
            "zh-CN": "临时启用"
        ],
        "notificationStatusNotRequested": [
            "en": "Not requested",
            "ja": "未リクエスト",
            "zh-TW": "尚未請求",
            "zh-CN": "尚未请求"
        ],
        "notificationStatusUnknown": [
            "en": "Unknown",
            "ja": "不明",
            "zh-TW": "未知",
            "zh-CN": "未知"
        ],
        "manyActiveTermsWarning": [
            "en": "%d active watch terms — refresh may take longer.",
            "ja": "アクティブなキーワードが%d件あります。更新に時間がかかる場合があります。",
            "zh-TW": "已啟用 %d 個追蹤關鍵字，更新可能需要較長時間。",
            "zh-CN": "已启用 %d 个追踪关键词，更新可能需要较长时间。"
        ],
        "groupNotificationsToggle": [
            "en": "Rolling Keyword Summaries",
            "ja": "キーワードごとに通知を更新",
            "zh-TW": "依關鍵字彙整通知",
            "zh-CN": "按关键词汇总通知"
        ],
        "groupNotificationsFooter": [
            "en": "Keep one notification per keyword and update its count as new posts arrive. Alerts clear as you review the posts.",
            "ja": "キーワードごとに1件の通知を保ち、新着が増えると件数を更新します。投稿を確認すると、その投稿の通知が消えます。",
            "zh-TW": "每個關鍵字只保留一則通知，有新貼文時更新數量。查看貼文後，通知會隨之更新或清除。",
            "zh-CN": "每个关键词只保留一条通知，有新内容时更新数量。查看内容后，通知会随之更新或清除。"
        ],
        "notificationGroupedCountFmt": [
            "en": "%d new items",
            "ja": "新着%d件",
            "zh-TW": "%d 則新內容",
            "zh-CN": "%d 条新内容"
        ],
        "quietHoursToggle": [
            "en": "Quiet Hours",
            "ja": "サイレント時間",
            "zh-TW": "勿擾時段",
            "zh-CN": "免打扰时段"
        ],
        "quietHoursFooter": [
            "en": "Holds new-item alerts until this period ends, then sends one summary.",
            "ja": "この時間帯の新着通知は、終了時に1件にまとめて届きます。",
            "zh-TW": "此時段內的新內容通知會延到時段結束後，彙整成一則摘要送出。",
            "zh-CN": "此时段内的新内容通知会延到时段结束后，汇总成一条摘要发送。"
        ],
        "quietHoursStart": [
            "en": "Starts",
            "ja": "開始",
            "zh-TW": "開始時間",
            "zh-CN": "开始时间"
        ],
        "quietHoursEnd": [
            "en": "Ends",
            "ja": "終了",
            "zh-TW": "結束時間",
            "zh-CN": "结束时间"
        ],
        "active": [
            "en": "Active",
            "ja": "有効",
            "zh-TW": "啟用",
            "zh-CN": "启用"
        ],
        "appearanceSection": [
            "en": "Theme & Appearance",
            "ja": "テーマとカスタマイズ",
            "zh-TW": "主題與外觀",
            "zh-CN": "主题与外观"
        ],
        "readerSection": [
            "en": "Reader",
            "ja": "リーダー",
            "zh-TW": "閱讀器",
            "zh-CN": "阅读器"
        ],
        "credentialsSection": [
            "en": "API Credentials",
            "ja": "API設定",
            "zh-TW": "API 憑證",
            "zh-CN": "API 凭据"
        ],
        "dataSection": [
            "en": "Data",
            "ja": "データ",
            "zh-TW": "資料",
            "zh-CN": "数据"
        ],
        "iCloudSyncSection": [
            "en": "iCloud Sync",
            "ja": "iCloud同期",
            "zh-TW": "iCloud 同步",
            "zh-CN": "iCloud 同步"
        ],
        "iCloudSyncToggle": [
            "en": "Sync with iCloud",
            "ja": "iCloudと同期する",
            "zh-TW": "與 iCloud 同步",
            "zh-CN": "与 iCloud 同步"
        ],
        "iCloudSyncStatusLabel": [
            "en": "Status",
            "ja": "状態",
            "zh-TW": "狀態",
            "zh-CN": "状态"
        ],
        "iCloudSyncNow": [
            "en": "Sync Now",
            "ja": "今すぐ同期",
            "zh-TW": "立即同步",
            "zh-CN": "立即同步"
        ],
        "iCloudSyncNeverSynced": [
            "en": "Not synced yet",
            "ja": "まだ同期していません",
            "zh-TW": "尚未同步",
            "zh-CN": "尚未同步"
        ],
        "iCloudSyncSyncing": [
            "en": "Syncing…",
            "ja": "同期中…",
            "zh-TW": "同步中…",
            "zh-CN": "同步中…"
        ],
        "iCloudSyncFooter": [
            "en": "Syncs your terms, saved pages, custom URLs, and settings across your devices via your private iCloud account. Whichever device saves last wins if the same data changes on two devices at once.",
            "ja": "キーワード、保存したページ、カスタムURL、設定を、あなたのiCloudアカウント経由でデバイス間で同期します。同じデータが2台のデバイスで同時に変更された場合は、最後に保存した方が優先されます。",
            "zh-TW": "透過你的私人 iCloud 帳號，在裝置之間同步追蹤關鍵字、已儲存頁面、自訂網址與設定。若兩台裝置同時變更同一份資料，以最後儲存的為準。",
            "zh-CN": "通过你的私人 iCloud 账户，在设备之间同步追踪关键词、已保存页面、自定义网址和设置。若两台设备同时更改同一份数据，以最后保存的为准。"
        ],
        "iCloudSyncMultiProfileUnavailable": [
            "en": "iCloud Sync is only available with a single local profile — it isn't supported across multiple profiles yet.",
            "ja": "iCloud同期はローカルプロフィールが1つの場合のみ利用できます。複数プロフィールにはまだ対応していません。",
            "zh-TW": "iCloud 同步僅適用於只有一個個人檔案的情況，目前尚不支援多個個人檔案。",
            "zh-CN": "iCloud 同步仅适用于只有一个个人资料的情况，目前尚不支持多个个人资料。"
        ],

        // MARK: - Settings controls
        "appTheme": [
            "en": "App Theme",
            "ja": "アプリテーマ",
            "zh-TW": "主題",
            "zh-CN": "主题"
        ],
        "themeLight": [
            "en": "Light",
            "ja": "ライト",
            "zh-TW": "淺色",
            "zh-CN": "浅色"
        ],
        "themeDark": [
            "en": "Dark",
            "ja": "ダーク",
            "zh-TW": "深色",
            "zh-CN": "深色"
        ],
        "themeSepia": [
            "en": "Sepia",
            "ja": "セピア",
            "zh-TW": "復古",
            "zh-CN": "复古"
        ],
        "collectionMode": [
            "en": "Collection Mode",
            "ja": "収集モード",
            "zh-TW": "收錄內容",
            "zh-CN": "收录内容"
        ],
        "sourceSelection": [
            "en": "Sources",
            "ja": "ソース",
            "zh-TW": "來源",
            "zh-CN": "来源"
        ],
        "sourceSelectionMenu": [
            "en": "Source Selection",
            "ja": "ソース選択",
            "zh-TW": "來源選擇",
            "zh-CN": "来源选择"
        ],
        "searchStickersButton": [
            "en": "Search Stickers",
            "ja": "スタンプを検索",
            "zh-TW": "搜尋貼紙",
            "zh-CN": "搜索贴纸"
        ],
        "allSources": [
            "en": "All sources",
            "ja": "すべてのソース",
            "zh-TW": "所有來源",
            "zh-CN": "所有来源"
        ],
        "selectedSources": [
            "en": "Selected",
            "ja": "選択",
            "zh-TW": "已選取",
            "zh-CN": "已选择"
        ],
        "add": [
            "en": "Add",
            "ja": "追加",
            "zh-TW": "新增",
            "zh-CN": "添加"
        ],
        "autoTranslate": [
            "en": "Auto Translate Articles",
            "ja": "記事を自動翻訳",
            "zh-TW": "自動翻譯文章",
            "zh-CN": "自动翻译文章"
        ],
        "credentialsFooter": [
            "en": "Stored only on this device (Keychain). X results require your own bearer token; without it that source is skipped.",
            "ja": "このデバイスのKeychainにのみ保存されます。Xの結果には自分のBearer Tokenが必要です。未設定の場合、そのソースはスキップされます。",
            "zh-TW": "僅儲存在此裝置的鑰匙圈中。X 的結果需要你自己的 Bearer Token；未設定時會略過此來源。",
            "zh-CN": "仅存储在此设备的钥匙串中。X 的结果需要你自己的 Bearer Token；未设置时会跳过此来源。"
        ],
        "twitterBearerTokenPlaceholder": [
            "en": "X Bearer Token",
            "ja": "X Bearer Token",
            "zh-TW": "X Bearer Token",
            "zh-CN": "X Bearer Token"
        ],
        "twitterTokenMissingHint": [
            "en": "X results are limited to a public search and won't trigger notifications until you add a bearer token below.",
            "ja": "Bearer Tokenを下に設定するまで、Xの結果は公開検索のみに限定され、通知も届きません。",
            "zh-TW": "在下方設定 Bearer Token 之前，X 的結果僅限公開搜尋，也不會觸發通知。",
            "zh-CN": "在下方设置 Bearer Token 之前，X 的结果仅限公开搜索，也不会触发通知。"
        ],
        "themeStyle": [
            "en": "Style",
            "ja": "スタイル",
            "zh-TW": "樣式",
            "zh-CN": "样式"
        ],
        "styleColourful": [
            "en": "Colourful",
            "ja": "カラフル",
            "zh-TW": "繽紛",
            "zh-CN": "多彩"
        ],
        "styleStandard": [
            "en": "Standard",
            "ja": "標準",
            "zh-TW": "標準",
            "zh-CN": "标准"
        ],
        "font": [
            "en": "Font",
            "ja": "フォント",
            "zh-TW": "字型",
            "zh-CN": "字体"
        ],
        "fontSize": [
            "en": "Font Size",
            "ja": "文字サイズ",
            "zh-TW": "字體大小",
            "zh-CN": "字体大小"
        ],
        "webZoom": [
            "en": "Zoom",
            "ja": "ズーム",
            "zh-TW": "縮放",
            "zh-CN": "缩放"
        ],
        "fontSizeNormal": [
            "en": "Normal",
            "ja": "標準",
            "zh-TW": "標準",
            "zh-CN": "标准"
        ],
        "fontSizeLarge": [
            "en": "Large",
            "ja": "大",
            "zh-TW": "大",
            "zh-CN": "大"
        ],
        "fontSizeExtraLarge": [
            "en": "Extra Large",
            "ja": "特大",
            "zh-TW": "特大",
            "zh-CN": "特大"
        ],
        "privacyPolicy": [
            "en": "Privacy Policy",
            "ja": "プライバシーポリシー",
            "zh-TW": "隱私權政策",
            "zh-CN": "隐私政策"
        ],
        "termsOfUse": [
            "en": "Terms of Use (EULA)",
            "ja": "利用規約(EULA)",
            "zh-TW": "使用條款（EULA）",
            "zh-CN": "使用条款（EULA）"
        ],
        "privacyStoredTitle": [
            "en": "Data Stored on This Device",
            "ja": "このデバイスに保存されるデータ",
            "zh-TW": "儲存在此裝置的資料",
            "zh-CN": "存储在此设备的数据"
        ],
        "privacyStoredBody": [
            "en": "Oshi Reader stores watch keywords, feed items, saved pages, custom URLs, display settings, wallpaper choices, avatar compositions, schedule entries, the spending and dates you record, and cached article HTML locally on this device. If you enable iCloud Sync, selected data is also copied to your private iCloud account.",
            "ja": "推しリーダーは、キーワード、フィード項目、保存済みページ、カスタムURL、表示設定、壁紙の選択、アバター構成、予定、記録した支出や記念日、オフライン閲覧用の記事HTMLキャッシュを、このデバイス内に保存します。iCloud同期を有効にすると、一部のデータは個人のiCloudアカウントにもコピーされます。",
            "zh-TW": "Oshi Reader 會將追蹤關鍵字、動態項目、已儲存頁面、自訂網址、顯示設定、壁紙選擇、頭像組合、行程、你記錄的支出與紀念日，以及離線閱讀用的文章 HTML 快取儲存在此裝置。啟用 iCloud 同步後，部分資料也會複製到你的私人 iCloud 帳號。",
            "zh-CN": "Oshi Reader 会将追踪关键词、动态项目、已保存页面、自定义网址、显示设置、壁纸选择、头像组合、日程、你记录的支出和纪念日，以及离线阅读用的文章 HTML 缓存保存在此设备。启用 iCloud 同步后，部分数据也会复制到你的私人 iCloud 账户。"
        ],
        "privacySentTitle": [
            "en": "Data Sent for App Functionality",
            "ja": "機能提供のために送信されるデータ",
            "zh-TW": "為提供功能而傳送的資料",
            "zh-CN": "为提供功能而发送的数据"
        ],
        "privacySentBody": [
            "en": "When you add watch keywords, refresh feeds, search stickers, translate sticker queries, or open articles, related keywords, search text, URLs, and article requests may be sent to Google services, Irasutoya/Blogger feeds, news feeds, and the websites you choose to open.",
            "ja": "キーワードの追加、フィード更新、ステッカー検索、ステッカー検索語の翻訳、記事の表示を行うと、関連するキーワード、検索テキスト、URL、記事リクエストが、Googleサービス、いらすとや/Bloggerフィード、ニュースフィード、または開くことを選んだWebサイトへ送信される場合があります。",
            "zh-TW": "當你新增追蹤關鍵字、重新整理動態、搜尋貼紙、翻譯貼紙搜尋詞或開啟文章時，相關的關鍵字、搜尋文字、網址與文章請求可能會傳送至 Google 服務、Irasutoya/Blogger 訂閱來源、新聞訂閱來源，以及你選擇開啟的網站。",
            "zh-CN": "当你添加追踪关键词、刷新动态、搜索贴纸、翻译贴纸搜索词或打开文章时，相关的关键词、搜索文本、网址和文章请求可能会发送到 Google 服务、Irasutoya/Blogger 订阅源、新闻订阅源，以及你选择打开的网站。"
        ],
        "privacyTrackingTitle": [
            "en": "Tracking and Advertising",
            "ja": "トラッキングと広告",
            "zh-TW": "追蹤與廣告",
            "zh-CN": "追踪与广告"
        ],
        "privacyTrackingBody": [
            "en": "This app does not use advertising identifiers, App Tracking Transparency, third-party ad SDKs, or data broker tracking. Data is used solely to provide feed, reader, search, translation, and customization features.",
            "ja": "このアプリは、広告識別子、App Tracking Transparency、第三者広告SDK、データブローカーによるトラッキングを使用しません。データはフィード、リーダー、検索、翻訳、カスタマイズ機能の提供にのみ使用されます。",
            "zh-TW": "本 App 不使用廣告識別碼、App Tracking Transparency、第三方廣告 SDK 或資料仲介商追蹤。資料僅用於提供動態、閱讀器、搜尋、翻譯與自訂功能。",
            "zh-CN": "本 App 不使用广告标识符、App Tracking Transparency、第三方广告 SDK 或数据经纪商追踪。数据仅用于提供动态、阅读器、搜索、翻译和自定义功能。"
        ],
        "privacyPermissionsTitle": [
            "en": "Permissions",
            "ja": "権限",
            "zh-TW": "權限",
            "zh-CN": "权限"
        ],
        "privacyPermissionsBody": [
            "en": "Notifications: requested when you enable keyword alerts or send a test notification.\n\nPhoto Library: requested when you save an image from the article reader to your Photos.\n\nThis app does not request access to location, contacts, camera, microphone, Bluetooth, health data, or motion sensors.",
            "ja": "通知: キーワード通知を有効にする時、またはテスト通知を送信する時にリクエストされます。\n\n写真ライブラリ: 記事リーダーから画像を写真に保存する時にリクエストされます。\n\nこのアプリは、位置情報、連絡先、カメラ、マイク、Bluetooth、ヘルスケアデータ、モーションセンサーへのアクセスをリクエストしません。",
            "zh-TW": "通知：當你啟用關鍵字提醒或傳送測試通知時會請求此權限。\n\n照片：當你從文章閱讀器將圖片儲存到照片時會請求此權限。\n\n本 App 不會請求位置、聯絡人、相機、麥克風、藍牙、健康資料或動作感測器的存取權。",
            "zh-CN": "通知：当你启用关键词提醒或发送测试通知时会请求此权限。\n\n照片：当你从文章阅读器将图片保存到照片时会请求此权限。\n\n本 App 不会请求位置、通讯录、相机、麦克风、蓝牙、健康数据或运动传感器的访问权限。"
        ],
        "profiles": [
            "en": "Profiles",
            "ja": "プロフィール",
            "zh-TW": "個人檔案",
            "zh-CN": "个人资料"
        ],
        "profilesFooter": [
            "en": "Profiles stay on this device. Imported profile packages create a new profile.",
            "ja": "プロフィールはこのデバイス内に保存されます。読み込んだプロフィールパッケージは新しいプロフィールとして作成されます。",
            "zh-TW": "個人檔案會保留在此裝置上。匯入的個人檔案套件會建立新的個人檔案。",
            "zh-CN": "个人资料会保留在此设备上。导入的个人资料包会创建新的个人资料。"
        ],
        "addProfile": [
            "en": "Add profile",
            "ja": "プロフィールを追加",
            "zh-TW": "新增個人檔案",
            "zh-CN": "添加个人资料"
        ],
        "renameProfile": [
            "en": "Rename profile",
            "ja": "プロフィール名を変更",
            "zh-TW": "重新命名個人檔案",
            "zh-CN": "重命名个人资料"
        ],
        "exportProfile": [
            "en": "Export profile",
            "ja": "プロフィールを書き出す",
            "zh-TW": "匯出個人檔案",
            "zh-CN": "导出个人资料"
        ],
        "importProfile": [
            "en": "Import profile",
            "ja": "プロフィールを読み込む",
            "zh-TW": "匯入個人檔案",
            "zh-CN": "导入个人资料"
        ],
        "profileName": [
            "en": "Profile name",
            "ja": "プロフィール名",
            "zh-TW": "個人檔案名稱",
            "zh-CN": "个人资料名称"
        ],
        "profileStatus": [
            "en": "Profile status",
            "ja": "プロフィールの状態",
            "zh-TW": "個人檔案狀態",
            "zh-CN": "个人资料状态"
        ],
        "profileImported": [
            "en": "Imported profile %@.",
            "ja": "プロフィール「%@」を読み込みました。",
            "zh-TW": "已匯入個人檔案「%@」。",
            "zh-CN": "已导入个人资料“%@”。"
        ],
        "profileInvalidName": [
            "en": "Profile names must not be empty.",
            "ja": "プロフィール名は空にできません。",
            "zh-TW": "個人檔案名稱不可空白。",
            "zh-CN": "个人资料名称不能为空。"
        ],
        "profileDuplicateName": [
            "en": "A profile with that name already exists.",
            "ja": "同じ名前のプロフィールがすでに存在します。",
            "zh-TW": "已有相同名稱的個人檔案。",
            "zh-CN": "已存在同名个人资料。"
        ],
        "profileNotFound": [
            "en": "The selected profile is no longer available.",
            "ja": "選択したプロフィールは利用できません。",
            "zh-TW": "選取的個人檔案已無法使用。",
            "zh-CN": "所选个人资料已不可用。"
        ],
        "cannotDeleteLastProfile": [
            "en": "The final profile cannot be deleted.",
            "ja": "最後のプロフィールは削除できません。",
            "zh-TW": "無法刪除最後一個個人檔案。",
            "zh-CN": "无法删除最后一个个人资料。"
        ],
        "invalidProfilePackage": [
            "en": "The profile package is invalid or incomplete.",
            "ja": "プロフィールパッケージが無効または不完全です。",
            "zh-TW": "個人檔案套件無效或不完整。",
            "zh-CN": "个人资料包无效或不完整。"
        ],
        "unsupportedProfilePackageVersion": [
            "en": "This profile package version is not supported.",
            "ja": "このプロフィールパッケージのバージョンには対応していません。",
            "zh-TW": "不支援此個人檔案套件版本。",
            "zh-CN": "不支持此个人资料包版本。"
        ],
        "profilePackageTooLarge": [
            "en": "The profile package is too large.",
            "ja": "プロフィールパッケージが大きすぎます。",
            "zh-TW": "個人檔案套件太大。",
            "zh-CN": "个人资料包太大。"
        ],
        "clearAllData": [
            "en": "Clear All Data",
            "ja": "データをすべて削除",
            "zh-TW": "清除所有資料",
            "zh-CN": "清除所有数据"
        ],
        "clearAllDataAlert": [
            "en": "Clear All Data?",
            "ja": "データをすべて削除しますか？",
            "zh-TW": "清除所有資料？",
            "zh-CN": "清除所有数据？"
        ],
        "clearAllDataMessage": [
            "en": "This removes keywords, feed items, saved pages, custom URLs, avatars, hidden items, wallpaper, and source order from this device.",
            "ja": "キーワード、フィードアイテム、保存ページ、カスタムURL、アバター、非表示アイテム、壁紙、ソース順序がこのデバイスから削除されます。",
            "zh-TW": "將從此裝置移除關鍵字、動態項目、已儲存頁面、自訂網址、頭像、隱藏項目、壁紙及來源順序。",
            "zh-CN": "将从此设备移除关键词、动态项目、已保存页面、自定义网址、头像、隐藏项目、壁纸及来源顺序。"
        ],

        // MARK: - OshiView
        "oshiListTitle": [
            "en": "My Oshi ✨",
            "ja": "推しリスト ✨",
            "zh-TW": "推清單 ✨",
            "zh-CN": "推清单 ✨"
        ],
        "oshiTrackingCount": [
            "en": "%d tracked",
            "ja": "%d人の推しを追跡中",
            "zh-TW": "追蹤中 %d 個",
            "zh-CN": "追踪中 %d 个"
        ],
        "tapToAddToCanvas": [
            "en": "Tap an image below to add it.",
            "ja": "下の画像をタップして追加",
            "zh-TW": "點一下下方圖片即可加入。",
            "zh-CN": "点击下方图片即可添加。"
        ],

        // MARK: - AvatarEditorView
        "saveAvatar": [
            "en": "💾 Save",
            "ja": "💾 保存",
            "zh-TW": "💾 儲存",
            "zh-CN": "💾 保存"
        ],
        "setAsWallpaper": [
            "en": "🌸 Set Wallpaper",
            "ja": "🌸 壁紙にする",
            "zh-TW": "🌸 設為壁紙",
            "zh-CN": "🌸 设为壁纸"
        ],
        "noStickersFound": [
            "en": "No stickers found",
            "ja": "イラストが見つかりません",
            "zh-TW": "找不到貼紙",
            "zh-CN": "找不到贴纸"
        ],
        "layerForward": [
            "en": "↑Fwd",
            "ja": "↑前",
            "zh-TW": "↑上移",
            "zh-CN": "↑上移"
        ],
        "layerBack": [
            "en": "↓Back",
            "ja": "↓後",
            "zh-TW": "↓下移",
            "zh-CN": "↓下移"
        ],

        // MARK: - SavedView
        "savedSelectArticle": [
            "en": "Select a saved article",
            "ja": "保存した記事を選択してください",
            "zh-TW": "請選擇已儲存的文章",
            "zh-CN": "请选择已保存的文章"
        ],
        "savedEmptyTitle": [
            "en": "No Saved Articles",
            "ja": "ブックマークがありません",
            "zh-TW": "尚無已儲存的文章",
            "zh-CN": "暂无已保存的文章"
        ],
        "savedEmptyBody": [
            "en": "Save feed articles to read here offline.",
            "ja": "フィードの記事を保存すると、ここでオフラインでも読めます。",
            "zh-TW": "儲存動態文章，即可在此離線閱讀。",
            "zh-CN": "保存动态文章，即可在此离线阅读。"
        ],

        // MARK: - FeedView / SearchView empty states
        "feedSelectArticle": [
            "en": "Select an article from your feed",
            "ja": "フィードから記事を選択してください",
            "zh-TW": "請從動態選擇文章",
            "zh-CN": "请从动态选择文章"
        ],
        "feedLoadMoreFmt": [
            "en": "Load more (%d remaining)",
            "ja": "もっと見る（残り%d件）",
            "zh-TW": "載入更多（還有 %d 則）",
            "zh-CN": "加载更多（还有 %d 条）"
        ],
        "addCustomFeed": [
            "en": "Add Custom RSS/Web Feed",
            "ja": "カスタムRSS/Webフィードを追加",
            "zh-TW": "新增自訂 RSS / 網頁來源",
            "zh-CN": "添加自定义 RSS / 网页来源"
        ],
        "feedTitlePlaceholder": [
            "en": "Feed/Webpage Title…",
            "ja": "フィード/ページタイトル…",
            "zh-TW": "來源/網頁標題…",
            "zh-CN": "来源/网页标题…"
        ],
        "urlPlaceholder": [
            "en": "https://…",
            "ja": "https://…",
            "zh-TW": "https://…",
            "zh-CN": "https://…"
        ],
        "reorderSources": [
            "en": "Reorder Sources",
            "ja": "ソースを並び替え",
            "zh-TW": "調整來源順序",
            "zh-CN": "调整来源顺序"
        ],
        "refresh": [
            "en": "Refresh",
            "ja": "更新",
            "zh-TW": "重新整理",
            "zh-CN": "刷新"
        ],
        "close": [
            "en": "Close",
            "ja": "閉じる",
            "zh-TW": "關閉",
            "zh-CN": "关闭"
        ],
        "translate": [
            "en": "Translate",
            "ja": "翻訳",
            "zh-TW": "翻譯",
            "zh-CN": "翻译"
        ],
        "selectImages": [
            "en": "Select Images",
            "ja": "画像を選択",
            "zh-TW": "選取圖片",
            "zh-CN": "选择图片"
        ],
        "selectMultipleImages": [
            "en": "Select Multiple Images",
            "ja": "複数の画像を選択",
            "zh-TW": "選取多張圖片",
            "zh-CN": "选择多张图片"
        ],
        "saveAllImages": [
            "en": "Save All Images",
            "ja": "すべての画像を保存",
            "zh-TW": "儲存所有圖片",
            "zh-CN": "保存所有图片"
        ],
        "imageNoLargeImages": [
            "en": "No large images found on this page.",
            "ja": "このページに大きな画像が見つかりませんでした。",
            "zh-TW": "此頁面沒有找到大圖。",
            "zh-CN": "此页面没有找到大图。"
        ],
        "back": [
            "en": "Back",
            "ja": "戻る",
            "zh-TW": "返回",
            "zh-CN": "返回"
        ],
        "deleteProfile": [
            "en": "Delete Profile",
            "ja": "プロフィールを削除",
            "zh-TW": "刪除個人檔案",
            "zh-CN": "删除个人资料"
        ],
        "removeAliasFmt": [
            "en": "Remove alias %@",
            "ja": "別名「%@」を削除",
            "zh-TW": "移除別名「%@」",
            "zh-CN": "移除别名“%@”"
        ],
        "noCustomUrlsAdded": [
            "en": "No custom URLs added yet",
            "ja": "カスタムURLが登録されていません",
            "zh-TW": "尚未新增自訂網址",
            "zh-CN": "尚未添加自定义网址"
        ],
        "searchSelectArticle": [
            "en": "Select a search result to read",
            "ja": "検索リンクから記事を選択してください",
            "zh-TW": "請選擇要閱讀的搜尋結果",
            "zh-CN": "请选择要阅读的搜索结果"
        ],
        "exportBackup": [
            "en": "Export Local Backup",
            "ja": "ローカルバックアップを書き出す",
            "zh-TW": "匯出本機備份",
            "zh-CN": "导出本地备份"
        ],
        "exportDiagnostics": [
            "en": "Export Diagnostics",
            "ja": "診断データを書き出す",
            "zh-TW": "匯出診斷資料",
            "zh-CN": "导出诊断数据"
        ],
        "exportOPML": [
            "en": "Export as OPML",
            "ja": "OPMLとして書き出す",
            "zh-TW": "匯出為 OPML",
            "zh-CN": "导出为 OPML"
        ],
        "importBackup": [
            "en": "Import Local Backup",
            "ja": "ローカルバックアップを読み込む",
            "zh-TW": "匯入本機備份",
            "zh-CN": "导入本地备份"
        ],
        "exportEncryptedBackup": [
            "en": "Export Encrypted Backup",
            "ja": "暗号化バックアップを書き出す",
            "zh-TW": "匯出加密備份",
            "zh-CN": "导出加密备份"
        ],
        "importEncryptedBackup": [
            "en": "Import Encrypted Backup",
            "ja": "暗号化バックアップを読み込む",
            "zh-TW": "匯入加密備份",
            "zh-CN": "导入加密备份"
        ],
        "encryptedBackupTitle": [
            "en": "Encrypted Backup",
            "ja": "暗号化バックアップ",
            "zh-TW": "加密備份",
            "zh-CN": "加密备份"
        ],
        "unlockBackup": [
            "en": "Unlock Backup",
            "ja": "バックアップのロックを解除",
            "zh-TW": "解鎖備份",
            "zh-CN": "解锁备份"
        ],
        "password": [
            "en": "Password",
            "ja": "パスワード",
            "zh-TW": "密碼",
            "zh-CN": "密码"
        ],
        "confirmPassword": [
            "en": "Confirm password",
            "ja": "パスワードを確認",
            "zh-TW": "確認密碼",
            "zh-CN": "确认密码"
        ],
        "encryptedBackupExportPasswordHint": [
            "en": "Use at least 12 characters. The password is never stored.",
            "ja": "12文字以上を使用してください。パスワードは保存されません。",
            "zh-TW": "請使用至少 12 個字元。密碼不會被儲存。",
            "zh-CN": "请使用至少 12 个字符。密码不会被保存。"
        ],
        "encryptedBackupImportPasswordHint": [
            "en": "Enter the password used when this encrypted backup was exported.",
            "ja": "この暗号化バックアップを書き出したときに使用したパスワードを入力してください。",
            "zh-TW": "請輸入匯出此加密備份時使用的密碼。",
            "zh-CN": "请输入导出此加密备份时使用的密码。"
        ],
        "passwordsDoNotMatch": [
            "en": "Passwords do not match.",
            "ja": "パスワードが一致しません。",
            "zh-TW": "密碼不一致。",
            "zh-CN": "密码不一致。"
        ],
        "encryptedBackupInvalidPassword": [
            "en": "Password must be between 12 and 256 characters.",
            "ja": "パスワードは12文字以上256文字以下にしてください。",
            "zh-TW": "密碼長度必須介於 12 到 256 個字元。",
            "zh-CN": "密码长度必须介于 12 到 256 个字符。"
        ],
        "encryptedBackupInvalidEnvelope": [
            "en": "This is not a valid OshiReader encrypted backup.",
            "ja": "有効なOshiReader暗号化バックアップではありません。",
            "zh-TW": "這不是有效的 OshiReader 加密備份。",
            "zh-CN": "这不是有效的 OshiReader 加密备份。"
        ],
        "encryptedBackupUnsupportedVersion": [
            "en": "This encrypted backup version is not supported.",
            "ja": "この暗号化バックアップのバージョンには対応していません。",
            "zh-TW": "不支援此加密備份版本。",
            "zh-CN": "不支持此加密备份版本。"
        ],
        "encryptedBackupAuthenticationFailed": [
            "en": "The password is incorrect or the backup was corrupted.",
            "ja": "パスワードが正しくないか、バックアップが破損しています。",
            "zh-TW": "密碼不正確，或備份已損毀。",
            "zh-CN": "密码不正确，或备份已损坏。"
        ],
        "encryptedBackupKeyDerivationFailed": [
            "en": "The encrypted backup key could not be derived.",
            "ja": "暗号化バックアップキーを生成できませんでした。",
            "zh-TW": "無法產生加密備份金鑰。",
            "zh-CN": "无法生成加密备份密钥。"
        ],
        "encryptedBackupPayloadTooLarge": [
            "en": "The encrypted backup file is too large.",
            "ja": "暗号化バックアップファイルが大きすぎます。",
            "zh-TW": "加密備份檔案太大。",
            "zh-CN": "加密备份文件太大。"
        ],
        "backupImported": [
            "en": "Backup restored successfully.",
            "ja": "バックアップを復元しました。",
            "zh-TW": "備份已成功還原。",
            "zh-CN": "备份已成功恢复。"
        ],
        "backupStatus": [
            "en": "Backup",
            "ja": "バックアップ",
            "zh-TW": "備份",
            "zh-CN": "备份"
        ],
        "backupFileTooLarge": [
            "en": "Backup file is too large.",
            "ja": "バックアップファイルが大きすぎます。",
            "zh-TW": "備份檔案太大。",
            "zh-CN": "备份文件太大。"
        ],
        "diagnosticsExportFailed": [
            "en": "Couldn't export diagnostics.",
            "ja": "診断データを書き出せませんでした。",
            "zh-TW": "無法匯出診斷資料。",
            "zh-CN": "无法导出诊断数据。"
        ],
        "backupTooManyPlatforms": [
            "en": "Backup contains too many platforms.",
            "ja": "バックアップ内のプラットフォーム数が多すぎます。",
            "zh-TW": "備份包含太多平台。",
            "zh-CN": "备份包含太多平台。"
        ],
        "backupTooMuchData": [
            "en": "Backup contains too much data.",
            "ja": "バックアップ内のデータ量が多すぎます。",
            "zh-TW": "備份包含太多資料。",
            "zh-CN": "备份包含太多数据。"
        ],
        "backupInvalidRestoreManifest": [
            "en": "Invalid restore manifest.",
            "ja": "復元マニフェストが無効です。",
            "zh-TW": "還原清單無效。",
            "zh-CN": "恢复清单无效。"
        ],
        "backupInvalidRestoreStagingPath": [
            "en": "Invalid restore staging path.",
            "ja": "復元用ステージングパスが無効です。",
            "zh-TW": "還原暫存路徑無效。",
            "zh-CN": "恢复暂存路径无效。"
        ],
        "backupRestoreStagingIncomplete": [
            "en": "Restore staging data is incomplete.",
            "ja": "復元用ステージングデータが不完全です。",
            "zh-TW": "還原暫存資料不完整。",
            "zh-CN": "恢复暂存数据不完整。"
        ],
        "searchSavedUrls": [
            "en": "Saved URLs",
            "ja": "保存済みURL",
            "zh-TW": "已儲存的網址",
            "zh-CN": "已保存的网址"
        ],
        "searchEnterKeyword": [
            "en": "Enter keyword",
            "ja": "キーワードを入力",
            "zh-TW": "輸入關鍵字",
            "zh-CN": "输入关键词"
        ],
        "searchEmptyKeywordBody": [
            "en": "Type a keyword or choose one of your saved keywords above.",
            "ja": "キーワードを入力するか、上の保存済みキーワードを選択してください。",
            "zh-TW": "請輸入關鍵字，或選擇上方已儲存的關鍵字。",
            "zh-CN": "请输入关键词，或选择上方已保存的关键词。"
        ],
        "searchAddKeywordHint": [
            "en": "Add watch keywords in Settings, or type a keyword here.",
            "ja": "設定で追跡キーワードを追加するか、ここでキーワードを入力してください。",
            "zh-TW": "請在設定中新增追蹤關鍵字，或在此輸入關鍵字。",
            "zh-CN": "请在设置中添加追踪关键词，或在此输入关键词。"
        ],
        "searchGroupNews": [
            "en": "News",
            "ja": "ニュース",
            "zh-TW": "新聞",
            "zh-CN": "新闻"
        ],
        "searchGroupEntertainment": [
            "en": "Entertainment",
            "ja": "エンタメ",
            "zh-TW": "娛樂",
            "zh-CN": "娱乐"
        ],
        "searchGroupMagazines": [
            "en": "Magazines",
            "ja": "雑誌",
            "zh-TW": "雜誌",
            "zh-CN": "杂志"
        ],
        "searchGroupVideo": [
            "en": "Video",
            "ja": "動画",
            "zh-TW": "影片",
            "zh-CN": "视频"
        ],
        "searchGroupWriting": [
            "en": "Writing",
            "ja": "ライター",
            "zh-TW": "文章",
            "zh-CN": "文章"
        ],
        "searchGroupSocial": [
            "en": "Social",
            "ja": "SNS",
            "zh-TW": "社群",
            "zh-CN": "社交"
        ],
        "searchGroupCommunity": [
            "en": "Community",
            "ja": "コミュニティ",
            "zh-TW": "論壇",
            "zh-CN": "论坛"
        ],
        "searchGroupWeb": [
            "en": "Web",
            "ja": "ウェブ",
            "zh-TW": "網頁",
            "zh-CN": "网页"
        ],
        "searchGroupShopping": [
            "en": "Shopping",
            "ja": "ショッピング",
            "zh-TW": "購物",
            "zh-CN": "购物"
        ],
        "searchGroupCustom": [
            "en": "Custom",
            "ja": "カスタム",
            "zh-TW": "自訂",
            "zh-CN": "自定义"
        ],
        "openNotification": [
            "en": "Open",
            "ja": "開く",
            "zh-TW": "開啟",
            "zh-CN": "打开"
        ]
    ]

    func t(_ key: String) -> String {
        guard let item = translations[key] else { return key }
        return item[lang] ?? item["en"] ?? key
    }

    func tFormat(_ key: String, _ value: Int) -> String {
        t(key).replacingOccurrences(of: "%d", with: String(value))
    }

    func tFormat(_ key: String, _ value: String) -> String {
        t(key).replacingOccurrences(of: "%@", with: value)
    }

    func tSearchGroup(_ group: String) -> String {
        let key = "searchGroup\(group)"
        let result = t(key)
        return result == key ? group : result
    }
}
