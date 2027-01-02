// What each tab shows. These only read `state` and `view`; app.js acts on the
// `data-action` of whatever is clicked.
import { ALL_PLATFORM_IDS, PLATFORMS, feedKey, fnv1a, normalizePlatform, parseDate, plainText, platformOf, queryFeed } from "./core.js";
import { EXPENSE_CATEGORIES } from "./backup.js";
import { TICKET_STATUSES, daysBetween, daysLeft, eventDay, isAttendable, isBirthday, isForPlans, isTicketKind, isUpcoming, lastDay, listedDay, localDay, remindsOf, supportDay, ticketStep } from "./schedule.js";
import { LANGUAGES, formatDateTime, formatDay, formatMonth, formatMonthDay, formatRelative, formatTime, formatYen, t } from "./i18n.js";
import { allEvents, hiddenKeys, isSaved, oshiKeywords, state } from "./store.js";
import { notificationState, progress } from "./refresh.js";
import searchLinks from "./search-links.js";
import { chip, empty, html, icon, iconButton, options, safeURL } from "./ui.js";

export const TABS = [["feed", "feed", "tabFeed"], ["schedule", "calendar", "tabSchedule"], ["search", "search", "tabSearch"], ["saved", "bookmark", "tabSaved"], ["oshi", "heart", "tabOshi"]];
const PAGE = 40;

/** What is on screen right now; never saved. */
export const view = {
  tab: "feed", article: null, articleText: null, feedKeyword: null, feedPlatform: null, feedCount: PAGE,
  scheduleScope: "all", searchText: "", searchGroup: "News", oshiMode: "oshi", month: { year: localDay().year, month: localDay().month }, eventsPast: false,
};
export const showMore = () => { view.feedCount += PAGE; };
export const resetCount = () => { view.feedCount = PAGE; };

// MARK: shared pieces

const ACCENTS = ["#af52de", "#007aff", "#ff2d55", "#ff9500", "#30b0c7", "#5856d6", "#34c759", "#ff3b30", "#a2845e", "#32ade6", "#00c7be", "#ffcc00", "#8c3359", "#59732f", "#334d80"];
export const accent = (keyword) => ACCENTS[Number(fnv1a(keyword) % BigInt(ACCENTS.length))];
const dot = (keyword) => html`<i class="dot" style="background:${accent(keyword)}"></i>`;
const platformInfo = (raw) => platformOf(raw) ?? { id: raw, name: raw, icon: "🌐", accent: null };
const tint = (platform) => (platform.accent ? html` style="--tint:${platform.accent}"` : "");
const badge = (raw) => { const platform = platformInfo(raw); return html`<span class="badge"${tint(platform)}><b aria-hidden="true">${platform.icon}</b>${platform.name}</span>`; };
const keywordTag = (keyword) => keyword && html`<span class="tag">${dot(keyword)}${keyword}</span>`;
export const orderedPlatforms = () => {
  const rank = new Map((state.sourcesOrder ?? []).map((id, index) => [id, index]));
  return [...PLATFORMS].sort((a, b) => (rank.get(a.id) ?? 999) - (rank.get(b.id) ?? 999));
};
const avatar = (keyword) => {
  const image = state.phoneOnly.oshi_avatars?.[keyword];
  return html`<span class="avatar" style="--tint:${accent(keyword)}">${[...keyword][0]}${/^https:/.test(image ?? "") && html`<img src="${image}" alt="" loading="lazy">`}</span>`;
};
const keywordChips = (action, selected) => html`<div class="chips">${chip(action, "", t("all"), !selected)}${state.terms.map((term) => chip(action, term.keyword, term.keyword, selected === term.keyword, dot(term.keyword)))}</div>`;
const header = (title, actions = "") => html`<header class="page-head"><h1>${title}</h1><div class="actions">${actions}<span class="only-narrow">${iconButton("settings", "gear", t("tabSettings"))}</span></div></header>`;

// MARK: feed

const feedOptions = (extra) => ({ items: state.feed, terms: state.terms, subscribed: state.subscribed, hidden: hiddenKeys(), hideOldThreads: state.settings.hideOldThreads, days: state.settings.days, ...extra });
export function feedItems() {
  const items = queryFeed(feedOptions({ keyword: view.feedKeyword }));
  return view.feedPlatform ? items.filter((item) => normalizePlatform(item.platform) === view.feedPlatform) : items;
}

