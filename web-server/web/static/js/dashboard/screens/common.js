import { h, icon } from "../dom.js";
import { enableBandSelection } from "../selection.js";
import { iconButton, showMenu, textField } from "../ui.js";

export function searchBox(placeholder, onInput) {
  return textField({ hint: placeholder, prefixIcon: "search", clearable: true, className: "tf-search", onInput });
}

export function gap(size) {
  return h("div", { class: "sp-" + size });
}

// Every section has the same frame: a title with its buttons, a row of filters, then the content.
export function page({ title, sub, actions, tools, className }) {
  const subEl = h("p", { class: "page-sub", text: sub || "" });
  const list = h("div", { class: "page-list" });
  const scroll = h(
    "div",
    { class: "scroll" },
    h(
      "header",
      { class: "page-head" },
      h("div", { class: "page-titles" }, h("h1", { text: title }), subEl),
      actions instanceof Node ? actions : actions && h("div", { class: "page-actions" }, actions),
    ),
    tools && h("div", { class: "tools" }, tools),
    list,
  );
  const body = h("div", { class: "screen-body" }, scroll);
  return {
    el: h("section", { class: ["screen", className] }, body),
    body,
    scroll,
    list,
    setSub: (text) => (subEl.textContent = text),
  };
}

// Filter buttons; only one is on at a time. Pass new options to `set` when they depend on the data.
export function filterChips({ options, value, onChange }) {
  let current = value;
  let items = options;
  const el = h("div", { class: "chips", role: "group", "aria-label": "Filter" });
  const render = () =>
    el.replaceChildren(
      ...items.map((option) =>
        h("button", {
          type: "button",
          class: "chip",
          text: option.label,
          "aria-pressed": String(option.value === current),
          onClick: () => {
            current = option.value;
            render();
            onChange(current);
          },
        }),
      ),
    );
  render();
  return {
    el,
    get value() {
      return current;
    },
    set(next) {
      if (JSON.stringify(next) === JSON.stringify(items)) return;
      items = next;
      if (!items.some((option) => option.value === current)) current = items[0].value;
      render();
    },
  };
}

export function heading(text, count, ...extra) {
  return h("h2", { class: "page-heading" }, text, count != null && h("small", { text: String(count) }), extra);
}

export const plural = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;

function isLight(color) {
  const value = parseInt(color.slice(1), 16);
  const [r, g, b] = [value >> 16, (value >> 8) & 255, value & 255];
  return (r * 299 + g * 587 + b * 114) / 1000 > 165;
}

export function tile(iconName, color, small) {
  return h(
    "span",
    { class: ["tile", small && "is-small"], style: color ? { background: color, color: isLight(color) ? "#12141a" : "#fff" } : null },
    icon(iconName, small ? 17 : 21),
  );
}

// Colors are saved the way the app does it: one ARGB number.
export function colorFromInt(value) {
  if (value == null) return null;
  return "#" + (Number(value) & 0xffffff).toString(16).padStart(6, "0");
}

const colorToInt = (hex) => (parseInt(hex.slice(1), 16) | 0xff000000) >>> 0;
const COLORS = ["#eb5522", "#ce0055", "#438fed", "#7a5cf0", "#17a05a", "#1296b8", "#b7791f", "#5b6478"];

export function colorField({ label = "Color", value, noneLabel, onChange }) {
  let current = colorFromInt(value);
  const row = h("div", { class: "swatches", role: "radiogroup", "aria-label": label });
  const pick = (color) => {
    current = color;
    render();
    onChange(color ? colorToInt(color) : null);
  };
  const swatch = (color, name) =>
    h(
      "button",
      {
        type: "button",
        class: ["swatch", !color && "is-none"],
        role: "radio",
        "aria-checked": String(current === color),
        "aria-label": name,
        "data-tip": name,
        style: { "--c": color },
        onClick: () => pick(color),
      },
      !color && icon("close", 13),
    );
  const render = () => {
    const custom = current && !COLORS.includes(current);
    const input = h("input", { type: "color", value: current || COLORS[2], "aria-label": "Choose another color" });
    input.addEventListener("change", () => pick(input.value));
    row.replaceChildren(
      swatch(null, noneLabel),
      ...COLORS.map((color) => swatch(color, color)),
      h(
        "span",
        { class: "swatch is-custom", "aria-checked": String(Boolean(custom)), style: { "--c": custom ? current : null }, "data-tip": "Another color" },
        !custom && icon("add", 14),
        input,
      ),
    );
  };
  render();
  return { el: h("div", { class: "field" }, h("span", { class: "tf-label", text: label }), row) };
}

// The three dots. `open` gets where the menu should appear, the same as a right click does.
export function moreButton(name, open) {
  const el = iconButton({ icon: "more-horiz", size: 18, onClick: () => open({ anchor: el }) });
  el.setAttribute("aria-label", "More for " + name);
  el.addEventListener("click", (event) => event.stopPropagation());
  el.addEventListener("dblclick", (event) => event.stopPropagation());
  return el;
}

