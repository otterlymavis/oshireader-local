// Reads dated announcements out of post text, and everything about the
// resulting events. A port of ScheduleExtractor / ScheduleMerger /
// ScheduleEvent / EventReminderScheduler. Dates are milliseconds here; an
// all-day event holds midnight in Japan and is read through `eventDay`.
import { DAY, cleanText, keywordMatches, normalizePlatform, parseDate, platformOf, feedKey, stableID } from "./core.js";

const HOUR = 3600 * 1000, MINUTE = 60 * 1000, JST = 9 * HOUR;
export const MAX_EVENTS = 500;
export const EVENT_KINDS = ["tv", "radio", "live", "stream", "release", "event", "ticketLottery", "ticketSale", "ticketResult", "ticketPayment", "other"];
export const TICKET_STATUSES = ["applied", "won", "paid", "lost"];
export const isTicketKind = (kind) => kind.startsWith("ticket");

// MARK: calendar days
// An OshiDay is {year, month, day} with no time zone.

const japanParts = (time) => { const date = new Date(time + JST); return { year: date.getUTCFullYear(), month: date.getUTCMonth() + 1, day: date.getUTCDate() }; };
export const japanMidnight = ({ year, month, day }) => Date.UTC(year, month - 1, day) - JST;
const startOfJapanDay = (time) => japanMidnight(japanParts(time));
export const localDay = (time = Date.now()) => { const date = new Date(time); return { year: date.getFullYear(), month: date.getMonth() + 1, day: date.getDate() }; };
export const dayTime = ({ year, month, day }, hour = 0) => new Date(year, month - 1, day, hour).getTime();
const utcDay = ({ year, month, day }) => Date.UTC(year, month - 1, day) / DAY;
export const daysBetween = (from, to) => utcDay(to) - utcDay(from);
export const addDays = (day, count) => { const date = new Date((utcDay(day) + count) * DAY); return { year: date.getUTCFullYear(), month: date.getUTCMonth() + 1, day: date.getUTCDate() }; };
export const isValidDay = (day) => Boolean(day) && [day.year, day.month, day.day].every(Number.isInteger) && day.year >= 1 && day.year <= 9999
  && day.month >= 1 && day.month <= 12 && addDays(day, 0).day === day.day && addDays(day, 0).month === day.month;
export const dayString = (day) => `${String(day.year).padStart(4, "0")}-${String(day.month).padStart(2, "0")}-${String(day.day).padStart(2, "0")}`;
export const parseDay = (text) => { const match = /^(\d{4})-(\d\d)-(\d\d)$/.exec(text ?? ""); return match ? { year: +match[1], month: +match[2], day: +match[3] } : null; };

// MARK: events

const calendarDay = (time, isAllDay) => (isAllDay ? japanParts(time) : localDay(time));
export const eventDay = (event) => calendarDay(event.date, event.isAllDay);
export function lastDay(event) {
  const first = eventDay(event), end = event.endDate == null ? first : calendarDay(event.endDate, event.isAllDay);
  return daysBetween(first, end) > 0 ? end : first;
}
/** A run already in progress is listed under today. */
export function listedDay(event, now = Date.now()) {
  const today = localDay(now), first = eventDay(event);
  return daysBetween(today, first) < 0 && daysBetween(today, lastDay(event)) >= 0 ? today : first;
}
export function isUpcoming(event, now = Date.now()) {
  if (event.isAllDay) return daysBetween(localDay(now), lastDay(event)) >= 0;
  if (event.isDeadline) return event.date >= now;
  return Math.max(event.endDate ?? -Infinity, event.date + HOUR) >= now;
}
export const daysLeft = (event, now = Date.now()) => daysBetween(localDay(now), listedDay(event, now));
export const compareEvents = (a, b) => a.date - b.date || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
export const isBirthday = (event) => event.id.startsWith("birthday:");
export const isForPlans = (event) => event.isManual || isTicketKind(event.kind) || event.kind === "live" || event.kind === "event";
export const isAttendable = (event) => event.isManual && !isBirthday(event) && ["live", "event"].includes(event.kind) && !["lost", "applied"].includes(event.ticketStatus);
export function ticketStep(event) {
  if (event.ticketStatus === "applied" && event.ticketResultDay) return { kind: "ticketResult", day: event.ticketResultDay };
  if (event.ticketStatus === "won" && event.paymentDueDay) return { kind: "ticketPayment", day: event.paymentDueDay };
  return null;
}
export const makeEvent = (fields) => ({ isAllDay: false, isDeadline: false, isManual: false, isHidden: false, ...fields });

