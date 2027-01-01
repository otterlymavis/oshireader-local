// Starts the app, draws it, and acts on clicks.
import { ALL_PLATFORM_IDS, feedKey, normalizePlatform, searchKeywords } from "./core.js";
import { EXPENSE_CATEGORIES, MAX_AMOUNT, exportBackup, importBackup } from "./backup.js";
import { EVENT_KINDS, addDays, dayString, daysBetween, eventDay, eventPost, isBirthday, isForPlans, japanMidnight, lastDay, localDay, makeEvent, parseDay, remindsOf } from "./schedule.js";
import { setLanguage, t } from "./i18n.js";
import * as store from "./store.js";
import { state } from "./store.js";
import { readerHistory } from "./reader-history.js";
import { alertTarget, configure, fetchArticle, notificationState, progress, refresh, startTimers } from "./refresh.js";
import { feedItems, hasPlayer, keywordOptions, listView, navView, readerBody, readerHead, resetCount, savedItems, showMore, sourceChecks, ticketOptions, usesReader, view } from "./views.js";
import { confirmAction, field, html, openForm, openMenu, options, paint, toast, toggle } from "./ui.js";

const element = (id) => document.getElementById(id);
const list = element("list");

// MARK: drawing

function applyAppearance() {
  const { language, theme, style, font, fontSize } = state.settings;
  setLanguage(language);
  Object.assign(document.documentElement.dataset, { theme, style, font, size: fontSize });
  document.querySelector("meta[name=theme-color]").content = { light: "#fafaff", dark: "#14141a", sepia: "#f5eddb" }[theme];
}
function draw() {
  applyAppearance();
  document.body.dataset.tab = view.tab;
  document.body.classList.toggle("has-reader", usesReader());
  document.body.classList.toggle("reading", Boolean(view.article) && usesReader());
  paint(element("nav"), navView());
  paint(list, listView());
  paint(element("reader-head"), usesReader() ? readerHead() : "");
  paint(element("reader-body"), usesReader() ? readerBody() : "");
}
let isDrawing = false;
const scheduleDraw = () => {
  if (isDrawing) return;
  isDrawing = true;
  // Not requestAnimationFrame: that never fires in a background tab.
  setTimeout(() => { isDrawing = false; draw(); });
};

const scrolls = {};
let previousTab = "feed";
function selectTab(tab) {
  if (tab === view.tab) { list.scrollTo({ top: 0, behavior: "smooth" }); return; }
  scrolls[view.tab] = list.scrollTop;
  if (view.tab !== "settings") previousTab = view.tab;
  closeArticle();
  view.tab = tab;
  draw();
  list.scrollTop = scrolls[tab] ?? 0;
}

// MARK: reader

const isNarrow = () => matchMedia("(max-width: 999px)").matches;
const clearArticle = () => { view.article = null; view.articleText = null; };
const back = readerHistory({ history, isNarrow, isReading: () => Boolean(view.article), leave: () => { clearArticle(); draw(); } });
window.addEventListener("popstate", back.popped);
function openArticle(item) {
  back.opening();
  view.article = item;
  view.articleText = null;
  draw();
  element("reader-body").scrollTop = 0;
  if (hasPlayer(item)) return;
  // X shows posts only to browsers that run its scripts.
  if (normalizePlatform(item.platform) === "twitter") { view.articleText = { blocks: [] }; draw(); return; }
  fetchArticle(item.url).catch(() => ({ blocks: [] })).then((text) => {
    if (view.article !== item) return;
    view.articleText = text;
    draw();
  });
}
function closeArticle() {
  if (!view.article) return;
  clearArticle();
  back.closed();
}

const findPost = (key) => [view.article, ...state.feed, ...savedItems()].find((item) => item && feedKey(item) === key);
const findEvent = (id) => store.allEvents().find((event) => event.id === id);
async function share(item) {
  const url = view.article === item && view.articleText?.url ? view.articleText.url : item.url;
  try {
    if (navigator.share) return await navigator.share({ title: item.title ?? "", url });
    await navigator.clipboard.writeText(url);
    toast(t("copied"));
  } catch (error) { if (error.name !== "AbortError") toast(url); }
}

