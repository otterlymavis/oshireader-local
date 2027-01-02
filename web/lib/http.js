// Outgoing requests. `get` / `post` talk to the fixed source addresses;
// `getPublic` fetches addresses the user typed or a feed supplied, so it
// refuses anything that isn't on the public internet.
import dns from "node:dns";
import http from "node:http";
import https from "node:https";
import net from "node:net";
import zlib from "node:zlib";

export const PHONE_UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1";
export const DESKTOP_UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15";
const MAX_BYTES = 8 * 1024 * 1024;

/** `code` matches the iOS app's SourceRefreshFailure names. */
export class SourceError extends Error {
  constructor(code) { super(code); this.code = code; }
}
const statusError = (status) => new SourceError(status === 401 || status === 403 ? "authenticationRequired" : status === 429 ? "rateLimited" : "httpFailure");

export class Limiter {
  #free; #waiting = []; #gap; #nextStart = 0;
  /** `gap` is the minimum number of milliseconds between two starts. */
  constructor(limit, gap = 0) { this.#free = limit; this.#gap = gap; }
  async run(work) {
    if (this.#free > 0) this.#free -= 1;
    else await new Promise((resolve) => this.#waiting.push(resolve));
    try {
      if (this.#gap) {
        const start = Math.max(Date.now(), this.#nextStart);
        this.#nextStart = start + this.#gap;
        await new Promise((resolve) => setTimeout(resolve, start - Date.now()));
      }
      return await work();
    } finally {
      const next = this.#waiting.shift();
      if (next) next(); else this.#free += 1;
    }
  }
}

async function readBody(stream) {
  const chunks = [];
  let size = 0;
  for await (const chunk of stream) {
    size += chunk.length;
    if (size > MAX_BYTES) throw new SourceError("invalidResponse");
    chunks.push(chunk);
  }
  return Buffer.concat(chunks);
}

async function attempt(url, { timeout = 12_000, signal, ...init }) {
  const signals = [AbortSignal.timeout(timeout), signal].filter(Boolean);
  try {
    const response = await fetch(url, { ...init, signal: AbortSignal.any(signals) });
    if (!response.ok) {
      await response.body?.cancel();
      throw Object.assign(statusError(response.status), { retry: response.status >= 500 || response.status === 429 });
    }
    return { body: await readBody(response.body ?? []), url: response.url, type: response.headers.get("content-type") ?? "" };
  } catch (error) {
    if (error instanceof SourceError) throw error;
    throw Object.assign(new SourceError(error.name === "TimeoutError" ? "timeout" : "networkUnavailable"), { retry: !signal?.aborted });
  }
}

async function send(url, { attempts = 2, ...options }) {
  for (let count = 1; ; count += 1) {
    try {
      return await attempt(url, options);
    } catch (error) {
      if (!error.retry || count >= attempts || options.signal?.aborted) throw error;
      await new Promise((resolve) => setTimeout(resolve, 100 * count));
    }
  }
}

// Keywords share publisher feeds, so one refresh asks for each address once.
const CACHE_TIME = 60_000;
const cache = new Map();
export function get(url, { headers = {}, cacheTime = CACHE_TIME, ...options } = {}) {
  const key = `${url}\n${JSON.stringify(headers)}`, hit = cache.get(key), now = Date.now();
  if (hit && hit.expires > now) return hit.promise;
  for (const [old, entry] of cache) if (entry.expires <= now) cache.delete(old);
  // Shared, so one caller leaving must not cancel it for the others.
  const { signal, ...rest } = options;
  const promise = signal?.aborted ? Promise.reject(new SourceError("networkUnavailable")) : send(url, { headers: { "User-Agent": PHONE_UA, "Accept-Language": "ja,en;q=0.9", ...headers }, ...rest });
  if (!signal?.aborted) {
    cache.set(key, { promise, expires: now + cacheTime });
    promise.catch(() => cache.delete(key));
    // Bodies can be megabytes each.
    if (cache.size > 120) cache.delete(cache.keys().next().value);
  }
  return promise;
}
export const post = (url, body, { headers = {}, ...options } = {}) => send(url, { method: "POST", body, headers: { "User-Agent": PHONE_UA, ...headers }, ...options });

/** Honours the charset in the header, the XML declaration or a meta tag. */
export function decode({ body, type = "" }) {
  const head = body.subarray(0, 2048).toString("latin1");
  const label = /charset=["']?([\w-]+)/i.exec(type)?.[1] ?? /<\?xml[^>]*encoding=["']([\w-]+)/i.exec(head)?.[1] ?? /<meta[^>]+charset=["']?([\w-]+)/i.exec(head)?.[1] ?? "utf-8";
  try { return new TextDecoder(label).decode(body); } catch { return new TextDecoder().decode(body); }
}

// MARK: addresses that come from outside

const blocked = new net.BlockList();
for (const [address, bits] of [["0.0.0.0", 8], ["10.0.0.0", 8], ["100.64.0.0", 10], ["127.0.0.0", 8], ["169.254.0.0", 16], ["172.16.0.0", 12], ["192.0.0.0", 24], ["192.0.2.0", 24], ["192.168.0.0", 16], ["198.18.0.0", 15], ["198.51.100.0", 24], ["203.0.113.0", 24], ["224.0.0.0", 4], ["240.0.0.0", 4]]) blocked.addSubnet(address, bits, "ipv4");
// Only 2000::/3 is public; these parts of it wrap or stand in for IPv4.
const publicV6 = new net.BlockList();
publicV6.addSubnet("2000::", 3, "ipv6");
for (const [address, bits] of [["2001::", 32], ["2001:db8::", 32], ["2002::", 16]]) blocked.addSubnet(address, bits, "ipv6");

export function isPublicAddress(address) {
  const mapped = /^::ffff:(\d+\.\d+\.\d+\.\d+)$/i.exec(address)?.[1];
  const value = mapped ?? address, family = net.isIP(value);
  if (family === 4) return !blocked.check(value, "ipv4");
  return family === 6 && publicV6.check(value, "ipv6") && !blocked.check(value, "ipv6");
}

// Checked on the address actually connected to, so a name can't be looked up
// once for the check and again, differently, for the connection.
function publicLookup(hostname, options, callback) {
  dns.lookup(hostname, { ...options, all: true }, (error, addresses) => {
    if (error) return callback(error);
    if (!addresses.length || !addresses.every(({ address }) => isPublicAddress(address))) return callback(new SourceError("blockedAddress"));
    return options.all ? callback(null, addresses) : callback(null, addresses[0].address, addresses[0].family);
  });
}

function requestPublic(url, signal) {
  const host = url.hostname.replace(/^\[|\]$/g, "");
  if (!/^https?:$/.test(url.protocol) || url.username || (net.isIP(host) && !isPublicAddress(host))) throw new SourceError("blockedAddress");
  return new Promise((resolve, reject) => {
    const request = (url.protocol === "https:" ? https : http).request(url, {
      lookup: publicLookup, signal, agent: false,
      headers: { "User-Agent": PHONE_UA, Accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.5", "Accept-Language": "ja,en;q=0.9", "Accept-Encoding": "gzip, br, deflate" },
    }, resolve);
    request.on("error", reject);
    request.end();
  });
}

export async function getPublic(address, { timeout = 12_000 } = {}) {
  const signal = AbortSignal.timeout(timeout);
  try {
    let url = new URL(address);
    for (let hop = 0; hop < 6; hop += 1) {
      const response = await requestPublic(url, signal);
      const { statusCode: status, headers } = response;
      if (status >= 300 && status < 400 && headers.location) {
        response.destroy();
        url = new URL(headers.location, url);
        continue;
      }
      if (status < 200 || status > 299) {
        response.destroy();
        throw statusError(status);
      }
      const unpack = { gzip: zlib.createGunzip, br: zlib.createBrotliDecompress, deflate: zlib.createInflate }[headers["content-encoding"]];
      let stream = response;
      if (unpack) {
        stream = unpack();
        response.on("error", (error) => stream.destroy(error));
        response.pipe(stream);
      }
      try { return { body: await readBody(stream), url: url.href, type: headers["content-type"] ?? "" }; } finally { response.destroy(); }
    }
    throw new SourceError("invalidResponse");
  } catch (error) {
    if (error instanceof SourceError) throw error;
    throw new SourceError(signal.aborted ? "timeout" : error instanceof TypeError ? "invalidResponse" : "networkUnavailable");
  }
}