const row = (item) => {
  const platform = platformInfo(item.platform), time = parseDate(item.published_at), saved = isSaved(item), isOpen = view.article && feedKey(view.article) === feedKey(item);
  return html`<li class="card"${tint(platform)}${isOpen ? html` aria-current="true"` : ""}>
    <div class="card-head">${badge(item.platform)}${keywordTag(item.watch_term_keyword)}<span class="grow"></span>${iconButton("save-post", "bookmark", saved ? t("unsave") : t("save"), { id: feedKey(item), filled: saved })}${iconButton("post-menu", "more", t("oshiMoreActions"), { id: feedKey(item) })}</div>
    <a class="card-main" href="${safeURL(item.url)}" target="_blank" rel="noopener noreferrer" data-action="open-post" data-id="${feedKey(item)}">
      <span class="card-text"><span class="card-title">${item.title || plainText(item.content_text) || item.url}</span><small>${item.author && html`${item.author} · `}${time && html`<time datetime="${item.published_at}">${formatRelative(time)}</time>`}</small></span>
      ${item.thumbnail_url && html`<img src="${safeURL(item.thumbnail_url)}" alt="" loading="lazy" referrerpolicy="no-referrer">`}
    </a></li>`;
};

function refreshStatus() {
  if (progress.isRunning) return t("refreshing", Math.round((progress.done / Math.max(progress.total, 1)) * 100));
  if (progress.isLimited) return t("refreshLimited");
  if (progress.isOffline) return t("refreshOffline");
  const { refreshedAt, added, incomplete } = state.sync;
  if (!refreshedAt) return t("refreshStatusNever");
  const key = added ? (incomplete ? "refreshStatusUpdatedNewIncomplete" : "refreshStatusUpdatedNew") : incomplete ? "refreshStatusCheckedIncomplete" : "refreshStatusCheckedCurrent";
  return t(key, { time: formatTime(refreshedAt), count: added });
}
const PERIODS = [[3, "days3"], [30, "month1"], [90, "months3"], [180, "months6"], [0, "allTime"]];

function feedView() {
  const head = html`${header(t("tabFeed"), html`<button type="button" class="icon-button${progress.isRunning ? " spinning" : ""}" data-action="refresh" title="${t("refresh")}" aria-label="${t("refresh")}">${icon("refresh")}</button>${iconButton("add-term", "plus", t("addKeyword"))}`)}<p class="status" role="status">${refreshStatus()}</p>`;
  if (!state.terms.length && !state.customUrls.length) return html`${head}${empty("🌸", t("oshiEmpty"), t("welcomeBody"), html`<button type="button" class="button primary" data-action="add-term">${icon("plus")}${t("addKeyword")}</button>`)}`;
  const items = feedItems(), isFiltered = view.feedKeyword || view.feedPlatform || state.settings.days !== 30;
  const present = new Set(state.feed.map((item) => normalizePlatform(item.platform)));
  const filters = html`${state.terms.length > 1 && keywordChips("feed-keyword", view.feedKeyword)}
    <div class="filters"><select data-change="feed-platform" aria-label="${t("sourceSelection")}">${options([["", t("allSources")], ...orderedPlatforms().filter(({ id }) => present.has(id) && state.subscribed.includes(id)).map(({ id, name, icon: mark }) => [id, `${mark} ${name}`])], view.feedPlatform ?? "")}</select>
    <select data-change="feed-days" aria-label="${t("period")}">${options(PERIODS.map(([days, key]) => [days, t(key)]), state.settings.days)}</select></div>`;
  const catchUp = progress.newMatches > 0 && html`<button type="button" class="catch-up" data-action="catch-up">${t("catchUpSummaryFmt", progress.newMatches)}<b>${t("viewFeed")}</b></button>`;
  const list = items.length ? html`<ul class="cards">${items.slice(0, view.feedCount).map(row)}</ul>${items.length > view.feedCount && html`<button type="button" class="button wide" data-action="feed-more">${t("feedLoadMoreFmt", items.length - view.feedCount)}</button>`}`
    : progress.isRunning ? html`<div class="empty"><div class="spinner"></div></div>`
    : state.feed.length && isFiltered ? empty("🔎", t("feedFilteredEmpty"), t("feedFilteredEmptyBody"), html`<button type="button" class="button" data-action="clear-filters">${t("clearFilters")}</button>`)
    : empty("📭", t("feedEmpty"), t("welcomeBody"));
  return html`${head}${filters}${catchUp}${list}`;
}