// MARK: forms

function editTerm(term) {
  openForm({
    title: term?.keyword ?? t("addKeyword"), danger: term && t("stopFollowing"),
    body: html`${!term && field(t("keyword"), html`<input type="text" name="keyword" maxlength="100" autofocus required placeholder="${t("inputKeyword")}">`)}
      ${field(t("aliases"), html`<input type="text" name="aliases" value="${term?.aliases.join(", ") ?? ""}">`, t("aliasesHint"))}
      ${field(t("collectionMode"), html`<select name="mode">${options([["all_info", t("allInfo")], ["media_only", t("mediaOnly")]], term?.collection_mode)}</select>`)}
      ${field(t("sourceSelection"), html`<select name="sourceMode">${options([["all", t("allSources")], ["selected", t("selectedSources")]], term?.source_mode)}</select>`)}
      <div data-sources>${sourceChecks(term?.selected_platforms ?? [])}</div>
      ${toggle("notify", t("notifyNew"), term?.notify_on_new)}${term && toggle("active", t("active"), term.is_active)}`,
    onInput: (form) => { form.querySelector("[data-sources]").hidden = form.sourceMode.value !== "selected"; },
    onSubmit: (values, action, data) => {
      if (action === "danger") { confirmAction(t("stopFollowingTitleFmt", term.keyword), t("stopFollowingMessage"), t("stopFollowing"), () => store.removeTerm(term.id)); return null; }
      const aliases = values.aliases.split(/[,、，]/).map((alias) => alias.trim()).filter(Boolean), keyword = term?.keyword ?? values.keyword;
      if (searchKeywords({ keyword, aliases: [] }).length && new Set(aliases.filter((alias) => alias !== keyword.trim())).size > 5) return t("aliasLimitReached");
      const fields = { aliases, collection_mode: values.mode, source_mode: values.sourceMode, selected_platforms: data.getAll("platform"), notify_on_new: Boolean(values.notify), is_active: term ? Boolean(values.active) : true };
      if (store.turnsAlertsOn(term, fields)) askForNotifications();
      if (term) { store.editTerm(term.id, fields); return null; }
      const error = store.addTerm(keyword, fields);
      if (error) return t(error);
      refresh({ isNew: true });
      return null;
    },
  });
}

function addLink() {
  openForm({
    title: t("addCustomFeed"), submit: t("add"),
    body: html`${field("URL", html`<input type="text" inputmode="url" name="url" autofocus placeholder="${t("urlPlaceholder")}">`)}${field(t("scheduleTitleField"), html`<input type="text" name="title" maxlength="200" placeholder="${t("feedTitlePlaceholder")}">`)}`,
    onSubmit: ({ url, title }) => {
      const error = store.addCustomURL(url, title);
      if (error) return t(error);
      refresh({ isNew: true });
      return null;
    },
  });
}

