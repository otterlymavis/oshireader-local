// The readable text of an article page, as plain strings (never HTML).
import { cleanText } from "../public/js/core.js";
import { resolveGoogleNews } from "./google-news.js";
import { SourceError, decode, getPublic } from "./http.js";

const MAX_BLOCKS = 400;

export function extractArticle(html, url) {
  const meta = (name) => {
    const tag = [...html.matchAll(/<meta\b[^>]*>/gi)].map(([value]) => value).find((value) => new RegExp(`(?:property|name)=["']${name}["']`, "i").test(value));
    return cleanText(/content=(?:"([^"]*)"|'([^']*)')/i.exec(tag ?? "")?.slice(1).find(Boolean));
  };
  const body = html.replace(/<!--[\s\S]*?-->/g, "").replace(/<(script|style|title|h1|noscript|svg|nav|header|footer|aside|form|button|template|iframe)\b[^>]*>[\s\S]*?<\/\1>/gi, " ");
  const paragraph = (tag, inner) => {
    const text = cleanText(inner.replace(/<br\s*\/?>/gi, " "));
    if (!text) return [];
    // Text that is mostly links is a menu, a related story or an ad.
    const unlinked = cleanText(inner.replace(/<a\b[^>]*>[\s\S]*?(?:<\/a>|$)/gi, " ")) ?? "";
    if (unlinked.length < text.length * 0.3) return [];
    // List items are mostly menus; a sentence has punctuation.
    if (tag.toLowerCase() === "li" && !/[。.!?！？]/.test(text)) return [];
    return [{ kind: /^h/i.test(tag) ? "heading" : "text", text }];
  };
  const read = (part) => [...part.matchAll(/<(p|h2|h3|li|blockquote|dd)\b[^>]*>([\s\S]*?)(?=<\/\1>|<(?:p|h2|h3|dt|dd)\b)/gi)].flatMap(([, tag, inner]) => paragraph(tag, inner));
  const weight = (blocks) => blocks.reduce((sum, block) => sum + (block.kind === "text" ? block.text.length : 0), 0);
  const parts = [...body.matchAll(/<(article|main)\b[^>]*>([\s\S]*?)<\/\1>/gi)].map(([, , inner]) => read(inner)).sort((a, b) => weight(b) - weight(a));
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
    url, title: meta("og:title") ?? cleanText(/<title[^>]*>([\s\S]*?)<\/title>/i.exec(html)?.[1]), site: meta("og:site_name") ?? new URL(url).hostname,
    image: /^https?:/.test(image ?? "") ? image : null, summary: meta("og:description") ?? meta("description"), blocks: weight(blocks) >= 80 ? blocks.slice(0, MAX_BLOCKS) : [],
  };
}

export async function readArticle(url) {
  const address = await resolveGoogleNews(url);
  if (!address) throw new SourceError("invalidResponse");
  const response = await getPublic(address, { timeout: 15_000 });
  return extractArticle(decode(response), response.url);
}