// MARK: saved

const savedItem = (page) => state.feed.find((item) => item.id === page.id) ?? { ...page, content_text: null, author: null, thumbnail_url: null, media_type: "article", published_at: page.saved_at, watch_term_keyword: "" };
export const savedItems = () => [...state.saved].sort((a, b) => (a.saved_at < b.saved_at ? 1 : -1)).map(savedItem);
const savedView = () => html`${header(t("tabSaved"))}${state.saved.length ? html`<ul class="cards">${savedItems().map(row)}</ul>` : empty("🔖", t("savedEmptyTitle"), t("savedEmptyBody"))}`;

// MARK: search

function searchView() {
  const groups = [...new Set(searchLinks.map((link) => link.group))];
  const query = view.searchText.trim(), links = searchLinks.filter((link) => link.group === view.searchGroup);
  return html`${header(t("tabSearch"))}
    <div class="search-box">${icon("search")}<input type="search" id="search-text" data-input="search-text" value="${view.searchText}" placeholder="${t("searchEnterKeyword")}" aria-label="${t("searchEnterKeyword")}" autocomplete="off"></div>
    ${state.terms.length > 0 && html`<div class="chips">${state.terms.map((term) => chip("search-keyword", term.keyword, term.keyword, query === term.keyword, dot(term.keyword)))}</div>`}
    <div class="chips">${groups.map((group) => chip("search-group", group, t(`searchGroup${group}`), group === view.searchGroup))}</div>
    ${query ? html`<ul class="links">${links.map((link) => html`<li><a href="${link.url.replace("{q}", encodeURIComponent(query))}" target="_blank" rel="noopener noreferrer"${tint(platformInfo(link.platform))}><b class="link-mark" aria-hidden="true">${platformInfo(link.platform).icon}</b><span>${link.label}<small>${link.domain}</small></span>${icon("open")}</a></li>`)}</ul>` : empty("🔎", t("searchEnterKeyword"), t(state.terms.length ? "searchEmptyKeywordBody" : "searchAddKeywordHint"))}`;
}

// MARK: schedule

const dayLabel = (day) => { const distance = daysBetween(localDay(), day); return distance === 0 ? `${t("today")} ${formatDay(day)}` : distance === 1 ? `${t("tomorrow")} ${formatDay(day)}` : formatDay(day); };
function eventSpan(event) {
  const first = event.opensAt == null ? eventDay(event) : eventDay({ ...event, date: event.opensAt }), last = event.opensAt == null ? lastDay(event) : eventDay(event);
  return daysBetween(first, last) > 0 ? `${formatMonthDay(first)} – ${formatMonthDay(last)}` : null;
}
const ticketLine = (event) => { const step = ticketStep(event); return event.ticketStatus && html`<span class="tag">🎫 ${t(`status_${event.ticketStatus}`)}${step && ` · ${t(step.kind === "ticketResult" ? "oshiResultDay" : "oshiPaymentDay")} ${formatMonthDay(step.day)}`}</span>`; };

function eventRow(event, showsDays = false) {
  const bell = remindsOf(event, state.terms, state.settings.reminderMinutes), left = daysLeft(event);
  const title = html`<strong>${event.title}</strong><small>${[t(`kind_${event.kind}`), event.isDeadline && t("deadline"), eventSpan(event), event.venue].filter(Boolean).join(" · ")}</small>${ticketLine(event)}`;
  return html`<li class="event" style="--tint:${event.keyword ? accent(event.keyword) : "var(--primary)"}">
    <span class="event-time">${showsDays ? html`${formatMonthDay(eventDay(event))}<small>${!isUpcoming(event) ? "" : left <= 0 ? t("oshiToday") : left === 1 ? t("oshiOneDayLeft") : t("oshiDaysLeftFmt", left)}</small>` : event.isAllDay ? t("allDay") : formatTime(event.date)}</span>
    <button type="button" class="event-main" data-action="open-event" data-id="${event.id}">${event.keyword && html`<small class="event-keyword">${event.keyword}</small>`}${title}</button>
    ${!isBirthday(event) && html`${!showsDays && iconButton("event-bell", bell ? "bell" : "bellOff", t(bell ? "scheduleReminderOff" : "scheduleReminderOn"), { id: event.id, filled: bell, pressed: Boolean(bell) })}${iconButton("event-menu", "more", t("oshiMoreActions"), { id: event.id })}`}</li>`;
}

