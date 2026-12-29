import { h, icon } from "../dom.js";
import * as store from "../store.js";
import * as terminals from "../ssh/sessions.js";
import { button, confirmDialog, copyToClipboard, iconButton, showMenu, snackbar, textField } from "../ui.js";
import { moreButton, onRightClick, openMenu, plural } from "./common.js";
import { openSnippetPanel } from "./snippets.js";

export function createTerminalsScreen(app) {
  const area = h("div", { class: "term-area" });
  const sidebar = h("aside", { class: "term-snippets", "aria-label": "Snippets" });
  const el = h("section", { class: "screen term-screen" }, area, sidebar);
  const panes = new Map();
  const expanded = new Set();
  let snippetsKey = "";
  let snippetQuery = "";
  let lastWheelZoom = 0;

  area.addEventListener(
    "wheel",
    (event) => {
      if (!event.ctrlKey) return;
      event.preventDefault();
      const now = Date.now();
      if (event.deltaY === 0 || now - lastWheelZoom < 80) return;
      lastWheelZoom = now;
      terminals.zoom(event.deltaY < 0 ? 1 : -1);
    },
    { passive: false },
  );

  function paneFor(session) {
    let entry = panes.get(session.id);
    if (entry) return entry;
    const overlay = h("div", { class: "term-overlay" });
    const pane = h("div", { class: "term-pane" }, session.el, overlay);
    session.el.addEventListener("contextmenu", (event) => {
      event.preventDefault();
      showMenu({
        x: event.clientX,
        y: event.clientY,
        items: [
          { icon: "content-copy-outlined", label: "Copy", onSelect: () => terminals.copySelection(session) },
          { icon: "content-paste", label: "Paste", onSelect: () => terminals.pasteClipboard(session) },
        ],
      });
    });
    entry = { pane, overlay, key: "" };
    panes.set(session.id, entry);
    area.append(pane);
    return entry;
  }

  function render() {
    const alive = new Set(terminals.sessions.map((s) => s.id));
    for (const [id, entry] of panes) {
      if (!alive.has(id)) {
        entry.pane.remove();
        panes.delete(id);
      }
    }
    for (const session of terminals.sessions) {
      const entry = paneFor(session);
      entry.pane.hidden = session.id !== terminals.state.activeId;
      const seconds = session.nextRetryAt ? Math.max(1, Math.ceil((session.nextRetryAt - Date.now()) / 1000)) : 0;
      const key = [session.status, session.error, session.autoRetry, seconds, session.pendingHostKey?.fingerprint].join("|");
      if (key !== entry.key) {
        entry.key = key;
        entry.overlay.replaceChildren(...overlayFor(session, seconds).filter(Boolean));
      }
    }
    sidebar.hidden = !terminals.state.snippetsOpen;
    if (terminals.state.snippetsOpen) renderSnippets();
  }

  function overlayFor(session, seconds) {
    const cover = (...children) => h("div", { class: "term-cover" }, h("div", { class: "term-message" }, children));
    const retryBanner = () =>
      h(
        "div",
        { class: "float-chip" },
        h("div", { class: "spinner is-small" }),
        h("span", { text: `Trying again in ${seconds} s` }),
        button({ variant: "text", size: "small", label: "Stop", onClick: () => terminals.stopAutoRetry(session) }),
      );
    const { address, port } = session.request;

    switch (session.status) {
      case "connecting":
        return [
          cover(
            h("div", { class: "spinner is-large" }),
            h("h2", { text: `${session.autoRetry ? "Reconnecting" : "Connecting"} to ${session.label}` }),
            h("p", { text: `${address}:${port}` }),
            button({ variant: "outlined", label: "Cancel", onClick: () => terminals.closeSession(session) }),
          ),
        ];
      case "verifying": {
        const pending = session.pendingHostKey;
        return [
          h(
            "div",
            { class: "term-cover" },
            h(
              "div",
              { class: "hostkey-card on-card" },
              h("h2", { text: "Do you trust this server?" }),
              h("p", { text: `This is the first time you connect to ${address}:${port}. If you know its fingerprint, check that it matches.` }),
              h("span", { class: "tf-label", text: `Fingerprint, ${pending?.keyType ?? "unknown type"}` }),
              h("code", { class: "hostkey-fingerprint", text: pending?.fingerprint ?? "" }),
              h("p", { class: "note", text: "You are asked only once. Connexia warns you if the server looks different later." }),
              h(
                "div",
                { class: "dialog-actions" },
                button({ variant: "outlined", label: "Cancel", onClick: () => terminals.resolveHostKey(session, false) }),
                button({ label: "Trust and connect", onClick: () => terminals.resolveHostKey(session, true) }),
              ),
            ),
          ),
        ];
      }
      case "error":
        return [
          cover(
            icon("error-outline", 40, "is-bad"),
            h("h2", { text: `Could not connect to ${session.label}` }),
            h("p", { text: session.error || "The connection failed" }),
            h(
              "div",
              { class: "pane-buttons" },
              button({ variant: "outlined", label: "Close", onClick: () => terminals.closeSession(session) }),
              button({ icon: "refresh", label: "Try again", onClick: () => terminals.reconnect(session) }),
            ),
          ),
          session.autoRetry && h("div", { class: "term-float" }, retryBanner()),
        ];
      case "disconnected":
        return [
          h(
            "div",
            { class: "term-float" },
            h("div", { class: "float-chip" }, h("span", { text: "Disconnected" }), button({ size: "small", icon: "refresh", iconSize: 15, label: "Reconnect", onClick: () => terminals.reconnect(session) })),
            session.autoRetry && retryBanner(),
          ),
        ];
      default:
        return [];
    }
  }

  function runSnippet(snippet) {
    if (!terminals.run(snippet.command)) snackbar("This session is not connected", 2000);
  }

  function pasteSnippet(snippet) {
    if (!terminals.paste(snippet.command)) snackbar("This session is not connected", 2000);
  }

  function toggleExpanded(snippet) {
    if (!expanded.delete(snippet.id)) expanded.add(snippet.id);
    renderSnippets();
  }

  function snippetMenu(snippet, at) {
    openMenu(at, [
      { icon: "play-arrow", label: "Run", onSelect: () => runSnippet(snippet) },
      {
        icon: "playlist-play",
        label: "Run in all sessions",
        onSelect: () => {
          const count = terminals.runAll(snippet.command);
          snackbar(count ? `Sent to ${plural(count, "session")}` : "No open sessions", 2000);
        },
      },
      { icon: "content-paste", label: "Paste without running", onSelect: () => pasteSnippet(snippet) },
      { icon: "content-copy-outlined", label: "Copy", onSelect: () => copyToClipboard(snippet.command, "Command copied") },
      { icon: "edit-outlined", label: "Edit", onSelect: () => openSnippetPanel(el, app, snippet) },
      "divider",
      {
        icon: "delete-outline",
        label: "Delete",
        danger: true,
        onSelect: async () => {
          const confirmed = await confirmDialog({ title: "Delete snippet?", message: `Delete "${snippet.title}"?` });
          if (!confirmed) return;
          app.save((d) => {
            d.snippets = d.snippets.filter((s) => s.id !== snippet.id);
          });
        },
      },
    ]);
  }

  // The search box stays in place while the list below it is drawn again.
  const snippetSearch = textField({
    hint: "Search snippets",
    prefixIcon: "search",
    clearable: true,
    className: "tf-search",
    onInput: (value) => {
      snippetQuery = value.trim().toLowerCase();
      renderSnippets(true);
    },
  });
  const snippetList = h("div", { class: "term-snippets-list" });
  const zoomBar = h("div", { class: "term-zoom" });
  sidebar.append(
    h(
      "div",
      { class: "term-snippets-head" },
      h("h2", { text: "Snippets" }),
      iconButton({ icon: "add", size: 18, tooltip: "New snippet", onClick: () => openSnippetPanel(el, app, null) }),
      iconButton({ icon: "close", size: 17, tooltip: "Hide snippets", onClick: terminals.toggleSnippets }),
    ),
    snippetSearch.el,
    snippetList,
    zoomBar,
  );

  function snippetRow(snippet) {
    const open = expanded.has(snippet.id);
    const menu = (at) => snippetMenu(snippet, at);
    const row = h(
      "article",
      { class: "term-snippet" },
      h("div", { class: "term-snippet-head" }, h("b", { class: "ellipsis", text: snippet.title }), moreButton(snippet.title, menu)),
      h("pre", {
        class: open ? "is-open" : null,
        text: snippet.command,
        "data-tip": open ? "Show less" : "Show the full command",
        "data-tip-wait": "900",
        onClick: () => toggleExpanded(snippet),
      }),
      h(
        "div",
        { class: "term-snippet-foot" },
        button({ size: "small", icon: "play-arrow", iconSize: 15, label: "Run", onClick: () => runSnippet(snippet) }),
        button({ variant: "outlined", size: "small", label: "Paste", tooltip: "Paste without running", onClick: () => pasteSnippet(snippet) }),
      ),
    );
    return onRightClick(row, menu);
  }

  function renderSnippets(force) {
    const snippets = store.data().snippets;
    const size = terminals.currentFontSize();
    const key = JSON.stringify([snippets.map((s) => [s.id, s.title, s.command]), size, [...expanded]]);
    if (!force && key === snippetsKey) return;
    snippetsKey = key;

    const shown = snippets.filter((s) => !snippetQuery || `${s.title}\n${s.command}`.toLowerCase().includes(snippetQuery));
    snippetSearch.el.hidden = snippets.length === 0;
    const top = snippetList.scrollTop;
    snippetList.replaceChildren(
      ...(snippets.length === 0
        ? [
            h(
              "div",
              { class: "term-snippets-empty" },
              h("p", { text: "Save commands you use often and run them here with one click." }),
              button({ icon: "add", label: "New snippet", onClick: () => openSnippetPanel(el, app, null) }),
            ),
          ]
        : shown.length
          ? shown.map(snippetRow)
          : [h("p", { class: "note", text: "Nothing matches your search" })]),
    );
    snippetList.scrollTop = top;
    zoomBar.replaceChildren(
      h("span", { text: "Text size" }),
      iconButton({ icon: "remove", size: 16, tooltip: "Smaller (Ctrl -)", disabled: size <= 8, onClick: () => terminals.zoom(-1) }),
      h("button", { type: "button", class: "term-zoom-value", "data-tip": "Normal size (Ctrl 0)", text: `${Math.round((size / 14) * 100)}%`, onClick: () => terminals.zoom(0) }),
      iconButton({ icon: "add", size: 16, tooltip: "Larger (Ctrl +)", disabled: size >= 28, onClick: () => terminals.zoom(1) }),
    );
  }

  terminals.onChange(render);

  return {
    el,
    update() {
      render();
    },
    show: render,
  };
}
