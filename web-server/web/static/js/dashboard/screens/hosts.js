import { ago, h, icon, osIconName, toDate, uuid } from "../dom.js";
import * as terminals from "../ssh/sessions.js";
import * as store from "../store.js";
import {
  button, checkboxTile, confirmDialog, emptyState, iconButton, keySelectField, noResults, openDialog, openPanel, panelHeader,
  panelLayout, segmented, selectField, showMenu, switchTile, textField,
} from "../ui.js";
import {
  colorField, colorFromInt, filterChips, gap, heading, listBox, listRow, moreButton, moreOptions, multiSelect, onRightClick,
  openMenu, page, plural, replaceKeepingScroll, searchBox, step, tile, trackHover,
} from "./common.js";

const hostKey = (id) => "h:" + id;
const groupKey = (id) => "g:" + id;
const idOf = (key) => key.slice(2);

const AUTH_OPTIONS = [
  { value: "password", label: "Password", icon: "lock-outline" },
  { value: "key", label: "Key", icon: "vpn-key-outlined" },
];
const SORTS = [
  { value: "used", label: "Last used" },
  { value: "name", label: "Name" },
  { value: "newest", label: "Newest first" },
];
const PROTOCOLS = { ssh: "SSH", telnet: "Telnet", rdp: "RDP", vnc: "VNC" };

const NEW_HOST = { color: null, notes: "", favorite: false, lastConnected: null, os: null, workspaceId: null };
const NEW_GROUP = { parentId: null, color: null, sortOrder: 0, workspaceId: null };

const protocolOf = (host) => host.protocol || "ssh";
const loginOf = (host) => {
  const port = Number(host.port) && Number(host.port) !== 22 && protocolOf(host) === "ssh" ? ":" + host.port : "";
  return (host.username ? host.username + "@" : "") + host.address + port;
};
const groupSignIn = (group) => Boolean(group?.username || group?.keyId || group?.encryptedPassword);

function sortHosts(hosts, sort) {
  const byName = (a, b) => (a.name || "").localeCompare(b.name || "", undefined, { numeric: true, sensitivity: "base" });
  if (sort === "name") return [...hosts].sort(byName);
  if (sort === "newest") return [...hosts].reverse();
  const time = (host) => toDate(host.lastConnected)?.getTime() ?? 0;
  return [...hosts].sort((a, b) => time(b) - time(a) || byName(a, b));
}

function remembered(key, fallback) {
  try {
    return localStorage.getItem(key) || fallback;
  } catch {
    return fallback;
  }
}

function remember(key, value) {
  try {
    localStorage.setItem(key, value);
  } catch {
    // Storage is blocked: the choice lasts until the page reloads.
  }
}

