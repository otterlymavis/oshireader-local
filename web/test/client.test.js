// The browser side, with just enough of a browser around it. Importing
// store.js or refresh.js with another query string gives a second tab.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

// MARK: a small browser

const tick = () => new Promise((resolve) => setImmediate(resolve));
const settle = async () => { for (let count = 0; count < 80; count += 1) await tick(); };
const database = { rows: new Map(), last: Promise.resolve() };
const answer = (value) => { const request = {}; setImmediate(() => { request.result = value?.(); request.onsuccess?.(); }); return request; };
globalThis.indexedDB = { open: () => answer(() => ({
  // Like the real thing: transactions run one after another, in the order made.
  transaction: () => {
    const transaction = {}, before = database.last;
    let open = 0;
    const run = (work) => {
      const request = {};
      open += 1;
      before.then(tick).then(() => { request.result = work(); request.onsuccess?.(); return tick(); }).then(() => { open -= 1; if (!open) { finish(); transaction.oncomplete?.(); } });
      return request;
    };
    let finish;
    database.last = new Promise((resolve) => { finish = resolve; });
    transaction.objectStore = () => ({ get: (key) => run(() => structuredClone(database.rows.get(key))), put: (value, key) => { const copy = structuredClone(value); return run(() => database.rows.set(key, copy)); } });
    return transaction;
  },
})) };
const tabs = new Set();
globalThis.BroadcastChannel = class { constructor() { tabs.add(this); } postMessage(data) { for (const tab of tabs) if (tab !== this) setImmediate(() => tab.onmessage?.({ data })); } };
globalThis.matchMedia = () => ({ matches: false });
const locks = { held: Promise.resolve(), isHeld: false, async request(name, { ifAvailable }, work) {
  if (ifAvailable && this.isHeld) return work(null);
  const before = this.held;
  let free;
  this.held = new Promise((resolve) => { free = resolve; });
  await before;
  this.isHeld = true;
  try { return await work({}); } finally { this.isHeld = false; free(); }
} };
Object.defineProperty(globalThis, "navigator", { configurable: true, value: { languages: ["en"], locks } });
globalThis.document = Object.assign(new EventTarget(), { hidden: false, activeElement: null, documentElement: {} });

const store = await import("../public/js/store.js"), other = await import("../public/js/store.js?tab=2");
const refresher = await import("../public/js/refresh.js");
const { importBackup, exportBackup, emptyState, MAX_SAVED } = await import("../public/js/backup.js");
const { eventPost } = await import("../public/js/schedule.js");
const { stableID } = await import("../public/js/core.js");
const { mergeChange } = await import("../public/js/merge.js");
const { readerHistory } = await import("../public/js/reader-history.js");
const { paint, html } = await import("../public/js/ui.js");
await store.openStore();
await other.openStore();

const now = new Date().toISOString().replace(/\.\d+Z$/, "Z");
const post = (id, keyword = "A") => ({ id, platform: "youtube", url: `https://e.com/${id}`, title: `${keyword} ${id}`, content_text: null, author: null, thumbnail_url: null, media_type: "video", published_at: now, watch_term_keyword: keyword, fetched_at: now, source: null });
const term = (keyword) => store.state.terms.find((row) => row.keyword === keyword);
const reset = async () => { await store.clearAll(); await settle(); };

// MARK: storage

