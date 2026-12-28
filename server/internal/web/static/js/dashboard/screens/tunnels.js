import { h, icon, osIconName, uuid } from "../dom.js";
import * as store from "../store.js";
import {
  button, confirmDialog, copyToClipboard, emptyState, iconButton, noResults, openPanel, panelHeader, panelLayout, selectField,
  segmented, snackbar, switchTile, textField,
} from "../ui.js";
import {
  gap, moreButton, multiSelect, onRightClick, openMenu, page, plural, replaceKeepingScroll, searchBox, step, tile, trackHover,
} from "./common.js";

const TYPES = {
  local: { label: "Local", icon: "input-outlined", help: "Opens a service of the server on your computer." },
  remote: { label: "Remote", icon: "arrow-outward-outlined", help: "Opens a service of your computer on the server." },
  dynamic: { label: "Proxy", icon: "hub-outlined", help: "Sends any traffic through the server (SOCKS5 proxy)." },
};

const typeOf = (tunnel) => TYPES[tunnel.type] ?? TYPES.local;
const at = (address, port) => `${!address || address === "127.0.0.1" ? "localhost" : address}:${port ?? "any port"}`;

function copyEndpoint(tunnel) {
  if (tunnel.bindPort == null) {
    snackbar("This tunnel gets a free port when it starts", 2000);
    return;
  }
  const text = `${tunnel.bindAddress}:${tunnel.bindPort}`;
  copyToClipboard(text, `Copied ${text}`);
}

export function createTunnelsScreen(app) {
  let query = "";
  let panel = null;

  const search = searchBox("Search tunnels", (value) => {
    query = value;
    render();
  });
  const view = page({
    title: "Tunnels",
    sub: "Set them up here. They run on your computer, in the Connexia app.",
    actions: button({ icon: "add", iconSize: 18, label: "New tunnel", onClick: () => openEditor(null) }),
    tools: search.el,
  });
  const hover = trackHover(view.scroll);
  const select = multiSelect(view, app, {
    isMarked: (key) => panel?.targetId === key,
    actions: () => [{ icon: "delete-outline", label: "Delete", danger: true, onClick: deleteSelection }],
  });

  function render() {
    const tunnels = store.data().tunnels;
    const q = query.trim().toLowerCase();
    const filtered = tunnels
      .filter((t) => !q || [t.name, t.type, t.bindAddress, t.targetHost, hostOf(t)?.name, t.address].some((v) => (v || "").toLowerCase().includes(q)))
      .sort((a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase()));

    let nodes;
    if (tunnels.length === 0) {
      nodes = [
        emptyState({
          icon: "lan-outlined",
          title: "No tunnels yet",
          message: "A tunnel lets you use a service that only the server can reach, like a database, as if it ran on your own computer.",
          action: button({ icon: "add", iconSize: 18, label: "New tunnel", onClick: () => openEditor(null) }),
        }),
      ];
    } else if (filtered.length === 0) {
      nodes = [noResults("Nothing matches your search")];
    } else {
      nodes = [h("div", { class: "tunnels" }, filtered.map(tunnelCard))];
    }
    replaceKeepingScroll(view, nodes);
    select.redrawn(filtered.map((t) => t.id));
  }

  const hostOf = (tunnel) => (tunnel.hostId ? store.data().hosts.find((host) => host.id === tunnel.hostId) : null);

  // Your computer, the server and the service, in the order the traffic goes.
  function route(tunnel) {
    const host = hostOf(tunnel);
    const stopAt = (iconName, text, mono) => h("span", { class: ["route-stop", mono && "mono"] }, icon(iconName, 15), h("span", { class: "ellipsis", text }));
    const server = stopAt(osIconName(host?.os), host?.name ?? tunnel.address ?? "Missing host");
    const line = () => h("i", { class: "route-line" });
    const entry = at(tunnel.bindAddress, tunnel.bindPort);
    const target = at(tunnel.targetHost, tunnel.targetPort);
    const stops =
      tunnel.type === "remote"
        ? [stopAt("language", `${host?.name ?? tunnel.address ?? "server"}:${tunnel.bindPort ?? "any port"}`, true), line(), stopAt("computer-outlined", target, true)]
        : tunnel.type === "dynamic"
          ? [stopAt("computer-outlined", entry, true), line(), server, line(), stopAt("language", "Any address")]
          : [stopAt("computer-outlined", entry, true), line(), server, line(), stopAt("storage-outlined", target, true)];
    return h("div", { class: "route" }, stops);
  }

  function tunnelCard(tunnel) {
    const open = (where) => tunnelMenu(tunnel, where);
    const copy = iconButton({ icon: "content-copy-outlined", size: 17, tooltip: "Copy the address", onClick: () => copyEndpoint(tunnel) });
    copy.addEventListener("click", (event) => event.stopPropagation());
    const card = h(
      "article",
      { class: "tunnel-card", dataset: { key: tunnel.id }, onClick: select.click(tunnel.id, () => openEditor(tunnel)) },
      h(
        "div",
        { class: "tunnel-head" },
        h("div", { class: "card-text" }, h("b", { text: tunnel.name }), h("small", { text: typeOf(tunnel).label + (tunnel.autoStart ? ", starts with the app" : "") })),
        copy,
        moreButton(tunnel.name, open),
      ),
      route(tunnel),
      tunnel.notes && h("p", { class: "tunnel-notes ellipsis", text: tunnel.notes }),
    );
    return onRightClick(card, open);
  }

  function tunnelMenu(tunnel, where) {
    openMenu(where, [
      { icon: "edit-outlined", label: "Edit", onSelect: () => openEditor(tunnel) },
      { icon: "content-copy-outlined", label: "Copy the address", onSelect: () => copyEndpoint(tunnel) },
      select.menuItem(tunnel.id),
      "divider",
      { icon: "delete-outline", label: "Delete", danger: true, onSelect: () => deleteTunnel(tunnel) },
    ]);
  }

  async function deleteTunnel(tunnel) {
    if (!(await confirmDialog({ title: "Delete tunnel?", message: `Delete "${tunnel.name}"? This cannot be undone.` }))) return;
    app.save((d) => {
      d.tunnels = d.tunnels.filter((t) => t.id !== tunnel.id);
    });
  }

  async function deleteSelection() {
    const ids = [...select.picked];
    if (ids.length === 0) return;
    const confirmed = await confirmDialog({
      title: "Delete tunnels?",
      message: `Delete ${plural(ids.length, "tunnel")}? This cannot be undone.`,
    });
    if (!confirmed) return;
    await app.save((d) => {
      d.tunnels = d.tunnels.filter((t) => !ids.includes(t.id));
    });
  }

  function openEditor(tunnel) {
    panel?.close();
    panel = openPanel(view.el, {
      build: (p) => tunnelForm(app, p, tunnel),
      onClose: () => {
        panel = null;
        select.sync();
      },
    });
    panel.targetId = tunnel?.id ?? null;
    select.sync();
  }

  return {
    el: view.el,
    update() {
      render();
      if (panel?.targetId && !store.data().tunnels.some((t) => t.id === panel.targetId)) {
        panel.close();
      }
    },
    show() {
      select.show();
      render();
    },
    hide: select.hide,
    editHovered() {
      const tunnel = store.data().tunnels.find((t) => t.id === hover.key);
      if (tunnel) openEditor(tunnel);
      return Boolean(tunnel);
    },
  };
}

