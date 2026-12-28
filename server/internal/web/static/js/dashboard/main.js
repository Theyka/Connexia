import { ApiError, api, sessionToken, signOutLocally } from "./api.js";
import { b64ToBytes, bytesToB64, deriveSyncKey } from "./crypto.js";
import { ago, h, icon } from "./dom.js";
import { runSnippet, showPalette } from "./palette.js";
import { createSelectionBar } from "./selection.js";
import * as store from "./store.js";
import { button, connexiaMark, iconButton, installTooltips, showMenu, snackbar, textField } from "./ui.js";
import { createHostsScreen } from "./screens/hosts.js";
import { createKeysScreen } from "./screens/keys.js";
import { createKnownHostsScreen } from "./screens/known-hosts.js";
import { createLogsScreen } from "./screens/logs.js";
import { createMetricsScreen } from "./screens/metrics.js";
import { createSettingsScreen } from "./screens/settings.js";
import { createSftpScreen } from "./screens/sftp.js";
import { createSnippetsScreen } from "./screens/snippets.js";
import { createTeamsScreen } from "./screens/teams.js";
import { createTunnelsScreen } from "./screens/tunnels.js";
import { createTerminalsScreen } from "./screens/terminals.js";
import * as terminals from "./ssh/sessions.js";
import { createSessionTabs } from "./ssh/tabs.js";

if (!sessionToken()) {
  location.replace("/login");
}

const SECTIONS = [
  { id: "hosts", label: "Hosts", icon: "dns-outlined", create: createHostsScreen, count: () => store.data().hosts.length },
  { id: "sftp", label: "Files", icon: "folder-outlined", create: createSftpScreen, count: () => screens.get("sftp")?.activeTransfers?.() },
  { id: "metrics", label: "Metrics", icon: "query-stats-outlined", create: createMetricsScreen },
  { id: "tunnels", label: "Tunnels", icon: "lan-outlined", create: createTunnelsScreen },
  { id: "snippets", label: "Snippets", icon: "code", create: createSnippetsScreen },
  { id: "keys", label: "Keys", icon: "vpn-key-outlined", create: createKeysScreen },
  { id: "known-hosts", label: "Known hosts", icon: "shield-outlined", create: createKnownHostsScreen },
  { id: "logs", label: "Logs", icon: "receipt-long-outlined", create: createLogsScreen },
  { id: "teams", label: "Teams", icon: "groups-outlined", create: createTeamsScreen },
];
const SETTINGS = { id: "settings", label: "Settings", icon: "settings-outlined", create: createSettingsScreen };
const TERMINALS = { id: "terminals", label: "Sessions", icon: "terminal", create: createTerminalsScreen };
const ALL_SECTIONS = [...SECTIONS, SETTINGS, TERMINALS];
const ON_PHONE_BAR = ["hosts", "terminals", "sftp", "metrics"];

const content = document.getElementById("content");
const screens = new Map();
let navButtons = [];
let current = null;
let sessionTabs = null;
let syncButton = null;
let accountEl = null;

const app = {
  account: { email: "", userId: null, isAdmin: false, emailVerified: true, totpEnabled: false },
  selectionBar: createSelectionBar(content),
  go: showSection,
  current: () => current,
  connect(host) {
    const protocol = (host.protocol || "ssh").toUpperCase();
    if (protocol === "SSH") terminals.connectHost(host);
    else snackbar(`"${host.name}" uses ${protocol}. Open it in the Connexia app: the browser can only connect with SSH.`);
  },
  runSnippet: (snippet) => runSnippet(app, snippet),
  refreshNav: () => syncNav(),
  sidebar: { isCompact, setCompact },
  loadAccount,
  signOut: signOutLocally,

  async save(change) {
    try {
      await store.mutate(change);
      return true;
    } catch (err) {
      snackbar(`Couldn't save your changes: ${err.message}`);
      return false;
    }
  },
};

async function loadAccount() {
  try {
    const account = await api.get("/api/account");
    Object.assign(app.account, {
      email: account.email || "",
      userId: account.userId,
      isAdmin: Boolean(account.isAdmin),
      emailVerified: account.emailVerified ?? true,
      totpEnabled: Boolean(account.totpEnabled),
      webSSH: account.webSSH !== false,
    });
  } catch {
    // Offline: the page still works with what it already knows about the account.
  }
  renderAccount();
  return app.account;
}

