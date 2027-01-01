// Linear-time helpers for reading pages from outside. A regex that looks for a
// closing tag or ">" that never comes rescans the rest of the page from every
// opening one, which can block the server for minutes.

/** Without what follows the last ">", so `<tag[^>]*>` always finds its end. */
export const wholeTags = (html) => html.slice(0, html.lastIndexOf(">") + 1);

// Keeps every index the same, unlike toLowerCase().
const lowerASCII = (text) => text.replace(/[A-Z]+/g, (letters) => letters.toLowerCase());

export function withoutComments(html) {
  let result = "", from = 0;
  for (;;) {
    const start = html.indexOf("<!--", from), end = start < 0 ? -1 : html.indexOf("-->", start + 4);
    if (end < 0) return result + html.slice(from);
    result += html.slice(from, start);
    from = end + 3;
  }
}

/** Every `<name …>…</name>`, up to the first closing tag: [{ start, end, inner }]. */
export function elements(source, names) {
  const html = wholeTags(source), lower = lowerASCII(html), unclosed = new Set(), found = [];
  const opening = new RegExp(`<(${names.join("|")})\\b[^>]*>`, "g");
  for (let match; (match = opening.exec(lower));) {
    const [tag, name] = match;
    if (unclosed.has(name)) continue;
    const from = match.index + tag.length, close = lower.indexOf(`</${name}>`, from);
    if (close < 0) { unclosed.add(name); continue; }
    const end = close + name.length + 3;
    found.push({ start: match.index, end, inner: html.slice(from, close) });
    opening.lastIndex = end;
  }
  return found;
}

export function withoutElements(html, names) {
  let result = "", from = 0;
  for (const { start, end } of elements(html, names)) {
    result += html.slice(from, start) + " ";
    from = end;
  }
  return result + html.slice(from);
}