function scheduleView() {
  const scope = view.scheduleScope;
  const events = allEvents().filter((event) => isUpcoming(event) && (scope === "all" || (scope === "tickets" ? isTicketKind(event.kind) || ticketStep(event) : event.keyword === scope.slice(8))));
  const days = new Map();
  for (const event of events) { const day = listedDay(event), key = daysBetween({ year: 2000, month: 1, day: 1 }, day); days.set(key, { day, rows: [...(days.get(key)?.rows ?? []), event] }); }
  return html`${header(t("tabSchedule"), iconButton("add-event", "plus", t("scheduleAdd")))}
    <div class="chips">${chip("schedule-scope", "all", t("all"), scope === "all")}${chip("schedule-scope", "tickets", t("scheduleTickets"), scope === "tickets", "🎫 ")}${state.terms.map((term) => chip("schedule-scope", `keyword:${term.keyword}`, term.keyword, scope === `keyword:${term.keyword}`, dot(term.keyword)))}</div>
    ${events.length ? html`${[...days].sort(([a], [b]) => a - b).map(([, { day, rows }]) => html`<section><h2 class="day">${dayLabel(day)}</h2><ul class="events">${rows.map((event) => eventRow(event))}</ul></section>`)}<p class="note">${t("scheduleFooter")}</p>` : empty("🗓️", t("scheduleEmpty"), t("scheduleEmptyBody"))}`;
}

// MARK: my oshi

const sum = (rows) => rows.reduce((total, row) => total + row.amount, 0);
const inMonth = (month) => (row) => row.day.year === month.year && row.day.month === month.month;

function oshiCards() {
  if (!state.terms.length) return empty("💖", t("oshiEmpty"), t("welcomeBody"), html`<button type="button" class="button primary" data-action="add-term">${icon("plus")}${t("addKeyword")}</button>`);
  const events = allEvents().filter(isUpcomingPlan), month = inMonth(localDay());
  return html`<ul class="oshi-grid">${oshiKeywords().map((keyword) => {
    const days = supportDay(state.log.dates[keyword]), next = events.find((event) => event.keyword === keyword), spent = sum(state.log.expenses.filter((row) => row.keyword === keyword && month(row)));
    return html`<li class="oshi" style="--tint:${accent(keyword)}"><div class="oshi-head">${avatar(keyword)}<div><h2>${keyword}</h2><small>${t("oshiTrackingCount", state.feed.filter((item) => item.watch_term_keyword === keyword).length)}</small></div></div>
      <button type="button" class="text-button" data-action="edit-dates" data-id="${keyword}">${days ? t("oshiSupportDayFmt", days) : t("oshiSetDates")}</button>
      <dl><dt>${t("oshiNextUp")}</dt><dd>${next ? html`${formatMonthDay(listedDay(next))} ${next.title}` : t("oshiNoNextUp")}</dd><dt>${t("oshiSpentThisMonth")}</dt><dd>${formatYen(spent)}</dd></dl>
      <button type="button" class="button" data-action="oshi-feed" data-id="${keyword}">${t("viewFeed")}</button></li>`;
  })}</ul>`;
}
const isUpcomingPlan = (event) => isForPlans(event) && isUpcoming(event);

