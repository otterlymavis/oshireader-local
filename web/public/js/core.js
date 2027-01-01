// Pure feed logic shared by the browser and the server. A port of the iOS
// app's Models / PlatformRegistry / LocalDB rules: ids, merging and filtering
// must behave the same, because backups move between the two.

// MARK: platforms

const define = (id, name, icon, accent, extra = {}) => ({ id, name, icon, accent, aliases: [id], site: null, locale: "ja", strict: false, forum: false, ...extra });
const site = (domain, extra = {}) => ({ site: domain, strict: true, ...extra });

export const PLATFORMS = [
  define("youtube", "YouTube", "📹", "#ff3b30"),
  define("niconico", "NicoNico", "💬", null),
  define("tver", "TVer", "📺", "#007aff"),
  define("twitter", "X", "𝕏", null, { aliases: ["twitter", "x"] }),
  define("note", "Note", "📝", "#1ab380"),
  define("girlschannel", "GirlsChannel", "👭", "#ff2d55", site("girlschannel.net", { forum: true })),
  define("5ch", "5ch", "💬", "#f08000", site("5ch.net", { forum: true })),
  define("news", "General News", "📰", "#af52de"),
  define("yahoonews", "YahooNews", "🇯🇵", "#db0000", site("news.yahoo.co.jp", { aliases: ["yahoonews", "news:yahoo_ent"] })),
  define("mdpr", "ModelPress", "💅", "#ff2d55", site("mdpr.jp", { aliases: ["mdpr", "news:mdpr"] })),
  define("oricon", "Oricon", "🎤", "#db1f38", site("oricon.co.jp")),
  define("smartnews", "SmartNews", "📰", "#cc0000", site("smartnews.com")),
  define("ameblo", "Ameblo", "✏️", "#f56a00", site("ameblo.jp")),
  define("aera", "AERA dot.", "📝", "#004594", site("dot.asahi.com")),
  define("hochi", "Hochi", "🏅", "#d11a1a", site("hochi.news")),
  define("sponichi", "Sponichi", "⚽", "#004599", site("sponichi.co.jp")),
  define("livedoor", "Livedoor", "🔴", "#e00033", site("news.livedoor.com")),
  define("mantanweb", "Mantan Web", "🎌", "#128740", site("mantan-web.jp")),
  define("realsound", "Real Sound", "🎧", "#2e5cb8", site("realsound.jp")),
  define("cinemacafe", "CinemaCafe", "🎬", "#8f33a3", site("cinemacafe.net")),
  define("thetv", "TheTV", "📺", "#055cc7", site("thetv.jp")),
  define("natalie", "Natalie", "🎵", "#db2438", site("natalie.mu")),
  define("billboardjapan", "Billboard Japan", "📈", "#0d61b8", site("billboard-japan.com")),
  define("soompi", "Soompi", "🇰🇷", "#bd294d", site("soompi.com", { locale: "en" })),
  define("allkpop", "allkpop", "🎤", "#7a3db3", site("allkpop.com", { locale: "en" })),
  define("kpopofficial", "KpopOfficial", "🗓️", "#0a858a", site("kpopofficial.com", { locale: "en" })),
  define("barks", "BARKS", "🎸", null, site("barks.jp")),
  define("custom", "Custom Feeds", "🌐", "#b784a7"),
];
const BY_ID = new Map(PLATFORMS.map((platform) => [platform.id, platform]));
const ALIASES = new Map(PLATFORMS.flatMap((platform) => platform.aliases.map((alias) => [alias, platform.id])));

export function normalizePlatform(raw) {
  const id = String(raw ?? "").trim().toLowerCase();
  return ALIASES.get(id) ?? (id.startsWith("news:") ? "news" : id);
}
export const platformOf = (raw) => BY_ID.get(normalizePlatform(raw));
export const normalizePlatforms = (ids) => [...new Set((ids ?? []).map(normalizePlatform))].filter((id) => BY_ID.has(id));
export const ALL_PLATFORM_IDS = PLATFORMS.map((platform) => platform.id);

// MARK: dates and text

export const DAY = 24 * 3600 * 1000;
export const MAX_LOOKBACK_DAYS = 180;

