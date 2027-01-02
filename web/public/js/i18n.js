import translations from "./translations.js";

export const LANGUAGES = { en: "English", ja: "日本語", "zh-TW": "繁體中文", "zh-CN": "简体中文" };
let language = "en";
export const currentLanguage = () => language;
export const setLanguage = (value) => { language = LANGUAGES[value] ? value : "en"; document.documentElement.lang = language; };
export function deviceLanguage() {
  for (const value of navigator.languages ?? []) {
    if (/^zh\b.*(TW|HK|MO|Hant)/i.test(value)) return "zh-TW";
    if (/^zh/i.test(value)) return "zh-CN";
    if (/^ja/i.test(value)) return "ja";
    if (/^en/i.test(value)) return "en";
  }
  return "en";
}

// What only the web app says. Everything else comes from the iOS app's table.
const names = (en, ja, tw, cn) => ({ en, ja, "zh-TW": tw, "zh-CN": cn });
const WEB = {
  kind_tv: names("TV", "テレビ", "電視", "电视"), kind_radio: names("Radio", "ラジオ", "廣播", "广播"), kind_live: names("Live", "ライブ", "演唱會", "演唱会"),
  kind_stream: names("Stream", "配信", "直播", "直播"), kind_release: names("Release", "リリース", "發行", "发行"), kind_event: names("Event", "イベント", "活動", "活动"),
  kind_ticketLottery: names("Lottery entry", "先行・抽選受付", "抽選登記", "抽选登记"), kind_ticketSale: names("General sale", "一般発売", "公開售票", "公开售票"),
  kind_ticketResult: names("Lottery results", "当落発表", "抽選結果", "抽选结果"), kind_ticketPayment: names("Payment due", "入金締切", "付款截止", "付款截止"), kind_other: names("Other", "その他", "其他", "其他"),
  status_applied: names("Applied", "応募中", "已登記", "已登记"), status_won: names("Won", "当選", "中選", "中签"), status_paid: names("Paid", "入金済み", "已付款", "已付款"), status_lost: names("Not selected", "落選", "未中選", "未中签"),
  allDay: names("All day", "終日", "整天", "全天"), today: names("Today", "今日", "今天", "今天"), tomorrow: names("Tomorrow", "明日", "明天", "明天"), deadline: names("Deadline", "締切", "截止", "截止"),
  birthdayFmt: names("%@'s birthday", "%@の誕生日", "%@的生日", "%@的生日"),
  welcomeBody: names("Add a keyword, such as a name or a group, and posts about it appear here.", "名前やグループなどのキーワードを登録すると、関連する投稿がここに表示されます。", "新增名字或團體等關鍵字，相關貼文就會顯示在這裡。", "添加名字或组合等关键词，相关帖子就会显示在这里。"),
  keywordExists: names("You already follow this keyword.", "このキーワードは登録済みです。", "已經在關注這個關鍵字。", "已经在关注这个关键词。"),
  keywordLimit: names("You can follow up to 200 keywords.", "キーワードは200件まで登録できます。", "最多可關注 200 個關鍵字。", "最多可关注 200 个关键词。"),
  aliasesHint: names("Other spellings, separated by commas (up to 5)", "別の表記をカンマ区切りで入力（5つまで）", "其他寫法，以逗號分隔（最多 5 個）", "其他写法，用逗号分隔（最多 5 个）"),
  notifyNew: names("Notify me about new posts", "新着を通知", "有新貼文時通知我", "有新帖子时通知我"),
  notificationsFooter: names("Alerts and reminders only arrive while OshiReader is open in a browser tab.", "通知とリマインダーは、OshiReaderをブラウザのタブで開いている間だけ届きます。", "只有在瀏覽器分頁開著 OshiReader 時才會收到通知與提醒。", "只有在浏览器标签页打开 OshiReader 时才会收到通知和提醒。"),
  notificationsBlocked: names("Blocked in your browser's settings", "ブラウザの設定でブロックされています", "已在瀏覽器設定中封鎖", "已在浏览器设置中屏蔽"),
  notificationsUnsupported: names("Not supported by this browser", "このブラウザでは利用できません", "此瀏覽器不支援", "此浏览器不支持"),
  reminderAtStart: names("At start time", "開始時刻", "開始時", "开始时"),
  refreshOffline: names("Can't reach the OshiReader server. Check that it is running.", "OshiReaderのサーバーに接続できません。起動しているか確認してください。", "無法連線到 OshiReader 伺服器。請確認它正在執行。", "无法连接 OshiReader 服务器。请确认它正在运行。"),
  refreshLimited: names("Too many refreshes. Try again in a few minutes.", "更新回数が多すぎます。数分後にもう一度お試しください。", "更新次數過多，請幾分鐘後再試。", "刷新次数过多，请几分钟后再试。"),
  refreshing: names("Refreshing… %d%", "更新中… %d%", "更新中… %d%", "刷新中… %d%"),
  ameblo: names("Ameblo blogs", "アメーバブログ", "Ameblo 部落格", "Ameblo 博客"),
  amebloHint: names("With blogs added here, only they are read for Ameblo.", "ブログを登録すると、Amebloはそのブログだけを読み込みます。", "新增部落格後，Ameblo 只會讀取這些部落格。", "添加博客后，Ameblo 只会读取这些博客。"),
  customLinks: names("Custom links", "カスタムリンク", "自訂連結", "自定义链接"),
  backupInvalid: names("This is not an OshiReader backup file.", "OshiReaderのバックアップファイルではありません。", "這不是 OshiReader 備份檔案。", "这不是 OshiReader 备份文件。"),
  backupNewer: names("This backup was made by a newer version of OshiReader.", "このバックアップは新しいバージョンのOshiReaderで作成されています。", "此備份由較新版本的 OshiReader 建立。", "此备份由较新版本的 OshiReader 创建。"),
  importReplaces: names("Importing replaces everything in this browser.", "読み込むと、このブラウザのデータはすべて置き換えられます。", "匯入會取代此瀏覽器中的所有資料。", "导入会替换此浏览器中的所有数据。"),
  backupFooter: names("Backups also open in the iPhone app, and its unencrypted backups open here.", "バックアップはiPhoneアプリでも開けます。アプリの暗号化なしのバックアップもここで開けます。", "備份也可在 iPhone App 開啟，App 的未加密備份也可在這裡開啟。", "备份也可在 iPhone App 打开，App 的未加密备份也可在这里打开。"),
  clearMessage: names("This removes your keywords, posts, schedule and spending from this browser. It can't be undone.", "このブラウザからキーワード、投稿、スケジュール、支出を削除します。元に戻せません。", "這會從此瀏覽器移除關鍵字、貼文、行程與支出，且無法復原。", "这会从此浏览器移除关键词、帖子、日程和支出，且无法撤销。"),
  privacyBody: names("Your keywords, posts, schedule and spending are kept in this browser. To find posts, keywords are sent to the OshiReader server, which passes them to the sources you turned on and stores nothing. Images load directly from their own sites.", "キーワード、投稿、スケジュール、支出はこのブラウザに保存されます。投稿を探すため、キーワードはOshiReaderのサーバーを経由して有効なソースに送信されますが、サーバーには保存されません。画像は各サイトから直接読み込まれます。", "關鍵字、貼文、行程與支出都保存在此瀏覽器中。為了搜尋貼文，關鍵字會經由 OshiReader 伺服器傳送給已啟用的來源，伺服器不會儲存任何資料。圖片會直接從各網站載入。", "关键词、帖子、日程和支出都保存在此浏览器中。为了搜索帖子，关键词会经由 OshiReader 服务器发送给已启用的来源，服务器不会存储任何数据。图片会直接从各网站加载。"),
  privacy: names("Privacy", "プライバシー", "隱私權", "隐私"),
  storageFailed: names("Your browser couldn't save your changes. It may be out of space or in private mode.", "ブラウザに変更を保存できませんでした。空き容量不足か、プライベートモードの可能性があります。", "瀏覽器無法儲存變更，可能是空間不足或處於私密模式。", "浏览器无法保存更改，可能是空间不足或处于隐私模式。"),
  noArticleText: names("The full text can't be shown here.", "ここでは本文を表示できません。", "無法在此顯示全文。", "无法在此显示全文。"),
  removeEvent: names("Remove from schedule", "スケジュールから削除", "從行程移除", "从日程移除"),
  editEvent: names("Edit event", "予定を編集", "編輯行程", "编辑日程"),
  invalidAmount: names("Enter an amount in yen.", "金額を円で入力してください。", "請輸入日圓金額。", "请输入日元金额。"),
  copied: names("Link copied", "リンクをコピーしました", "已複製連結", "已复制链接"),
  endTime: names("Ends (optional)", "終了（任意）", "結束（選填）", "结束（可选）"),
  fontNormal: names("Normal", "標準", "標準", "标准"), fontPlayful: names("Playful", "ポップ", "活潑", "活泼"), fontSerif: names("Serif", "明朝", "襯線", "衬线"),
  noneWord: names("None", "なし", "無", "无"),
  failure_timeout: names("timed out", "タイムアウト", "逾時", "超时"), failure_networkUnavailable: names("unreachable", "接続不可", "無法連線", "无法连接"), failure_authenticationRequired: names("access refused", "アクセス拒否", "拒絕存取", "拒绝访问"),
  failure_rateLimited: names("too many requests", "リクエスト過多", "請求過多", "请求过多"), failure_httpFailure: names("site error", "サイトのエラー", "網站錯誤", "网站错误"), failure_blockedAddress: names("address not allowed", "許可されていないアドレス", "不允許的位址", "不允许的地址"),
  failure_invalidResponse: names("unreadable answer", "応答を読み取れません", "無法讀取回應", "无法读取响应"), failure_invalidPayload: names("unreadable answer", "応答を読み取れません", "無法讀取回應", "无法读取响应"),
};