export function supportDay(dates, today = localDay()) {
  return dates?.since && daysBetween(dates.since, today) >= 0 ? daysBetween(dates.since, today) + 1 : null;
}
export function birthdayEvent(keyword, dates, title, today = localDay()) {
  if (!dates?.birthday) return null;
  // 29 February becomes 1 March in a common year.
  const day = [today.year, today.year + 1].map((year) => addDays({ ...dates.birthday, year }, 0)).find((value) => daysBetween(today, value) >= 0);
  return makeEvent({ id: `birthday:${keyword}`, keyword, title, kind: "other", date: japanMidnight(day), isAllDay: true, isManual: true });
}

/** The id a source gives the post at `url`, so a saved one is known again. */
function postID(platform, url) {
  const own = { youtube: /[?&]v=([\w-]+)/, niconico: /nicovideo\.jp\/watch\/(\w+)/, tver: /tver\.jp\/\w+\/([\w-]+)/, twitter: /(?:x|twitter)\.com\/\w+\/status\/(\d+)/, note: /note\.com\/[^?#]*\/n\/(\w+)/ }[platform];
  return `${platform}:${own?.exec(url)?.[1] ?? stableID(url)}`;
}
/** The post behind an event; the feed may no longer hold it. */
export function eventPost(event, feed) {
  const platform = normalizePlatform(event.platform ?? "web");
  return feed.find((item) => item.url === event.url) ?? {
    id: postID(platform, event.url), platform, url: event.url, title: event.title, content_text: null, author: null, thumbnail_url: event.thumbnailURL ?? null, published_at: "", watch_term_keyword: event.keyword,
  };
}

// MARK: reading dates

const JAPANESE_DATE = /(?<![\d/.])(?:(20\d{2})\s*([年/.\-])\s*)?(1[0-2]|0?[1-9])\s*([月/.\-])\s*(3[01]|[12]\d|0?[1-9])(?![\d/.:])\s*(日(?!間|目|連続))?\s*(?:\(\s*([月火水木金土日]|mon|tue|wed|thu|fri|sat|sun)[^)]{0,8}\))?/gi;
const ENGLISH_DATE = /\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)(?:(?<=Jan)uary|(?<=Feb)ruary|(?<=Mar)ch|(?<=Apr)il|(?<=Jun)e|(?<=Jul)y|(?<=Aug)ust|(?<=Sep)t(?:ember)?|(?<=Oct)ober|(?<=Nov)ember|(?<=Dec)ember)?\.?\s+(3[01]|[12]\d|0?[1-9])(?:st|nd|rd|th)?\b(?:,?\s+(20\d{2}))?/g;
const RELATIVE_DAY = /(今日|本日|今夜|今晩|明日|あす)/g;
const TIME_AFTER = /^[^\d。!?~〜]{0,8}?(午前|午後|深夜|夜|よる|朝|am|pm)?\s*(\d{1,2})(?::([0-5]\d)|時(?!間)(?:([0-5]?\d)分|(半))?)/i;
const CURTAIN_TIME = /(?:開演|スタート)\s*[:/]?\s*()(\d{1,2})(?::([0-5]\d)|時(?!間)(?:([0-5]?\d)分|(半))?)/;
const ENGLISH_TIME_AFTER = /^[^\d.!?]{0,8}?(\d{1,2})(?::([0-5]\d))?\s*([ap])\.?m\b/i;
const ENGLISH_TIME_BEFORE = /(\d{1,2})(?::([0-5]\d))?\s*([ap])\.?m\.?\s*(?:KST|JST)?\s*(?:on\s+)?$/i;
const RANGE_CONNECTOR = /^\s*(?:から|[~〜–—\-])\s*$/;
const RANGE_DAY_ONLY = /^\s*(?:から|[~〜–—\-])\s*(3[01]|[12]\d|0?[1-9])日(?!間)/;
const LISTED_NEXT_DAY = /^\s*[、・,]\s*(3[01]|[12]\d|0?[1-9])日(?!間)/;
const RANGE_TIME_ONLY = /^\s*(?:から|[~〜–—\-])\s*()(\d{1,2})(?::([0-5]\d)|時(?!間)(?:([0-5]?\d)分|(半))?)/;
const UNTIL = /^[^\d。!?]{0,4}?(?:まで|締切|締め切り|〆切|必着)/;
const NOT_AN_EVENT = /^\s*(?:現在|時点|付|生まれ|に死去|に逝去)/;
const CANCELLED = /中止|延期|欠席|休演|見合わせ|cancell?ed|postponed/i;
const PUBLISHER_SUFFIX = /(?:\s+[-|]\s+[^-|]{1,40})?(?:\s+[-|])?\s*$/;

