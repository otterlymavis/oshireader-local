// Reads and writes the iOS app's backup file (LocalBackup, version 2), so
// data moves between the phone and the browser in both directions.
import { ALL_PLATFORM_IDS, MAX_CUSTOM_URLS, capFeed, compareItems, isoString, makeAmebloBlog, makeCustomURL, makeTerm, normalizePlatforms } from "./core.js";
import { EVENT_KINDS, TICKET_STATUSES, capEvents, isValidDay } from "./schedule.js";

// Swift encodes a Date as seconds since 2001.
const SWIFT_EPOCH = Date.UTC(2001, 0, 1);
const toSwift = (time) => (time - SWIFT_EPOCH) / 1000;
const fromSwift = (seconds) => Math.round(seconds * 1000) + SWIFT_EPOCH;
const list = (value) => (Array.isArray(value) ? value : []);
const text = (value) => (typeof value === "string" ? value : undefined);
const isWeb = (url) => /^https?:\/\//i.test(url ?? "");

export const EXPENSE_CATEGORIES = ["ticket", "goods", "media", "streaming", "travel", "food", "gift", "other"];
export const MAX_AMOUNT = 99_999_999;
/** Neither this nor the phone reads a backup with more. */
export const MAX_SAVED = 2000;

export function emptyState() {
  return {
    terms: [], feed: [], saved: [], customUrls: [], amebloBlogs: [], subscribed: [...ALL_PLATFORM_IDS], sourcesOrder: null,
    hidden: [], events: [], log: { expenses: [], dates: {} },
    // Set up on the phone only; kept so a backup made here doesn't lose them.
    phoneOnly: { wallpaper: null, oshi_avatars: {}, compositions: {} },
  };
}

export function exportBackup(state) {
  const event = ({ date, endDate, opensAt, ...rest }) => ({
    ...rest, date: toSwift(date), ...(endDate != null && { endDate: toSwift(endDate) }), ...(opensAt != null && { opensAt: toSwift(opensAt) }),
  });
  return {
    version: 2, exported_at: isoString(), terms: state.terms, feed_items: state.feed, saved_pages: state.saved,
    custom_urls: state.customUrls, ameblo_blogs: state.amebloBlogs, subscribed_platforms: state.subscribed, sources_order: state.sourcesOrder,
    hidden_items: state.hidden, schedule_events: state.events.map(event),
    oshi_log: { dates: state.log.dates, expenses: state.log.expenses.map(({ createdAt, ...rest }) => ({ ...rest, createdAt: toSwift(createdAt) })) },
    ...state.phoneOnly,
  };
}

function importEvent(raw) {
  if (!raw || !text(raw.id) || !text(raw.title) || !Number.isFinite(raw.date) || !EVENT_KINDS.includes(raw.kind)) return [];
  const time = (value) => (Number.isFinite(value) ? fromSwift(value) : undefined), day = (value) => (isValidDay(value) ? value : undefined);
  const event = {
    id: raw.id, keyword: text(raw.keyword) ?? "", title: raw.title, kind: raw.kind, date: fromSwift(raw.date), endDate: time(raw.endDate), opensAt: time(raw.opensAt),
    isAllDay: Boolean(raw.isAllDay), isDeadline: Boolean(raw.isDeadline), isManual: Boolean(raw.isManual), isHidden: Boolean(raw.isHidden),
    url: isWeb(raw.url) ? raw.url : undefined, platform: text(raw.platform), thumbnailURL: isWeb(raw.thumbnailURL) ? raw.thumbnailURL : undefined,
    reminder: typeof raw.reminder === "boolean" ? raw.reminder : undefined, venue: text(raw.venue),
    ticketStatus: TICKET_STATUSES.includes(raw.ticketStatus) ? raw.ticketStatus : undefined,
    ticketResultDay: day(raw.ticketResultDay), paymentDueDay: day(raw.paymentDueDay),
  };
  return [JSON.parse(JSON.stringify(event))];
}

// A build without the log drops these from the events it passes on.
const PLAN_FIELDS = ["venue", "ticketStatus", "ticketResultDay", "paymentDueDay"];
function keepPlans(events, local) {
  const plans = new Map(local.map((event) => [event.id, PLAN_FIELDS.filter((name) => event[name] != null).map((name) => [name, event[name]])]));
  return events.map((event) => (PLAN_FIELDS.some((name) => event[name] != null) ? event : { ...event, ...Object.fromEntries(plans.get(event.id) ?? []) }));
}