export function t(key, value) {
  const entry = WEB[key] ?? translations[key], text = entry?.[language] ?? entry?.en ?? key;
  if (value == null) return text;
  return typeof value === "object" ? text.replace(/\{(\w+)\}/g, (whole, name) => value[name] ?? whole) : text.replace(/%[d@]/, () => String(value));
}

// MARK: dates and amounts

const formatters = new Map();
// Gregorian even where the browser's own calendar isn't, like the stored days.
const format = (time, options) => {
  const key = language + JSON.stringify(options);
  if (!formatters.has(key)) formatters.set(key, new Intl.DateTimeFormat(language, { calendar: "gregory", ...options }));
  return formatters.get(key).format(time);
};
const asDate = ({ year, month, day }) => new Date(year, month - 1, day);
export const formatTime = (time) => format(time, { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
export const formatDateTime = (time) => format(time, { year: "numeric", month: "short", day: "numeric", hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
export const formatDay = (day) => format(asDate(day), { month: "numeric", day: "numeric", weekday: "short" });
export const formatLongDay = (day) => format(asDate(day), { year: "numeric", month: "short", day: "numeric" });
export const formatMonth = (day) => format(asDate(day), { year: "numeric", month: "long" });
export const formatMonthDay = (day) => format(asDate(day), { month: "numeric", day: "numeric" });
export const formatYen = (amount) => `¥${amount.toLocaleString("en-US")}`;
export function formatRelative(time, now = Date.now()) {
  const seconds = Math.round((time - now) / 1000), size = Math.abs(seconds);
  const [unit, length] = size < 3600 ? ["minute", 60] : size < 86400 ? ["hour", 3600] : size < 30 * 86400 ? ["day", 86400] : size < 365 * 86400 ? ["month", 30 * 86400] : ["year", 365 * 86400];
  return new Intl.RelativeTimeFormat(language, { style: "short", numeric: "auto" }).format(size < 60 ? 0 : Math.trunc(seconds / length), unit);
}