const clockValue = (time) => { const date = new Date(time); return `${String(date.getHours()).padStart(2, "0")}:${String(date.getMinutes()).padStart(2, "0")}`; };
const atClock = (day, clock) => { const [hour, minute] = clock.split(":").map(Number); return new Date(day.year, day.month - 1, day.day, hour, minute).getTime(); };
function editEvent(event, defaults = {}) {
  const start = event ? eventDay(event) : localDay(), isRun = event?.endDate != null;
  openForm({
    title: t(event ? "editEvent" : "scheduleAdd"),
    body: html`${field(t("scheduleTitleField"), html`<input type="text" name="title" maxlength="300" value="${event?.title ?? ""}" autofocus>`)}
      <div class="pair">${field(t("keyword"), html`<select name="keyword">${keywordOptions(event?.keyword ?? defaults.keyword)}</select>`)}${field(t("scheduleKind"), html`<select name="kind">${options(EVENT_KINDS.map((kind) => [kind, t(`kind_${kind}`)]), event?.kind ?? defaults.kind ?? "event")}</select>`)}</div>
      ${toggle("allDay", t("scheduleAllDay"), event?.isAllDay)}
      <div class="pair">${field(t("scheduleDate"), html`<input type="date" name="date" value="${dayString(start)}" required>`)}<div data-clock>${field(t("quietHoursStart"), html`<input type="time" name="time" value="${event && !event.isAllDay ? clockValue(event.date) : "18:00"}">`)}</div></div>
      <div class="pair">${field(t("endTime"), html`<input type="date" name="endDate" value="${isRun ? dayString(lastDay(event)) : ""}">`)}<div data-clock>${field(t("quietHoursEnd"), html`<input type="time" name="endTime" value="${isRun && !event.isAllDay ? clockValue(event.endDate) : ""}">`)}</div></div>
      ${toggle("isDeadline", t("scheduleIsDeadline"), event?.isDeadline)}
      <div data-ticket>${field(t("oshiVenue"), html`<input type="text" name="venue" maxlength="200" value="${event?.venue ?? ""}">`)}${field(t("oshiTicketStatus"), html`<select name="ticketStatus">${ticketOptions(event?.ticketStatus)}</select>`, t(state.settings.reminderMinutes ? "oshiTicketFooter" : "oshiTicketFooterOff"))}
      <div class="pair">${field(t("oshiResultDay"), html`<input type="date" name="resultDay" value="${event?.ticketResultDay ? dayString(event.ticketResultDay) : ""}">`)}${field(t("oshiPaymentDay"), html`<input type="date" name="paymentDay" value="${event?.paymentDueDay ? dayString(event.paymentDueDay) : ""}">`)}</div></div>
      ${field(t("scheduleLink"), html`<input type="text" inputmode="url" name="url" value="${event?.url ?? ""}" placeholder="https://…">`)}`,
    onInput: (form) => {
      for (const part of form.querySelectorAll("[data-clock]")) part.hidden = form.allDay.checked;
      form.querySelector("[data-ticket]").hidden = !isForPlans({ isManual: false, kind: form.kind.value });
    },
    onSubmit: (values) => {
      const title = values.title.trim(), day = parseDay(values.date), endDay = parseDay(values.endDate), isAllDay = Boolean(values.allDay), url = values.url.trim();
      if (!title) return `${t("scheduleTitleField")} ?`;
      if (!day || (!isAllDay && !values.time)) return `${t("scheduleDate")} ?`;
      if (url && !/^https?:\/\/[^\s/]+/i.test(url)) return t("invalidUrl");
      const date = isAllDay ? japanMidnight(day) : atClock(day, values.time);
      let endDate;
      if (isAllDay) { if (endDay && daysBetween(day, endDay) > 0) endDate = japanMidnight(endDay); } else if (endDay || values.endTime) {
        endDate = atClock(endDay ?? day, values.endTime || values.time);
        // "22:00 to 1:00" with no end day runs past midnight.
        if (!endDay && endDate <= date) endDate = atClock(addDays(day, 1), values.endTime);
        if (endDate <= date) endDate = undefined;
      }
      const isPlan = isForPlans({ isManual: false, kind: values.kind });
      const saved = makeEvent({
        ...event, title, keyword: values.keyword, kind: values.kind, date, endDate, isAllDay, isDeadline: Boolean(values.isDeadline), url: url || undefined,
        platform: url && url === event?.url ? event.platform : undefined, opensAt: event?.opensAt < date ? event.opensAt : undefined,
        venue: (isPlan && values.venue.trim()) || undefined, ticketStatus: (isPlan && values.ticketStatus) || undefined,
        ticketResultDay: (isPlan && parseDay(values.resultDay)) || undefined, paymentDueDay: (isPlan && parseDay(values.paymentDay)) || undefined,
      });
      store.saveEvent(saved, event);
      return null;
    },
  });
}