/** Milliseconds, or null. A timestamp without a zone is UTC, as on iOS. */
export function parseDate(value) {
  const match = /^(\d{4}-\d\d-\d\d)T(\d\d:\d\d:\d\d)(\.\d+)?(Z|[+-]\d\d:?\d\d)?$/.exec(String(value ?? ""));
  if (!match) return null;
  const zone = (match[4] ?? "Z").replace(/^([+-]\d\d)(\d\d)$/, "$1:$2");
  const time = Date.parse(`${match[1]}T${match[2]}${(match[3] ?? "").slice(0, 4)}${zone}`);
  return Number.isNaN(time) ? null : time;
}
export const isoString = (time = Date.now()) => new Date(time).toISOString().replace(/\.\d+Z$/, "Z");

const ENTITIES = { amp: "&", quot: '"', apos: "'", nbsp: " ", lt: "<", gt: ">", hellip: "…", mdash: "—", ndash: "–", middot: "·", laquo: "«", raquo: "»", ldquo: "“", rdquo: "”", lsquo: "‘", rsquo: "’", yen: "¥", copy: "©", reg: "®", trade: "™" };
export function decodeEntities(text) {
  return text.replace(/&(?:#(\d{1,7})|#x([0-9a-f]{1,6})|(\w{2,8}));/gi, (whole, decimal, hex, name) => {
    if (name) return ENTITIES[name.toLowerCase()] ?? whole;
    const code = decimal ? Number(decimal) : parseInt(hex, 16);
    return code > 0 && code <= 0x10ffff && !(code >= 0xd800 && code <= 0xdfff) ? String.fromCodePoint(code) : "";
  });
}
export function cleanText(value) {
  if (value == null) return null;
  // Nothing after the last ">" can be a tag; looking there takes quadratic time.
  const text = String(value), end = text.lastIndexOf(">") + 1;
  return decodeEntities(text.slice(0, end).replace(/<[^>]+>/g, "") + text.slice(end)).replace(/\s+/g, " ").trim() || null;
}

/** A feed's HTML snippet as text; tags leave a space between words. */
export const plainText = (value) => cleanText(String(value ?? "").replace(/</g, " <")) ?? "";

/** `haystack` must already be lowercase. Several words match in any order. */
export function keywordMatches(haystack, keyword) {
  const needle = keyword.toLowerCase();
  if (!needle || haystack.includes(needle)) return true;
  const parts = needle.split(/\s+/).filter(Boolean);
  return parts.length > 1 && parts.every((part) => haystack.includes(part));
}

// MARK: post ids
// Saved and hidden posts store these ids, and so do backups from the iOS app.
// `test/fixtures/post-ids.json` holds the values the Swift code produces.

