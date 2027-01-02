// Regenerates the data the web app shares with the iOS app, so translations
// and search links are written in one place (the Swift sources).
import { readFileSync, writeFileSync } from "node:fs";

const ios = new URL("../../ios-swift/OshiReader/", import.meta.url);
const out = new URL("../public/js/", import.meta.url);
const unescape = (text) => JSON.parse(`"${text.replace(/\\u\{([0-9a-fA-F]+)\}/g, (_, hex) => String.fromCodePoint(parseInt(hex, 16)))}"`);
const STRING = String.raw`"((?:[^"\\]|\\.)*)"`;

export function translations(swift) {
  const table = {};
  for (const [, key, body] of swift.matchAll(new RegExp(String.raw`"(\w+)":\s*\[((?:\s*"[\w-]+":\s*"(?:[^"\\]|\\.)*",?)+)\s*\]`, "g"))) {
    table[key] = {};
    for (const [, language, text] of body.matchAll(new RegExp(String.raw`"([\w-]+)":\s*${STRING}`, "g"))) table[key][language] = unescape(text);
  }
  return table;
}

export function searchLinks(swift) {
  const pattern = new RegExp(String.raw`SearchLink\(id: ${STRING}, group: ${STRING}, label: ${STRING}, domain: ${STRING}, platform: ${STRING}\) \{\s*"(.*)"\s*\}`, "g");
  return [...swift.matchAll(pattern)].map(([, id, group, label, domain, platform, url]) => {
    // Either the whole query is escaped, or the keyword plus a site filter.
    const suffix = url.match(/\\\("\\\(\$0\)([^"]*)"\.urlQueryEscaped\)/);
    return {
      id, group, label, domain, platform,
      url: suffix ? url.replace(suffix[0], `{q}${encodeURIComponent(suffix[1])}`) : url.replace("\\($0.urlQueryEscaped)", "{q}"),
    };
  });
}

if (process.argv[1] && import.meta.url.endsWith(process.argv[1].split("/").pop())) {
  const banner = "// Generated from ios-swift by `npm run sync`. Do not edit.\n";
  const table = translations(readFileSync(new URL("I18n.swift", ios), "utf8"));
  const links = searchLinks(readFileSync(new URL("Views/SearchView.swift", ios), "utf8"));
  writeFileSync(new URL("translations.js", out), `${banner}export default ${JSON.stringify(table, null, 1)};\n`);
  writeFileSync(new URL("search-links.js", out), `${banner}export default ${JSON.stringify(links, null, 1)};\n`);
  console.log(`${Object.keys(table).length} strings, ${links.length} search links`);
}
