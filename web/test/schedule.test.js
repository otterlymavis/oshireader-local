// The cases of ios-swift/OshiReaderTests/ScheduleTests.swift.
import assert from "node:assert/strict";
import test from "node:test";
import * as schedule from "../public/js/schedule.js";

const now = Date.parse("2026-12-26T12:00:00Z"), HOUR = 3600_000;
const japan = (value) => Date.parse(`${value}:00+09:00`);
const read = (title, { body = null, keyword = "アイコ", published = "2026-12-26T00:00:00Z", source = null } = {}) => schedule.extractEvents({ id: "news:1", platform: "news", url: "https://example.com/1", title, content_text: body, published_at: published, watch_term_keyword: keyword, source }, [], now);
const kinds = (...input) => read(...input).map((event) => event.kind);
const first = (...input) => read(...input)[0]?.date;

test("reads dates, times and kinds", () => {
  const [tv] = read("アイコ 1月1日(金)午後7時放送");
  assert.deepEqual([tv.kind, tv.date, tv.isAllDay], ["tv", japan("2027-01-01T19:00"), false]);
  const [release] = read("アイコ写真集が２０２７年２月２２日（月）、小学館より発売決定！ - PR TIMES");
  assert.deepEqual([release.kind, release.date, release.isAllDay, release.title.includes("PR TIMES")], ["release", japan("2027-02-22T00:00"), true, false]);
  const [lottery] = read("アイコ FC先行:12月27日(日)12:00〜1月5日(火)23:59");
  assert.deepEqual([lottery.kind, lottery.isDeadline, lottery.opensAt, lottery.date], ["ticketLottery", true, japan("2026-12-27T12:00"), japan("2027-01-05T23:59")]);
  assert.deepEqual(kinds("アイコ チケット一般発売は1月16日10時から"), ["ticketSale"]);
  assert.deepEqual(kinds("アイコ 当落発表 1月8日 18:00"), ["ticketResult"]);
  const payment = read("アイコ 入金締切:1月10日(日)まで");
  assert.deepEqual([payment.length, payment[0].kind, payment[0].isDeadline], [1, "ticketPayment", true]);
  assert.deepEqual(kinds("アイコ 1月10日発売、1月20日放送"), ["release", "tv"]);
});
test("late hours, curtain times and runs", () => {
  assert.equal(first("アイコ 12月30日25:00放送"), japan("2026-12-31T01:00"));
  assert.equal(first("アイコ 12月30日深夜1時30分放送"), japan("2026-12-31T01:30"));
  assert.equal(first("アイコ 1/10(日) 開場17:00 開演18:00 東京公演"), japan("2027-01-10T18:00"));
  const [run] = read("アイコ 2月13日（土）、14日（日）ライブ開催");
  assert.deepEqual([run.date, run.endDate], [japan("2027-02-13T00:00"), japan("2027-02-14T00:00")]);
  assert.equal(first("アイコ 今夜11時から生配信"), japan("2026-12-26T23:00"));
  assert.deepEqual(read("アイコ 今夜11時から生配信", { source: "google_news_unverified_date" }), []);
  assert.equal(first("アイコ 今夜0時から配信開始"), japan("2026-12-27T00:00"));
  assert.equal(first("アイコ 今夜12時から配信開始"), japan("2026-12-27T00:00"));
  assert.equal(first("アイコ 今夜8時から生配信"), japan("2026-12-26T20:00"));
});
test("English announcements", () => {
  const [event] = read("Aiko to release new album on January 9 at 6 PM KST", { keyword: "Aiko" });
  assert.deepEqual([event.kind, event.date], ["release", japan("2027-01-09T18:00")]);
  assert.deepEqual(read("NCT's Mark 1st solo concert", { keyword: "Mark" }), []);
  assert.deepEqual(read("Jungkook 3 concert films", { keyword: "Jungkook" }), []);
  for (const month of ["Mar", "Mar.", "March"]) assert.equal(first(`Mark concert on ${month} 1st`, { keyword: "Mark" }), japan("2027-03-01T00:00"), month);
  assert.equal(first("Mark concert on Sept 9, 2027", { keyword: "Mark" }), japan("2027-09-09T00:00"));
});
test("ignores what isn't an upcoming event", () => {
  for (const title of ["アイコ 1月10日生まれ", "アイコ 12月24日に放送された", "アイコ 1月10日放送は中止", "アイコ 2勝1/2 発売", "アイコ ver 1.5 リリース", "アイコ 2027年1月に放送決定", "別の人 1月10日放送"]) assert.deepEqual(read(title), [], title);
  assert.deepEqual(kinds("アイコ新番組のお知らせ", { body: "1月10日 21:00放送" }), ["tv"]);
  assert.deepEqual(read("年末の過ごし方", { body: "アイコも出演。1月10日 21:00放送" }), []);
  assert.deepEqual(read("アイコ 1月10日放送", { published: "2026-01-05T00:00:00Z" }), []);
});
test("merging repeat reports", () => {
  const [run] = read("アイコ 2月13日（土）、14日（日）ライブ開催"), [timed] = read("アイコ 2月13日（土）18:00開演 ライブ");
  for (const order of [[run, timed], [timed, run]]) {
    const merged = order.reduce((events, event) => schedule.addEvent(event, events), []);
    assert.deepEqual(merged.map(({ date, endDate }) => [date, endDate]), [[japan("2027-02-13T18:00"), japan("2027-02-14T18:00")]]);
  }
  const event = (id, hours, isAllDay) => schedule.makeEvent({ id, keyword: "A", title: id, kind: "tv", date: japan("2027-01-10T00:00") + hours * HOUR, isAllDay });
  let events = schedule.addEvent(event("b", 0, true), [{ ...event("a", 0, true), isHidden: true }]);
  events = schedule.addEvent(event("c", 19, false), events);
  assert.deepEqual([events.length, events[0].isAllDay, events[0].isHidden], [1, false, true]);
  assert.equal(schedule.addEvent(event("d", 22, false), events).length, 2);
});
test("scans publishers, not forums, and leaves removed events removed", () => {
  const post = (platform) => ({ id: `${platform}:x`, platform, url: "https://example.com/x", title: "アイコ 2027年1月5日 20:00放送", published_at: "2026-12-26T00:00:00Z", watch_term_keyword: "アイコ" });
  const terms = [{ keyword: "アイコ" }], scan = (events, platform) => schedule.scanSchedule(events, [post(platform)], terms, new Set(), now);
  assert.equal(scan([], "5ch").length, 0);
  const found = scan([], "news");
  assert.equal(found.length, 1);
  assert.deepEqual(scan([{ ...found[0], isHidden: true }], "news").map((event) => event.isHidden), [true]);
});
test("upcoming, listed days and reminders", () => {
  const start = schedule.dayTime({ year: 2027, month: 1, day: 10 }), at = start + 36 * HOUR;
  const run = schedule.makeEvent({ id: "a", keyword: "A", title: "t", kind: "live", date: japan("2027-01-10T00:00"), isAllDay: true });
  assert.equal(schedule.isUpcoming(run, at), false);
  const longer = { ...run, endDate: japan("2027-01-12T00:00") };
  assert.equal(schedule.isUpcoming(longer, at), true);
  assert.deepEqual(schedule.listedDay(longer, at), { year: 2027, month: 1, day: 11 });
  assert.equal(schedule.isUpcoming({ ...run, isAllDay: false, isDeadline: true, date: at }, at + 1), false);

  const event = (hours, fields) => schedule.makeEvent({ id: "e", keyword: "A", title: "t", kind: "live", date: at + hours * HOUR, isManual: true, ...fields });
  const plan = (entry, { notify = false, lead = 30 } = {}) => schedule.planReminders([entry], [{ keyword: "A", notify_on_new: notify }], lead, at).map((reminder) => (reminder.at - at) / HOUR);
  assert.deepEqual(plan(event(5, { isManual: false })), []);
  assert.deepEqual(plan(event(5, { isManual: false }), { notify: true }), [4.5]);
  assert.deepEqual(plan(event(5, { isManual: false, reminder: true }), { lead: 0 }), [4.5]);
  assert.deepEqual(plan(event(5, { reminder: false }), { notify: true }), []);
  assert.deepEqual(plan(event(48, { isDeadline: true })), [24, 47.5]);
  assert.deepEqual(plan(event(0.2)), []);
});
test("calendar days", () => {
  assert.equal(schedule.supportDay({ since: { year: 2026, month: 12, day: 31 } }, { year: 2027, month: 1, day: 1 }), 2);
  const birthday = schedule.birthdayEvent("A", { birthday: { year: 2000, month: 2, day: 29 } }, "t", { year: 2027, month: 1, day: 1 });
  assert.deepEqual(schedule.eventDay(birthday), { year: 2027, month: 3, day: 1 });
  assert.equal(schedule.isValidDay({ year: 2027, month: 2, day: 29 }), false);
});
test("the cap never drops an upcoming event of the user's", () => {
  const rows = Array.from({ length: 6 }, (_, index) => schedule.makeEvent({ id: `${index}`, kind: "tv", date: now + (index + 1) * 24 * HOUR, isManual: index === 5 }));
  assert.deepEqual(schedule.capEvents(rows, 3, now).map(({ id }) => id), ["0", "1", "5"]);
});
