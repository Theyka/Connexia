import { h, icon, toDate, uuid } from "../dom.js";
import * as terminals from "../ssh/sessions.js";
import * as store from "../store.js";
import {
  button, confirmDialog, copyToClipboard, emptyState, iconButton, noResults, openDialog, openPanel, panelHeader, panelLayout,
  showMenu, snackbar, textField,
} from "../ui.js";
import { gap, moreButton, multiSelect, onRightClick, openMenu, page, plural, replaceKeepingScroll, searchBox, tile, trackHover } from "./common.js";

const SORTS = [
  { value: "newest", label: "Newest first" },
  { value: "oldest", label: "Oldest first" },
  { value: "alphaAsc", label: "Name, A to Z" },
  { value: "alphaDesc", label: "Name, Z to A" },
];

function compare(sort) {
  const title = (s) => (s.title || "").toLowerCase();
  const time = (s) => toDate(s.updatedAt)?.getTime() ?? 0;
  switch (sort) {
    case "alphaAsc":
      return (a, b) => title(a).localeCompare(title(b));
    case "alphaDesc":
      return (a, b) => title(b).localeCompare(title(a));
    case "oldest":
      return (a, b) => time(a) - time(b);
    default:
      return (a, b) => time(b) - time(a);
  }
}

export function createSnippetsScreen(app) {
  let query = "";
  let sort = "newest";
  let panel = null;

  const search = searchBox("Search snippets", (value) => {
    query = value;
    render();
  });
  const sortButton = button({
    variant: "outlined",
    size: "small",
    className: "sort-btn",
    label: SORTS[0].label,
    onClick: () =>
      showMenu({
        anchor: sortButton,
        items: SORTS.map((option) => ({
          icon: option.value === sort ? "check" : null,
          className: option.value === sort ? null : "is-indented",
          label: option.label,
          onSelect: () => {
            sort = option.value;
            sortButton.querySelector(".btn-label").textContent = option.label;
            render();
          },
        })),
      }),
  });
  sortButton.setAttribute("aria-label", "Sort snippets");
  sortButton.append(icon("keyboard-arrow-down", 16));
  const view = page({
    title: "Snippets",
    sub: "Commands you can send to a terminal",
    actions: button({ icon: "add", iconSize: 18, label: "New snippet", onClick: () => openEditor(null) }),
    tools: [search.el, sortButton],
  });
  const hover = trackHover(view.scroll);
  const select = multiSelect(view, app, {
    isMarked: (key) => panel?.targetId === key,
    actions: () => [{ icon: "delete-outline", label: "Delete", danger: true, onClick: deleteSelection }],
  });

  function render() {
    const snippets = store.data().snippets;
    const q = query.trim().toLowerCase();
    const filtered = snippets
      .filter((s) => !q || (s.title || "").toLowerCase().includes(q) || (s.command || "").toLowerCase().includes(q))
      .sort(compare(sort));

    let nodes;
    if (snippets.length === 0) {
      nodes = [
        emptyState({
          icon: "code",
          title: "No snippets yet",
          message: "Save commands you use often and run them in any open session with one click.",
          action: button({ icon: "add", iconSize: 18, label: "New snippet", onClick: () => openEditor(null) }),
        }),
      ];
    } else if (filtered.length === 0) {
      nodes = [noResults("Nothing matches your search")];
    } else {
      nodes = [h("div", { class: "snippets" }, filtered.map(snippetCard))];
    }
    replaceKeepingScroll(view, nodes);
    select.redrawn(filtered.map((s) => s.id));
  }

  function snippetCard(snippet) {
    const open = (at) => snippetMenu(snippet, at);
    const stop = (el) => {
      el.addEventListener("click", (event) => event.stopPropagation());
      return el;
    };
    const card = h(
      "article",
      { class: "snippet-card", dataset: { key: snippet.id }, onClick: select.click(snippet.id, () => openEditor(snippet)) },
      h("h3", { class: "ellipsis", text: snippet.title }),
      h("pre", { text: snippet.command }),
      h(
        "div",
        { class: "snippet-foot" },
        stop(button({ size: "small", icon: "play-arrow", iconSize: 15, label: "Run", tooltip: "Run in the open session", onClick: () => app.runSnippet(snippet) })),
        stop(button({ variant: "outlined", size: "small", label: "Copy", onClick: () => copyToClipboard(snippet.command, "Command copied") })),
        h("span", { class: "spacer" }),
        stop(iconButton({ icon: "edit-outlined", size: 17, tooltip: "Edit", onClick: () => openEditor(snippet) })),
        moreButton(snippet.title, open),
      ),
    );
    return onRightClick(card, open);
  }

  function snippetMenu(snippet, at) {
    openMenu(at, [
      { icon: "play-arrow", label: "Run", onSelect: () => app.runSnippet(snippet) },
      {
        icon: "playlist-play",
        label: "Run in all sessions",
        onSelect: () => {
          const count = terminals.runAll(snippet.command);
          snackbar(count ? `Sent to ${plural(count, "session")}` : "No open sessions", 2000);
        },
      },
      {
        icon: "content-paste",
        label: "Paste without running",
        onSelect: () => {
          if (terminals.paste(snippet.command)) app.go("terminals");
          else snackbar("No open sessions", 2000);
        },
      },
      { icon: "content-copy-outlined", label: "Copy", onSelect: () => copyToClipboard(snippet.command, "Command copied") },
      { icon: "visibility-outlined", label: "View full command", onSelect: () => viewMore(snippet) },
      { icon: "edit-outlined", label: "Edit", onSelect: () => openEditor(snippet) },
      select.menuItem(snippet.id),
      "divider",
      { icon: "delete-outline", label: "Delete", danger: true, onSelect: () => deleteSnippet(snippet) },
    ]);
  }

  function viewMore(snippet) {
    openDialog({
      title: h("span", { class: "ellipsis", text: snippet.title }),
      width: "560px",
      content: h("pre", { class: "snippet-view", text: snippet.command }),
      actions: [
        {
          label: "Copy",
          icon: "content-copy-outlined",
          onClick: (close) => {
            copyToClipboard(snippet.command, "Command copied");
            close();
          },
        },
        { label: "Close", variant: "filled" },
      ],
    });
  }

  async function deleteSnippet(snippet) {
    const confirmed = await confirmDialog({ title: "Delete snippet?", message: `Delete "${snippet.title}"?` });
    if (!confirmed) return;
    app.save((d) => {
      d.snippets = d.snippets.filter((s) => s.id !== snippet.id);
    });
  }

  async function deleteSelection() {
    const ids = [...select.picked];
    if (ids.length === 0) return;
    const confirmed = await confirmDialog({ title: "Delete snippets?", message: `Delete ${plural(ids.length, "snippet")}? This cannot be undone.` });
    if (!confirmed) return;
    await app.save((d) => {
      d.snippets = d.snippets.filter((s) => !ids.includes(s.id));
    });
  }

  function openEditor(snippet) {
    panel?.close();
    panel = openPanel(view.el, {
      build: (p) => snippetForm(app, p, snippet),
      onClose: () => {
        panel = null;
        select.sync();
      },
    });
    panel.targetId = snippet?.id ?? null;
    select.sync();
  }

  return {
    el: view.el,
    update() {
      render();
      if (panel?.targetId && !store.data().snippets.some((s) => s.id === panel.targetId)) {
        panel.close();
      }
    },
    show() {
      select.show();
      render();
    },
    hide: select.hide,
    editHovered() {
      const snippet = store.data().snippets.find((s) => s.id === hover.key);
      if (snippet) openEditor(snippet);
      return Boolean(snippet);
    },
  };
}