function editExpense(expense) {
  openForm({
    title: t(expense ? "oshiEditExpense" : "oshiAddExpense"), danger: expense && t("delete"),
    body: html`${field(t("oshiAmount"), html`<input type="text" inputmode="numeric" name="amount" value="${expense?.amount ?? ""}" autofocus>`)}${field(t("oshiExpenseNote"), html`<input type="text" name="title" maxlength="200" value="${expense?.title ?? ""}">`)}
      <div class="pair">${field(t("oshiCategory"), html`<select name="category">${options(EXPENSE_CATEGORIES.map((category) => [category, t(`expenseCategory_${category}`)]), expense?.category ?? "ticket")}</select>`)}${field(t("keyword"), html`<select name="keyword">${keywordOptions(expense?.keyword ?? (state.terms.length === 1 ? state.terms[0].keyword : ""))}</select>`)}</div>
      <div class="pair">${field(t("scheduleDate"), html`<input type="date" name="day" value="${dayString(expense?.day ?? localDay())}">`)}${field(t("oshiPlace"), html`<input type="text" name="place" maxlength="200" value="${expense?.place ?? ""}">`)}</div>`,
    onSubmit: (values, action) => {
      if (action === "danger") { store.removeExpense(expense.id); return null; }
      const digits = values.amount.normalize("NFKC").replace(/[,¥円\s]/g, ""), amount = Number(digits), day = parseDay(values.day);
      if (!/^\d+$/.test(digits) || amount < 1 || amount > MAX_AMOUNT) return t("invalidAmount");
      if (!day) return `${t("scheduleDate")} ?`;
      store.saveExpense({ id: expense?.id ?? crypto.randomUUID().toUpperCase(), keyword: values.keyword, amount, title: values.title.trim(), category: values.category, ...(values.place.trim() && { place: values.place.trim() }), day, createdAt: expense?.createdAt ?? Date.now() });
      view.month = { year: day.year, month: day.month };
      draw();
      return null;
    },
  });
}

function editDates(keyword) {
  const dates = state.log.dates[keyword];
  openForm({
    title: keyword,
    body: html`${field(t("oshiSince"), html`<input type="date" name="since" value="${dates?.since ? dayString(dates.since) : ""}">`)}${field(t("oshiBirthday"), html`<input type="date" name="birthday" value="${dates?.birthday ? dayString(dates.birthday) : ""}">`)}`,
    onSubmit: ({ since, birthday }) => { store.setDates(keyword, { since: parseDay(since), birthday: parseDay(birthday) }); return null; },
  });
}

// MARK: data

function download(name, text) {
  const link = document.createElement("a");
  link.href = URL.createObjectURL(new Blob([text], { type: "application/json" }));
  link.download = name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 60_000);
}
function pickBackup() {
  const input = Object.assign(document.createElement("input"), { type: "file", accept: ".json,application/json" });
  input.addEventListener("change", async () => {
    const [file] = input.files;
    if (!file) return;
    if (file.size > 20 * 1024 * 1024) return toast(t("backupFileTooLarge"));
    let data;
    try { data = importBackup(JSON.parse(await file.text()), state); } catch (error) { return toast(t(error instanceof SyntaxError || !/^backup/.test(error.message) ? "backupInvalid" : error.message)); }
    confirmAction(t("importBackup"), t("importReplaces"), t("importBackup"), async () => {
      closeArticle();
      await store.update(data, { replaces: true });
      store.scanPosts(state.feed);
      toast(t("backupImported"));
    });
  });
  input.click();
}
async function askForNotifications() {
  if (!("Notification" in window)) return;
  const answer = Notification.permission === "default" ? await Notification.requestPermission() : Notification.permission;
  store.setSetting("notifications", answer === "granted");
}

// MARK: actions