export function sanitizeLog(log) {
  const seen = new Set();
  const expenses = list(log?.expenses).filter((row) => row && Number.isFinite(row.amount) && isValidDay(row.day)).map((row) => ({
    id: text(row.id) ?? crypto.randomUUID().toUpperCase(), keyword: text(row.keyword) ?? "", amount: Math.min(Math.max(Math.trunc(row.amount), 0), MAX_AMOUNT),
    title: text(row.title) ?? "", category: EXPENSE_CATEGORIES.includes(row.category) ? row.category : "other",
    ...(text(row.place) && { place: row.place }), day: row.day, createdAt: Number.isFinite(row.createdAt) ? row.createdAt : 0,
  })).filter((row) => !seen.has(row.id) && seen.add(row.id)).sort(compareExpenses).slice(0, 10_000);
  const dates = {};
  for (const [keyword, value] of Object.entries(log?.dates ?? {})) {
    const since = isValidDay(value?.since) ? value.since : null, birthday = isValidDay(value?.birthday) ? value.birthday : null;
    if (since || birthday) dates[keyword] = { ...(since && { since }), ...(birthday && { birthday }) };
  }
  return { expenses, dates };
}
const dayOrder = ({ year, month, day }) => year * 10000 + month * 100 + day;
export const compareExpenses = (a, b) => dayOrder(b.day) - dayOrder(a.day) || b.createdAt - a.createdAt;

/** Throws an Error whose message is a translation key. */
export function importBackup(raw, current) {
  if (!raw || typeof raw !== "object" || !Array.isArray(raw.terms)) throw new Error("backupInvalid");
  if ((raw.version ?? 0) > 2) throw new Error("backupNewer");
  const limits = { terms: 200, feed_items: 2000, saved_pages: MAX_SAVED, custom_urls: MAX_CUSTOM_URLS, ameblo_blogs: 20, hidden_items: 5000, subscribed_platforms: 100 };
  if (Object.entries(limits).some(([key, limit]) => list(raw[key]).length > limit)) throw new Error("backupTooMuchData");
  const subscribed = normalizePlatforms(list(raw.subscribed_platforms));
  const post = (row) => text(row?.id) && isWeb(row.url) && text(row.platform);
  const terms = raw.terms.filter((term) => text(term?.keyword)?.trim()).map((term) => makeTerm(term.keyword, term));
  const keywords = new Set(terms.map((term) => term.keyword));
  const feed = list(raw.feed_items).filter((row) => post(row) && text(row.published_at)).map((row) => ({
    id: row.id, platform: row.platform, url: row.url, title: text(row.title) ?? null, content_text: text(row.content_text) ?? null, author: text(row.author) ?? null,
    thumbnail_url: isWeb(row.thumbnail_url) ? row.thumbnail_url : null, media_type: text(row.media_type) ?? "article", published_at: row.published_at,
    watch_term_keyword: text(row.watch_term_keyword) ?? "", fetched_at: text(row.fetched_at) ?? row.published_at, source: text(row.source) ?? null,
  }));
  const events = Array.isArray(raw.schedule_events) ? capEvents(raw.schedule_events.flatMap(importEvent)) : current.events.filter((event) => event.isManual || keywords.has(event.keyword));
  return {
    terms, subscribed,
    feed: capFeed(feed.sort(compareItems), new Set(), subscribed),
    saved: list(raw.saved_pages).filter(post).map((row) => ({ id: row.id, url: row.url, title: text(row.title) ?? null, platform: row.platform, saved_at: text(row.saved_at) ?? isoString(), source: text(row.source) ?? null })),
    customUrls: list(raw.custom_urls).filter((row) => text(row?.url)).map((row) => {
      const made = makeCustomURL(row.url, row.title, row.added_at);
      // Its post and its saved copy refer to it by the phone's id.
      return made && { ...made, id: text(row.id) ?? made.id };
    }).filter(Boolean),
    amebloBlogs: list(raw.ameblo_blogs).filter((row) => text(row?.url)).map((row) => makeAmebloBlog(row.url, row.title, row.added_at)).filter(Boolean),
    sourcesOrder: Array.isArray(raw.sources_order) ? normalizePlatforms(raw.sources_order) : null,
    hidden: list(raw.hidden_items).filter(text),
    // A backup from a build without these says nothing about them.
    events: raw.oshi_log ? events : keepPlans(events, current.events),
    log: raw.oshi_log ? sanitizeLog({
      dates: raw.oshi_log.dates,
      expenses: list(raw.oshi_log.expenses).map((row) => row && { ...row, createdAt: Number.isFinite(row.createdAt) ? fromSwift(row.createdAt) : 0 }),
    }) : current.log,
    phoneOnly: { wallpaper: raw.wallpaper ?? null, oshi_avatars: raw.oshi_avatars ?? {}, compositions: raw.compositions ?? {} },
  };
}