function oshiLog() {
  const rows = state.log.expenses.filter(inMonth(view.month)), total = sum(rows);
  const byOshi = [...new Set(state.log.expenses.map((row) => row.keyword))].map((keyword) => [keyword, sum(state.log.expenses.filter((row) => row.keyword === keyword))]).sort((a, b) => b[1] - a[1]);
  const attended = allEvents().filter((event) => isAttendable(event) && !isUpcoming(event)).length;
  return html`<div class="month">${iconButton("month", "back", t("oshiPreviousMonth"), { id: "-1" })}<h2>${formatMonth({ ...view.month, day: 1 })}</h2>${iconButton("month", "next", t("oshiNextMonth"), { id: "1" })}</div>
    <div class="panel"><small>${t("oshiSpentInMonth")}</small><p class="total">${formatYen(total)}</p>${EXPENSE_CATEGORIES.map((category) => [category, sum(rows.filter((row) => row.category === category))]).filter(([, amount]) => amount).sort((a, b) => b[1] - a[1]).map(([category, amount]) => html`<div class="bar"><span>${t(`expenseCategory_${category}`)}</span><span>${formatYen(amount)}</span><i style="width:${(amount / total) * 100}%"></i></div>`)}</div>
    <h2 class="day">${t("oshiEntries")}</h2>${rows.length ? html`<ul class="rows">${rows.map((row) => html`<li><button type="button" class="row-button" data-action="edit-expense" data-id="${row.id}"><span><strong>${row.title || t(`expenseCategory_${row.category}`)}</strong><small>${[formatDay(row.day), row.keyword || t("oshiUnassigned"), t(`expenseCategory_${row.category}`), row.place].filter(Boolean).join(" · ")}</small></span><b>${formatYen(row.amount)}</b></button></li>`)}</ul>` : html`<p class="note">${t("oshiNoExpenses")}</p>`}
    ${(byOshi.length > 0 || attended > 0) && html`<h2 class="day">${t("oshiSoFar")}</h2><ul class="rows"><li><span>${t("oshiTotalSpent")}</span><b>${formatYen(sum(state.log.expenses))}</b></li><li><span>${t("oshiEventsAttended")}</span><b>${attended}</b></li>${byOshi.map(([keyword, amount]) => html`<li><span>${keyword ? html`${dot(keyword)}${keyword}` : t("oshiUnassigned")}</span><b>${formatYen(amount)}</b></li>`)}</ul>`}`;
}

function oshiEvents() {
  const events = allEvents().filter(isForPlans), upcoming = events.filter((event) => isUpcoming(event)), past = events.filter((event) => !isUpcoming(event) && !isBirthday(event)).reverse();
  if (!upcoming.length && !past.length) return empty("🎫", t("oshiNoNextUp"), t("oshiEventsEmptyBody"));
  return html`${upcoming.length > 0 && html`<h2 class="day">${t("oshiUpcoming")}</h2><ul class="events">${upcoming.map((event) => eventRow(event, true))}</ul>`}${past.length > 0 && html`<h2 class="day">${t("oshiEnded")}</h2><ul class="events">${past.map((event) => eventRow(event, true))}</ul>`}<p class="note">${t("oshiEventsFooter")}</p>`;
}

function oshiView() {
  const add = view.oshiMode === "oshi" ? iconButton("add-term", "plus", t("addKeyword")) : view.oshiMode === "log" ? iconButton("add-expense", "plus", t("oshiAddExpense")) : iconButton("add-plan", "plus", t("scheduleAdd"));
  return html`${header(t("tabOshi"), add)}<div class="segments">${[["oshi", "oshiModeOshi"], ["log", "oshiModeLog"], ["events", "oshiModeEvents"]].map(([mode, key]) => chip("oshi-mode", mode, t(key), view.oshiMode === mode))}</div>${{ oshi: oshiCards, log: oshiLog, events: oshiEvents }[view.oshiMode]()}`;
}

// MARK: settings

const section = (title, body, note = "") => html`<section class="settings-section"><h2>${title}</h2><div class="panel">${body}</div>${note && html`<p class="note">${note}</p>`}</section>`;
const choice = (key, label, entries) => html`<label class="setting"><span>${label}</span><select data-change="setting" data-id="${key}">${options(entries, state.settings[key])}</select></label>`;
const switchRow = (action, id, label, isOn) => html`<label class="toggle"><span>${label}</span><input type="checkbox" role="switch" data-change="${action}" data-id="${id}"${isOn ? html` checked` : ""}></label>`;