const TRACKING = new Set(["utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content", "fbclid", "gclid", "dclid", "mc_cid", "mc_eid", "igshid"]);
const PATH_UNSAFE = /[^A-Za-z0-9\-._~!$&'()*+,;=:@/]/gu;
const QUERY_UNSAFE = /[^A-Za-z0-9\-._~!$'()*+,;:@/?]/gu;
const percent = (char) => [...new TextEncoder().encode(char)].map((byte) => "%" + byte.toString(16).toUpperCase().padStart(2, "0")).join("");
const decodePercent = (text) => { try { return decodeURIComponent(text); } catch { return text; } };

export function canonicalURL(raw) {
  const match = /^([a-z][a-z0-9+.-]*):\/\/([^/?#]+)([^?#]*)(?:\?([^#]*))?(?:#.*)?$/i.exec(String(raw).trim());
  if (!match) return raw;
  let [, scheme, host, path, query] = match;
  // Foundation escapes a whole component that holds a character it can't contain.
  const repair = (text, unsafe) => (text.replace(/%[0-9a-f]{2}/gi, "").match(unsafe) ? text.replace(unsafe, percent) : text);
  path = repair(path, PATH_UNSAFE);
  if (path.length > 1) path = decodePercent(path).replace(/\/+$/, "").replace(PATH_UNSAFE, percent) || "/";
  if (query != null) {
    query = repair(query, /[^A-Za-z0-9\-._~!$&'()*+,;=:@/?]/gu);
    query = query.split("&").map((pair) => {
      const at = pair.indexOf("=");
      return at < 0 ? [decodePercent(pair)] : [decodePercent(pair.slice(0, at)), decodePercent(pair.slice(at + 1))];
    }).filter(([name]) => !TRACKING.has(name.toLowerCase()))
      .map((pair) => pair.map((text) => text.replace(QUERY_UNSAFE, percent)).join("=")).join("&");
  }
  return `${scheme.toLowerCase()}://${host.toLowerCase()}${path}${query ? "?" + query : ""}`;
}

export function fnv1a(text) {
  let hash = 14695981039346656037n;
  for (const byte of new TextEncoder().encode(text)) hash = ((hash ^ BigInt(byte)) * 1099511628211n) & 0xffffffffffffffffn;
  return hash;
}
export const stableID = (url) => String(fnv1a(canonicalURL(url)));
export const feedKey = (item) => `${item.id}::${item.watch_term_keyword}`;

// MARK: keywords

export const MAX_ALIASES = 5;
export function searchKeywords(term) {
  return [...new Set([term.keyword, ...(term.aliases ?? [])].map((value) => value.trim()).filter(Boolean))].slice(0, MAX_ALIASES + 1);
}
export function effectivePlatforms(term, subscribed) {
  const available = normalizePlatforms(subscribed);
  const selected = new Set(term.source_mode === "selected" ? normalizePlatforms(term.selected_platforms) : []);
  return selected.size ? available.filter((id) => selected.has(id)) : available;
}
export function makeTerm(keyword, fields = {}) {
  const selected = fields.source_mode === "selected" ? normalizePlatforms(fields.selected_platforms) : [];
  return {
    id: fields.id == null ? crypto.randomUUID().toUpperCase() : String(fields.id),
    keyword: keyword.trim(),
    collection_mode: fields.collection_mode === "media_only" ? "media_only" : "all_info",
    source_mode: selected.length ? "selected" : "all",
    selected_platforms: selected,
    is_active: fields.is_active ?? true,
    notify_on_new: fields.notify_on_new ?? false,
    aliases: searchKeywords({ keyword, aliases: fields.aliases ?? [] }).slice(1),
    created_at: fields.created_at ?? isoString(),
  };
}

// MARK: merging

export const MAX_FEED_ITEMS = 600;
const MAX_ALERT_AGE = 3 * DAY;
const VERIFIED_5CH = "2ch_sc_dat";
const filled = (value) => Boolean(value?.trim());

export function compareItems(a, b) {
  const order = (left, right) => (left < right ? -1 : left > right ? 1 : 0);
  return (parseDate(b.published_at) ?? -Infinity) - (parseDate(a.published_at) ?? -Infinity)
    || order(a.id, b.id) || order(a.watch_term_keyword, b.watch_term_keyword) || order(a.url, b.url);
}

const isSearchLink = (item) => item.id.toLowerCase().startsWith("search:") || Boolean(item.title?.trim().toLowerCase().startsWith("search:"));

function mergedDate(existing, incoming) {
  const before = parseDate(existing.published_at), after = parseDate(incoming.published_at);
  if (normalizePlatform(incoming.platform) === "custom") {
    if (incoming.source === "custom_url_published" && after != null) return incoming.published_at;
    if (existing.source === "custom_url_published" && before != null) return existing.published_at;
  }
  if (before == null) return incoming.published_at;
  return after != null && after >= before ? incoming.published_at : existing.published_at;
}

function mergeItem(existing, incoming) {
  const source = existing.source === "custom_url_published" && incoming.source === "custom_url" ? existing.source : incoming.source ?? existing.source;
  const longerTitle = incoming.title && (!existing.title || existing.title.includes("...") || incoming.title.length > existing.title.length + 8);
  const merged = {
    ...existing,
    title: longerTitle ? incoming.title : existing.title,
    content_text: incoming.content_text ?? existing.content_text,
    author: incoming.author ?? existing.author,
    thumbnail_url: incoming.thumbnail_url ?? existing.thumbnail_url,
    published_at: mergedDate(existing, incoming),
    fetched_at: incoming.fetched_at,
    source,
  };
  // A thread with newer replies: its title and address are refreshed too.
  const isActivity = normalizePlatform(incoming.platform) === "5ch" && incoming.source === VERIFIED_5CH
    && parseDate(incoming.published_at) > (parseDate(existing.published_at) ?? Infinity);
  if (isActivity) {
    if (filled(incoming.title)) merged.title = incoming.title;
    if (incoming.url) merged.url = incoming.url;
  }
  return { merged, isActivity };
}

/** Returns the new list plus what was added or has new replies. */
export function mergeFeed(current, incoming, { hidden = new Set(), subscribed = ALL_PLATFORM_IDS } = {}) {
  const map = new Map(current.map((item) => [feedKey(item), item]));
  const added = new Set(), active = new Set();
  for (const item of incoming) {
    const key = feedKey(item);
    if (hidden.has(key) || isSearchLink(item)) continue;
    const existing = map.get(key);
    if (!existing) {
      map.set(key, item);
      added.add(key);
      continue;
    }
    const { merged, isActivity } = mergeItem(existing, item);
    map.set(key, merged);
    if (isActivity) active.add(key);
  }
  const items = capFeed([...map.values()].sort(compareItems), current.length ? added : new Set(), subscribed);
  return {
    items,
    added: items.filter((item) => added.has(feedKey(item))),
    active: items.filter((item) => active.has(feedKey(item)) && !added.has(feedKey(item))),
  };
}

/** Keeps 600: new ones first, then a minimum per source, then the newest. */
export function capFeed(sorted, preserved, subscribed) {
  const keyed = new Map(sorted.map((item) => [feedKey(item), item]));
  if (keyed.size <= MAX_FEED_ITEMS) return [...keyed.values()];
  const kept = new Set();
  const keep = (key) => { if (kept.size < MAX_FEED_ITEMS) kept.add(key); };
  for (const key of keyed.keys()) if (preserved.has(key)) keep(key);
  for (const id of normalizePlatforms(subscribed).filter((id) => id !== "custom").sort()) {
    let left = platformOf(id).forum ? 25 : 8;
    for (const [key, item] of keyed) {
      if (!left) break;
      if (normalizePlatform(item.platform) !== id || kept.has(key)) continue;
      keep(key);
      left -= 1;
    }
  }
  for (const key of keyed.keys()) keep(key);
  return [...keyed].filter(([key]) => kept.has(key)).map(([, item]) => item);
}

/** Whether a new post is recent enough to alert about. */
export function isAlertable(item, { hideOldThreads = false, now = Date.now() } = {}) {
  if (item.source === "2ch_sc_thread_created") return false;
  const date = parseDate(item.published_at);
  const isRecent = date != null && now - date <= MAX_ALERT_AGE;
  if (item.source === VERIFIED_5CH) return isRecent;
  if (platformOf(item.platform)?.forum) return !hideOldThreads || isRecent;
  return date == null || isRecent;
}

// MARK: filtering

export function queryFeed({ items, terms, subscribed, hidden = new Set(), keyword = null, days = 30, hideOldThreads = false, now = Date.now() }) {
  const cutoff = days > 0 ? now - days * DAY : null;
  const aliases = new Map(terms.map((term) => [term.keyword, term.aliases ?? []]));
  const allowed = new Set(subscribed);
  const matching = items.filter((item) => {
    if (hidden.has(feedKey(item)) || isSearchLink(item)) return false;
    const platform = normalizePlatform(item.platform), definition = BY_ID.get(platform);
    if (platform === "yahoonews" && (item.title?.includes("https://") || item.content_text?.includes("https://"))) return false;
    // A thread's start date says little, unless the user hides old ones.
    const isExempt = !hideOldThreads && definition?.forum && item.source !== VERIFIED_5CH;
    if (cutoff != null && !isExempt && !(parseDate(item.published_at) >= cutoff)) return false;
    if (keyword && platform !== "custom" && item.watch_term_keyword !== keyword) return false;
    if ((definition?.strict || platform === "news" || platform === "tver") && item.watch_term_keyword) {
      const haystack = ((filled(item.title) ? item.title : item.content_text) ?? "").toLowerCase();
      if (![item.watch_term_keyword, ...(aliases.get(item.watch_term_keyword) ?? [])].some((word) => keywordMatches(haystack, word))) return false;
    }
    return !definition || allowed.has(platform);
  }).sort(compareItems);
  return keyword ? matching : withoutRepeats(matching);
}

function withoutRepeats(items) {
  const urls = new Set(), platformTitles = new Set(), articleTitles = new Set();
  const isNew = (set, key) => !key || (!set.has(key) && Boolean(set.add(key)));
  return items.filter((item) => {
    if (!isNew(urls, urlKey(item.url))) return false;
    const platform = normalizePlatform(item.platform), title = titleKey(item.title);
    if (!isNew(platformTitles, title && `${platform}|${title}`)) return false;
    const article = articleTitleKey(item.title);
    const isArticle = ["article", "text"].includes(item.media_type) || BY_ID.get(platform)?.strict;
    return !isArticle || article.length < 10 || isNew(articleTitles, article);
  });
}

const IGNORED_QUERY = new Set(["fbclid", "gclid", "yclid", "igshid", "mc_cid", "mc_eid", "ref", "ref_src", "spm", "oc", "hl", "gl", "ceid"]);
/** Drops www./m., the fragment, trailing slashes and tracking parameters. */
function cleanAddress(url) {
  url.hostname = url.hostname.replace(/^www\./, "").replace(/^m\./, "");
  url.hash = "";
  const pairs = [...url.searchParams].filter(([name]) => !name.toLowerCase().startsWith("utm_") && !IGNORED_QUERY.has(name.toLowerCase())).sort();
  const path = url.pathname.replace(/\/+$/, "");
  return `${url.protocol}//${url.host}${path || "/"}${pairs.length ? "?" + new URLSearchParams(pairs) : ""}`;
}
export function urlKey(raw) {
  let url;
  try { url = new URL(raw.trim()); } catch { return raw?.trim().toLowerCase() ?? ""; }
  if (!/^https?:$/.test(url.protocol)) return raw.trim().toLowerCase();
  const video = url.hostname === "youtu.be" ? url.pathname.slice(1)
    : /^(www\.|m\.)?youtube\.com$/.test(url.hostname) && url.pathname === "/watch" ? url.searchParams.get("v") : null;
  return video ? `youtube:${video}` : cleanAddress(url).replace(/^http:/, "https:");
}

const titleKey = (title) => (title ?? "").toLowerCase().replace(/[^\p{L}\p{M}\p{N}]/gu, "");
const PUBLISHER_WORDS = ["news", "ニュース", "新聞", "online", "web", "press", "times", "ナタリー", "モデルプレス", "oricon", "mdpr", "modelpress", "yahoo", "google"];
const isPublisher = (text) => Boolean(text) && text.length <= 40 && (PUBLISHER_WORDS.some((word) => text.includes(word)) || (text.length <= 14 && !text.includes(" ")));
/** The headline without "- Publisher", so one story from two outlets matches. */
export function articleTitleKey(title) {
  let text = cleanText(title)?.toLowerCase() ?? "";
  for (const separator of [" - ", " | ", "｜"]) {
    const at = text.lastIndexOf(separator);
    if (at < 0) continue;
    const head = text.slice(0, at).trim(), tail = text.slice(at + separator.length).trim();
    if (head.length >= 8 && isPublisher(tail)) { text = head; break; }
  }
  const tagged = /^(.{8,}?)\s*[(（]([^()（）]*)[)）]$/.exec(text);
  return titleKey(tagged && isPublisher(tagged[2].trim()) ? tagged[1] : text);
}

// MARK: custom links

export const MAX_CUSTOM_URLS = 200;
export function makeCustomURL(raw, title, addedAt = isoString()) {
  const trimmed = raw.trim();
  const isWeb = /^https?:\/\//i.test(trimmed);
  if (!isWeb && /^[a-z][a-z0-9+\-.]*:/i.test(trimmed) && !/^[a-z0-9.-]+:\d+([/?#].*)?$/i.test(trimmed)) return null;
  let url;
  try { url = new URL(isWeb ? trimmed : `https://${trimmed}`); } catch { return null; }
  if (!url.hostname.includes(".") || url.username || url.password) return null;
  const address = cleanAddress(url).replace(/^([^/]+\/\/[^/?]+)\/$/, "$1");
  return { id: `custom:${address}`, url: address, title: title?.trim() || null, added_at: addedAt };
}
export function makeAmebloBlog(raw, title, addedAt = isoString()) {
  const match = /^https?:\/\/(?:www\.)?ameblo\.jp\/([A-Za-z0-9_-]+)\/?(?:[?#].*)?$/i.exec(raw.trim());
  return match && { id: `ameblo:${match[1]}`, url: `https://ameblo.jp/${match[1]}`, amebaID: match[1], title: title?.trim() || null, added_at: addedAt };
}