export function onRightClick(el, open) {
  el.addEventListener("contextmenu", (event) => {
    event.preventDefault();
    open({ x: event.clientX, y: event.clientY });
  });
  return el;
}

export function openMenu(at, items) {
  showMenu({ ...at, items: items.filter(Boolean) });
}

// One line of a list: an icon, a name with a smaller line below, some values, then its buttons.
export function listRow({ key, selected, tile: tileNode, title, extras, sub, mono, cells = [], actions, tooltip, onClick, onMenu }) {
  const el = h(
    "div",
    {
      class: ["list-row", selected && "is-selected", onClick && "is-link"],
      dataset: key != null ? { key } : {},
      "data-tip": tooltip,
      "data-tip-wait": tooltip ? "700" : null,
    },
    tileNode,
    h(
      "div",
      { class: "list-text" },
      h("div", { class: "list-title" }, h("b", { text: title }), extras),
      sub && h("small", { class: mono ? "mono" : null, text: sub }),
    ),
    cells.map((cell, i) => h("div", { class: ["list-cell", "is-" + (i + 1)] }, cell)),
    h("div", { class: "list-actions" }, actions),
  );
  if (onClick) el.addEventListener("click", onClick);
  if (onMenu) onRightClick(el, onMenu);
  return el;
}

export function listBox(rows, className) {
  return h("div", { class: ["list-box", className] }, rows);
}

export function replaceKeepingScroll(view, nodes) {
  const top = view.scroll.scrollTop;
  view.list.replaceChildren(...nodes);
  view.scroll.scrollTop = top;
}

export function markSelected(root, isSelected) {
  for (const card of root.querySelectorAll("[data-key]")) {
    card.classList.toggle("is-selected", isSelected(card.dataset.key));
  }
}

export function modKey(event) {
  return event.ctrlKey || event.metaKey;
}

export function trackHover(scroller) {
  const hover = { key: null };
  scroller.addEventListener("pointerover", (event) => {
    hover.key = event.target.closest("[data-key]")?.dataset.key ?? null;
  });
  scroller.addEventListener("pointerleave", () => {
    hover.key = null;
  });
  return hover;
}

// Forms for something new have numbered steps, so it is clear what to fill in first.
export function step(number, title, children) {
  return h(
    "section",
    { class: "step" },
    h("h3", {}, number != null && h("span", { class: "step-number", text: String(number) }), title),
    children,
  );
}

export function moreOptions(summary, children, open = false) {
  const body = h("div", { class: "more-body" }, children);
  body.hidden = !open;
  const toggle = h(
    "button",
    {
      type: "button",
      class: "more-toggle",
      "aria-expanded": String(open),
      onClick: () => {
        body.hidden = !body.hidden;
        toggle.setAttribute("aria-expanded", String(!body.hidden));
      },
    },
    h("span", {}, h("b", { text: "More options" }), h("small", { text: summary })),
    icon("keyboard-arrow-down", 18),
  );
  return h("section", { class: "step" }, toggle, body);
}

// Picking several cards: drag a box around them, Ctrl+click, or "Select" in the menu.
export function multiSelect(view, app, { actions, isMarked }) {
  const picked = new Set();
  let visible = false;

  const sync = () => {
    markSelected(view.scroll, (key) => picked.has(key) || (picked.size === 0 && Boolean(isMarked?.(key))));
    view.scroll.classList.toggle("is-picking", picked.size > 0);
    if (!visible || picked.size === 0) app.selectionBar.hide();
    else app.selectionBar.show({ count: picked.size, actions: actions(picked), onClose: clear });
  };
  const clear = () => {
    picked.clear();
    sync();
  };
  const toggle = (key) => {
    if (!picked.delete(key)) picked.add(key);
    sync();
  };

  enableBandSelection(view.scroll, {
    layer: view.body,
    getSelected: () => picked,
    onChange: (next) => {
      picked.clear();
      next.forEach((key) => picked.add(key));
      sync();
    },
    onEmptyClick: () => picked.size > 0 && clear(),
  });
  // Open menus, dialogs and panels take Escape first and mark the event as handled.
  document.addEventListener("keydown", (event) => {
    if (event.key === "Escape" && !event.defaultPrevented && visible && picked.size > 0) clear();
  });

  return {
    picked,
    sync,
    clear,
    toggle,
    // A click picks the card while others are picked or Ctrl is held. Otherwise it does its usual job.
    click: (key, action) => (event) => {
      if (modKey(event) || picked.size > 0) toggle(key);
      else action(event);
    },
    menuItem: (key) => ({ icon: "check-box", label: "Select", onSelect: () => toggle(key) }),
    // After the list was drawn again: forget cards that no longer exist.
    redrawn(keys) {
      const existing = new Set(keys);
      for (const key of [...picked]) if (!existing.has(key)) picked.delete(key);
      sync();
    },
    show: () => (visible = true),
    hide() {
      visible = false;
      picked.clear();
      sync();
    },
  };
}