export function createHostsScreen(app) {
  let query = "";
  let openGroupId = null;
  let panel = null;
  let sort = remembered("cnx_hosts_sort", "used");
  let layout = remembered("cnx_hosts_layout", "cards");
  let connectedKey = "";

  const search = searchBox("Search hosts, addresses, tags", (value) => {
    query = value;
    render();
  });
  const filter = filterChips({ options: [{ value: "all", label: "All" }], value: "all", onChange: () => render() });
  const actions = h("div", { class: "page-actions" });
  const view = page({ title: "Hosts", actions, tools: [search.el, filter.el] });
  const title = view.el.querySelector("h1");
  const sub = view.el.querySelector(".page-sub");
  const hover = trackHover(view.scroll);

  const select = multiSelect(view, app, {
    isMarked: (key) => panel?.target != null && panel.target === key,
    actions: () => [
      { icon: "terminal", label: "Connect", onClick: selectedHosts().length > 0 ? () => connectHosts(selectedHosts()) : null },
      { icon: "delete-outline", label: "Delete", danger: true, onClick: deleteSelection },
    ],
  });

  function selectedHosts() {
    return store.data().hosts.filter((host) => select.picked.has(hostKey(host.id)) || (host.groupId && select.picked.has(groupKey(host.groupId))));
  }

  function connectHosts(hosts) {
    select.clear();
    for (const host of hosts) app.connect(host);
  }

  function toggleFavorite(host) {
    app.save((data) => {
      const row = data.hosts.find((entry) => entry.id === host.id);
      if (row) row.favorite = !row.favorite;
    });
  }

  function renderHead(openGroup, inGroup) {
    const { hosts, groups } = store.data();
    title.textContent = openGroup ? openGroup.name : "Hosts";
    sub.replaceChildren(
      ...(openGroup
        ? [
            h("button", { type: "button", class: "crumb", onClick: () => openFolder(null) }, icon("arrow-back", 15), "All hosts"),
            ` · ${plural(inGroup.length, "host")}`,
          ]
        : [`${plural(hosts.length, "host")}${groups.length ? ` in ${plural(groups.length, "group")}` : ""}`]),
    );
    actions.replaceChildren(
      openGroup && inGroup.length > 0 ? button({ variant: "outlined", label: "Connect to all", onClick: () => connectHosts(inGroup) }) : "",
      openGroup
        ? iconButton({ icon: "edit-outlined", size: 18, tooltip: "Edit group", onClick: () => openGroupEditor(openGroup) })
        : button({ variant: "outlined", icon: "create-new-folder-outlined", iconSize: 17, label: "New group", onClick: () => openGroupEditor(null) }),
      button({ icon: "add", iconSize: 18, label: "New host", onClick: () => openHostEditor(null, openGroupId) }),
    );
  }

  function render() {
    const { hosts, groups } = store.data();
    const openGroup = openGroupId ? groups.find((group) => group.id === openGroupId) : null;
    if (!openGroup) openGroupId = null;
    const inPlace = openGroup ? hosts.filter((host) => host.groupId === openGroupId) : hosts;
    renderHead(openGroup, inPlace);

    const protocols = [...new Set(hosts.map(protocolOf))];
    filter.set([
      { value: "all", label: "All" },
      { value: "favorites", label: "Favorites" },
      ...(protocols.length > 1 ? Object.keys(PROTOCOLS).filter((p) => protocols.includes(p)).map((p) => ({ value: p, label: PROTOCOLS[p] })) : []),
    ]);

    const q = query.trim().toLowerCase();
    const has = (...values) => values.some((value) => (value || "").toLowerCase().includes(q));
    const list = sortHosts(
      inPlace.filter(
        (host) =>
          (filter.value === "all" || (filter.value === "favorites" ? host.favorite : protocolOf(host) === filter.value)) &&
          (!q || has(host.name, host.address, host.username, host.tags, host.notes, groups.find((group) => group.id === host.groupId)?.name)),
      ),
      sort,
    );
    const connected = terminals.connectedHostIds();
    connectedKey = [...connected].sort().join();
    const shownGroups = openGroup || filter.value !== "all" ? [] : groups.filter((group) => !q || has(group.name));

    const nodes = [];
    if (hosts.length === 0 && groups.length === 0) {
      nodes.push(
        emptyState({
          icon: "dns-outlined",
          title: "No hosts yet",
          message: "A host is a server you connect to. You only need its address to start.",
          action: button({ icon: "add", iconSize: 18, label: "Add your first host", onClick: () => openHostEditor(null) }),
        }),
      );
    } else {
      if (shownGroups.length) {
        nodes.push(
          heading("Groups", shownGroups.length),
          h("div", { class: "groups" }, shownGroups.map((group) => groupCard(group, hosts.filter((host) => host.groupId === group.id), connected))),
        );
      }
      if (list.length) nodes.push(hostsHeading(list.length), hostList(list, connected));
      else if (q) shownGroups.length === 0 && nodes.push(noResults("Nothing matches your search"));
      else if (filter.value === "favorites") nodes.push(noResults("No favorites yet. Click the star on a host to add it."));
      else if (openGroup) {
        nodes.push(
          emptyState({
            icon: "folder-open-outlined",
            title: "This group is empty",
            message: "New hosts you add here can use the sign-in of the group.",
            action: button({ icon: "add", iconSize: 18, label: "New host in this group", onClick: () => openHostEditor(null, openGroup.id) }),
          }),
        );
      }
    }
    replaceKeepingScroll(view, nodes);
    select.redrawn([...list.map((host) => hostKey(host.id)), ...shownGroups.map((group) => groupKey(group.id))]);
  }

  function hostsHeading(count) {
    const sortButton = button({
      variant: "outlined",
      size: "small",
      label: SORTS.find((option) => option.value === sort)?.label ?? SORTS[0].label,
      className: "sort-btn",
      onClick: () =>
        showMenu({
          anchor: sortButton,
          items: SORTS.map((option) => ({
            icon: option.value === sort ? "check" : null,
            className: option.value === sort ? null : "is-indented",
            label: option.label,
            onSelect: () => {
              sort = option.value;
              remember("cnx_hosts_sort", sort);
              render();
            },
          })),
        }),
    });
    sortButton.setAttribute("aria-label", "Sort hosts");
    sortButton.append(icon("keyboard-arrow-down", 16));
    const layoutButton = (value, iconName, tooltip) => {
      const el = iconButton({
        icon: iconName,
        size: 18,
        tooltip,
        onClick: () => {
          layout = value;
          remember("cnx_hosts_layout", layout);
          render();
        },
      });
      el.setAttribute("aria-pressed", String(layout === value));
      return el;
    };
    return heading(
      { all: "Hosts", favorites: "Favorites" }[filter.value] ?? PROTOCOLS[filter.value],
      count,
      h("span", { class: "heading-end" }, sortButton, layoutButton("cards", "grid-view-outlined", "Show as cards"), layoutButton("list", "list", "Show as a list")),
    );
  }

  function hostParts(host, connected) {
    const group = host.groupId ? store.data().groups.find((entry) => entry.id === host.groupId) : null;
    const protocol = protocolOf(host);
    return {
      tile: tile(osIconName(host.os), colorFromInt(host.color ?? group?.color)),
      protocol: h("span", { class: ["pill", protocol === "telnet" && "is-warn"], text: PROTOCOLS[protocol] ?? protocol }),
      state: connected.has(host.id)
        ? h("span", { class: "pill is-ok", text: "Connected" })
        : h("span", { class: "host-ago", text: host.lastConnected ? ago(host.lastConnected) : "Never used" }),
      open: (at) => hostMenu(host, at),
      click: select.click(hostKey(host.id), () => app.connect(host)),
      group,
    };
  }

  function hostList(list, connected) {
    if (layout === "cards") return h("div", { class: "hosts" }, list.map((host) => hostCard(host, connected)));
    return listBox(
      list.map((host) => {
        const parts = hostParts(host, connected);
        return listRow({
          key: hostKey(host.id),
          tile: parts.tile,
          title: host.name,
          extras: host.favorite && icon("star", 14, "host-fav"),
          sub: loginOf(host),
          cells: [h("span", { class: "ellipsis", text: parts.group?.name ?? "" }), parts.protocol, parts.state],
          actions: moreButton(host.name, parts.open),
          onClick: parts.click,
          onMenu: parts.open,
        });
      }),
      "hosts-list",
    );
  }

  function hostCard(host, connected) {
    const parts = hostParts(host, connected);
    const tags = (host.tags || "").split(",").map((tag) => tag.trim()).filter(Boolean);
    const stop = (el) => {
      el.addEventListener("click", (event) => event.stopPropagation());
      return el;
    };
    const star = iconButton({
      icon: host.favorite ? "star" : "star-outline",
      size: 17,
      tooltip: host.favorite ? "Remove from favorites" : "Add to favorites",
      className: host.favorite ? "host-star is-on" : "host-star",
      onClick: () => toggleFavorite(host),
    });
    const card = h(
      "article",
      { class: "host-card", dataset: { key: hostKey(host.id) }, onClick: parts.click },
      h(
        "button",
        { type: "button", class: "host-main", "data-tip": host.os ? `${host.os}\nClick to connect` : "Click to connect", "data-tip-wait": "900" },
        parts.tile,
        h("span", { class: "card-text" }, h("b", { text: host.name }), h("small", { text: loginOf(host) })),
      ),
      stop(star),
      h(
        "div",
        { class: "host-foot" },
        parts.protocol,
        h("span", { class: "host-tags", text: tags.join(", ") }),
        parts.state,
        h(
          "span",
          { class: "host-actions" },
          stop(iconButton({ icon: "edit-outlined", size: 17, tooltip: "Edit", onClick: () => openHostEditor(host) })),
          moreButton(host.name, parts.open),
        ),
      ),
    );
    return onRightClick(card, parts.open);
  }

  function groupCard(group, hosts, connected) {
    const key = groupKey(group.id);
    const on = hosts.filter((host) => connected.has(host.id)).length;
    const open = (at) => groupMenu(group, at);
    const card = h(
      "article",
      { class: "group-card", dataset: { key }, onClick: select.click(key, () => openFolder(group.id)) },
      h(
        "button",
        { type: "button", class: "group-main" },
        tile("folder-outlined", colorFromInt(group.color)),
        h("span", { class: "card-text" }, h("b", { text: group.name }), h("small", { text: on ? `${on} of ${hosts.length} connected` : plural(hosts.length, "host") })),
      ),
      moreButton(group.name, open),
    );
    return onRightClick(card, open);
  }

  function openFolder(groupId) {
    openGroupId = groupId;
    select.clear();
    render();
    view.scroll.scrollTop = 0;
  }

  const selectionMenu = () => [
    selectedHosts().length > 0 && { icon: "terminal", label: "Connect to selected", onSelect: () => connectHosts(selectedHosts()) },
    { icon: "close", label: "Clear selection", onSelect: select.clear },
    "divider",
    { icon: "delete-outline", label: "Delete selected", danger: true, onSelect: deleteSelection },
  ];

  function hostMenu(host, at) {
    openMenu(
      at,
      select.picked.has(hostKey(host.id))
        ? selectionMenu()
        : [
            { icon: "terminal", label: "Connect", onSelect: () => app.connect(host) },
            { icon: "edit-outlined", label: "Edit", onSelect: () => openHostEditor(host) },
            { icon: "content-copy-outlined", label: "Duplicate", onSelect: () => duplicateHost(host) },
            {
              icon: host.favorite ? "star-outline" : "star",
              label: host.favorite ? "Remove from favorites" : "Add to favorites",
              onSelect: () => toggleFavorite(host),
            },
            select.menuItem(hostKey(host.id)),
            "divider",
            { icon: "delete-outline", label: "Delete", danger: true, onSelect: () => deleteHost(host) },
          ],
    );
  }

  function groupMenu(group, at) {
    const inside = store.data().hosts.filter((host) => host.groupId === group.id);
    openMenu(
      at,
      select.picked.has(groupKey(group.id))
        ? selectionMenu()
        : [
            { icon: "folder-open-outlined", label: "Open", onSelect: () => openFolder(group.id) },
            inside.length > 0 && { icon: "terminal", label: "Connect to all hosts", onSelect: () => connectHosts(inside) },
            { icon: "add", label: "New host in this group", onSelect: () => openHostEditor(null, group.id) },
            { icon: "edit-outlined", label: "Edit", onSelect: () => openGroupEditor(group) },
            select.menuItem(groupKey(group.id)),
            "divider",
            { icon: "delete-outline", label: "Delete", danger: true, onSelect: () => deleteGroup(group) },
          ],
    );
  }

  function duplicateHost(host) {
    app.save((data) => {
      data.hosts.push({ ...structuredClone(host), id: uuid(), name: `${host.name} (copy)`, favorite: false, lastConnected: null });
    });
  }

  async function deleteHost(host) {
    const confirmed = await confirmDialog({ title: "Delete host?", message: `Delete "${host.name}"? This cannot be undone.` });
    if (!confirmed) return;
    app.save((data) => {
      data.hosts = data.hosts.filter((entry) => entry.id !== host.id);
    });
  }

  async function deleteGroup(group) {
    const inside = store.data().hosts.filter((host) => host.groupId === group.id).length;
    let choice = "keep";
    if (inside === 0) {
      if (!(await confirmDialog({ title: "Delete group?", message: `Delete "${group.name}"? It has no hosts in it.` }))) return;
    } else {
      choice = await openDialog({
        title: "Delete group?",
        content: `"${group.name}" has ${plural(inside, "host")} in it. What should happen to ${inside === 1 ? "it" : "them"}?`,
        actions: [
          { label: "Cancel", value: null },
          { label: "Delete the hosts too", variant: "filled", danger: true, value: "all" },
          { label: "Keep the hosts", variant: "filled", value: "keep" },
        ],
      });
    }
    if (!choice) return;
    await app.save((data) => {
      if (choice === "all") data.hosts = data.hosts.filter((host) => host.groupId !== group.id);
      data.groups = data.groups.filter((entry) => entry.id !== group.id);
    });
  }

  async function deleteSelection() {
    const keys = [...select.picked];
    const hostIds = keys.filter((key) => key.startsWith("h:")).map(idOf);
    const groupIds = keys.filter((key) => key.startsWith("g:")).map(idOf);
    if (keys.length === 0) return;
    const what = [groupIds.length && plural(groupIds.length, "group"), hostIds.length && plural(hostIds.length, "host")].filter(Boolean).join(" and ");
    const confirmed = await confirmDialog({
      title: "Delete selected?",
      message: `Delete ${what}? ${groupIds.length ? "Other hosts in the groups stay, without a group. " : ""}This cannot be undone.`,
    });
    if (!confirmed) return;
    await app.save((data) => {
      data.hosts = data.hosts.filter((host) => !hostIds.includes(host.id));
      data.groups = data.groups.filter((group) => !groupIds.includes(group.id));
    });
  }

  function openEditor(target, build) {
    panel?.close();
    panel = openPanel(view.el, {
      build,
      onClose: () => {
        panel = null;
        select.sync();
      },
    });
    panel.target = target;
    select.sync();
  }

  function openHostEditor(host, groupId = null) {
    openEditor(host ? hostKey(host.id) : null, (p) => hostForm(app, p, host, groupId, () => deleteHost(host)));
  }

  function openGroupEditor(group) {
    openEditor(group ? groupKey(group.id) : null, (p) => groupForm(app, p, group, () => deleteGroup(group)));
  }

  const find = (key) => {
    const { hosts, groups } = store.data();
    return (key.startsWith("h:") ? hosts : groups).find((row) => row.id === idOf(key));
  };

  // Cards show which hosts are connected.
  terminals.onChange(() => {
    if (app.current() === "hosts" && [...terminals.connectedHostIds()].sort().join() !== connectedKey) render();
  });

  return {
    el: view.el,
    update() {
      render();
      if (panel?.target && !find(panel.target)) panel.close();
    },
    show() {
      select.show();
      render();
    },
    hide: select.hide,
    editHovered() {
      const row = hover.key ? find(hover.key) : null;
      if (!row) return false;
      if (hover.key.startsWith("h:")) openHostEditor(row);
      else openGroupEditor(row);
      return true;
    },
  };
}

