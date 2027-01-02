// Google News links lead to a page that redirects with JavaScript. This asks
// for the address behind one, the way that page does.
import { PHONE_UA, decode, getPublic, post } from "./http.js";

const LINK = /^https:\/\/news\.google\.com\/(?:rss\/)?articles\/([\w-]+)/;
const resolved = new Map();

/** The publisher's address, or null when it can't be found out. */
export async function resolveGoogleNews(url) {
  const id = LINK.exec(url)?.[1];
  if (!id) return url;
  if (resolved.has(id)) return resolved.get(id);
  const page = decode(await getPublic(`https://news.google.com/rss/articles/${id}`));
  const signature = /data-n-a-sg="([^"]+)"/.exec(page)?.[1], timestamp = /data-n-a-ts="(\d+)"/.exec(page)?.[1];
  if (!signature || !timestamp) return null;
  const query = ["garturlreq", [["X", "X", ["X", "X"], null, null, 1, 1, "US:en", null, 1, null, null, null, null, null, 0, 1], "X", "X", 1, [1, 1, 1], 1, 1, null, 0, 0, null, 0], id, Number(timestamp), signature];
  const response = await post("https://news.google.com/_/DotsSplashUi/data/batchexecute", new URLSearchParams({ "f.req": JSON.stringify([[["Fbv4je", JSON.stringify(query)]]]) }), { headers: { "User-Agent": PHONE_UA } });
  const address = /\\"garturlres\\",\\"(https?:.+?)\\"/.exec(decode(response))?.[1];
  // Escaped twice: once for the payload, once for the envelope around it.
  const target = address ? JSON.parse(`"${JSON.parse(`"${address}"`)}"`) : null;
  if (target) {
    resolved.set(id, target);
    if (resolved.size > 2000) resolved.delete(resolved.keys().next().value);
  }
  return target;
}
