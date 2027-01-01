// One reader per source: a port of the iOS app's IngestionService. Every
// `read*` takes (ctx, keyword) and returns feed items; `ctx.note(error)`
// records why a source came back empty without stopping its fallbacks.
import { DAY, MAX_LOOKBACK_DAYS, PLATFORMS, cleanText, compareItems, decodeEntities, effectivePlatforms, isoString, keywordMatches, parseDate, searchKeywords, stableID } from "../public/js/core.js";
import { wholeTags } from "./html.js";
import { DESKTOP_UA, Limiter, SourceError, decode, get, getPublic, post } from "./http.js";
import { readFeed } from "./rss.js";

const LIMIT = 25;
const MAX_AGE = MAX_LOOKBACK_DAYS * DAY;
const UNVERIFIED = "google_news_unverified_date";
const googleLimiter = new Limiter(3, 200);
const bingLimiter = new Limiter(3);
const sourceLimiter = new Limiter(10);

// MARK: helpers

const makeItem = (platform, id, keyword, url, published, fields) => ({
  id: `${platform}:${id}`, platform, url, title: null, content_text: null, author: null, thumbnail_url: null, media_type: "article",
  ...fields, published_at: typeof published === "number" ? isoString(published) : published, watch_term_keyword: keyword, fetched_at: isoString(),
});
const matches = (keyword, ...texts) => keywordMatches(texts.filter(Boolean).join(" ").toLowerCase(), keyword);
const isFresh = (time) => time != null && time >= Date.now() - MAX_AGE && time <= Date.now() + DAY;
const finish = (items) => [...new Map([...items].reverse().map((item) => [item.id, item])).values()].sort(compareItems).slice(0, LIMIT);
const capture = (text, pattern) => pattern.exec(text)?.[1] ?? null;
const absolute = (value, base) => { try { return value ? new URL(value, base).href : null; } catch { return null; } };
/** "2026-12-19 20:00" and friends are Japan wall-clock times. */
const japanTime = (text) => { const time = Date.parse(`${text.replaceAll("/", "-").replace(" ", "T")}${text.length <= 10 ? "T00:00:00" : ""}+09:00`); return Number.isNaN(time) ? null : time; };
const json = (response) => { try { return JSON.parse(decode(response)); } catch { throw new SourceError("invalidPayload"); } };
const attempt = async (ctx, work) => { try { return await work(); } catch (error) { ctx.note(error); return null; } };

// Only these: a headline can hold a name in <angle brackets>.
const TITLE_TAGS = /<\/?(?:a|b|br|em|font|i|small|span|strong|sub|sup|u|wbr)\b[^<>]*>/gi;
export function cleanTitle(title, suffix) {
  return [/\s*\([^)]*ニュース\)\s*[-|]\s*Yahoo!ニュース\s*$/i, /\s*[-|]\s*Yahoo!ニュース\s*$/i, /\s*[-|]\s*(?:Bing|Google)\s*$/i, suffix]
    .filter(Boolean).reduce((text, pattern) => text.replace(pattern, ""), decodeEntities(title.replace(TITLE_TAGS, "")).replace(/\s+/g, " ").trim()).trim();
}

const rss = async (ctx, url, headers = {}) => readFeed(await get(url, { signal: ctx.signal, headers: { "User-Agent": DESKTOP_UA, ...headers } }));

/** The JSON object that starts at the first "{" after `marker`. */
export function objectAfter(text, marker) {
  const at = text.indexOf(marker), start = at < 0 ? -1 : text.indexOf("{", at + marker.length);
  if (start < 0) return null;
  let depth = 0, inString = false;
  for (let index = start; index < text.length; index += 1) {
    const char = text[index];
    if (inString) {
      if (char === "\\") index += 1;
      else if (char === '"') inString = false;
    } else if (char === '"') inString = true;
    else if (char === "{") depth += 1;
    else if (char === "}" && --depth === 0) {
      try { return JSON.parse(text.slice(start, index + 1)); } catch { return null; }
    }
  }
  return null;
}

// MARK: news search

const LOCALES = {
  ja: { google: { hl: "ja", gl: "JP", ceid: "JP:ja" }, bing: "ja-JP", language: "ja,en;q=0.9" },
  en: { google: { hl: "en", gl: "US", ceid: "US:en" }, bing: "en-US", language: "en,ko;q=0.9,ja;q=0.7" },
};

async function googleFeed(ctx, query, locale = "ja") {
  const url = `https://news.google.com/rss/search?${new URLSearchParams({ q: query, ...LOCALES[locale].google })}`;
  return googleLimiter.run(() => rss(ctx, url, { "Accept-Language": LOCALES[locale].language }));
}