test("two tabs keep each other's changes", async () => {
  await reset();
  const event = { id: "manual:1", keyword: "A", title: "t", kind: "live", date: Date.now() + 1e8, isAllDay: false, isDeadline: false, isManual: true, isHidden: false };
  await store.update({ events: [event] });
  await settle();
  assert.equal(other.state.events.length, 1);
  // Both change the list before either has heard from the other.
  store.update({ events: [{ ...event, ticketStatus: "won" }] });
  other.update({ events: [...other.state.events, { ...event, id: "auto:2", isManual: false }] });
  store.setSetting("days", 90);
  other.setSetting("language", "ja");
  await settle();
  for (const { state } of [store, other]) {
    assert.deepEqual(state.events.map(({ id, ticketStatus }) => [id, ticketStatus]), [["manual:1", "won"], ["auto:2", undefined]]);
    assert.deepEqual([state.settings.days, state.settings.language], [90, "ja"]);
  }
  assert.deepEqual(database.rows.get("events"), store.state.events);
  // Clearing is meant to drop the other tab's rows too.
  other.update({ hidden: ["x"] });
  await store.clearAll();
  await settle();
  assert.deepEqual([store.state.events, other.state.events, other.state.hidden], [[], [], []]);
});
test("quick changes in one tab all arrive", async () => {
  await reset();
  for (let index = 0; index < 5; index += 1) store.addTerm(`k${index}`, {});
  await settle();
  assert.deepEqual(other.state.terms.map(({ keyword }) => keyword), ["k0", "k1", "k2", "k3", "k4"]);
});
test("merging a change", () => {
  const row = (id, fields) => ({ id, ...fields });
  assert.deepEqual(mergeChange("saved", [row(1), row(2)], [row(3), row(2)], [row(4), row(1), row(2, { x: 1 })]), [row(3), row(4), row(2, { x: 1 })]);
  // Removed elsewhere stays removed, even if this tab touched it.
  assert.deepEqual(mergeChange("events", [row(1, { a: 1 })], [row(1, { a: 2 })], []), []);
  assert.deepEqual(mergeChange("hidden", ["a"], ["a", "b"], ["a", "c"]), ["a", "b", "c"]);
  assert.deepEqual(mergeChange("log", { expenses: [], dates: {} }, { expenses: [row(1)], dates: {} }, { expenses: [row(2)], dates: { A: 1 } }), { expenses: [row(1), row(2)], dates: { A: 1 } });
  assert.deepEqual(mergeChange("feed", [], [post("x", "A")], [post("x", "B")]).length, 2);
});
test("unfollowing keeps the oshi's dates", async () => {
  await reset();
  store.addTerm("A", {});
  const dates = { since: { year: 2020, month: 1, day: 2 }, birthday: { year: 2000, month: 3, day: 4 } };
  store.setDates("A", dates);
  await store.removeTerm(term("A").id);
  assert.deepEqual(store.state.log.dates, { A: dates });
  assert.equal(store.allEvents().length, 0);
});
test("turning off a keyword's only source gives it all of them", async () => {
  await reset();
  store.addTerm("A", { source_mode: "selected", selected_platforms: ["youtube"] });
  store.addTerm("B", { source_mode: "selected", selected_platforms: ["youtube", "news"] });
  await store.setSubscribed(store.state.subscribed.filter((id) => id !== "youtube"));
  assert.deepEqual(["A", "B"].map((keyword) => [term(keyword).source_mode, term(keyword).selected_platforms]), [["all", []], ["selected", ["news"]]]);
});
test("saved posts stay within what a backup can hold", async () => {
  await reset();
  await store.update({ saved: Array.from({ length: MAX_SAVED }, (_, index) => ({ id: `s${index}`, url: "https://e.com/", title: "t", platform: "news", saved_at: now, source: null })) });
  await store.toggleSaved(post("new"));
  assert.deepEqual([store.state.saved.length, store.state.saved[0].id], [MAX_SAVED, "new"]);
  assert.equal(importBackup(JSON.parse(JSON.stringify(exportBackup(store.state))), emptyState()).saved.length, MAX_SAVED);
});
test("only switching a keyword's alerts on asks for notifications", () => {
  assert.equal(store.turnsAlertsOn({ notify_on_new: true }, { notify_on_new: true }), false);
  assert.equal(store.turnsAlertsOn({ notify_on_new: false }, { notify_on_new: true }), true);
  assert.equal(store.turnsAlertsOn(undefined, { notify_on_new: true }), true);
  assert.equal(store.turnsAlertsOn(undefined, { notify_on_new: false }), false);
});

// MARK: refreshing