function sourceHealth(id) {
  const entry = state.sync.health[id];
  if (!entry) return t("notChecked");
  const queries = entry.received + entry.stale + entry.noResults + entry.failed;
  if (entry.failed && !entry.received) return t("sourceFailureQueries", { failure: t(`failure_${entry.failure}`), queries });
  if (entry.received) return t("sourceItemsQueries", { items: entry.items, queries });
  return entry.stale ? t("sourceStaleItemsQueries", { items: entry.items, queries }) : t("sourceNoMatchingItemsQueries", { queries });
}
export function settingsBody() {
  const permission = notificationState(), isAll = state.subscribed.length === ALL_PLATFORM_IDS.length;
  return html`
    ${section(t("watchTerms"), html`${state.terms.map((term) => html`<button type="button" class="row-button" data-action="edit-term" data-id="${term.id}">${avatar(term.keyword)}<span><strong>${term.keyword}</strong><small>${[!term.is_active && t("autoRefreshOff"), t(term.collection_mode === "media_only" ? "mediaOnly" : "allInfo"), term.notify_on_new && "🔔", ...term.aliases].filter(Boolean).join(" · ")}</small></span>${icon("next")}</button>`)}<button type="button" class="row-button accent-text" data-action="add-term">${icon("plus")}${t("addKeyword")}</button>`)}
    ${section(t("platformSettings"), html`<button type="button" class="row-button accent-text" data-action="all-sources">${t(isAll ? "deselectAll" : "selectAll")}</button><div class="two-columns">${orderedPlatforms().map((platform) => html`<label class="toggle"${tint(platform)}><span><strong><i class="mark" aria-hidden="true">${platform.icon}</i>${platform.name}</strong><small>${sourceHealth(platform.id)}</small></span><input type="checkbox" role="switch" data-change="source" data-id="${platform.id}"${state.subscribed.includes(platform.id) ? html` checked` : ""}></label>`)}</div>`)}
    ${section(t("customLinks"), html`${state.customUrls.map((entry) => html`<div class="setting"><span><strong>${entry.title ?? entry.url}</strong><small>${entry.url}</small></span>${iconButton("remove-link", "trash", t("delete"), { id: entry.id })}</div>`)}${state.amebloBlogs.map((blog) => html`<div class="setting"><span><strong>${blog.title ?? blog.amebaID}</strong><small>${blog.url}</small></span>${iconButton("remove-blog", "trash", t("delete"), { id: blog.id })}</div>`)}<button type="button" class="row-button accent-text" data-action="add-link">${icon("plus")}${t("add")}</button>`, t("amebloHint"))}
    ${section(t("notificationsSection"), html`${permission === "unsupported" || permission === "blocked" ? html`<div class="setting"><span>${t("enableNotifications")}</span><small>${t(permission === "blocked" ? "notificationsBlocked" : "notificationsUnsupported")}</small></div>` : switchRow("notifications", "", t("enableNotifications"), permission === "on")}
      ${choice("reminderMinutes", t("eventReminders"), [[0, t("autoRefreshOff")], [10, t("eventReminderMinutesFmt", 10)], [30, t("eventReminderMinutesFmt", 30)], [60, t("eventReminderHoursFmt", 1)], [180, t("eventReminderHoursFmt", 3)]])}
      ${choice("autoRefresh", t("autoRefreshInterval"), [[0, t("autoRefreshOff")], ...[15, 30, 60].map((minutes) => [minutes, t("autoRefreshMinutesFmt", minutes)])])}`, t("notificationsFooter"))}
    ${section(t("appearanceSection"), html`${choice("language", t("language"), Object.entries(LANGUAGES))}${choice("theme", t("appTheme"), [["light", t("themeLight")], ["dark", t("themeDark")], ["sepia", t("themeSepia")]])}${choice("style", t("themeStyle"), [["colourful", t("styleColourful")], ["standard", t("styleStandard")]])}${choice("font", t("font"), [["normal", t("fontNormal")], ["playful", t("fontPlayful")], ["serif", t("fontSerif")]])}${choice("fontSize", t("fontSize"), [["normal", t("fontSizeNormal")], ["large", t("fontSizeLarge")], ["extraLarge", t("fontSizeExtraLarge")]])}`)}
    ${section(t("readerSection"), switchRow("hide-old-threads", "", t("hideOldDiscussionThreads"), state.settings.hideOldThreads), t("hideOldDiscussionThreadsFooter"))}
    ${section(t("dataSection"), html`<button type="button" class="row-button" data-action="export">${icon("share")}${t("exportBackup")}</button><button type="button" class="row-button" data-action="import">${icon("open")}${t("importBackup")}</button><button type="button" class="row-button danger-text" data-action="clear-all">${icon("trash")}${t("clearAllData")}</button>`, t("backupFooter"))}
    ${section(t("privacy"), html`<p class="prose">${t("privacyBody")}</p>`)}`;
}
const settingsView = () => html`<header class="page-head"><h1>${t("settingsTitle")}</h1><div class="actions"><span class="only-narrow">${iconButton("close-settings", "close", t("close"))}</span></div></header>${settingsBody()}`;

