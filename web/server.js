// Serves the web app and reads the sources for it. Nothing is stored here:
// keywords, posts and the spending log stay in the browser.
import { createServer as createHTTPServer } from "node:http";
import { readFile } from "node:fs/promises";
import { extname, join, normalize } from "node:path";
import { fileURLToPath } from "node:url";
import { makeAmebloBlog, makeCustomURL, makeTerm, normalizePlatforms } from "./public/js/core.js";
import { readArticle } from "./lib/article.js";
import { Budget, visitorOf } from "./lib/budget.js";
import { Limiter } from "./lib/http.js";
import { readScheduleNews, refresh } from "./lib/sources.js";

const ROOT = fileURLToPath(new URL("./public/", import.meta.url));
const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8", ".png": "image/png", ".svg": "image/svg+xml", ".webmanifest": "application/manifest+json" };
const SECURITY = {
  "Content-Security-Policy": "default-src 'self'; img-src * data: blob:; style-src 'self' 'unsafe-inline'; frame-src https://www.youtube-nocookie.com https://embed.nicovideo.jp; object-src 'none'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'",
  "X-Content-Type-Options": "nosniff",
  "X-Robots-Tag": "noindex",
  // YouTube's player refuses to start without a referrer.
  "Referrer-Policy": "strict-origin-when-cross-origin",
};
const articleLimiter = new Limiter(6);
const list = (value, limit) => (Array.isArray(value) ? value.slice(0, limit) : []);
const word = (value) => (typeof value === "string" && value.trim() && value.length <= 200 ? value.trim() : null);

class BadRequest extends Error {}
async function readJSON(request) {
  const chunks = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > 512 * 1024) throw new BadRequest("Too large");
    chunks.push(chunk);
  }
  try { return Object(JSON.parse(Buffer.concat(chunks))); } catch { throw new BadRequest("Not JSON"); }
}

const api = {
  /** One JSON line per source and keyword, as each finishes. */
  async refresh(body, response, signal) {
    const text = (value) => typeof value === "string" && value.length <= 2000;
    const job = {
      terms: list(body.terms, 50).filter((term) => word(term?.keyword)).map((term) => makeTerm(term.keyword, { ...term, aliases: list(term.aliases, 5).filter(word), selected_platforms: list(term.selected_platforms, 100) })),
      platforms: normalizePlatforms(list(body.platforms, 100)),
      blogs: list(body.blogs, 20).filter((blog) => text(blog?.url)).map((blog) => makeAmebloBlog(blog.url, text(blog.title) ? blog.title : null)).filter(Boolean),
      customUrls: list(body.customUrls, 200).filter((entry) => text(entry?.url) && text(entry.id)).flatMap((entry) => {
        const made = makeCustomURL(entry.url, text(entry.title) ? entry.title : null, text(entry.added_at) ? entry.added_at : undefined);
        return made ? [{ ...made, id: entry.id }] : [];
      }),
    };
    response.writeHead(200, { ...SECURITY, "Content-Type": "application/x-ndjson; charset=utf-8", "Cache-Control": "no-store", "X-Accel-Buffering": "no" });
    response.flushHeaders();
    await refresh(job, (line) => { if (!signal.aborted) response.write(JSON.stringify(line) + "\n"); }, signal);
    response.end(JSON.stringify({ done: true }) + "\n");
  },
  async schedule(body, response, signal) {
    const results = await Promise.allSettled(list(body.keywords, 50).filter(word).map((keyword) => readScheduleNews(keyword.trim(), signal)));
    // Failing everywhere is different from finding nothing.
    sendJSON(response, results.length && results.every(({ status }) => status === "rejected") ? 502 : 200, { items: results.flatMap(({ value }) => value ?? []) });
  },
  async article(body, response) {
    if (typeof body.url !== "string" || body.url.length > 4000) throw new BadRequest("Bad address");
    try { sendJSON(response, 200, await articleLimiter.run(() => readArticle(body.url))); } catch (error) { sendJSON(response, 502, { error: error.code ?? "invalidPayload" }); }
  },
};

/** What a request asks of the sources, in points (see lib/budget.js). */
const costs = {
  refresh: (body) => list(body.terms, 50).length + list(body.customUrls, 200).length / 10,
  schedule: (body) => list(body.keywords, 50).length / 10,
  article: () => 1,
};

function sendJSON(response, status, value, headers = {}) {
  response.writeHead(status, { ...SECURITY, ...headers, "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" });
  response.end(JSON.stringify(value));
}

async function sendFile(pathname, response) {
  const path = normalize(join(ROOT, pathname === "/" ? "index.html" : decodeURIComponent(pathname)));
  try {
    if (!path.startsWith(ROOT) || !TYPES[extname(path)]) throw new Error("Not served");
    const body = await readFile(path);
    response.writeHead(200, { ...SECURITY, "Content-Type": TYPES[extname(path)], "Cache-Control": "no-cache" });
    response.end(body);
  } catch { sendJSON(response, 404, { error: "notFound" }); }
}

/** `budget` limits each visitor; `addressHeader` is where a proxy in front puts their address. */
export function createServer({ budget = null, addressHeader = null } = {}) {
  return createHTTPServer(async (request, response) => {
    const controller = new AbortController();
    response.on("close", () => controller.abort());
    try {
      const { pathname } = new URL(request.url, "http://localhost");
      const name = pathname.startsWith("/api/") ? pathname.slice(5) : "", handler = Object.hasOwn(api, name) ? api[name] : null;
      if (!handler) return request.method === "GET" || request.method === "HEAD" ? await sendFile(pathname, response) : sendJSON(response, 404, { error: "notFound" });
      // Another site's page must not use this server to fetch things. A JSON
      // content type can't be sent cross-site without a preflight, which fails.
      if (request.method !== "POST" || !request.headers["content-type"]?.startsWith("application/json")) return sendJSON(response, 405, { error: "postJSONOnly" });
      const body = await readJSON(request);
      const address = (addressHeader && request.headers[addressHeader]) || request.socket.remoteAddress;
      const wait = budget?.spend(visitorOf(address), Math.max(costs[name](body), 1)) ?? 0;
      if (wait) return sendJSON(response, 429, { error: "rateLimited" }, { "Retry-After": String(wait) });
      await handler(body, response, controller.signal);
    } catch (error) {
      if (!(error instanceof BadRequest) && !controller.signal.aborted) console.error(error);
      if (response.headersSent) response.end();
      else sendJSON(response, error instanceof BadRequest ? 400 : 500, { error: error instanceof BadRequest ? error.message : "serverError" });
    }
  });
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const port = Number(process.env.PORT ?? 4173), host = process.env.HOST ?? "127.0.0.1";
  // Nobody else can reach a server on this computer's own address.
  const isPublic = !/^(127\.|localhost$|::1$)/.test(host);
  createServer({ budget: isPublic ? new Budget() : null, addressHeader: process.env.CLIENT_IP_HEADER?.toLowerCase() }).listen(port, host, () => console.log(`OshiReader is running at http://${host === "127.0.0.1" ? "localhost" : host}:${port}`));
}