const CUE_KINDS = [
  ["ticketPayment", ["入金締切", "入金期限", "入金期間", "支払期限", "支払い期限", "支払期間", "支払い期間", "payment due"]],
  ["ticketResult", ["当落発表", "当落", "抽選結果", "当選発表", "結果発表"]],
  ["ticketLottery", ["抽選先行", "先行抽選", "最速先行", "FC先行", "ファンクラブ先行", "会員先行", "オフィシャル先行", "プレイガイド先行", "先行受付", "先行予約", "先行販売", "先行発売", "チケット先行", "先行は", "先行が", "抽選受付", "抽選申込", "受付期間", "申込期間", "エントリー", "presale", "pre-sale", "lottery"]],
  ["ticketSale", ["一般発売", "一般販売", "チケット発売", "チケット販売", "general sale", "tickets go on sale"]],
  ["stream", ["公開生配信", "独占生配信", "生配信", "ライブ配信", "無料配信", "見逃し配信", "アーカイブ配信", "プレミア公開", "生放送", "配信", "livestream", "live stream", "premiere"]],
  ["radio", ["ラジオ", "オールナイトニッポン", "radiko"]],
  ["tv", ["放送", "放映", "オンエア", "地上波", "出演", "airs", "broadcast"]],
  ["live", ["ライブ", "ライヴ", "コンサート", "ツアー", "公演", "開演", "ワンマン", "フェス", "concert", "tour"]],
  ["event", ["公開収録", "イベント", "ファンミーティング", "ファンミ", "握手会", "サイン会", "お渡し会", "特典会", "トークショー", "舞台挨拶", "舞台あいさつ", "開催", "集結", "登壇", "fan meeting", "fanmeeting"]],
  ["release", ["配信開始", "配信リリース", "先行配信", "リリース", "発売", "公開", "解禁", "刊行", "release", "drops"]],
];
const KIND_BY_CUE = new Map();
for (const [kind, words] of CUE_KINDS) for (const word of words) if (!KIND_BY_CUE.has(word.toLowerCase())) KIND_BY_CUE.set(word.toLowerCase(), kind);
const CUE = new RegExp([...KIND_BY_CUE.keys()].sort((a, b) => b.length - a.length).join("|"), "gi");

/** Full-width digits and punctuation to ASCII; katakana is left alone. */
const normalized = (text) => text.replace(/[！-～]/g, (char) => String.fromCharCode(char.charCodeAt(0) - 0xfee0)).replace(/　/g, " ");

export function extractEvents(item, aliases = [], now = Date.now()) {
  const title = cleanText(item.title), keyword = item.watch_term_keyword;
  if (!title || !keyword) return [];
  const haystack = title.toLowerCase();
  // Named in the title: a passing mention usually has someone else's dates.
  if (![keyword, ...aliases].some((word) => keywordMatches(haystack, word))) return [];
  const headline = title.replace(PUBLISHER_SUFFIX, "");
  const body = (cleanText(item.content_text) ?? "").slice(0, 3000);
  const published = parseDate(item.published_at) ?? now;
  // An index's date can be the day it was crawled, which would move "tonight".
  const allowsRelative = !item.source?.includes("google_news");
  let found = [];
  for (const text of [headline, body]) {
    for (const sentence of normalized(text).split(/[。!?\n]/)) {
      for (const draft of drafts(sentence, published, allowsRelative)) {
        if (Math.max(draft.date, draft.endDate ?? -Infinity) < startOfJapanDay(now) || draft.date > now + 400 * DAY) continue;
        found = addEvent(makeEvent({
          ...draft, id: automaticID(keyword, draft), keyword, title: headline,
          url: item.url, platform: item.platform, thumbnailURL: item.thumbnail_url ?? undefined,
        }), found);
        if (found.length === 6) return found;
      }
    }
  }
  return found;
}

function automaticID(keyword, { kind, date, isAllDay }) {
  const { year, month, day } = japanParts(date), clock = new Date(date + JST).toISOString().slice(11, 16).replace(":", "");
  return `auto:${keyword}|${kind}|${dayString({ year, month, day }).replaceAll("-", "")}|${isAllDay ? "day" : clock}`;
}