// Password or key. Used for a single host and for the shared sign-in of a group.
function credentialFields({ username, authType, keyId, saved, onlyPassword, onChange }) {
  const state = { authType: onlyPassword ? "password" : authType || "password", keyId: keyId ?? null, keepSaved: true };
  const identities = store.data().identities;
  const user = textField({ label: "Username", hint: "root", value: username, onInput: () => onChange?.() });
  const password = textField({
    label: "Password",
    hint: saved ? "Saved. Type here to replace it" : "Leave blank to ask every time",
    reveal: true,
    onInput: () => onChange?.(),
  });
  const keep = saved
    ? checkboxTile({
        label: "Keep the saved password",
        checked: true,
        onChange: (value) => {
          state.keepSaved = value;
          onChange?.();
        },
      })
    : null;
  const keySelect = keySelectField({
    label: "SSH key",
    value: keyId,
    identities,
    onChange: (value) => {
      state.keyId = value;
      onChange?.();
    },
  });
  const box = h("div", { class: "stack" });
  const render = () =>
    box.replaceChildren(
      ...(state.authType === "key"
        ? [keySelect.el, identities.length === 0 ? h("p", { class: "note is-warn", text: "You have no keys yet. Add one on the Keys page first." }) : ""]
        : [password.el, keep ? keep.el : ""]),
    );
  render();
  const auth = segmented({
    options: AUTH_OPTIONS,
    value: state.authType,
    onChange: (value) => {
      state.authType = value;
      render();
      onChange?.();
    },
  });
  return {
    el: h("div", { class: "stack" }, user.el, gap(12), !onlyPassword && [auth.el, gap(12)], box),
    state,
    keySelect,
    get username() {
      return user.value.trim();
    },
    // What to store. `existing` is the encrypted password that is there now.
    async encrypted(existing, data) {
      if (state.authType !== "password") return null;
      if (password.value) return store.vault.encrypt(password.value, data);
      return state.keepSaved ? (existing ?? null) : null;
    },
  };
}

