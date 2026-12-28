import { h, icon, osIconName } from "../dom.js";
import { iconButton, showMenu } from "../ui.js";
import * as terminals from "./sessions.js";

export function createSessionTabs({ strip, end, app }) {
  let renaming = null;

  function activate(session) {
    terminals.setActive(session.id);
    app.go("terminals");
  }

  function startRename(session, label) {
    renaming = session.id;
    const input = h("input", { class: "tab-rename", value: session.label, spellcheck: false });
    let done = false;
    const finish = (commit) => {
      if (done) return;
      done = true;
      renaming = null;
      if (commit) terminals.rename(session, input.value);
      else render();
    };
    input.addEventListener("keydown", (event) => {
      event.stopPropagation();
      if (event.key === "Enter") finish(true);
      if (event.key === "Escape") finish(false);
    });
    input.addEventListener("blur", () => finish(true));
    input.addEventListener("click", (event) => event.stopPropagation());
    label.replaceWith(input);
    input.focus();
    input.select();
  }

  function menu(session, x, y, label) {
    const broken = session.status === "error" || session.status === "disconnected";
    showMenu({
      x,
      y,
      items: [
        broken && { icon: "refresh", label: "Reconnect", onSelect: () => terminals.reconnect(session) },
        { icon: "content-copy-outlined", label: "Duplicate", onSelect: () => terminals.duplicate(session) },
        { icon: "drive-file-rename-outline", label: "Rename", onSelect: () => startRename(session, label) },
        { icon: "close", label: "Close", danger: true, onSelect: () => terminals.closeSession(session) },
      ],
    });
  }

  function tab(session, inTerminals) {
    const selected = inTerminals && session.id === terminals.state.activeId;
    const label = h("span", { class: "tab-label", text: session.label });
    // The system icon turns into an x when the pointer is on it.
    const close = h(
      "button",
      {
        type: "button",
        class: "tab-close",
        "data-tip": "Close",
        "aria-label": "Close " + session.label,
        onClick: (event) => {
          event.stopPropagation();
          terminals.closeSession(session);
        },
      },
      icon(osIconName(session.os), 16, "tab-os"),
      icon("close", 15, "tab-x"),
    );
    label.addEventListener("dblclick", (event) => {
      event.stopPropagation();
      startRename(session, label);
    });
    return h(
      "div",
      {
        class: ["tab", "is-" + session.status, selected && "is-selected"],
        role: "tab",
        tabIndex: 0,
        "aria-selected": String(selected),
        onClick: () => activate(session),
        onKeydown: (event) => {
          if (event.key === "Enter" && event.target === event.currentTarget) activate(session);
        },
        onAuxclick: (event) => {
          if (event.button === 1) terminals.closeSession(session);
        },
        onContextmenu: (event) => {
          event.preventDefault();
          menu(session, event.clientX, event.clientY, label);
        },
      },
      close,
      label,
      session.hasUnseenOutput && !selected && h("span", { class: "output-dot" }),
    );
  }

  let lastActive = null;

  function render() {
    if (renaming) return;
    const inTerminals = app.current() === "terminals";
    const scrollLeft = strip.scrollLeft;
    strip.replaceChildren(...terminals.sessions.map((s) => tab(s, inTerminals)));
    strip.scrollLeft = scrollLeft;
    const active = inTerminals ? terminals.state.activeId : null;
    if (active && active !== lastActive) strip.querySelector(".is-selected")?.scrollIntoView({ block: "nearest", inline: "nearest" });
    lastActive = active;

    const open = terminals.state.snippetsOpen;
    const toggle = iconButton({ icon: "code", size: 18, tooltip: open ? "Hide snippets" : "Show snippets", onClick: terminals.toggleSnippets });
    toggle.setAttribute("aria-pressed", String(open));
    end.replaceChildren(...(inTerminals ? [toggle] : []));
  }

  return { render };
}