const instant = (day, time) => day + (time?.hour ?? 0) * HOUR + (time?.minute ?? 0) * MINUTE;
const closing = (hit, isAllDay) => (isAllDay ? hit.day : instant(hit.day, hit.time ?? { hour: 23, minute: 59 }));

function drafts(sentence, published, allowsRelative) {
  if (!/\d/.test(sentence) || CANCELLED.test(sentence)) return [];
  const cues = [...sentence.matchAll(CUE)];
  if (!cues.length) return [];
  const hits = dateHits(sentence, published, allowsRelative), result = [];
  const has = (...words) => words.some((word) => sentence.includes(word));
  for (let index = 0; index < hits.length;) {
    const hit = hits[index], next = hits[index + 1], tail = sentence.slice(hit.end);
    let endHit = null, unitEnd = hit.end, endTime = null, match;
    const closesWithNext = Boolean(next) && next.start >= hit.end && RANGE_CONNECTOR.test(sentence.slice(hit.end, next.start));
    if (closesWithNext) {
      endHit = next;
      unitEnd = next.end;
    } else if ((match = RANGE_DAY_ONLY.exec(tail) ?? LISTED_NEXT_DAY.exec(tail))) {
      const date = japanMidnight({ ...japanParts(hit.day), day: Number(match[1]) });
      if (date > hit.day && (RANGE_DAY_ONLY.test(tail) || date - hit.day <= DAY)) {
        unitEnd = hit.end + match[0].length;
        const time = TIME_AFTER.exec(sentence.slice(unitEnd));
        endHit = { day: date, time: time && clock(time) };
        unitEnd += time?.[0].length ?? 0;
      }
    } else if (hit.time && (match = RANGE_TIME_ONLY.exec(tail))) {
      endTime = clock(match);
      unitEnd = hit.end + match[0].length;
    }
    const segmentStart = index > 0 ? hits[index - 1].end : 0;
    index += closesWithNext ? 2 : 1;
    const segmentEnd = index < hits.length ? Math.max(unitEnd, hits[index].start) : sentence.length;

    const after = sentence.slice(unitEnd);
    if (NOT_AN_EVENT.test(after)) continue;
    let kind = nearestKind(cues, hit.start, unitEnd, segmentStart, segmentEnd);
    if (!kind) continue;
    if (kind === "release" && has("チケット")) kind = "ticketSale";
    if (["tv", "stream"].includes(kind) && has("ラジオ", "radiko", "オールナイトニッポン")) kind = "radio";
    if (kind === "event" && has("ライブ", "公演", "ツアー", "コンサート")) kind = "live";

    const isAllDay = !hit.time && !endHit?.time, start = instant(hit.day, hit.time);
    if (isTicketKind(kind) && kind !== "ticketResult" && endHit) {
      result.push({ kind, date: closing(endHit, isAllDay), opensAt: start, isAllDay, isDeadline: true });
      continue;
    }
    let endDate = endHit ? closing(endHit, isAllDay) : undefined;
    if (endTime) {
      endDate = instant(hit.day, endTime);
      if (endDate <= start) endDate += DAY;
    }
    const isDeadline = !endHit && (UNTIL.test(after) || kind === "ticketPayment");
    result.push(isDeadline && endTime
      ? { kind, date: endDate, opensAt: start, isAllDay: false, isDeadline: true }
      : { kind, date: start, ...(endDate != null && { endDate }), isAllDay, isDeadline });
  }
  return result;
}

function nearestKind(cues, unitStart, unitEnd, segmentStart, segmentEnd) {
  let best = null;
  for (const match of cues) {
    const start = match.index, length = match[0].length, end = start + length;
    if (start < segmentStart || end > segmentEnd) continue;
    let distance = 0;
    if (start >= unitEnd) distance = start - unitEnd;
    else if (end <= unitStart) distance = unitStart - end;
    if (distance > (start >= unitEnd ? 32 : 24)) continue;
    if (!best || distance < best.distance || (distance === best.distance && length > best.length)) best = { distance, length, kind: KIND_BY_CUE.get(match[0].toLowerCase()) };
  }
  return best?.kind;
}