/** Answers a refresh with `found(keyword)` for each keyword; `during` runs while it is open. */
function serve(found, during = async () => {}) {
  const asked = [];
  globalThis.fetch = async (path, { body }) => {
    const { terms } = JSON.parse(body);
    if (path !== "/api/refresh") return Response.json({ items: [] });
    asked.push(terms.map(({ keyword }) => keyword));
    await during(asked.length);
    const lines = terms.map(({ keyword }) => { const items = found(keyword); return { source: "youtube", keyword, items, outcome: items.length ? "received" : "noResults", failure: null }; });
    return new Response([...lines, { done: true }].map((line) => JSON.stringify(line) + "\n").join(""));
  };
  return asked;
}
test("a keyword added during a refresh is read right after it", async () => {
  await reset();
  store.addTerm("A", {});
  let second;
  const asked = serve(() => [], async (count) => {
    if (count > 1) return;
    store.addTerm("B", {});
    second = refresher.refresh({ isNew: true });
    refresher.refresh({ isNew: true });
    refresher.refresh();
  });
  await refresher.refresh();
  await second;
  await settle();
  assert.deepEqual(asked, [["A"], ["A", "B"]]);
  assert.equal(refresher.progress.isRunning, false);
});
test("the same without locks, as on plain http", async () => {
  await reset();
  navigator.locks = undefined;
  try {
    store.addTerm("A", {});
    let second;
    const asked = serve(() => [], async (count) => { if (count === 1) { store.addTerm("B", {}); second = refresher.refresh({ isNew: true }); } });
    await refresher.refresh();
    await second;
    assert.deepEqual(asked, [["A"], ["A", "B"]]);
  } finally { navigator.locks = locks; }
});
test("too many refreshes isn't called offline", async () => {
  await reset();
  store.addTerm("A", {});
  globalThis.fetch = async () => Response.json({ error: "rateLimited" }, { status: 429 });
  await refresher.refresh();
  assert.deepEqual([refresher.progress.isLimited, refresher.progress.isOffline], [true, false]);
  serve(() => []);
  await refresher.refresh();
  assert.equal(refresher.progress.isLimited, false);
});
test("links alone are refreshed too", async () => {
  await reset();
  assert.equal(refresher.isRefreshDue(), false);
  store.addCustomURL("https://example.com/news", "");
  assert.equal(refresher.isRefreshDue(), true);
  store.setSetting("autoRefresh", 0);
  assert.equal(refresher.isRefreshDue(), false);
  store.setSetting("autoRefresh", 30);
  store.setSubscribed(["news"]);
  assert.equal(refresher.isRefreshDue(), false);
});
test("a quiet keyword's first post is news, a new keyword's are not", async () => {
  await reset();
  refresher.progress.newMatches = 0;
  store.addTerm("A", { notify_on_new: true });
  serve(() => []);
  await refresher.refresh();
  store.addTerm("B", { notify_on_new: true });
  serve((keyword) => [post(`${keyword}1`, keyword)]);
  await refresher.refresh();
  assert.equal(refresher.progress.newMatches, 1);
  // Followed again, its posts are history once more.
  await store.removeTerm(term("A").id);
  store.addTerm("A", { notify_on_new: true });
  await refresher.refresh();
  assert.equal(refresher.progress.newMatches, 1);
});

// MARK: alerts, reader and schedule