// The sidebar can show icons only. That choice is kept per kind of place, because
// a terminal needs the room more than a list of hosts does.
const compact = { wide: false, session: true, narrow: true };
try {
  Object.assign(compact, JSON.parse(localStorage.getItem("cnx_sidebar") || "{}"));
} catch {
  // Keep the defaults.
}
compact.narrow = true;

const isNarrow = () => innerWidth < 1020;
const place = () => (isNarrow() ? "narrow" : current === "terminals" ? "session" : "wide");

function isCompact() {
  return compact[place()];
}

function setCompact(value) {
  compact[place()] = value;
  try {
    localStorage.setItem("cnx_sidebar", JSON.stringify({ wide: compact.wide, session: compact.session }));
  } catch {
    // Storage is blocked: the choice lasts until the page reloads.
  }
  syncSidebar();
}

let sidebarToggle = null;

function syncSidebar() {
  const small = isCompact();
  document.body.classList.toggle("is-compact", small);
  document.body.classList.toggle("side-over", !small && isNarrow());
  if (!sidebarToggle) return;
  const label = small ? "Show full sidebar" : "Compact sidebar";
  sidebarToggle.dataset.tip = label;
  sidebarToggle.setAttribute("aria-label", label);
}

function renderAccount() {
  if (!accountEl) return;
  const email = app.account.email;
  accountEl.replaceChildren(
    h("span", { class: "avatar", text: (email[0] || "?").toUpperCase() }),
    h("span", { class: "side-account-text" }, h("b", { text: email || "Your account" }), h("small", { text: "Personal" })),
    icon("expand-more", 18),
  );
}

function openAccountMenu(anchor) {
  showMenu({
    anchor,
    items: [
      app.account.email && { heading: app.account.email },
      { icon: "settings-outlined", label: "Settings", onSelect: () => showSection("settings") },
      { icon: "person-outline", label: "Password and security", onSelect: () => location.assign("/account") },
      app.account.isAdmin && { icon: "admin-panel-settings-outlined", label: "Admin", onSelect: () => location.assign("/admin") },
      "divider",
      { icon: "logout", label: "Sign out", danger: true, onSelect: signOutLocally },
    ],
  });
}

async function syncNow() {
  try {
    await store.check();
    snackbar("Everything is up to date", 2000);
  } catch (err) {
    snackbar(`Couldn't reach the server: ${err.message}`);
  }
}

function syncText() {
  const { saving, offline, error, checkedAt } = store.state;
  if (saving) return "Saving…";
  if (offline || error) return "Not synced";
  return checkedAt ? `Synced ${ago(checkedAt).toLowerCase()}` : "Synced";
}

function navButton(section, className = "nav-btn") {
  const count = h("span", { class: "nav-count" });
  const el = h(
    "button",
    { type: "button", class: className, "data-tip": section.label, "data-tip-in": "is-compact", onClick: () => showSection(section.id) },
    icon(section.icon, 18),
    h("span", { class: "nav-label", text: section.label }),
    count,
  );
  navButtons.push({ section, el, count });
  return el;
}

const openPalette = () => store.state.payload && showPalette(app, [...SECTIONS, SETTINGS]);

