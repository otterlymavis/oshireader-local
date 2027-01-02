// Talks to the server, and decides when to refresh, alert and remind.
import { effectivePlatforms, feedKey, isAlertable, plainText } from "./core.js";
import { allEvents, mergePosts, scanPosts, state, update } from "./store.js";
import { planReminders } from "./schedule.js";
import { formatDay, formatTime, t } from "./i18n.js";

const DISCOVERY_INTERVAL = 3 * 3600 * 1000;
const TERMS_PER_REQUEST = 10;

export const progress = { isRunning: false, done: 0, total: 0, isOffline: false, isLimited: false, newMatches: 0 };
let report = () => {};
let openItem = () => {};
export function configure({ onProgress, onOpen }) { report = onProgress; openItem = onOpen; }

const post = (path, body) => fetch(`/api/${path}`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
export async function fetchArticle(url) {
  const response = await post("article", { url });
  if (!response.ok) throw new Error((await response.json()).error);
  return response.json();
}

async function* lines(response) {
  const reader = response.body.pipeThrough(new TextDecoderStream()).getReader();
  let rest = "";
  for (;;) {
    const { value, done } = await reader.read();
    if (done) break;
    const parts = (rest + value).split("\n");
    rest = parts.pop();
    yield* parts.filter(Boolean).map((line) => JSON.parse(line));
  }
}

const VIDEO_SOURCES = ["youtube", "niconico", "tver", "twitter"];
const sourcesOf = (term) => effectivePlatforms(term, state.subscribed).filter((id) => (term.collection_mode === "media_only" ? VIDEO_SOURCES.includes(id) : id !== "custom"));

const activeTerms = () => state.terms.filter((term) => term.is_active);
const hasLinks = () => state.customUrls.length > 0 && state.subscribed.includes("custom");

let isQueued = false;
let running = Promise.resolve();
/**
 * Reads every source. A second tab, or a second click, does nothing meanwhile.
 * `isNew`: something was just added, which a refresh already running doesn't
 * know about, so this one waits for its turn instead.
 */
export async function refresh({ isManual = false, isNew = false } = {}) {
  if (isNew ? isQueued : progress.isRunning) return;
  isQueued ||= isNew;
  const run = async () => {
    if (isNew) isQueued = false;
    try { await runRefresh(isManual); } finally { progress.isRunning = false; report(); }
  };
  // Without locks (plain http), only this tab's own refreshes wait for each other.
  if (navigator.locks) await navigator.locks.request("oshireader-refresh", isNew ? {} : { ifAvailable: true }, (lock) => lock && run());
  else await (running = running.catch(() => {}).then(run));
}

async function runRefresh(isManual) {
  const active = activeTerms(), withLinks = hasLinks();
  if (!active.length && !withLinks) return;
  const batches = [];
  for (let index = 0; index < Math.max(active.length, 1); index += TERMS_PER_REQUEST) batches.push(active.slice(index, index + TERMS_PER_REQUEST));
  Object.assign(progress, {
    isRunning: true, isOffline: false, isLimited: false, done: 0,
    total: active.reduce((sum, term) => sum + sourcesOf(term).length, 0) + (withLinks ? state.customUrls.length : 0),
  });
  report();

  // The first posts of a keyword are its history, not news. One that was
  // searched before and had none gets an alert for its first.
  const searched = new Set(state.sync.searched);
  const followed = new Set(state.terms.filter((term) => term.notify_on_new && (searched.has(term.keyword) || state.feed.some((item) => item.watch_term_keyword === term.keyword))).map((term) => term.keyword));
  const health = {}, fresh = new Map();
  let added = 0, waiting = [], lastMerge = Date.now(), isComplete = true;
  const merge = () => {
    if (!waiting.length) return;
    const result = mergePosts(waiting);
    waiting = [];
    lastMerge = Date.now();
    added += result.added.length;
    for (const item of [...result.added, ...result.active]) {
      if (followed.has(item.watch_term_keyword) && isAlertable(item, { hideOldThreads: state.settings.hideOldThreads })) fresh.set(item.watch_term_keyword, [...(fresh.get(item.watch_term_keyword) ?? []), item]);
    }
  };
  try {
    for (const [index, terms] of batches.entries()) {
      const response = await post("refresh", { terms, platforms: state.subscribed, blogs: state.amebloBlogs, customUrls: index === 0 && withLinks ? state.customUrls : [] });
      progress.isLimited = response.status === 429;
      if (!response.ok) throw new Error(`Refresh failed: ${response.status}`);
      let hasEnded = false;
      for await (const line of lines(response)) {
        if (line.done) { hasEnded = true; continue; }
        const entry = health[line.source] ??= { received: 0, stale: 0, noResults: 0, failed: 0, items: 0, failure: null };
        entry[line.outcome] += 1;
        if (line.keyword && line.outcome !== "failed") searched.add(line.keyword);
        entry.items += line.items.length;
        entry.failure ??= line.failure;
        waiting.push(...line.items);
        progress.done += 1;
        // Merging sorts the whole feed, so answers are taken a few at a time.
        if (Date.now() - lastMerge > 500) merge();
        report();
      }
      if (!hasEnded) throw new Error("Refresh was cut off");
    }
  } catch (error) {
    console.error(error);
    progress.isOffline = progress.done === 0 && !progress.isLimited;
    isComplete = false;
  }
  merge();
  if (progress.done) {
    await discoverSchedule(isManual);
    scanPosts(state.feed);
    const keywords = state.terms.map((term) => term.keyword);
    update({ sync: { ...state.sync, searched: keywords.filter((keyword) => searched.has(keyword)), refreshedAt: Date.now(), added, incomplete: !isComplete || Object.values(health).some((entry) => entry.failed), health: { ...state.sync.health, ...health } } });
  }
  announce(fresh);
}

/** Looks for announcements with a date. What it finds goes to the schedule, not the feed. */
async function discoverSchedule(isManual) {
  if (!isManual && Date.now() - (state.sync.discoveredAt ?? 0) < DISCOVERY_INTERVAL) return;
  const keywords = state.terms.filter((term) => term.is_active && term.collection_mode !== "media_only" && effectivePlatforms(term, state.subscribed).includes("news")).map((term) => term.keyword);
  try {
    for (let index = 0; index < keywords.length; index += 50) {
      const response = await post("schedule", { keywords: keywords.slice(index, index + 50) });
      if (!response.ok) return;
      scanPosts((await response.json()).items);
    }
    update({ sync: { ...state.sync, discoveredAt: Date.now() } });
  } catch (error) { console.error(error); }
}

// MARK: alerts

export const notificationState = () => (!("Notification" in window) ? "unsupported" : Notification.permission === "denied" ? "blocked" : Notification.permission === "granted" && state.settings.notifications ? "on" : "off");

/** `target` is what a click opens: { keyword, post } or { event }. */
async function show(title, body, tag, target) {
  if (notificationState() !== "on") return;
  try {
    const notification = new Notification(title, { body, tag, icon: "/icons/icon-192.png" });
    notification.onclick = () => { window.focus(); openItem(target); notification.close(); };
  } catch {
    // Android only shows them through the service worker.
    (await navigator.serviceWorker?.ready)?.showNotification(title, { body, tag, icon: "/icons/icon-192.png", data: target });
  }
}
/** What a tapped alert asked for, when it had to open a new window. */
export function alertTarget(hash) {
  try { return hash.startsWith("#open=") ? Object(JSON.parse(decodeURIComponent(hash.slice(6)))) : null; } catch { return null; }
}
function announce(fresh) {
  const count = [...fresh.values()].reduce((sum, items) => sum + items.length, 0);
  if (!count) return;
  if (!document.hidden) { progress.newMatches += count; return; }
  // One alert per keyword, replaced as the count grows.
  for (const [keyword, items] of fresh) show(keyword, items.length === 1 ? items[0].title ?? plainText(items[0].content_text) : t("notificationGroupedCountFmt", items.length), `keyword-${keyword}`, { keyword, post: items.length === 1 ? feedKey(items[0]) : null });
}

/** Once a minute: whatever came due since the last look, at most 15 minutes late. */
function remind() {
  if (notificationState() !== "on") return;
  const now = Date.now();
  const due = planReminders(allEvents(), state.terms, state.settings.reminderMinutes, now - 15 * 60_000).filter((entry) => entry.at <= now && !state.reminded[entry.id]);
  if (!due.length) return;
  for (const { id, event, step } of due) {
    const when = step ? `${t(`kind_${step.kind}`)} · ${formatDay(step.day)}` : `${t(`kind_${event.kind}`)} · ${event.isAllDay ? t("allDay") : formatTime(event.date)}`;
    show(event.title, when, `event-${id}`, { event: event.id });
  }
  const recent = Object.entries(state.reminded).filter(([, at]) => now - at < 86_400_000);
  update({ reminded: Object.fromEntries([...recent, ...due.map(({ id }) => [id, now])]) });
}

export function isRefreshDue(now = Date.now()) {
  const interval = state.settings.autoRefresh * 60_000;
  return interval > 0 && now - (state.sync.refreshedAt ?? 0) >= interval && (activeTerms().length > 0 || hasLinks());
}
export function startTimers() {
  const check = () => { if (isRefreshDue()) refresh(); };
  // Only one tab reminds, or every open one would.
  const remindOnce = () => (navigator.locks ? navigator.locks.request("oshireader-remind", { ifAvailable: true }, (lock) => lock && remind()) : remind());
  setInterval(() => { check(); remindOnce(); }, 60_000);
  document.addEventListener("visibilitychange", () => { if (!document.hidden) check(); });
  check();
  remindOnce();
}