function newsItems(entries, keyword, platform, { mediaType = "article", author = null, limit = LIMIT, suffix, source = "google_news" }) {
  const items = new Map();
  for (const entry of entries) {
    if (items.size >= limit) break;
    const title = cleanTitle(entry.title, suffix);
    if (!entry.link || !title || !isFresh(parseDate(entry.published)) || !matches(keyword, title)) continue;
    const item = makeItem(platform, stableID(entry.link), keyword, entry.link, entry.published, { title, content_text: entry.description || null, author, media_type: mediaType, source });
    if (!items.has(item.id)) items.set(item.id, item);
  }
  return [...items.values()];
}

/** Bing wraps the article address in a redirect of its own. */
export function unwrapBing(value) {
  try {
    const url = new URL(value), target = url.searchParams.get("url");
    if (/(^|\.)bing\.com$/i.test(url.hostname) && /\/news\/apiclick\.aspx$/i.test(url.pathname) && /^https?:\/\/[^/]/i.test(target?.trim() ?? "")) return target.trim();
  } catch { /* not an address */ }
  return value;
}

async function readNewsSearch(ctx, keyword, platform, query, options = {}) {
  const { locale = "ja" } = options;
  const entries = await attempt(ctx, () => googleFeed(ctx, query, locale));
  const items = newsItems(entries ?? [], keyword, platform, options);
  if (items.length) return items;
  const url = `https://www.bing.com/news/search?${new URLSearchParams({ q: query, format: "rss", mkt: LOCALES[locale].bing })}`;
  const found = await attempt(ctx, () => bingLimiter.run(() => rss(ctx, url, { "Accept-Language": LOCALES[locale].language })));
  const source = options.source === UNVERIFIED ? UNVERIFIED : "bing_news";
  return newsItems((found ?? []).map((entry) => ({ ...entry, link: unwrapBing(entry.link) })), keyword, platform, { ...options, source });
}

async function readNews(ctx, keyword) {
  const [search, nhk] = await Promise.all([
    attempt(ctx, () => googleFeed(ctx, `${keyword} when:${MAX_LOOKBACK_DAYS}d`)),
    attempt(ctx, () => rss(ctx, "https://www3.nhk.or.jp/rss/news/cat7.xml")),
  ]);
  return [
    ...newsItems(search ?? [], keyword, "news", { source: UNVERIFIED }),
    ...(nhk ?? []).filter((entry) => entry.link && isFresh(parseDate(entry.published)) && matches(keyword, entry.title, entry.description))
      .map((entry) => feedItem("news", entry, keyword, "curated_rss")),
  ];
}

/** Headlines announcing something with a date; read for the schedule only. */
export async function readScheduleNews(keyword, signal) {
  const query = `"${keyword}" (放送 OR 出演 OR 配信 OR 先行 OR 発売 OR ライブ OR チケット) when:60d`;
  return newsItems(await googleFeed({ signal }, query), keyword, "news", { limit: 100, source: UNVERIFIED });
}

// MARK: publisher feeds

const feedItem = (platform, entry, keyword, source, fields = {}) => makeItem(platform, stableID(entry.link), keyword, entry.link, entry.published, {
  title: cleanTitle(entry.title) || null, content_text: entry.description || null, author: entry.author, thumbnail_url: entry.thumbnail, source, ...fields,
});

const FEEDS = {
  aera: "https://dot.asahi.com/list/feed/rss4provider-all",
  hochi: "https://hochi.news/rss/index.xml",
  realsound: "https://realsound.jp/atom.xml",
  cinemacafe: "https://www.cinemacafe.net/rss20/index.rdf",
  billboardjapan: "https://www.billboard-japan.com/d_news/doc.xml",
  soompi: "https://www.soompi.com/feed",
  natalie: "https://natalie.mu/music/feed/news",
  barks: "https://barks.jp/feed/",
  kpopofficial: "https://kpopofficial.com/feed/",
};