function buildShell() {
  sidebarToggle = iconButton({ icon: "sidebar", size: 18, onClick: () => setCompact(!isCompact()) });
  accountEl = h("button", { type: "button", class: "side-account", "data-tip": "Your account", "data-tip-in": "is-compact", onClick: () => openAccountMenu(accountEl) });
  syncButton = h("button", { type: "button", class: "nav-btn", "data-tip-in": "is-compact", onClick: syncNow }, icon("cloud-outlined", 18), h("span", { class: "nav-label" }));
  document.getElementById("sidebar").append(
    h("div", { class: "side-brand" }, connexiaMark(32), h("span", { class: "side-name", text: "Connexia" }), sidebarToggle),
    accountEl,
    h("div", { class: "side-nav" }, SECTIONS.map((section) => navButton(section))),
    h("div", { class: "side-foot side-nav" }, syncButton, navButton(SETTINGS)),
  );
  renderAccount();

  const tabStrip = h("div", { class: "tabs", role: "tablist", "aria-label": "Open sessions" });
  const topbarEnd = h("div", { class: "topbar-end" });
  document.getElementById("topbar").append(
    tabStrip,
    topbarEnd,
    h("button", { type: "button", class: "find", onClick: openPalette }, icon("search", 17), h("span", { text: "Search or connect" }), h("kbd", { text: "Ctrl K" })),
  );
  sessionTabs = createSessionTabs({ strip: tabStrip, end: topbarEnd, app });

  const phoneItems = ON_PHONE_BAR.map((id) => navButton(ALL_SECTIONS.find((section) => section.id === id), "bottom-btn"));
  const more = h("button", { type: "button", class: "bottom-btn", onClick: () => openMoreMenu(more) }, icon("menu", 20), h("span", { text: "More" }));
  navButtons.push({ section: { id: "more" }, el: more });
  document.getElementById("bottombar").append(...phoneItems, more);

  window.addEventListener("resize", syncSidebar);
  document.addEventListener("pointerdown", (event) => {
    if (document.body.classList.contains("side-over") && !event.target.closest(".sidebar, .menu-layer")) setCompact(true);
  });
  syncSidebar();
  setTimeout(() => document.body.classList.add("is-ready"), 200);
  setInterval(syncStatus, 30000);
}

function openMoreMenu(anchor) {
  const rest = [...SECTIONS, SETTINGS].filter((section) => !ON_PHONE_BAR.includes(section.id));
  showMenu({
    anchor,
    items: [
      { icon: "search", label: "Search or connect", onSelect: openPalette },
      "divider",
      ...rest.map((section) => ({ icon: section.icon, label: section.label, onSelect: () => showSection(section.id) })),
      "divider",
      { icon: "cloud-outlined", label: syncText(), onSelect: syncNow },
      { icon: "person-outline", label: "Password and security", onSelect: () => location.assign("/account") },
      { icon: "logout", label: "Sign out", danger: true, onSelect: signOutLocally },
    ],
  });
}

function syncStatus() {
  const text = syncText();
  syncButton.querySelector(".nav-label").textContent = text;
  syncButton.dataset.tip = text;
  syncButton.classList.toggle("is-bad", text === "Not synced");
}

function syncNav() {
  if (!store.state.payload) return;
  for (const { section, el, count } of navButtons) {
    const selected = section.id === current || (section.id === "more" && !ON_PHONE_BAR.includes(current));
    el.classList.toggle("is-selected", selected);
    if (selected) el.setAttribute("aria-current", "page");
    else el.removeAttribute("aria-current");
    if (count) count.textContent = section.count?.() || "";
  }
  syncStatus();
}

function showSection(id) {
  let section = ALL_SECTIONS.find((s) => s.id === id) || SECTIONS[0];
  if (section === TERMINALS && terminals.sessions.length === 0) {
    if (current) snackbar("No open sessions. Choose a host to connect.");
    section = SECTIONS[0];
  }
  if (isNarrow() && !isCompact()) setCompact(true);
  if (current === section.id) return;

  if (current) screens.get(current)?.hide?.();
  app.selectionBar.hide();
  current = section.id;

  let screen = screens.get(section.id);
  if (!screen) {
    screen = section.create(app);
    screens.set(section.id, screen);
    content.append(screen.el);
  }
  for (const [key, other] of screens) {
    other.el.hidden = key !== section.id;
  }
  screen.show?.();

  document.body.classList.toggle("in-terminals", section.id === "terminals");
  syncSidebar();
  syncNav();
  terminals.setVisible(section.id === "terminals");
  sessionTabs.render();
  history.replaceState(null, "", "#" + section.id);
}

function matchesBinding(event, binding) {
  const parts = binding.split("+").map((p) => p.trim().toLowerCase()).filter(Boolean);
  const key = parts.pop();
  const want = (name) => parts.includes(name);
  const pressed = event.key.length === 1 ? event.key.toLowerCase() : event.key.toLowerCase();
  return (
    pressed === (key === "plus" ? "=" : key) &&
    event.ctrlKey === (want("ctrl") || want("control")) &&
    event.shiftKey === want("shift") &&
    event.altKey === want("alt") &&
    event.metaKey === (want("meta") || want("cmd") || want("win"))
  );
}