const actions = {
  tab: selectTab,
  settings: () => selectTab("settings"),
  "close-settings": () => selectTab(previousTab),
  refresh: () => refresh({ isManual: true }),
  "add-term": () => editTerm(),
  "edit-term": (id) => editTerm(state.terms.find((term) => term.id === id)),
  "feed-keyword": (keyword) => { view.feedKeyword = keyword || null; resetCount(); draw(); },
  "feed-more": () => { showMore(); draw(); },
  "clear-filters": () => { view.feedKeyword = view.feedPlatform = null; store.setSetting("days", 30); },
  "catch-up": () => { progress.newMatches = 0; view.feedKeyword = view.feedPlatform = null; draw(); list.scrollTo({ top: 0, behavior: "smooth" }); },
  "open-post": (key) => openArticle(findPost(key)),
  "save-post": (key) => store.toggleSaved(findPost(key)),
  "share-post": (key) => share(findPost(key)),
  "post-menu": (key) => {
    const item = findPost(key), saved = store.isSaved(item);
    openMenu(item.title ?? item.url, [
      ["open", t("readerOpenInBrowser"), () => window.open(item.url, "_blank", "noopener")], ["share", t("share"), () => share(item)], ["bookmark", t(saved ? "unsave" : "save"), () => store.toggleSaved(item)],
      view.tab === "feed" && ["eyeOff", t("hidePost"), () => confirmAction(t("hidePostTitleFmt", item.title ?? item.url), t("hidePostMessage"), t("hidePost"), () => { if (view.article && feedKey(view.article) === key) closeArticle(); store.hidePost(item); }), true],
    ]);
  },
  "close-article": () => { closeArticle(); draw(); },
  step: (offset) => {
    const items = view.tab === "saved" ? savedItems() : feedItems(), index = items.findIndex((item) => feedKey(item) === feedKey(view.article));
    if (items[index + Number(offset)]) openArticle(items[index + Number(offset)]);
  },
  "search-keyword": (keyword) => { view.searchText = keyword; draw(); element("search-text").value = keyword; },
  "search-group": (group) => { view.searchGroup = group; draw(); },
  "schedule-scope": (scope) => { view.scheduleScope = scope; draw(); },
  "add-event": () => editEvent(null, { keyword: view.scheduleScope.startsWith("keyword:") ? view.scheduleScope.slice(8) : "" }),
  "add-plan": () => editEvent(null, { kind: "live" }),
  "open-event": (id) => {
    const event = findEvent(id);
    if (isBirthday(event)) return editDates(event.keyword);
    if (!event.url) return editEvent(event);
    if (view.tab !== "schedule") selectTab("schedule");
    return openArticle(eventPost(event, state.feed));
  },
  "event-bell": (id) => {
    const event = findEvent(id), isOn = remindsOf(event, state.terms, state.settings.reminderMinutes);
    store.setReminder(id, !isOn);
    if (!isOn && notificationState() !== "on") askForNotifications();
  },
  "event-menu": (id) => {
    const event = findEvent(id);
    openMenu(event.title, [event.url && ["open", t("oshiOpenPost"), () => actions["open-event"](id)], ["edit", t("edit"), () => editEvent(event)], ["trash", t("removeEvent"), () => store.removeEvent(event), true]]);
  },
  "oshi-mode": (mode) => { view.oshiMode = mode; draw(); list.scrollTop = 0; },
  "oshi-feed": (keyword) => { view.feedKeyword = keyword; view.feedPlatform = null; resetCount(); scrolls.feed = 0; selectTab("feed"); },
  "edit-dates": editDates,
  "add-expense": () => editExpense(),
  "edit-expense": (id) => editExpense(state.log.expenses.find((row) => row.id === id)),
  month: (offset) => { const date = new Date(view.month.year, view.month.month - 1 + Number(offset), 1); view.month = { year: date.getFullYear(), month: date.getMonth() + 1 }; draw(); },
  "all-sources": () => store.setSubscribed(state.subscribed.length === ALL_PLATFORM_IDS.length ? [] : ALL_PLATFORM_IDS),
  "add-link": addLink,
  "remove-link": (id) => store.removeCustomURL(id),
  "remove-blog": (id) => store.removeBlog(id),
  export: () => download(`OshiReader-${dayString(localDay())}.json`, JSON.stringify(exportBackup(state))),
  import: pickBackup,
  "clear-all": () => confirmAction(t("clearAllDataAlert"), t("clearMessage"), t("clearAllData"), () => { view.feedKeyword = view.feedPlatform = null; view.scheduleScope = "all"; store.clearAll(); }),
};
const changes = {
  "feed-platform": (value) => { view.feedPlatform = value || null; resetCount(); draw(); },
  "feed-days": (value) => { resetCount(); store.setSetting("days", Number(value)); },
  setting: (value, id) => store.setSetting(id, typeof state.settings[id] === "number" ? Number(value) : value),
  source: (_, id, isOn) => store.setSubscribed(ALL_PLATFORM_IDS.filter((source) => (source === id ? isOn : state.subscribed.includes(source)))),
  notifications: (_, __, isOn) => (isOn ? askForNotifications().then(draw) : store.setSetting("notifications", false)),
  "hide-old-threads": (_, __, isOn) => store.setSetting("hideOldThreads", isOn),
};