function snippetForm(app, panel, snippet) {
  const title = textField({ label: "Name", optional: true, hint: "Disk usage", value: snippet?.title, autofocus: true });
  const command = textField({
    label: "Command",
    hint: "df -h | sort -k5 -r",
    multiline: true,
    rows: 14,
    mono: true,
    value: snippet?.command,
    onInput: () => command.setError(null),
  });

  async function save() {
    const text = command.value.trim();
    if (!text) {
      command.setError("Enter a command");
      return;
    }
    let name = title.value.trim();
    if (!name) {
      const firstLine = text.split("\n")[0].trim();
      name = firstLine || "Untitled";
      if (name.length > 40) name = name.slice(0, 40) + "…";
    }
    const now = new Date().toISOString();
    const id = snippet?.id ?? uuid();
    const ok = await app.save((d) => {
      const existing = d.snippets.find((s) => s.id === id);
      const fields = { id, title: name, command: text, createdAt: existing?.createdAt ?? now, updatedAt: now };
      if (existing) Object.assign(existing, fields);
      else d.snippets.push({ workspaceId: null, ...fields });
    });
    if (ok) panel.close();
  }

  return panelLayout({
    header: panelHeader({ tile: tile("code"), title: snippet ? "Edit snippet" : "New snippet", subtitle: "Run it in any open session", onClose: () => panel.close() }),
    children: [h("section", { class: "step" }, title.el, gap(12), command.el)],
    footer: [
      button({ variant: "outlined", label: "Cancel", onClick: () => panel.close() }),
      button({ label: "Save snippet", block: true, onClick: save }),
    ],
  });
}

export function openSnippetPanel(host, app, snippet) {
  return openPanel(host, { build: (panel) => snippetForm(app, panel, snippet) });
}