test("a tapped alert says what to open", async () => {
  const handlers = {}, sent = [], opened = [];
  const client = { postMessage: (data) => sent.push(data), focus: async () => "focused" };
  let clients = [client];
  vm.runInNewContext(readFileSync(new URL("../public/sw.js", import.meta.url), "utf8"), { self: { addEventListener: (name, handler) => { handlers[name] = handler; }, clients: { matchAll: async () => clients, openWindow: async (url) => opened.push(url) } }, encodeURIComponent, JSON });
  const target = { keyword: "乃木坂46", post: "youtube:1::乃木坂46" };
  const tap = async (data) => { let work; handlers.notificationclick({ notification: { close() {}, data }, waitUntil: (promise) => { work = promise; } }); await work; };
  await tap(target);
  assert.deepEqual(JSON.parse(JSON.stringify(sent)), [{ open: target }]);
  clients = [];
  await tap(target);
  assert.deepEqual(refresher.alertTarget(opened[0].slice(1)), target);
  for (const hash of ["", "#open=%", "#open={", "#other"]) assert.equal(refresher.alertTarget(hash), null, hash);
});
test("an alert shown by the service worker carries its target", async () => {
  await reset();
  const shown = [];
  globalThis.window = globalThis;
  globalThis.Notification = class { static permission = "granted"; constructor() { throw new TypeError("Illegal constructor"); } };
  navigator.serviceWorker = { ready: Promise.resolve({ showNotification: (title, options) => shown.push([title, options.data]) }) };
  document.hidden = true;
  try {
    store.setSetting("notifications", true);
    store.addTerm("A", { notify_on_new: true });
    serve(() => []);
    await refresher.refresh();
    serve((keyword) => [post("1", keyword)]);
    await refresher.refresh();
    await settle();
    assert.deepEqual(shown, [["A", { keyword: "A", post: "1::A" }]]);
  } finally { document.hidden = false; delete globalThis.Notification; delete navigator.serviceWorker; }
});
test("an article opened while Back is under way stays open", () => {
  const entries = [null];
  let isReading = false, isNarrow = true, backs = 0;
  const history = { get state() { return entries.at(-1); }, pushState: (state) => entries.push(state), back: () => { backs += 1; } };
  const back = readerHistory({ history, isNarrow: () => isNarrow, isReading: () => isReading, leave: () => { isReading = false; } });
  const arrive = () => { entries.pop(); back.popped(); };
  const open = () => { back.opening(); isReading = true; }, close = () => { isReading = false; back.closed(); };
  open(); close(); open();
  arrive();
  assert.deepEqual([isReading, entries.length, backs], [true, 2, 1]);
  arrive();
  assert.deepEqual([isReading, entries.length], [false, 1]);
  // Closed twice before Back is done: still only one step back.
  open(); close(); open(); close();
  arrive();
  assert.deepEqual([isReading, entries.length, backs], [false, 1, 2]);
  isNarrow = false;
  open(); close();
  assert.deepEqual([entries.length, backs], [1, 2]);
});
test("a post opened from the schedule has the id its source gives it", () => {
  const event = (platform, url) => ({ id: "auto:A|tv|20270101|day", keyword: "A", title: "t", platform, url });
  const id = (...input) => eventPost(event(...input), []).id;
  assert.equal(id("news", "https://e.com/1"), `news:${stableID("https://e.com/1")}`);
  assert.equal(id("youtube", "https://www.youtube.com/watch?v=abc-_1"), "youtube:abc-_1");
  assert.equal(id("niconico", "https://www.nicovideo.jp/watch/sm9"), "niconico:sm9");
  assert.equal(id("tver", "https://tver.jp/episodes/ep1"), "tver:ep1");
  assert.equal(id("note", "https://note.com/someone/n/n12ab"), "note:n12ab");
  assert.match(id(undefined, "https://e.com/1"), /^web:\d+$/);
  const inFeed = post("1");
  assert.equal(eventPost(event("youtube", inFeed.url), [inFeed]), inFeed);
});
test("nothing is redrawn around a word being composed", () => {
  // Events here come from the document itself, so it stands in for the field.
  const area = (field) => ({ innerHTML: "", contains: (node) => node === field, querySelectorAll: () => [], querySelector: () => null });
  const search = area(document), reader = area({});
  paint(search, html`one`);
  document.dispatchEvent(new Event("compositionstart"));
  for (const element of [search, reader]) paint(element, html`two`);
  assert.deepEqual([search.innerHTML, reader.innerHTML], ["one", "two"]);
  document.dispatchEvent(new Event("compositionend"));
  paint(search, html`two`);
  assert.equal(search.innerHTML, "two");
});
