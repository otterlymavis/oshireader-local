// The readable text of an article page, as plain strings (never HTML).
import { cleanText } from "../public/js/core.js";
import { resolveGoogleNews } from "./google-news.js";
import { elements, wholeTags, withoutComments, withoutElements } from "./html.js";
import { SourceError, decode, getPublic } from "./http.js";

const MAX_BLOCKS = 400;
const MAX_LENGTH = 4_000_000;
// Not <form>: some sites wrap the whole page in one.
const NOT_TEXT = ["script", "style", "title", "h1", "noscript", "svg", "nav", "header", "footer", "aside", "select", "textarea", "button", "template", "iframe"];

export function extractArticle(source, url) {
  const html = wholeTags(source.slice(0, MAX_LENGTH));
  const meta = (name) => {
    const tag = [...html.matchAll(/<meta\b[^>]*>/gi)].map(([value]) => value).find((value) => new RegExp(`(?:property|name)=["']${name}["']`, "i").test(value));
    return cleanText(/content=(?:"([^"]*)"|'([^']*)')/i.exec(tag ?? "")?.slice(1).find(Boolean));
  };
  const body = wholeTags(withoutElements(withoutComments(html), NOT_TEXT));
  const paragraph = (tag, inner) => {
    // A heading is one line; elsewhere a <br> is a line, and several a gap.
    const lines = inner.split(/<br\b[^>]*>/i).map((line) => cleanText(line) ?? "");
    const text = /^h/.test(tag) ? lines.filter(Boolean).join(" ") : lines.join("\n").replace(/\n{3,}/g, "\n\n").trim();
    if (!text) return [];
    // Text that is mostly links is a menu, a related story or an ad.
    const unlinked = cleanText(wholeTags(`${inner}<br>`).replace(/<a\b[^>]*>[\s\S]*?(?:<\/a>|$)/gi, " ")) ?? "";
    if (unlinked.length < text.length * 0.3) return [];
    // List items are mostly menus; a sentence has punctuation.
    if (tag === "li" && !/[。.!?！？]/.test(text)) return [];
    return [{ kind: /^h/.test(tag) ? "heading" : "text", text }];
  };
  // A block ends at its closing tag or the next block, whichever comes first.
  const read = (part) => {
    const found = [];
    let open = null;
    for (const { 0: tag, 1: slash, 2: name, index } of wholeTags(part).matchAll(/<(\/?)(p|h2|h3|li|blockquote|dt|dd)\b[^>]*>/gi)) {
      const kind = name.toLowerCase();
      if (slash && open?.kind !== kind) continue;
      if (open) found.push(...paragraph(open.kind, part.slice(open.from, index)));
      open = slash || kind === "dt" ? null : { kind, from: index + tag.length };
    }
    return found;
  };
  const weight = (blocks) => blocks.reduce((sum, block) => sum + (block.kind === "text" ? block.text.length : 0), 0);
  const parts = elements(body, ["article", "main"]).map(({ inner }) => read(inner)).sort((a, b) => weight(b) - weight(a));
  let blocks = weight(parts[0] ?? []) >= 120 ? parts[0] : read(body);
  if (weight(blocks) < 120) {
    // Some sites put the text straight into a <div>: take whole sentences.
    const loose = body.split(/<\/?(?:div|section|article|main|p|br|h\d|ul|ol|li|table|tr|td|dl|dt|dd|figure|figcaption)\b[^>]*>/i)
      .flatMap((inner) => paragraph("p", inner)).filter(({ text }) => text.length >= 40 && /[。.!?！？」]/.test(text));
    if (weight(loose) > weight(blocks)) blocks = loose;
  }
  const seen = new Set();
  blocks = blocks.filter(({ text }) => !seen.has(text) && seen.add(text));
  while (blocks.at(-1)?.kind === "heading") blocks.pop();
  let image = meta("og:image");
  try { image = image && new URL(image, url).href; } catch { image = null; }
  return {
    url, title: meta("og:title") ?? cleanText(elements(html, ["title"])[0]?.inner), site: meta("og:site_name") ?? new URL(url).hostname,
    image: /^https?:/.test(image ?? "") ? image : null, summary: meta("og:description") ?? meta("description"), blocks: weight(blocks) >= 80 ? blocks.slice(0, MAX_BLOCKS) : [],
  };
}

export async function readArticle(url) {
  const address = await resolveGoogleNews(url);
  if (!address) throw new SourceError("invalidResponse");
  const response = await getPublic(address, { timeout: 15_000 });
  return extractArticle(decode(response), response.url);
}