export const listView = () => ({ feed: feedView, saved: savedView, search: searchView, schedule: scheduleView, oshi: oshiView, settings: settingsView }[view.tab]());
export const navView = () => html`<div class="brand"><img src="/icons/icon-192.png" alt="">OshiReader</div>${TABS.map(([tab, mark, key]) => html`<button type="button" data-action="tab" data-id="${tab}"${view.tab === tab ? html` aria-current="page"` : ""}>${icon(mark, view.tab === tab && mark !== "search")}<span>${t(key)}</span></button>`)}<button type="button" class="nav-settings" data-action="settings" data-id=""${view.tab === "settings" ? html` aria-current="page"` : ""}>${icon("gear")}<span>${t("tabSettings")}</span></button>`;

// MARK: reader

export const usesReader = () => view.tab === "feed" || view.tab === "saved" || view.tab === "schedule";
export function readerHead() {
  const item = view.article;
  if (!item) return "";
  const list = view.tab === "saved" ? savedItems() : feedItems(), index = list.findIndex((row) => feedKey(row) === feedKey(item)), saved = isSaved(item);
  const step = (offset, mark, label) => list[index + offset] && index >= 0 && iconButton("step", mark, label, { id: String(offset) });
  return html`${iconButton("close-article", "back", t("back"))}<span class="grow"></span>${view.tab !== "schedule" && html`${step(-1, "up", t("readerPreviousArticle"))}${step(1, "down", t("readerNextArticle"))}`}${iconButton("save-post", "bookmark", saved ? t("unsave") : t("save"), { id: feedKey(item), filled: saved })}${iconButton("share-post", "share", t("share"), { id: feedKey(item) })}<a class="button primary open-link" title="${t("readerOpenInBrowser")}" aria-label="${t("readerOpenInBrowser")}" href="${safeURL(view.articleText?.url ?? item.url)}" target="_blank" rel="noopener noreferrer">${icon("open")}<span>${t("readerOpenInBrowser")}</span></a>`;
}
function player(item) {
  const youtube = /[?&]v=([\w-]{6,20})/.exec(item.url)?.[1], niconico = /nicovideo\.jp\/watch\/(\w+)/.exec(item.url)?.[1];
  const source = youtube && /youtube\.com/.test(item.url) ? `https://www.youtube-nocookie.com/embed/${youtube}` : niconico ? `https://embed.nicovideo.jp/watch/${niconico}` : null;
  return source && html`<iframe class="player" src="${source}" title="${item.title}" allow="fullscreen; picture-in-picture; encrypted-media" allowfullscreen></iframe>`;
}
export const hasPlayer = (item) => Boolean(player(item));
export function readerBody() {
  const item = view.article;
  if (!item) return empty("📖", t(view.tab === "saved" ? "savedSelectArticle" : view.tab === "schedule" ? "scheduleSelectEntry" : "feedSelectArticle"), "");
  const text = view.articleText, time = parseDate(item.published_at), video = player(item), image = text?.image ?? item.thumbnail_url;
  // A search result's snippet usually just repeats the headline.
  const snippet = plainText(item.content_text), summary = text?.summary ?? (item.source?.includes("google_news") ? "" : snippet);
  return html`<article class="article">${badge(item.platform)}<h1>${item.title || text?.title || snippet}</h1><p class="meta">${[text?.site ?? item.author, time && formatDateTime(time)].filter(Boolean).join(" · ")}</p>
    ${video || (image && html`<img class="hero" src="${safeURL(image)}" alt="" referrerpolicy="no-referrer">`)}
    ${text === null && !video ? html`<div class="loading"><div class="spinner"></div></div>` : text?.blocks?.length ? text.blocks.map((block) => (block.kind === "heading" ? html`<h2>${block.text}</h2>` : html`<p>${block.text}</p>`)) : html`${summary && html`<p>${summary}</p>`}${!video && html`<p class="note">${t("noArticleText")}</p>`}`}</article>`;
}

// MARK: form bodies

export const ticketOptions = (selected) => options([["", t("oshiTicketNone")], ...TICKET_STATUSES.map((status) => [status, t(`status_${status}`)])], selected ?? "");
export const keywordOptions = (selected) => options([["", t("oshiUnassigned")], ...[...new Set([...oshiKeywords(), selected].filter(Boolean))].map((keyword) => [keyword, keyword])], selected ?? "");
export const sourceChecks = (selected) => html`<fieldset class="checks">${orderedPlatforms().filter(({ id }) => id !== "custom").map((platform) => html`<label><input type="checkbox" name="platform" value="${platform.id}"${selected.includes(platform.id) ? html` checked` : ""}>${platform.icon} ${platform.name}</label>`)}</fieldset>`;
