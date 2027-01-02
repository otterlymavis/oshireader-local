// Applies one tab's change to what is stored, which another tab may have
// changed meanwhile. `before` → `after` is the change; `stored` keeps
// everything the change didn't touch.
import { feedKey } from "./core.js";

const same = (a, b) => a === b || JSON.stringify(a) === JSON.stringify(b);
const isObject = (value) => value != null && typeof value === "object" && !Array.isArray(value);
const byID = (row) => (isObject(row) ? row.id : row);

function mergeFields(before, after, stored) {
  const result = { ...stored };
  for (const key of new Set([...Object.keys(before), ...Object.keys(after)])) {
    if (same(before[key], after[key])) continue;
    if (key in after) result[key] = after[key];
    else delete result[key];
  }
  return result;
}

function mergeRows(before, after, stored, keyOf) {
  const old = new Map(before.map((row) => [keyOf(row), row])), next = new Map(after.map((row) => [keyOf(row), row]));
  const rows = new Map(stored.filter((row) => !old.has(keyOf(row)) || next.has(keyOf(row))).map((row) => [keyOf(row), row]));
  const order = [...rows.keys()];
  let previous = null;
  for (const [key, row] of next) {
    if (rows.has(key)) {
      if (isObject(row) && !same(old.get(key), row)) rows.set(key, mergeFields(old.get(key) ?? {}, row, rows.get(key)));
    } else if (!old.has(key)) {
      // A new row goes where this tab put it: after the one before it.
      order.splice(previous == null ? 0 : order.indexOf(previous) + 1, 0, key);
      rows.set(key, row);
    } else continue; // Removed in the other tab.
    previous = key;
  }
  return order.map((key) => rows.get(key));
}

/** `name` is the key in the store, which decides what identifies a row. */
export function mergeChange(name, before, after, stored) {
  if (stored === undefined || same(before, stored)) return after;
  if (name === "log") return { expenses: mergeRows(before.expenses, after.expenses, stored.expenses, byID), dates: mergeFields(before.dates, after.dates, stored.dates) };
  if ([before, after, stored].every(Array.isArray)) return mergeRows(before, after, stored, name === "feed" ? feedKey : byID);
  return [before, after, stored].every(isObject) ? mergeFields(before, after, stored) : after;
}