function hostForm(app, panel, host, initialGroupId, onDelete) {
  const editing = Boolean(host);
  const id = host?.id ?? uuid();
  const { groups } = store.data();
  const protocol = host ? protocolOf(host) : "ssh";
  const groupOf = () => groups.find((group) => group.id === groupId);
  let groupId = host?.groupId ?? initialGroupId ?? null;
  let own = host ? host.authType !== "" : !groupSignIn(groupOf());
  let color = host?.color ?? null;
  let timer = 0;

  const status = h("div", { class: "panel-status" });
  const setStatus = (text) => status.replaceChildren(...(text ? [text === "Saved" ? icon("check", 14) : h("div", { class: "spinner is-small" }), text] : []));

  // An existing host saves on its own; a new one waits for the button.
  const changed = () => {
    if (!editing) return;
    setStatus("Saving");
    clearTimeout(timer);
    timer = setTimeout(save, 700);
  };

  const address = textField({
    label: "Address",
    hint: "192.168.1.10",
    helper: "An IP address or a name like server.example.com",
    value: host?.address,
    autofocus: !editing,
    onInput: () => {
      address.setError(null);
      changed();
    },
  });
  const name = textField({ label: "Name", optional: true, hint: "My web server", value: host?.name, onInput: changed });
  const group = selectField({
    label: "Group",
    value: groupId,
    options: [{ value: null, label: "No group" }, ...groups.map((entry) => ({ value: entry.id, label: entry.name }))],
    onChange: (value) => {
      groupId = value;
      if (!groupSignIn(groupOf())) own = true;
      else if (!editing) own = false;
      renderSignIn();
      changed();
    },
  });
  const credentials = credentialFields({
    username: host?.username ?? "",
    authType: host?.authType,
    keyId: host?.keyId,
    saved: host?.encryptedPassword != null,
    onlyPassword: protocol !== "ssh",
    onChange: changed,
  });
  const signIn = h("div", { class: "stack" });
  const way = (value, label, note) =>
    h(
      "button",
      {
        type: "button",
        class: "way",
        role: "radio",
        "aria-checked": String(own === value),
        onClick: () => {
          own = value;
          renderSignIn();
          changed();
        },
      },
      h("i"),
      h("span", {}, h("b", { text: label }), h("small", { text: note })),
    );
  const renderSignIn = () => {
    const shared = groupOf();
    const how = shared?.authType === "key" ? `key "${store.data().identities.find((key) => key.id === shared.keyId)?.name ?? "missing"}"` : "password";
    signIn.replaceChildren(
      groupSignIn(shared) || !own
        ? h(
            "div",
            { class: "ways", role: "radiogroup", "aria-label": "Sign in" },
            way(false, "Same as the group", groupSignIn(shared) ? [shared.username, how].filter(Boolean).join(", ") : "The group has no sign-in, so you will be asked"),
            way(true, "Only for this host", "Its own username and password or key"),
          )
        : "",
      own ? credentials.el : "",
    );
  };
  renderSignIn();

  const port = textField({ label: "Port", hint: "22", value: String(host?.port ?? 22), inputMode: "numeric", helper: protocol === "ssh" ? "SSH normally uses 22" : null, onInput: changed });
  const tags = textField({ label: "Tags", hint: "web, production", helper: "Words to find it by, separated with commas", value: host?.tags, onInput: changed });
  const notes = textField({ label: "Notes", hint: "Anything worth remembering", multiline: true, rows: 5, value: host?.notes, onInput: changed });
  const colors = colorField({
    value: color,
    noneLabel: "Same as the group",
    onChange: (value) => {
      color = value;
      changed();
    },
  });

  async function save() {
    clearTimeout(timer);
    timer = 0;
    const addressValue = address.value.trim();
    if (!addressValue) {
      address.setError("Enter the address of the server");
      setStatus(null);
      if (!editing) address.focus();
      return false;
    }
    const ok = await app.save(async (data) => {
      const existing = data.hosts.find((row) => row.id === id);
      if (editing && !existing) return;
      const fields = {
        id,
        name: name.value.trim() || addressValue,
        address: addressValue,
        port: parseInt(port.value, 10) || (existing?.port ?? 22),
        username: own ? credentials.username : "",
        authType: own ? credentials.state.authType : "",
        keyId: own && credentials.state.authType === "key" ? credentials.state.keyId : null,
        encryptedPassword: own ? await credentials.encrypted(existing?.encryptedPassword, data) : null,
        groupId,
        tags: tags.value.trim(),
        notes: notes.value,
        color,
      };
      if (existing) Object.assign(existing, fields);
      else data.hosts.push({ ...NEW_HOST, ...fields });
    });
    if (!panel.closed) setStatus(ok ? "Saved" : null);
    return ok;
  }

  // Closing the panel must not lose what was typed in the last moment.
  const close = panel.close;
  panel.close = () => {
    if (panel.closed) return;
    if (timer && store.data().hosts.some((row) => row.id === id)) save();
    clearTimeout(timer);
    close();
  };

  const title = (number, text, children) => step(editing ? null : number, text, children);
  return panelLayout({
    header: panelHeader({
      tile: tile(osIconName(host?.os), colorFromInt(host?.color ?? groupOf()?.color)),
      title: editing ? host.name : "New host",
      subtitle: editing ? "Changes save on their own" : "Only the address is required",
      status,
      onClose: () => panel.close(),
    }),
    children: [
      title(1, "Your server", [address.el, gap(12), h("div", { class: "two-fields" }, name.el, group.el)]),
      title(2, "Sign in", signIn),
      moreOptions("Port, tags, color, notes", [port.el, gap(12), tags.el, gap(12), colors.el, gap(12), notes.el]),
    ],
    footer: editing
      ? [
          deleteButton("Delete host", onDelete),
          button({
            icon: "terminal",
            label: "Connect",
            block: true,
            onClick: async () => {
              if (!(await save())) return;
              const saved = store.data().hosts.find((row) => row.id === id);
              panel.close();
              if (saved) app.connect(saved);
            },
          }),
        ]
      : [
          button({ variant: "outlined", label: "Cancel", onClick: () => panel.close() }),
          button({ label: "Save host", block: true, onClick: async () => (await save()) && panel.close() }),
        ],
  });
}