document.addEventListener("keydown", (event) => {
  if (!store.state.payload || event.repeat) return;
  // In a terminal Ctrl+K belongs to the shell.
  if ((event.ctrlKey || event.metaKey) && !event.shiftKey && !event.altKey && event.key.toLowerCase() === "k" && !event.target.closest?.(".xterm, .dialog-barrier")) {
    event.preventDefault();
    openPalette();
    return;
  }
  const target = event.target;
  if (target.closest?.("input, textarea, [contenteditable]") || document.querySelector(".dialog-barrier, .menu-layer")) {
    return;
  }
  let custom = {};
  try {
    custom = JSON.parse(store.setting("customShortcuts", "{}")) || {};
  } catch {
    custom = {};
  }
  if (matchesBinding(event, custom.editCard || "E")) {
    if (screens.get(current)?.editHovered?.()) event.preventDefault();
  }
});

function showLoading() {
  content.replaceChildren(h("div", { class: "loading" }, h("div", { class: "spinner" })));
}

function showLock(message) {
  const error = h("div", { class: "lock-error", text: message || "" });
  error.hidden = !message;

  const password = textField({ label: "Account password", reveal: true, autofocus: true, onEnter: () => submit() });
  const unlockButton = button({ label: "Unlock", icon: "lock-outline", block: true, onClick: () => submit() });

  const lock = h(
    "div",
    { class: "lock" },
    h(
      "div",
      { class: "lock-card" },
      connexiaMark(44),
      h("h1", { class: "lock-title", text: "Unlock your data" }),
      h("div", {
        class: "lock-text",
        text: "Your hosts, keys and snippets are end-to-end encrypted with a key derived from your account password. Enter it to open them in this tab.",
      }),
      password.el,
      h("div", { class: "sp-14" }),
      unlockButton,
      error,
      button({ variant: "text", label: "Sign out", onClick: signOutLocally }),
    ),
  );
  document.body.append(lock);
  password.focus();

  async function submit() {
    if (!password.value) return;
    unlockButton.disabled = true;
    error.hidden = true;
    try {
      const account = app.account.userId ? app.account : await loadAccount();
      if (!account.userId) throw new Error("Could not load your account. Try again.");
      const raw = await deriveSyncKey(password.value, account.userId);
      await store.unlock(raw);
      sessionStorage.setItem("cnx_sync_key", bytesToB64(raw));
      lock.remove();
      start();
    } catch (err) {
      error.textContent = err instanceof ApiError ? err.message : err.name === "OperationError" ? "Wrong password." : err.message;
      error.hidden = false;
      unlockButton.disabled = false;
    }
  }
}

function start() {
  content.replaceChildren();
  terminals.init(app);
  terminals.onChange(() => {
    sessionTabs.render();
    syncNav();
    if (current === "terminals" && terminals.sessions.length === 0) showSection("hosts");
  });
  window.addEventListener("beforeunload", (event) => {
    if (terminals.sessions.some((s) => s.ssh) || screens.get("sftp")?.busy?.()) event.preventDefault();
  });
  store.onChange((reason) => {
    syncNav();
    if (reason === "status") return;
    for (const screen of screens.values()) {
      screen.update?.(reason);
    }
  });
  const fromHash = () => {
    const id = location.hash.slice(1);
    showSection(ALL_SECTIONS.some((s) => s.id === id) ? id : "hosts");
  };
  window.addEventListener("hashchange", fromHash);
  fromHash();
}

async function boot() {
  installTooltips();
  buildShell();
  showLoading();
  loadAccount();

  const cached = sessionStorage.getItem("cnx_sync_key");
  if (cached) {
    try {
      await store.unlock(b64ToBytes(cached));
      start();
      return;
    } catch (err) {
      if (err instanceof ApiError) {
        showLock(err.message);
        return;
      }
      sessionStorage.removeItem("cnx_sync_key");
    }
  }
  showLock();
}

boot();