async function readPublisher(ctx, keyword, platform) {
  // Natalie refuses browser agents. Its feed covers music only, so its site is
  // searched as well; KpopOfficial's is searched when the feed is stale.
  const headers = platform.id === "natalie" ? { "User-Agent": "curl/8.7.1" } : {};
  const search = () => readNewsSearch(ctx, keyword, platform.id, `${keyword} site:${platform.site}`, { locale: platform.locale, source: UNVERIFIED });
  let entries;
  try {
    entries = await rss(ctx, FEEDS[platform.id], headers);
  } catch (error) {
    ctx.note(error);
    // A publisher that answers "no" is left alone.
    return error.code === "authenticationRequired" && platform.id !== "natalie" ? [] : search();
  }
  const items = finish(entries.filter((entry) => entry.link && entry.published && matches(keyword, entry.title, entry.description, entry.author)).map((entry) => {
    // Real Sound writes Japan wall-clock times with a "Z".
    const published = platform.id === "realsound" ? isoString(parseDate(entry.published) - 9 * 3600 * 1000) : entry.published;
    return feedItem(platform.id, { ...entry, published }, keyword, "dedicated_rss");
  }));
  const isStale = !items.length || parseDate(items[0].published_at) < Date.now() - 10 * DAY;
  if (platform.id === "natalie" || (platform.id === "kpopofficial" && items.length && isStale)) return finish([...items, ...(await search())]);
  return items;
}

