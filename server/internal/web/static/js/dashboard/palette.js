import { h, icon, osIconName } from "./dom.js";
import * as store from "./store.js";
import * as terminals from "./ssh/sessions.js";
import { onEscape, snackbar } from "./ui.js";
import { colorFromInt, tile } from "./screens/common.js";

const LIMIT = 6;
let openPalette = null;

// Find a host and connect, go to a page or run a snippet, all from one box.
export function showPalette(app, sections) {
  if (openPalette) return;
  let items = [];
  let active = 0;

  const input = h("input", { class: "palette-input", placeholder: "Search hosts, pages and snippets", spellcheck: false, "aria-label": "Search or connect" });
  const list = h("div", { class: "palette-list", role: "listbox" });
  const barrier = h(
    "div",
    { class: "dialog-barrier palette-barrier" },
    h("div", { class: "palette", role: "dialog", "aria-modal": "true", "aria-label": "Search or connect" }, h("div", { class: "palette-head" }, icon("search", 19), input, h("kbd", { text: "Esc" })), list),
  );
  const returnTo = document.activeElement;

  function close() {
    if (openPalette !== close) return;
    openPalette = null;
    removeEscape();
    barrier.remove();
    if (returnTo?.isConnected) returnTo.focus?.();
  }
  const removeEscape = onEscape(close);
  openPalette = close;

  function find(query) {
    const q = query.trim().toLowerCase();
    const has = (...values) => values.some((value) => (value || "").toLowerCase().includes(q));
    const data = store.data();
    const time = (host) => new Date(host.lastConnected || 0).getTime();
    const hosts = data.hosts
      .filter((host) => has(host.name, host.address, host.username, host.tags))
      .sort((a, b) => time(b) - time(a))
      .slice(0, q ? 20 : LIMIT)
      .map((host) => ({
        group: q ? "Hosts" : "Recent hosts",
        tile: tile(osIconName(host.os), colorFromInt(host.color || data.groups.find((g) => g.id === host.groupId)?.color), true),
        title: host.name,
        sub: host.username ? `${host.username}@${host.address}` : host.address,
        hint: "Connect",
        run: () => app.connect(host),
      }));
    const pages = sections
      .filter((section) => has(section.label))
      .map((section) => ({ group: "Go to", tile: tile(section.icon, null, true), title: section.label, hint: "Open", run: () => app.go(section.id) }));
    const snippets = q
      ? data.snippets
          .filter((snippet) => has(snippet.title, snippet.command))
          .slice(0, LIMIT)
          .map((snippet) => ({
            group: "Snippets",
            tile: tile("code", null, true),
            title: snippet.title,
            sub: (snippet.command || "").replace(/\n/g, " "),
            hint: "Run",
            run: () => app.runSnippet(snippet),
          }))
      : [];
    return [...hosts, ...pages, ...snippets];
  }

  function choose(item) {
    close();
    item.run();
  }

  function mark(index) {
    active = index;
    const nodes = list.querySelectorAll(".palette-item");
    nodes.forEach((node, i) => {
      node.classList.toggle("is-active", i === index);
      node.setAttribute("aria-selected", String(i === index));
    });
    nodes[index]?.scrollIntoView({ block: "nearest" });
  }

  function render() {
    items = find(input.value);
    let group = null;
    list.replaceChildren(
      ...(items.length
        ? items.flatMap((item, i) => {
            const row = h(
              "button",
              { type: "button", class: "palette-item", role: "option", tabIndex: -1, onClick: () => choose(item) },
              item.tile,
              h("span", { class: "palette-text" }, h("b", { text: item.title }), item.sub && h("small", { text: item.sub })),
              h("span", { class: "palette-hint", text: item.hint }),
            );
            row.addEventListener("pointermove", () => active !== i && mark(i));
            const nodes = item.group === group ? [row] : [h("div", { class: "palette-group", text: item.group }), row];
            group = item.group;
            return nodes;
          })
        : [h("div", { class: "no-results", text: "Nothing matches your search" })]),
    );
    mark(0);
    list.scrollTop = 0;
  }

  input.addEventListener("input", render);
  input.addEventListener("keydown", (event) => {
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      if (items.length) mark((active + (event.key === "ArrowDown" ? 1 : -1) + items.length) % items.length);
    } else if (event.key === "Enter" && items[active]) {
      event.preventDefault();
      choose(items[active]);
    }
  });
  barrier.addEventListener("pointerdown", (event) => {
    if (event.target === barrier) close();
  });
  document.body.append(barrier);
  render();
  input.focus();
}

export function runSnippet(app, snippet) {
  const session = terminals.activeSession();
  if (!terminals.run(snippet.command)) {
    snackbar("Connect to a host first, then run the snippet there.");
    return;
  }
  app.go("terminals");
  snackbar(`Sent to ${session?.label ?? "the terminal"}`, 2000);
}
