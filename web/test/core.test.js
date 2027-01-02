import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import * as core from "../public/js/core.js";
import { emptyState, exportBackup, importBackup } from "../public/js/backup.js";
import { translations, searchLinks } from "../scripts/sync-from-ios.mjs";
import storedTranslations from "../public/js/translations.js";
import storedLinks from "../public/js/search-links.js";

const now = Date.now(), ago = (days) => core.isoString(now - days * core.DAY);
const item = (id, fields = {}) => ({ id, platform: "youtube", url: `https://e.com/${id}`, title: `アイコ ${id}`, content_text: null, author: null, thumbnail_url: null, media_type: "article", published_at: ago(1), watch_term_keyword: "アイコ", fetched_at: ago(0), source: null, ...fields });
const query = (items, options = {}) => core.queryFeed({ items, terms: [{ keyword: "アイコ", aliases: ["Aiko"] }], subscribed: core.ALL_PLATFORM_IDS, ...options }).map(({ id }) => id);

test("post ids equal the iOS app's", () => {
  for (const [url, canonical, id] of JSON.parse(readFileSync(new URL("fixtures/post-ids.json", import.meta.url)))) {
    assert.equal(core.canonicalURL(url), canonical, url);
    assert.equal(core.stableID(url), id, url);
  }
  assert.equal(core.stableID("HTTPS://Example.com/concert/?id=7&utm_source=x#top"), "4950450235115894742");
  assert.equal(core.fnv1a("Aiko"), 3330768762578821193n);
});
test("platform names", () => {
  assert.deepEqual(["X", "news:mdpr", "news:other", "youtube"].map(core.normalizePlatform), ["twitter", "mdpr", "news", "youtube"]);
});
test("merging adds, updates and respects hidden posts", () => {
  const first = core.mergeFeed([], [item("a"), item("b")]);
  assert.equal(first.added.length, 2);
  const again = core.mergeFeed(first.items, [item("a", { title: "アイコ a with a longer headline" }), item("c"), item("d")], { hidden: new Set(["d::アイコ"]) });
  assert.deepEqual(again.added.map(({ id }) => id), ["c"]);
  assert.equal(again.items.find(({ id }) => id === "a").title, "アイコ a with a longer headline");
  const thread = { platform: "5ch", source: "2ch_sc_dat" };
  const active = core.mergeFeed([item("t", { ...thread, published_at: ago(3) })], [item("t", thread)]);
  assert.deepEqual([active.added.length, active.active.length], [0, 1]);
});
test("the feed keeps 600 posts and some of every source", () => {
  const many = Array.from({ length: 700 }, (_, index) => item(`y${index}`, { published_at: ago(index / 100) }));
  const { items } = core.mergeFeed([], [...many, item("old", { platform: "barks", published_at: ago(100) })]);
  assert.equal(items.length, 600);
  assert.ok(items.some(({ id }) => id === "old"));
});
test("filtering", () => {
  const posts = [item("a"), item("old", { published_at: ago(60) }), item("thread", { platform: "girlschannel", published_at: ago(60) }), item("other", { platform: "barks", title: "別の人" }), item("alias", { platform: "barks", title: "AIKO live" }), item("odd", { platform: "web" })];
  assert.deepEqual(query(posts).sort(), ["a", "alias", "odd", "thread"]);
  assert.deepEqual(query(posts, { hideOldThreads: true }).sort(), ["a", "alias", "odd"]);
  assert.deepEqual(query(posts, { days: 0, subscribed: ["youtube"] }).sort(), ["a", "odd", "old"]);
  assert.deepEqual(query(posts, { hidden: new Set(["a::アイコ"]) }).includes("a"), false);
});
test("one story is shown once", () => {
  const story = (id, title, url) => item(id, { platform: id, title, url });
  assert.equal(query([story("barks", "アイコが新曲を発表しました - BARKS", "https://a.com/1"), story("oricon", "アイコが新曲を発表しました", "https://b.com/2")]).length, 1);
  assert.equal(core.urlKey("https://youtu.be/abc"), core.urlKey("https://m.youtube.com/watch?v=abc&t=3"));
});
test("custom links", () => {
  assert.equal(core.makeCustomURL("www.Example.com/news/?utm_source=x").url, "https://example.com/news");
  for (const bad of ["javascript:alert(1)", "ftp://e.com", "localhost", "https://u:p@e.com", ""]) assert.equal(core.makeCustomURL(bad), null, bad);
  assert.equal(core.makeAmebloBlog("https://ameblo.jp/some-id/").amebaID, "some-id");
});
test("backups survive a round trip in the phone's format", () => {
  const state = { ...emptyState(), terms: [core.makeTerm("アイコ", { aliases: ["Aiko"] })], feed: [item("a")], phoneOnly: { wallpaper: "w", oshi_avatars: { アイコ: "https://e.com/a.png" }, compositions: { x: [1] } } };
  state.events = [{ id: "manual:1", keyword: "アイコ", title: "t", kind: "live", date: Date.UTC(2027, 0, 10), isAllDay: false, isDeadline: false, isManual: true, isHidden: false, ticketStatus: "won", paymentDueDay: { year: 2027, month: 1, day: 5 } }];
  state.log = { expenses: [{ id: "1", keyword: "アイコ", amount: 500, title: "x", category: "goods", day: { year: 2027, month: 1, day: 1 }, createdAt: Date.UTC(2027, 0, 1) }], dates: { アイコ: { since: { year: 2020, month: 1, day: 1 } } } };
  const file = JSON.parse(JSON.stringify(exportBackup(state)));
  assert.equal(file.schedule_events[0].date, (Date.UTC(2027, 0, 10) - Date.UTC(2001, 0, 1)) / 1000);
  assert.deepEqual(importBackup(file, emptyState()), { ...state, sourcesOrder: null });
  delete file.schedule_events;
  delete file.oshi_log;
  const older = importBackup(file, state);
  assert.deepEqual([older.events, older.log], [state.events, state.log]);
});
test("a backup without the log keeps the ticket details here", () => {
  const event = { id: "auto:1", keyword: "アイコ", title: "t", kind: "live", date: 8e8, isAllDay: true, isDeadline: false, isManual: false, isHidden: false };
  const plan = { venue: "V", ticketStatus: "won", paymentDueDay: { year: 2027, month: 1, day: 5 } };
  const current = { ...emptyState(), events: [{ ...event, ...plan }] };
  const file = { version: 2, terms: [{ keyword: "アイコ" }], schedule_events: [event, { ...event, id: "auto:2" }] };
  const [kept, unknown] = importBackup(file, current).events;
  assert.deepEqual([kept.venue, kept.ticketStatus, kept.paymentDueDay, unknown.venue], ["V", "won", plan.paymentDueDay, undefined]);
  // One with the log knows about tickets, so having none means none.
  assert.equal(importBackup({ ...file, oshi_log: {} }, current).events[0].ticketStatus, undefined);
  assert.equal(importBackup({ ...file, schedule_events: [{ ...event, ticketStatus: "paid" }] }, current).events[0].venue, undefined);
});
test("bad backups are refused, and unsafe addresses dropped", () => {
  assert.throws(() => importBackup({}, emptyState()), /backupInvalid/);
  assert.throws(() => importBackup({ version: 3, terms: [] }, emptyState()), /backupNewer/);
  assert.equal(importBackup({ version: 2, terms: [], feed_items: [item("a", { url: "javascript:alert(1)" })] }, emptyState()).feed.length, 0);
});
test("generated files match the Swift sources", () => {
  const swift = (path) => readFileSync(new URL(`../../ios-swift/OshiReader/${path}`, import.meta.url), "utf8");
  assert.deepEqual(storedTranslations, translations(swift("I18n.swift")), "run `npm run sync`");
  assert.deepEqual(storedLinks, searchLinks(swift("Views/SearchView.swift")), "run `npm run sync`");
});
