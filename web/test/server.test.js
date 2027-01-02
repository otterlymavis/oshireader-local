import assert from "node:assert/strict";
import test from "node:test";
import { extractArticle } from "../lib/article.js";
import { cleanText, plainText } from "../public/js/core.js";
import { Limiter, getPublic, isPublicAddress } from "../lib/http.js";
import { parseFeed, parseFeedDate } from "../lib/rss.js";
import { broadcastDate, latestReply, objectAfter, parseSubjects, relativeDate, unwrapBing, cleanTitle, customItem } from "../lib/sources.js";
import { Budget, visitorOf } from "../lib/budget.js";
import { createServer } from "../server.js";

test("RSS, Atom and RDF", () => {
  const [rss] = parseFeed(`<?xml version="1.0"?><rss xmlns:media="x"><channel><title>Site</title><item><title><![CDATA[A &amp; B]]></title><link>/a?x=1&amp;y=2</link><description>&lt;b&gt;Hi&lt;/b&gt;</description><pubDate>Fri, 01 Jan 2027 09:00:00 +0900</pubDate><media:thumbnail url="https://e.com/t.jpg"/></item></channel></rss>`, "https://e.com/feed");
  assert.deepEqual([rss.title, rss.link, rss.published, rss.thumbnail], ["A &amp; B", "https://e.com/a?x=1&y=2", "2027-01-01T00:00:00Z", "https://e.com/t.jpg"]);
  const [atom] = parseFeed(`<feed><entry><title>T</title><link rel="self" href="https://e.com/self"/><link href="https://e.com/1"/><author><name>N</name><email>x@e.com</email></author><published>2027-01-01T00:00:00Z</published><updated>2027-01-02T00:00:00Z</updated></entry></feed>`);
  assert.deepEqual([atom.link, atom.author, atom.published], ["https://e.com/1", "N", "2027-01-02T00:00:00Z"]);
  const [rdf] = parseFeed(`<rdf:RDF><item rdf:about="https://e.com/r"><title>R</title><dc:date>2027-01-01T09:00:00+09:00</dc:date></item></rdf:RDF>`);
  assert.deepEqual([rdf.link, rdf.published], ["https://e.com/r", "2027-01-01T00:00:00Z"]);
  for (const bad of ["<html><body>no</body></html>", "<rss><channel>", ""]) assert.throws(() => parseFeed(bad), /invalidPayload/);
  assert.equal(parseFeedDate("Fri, 01 Jan 2027 09:00:00 JST"), Date.UTC(2027, 0, 1));
});
test("source details", () => {
  assert.equal(unwrapBing("http://www.bing.com/news/apiclick.aspx?ref=x&url=https%3a%2f%2fe.com%2f1"), "https://e.com/1");
  assert.deepEqual(parseSubjects("123.dat<>Title &amp; more (45)\nbad"), [{ thread: "123", title: "Title & more" }]);
  assert.equal(latestReply("a<>b<>2027/01/01(金) 09:00:00.12 ID:x<>c<>t\n", Date.UTC(2027, 0, 2)), Date.UTC(2027, 0, 1));
  const now = Date.UTC(2027, 0, 2);
  assert.equal(relativeDate("3 日前", now), now - 3 * 86400_000);
  assert.equal(relativeDate("2 weeks ago", now), now - 14 * 86400_000);
  assert.equal(broadcastDate("12月30日(水)放送分", now), Date.UTC(2026, 11, 29, 15));
  assert.deepEqual(objectAfter('x = {"a":"}{","b":{"c":1}};', "x ="), { a: "}{", b: { c: 1 } });
});
test("article text comes out as plain strings", () => {
  const long = "本文です。".repeat(40), page = `<title>T</title><meta property="og:image" content="/i.png"><nav><p>menu</p></nav><article><h2>H</h2><p>${long}<script>alert(1)</script></p><p>&lt;img src=x&gt;</p><p><a href="/ad">Buy this.</a></p></article>`;
  const article = extractArticle(page, "https://e.com/a");
  assert.deepEqual(article.blocks.map(({ text }) => text), ["H", long, "<img src=x>"]);
  assert.equal(article.image, "https://e.com/i.png");
  const bare = extractArticle(`<div>menu</div><div>${long}<br><a href="/">${long}</a></div>`, "https://e.com/a");
  assert.deepEqual(bare.blocks.map(({ text }) => text), [long]);
});
test("a page wrapped in a form keeps its text", () => {
  const long = "本文です。".repeat(40);
  const { blocks } = extractArticle(`<body><form id="aspnetForm"><select><option>menu</option></select><p>${long}</p><button>Send</button></form></body>`, "https://e.com/a");
  assert.deepEqual(blocks.map(({ text }) => text), [long]);
});
test("line breaks in an article are kept", () => {
  const long = "本文です。".repeat(20);
  const { blocks } = extractArticle(`<article><h2>A<br>B</h2><p><br>${long}<br/>two\n words<br clear="all"> <br><br><br />three<br></p><p><br></p></article>`, "https://e.com/a");
  assert.deepEqual(blocks.map(({ text }) => text), ["A B", `${long}\ntwo words\n\nthree`]);
});
test("broken pages and feeds are read in linear time", () => {
  const size = 400_000, fill = (text) => text.repeat(Math.ceil(size / text.length));
  const quick = (name, work) => { const start = performance.now(); work(); const time = performance.now() - start; assert.ok(time < 1500, `${name}: ${Math.round(time)} ms`); };
  for (const tag of ["<nav>", "<nav ", "<article>", "<p>", "<p ", "<li>", "<blockquote>", "<title>", "<a ", "<a>", "<!--", "<meta ", "<", "<form><p>", "<br>", "<p><br>", "<br "]) {
    for (const end of ["", ">", "</p>"]) quick(`article ${tag} ${end}`, () => extractArticle(fill(tag) + end, "https://e.com/a"));
  }
  const entry = { id: "custom:x", url: "https://e.com", title: null, added_at: "2027-01-01T00:00:00Z" };
  for (const page of [fill("<meta "), fill("<meta ") + ">", `<meta ${fill("x")}>`, fill("<title>"), fill("<")]) quick(`link ${page.slice(0, 12)}`, () => customItem(entry, page, entry.url));
  for (const xml of [fill("<!--"), fill("<"), `<${fill("x")}`, `<a ${fill("x")}>`, `<a ${fill('b="c" ')}`, fill("<![CDATA["), fill("<a '")]) quick(`feed ${xml.slice(0, 12)}`, () => assert.throws(() => parseFeed(`<rss>${xml}`), /invalidPayload/));
  quick("text", () => cleanText(fill("<")));
});
test("feeds with stray marks still parse", () => {
  const [item] = parseFeed(`<?xml version="1.0"?><!DOCTYPE rss><rss><!-- <item> --><channel><item><title>1 < 2</title><link>https://e.com/1</link><x a="1>2" b='"'/></item></channel></rss>`);
  assert.deepEqual([item.title, item.link], ["1 < 2", "https://e.com/1"]);
});
test("link previews", () => {
  const item = customItem({ id: "custom:x", url: "https://e.com", title: null, added_at: "2026-01-01T00:00:00Z" }, `<title>T &amp; U</title><meta property="og:image" content="/i.png"><meta name="description" content="D"><meta property="article:published_time" content="2026-12-01T00:00:00Z">`, "https://e.com/x");
  assert.deepEqual([item.title, item.content_text, item.thumbnail_url, item.published_at], ["T & U", "D", "https://e.com/i.png", "2026-12-01T00:00:00Z"]);
});
test("titles and snippets show characters, not codes", () => {
  assert.equal(cleanTitle("A &amp; B &#8217;s <b>new</b> song - Yahoo!ニュース"), "A & B ’s new song");
  assert.equal(cleanTitle("&lt;SMTOWN&gt; and <LOVE>"), "<SMTOWN> and <LOVE>");
  assert.equal(plainText("<p>one</p><p>two [&#8230;]</p>"), "one two […]");
  assert.equal(plainText(null), "");
});
test("private addresses are refused", async () => {
  for (const address of ["127.0.0.1", "10.1.2.3", "169.254.169.254", "192.168.0.1", "100.64.0.1", "0.0.0.0", "::1", "::ffff:127.0.0.1", "::ffff:7f00:1", "fd00::1", "fe80::1", "2002:7f00:1::"]) assert.equal(isPublicAddress(address), false, address);
  for (const address of ["8.8.8.8", "2606:4700::1111"]) assert.equal(isPublicAddress(address), true, address);
  for (const url of ["http://127.0.0.1:1/", "http://[::1]/", "http://2130706433/", "http://localhost:1/", "file:///etc/passwd"]) await assert.rejects(getPublic(url), /blockedAddress/, url);
});
test("the limiter never runs more than its limit", async () => {
  const limiter = new Limiter(2);
  let running = 0, most = 0;
  await Promise.allSettled(Array.from({ length: 8 }, (_, index) => limiter.run(async () => { most = Math.max(most, ++running); await new Promise((resolve) => setTimeout(resolve, 2)); running -= 1; if (index % 3 === 0) throw new Error("x"); })));
  assert.equal(most, 2);
});
test("the server", async (context) => {
  const server = createServer();
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  context.after(() => { server.close(); server.closeAllConnections(); });
  const base = `http://127.0.0.1:${server.address().port}`;
  const post = (path, body, type = "application/json") => fetch(`${base}/api/${path}`, { method: "POST", headers: { "Content-Type": type }, body });
  const page = await fetch(base);
  assert.equal(page.status, 200);
  assert.match(page.headers.get("content-security-policy"), /default-src 'self'/);
  assert.match(await page.text(), /<title>OshiReader/);
  for (const path of ["/..%2fserver.js", "/%2e%2e/package.json", "/js/missing.js", "/api/toString"]) assert.equal((await fetch(base + path)).status, 404, path);
  // A form on another site can only send these types.
  assert.equal((await post("refresh", "{}", "text/plain")).status, 405);
  assert.equal((await post("refresh", "{oops")).status, 400);
  assert.equal((await post("article", JSON.stringify({ url: "http://127.0.0.1/" }))).status, 502);
  const answer = (await (await post("refresh", JSON.stringify({ terms: [], platforms: ["custom"], customUrls: [{ id: "custom:x", url: "https://127.0.0.1/", added_at: "" }] }))).text()).trim().split("\n").map((line) => JSON.parse(line));
  assert.deepEqual(answer, [{ source: "custom", keyword: "", items: [], outcome: "failed", failure: "blockedAddress" }, { done: true }]);
});
test("each visitor has a budget", () => {
  const budget = new Budget({ capacity: 10, perMinute: 6 });
  assert.deepEqual([budget.spend("a", 8, 0), budget.spend("a", 4, 0), budget.spend("b", 10, 0)], [0, 20, 0]);
  assert.equal(budget.spend("a", 4, 20_000), 0);
  // It never grows past what a new visitor gets.
  assert.equal(budget.spend("a", 11, 1e9), 10);
  for (let index = 0; index < 5000; index += 1) budget.spend(`v${index}`, 1, 1e9);
  budget.spend("late", 1, 2e9);
  assert.equal(budget.size, 1);
});
test("visitors are told apart by network", () => {
  assert.equal(visitorOf("::ffff:1.2.3.4"), "1.2.3.4");
  assert.equal(visitorOf("2001:db8:1:2:3:4:5:6"), visitorOf("2001:0DB8:1:2::9"));
  assert.notEqual(visitorOf("2001:db8:1:2::1"), visitorOf("2001:db8:1:3::1"));
  assert.equal(visitorOf("2001:db8::1"), "2001:db8:0:0");
  assert.equal(visitorOf("::1"), "0:0:0:0");
});
test("a visitor over budget is refused, others are not", async (context) => {
  const server = createServer({ budget: new Budget({ capacity: 2, perMinute: 1 }), addressHeader: "fly-client-ip" });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  context.after(() => { server.close(); server.closeAllConnections(); });
  const base = `http://127.0.0.1:${server.address().port}`;
  const ask = (address, terms) => fetch(`${base}/api/refresh`, { method: "POST", headers: { "Content-Type": "application/json", "Fly-Client-IP": address }, body: JSON.stringify({ terms, platforms: [] }) });
  assert.equal((await ask("1.1.1.1", [{ keyword: "A" }, { keyword: "B" }])).status, 200);
  const refused = await ask("1.1.1.1", []);
  assert.deepEqual([refused.status, refused.headers.get("retry-after"), await refused.json()], [429, "60", { error: "rateLimited" }]);
  assert.equal((await ask("1.1.1.2", [])).status, 200);
  assert.equal((await fetch(base, { headers: { "Fly-Client-IP": "1.1.1.1" } })).status, 200);
});