function tunnelForm(app, panel, tunnel) {
  const data = store.data();
  let type = tunnel?.type ?? "local";
  let hostId = tunnel?.hostId ?? null;
  let authType = tunnel?.authType ?? "";
  let keyId = tunnel?.keyId ?? null;

  const name = textField({ label: "Name", hint: "Production database", value: tunnel?.name, autofocus: true, onInput: () => name.setError(null) });
  const typeHelp = h("p", { class: "note" });
  const typeField = segmented({
    value: type,
    options: Object.entries(TYPES).map(([value, { label, icon: iconName }]) => ({ value, label, icon: iconName })),
    onChange: (value) => {
      type = value;
      renderRule();
    },
  });
  const autoStart = switchTile({
    title: "Start with the app",
    subtitle: "Runs as soon as Connexia opens",
    checked: tunnel?.autoStart ?? false,
  });

  const serverAddress = textField({ label: "Server address", hint: "server.example.com", value: tunnel?.address ?? "" });
  const serverPort = textField({ label: "Server port", hint: "22", value: tunnel ? String(tunnel.port ?? "") : "", inputMode: "numeric" });
  const username = textField({ label: "Username", hint: "root", value: tunnel?.username ?? "" });
  const password = textField({
    label: "Password",
    hint: tunnel?.encryptedPassword != null ? "Saved. Type here to replace it" : "",
    reveal: true,
  });
  const standalone = h("div", { class: "stack" });
  const authBox = h("div", { class: "stack" });

  const renderAuth = () => {
    if (authType === "password") {
      authBox.replaceChildren(gap(10), password.el);
    } else if (authType === "key") {
      const identity = selectField({
        label: "SSH key",
        icon: "vpn-key-outlined",
        value: keyId,
        searchable: data.identities.length >= 8,
        options: data.identities.map((i) => ({ value: i.id, label: i.name, subtitle: i.comment || null })),
        onChange: (value) => {
          keyId = value;
        },
      });
      authBox.replaceChildren(gap(10), identity.el);
    } else {
      authBox.replaceChildren();
    }
  };

  const authField = segmented({
    value: authType || null,
    options: [
      { value: "password", label: "Password", icon: "lock-outline" },
      { value: "key", label: "Key", icon: "vpn-key-outlined" },
    ],
    onChange: (value) => {
      authType = value || "";
      if (authType !== "key") keyId = null;
      renderAuth();
    },
  });

  const renderSource = () => {
    standalone.replaceChildren(
      ...(hostId == null
        ? [gap(12), serverAddress.el, gap(12), h("div", { class: "two-fields" }, username.el, serverPort.el), gap(12), authField.el, authBox]
        : []),
    );
  };

  const hostField = selectField({
    label: "Host",
    icon: "dns-outlined",
    value: hostId,
    searchable: data.hosts.length >= 8,
    options: [
      { value: null, label: "Another server", subtitle: "Enter its address and sign-in below" },
      ...data.hosts.map((host) => ({ value: host.id, label: host.name, subtitle: `${host.address}:${host.port}` })),
    ],
    onChange: (value) => {
      hostId = value;
      renderSource();
    },
  });

  const bindAddress = textField({ label: "Address", value: tunnel?.bindAddress ?? "127.0.0.1" });
  const bindPort = textField({ label: "Port", hint: "Any free", value: tunnel?.bindPort != null ? String(tunnel.bindPort) : "", inputMode: "numeric" });
  const targetHost = textField({ label: "Address", hint: "localhost", value: tunnel?.targetHost ?? "" });
  const targetPort = textField({ label: "Port", hint: "5432", value: tunnel?.targetPort != null ? String(tunnel.targetPort) : "", inputMode: "numeric" });
  const from = h("b", { class: "field-group" });
  const target = h("div", { class: "stack" });
  const renderRule = () => {
    typeHelp.textContent = TYPES[type]?.help ?? "";
    from.textContent = type === "remote" ? "Open on the server" : "Open on your computer";
    const needsTarget = type === "local" || type === "remote";
    target.replaceChildren(
      ...(needsTarget
        ? [
            gap(14),
            h("b", { class: "field-group", text: type === "remote" ? "Send to your computer" : "Send to, seen from the server" }),
            h("div", { class: "two-fields is-port" }, targetHost.el, targetPort.el),
          ]
        : []),
    );
  };
  const notes = textField({ label: "Notes", hint: "Anything worth remembering", multiline: true, rows: 3, value: tunnel?.notes ?? "" });

  renderAuth();
  renderSource();
  renderRule();

  async function save() {
    const tunnelName = name.value.trim();
    if (!tunnelName) {
      name.setError("Give the tunnel a name");
      name.focus();
      return;
    }
    const int = (field) => {
      const n = parseInt(field.value.trim(), 10);
      return Number.isNaN(n) ? null : n;
    };
    const isStandalone = hostId == null;
    const newPassword = password.value;
    const ok = await app.save(async (d) => {
      const existing = d.tunnels.find((t) => t.id === tunnel?.id);
      let encryptedPassword = null;
      if (authType === "password" && newPassword) encryptedPassword = await store.vault.encrypt(newPassword, d);
      else if (existing && authType === "password") encryptedPassword = existing.encryptedPassword;

      const fields = {
        id: tunnel?.id ?? uuid(),
        name: tunnelName,
        hostId,
        type,
        address: isStandalone ? serverAddress.value.trim() || null : null,
        port: isStandalone ? int(serverPort) ?? 22 : 22,
        username: isStandalone && username.value.trim() ? username.value.trim() : null,
        authType: isStandalone && authType ? authType : null,
        keyId: isStandalone ? keyId : null,
        encryptedPassword: isStandalone ? encryptedPassword : null,
        bindAddress: bindAddress.value.trim() || "127.0.0.1",
        bindPort: int(bindPort),
        targetHost: targetHost.value.trim() || null,
        targetPort: int(targetPort),
        autoStart: autoStart.input.checked,
        color: existing?.color ?? null,
        notes: notes.value,
        createdAt: existing?.createdAt ?? new Date().toISOString(),
      };
      if (existing) Object.assign(existing, fields);
      else d.tunnels.push({ workspaceId: null, ...fields });
    });
    if (ok) panel.close();
  }

  return panelLayout({
    header: panelHeader({
      tile: tile("lan-outlined"),
      title: tunnel ? "Edit tunnel" : "New tunnel",
      subtitle: "Starts from the Connexia app",
      onClose: () => panel.close(),
    }),
    children: [
      step(1, "What it does", [name.el, gap(12), typeField.el, gap(8), typeHelp]),
      step(2, "Server", [hostField.el, standalone]),
      step(3, "Ports", [
        from,
        h("div", { class: "two-fields is-port" }, bindAddress.el, bindPort.el),
        h("p", { class: "note", text: "Use 0.0.0.0 to let other computers in your network use it too." }),
        target,
      ]),
      h("section", { class: "step" }, autoStart.el, gap(14), notes.el),
    ],
    footer: [
      button({ variant: "outlined", label: "Cancel", onClick: () => panel.close() }),
      button({ label: "Save tunnel", block: true, onClick: save }),
    ],
  });
}