function deleteButton(tooltip, onClick) {
  const el = button({ danger: true, icon: "delete-outline", iconSize: 18, tooltip, className: "btn-square", onClick });
  el.setAttribute("aria-label", tooltip);
  return el;
}

function groupForm(app, panel, group, onDelete) {
  const inside = group ? store.data().hosts.filter((host) => host.groupId === group.id) : [];
  let color = group?.color ?? null;
  let shared = groupSignIn(group);

  const name = textField({ label: "Name", hint: "Customer servers", value: group?.name, autofocus: !group, onInput: () => name.setError(null) });
  const colors = colorField({ value: color, noneLabel: "No color", onChange: (value) => (color = value) });
  const credentials = credentialFields({
    username: group?.username ?? "",
    authType: group?.authType,
    keyId: group?.keyId,
    saved: group?.encryptedPassword != null,
    onChange: () => credentials.keySelect.setError(null),
  });
  const box = h("div", { class: "stack" }, gap(14), credentials.el);
  if (inside.length) {
    box.append(h("p", { class: "note", text: `Used by ${inside.filter((host) => host.authType === "").length} of ${plural(inside.length, "host")} in this group.` }));
  }
  box.hidden = !shared;
  const toggle = switchTile({
    title: "Shared sign-in",
    subtitle: "Hosts in this group use it, unless they have their own",
    checked: shared,
    onChange: (value) => {
      shared = value;
      box.hidden = !shared;
    },
  });

  async function save() {
    if (!name.value.trim()) {
      name.setError("Give the group a name");
      name.focus();
      return;
    }
    if (shared && credentials.state.authType === "key" && !credentials.state.keyId) {
      credentials.keySelect.setError("Choose a key");
      return;
    }
    const id = group?.id ?? uuid();
    const ok = await app.save(async (data) => {
      const existing = data.groups.find((row) => row.id === id);
      const fields = {
        id,
        name: name.value.trim(),
        color,
        username: (shared && credentials.username) || null,
        authType: shared ? credentials.state.authType : null,
        keyId: shared && credentials.state.authType === "key" ? credentials.state.keyId : null,
        encryptedPassword: shared ? await credentials.encrypted(existing?.encryptedPassword, data) : null,
      };
      if (existing) Object.assign(existing, fields);
      else data.groups.push({ ...NEW_GROUP, ...fields });
    });
    if (ok) panel.close();
  }

  return panelLayout({
    header: panelHeader({
      tile: tile("folder-outlined", colorFromInt(color)),
      title: group ? group.name : "New group",
      subtitle: group ? plural(inside.length, "host") : "Keeps hosts that belong together in one place",
      onClose: () => panel.close(),
    }),
    children: [h("section", { class: "step" }, name.el, gap(14), colors.el), h("section", { class: "step" }, toggle.el, box)],
    footer: [
      group ? deleteButton("Delete group", onDelete) : button({ variant: "outlined", label: "Cancel", onClick: () => panel.close() }),
      button({ label: group ? "Save" : "Create group", block: true, onClick: save }),
    ],
  });
}