async function readRealSound(ctx, keyword, platform) {
  const response = await attempt(ctx, () => get(`https://realsound.jp/?${new URLSearchParams({ s: keyword })}`, { signal: ctx.signal }));
  const items = [];
  for (const [, block] of (response ? decode(response) : "").matchAll(/<article[^>]*class=["'][^"']*\bentry-summary\b[^"']*["'][^>]*>([\s\S]*?)<\/article>/gi)) {
    const link = /<h3[^>]*class=["'][^"']*\bentry-title\b[^"']*["'][^>]*>[\s\S]*?<a[^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/i.exec(block);
    const url = absolute(link?.[1], "https://realsound.jp/"), title = cleanText(link?.[2]);
    const date = capture(block, /<time[^>]*datetime=["']([^"']+)["']/i);
    const published = date && (/(Z|[+-]\d\d:?\d\d)$/.test(date) ? parseDate(date) : japanTime(date));
    const excerpt = cleanText(capture(block, /<[^>]*class=["'][^"']*\bentry-excerpt\b[^"']*["'][^>]*>([\s\S]*?)<\/[^>]+>/i));
    if (!url || !title || !isFresh(published) || !matches(keyword, title, excerpt)) continue;
    items.push(makeItem("realsound", stableID(url), keyword, url, published, {
      title, content_text: excerpt, source: "realsound_search",
      author: cleanText(capture(block, /<[^>]*class=["'][^"']*\bentry-author\b[^"']*["'][^>]*>([\s\S]*?)<\/[^>]+>/i)),
      thumbnail_url: absolute(capture(block, /<img[^>]*src=["']([^"']+)["']/i), "https://realsound.jp/"),
    }));
  }
  return items.length ? finish(items) : readPublisher(ctx, keyword, platform);
}

async function readAmeblo(ctx, keyword) {
  if (ctx.blogs.length) {
    const lists = await Promise.all(ctx.blogs.map(async (blog) => {
      const entries = await attempt(ctx, () => rss(ctx, `https://rssblog.ameba.jp/${blog.amebaID}/rss20.xml`));
      return (entries ?? []).filter((entry) => entry.link && entry.published && matches(keyword, entry.title, entry.description))
        .map((entry) => feedItem("ameblo", entry, keyword, "ameblo_rss", { author: blog.title ?? blog.amebaID }));
    }));
    return finish(lists.flat());
  }
  const response = await attempt(ctx, () => get(`https://search.ameba.jp/search/${encodeURIComponent(keyword)}.html`, { signal: ctx.signal }));
  const entries = objectAfter(response ? decode(response) : "", "window.__STATE__=")?.blogEntry?.blogEntryMap ?? {};
  const time = (value) => (typeof value === "number" ? value : parseDate(value));
  const items = Object.values(entries).flatMap((raw) => {
    const title = cleanText(raw?.entryTitle), content = cleanText(raw?.entryContent), blog = cleanText(raw?.blogTitle);
    const published = Math.max(...[raw?.entryUpdatedDatetime, raw?.updatedTime, raw?.updatedAt, raw?.entryCreatedDatetime, raw?.publishedTime].map((value) => time(value) ?? -Infinity));
    const url = raw?.amebaId ? `https://ameblo.jp/${raw.amebaId}/entry-${raw.entryId}.html` : raw?.url;
    if (!raw?.entryId || !title || !url || !isFresh(published) || !matches(keyword, title, content, blog)) return [];
    return [makeItem("ameblo", raw.entryId, keyword, url, published, {
      title: matches(keyword, title) || !content ? title : `${title} - ${content}`, content_text: content, author: blog, thumbnail_url: raw.firstImageUrl || null, source: "ameba_search",
    })];
  });
  return items.length ? finish(items) : readNewsSearch(ctx, keyword, "ameblo", `${keyword} site:ameblo.jp`, { source: UNVERIFIED });
}

async function readNote(ctx, keyword) {
  let failure = null;
  for (const tag of new Set([keyword, keyword.replace(/\s+/g, "")])) {
    try {
      const entries = await rss(ctx, `https://note.com/hashtag/${encodeURIComponent(tag)}/rss`);
      if (entries.length) {
        return entries.filter((entry) => entry.link && entry.published).slice(0, LIMIT).map((entry) => ({
          ...feedItem("note", entry, keyword, "note_rss", { content_text: cleanText(entry.description), author: null }), id: `note:${entry.link.split("/").filter(Boolean).at(-1)}`,
        }));
      }
    } catch (error) { failure = error; }
  }
  if (failure) ctx.note(failure);
  return [];
}

// MARK: pages

async function readModelPress(ctx, keyword) {
  const items = new Map();
  for (const page of [1, 2]) {
    const url = `https://mdpr.jp/search?${new URLSearchParams({ keyword, type: "article", page })}`;
    const response = await attempt(ctx, () => get(url, { signal: ctx.signal }));
    if (!response) break;
    const html = decode(response);
    for (const [, block] of html.matchAll(/<li class="p-articleListItem">([\s\S]*?)<\/li>/g)) {
      const link = absolute(capture(block, /<a href="([^"]+)" class="p-articleListItem__link">/), "https://mdpr.jp");
      const title = cleanText(capture(block, /<p class="p-articleListItem__title"><span>([\s\S]*?)<\/span>/));
      const published = japanTime(capture(block, /<time datetime="([^"]+)"/) ?? "");
      if (!link || !title || published == null || !matches(keyword, title)) continue;
      const item = makeItem("mdpr", stableID(link), keyword, link, published, { title, author: "ModelPress", thumbnail_url: absolute(cleanText(capture(block, /<img[^>]+src="([^"]+)"/)), link), source: "modelpress_search" });
      if (items.size < LIMIT) items.set(item.id, item);
    }
    if (items.size >= LIMIT || !html.includes(`page=${page + 1}`)) break;
  }
  return items.size ? finish(items.values()) : readNewsSearch(ctx, keyword, "mdpr", `${keyword} site:mdpr.jp`, { suffix: /\s*[-|]\s*モデルプレス\s*$/i });
}

async function readGirlsChannel(ctx, keyword) {
  const url = `https://girlschannel.net/topics/keyword/${encodeURIComponent(keyword)}/?date=`;
  const response = await attempt(ctx, () => get(url, { signal: ctx.signal }));
  const items = [];
  for (const [, path, block] of (response ? decode(response) : "").matchAll(/<li><a href="(\/topics\/\d+\/)">([\s\S]*?)<\/a><\/li>/g)) {
    const title = cleanText(capture(block, /<p class="title">([\s\S]*?)<\/p>/));
    const time = /(\d{4}\/\d\d\/\d\d)\([^)]*\)\s*(\d\d:\d\d)/.exec(capture(block, /<p class="time">([^<]+)<\/p>/) ?? "");
    const published = time && japanTime(`${time[1]} ${time[2]}`);
    if (!title || published == null || !matches(keyword, title)) continue;
    const link = absolute(path, url);
    items.push(makeItem("girlschannel", stableID(link), keyword, link, published, { title, media_type: "text", thumbnail_url: absolute(capture(block, /data-src="([^"]+)"/), url), source: "girlschannel_keyword" }));
  }
  return items.length ? finish(items) : readNewsSearch(ctx, keyword, "girlschannel", `${keyword} site:girlschannel.net`, { mediaType: "text", source: UNVERIFIED });
}

// MARK: 5ch (through 2ch.sc's subject lists)

const BOARDS = `toro/nogizaka tarte/keyakizaka46 awabi/akb tarte/akbsaloon tarte/world48 nozomi/idol awabi/uraidol anago/indieidol anago/netidol tarte/idolplus
anago/geino hayabusa3/mnewsalpha hayabusa3/mnewsplus anago/news5plus sweet/headline ai/newsalpha ai/newsplus nozomi/snsplus hayabusa3/news hayabusa3/news4viptasu
ikura/musicnews awabi/drama awabi/cinema anago/tvsaloon toro/tv awabi/tvd nozomi/nhkdrama anago/cm anago/actor anago/mendol toro/sfx maguro/fortune sweet/patisserie
anago/mass ai/kokusai nozomi/4649 anago/am awabi/musicj awabi/musicjm awabi/musicjf toro/musicjg awabi/music anago/streaming anago/sns`
  .split(/\s+/).map((entry) => { const [host, board] = entry.split("/"); return { host: `${host}.2ch.sc`, board }; });
const boardLimiter = new Limiter(4), threadLimiter = new Limiter(3);
const BOARD_HEADERS = { "User-Agent": "Monazilla/1.00 OshiReader/1.0", Accept: "text/plain,text/html;q=0.8,*/*;q=0.5" };
const shiftJIS = (response) => new TextDecoder("shift_jis").decode(response.body);

export function parseSubjects(text) {
  return text.split(/\r?\n/).flatMap((line) => {
    const match = /^(\d+)\.dat<>(.+?)\s*\((\d+)\)\s*$/.exec(line.trim()), title = cleanText(match?.[2]);
    return title ? [{ thread: match[1], title }] : [];
  });
}
/** When the newest reply was written. */
export function latestReply(text, now = Date.now()) {
  for (const line of text.split(/\r?\n/).reverse()) {
    const match = /(\d{4})\/(\d\d)\/(\d\d)\([^)]+\)\s+(\d\d:\d\d:\d\d)/.exec(line.split("<>")[2] ?? "");
    const time = match && Date.parse(`${match[1]}-${match[2]}-${match[3]}T${match[4]}+09:00`);
    if (time && time <= now + DAY) return time;
  }
  return null;
}

async function readFiveCh(ctx, keyword) {
  const deadline = Date.now() + 15_000;
  const load = async (url, cacheTime) => {
    const left = deadline - Date.now();
    return left > 0 && !ctx.signal?.aborted ? shiftJIS(await get(url, { headers: BOARD_HEADERS, timeout: Math.min(8000, left), attempts: 1, cacheTime })) : "";
  };
  const hits = (await Promise.all(BOARDS.map((board) => boardLimiter.run(async () => {
    const text = await load(`https://${board.host}/${board.board}/subject.txt`, 5 * 60_000).catch(() => "");
    return parseSubjects(text).filter(({ title }) => matches(keyword, title)).map((entry) => ({ ...board, ...entry }));
  })))).flat().sort((a, b) => Number(b.thread) - Number(a.thread)).slice(0, LIMIT);
  const items = await Promise.all(hits.map((hit) => threadLimiter.run(async () => {
    const latest = latestReply(await load(`https://${hit.host}/${hit.board}/dat/${hit.thread}.dat`).catch(() => ""));
    const created = /^\d{9,12}$/.test(hit.thread) && Number(hit.thread) * 1000 <= Date.now() + DAY ? Number(hit.thread) * 1000 : null;
    if (latest == null && created == null) return [];
    const url = `https://${hit.host}/test/read.cgi/${hit.board}/${hit.thread}/`;
    return [{ ...makeItem("5ch", hit.thread, keyword, url, latest ?? created, { title: hit.title, media_type: "text", source: latest == null ? "2ch_sc_thread_created" : "2ch_sc_dat" }), id: `2ch.sc:${hit.host}:${hit.board}:${hit.thread}` }];
  })));
  const found = finish(items.flat());
  return found.length ? found : readNewsSearch(ctx, keyword, "5ch", `${keyword} site:5ch.net`, { mediaType: "text", source: UNVERIFIED });
}

// MARK: video

const collect = (value, names, found = []) => {
  if (Array.isArray(value)) for (const child of value) collect(child, names, found);
  else if (value && typeof value === "object") for (const [key, child] of Object.entries(value)) names.includes(key) ? found.push(child) : collect(child, names, found);
  return found;
};
const runText = (value) => value?.simpleText ?? value?.content ?? (value?.runs?.map((run) => run.text).join("") || null);

/** "2 days ago", "3 か月前" → milliseconds. */
export function relativeDate(text, now = Date.now()) {
  const match = /(\d+)\s*(second|minute|hour|day|week|month|year|秒|分|時間|日|週間|週|[ヶか]月|年)/.exec((text ?? "").toLowerCase());
  const unit = match && { second: 1, 秒: 1, minute: 60, 分: 60, hour: 3600, 時間: 3600, day: 86400, 日: 86400, week: 604800, 週間: 604800, 週: 604800, month: 2592000, ヶ月: 2592000, か月: 2592000, year: 31536000, 年: 31536000 }[match[2]];
  return match ? now - Number(match[1]) * unit * 1000 : null;
}

async function readYouTube(ctx, keyword) {
  const items = (tree) => finish(collect(tree, ["videoRenderer", "videoWithContextRenderer"]).flatMap((video) => {
    const published = relativeDate(runText(video.publishedTimeText));
    if (!video.videoId || !isFresh(published)) return [];
    return [makeItem("youtube", video.videoId, keyword, `https://www.youtube.com/watch?v=${video.videoId}`, published, {
      title: runText(video.title) ?? runText(video.headline), content_text: runText(video.detailedMetadataSnippets?.[0]?.snippetText),
      author: runText(video.ownerText) ?? runText(video.shortBylineText), thumbnail_url: `https://i.ytimg.com/vi/${video.videoId}/mqdefault.jpg`, media_type: "video", source: "youtube_scrape",
    })];
  }));
  const headers = { "Accept-Language": "ja,ja-JP;q=0.9,en;q=0.8" };
  const body = JSON.stringify({ context: { client: { clientName: "WEB", clientVersion: "2.20260617.03.00", hl: "ja", gl: "JP" } }, query: keyword });
  const response = await attempt(ctx, () => post("https://www.youtube.com/youtubei/v1/search?prettyPrint=false", body, { signal: ctx.signal, timeout: 15_000, headers: { ...headers, "Content-Type": "application/json" } }));
  const found = response ? items(json(response)) : [];
  if (found.length) return found;
  const page = await attempt(ctx, () => get(`https://www.youtube.com/results?${new URLSearchParams({ search_query: keyword })}`, { signal: ctx.signal, timeout: 15_000, headers: { ...headers, "User-Agent": DESKTOP_UA } }));
  return page ? items(objectAfter(decode(page), "ytInitialData")) : [];
}

async function readNiconico(ctx, keyword) {
  const query = new URLSearchParams({ q: keyword, targets: "title", fields: "contentId,title,description,userId,channelId,startTime,thumbnailUrl", _sort: "-startTime", _limit: LIMIT, _context: "OshiReader" });
  const response = await attempt(ctx, () => get(`https://snapshot.search.nicovideo.jp/api/v2/snapshot/video/contents/search?${query}`, { signal: ctx.signal }));
  if (response) {
    const rows = (await attempt(ctx, () => json(response)))?.data;
    if (Array.isArray(rows)) {
      return rows.filter((row) => row?.contentId && parseDate(row.startTime) != null).map((row) => makeItem("niconico", row.contentId, keyword, `https://www.nicovideo.jp/watch/${row.contentId}`, parseDate(row.startTime), {
        title: row.title ?? null, content_text: row.description ?? null, author: row.userId ?? row.channelId ? String(row.userId ?? row.channelId) : null, thumbnail_url: row.thumbnailUrl ?? null, media_type: "video", source: "niconico_snapshot",
      }));
    }
    ctx.note(new SourceError("invalidPayload"));
  }
  return readNewsSearch(ctx, keyword, "niconico", `${keyword} site:nicovideo.jp`, { mediaType: "video", source: UNVERIFIED });
}

const TVER_HEADERS = { Origin: "https://tver.jp", Referer: "https://tver.jp/" };
const tverLimiter = new Limiter(4);
let tverToken = null;

/** "2025年放送", "6月5日(金)放送分", "5月29日(金) 18:29" → milliseconds. */
export function broadcastDate(label, now = Date.now()) {
  const year = /^(\d{4})年/.exec(label ?? ""), day = /(\d+)月(\d+)日/.exec(label ?? ""), time = /(\d+):(\d+)/.exec(label ?? "");
  if (year) return Date.UTC(Number(year[1]), 5, 1);
  if (!day) return null;
  const at = (value) => Date.UTC(value, day[1] - 1, Number(day[2]), Number(time?.[1] ?? 0), Number(time?.[2] ?? 0)) - 9 * 3600 * 1000;
  const thisYear = new Date(now).getUTCFullYear();
  return at(thisYear) > now + 7 * DAY ? at(thisYear - 1) : at(thisYear);
}
function tverDate(content) {
  for (const key of ["publishedAt", "publish_start", "deliveryStartAt", "broadcastDate", "airDate"]) {
    if (typeof content[key] === "number" && content[key] > 0) return content[key] * 1000;
    const time = typeof content[key] === "string" ? parseDate(content[key]) : null;
    if (time != null) return time;
  }
  return broadcastDate(content.broadcastDateLabel);
}

async function readTVer(ctx, keyword) {
  if (!tverToken || tverToken.expires < Date.now()) {
    const { result } = json(await post("https://platform-api.tver.jp/v2/api/platform_users/browser/create", "device_type=pc", { signal: ctx.signal, timeout: 15_000, headers: { ...TVER_HEADERS, "Content-Type": "application/x-www-form-urlencoded" } }));
    if (!result?.platform_uid || !result.platform_token) throw new SourceError("invalidPayload");
    tverToken = { platform_uid: result.platform_uid, platform_token: result.platform_token, expires: Date.now() + 30 * 60_000 };
  }
  const { platform_uid, platform_token } = tverToken;
  const query = new URLSearchParams({ platform_uid, platform_token, keyword, detail: "true", platform: "web", require_talent_data: "true", page: "1" });
  let data;
  try {
    data = json(await get(`https://platform-api.tver.jp/service/api/v1/callKeywordSearch?${query}`, { signal: ctx.signal, timeout: 15_000, headers: { ...TVER_HEADERS, "x-tver-platform-type": "web", "x-clientplatform": "web" } }));
  } catch (error) {
    tverToken = null;
    throw error;
  }
  const result = data.result ?? {};
  const rows = result.episodes?.contents ?? result.seriesAndEpisode?.episodes?.contents ?? result.contents ?? result.rows ?? data.contents ?? [];
  const items = await Promise.all(rows.slice(0, LIMIT).map(async (row) => {
    const content = row.content ?? row.episode ?? row, id = content.id ?? content.seriesId, title = content.title ?? content.episodeTitle ?? content.seriesTitle;
    if (!id || !title) return [];
    let author = content.broadcasterName ?? content.productionProviderName ?? null, description = content.description ?? content.episodeDescription ?? null, published = tverDate(content);
    if (published == null || !matches(keyword, title, description, author, content.seriesTitle)) {
      // The list often leaves out the description, where guests are named.
      const detail = await tverLimiter.run(() => get(`https://statics.tver.jp/content/episode/${encodeURIComponent(id)}.json`, { signal: ctx.signal, timeout: 10_000, headers: TVER_HEADERS, cacheTime: 10 * 60_000 }).then(json)).catch(() => null);
      description = detail?.description ?? description;
      author ??= detail?.broadcastProviderLabel ?? detail?.productionProviderLabel ?? null;
      published ??= detail && tverDate(detail);
    }
    if (!matches(keyword, title, description, author, content.seriesTitle) || !isFresh(published)) return [];
    const folder = { series: "series", special: "specials" }[String(row.type ?? content.type ?? "").toLowerCase()] ?? "episodes";
    const image = content.thumbnailUrl ?? content.thumbnailURL ?? content.thumbnail_path ?? (folder === "episodes" ? `/images/content/thumbnail/episode/small/${id}.jpg` : null);
    return [makeItem("tver", id, keyword, `https://tver.jp/${folder}/${id}`, published, {
      title, content_text: [...new Set([content.seriesTitle, description].map(cleanText).filter(Boolean))].join("\n") || null, author, thumbnail_url: absolute(image, "https://statics.tver.jp"), media_type: "video", source: "tver_api",
    })];
  }));
  return items.flat();
}

// MARK: X

async function readX(ctx, keyword, { mediaOnly }) {
  const token = process.env.X_BEARER_TOKEN;
  if (token) {
    const query = new URLSearchParams({
      query: mediaOnly ? `${keyword} has:media` : keyword, max_results: LIMIT, "tweet.fields": "created_at,author_id,text",
      expansions: "author_id,attachments.media_keys", "user.fields": "name,username", "media.fields": "preview_image_url,url",
    });
    const data = await attempt(ctx, async () => json(await get(`https://api.twitter.com/2/tweets/search/recent?${query}`, { signal: ctx.signal, headers: { Authorization: `Bearer ${token}` } })));
    const users = new Map(data?.includes?.users?.map((user) => [user.id, user.username])), media = new Map(data?.includes?.media?.map((entry) => [entry.media_key, entry.preview_image_url ?? entry.url]));
    const items = (data?.data ?? []).filter((tweet) => parseDate(tweet.created_at) != null).map((tweet) => {
      const name = users.get(tweet.author_id), thumbnail = tweet.attachments?.media_keys?.map((key) => media.get(key)).find(Boolean) ?? null;
      return makeItem("twitter", tweet.id, keyword, `https://x.com/${name ?? "i"}/status/${tweet.id}`, parseDate(tweet.created_at), {
        content_text: tweet.text, author: name ? `@${name}` : null, thumbnail_url: thumbnail, media_type: thumbnail ? "video" : "text", source: "twitter_api",
      });
    });
    if (items.length || mediaOnly) return items;
  }
  return mediaOnly ? [] : (await readNewsSearch(ctx, keyword, "twitter", `${keyword} site:x.com`, { mediaType: "text" })).map((item) => ({ ...item, source: "twitter_public_index" }));
}

// MARK: links the user added

const MAX_HEAD = 1_000_000;
export async function readCustomURL(entry) {
  const response = await getPublic(entry.url);
  return customItem(entry, decode(response), response.url);
}
export function customItem(entry, page, address) {
  const html = wholeTags(page.slice(0, MAX_HEAD));
  const metas = [...html.matchAll(/<meta\b[^>]*>/gi)].map(([tag]) => Object.fromEntries([...tag.matchAll(/(?<![\w:-])([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g)].map(([, name, a, b]) => [name.toLowerCase(), a ?? b])));
  const meta = (...names) => metas.find((tag) => names.includes((tag.property ?? tag.name ?? tag.itemprop)?.toLowerCase()) && tag.content)?.content;
  // Only an explicit publication date counts; otherwise it is the day it was added.
  const date = meta("article:published_time", "datepublished", "pubdate"), published = date && (parseDate(date) ?? parseDate(`${date}T00:00:00+09:00`));
  return {
    id: entry.id, platform: "custom", url: entry.url, title: cleanText(capture(html, /<title[^>]*>([^<]{1,240})<\/title>/i)) ?? entry.title ?? entry.url,
    content_text: cleanText(meta("description", "og:description"))?.slice(0, 360) ?? null, author: new URL(entry.url).hostname, thumbnail_url: absolute(meta("og:image"), address), media_type: "article",
    published_at: published && published <= Date.now() + DAY ? isoString(published) : entry.added_at, watch_term_keyword: "", fetched_at: isoString(), source: published ? "custom_url_published" : "custom_url",
  };
}

// MARK: running a refresh

const READERS = { news: readNews, "5ch": readFiveCh, girlschannel: readGirlsChannel, mdpr: readModelPress, niconico: readNiconico, note: readNote, ameblo: readAmeblo, realsound: readRealSound, tver: readTVer, youtube: readYouTube, twitter: readX };
const VIDEO_SOURCES = new Set(["youtube", "niconico", "tver", "twitter"]);

function readerFor(platform) {
  if (READERS[platform.id]) return READERS[platform.id];
  if (FEEDS[platform.id]) return readPublisher;
  if (platform.id === "oricon") return (ctx, keyword) => readNewsSearch(ctx, keyword, "oricon", `${keyword} site:oricon.co.jp`, { author: "ORICON NEWS", limit: 20, suffix: /\s*[-|]\s*(ORICON NEWS|オリコンニュース|オリコン)\s*$/i });
  return (ctx, keyword) => readNewsSearch(ctx, keyword, platform.id, `${keyword} site:${platform.site}`, { locale: platform.locale });
}

/** Reads one source for one keyword and its aliases. Never throws. */
export async function readSource(platform, term, { blogs = [], signal } = {}) {
  let failure = null;
  const ctx = { blogs, signal, note: (error) => { failure ??= error.code ?? "invalidPayload"; if (!error.code) console.error(`[${platform.id}]`, error); } };
  const mediaOnly = term.collection_mode === "media_only";
  const lists = await Promise.all(searchKeywords(term).map((keyword) => sourceLimiter.run(() => (signal?.aborted ? [] : attempt(ctx, () => readerFor(platform)(ctx, keyword, mediaOnly ? { ...platform, mediaOnly } : platform))))));
  const items = [...new Map(lists.flat().filter(Boolean).map((item) => [item.id, { ...item, watch_term_keyword: term.keyword }])).values()];
  const newest = Math.max(...items.map((item) => parseDate(item.published_at) ?? -Infinity));
  const outcome = items.length ? (newest < Date.now() - 10 * DAY ? (failure ? "failed" : "stale") : "received") : failure ? "failed" : "noResults";
  return { source: platform.id, keyword: term.keyword, items, outcome, failure: outcome === "failed" ? failure : null };
}

/** Calls `emit` as each source finishes, so the feed fills in progressively. */
export async function refresh({ terms, platforms, blogs, customUrls }, emit, signal) {
  const jobs = terms.flatMap((term) => {
    const wanted = new Set(effectivePlatforms(term, platforms));
    return PLATFORMS.filter(({ id }) => id !== "custom" && wanted.has(id) && (term.collection_mode !== "media_only" || VIDEO_SOURCES.has(id)))
      .map(async (platform) => emit(await readSource(platform, term, { blogs, signal })));
  });
  const linkLimiter = new Limiter(4);
  const links = platforms.includes("custom") ? customUrls.map((entry) => linkLimiter.run(async () => {
    if (signal?.aborted) return;
    try { emit({ source: "custom", keyword: "", items: [await readCustomURL(entry)], outcome: "received", failure: null }); } catch (error) { emit({ source: "custom", keyword: "", items: [], outcome: "failed", failure: error.code ?? "invalidPayload" }); }
  })) : [];
  await Promise.all([...jobs, ...links]);
}
