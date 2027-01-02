// RSS 2.0, RSS 1.0 (RDF) and Atom, in one pass.
import { cleanText, decodeEntities, isoString } from "../public/js/core.js";
import { SourceError, decode } from "./http.js";

/** One pass over the markup; a tag that never ends means a broken document. */
function* tokens(xml) {
  const until = (mark, from) => {
    const at = xml.indexOf(mark, from);
    if (at < 0) throw new SourceError("invalidPayload");
    return at;
  };
  const stop = /[>"']/g, nameEnd = /[\s/>]/g;
  for (let at = 0; at < xml.length;) {
    const start = xml.indexOf("<", at);
    if (start !== at) yield { text: xml.slice(at, start < 0 ? undefined : start) };
    if (start < 0) return;
    if (xml.startsWith("<![CDATA[", start)) {
      const end = until("]]>", start + 9);
      yield { cdata: xml.slice(start + 9, end) };
      at = end + 3;
    } else if (xml.startsWith("<!--", start)) at = until("-->", start + 4) + 3;
    else if (/[?!]/.test(xml[start + 1])) at = until(">", start) + 1;
    else if (xml[start + 1] === "/") {
      const end = until(">", start), closing = xml.slice(start + 2, end).trimEnd();
      if (closing && !/\s/.test(closing)) yield { closing };
      at = end + 1;
    } else if (/[\s>]/.test(xml[start + 1] ?? " ")) {
      // Not a tag: "1 < 2".
      yield { text: "<" };
      at = start + 1;
    }
    else {
      nameEnd.lastIndex = start + 1;
      const from = nameEnd.exec(xml)?.index;
      if (from == null) throw new SourceError("invalidPayload");
      // A ">" inside quotes doesn't end the tag.
      let end = from;
      for (;;) {
        stop.lastIndex = end;
        const found = stop.exec(xml);
        if (!found) throw new SourceError("invalidPayload");
        end = found.index;
        if (found[0] === ">") break;
        end = until(found[0], end + 1) + 1;
      }
      yield { opening: xml.slice(start + 1, from), rest: xml.slice(from, end) };
      at = end + 1;
    }
  }
}
const SAME_NAME = { "dc:date": "date", "dc:creator": "creator", "content:encoded": "content" };
const localName = (name) => { const lower = name.toLowerCase(); return SAME_NAME[lower] ?? lower.replace(/^(atom|rss|rdf):/, ""); };
const attributes = (text) => Object.fromEntries([...text.matchAll(/(?<![\w:.-])([\w:.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g)].map(([, name, a, b]) => [name.toLowerCase(), decodeEntities(a ?? b).trim()]));
const collapse = (text) => text.replace(/\s+/g, " ").trim();

const ZONES = { jst: "+0900", kst: "+0900", ut: "GMT", z: "GMT" };
export function parseFeedDate(text) {
  const value = text.trim();
  let time = NaN;
  if (/^\d{4}-\d\d-\d\d$/.test(value)) time = Date.parse(value);
  else if (/^\d{4}-\d\d-\d\dT.*(Z|[+-]\d\d:?\d\d)$/.test(value)) time = Date.parse(value.replace(/([+-]\d\d)(\d\d)$/, "$1:$2"));
  else if (/^(?:[a-z]{3},\s*)?\d{1,2} [a-z]{3} \d{2,4} \d\d:\d\d/i.test(value)) time = Date.parse(value.replace(/\b(JST|KST|UT|Z)$/i, (zone) => ZONES[zone.toLowerCase()]));
  return Number.isNaN(time) ? null : time;
}

function webURL(value, base) {
  if (!value?.trim()) return null;
  try { const url = new URL(value.trim(), base); return /^https?:$/.test(url.protocol) ? url.href : null; } catch { return null; }
}

/** → [{ title, link, description, author, published, thumbnail }] */
export function parseFeed(xml, sourceURL) {
  const stack = [], items = [];
  let root = null, item = null, depth = 0;
  const open = (name, attrs) => {
    root ??= name;
    if (!item && (name === "item" || name === "entry")) {
      item = { text: {}, link: null, linkRank: 0, thumbnail: null, thumbRank: 0, about: attrs["rdf:about"], guidIsLink: true };
      depth = stack.length + 1;
    } else if (item) {
      const isChild = stack.length === depth;
      if (isChild && name === "guid") item.guidIsLink = attrs.ispermalink?.toLowerCase() !== "false";
      if (isChild && name === "link" && attrs.href) {
        const rank = { alternate: 2, self: 1 }[(attrs.rel || "alternate").toLowerCase()] ?? 0, url = webURL(attrs.href, sourceURL);
        if (url && rank > item.linkRank) Object.assign(item, { link: url, linkRank: rank });
      }
      const isImage = attrs.type?.toLowerCase().startsWith("image/");
      const rank = name === "media:thumbnail" ? 2
        : name === "enclosure" && isImage ? 1
        : name === "media:content" && (!attrs.medium || attrs.medium.toLowerCase() === "image") && (!attrs.type || isImage) ? 1 : 0;
      const url = rank > item.thumbRank ? webURL(attrs.url, sourceURL) : null;
      if (url) Object.assign(item, { thumbnail: url, thumbRank: rank });
    }
    stack.push(name);
  };
  const close = (name) => {
    // A tag that closes nothing means the document is broken.
    if (stack.pop() !== name) throw new SourceError("invalidPayload");
    if (!item || stack.length !== depth - 1) return;
    const { text } = item;
    const dates = [(text.pubdate ?? text.published ?? text.date), text.updated].filter(Boolean).map(parseFeedDate).filter((time) => time != null);
    items.push({
      title: collapse(text.title ?? ""),
      link: item.link ?? webURL(text.link, sourceURL) ?? (item.guidIsLink ? webURL(text.guid, sourceURL) : null) ?? webURL(item.about, sourceURL) ?? "",
      description: ["description", "summary", "content"].map((key) => collapse(text[key] ?? "")).find(Boolean) ?? "",
      author: cleanText(text.author ?? text.creator ?? text.artist),
      published: dates.length ? isoString(Math.max(...dates)) : null,
      thumbnail: item.thumbnail,
    });
    item = null;
  };
  const append = (value) => {
    if (!item || stack.length <= depth) return;
    const field = stack[depth], leaf = stack.at(-1);
    // Atom's <author><name>…</name><email>…: only the name.
    if (["author", "creator", "artist"].includes(field) && leaf !== field && leaf !== "name") return;
    item.text[field] = (item.text[field] ?? "") + value;
  };
  for (const { text, cdata, closing, opening, rest } of tokens(xml)) {
    if (cdata != null) append(cdata);
    else if (text != null) append(decodeEntities(text));
    else if (closing) close(localName(closing));
    else {
      const name = localName(opening), isEmpty = rest.trimEnd().endsWith("/");
      open(name, attributes(rest));
      if (isEmpty) close(name);
    }
  }
  if (!["rss", "feed", "rdf"].includes(root) || stack.length) throw new SourceError("invalidPayload");
  return items;
}

export const readFeed = (response) => parseFeed(decode(response), response.url);
