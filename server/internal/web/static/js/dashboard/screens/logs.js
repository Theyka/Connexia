import { fmt, h, toDate } from "../dom.js";
import * as store from "../store.js";
import { button, confirmDialog, emptyState, iconButton, noResults, snackbar } from "../ui.js";
import { filterChips, listBox, listRow, page, plural, replaceKeepingScroll, searchBox, tile } from "./common.js";

const PAGE_SIZE = 50;

export function createLogsScreen(app) {
  let query = "";
  let shown = PAGE_SIZE;
  let total = 0;

  const reset = () => {
    shown = PAGE_SIZE;
    render();
  };
  const search = searchBox("Search logs", (value) => {
    query = value;
    reset();
  });
  const filter = filterChips({
    options: [
      { value: "all", label: "All" },
      { value: "active", label: "Active" },
      { value: "ended", label: "Ended" },
    ],
    value: "all",
    onChange: reset,
  });
  const clear = button({ variant: "outlined", label: "Clear logs", onClick: clearLogs });
  const view = page({ title: "Logs", actions: clear, tools: [search.el, filter.el] });

  view.scroll.addEventListener("scroll", () => {
    if (shown < total && view.scroll.scrollTop + view.scroll.clientHeight >= view.scroll.scrollHeight - 300) {
      shown += PAGE_SIZE;
      render();
    }
  });

  const isActive = (log) => log.disconnectedAt == null;
  const findHost = (log) => store.data().hosts.find((host) => host.address === log.address && (!host.username || host.username === log.username));

  function render() {
    const all = store.data().sessionLogs;
    const q = query.trim().toLowerCase();
    const logs = all
      .filter((log) => filter.value === "all" || isActive(log) === (filter.value === "active"))
      .filter((log) => !q || `${log.username}@${log.address} ${findHost(log)?.name ?? ""}`.toLowerCase().includes(q))
      .sort((a, b) => (toDate(b.connectedAt)?.getTime() ?? 0) - (toDate(a.connectedAt)?.getTime() ?? 0));
    total = logs.length;
    clear.disabled = all.length === 0;
    view.setSub(all.length ? `${plural(all.length, "session")}, newest first` : "When you connected and for how long");

    let nodes;
    if (all.length === 0) {
      nodes = [
        emptyState({
          icon: "receipt-long-outlined",
          title: "No sessions yet",
          message: "Every connection is written down here with its start, end and duration.",
        }),
      ];
    } else if (logs.length === 0) {
      nodes = [noResults(q ? "Nothing matches your search" : "Nothing here")];
    } else {
      nodes = [listBox(logs.slice(0, shown).map(row), "logs-list")];
      if (shown < logs.length) {
        nodes.push(
          h(
            "div",
            { class: "logs-more" },
            button({
              variant: "outlined",
              label: "Show more",
              onClick: () => {
                shown += PAGE_SIZE;
                render();
              },
            }),
          ),
        );
      }
    }
    replaceKeepingScroll(view, nodes);
  }

  function row(log) {
    const active = isActive(log);
    const host = findHost(log);
    const login = `${log.username}@${log.address}`;
    return listRow({
      tile: tile("terminal", null, true),
      title: host?.name ?? log.address,
      sub: login,
      tooltip: active ? `Connected ${fmt.second(log.connectedAt)}` : `Connected ${fmt.second(log.connectedAt)}\nEnded ${fmt.second(log.disconnectedAt)}`,
      cells: [
        h("span", { class: active ? "pill is-ok" : "pill", text: active ? "Active" : "Ended" }),
        h("span", { text: fmt.minute(log.connectedAt) }),
        h("span", { text: active ? "" : fmt.duration(toDate(log.disconnectedAt) - toDate(log.connectedAt)) }),
      ],
      actions: host && iconButton({ icon: "terminal", size: 17, tooltip: `Connect to ${host.name}`, onClick: () => app.connect(host) }),
    });
  }

  async function clearLogs() {
    const count = store.data().sessionLogs.length;
    const confirmed = await confirmDialog({
      title: "Clear logs?",
      message: `Remove ${count === 1 ? "the logged session" : `all ${count} logged sessions`}? This cannot be undone.`,
      confirmLabel: "Clear",
    });
    if (!confirmed) return;
    const ok = await app.save((d) => {
      d.sessionLogs = [];
    });
    if (ok) snackbar("Logs cleared");
  }

  return { el: view.el, update: render, show: render };
}
