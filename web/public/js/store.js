// All user data, in this browser's IndexedDB. Held in memory as `state`; every
// change goes through `update`, which saves it and tells the other tabs.
import { MAX_CUSTOM_URLS, feedKey, isoString, makeAmebloBlog, makeCustomURL, makeTerm, mergeFeed, normalizePlatforms, plainText } from "./core.js";
import { MAX_SAVED, compareExpenses, emptyState } from "./backup.js";
import { mergeChange } from "./merge.js";
import { MAX_EVENTS, birthdayEvent, capEvents, compareEvents, scanSchedule } from "./schedule.js";
import { deviceLanguage, t } from "./i18n.js";

const defaultSettings = () => ({
  language: deviceLanguage(), theme: matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light", style: "colourful", font: "normal", fontSize: "normal",
  days: 30, hideOldThreads: false, autoRefresh: 30, reminderMinutes: 30, notifications: false,
});
const fresh = () => ({ ...emptyState(), settings: defaultSettings(), sync: { refreshedAt: null, discoveredAt: null, added: 0, incomplete: false, health: {}, searched: [] }, reminded: {} });

export const state = fresh();
const listeners = new Set();
export const onChange = (listener) => listeners.add(listener);
const notify = () => { for (const listener of listeners) listener(); };
let onSaveFailed = () => {};
export const setSaveFailedHandler = (handler) => { onSaveFailed = handler; };

const request = (work) => new Promise((resolve, reject) => { work.onsuccess = () => resolve(work.result); work.onerror = () => reject(work.error); });
let database;
const channel = new BroadcastChannel("oshireader");

async function read(keys) {
  const store = database.transaction("state").objectStore("state");
  const values = await Promise.all(keys.map((key) => request(store.get(key))));
  const initial = fresh();
  return Object.fromEntries(keys.map((key, index) => {
    const value = values[index] ?? initial[key];
    // New settings get their default when older data doesn't have them.
    return [key, key === "settings" || key === "sync" ? { ...initial[key], ...value } : value];
  }));
}
export async function openStore() {
  const opening = indexedDB.open("oshireader", 1);
  opening.onupgradeneeded = () => opening.result.createObjectStore("state");
  database = await request(opening);
  Object.assign(state, await read(Object.keys(state)));
  channel.onmessage = ({ data }) => reload(data);
}

// Changed in another tab, and not taken over here yet.
const outdated = new Set();
let saving = 0;
/** Takes over what is stored, once nothing of this tab's is still on its way there. */
async function reload(keys) {
  for (const key of keys) outdated.add(key);
  if (saving || !outdated.size) return;
  const wanted = [...outdated], values = await read(wanted);
  // A change made while reading isn't in these; its save reloads them.
  if (saving) return;
  for (const key of wanted) outdated.delete(key);
  Object.assign(state, values);
  notify();
}

async function save(before, after, replaces) {
  if (!database) return onSaveFailed();
  const keys = Object.keys(after), merged = [];
  saving += 1;
  try {
    const transaction = database.transaction("state", "readwrite"), store = transaction.objectStore("state");
    const finished = new Promise((resolve, reject) => { transaction.oncomplete = resolve; transaction.onabort = transaction.onerror = () => reject(transaction.error); });
    const write = async () => {
      // Read and written in one transaction, so no other tab gets in between.
      const stored = replaces ? [] : await Promise.all(keys.map((key) => request(store.get(key))));
      keys.forEach((key, index) => {
        const value = replaces ? after[key] : mergeChange(key, before[key], after[key], stored[index]);
        if (value !== after[key]) merged.push(key);
        store.put(value, key);
      });
    };
    await Promise.all([finished, write()]);
    channel.postMessage(keys);
  } catch (error) {
    console.error(error);
    onSaveFailed();
  } finally { saving -= 1; }
  await reload(merged).catch((error) => console.error(error));
}
/** `replaces` drops what other tabs stored instead of adding this change to it. */
export function update(changes, { replaces = false } = {}) {
  const before = Object.fromEntries(Object.keys(changes).map((key) => [key, state[key]]));
  Object.assign(state, changes);
  const saved = save(before, changes, replaces);
  notify();
  return saved;
}
export const setSetting = (key, value) => update({ settings: { ...state.settings, [key]: value } });

// MARK: keywords

export const hiddenKeys = () => new Set(state.hidden);
export const oshiKeywords = () => state.terms.map((term) => term.keyword);

