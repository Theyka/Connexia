import { ago, fmt, h } from "../dom.js";
import * as store from "../store.js";
import { confirmDialog, copyToClipboard, emptyState, iconButton, noResults } from "../ui.js";
import { listBox, listRow, moreButton, multiSelect, openMenu, page, plural, replaceKeepingScroll, searchBox, tile } from "./common.js";

export function createKnownHostsScreen(app) {
  let query = "";
  const search = searchBox("Search known hosts", (value) => {
    query = value;
    render();
  });
  const view = page({
    title: "Known hosts",
    sub: "Servers you trusted. Connexia warns you if one of them suddenly looks different.",
    tools: search.el,
  });
  const select = multiSelect(view, app, {
    actions: () => [{ icon: "delete-outline", label: "Remove", danger: true, onClick: removeSelection }],
  });

  const copyFingerprint = (host) => copyToClipboard(host.fingerprint, "Fingerprint copied");

  function render() {
    const hosts = store.data().knownHosts;
    const q = query.trim().toLowerCase();
    const filtered = hosts.filter((host) => !q || [host.hostKey, host.keyType, host.fingerprint].some((v) => (v || "").toLowerCase().includes(q)));
    let nodes;
    if (hosts.length === 0) {
      nodes = [
        emptyState({
          icon: "shield-outlined",
          title: "No known hosts yet",
          message: "The first time you connect to a server, Connexia asks if you trust it. Servers you accept are listed here.",
        }),
      ];
    } else if (filtered.length === 0) {
      nodes = [noResults("Nothing matches your search")];
    } else {
      nodes = [listBox(filtered.map(row), "known-list")];
    }
    replaceKeepingScroll(view, nodes);
    select.redrawn(filtered.map((host) => host.hostKey));
  }

  function row(host) {
    const open = (at) =>
      openMenu(at, [
        { icon: "content-copy-outlined", label: "Copy fingerprint", onSelect: () => copyFingerprint(host) },
        select.menuItem(host.hostKey),
        "divider",
        { icon: "delete-outline", label: "Remove", danger: true, onSelect: () => removeOne(host) },
      ]);
    const copy = iconButton({ icon: "content-copy-outlined", size: 17, tooltip: "Copy fingerprint", onClick: () => copyFingerprint(host) });
    copy.addEventListener("click", (event) => event.stopPropagation());
    return listRow({
      key: host.hostKey,
      tile: tile("shield-outlined", null, true),
      title: host.hostKey,
      sub: host.fingerprint,
      mono: true,
      tooltip: `${host.fingerprint}\nFirst seen ${fmt.minute(host.firstSeen)}\nLast seen ${fmt.minute(host.lastSeen)}`,
      cells: [h("span", { class: "pill", text: host.keyType }), h("span", { text: host.lastSeen ? `Seen ${ago(host.lastSeen).toLowerCase()}` : "" })],
      actions: [copy, moreButton(host.hostKey, open)],
      onClick: select.click(host.hostKey, () => copyFingerprint(host)),
      onMenu: open,
    });
  }

  async function removeOne(host) {
    const confirmed = await confirmDialog({
      title: "Remove known host?",
      message: `The next time you connect to "${host.hostKey}" you will be asked if you trust it.`,
      confirmLabel: "Remove",
    });
    if (!confirmed) return;
    app.save((d) => {
      d.knownHosts = d.knownHosts.filter((k) => k.hostKey !== host.hostKey);
    });
  }

  async function removeSelection() {
    const keys = [...select.picked];
    if (keys.length === 0) return;
    const confirmed = await confirmDialog({
      title: "Remove known hosts?",
      message: `Remove ${plural(keys.length, "known host")}? You will be asked if you trust them the next time you connect.`,
      confirmLabel: "Remove",
    });
    if (!confirmed) return;
    await app.save((d) => {
      d.knownHosts = d.knownHosts.filter((k) => !keys.includes(k.hostKey));
    });
  }

  return {
    el: view.el,
    update: render,
    show() {
      select.show();
      render();
    },
    hide: select.hide,
  };
}