function dateHits(sentence, published, allowsRelative) {
  const hits = [];
  for (const match of sentence.matchAll(JAPANESE_DATE)) {
    const [, yearText, , month, separator, day, dayMark, weekdayText] = match;
    const year = yearText && Number(yearText), weekday = weekdayText && weekdayNumber(weekdayText);
    let end = match.index + match[0].length;
    const time = TIME_AFTER.exec(sentence.slice(end));
    // "1/2" and "1.5" are usually not dates; ask for corroboration.
    const isExplicit = separator === "月" ? dayMark : separator === "/" ? year || weekday != null || time : year || (separator === "." && weekday != null);
    const date = isExplicit ? resolve(year, Number(month), Number(day), weekday, published) : null;
    if (date == null) continue;
    const clockTime = time && clock(time);
    if (clockTime) end += time[0].length;
    hits.push({ start: match.index, end, day: date, time: clockTime });
  }
  for (const match of sentence.matchAll(ENGLISH_DATE)) {
    const month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"].indexOf(match[1]) + 1;
    const date = resolve(match[3] && Number(match[3]), month, Number(match[2]), null, published);
    if (date == null) continue;
    let start = match.index, end = start + match[0].length, time = null, found;
    if ((found = ENGLISH_TIME_AFTER.exec(sentence.slice(end)))) { time = englishClock(found); end += found[0].length; }
    else if ((found = ENGLISH_TIME_BEFORE.exec(sentence.slice(0, start)))) { time = englishClock(found); start = found.index; }
    hits.push({ start, end, day: date, time });
  }
  if (allowsRelative) {
    for (const match of sentence.matchAll(RELATIVE_DAY)) {
      const end = match.index + match[0].length, found = TIME_AFTER.exec(sentence.slice(end)), time = found && clock(found);
      if (!time) continue;
      // "今夜0時" and "今夜1時" are past midnight; "今夜8時" is 20:00.
      if (["今夜", "今晩"].includes(match[0])) time.hour = time.hour < 5 ? time.hour + 24 : time.hour < 12 ? time.hour + 12 : time.hour === 12 ? 24 : time.hour;
      hits.push({ start: match.index, end: end + found[0].length, day: startOfJapanDay(published) + (["明日", "あす"].includes(match[0]) ? DAY : 0), time });
    }
  }
  hits.sort((a, b) => a.start - b.start);
  // "開場17:00 開演18:00": prefer the curtain time over the first clock.
  hits.forEach((hit, index) => {
    const match = CURTAIN_TIME.exec(sentence.slice(hit.start, hits[index + 1]?.start ?? sentence.length));
    hit.time = (match && clock(match)) || hit.time;
  });
  return hits;
}

/** The year an unmarked "1月10日" means: the one its weekday fits, else the nearest. */
function resolve(year, month, day, weekday, published) {
  const at = (value) => (isValidDay({ year: value, month, day }) ? japanMidnight({ year: value, month, day }) : null);
  if (year) return at(year);
  const thisYear = japanParts(published).year;
  const candidates = [thisYear - 1, thisYear, thisYear + 1].map(at).filter((value) => value != null);
  const nearest = (values) => [...values].sort((a, b) => Math.abs(a - published) - Math.abs(b - published))[0] ?? null;
  if (weekday != null) {
    const match = nearest(candidates.filter((value) => new Date(value + JST).getUTCDay() === weekday));
    if (match != null) return match;
  }
  return candidates.find((value) => value - published >= -60 * DAY && value - published <= 300 * DAY) ?? nearest(candidates);
}

function clock(match) {
  let hour = Number(match[2]);
  const marker = match[1]?.toLowerCase();
  if (hour > 29) return null;
  const minute = match[5] ? 30 : Number(match[3] ?? match[4] ?? 0);
  if (["午後", "pm", "夜", "よる"].includes(marker)) {
    if (hour < 12) hour += 12;
    else if (hour === 12 && marker !== "午後") hour = 24;
  } else if (marker === "深夜" && hour < 6) hour += 24;
  return { hour, minute };
}
function englishClock(match) {
  const hour = Number(match[1]);
  return hour >= 1 && hour <= 12 ? { hour: (hour % 12) + (match[3].toLowerCase() === "p" ? 12 : 0), minute: Number(match[2] ?? 0) } : null;
}
const weekdayNumber = (text) => ["日", "月", "火", "水", "木", "金", "土"].indexOf(text) >= 0
  ? ["日", "月", "火", "水", "木", "金", "土"].indexOf(text) : ["sun", "mon", "tue", "wed", "thu", "fri", "sat"].indexOf(text.toLowerCase());

// MARK: merging

const timed = (day, like) => startOfJapanDay(day) + (like - startOfJapanDay(like));

