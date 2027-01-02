// Small helpers for building markup. `html` escapes every value put into it,
// so text from a feed can never become markup.
import { t } from "./i18n.js";

class Markup { constructor(text) { this.text = text; } toString() { return this.text; } }
const escape = (value) => String(value).replace(/[&<>"']/g, (char) => `&#${char.charCodeAt(0)};`);
const render = (value) => (value == null || value === false || value === true ? "" : Array.isArray(value) ? value.map(render).join("") : value instanceof Markup ? value.text : escape(value));
export const html = (strings, ...values) => new Markup(strings.reduce((text, part, index) => text + render(values[index - 1]) + part));
/** An address from outside: only web links are ever followed. */
export const safeURL = (url) => (/^https?:\/\//i.test(url ?? "") ? url : "#");

const PATHS = {
  feed: "M4 5h16M4 12h16M4 19h10", calendar: "M4 6h16v14H4zM4 10h16M8 3v4M16 3v4", search: "M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14zM16 16l5 5", bookmark: "M6 4h12v16l-6-4-6 4z",
  heart: "M12 20s-8-5-8-11a4.5 4.5 0 0 1 8-2.8A4.5 4.5 0 0 1 20 9c0 6-8 11-8 11z", gear: "M12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6zM12 3v3M12 18v3M3 12h3M18 12h3M5.6 5.6l2.2 2.2M16.2 16.2l2.2 2.2M18.4 5.6l-2.2 2.2M7.8 16.2l-2.2 2.2",
  refresh: "M20 11a8 8 0 1 0-2.3 6.3M20 5v6h-6", plus: "M12 5v14M5 12h14", close: "M6 6l12 12M18 6L6 18", back: "M15 5l-7 7 7 7", next: "M9 5l7 7-7 7", up: "M5 15l7-7 7 7", down: "M5 9l7 7 7-7", more: "M5 12h.01M12 12h.01M19 12h.01",
  bell: "M6 16V11a6 6 0 0 1 12 0v5l2 2H4zM10 21h4", bellOff: "M6 16V11a6 6 0 0 1 9-5.2M18 11v5l2 2H8M10 21h4M4 4l16 16", open: "M14 4h6v6M20 4l-9 9M18 14v6H4V6h6", share: "M12 15V4M8 8l4-4 4 4M5 13v7h14v-7", trash: "M5 7h14M9 7V4h6v3M7 7l1 13h8l1-13", edit: "M4 20h4L19 9l-4-4L4 16z", eyeOff: "M4 4l16 16M9.5 6.5A9 9 0 0 1 21 12a13 13 0 0 1-2.5 3.2M6.5 8A13 13 0 0 0 3 12a10 10 0 0 0 11 5.5",
};
export const icon = (name, filled = false) => html`<svg class="icon icon-${name}${filled ? " filled" : ""}" viewBox="0 0 24 24" aria-hidden="true"><path d="${PATHS[name]}"/></svg>`;
export const iconButton = (action, name, label, { id = "", filled = false, pressed } = {}) => html`<button type="button" class="icon-button" data-action="${action}" data-id="${id}" title="${label}" aria-label="${label}"${pressed == null ? "" : html` aria-pressed="${String(pressed)}"`}>${icon(name, filled)}</button>`;
export const chip = (action, id, label, isOn, extra = "") => html`<button type="button" class="chip" data-action="${action}" data-id="${id}" aria-pressed="${String(Boolean(isOn))}">${extra}${label}</button>`;
export const empty = (emoji, title, body, extra = "") => html`<div class="empty"><div class="empty-mark" aria-hidden="true">${emoji}</div><h2>${title}</h2><p>${body}</p>${extra}</div>`;
export const options = (entries, selected) => entries.map(([value, label]) => html`<option value="${value}"${String(value) === String(selected) ? html` selected` : ""}>${label}</option>`);
export const field = (label, control, hint = "") => html`<label class="field"><span>${label}</span>${control}${hint && html`<small>${hint}</small>`}</label>`;
export const toggle = (name, label, isOn, attributes = "") => html`<label class="toggle"><span>${label}</span><input type="checkbox" role="switch" name="${name}"${isOn ? html` checked` : ""}${attributes}></label>`;

/** Replaces the content only when it changed, and gives the focus back. */
const shown = new WeakMap();
// Replacing a field while an input method composes in it cuts the word off.
let composingIn = null;
document.addEventListener("compositionstart", (event) => { composingIn = event.target; });
document.addEventListener("compositionend", () => { composingIn = null; });
export function paint(element, markup) {
  const text = render(markup);
  if (shown.get(element) === text || (composingIn && element.contains(composingIn))) return;
  shown.set(element, text);
  const active = element.contains(document.activeElement) ? document.activeElement : null;
  const selection = active?.matches("input[type=text], input[type=search]") ? [active.selectionStart, active.selectionEnd, active.value] : null;
  const key = active && (active.id ? `#${CSS.escape(active.id)}` : active.dataset.action ? `[data-action="${CSS.escape(active.dataset.action)}"][data-id="${CSS.escape(active.dataset.id ?? "")}"]` : null);
  const rowScroll = [...element.querySelectorAll(".chips")].map((row) => row.scrollLeft);
  element.innerHTML = text;
  element.querySelectorAll(".chips").forEach((row, index) => { row.scrollLeft = rowScroll[index] ?? 0; });
  const target = key && element.querySelector(key);
  if (!target) return;
  target.focus({ preventScroll: true });
  if (selection) { target.value = selection[2]; target.setSelectionRange(selection[0], selection[1]); }
}

// A picture that no longer loads leaves no broken frame behind.
document.addEventListener("error", (event) => { if (event.target.matches?.("img")) event.target.remove(); }, true);

// MARK: dialogs

/** Shows a form. `onSubmit(values, action)` returns an error text to stay open. */
export function openForm({ title, body, submit = t("save"), danger = null, onSubmit, onInput }) {
  const dialog = document.createElement("dialog");
  dialog.setAttribute("aria-label", title);
  dialog.innerHTML = render(html`<form method="dialog" novalidate>
    <header><h2>${title}</h2><button type="button" class="icon-button" data-close aria-label="${t("close")}">${icon("close")}</button></header>
    <div class="form-body">${body}</div><p class="form-error" role="alert"></p>
    <footer>${danger && html`<button type="submit" class="button danger" value="danger">${danger}</button>`}<span class="grow"></span><button type="button" class="button" data-close>${t("cancel")}</button><button type="submit" class="button primary" value="save">${submit}</button></footer>
  </form>`);
  // The first submit button is what Return presses, and that must be Save.
  const form = dialog.querySelector("form"), footer = form.querySelector("footer"), save = footer.querySelector(".primary");
  footer.prepend(save);
  form.addEventListener("submit", (event) => {
    event.preventDefault();
    const error = onSubmit(Object.fromEntries(new FormData(form)), event.submitter?.value ?? "save", new FormData(form));
    if (error) form.querySelector(".form-error").textContent = error;
    else dialog.close();
  });
  if (onInput) { form.addEventListener("input", () => onInput(form)); onInput(form); }
  return present(dialog);
}
export const confirmAction = (title, message, action, onConfirm) => {
  const dialog = document.createElement("dialog");
  dialog.className = "confirm";
  dialog.innerHTML = render(html`<h2>${title}</h2><p>${message}</p><footer><button type="button" class="button" data-close autofocus>${t("cancel")}</button><button type="button" class="button danger" data-confirm>${action}</button></footer>`);
  dialog.querySelector("[data-confirm]").addEventListener("click", () => { dialog.close(); onConfirm(); });
  return present(dialog);
};
/** `entries`: [icon, label, action, isDanger] */
export function openMenu(title, entries) {
  const dialog = document.createElement("dialog"), rows = entries.filter(Boolean);
  dialog.className = "menu";
  dialog.setAttribute("aria-label", title);
  dialog.innerHTML = render(html`<p class="menu-title">${title}</p>${rows.map(([mark, label, , isDanger], index) => html`<button type="button" class="menu-row${isDanger ? " danger-text" : ""}" data-row="${index}">${icon(mark)}${label}</button>`)}<button type="button" class="menu-row" data-close>${icon("close")}${t("cancel")}</button>`);
  dialog.addEventListener("click", (event) => {
    const row = event.target.closest("[data-row]");
    if (row) { dialog.close(); rows[row.dataset.row][2](); }
  });
  return present(dialog);
}
function present(dialog) {
  dialog.addEventListener("click", (event) => { if ((event.target === dialog && !dialog.querySelector("form")) || event.target.closest("[data-close]")) dialog.close(); });
  dialog.addEventListener("close", () => dialog.remove());
  document.body.append(dialog);
  dialog.showModal();
  return dialog;
}

let toastTimer;
export function toast(message) {
  const element = document.getElementById("toast");
  element.textContent = message;
  element.classList.add("visible");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => element.classList.remove("visible"), 4000);
}