/** Returns a message key when the keyword can't be added. */
export function addTerm(keyword, fields) {
  const name = keyword.trim();
  if (!name) return "inputKeyword";
  if (state.terms.some((term) => term.keyword.toLowerCase() === name.toLowerCase())) return "keywordExists";
  if (state.terms.length >= 200) return "keywordLimit";
  update({ terms: [...state.terms, makeTerm(name, fields)] });
  return null;
}
/** Only then is the user asking for alerts; any other edit leaves the setting alone. */
export const turnsAlertsOn = (term, fields) => fields.notify_on_new && !term?.notify_on_new;
export const editTerm = (id, fields) => update({ terms: state.terms.map((term) => (term.id === id ? { ...term, ...makeTerm(term.keyword, { ...term, ...fields }) } : term)) });
export function removeTerm(id) {
  const { keyword } = state.terms.find((term) => term.id === id);
  // What was typed in by hand stays: events, money spent, and the oshi's dates.
  return update({
    terms: state.terms.filter((term) => term.id !== id),
    feed: state.feed.filter((item) => item.watch_term_keyword !== keyword),
    events: state.events.filter((event) => event.isManual || event.keyword !== keyword),
    // Followed again, its posts are history, not news.
    sync: { ...state.sync, searched: state.sync.searched.filter((word) => word !== keyword) },
  });
}
/** Turning a source off. A keyword that read nothing else goes back to all of them. */
export function setSubscribed(ids) {
  const subscribed = normalizePlatforms(ids), sources = new Set(subscribed.filter((id) => id !== "custom"));
  const isAffected = (term) => term.source_mode === "selected" && term.selected_platforms.some((id) => !sources.has(id));
  const terms = state.terms.map((term) => (isAffected(term) ? makeTerm(term.keyword, { ...term, selected_platforms: term.selected_platforms.filter((id) => sources.has(id)) }) : term));
  return update({ subscribed, ...(state.terms.some(isAffected) && { terms }) });
}

// MARK: posts

export function mergePosts(items) {
  const keywords = new Set(oshiKeywords()), links = new Set(state.customUrls.map(({ id }) => id));
  // A keyword or link removed while the refresh ran must not come back.
  const wanted = items.filter((item) => (item.platform === "custom" ? links.has(item.id) : keywords.has(item.watch_term_keyword)));
  const result = mergeFeed(state.feed, wanted, { hidden: hiddenKeys(), subscribed: state.subscribed });
  update({ feed: result.items });
  return result;
}
export const scanPosts = (items) => update({ events: scanSchedule(state.events, items, state.terms, hiddenKeys()) });
export const hidePost = (item) => update({ hidden: [...new Set([...state.hidden, feedKey(item)])].slice(-5000), feed: state.feed.filter((row) => feedKey(row) !== feedKey(item)) });

export const isSaved = (item) => state.saved.some((page) => page.id === item.id);
export function toggleSaved(item) {
  if (isSaved(item)) return update({ saved: state.saved.filter((page) => page.id !== item.id) });
  return update({ saved: [{ id: item.id, url: item.url, title: item.title ?? (plainText(item.content_text) || null), platform: item.platform, saved_at: isoString(), source: item.source ?? null }, ...state.saved].slice(0, MAX_SAVED) });
}

// MARK: links

export function addCustomURL(raw, title) {
  const blog = makeAmebloBlog(raw, title);
  if (blog) {
    if (state.amebloBlogs.some(({ id }) => id === blog.id)) return "customUrlDuplicate";
    if (state.amebloBlogs.length >= 20) return "customUrlLimitReached";
    update({ amebloBlogs: [...state.amebloBlogs, blog] });
    return null;
  }
  const entry = makeCustomURL(raw, title);
  if (!entry) return "invalidUrl";
  if (state.customUrls.some(({ url }) => url === entry.url)) return "customUrlDuplicate";
  if (state.customUrls.length >= MAX_CUSTOM_URLS) return "customUrlLimitReached";
  update({ customUrls: [...state.customUrls, entry] });
  return null;
}
export const removeCustomURL = (id) => update({ customUrls: state.customUrls.filter((entry) => entry.id !== id), feed: state.feed.filter((item) => item.id !== id) });
export const removeBlog = (id) => update({ amebloBlogs: state.amebloBlogs.filter((blog) => blog.id !== id) });

// MARK: schedule

/** Everything on the schedule, birthdays included. */
export function allEvents() {
  const birthdays = oshiKeywords().map((keyword) => birthdayEvent(keyword, state.log.dates[keyword], t("birthdayFmt", keyword))).filter(Boolean);
  return [...state.events.filter((event) => !event.isHidden), ...birthdays].sort(compareEvents);
}
export function saveEvent(event, original) {
  const events = state.events.filter((row) => row.id !== event.id && row.id !== original?.id);
  // The found event stays, hidden, or the next scan would add it again.
  if (original && !original.isManual) events.push({ ...original, isHidden: true });
  const isNew = !original?.isManual;
  return update({ events: capEvents([...events, { ...event, id: isNew ? `manual:${crypto.randomUUID().toUpperCase()}` : original.id, isManual: true, isHidden: false }], MAX_EVENTS) });
}
export const removeEvent = (event) => update({ events: event.isManual ? state.events.filter((row) => row.id !== event.id) : state.events.map((row) => (row.id === event.id ? { ...row, isHidden: true } : row)) });
export const setReminder = (id, reminder) => update({ events: state.events.map((event) => (event.id === id ? { ...event, reminder } : event)) });

// MARK: spending and dates

export const saveExpense = (expense) => update({ log: { ...state.log, expenses: [...state.log.expenses.filter((row) => row.id !== expense.id), expense].sort(compareExpenses) } });
export const removeExpense = (id) => update({ log: { ...state.log, expenses: state.log.expenses.filter((row) => row.id !== id) } });
export function setDates(keyword, { since, birthday }) {
  const dates = { ...state.log.dates, [keyword]: { ...(since && { since }), ...(birthday && { birthday }) } };
  if (!since && !birthday) delete dates[keyword];
  return update({ log: { ...state.log, dates } });
}

export const clearAll = () => update({ ...fresh(), settings: state.settings }, { replaces: true });