/** Folds repeat reports of one announcement into a single row. */
export function addEvent(incoming, events) {
  if (events.some((event) => event.id === incoming.id)) return events;
  const day = startOfJapanDay(incoming.date);
  const sameDay = events.filter((event) => event.keyword === incoming.keyword && event.kind === incoming.kind && startOfJapanDay(event.date) === day);
  if (!sameDay.length) return [...events, incoming];
  const replace = (target, fields) => events.map((event) => (event === target ? { ...event, ...fields } : event));
  // An untimed report can still say the run goes on for another day.
  if (incoming.isAllDay && incoming.endDate != null) {
    const automatic = sameDay.filter((event) => !event.isManual);
    if (automatic.length === 1 && automatic[0].endDate == null) {
      return replace(automatic[0], { endDate: automatic[0].isAllDay ? incoming.endDate : timed(incoming.endDate, automatic[0].date) });
    }
  }
  if (incoming.isAllDay || sameDay.some((event) => !event.isAllDay && event.date === incoming.date)) return events;
  // A report with a time refines the untimed row, keeping the user's choices.
  const untimed = sameDay.find((event) => event.isAllDay && !event.isManual);
  if (!untimed) return [...events, incoming];
  return replace(untimed, {
    date: incoming.date,
    endDate: incoming.endDate ?? (untimed.endDate == null ? undefined : timed(untimed.endDate, incoming.date)),
    opensAt: incoming.opensAt ?? untimed.opensAt,
    isAllDay: false, isDeadline: incoming.isDeadline, title: incoming.title, url: incoming.url, platform: incoming.platform,
    thumbnailURL: incoming.thumbnailURL ?? untimed.thumbnailURL,
  });
}

/** Over the limit: past rows go first, then the furthest found ones. Never an upcoming one of the user's. */
export function capEvents(events, limit = MAX_EVENTS, now = Date.now()) {
  if (events.length <= limit) return events;
  const droppable = events.flatMap((event) => {
    const isPast = !isUpcoming(event, now);
    if (event.isManual) return isPast ? [{ event, rank: 3, order: event.date }] : [];
    return [{ event, rank: isPast ? 0 : event.isHidden ? 2 : 1, order: isPast ? event.date : -event.date }];
  }).sort((a, b) => a.rank - b.rank || a.order - b.order);
  const dropped = new Set(droppable.slice(0, events.length - limit).map(({ event }) => event));
  return events.filter((event) => !dropped.has(event));
}

/** Scans posts and folds what they announce into the stored schedule. */
export function scanSchedule(events, items, terms, hidden, now = Date.now()) {
  const aliases = new Map(terms.map((term) => [term.keyword, term.aliases ?? []]));
  let merged = events.filter((event) => event.isManual || Math.max(event.date, event.endDate ?? -Infinity) > now - 2 * DAY);
  for (const item of items) {
    // Forum threads speculate about dates; only publishers are read.
    if (!aliases.has(item.watch_term_keyword) || hidden.has(feedKey(item)) || platformOf(item.platform)?.forum) continue;
    for (const event of extractEvents(item, aliases.get(item.watch_term_keyword), now)) merged = addEvent(event, merged);
  }
  return capEvents(merged, MAX_EVENTS, now);
}

// MARK: reminders

export const REMINDER_MINUTES = [0, 10, 30, 60, 180];
export function remindsOf(event, terms, lead) {
  const follows = terms.some((term) => term.keyword === event.keyword && term.notify_on_new);
  if (isBirthday(event)) return lead > 0 && follows;
  return event.reminder ?? (lead > 0 && event.ticketStatus !== "lost" && (event.isManual || follows));
}
export function planReminders(events, terms, leadMinutes, now = Date.now()) {
  const lead = (leadMinutes || 30) * MINUTE, plan = [];
  for (const event of events) {
    if (event.isHidden || !remindsOf(event, terms, leadMinutes)) continue;
    const times = [];
    if (event.isAllDay) {
      times.push(dayTime(eventDay(event), 9));
      if (event.isDeadline) times.push(dayTime(addDays(eventDay(event), -1), 9));
    } else {
      times.push(event.date - lead);
      if (event.isDeadline) times.push(event.date - DAY);
    }
    for (const at of times) plan.push({ id: `${event.id}-${at}`, at, event, step: null });
    const step = ticketStep(event);
    // The evening before and that morning, so there is time to pay.
    if (step) for (const at of [dayTime(addDays(step.day, -1), 20), dayTime(step.day, 9)]) plan.push({ id: `${event.id}-${step.kind}-${at}`, at, event, step });
  }
  return plan.filter(({ at }) => at > now).sort((a, b) => a.at - b.at);
}