document.addEventListener("click", (event) => {
  const target = event.target.closest("[data-action]");
  if (!target) return;
  // A modified click on a post still opens it in a new tab.
  if (target.matches("a") && (event.metaKey || event.ctrlKey || event.shiftKey)) return;
  event.preventDefault();
  actions[target.dataset.action]?.(target.dataset.id);
});
document.addEventListener("change", (event) => { const { change, id } = event.target.dataset; if (change) changes[change](event.target.value, id, event.target.checked); });
document.addEventListener("input", (event) => { if (event.target.dataset.input === "search-text") { view.searchText = event.target.value; if (!event.isComposing) draw(); } });
document.addEventListener("compositionend", (event) => { if (event.target.dataset.input) scheduleDraw(); });
document.addEventListener("keydown", (event) => { if (event.key === "Escape" && view.article && !document.querySelector("dialog")) actions["close-article"](); });

// MARK: start

store.onChange(() => {
  // A filter or an article must not outlive its keyword.
  const keywords = new Set(store.oshiKeywords());
  if (view.feedKeyword && !keywords.has(view.feedKeyword)) view.feedKeyword = null;
  if (view.scheduleScope.startsWith("keyword:") && !keywords.has(view.scheduleScope.slice(8))) view.scheduleScope = "all";
  scheduleDraw();
});
store.setSaveFailedHandler(() => toast(t("storageFailed")));
/** What an alert is about. It may be gone by the time it is clicked. */
function openTarget({ keyword, post, event: id }) {
  if (id) {
    const event = findEvent(id);
    if (view.tab !== "schedule") selectTab("schedule");
    if (event?.url) openArticle(eventPost(event, state.feed));
    return;
  }
  if (!store.oshiKeywords().includes(keyword)) return;
  actions["oshi-feed"](keyword);
  const item = post && findPost(post);
  if (item) openArticle(item);
}
configure({ onProgress: scheduleDraw, onOpen: openTarget });
try { await store.openStore(); } catch (error) { console.error(error); }
draw();
if (!indexedDB) toast(t("storageFailed"));
startTimers();
const target = alertTarget(location.hash);
if (target) { history.replaceState(null, "", "/"); openTarget(target); }
navigator.serviceWorker?.addEventListener("message", ({ data }) => { if (data?.open) openTarget(data.open); });
navigator.serviceWorker?.startMessages();
// Relative times ("5 min ago") move on.
setInterval(scheduleDraw, 60_000);
navigator.serviceWorker?.register("/sw.js").catch((error) => console.error(error));
