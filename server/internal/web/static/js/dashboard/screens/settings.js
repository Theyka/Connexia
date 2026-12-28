import { api } from "../api.js";
import { ago, fmt, h, icon } from "../dom.js";
import * as store from "../store.js";
import { TERMINAL_THEMES } from "../terminal-themes.js";
import { button, checkboxTile, connexiaMark, copyToClipboard, iconButton, openDialog, segmented, snackbar, switchControl, textField } from "../ui.js";
import { heading, page } from "./common.js";

const CATEGORIES = [
  { icon: "person-outline", label: "Account", render: accountPanel },
  { icon: "palette-outlined", label: "Appearance", render: appearancePanel },
  { icon: "terminal", label: "Terminal", render: terminalPanel },
  { icon: "keyboard-outlined", label: "Shortcuts", render: shortcutsPanel },
  { icon: "storage-outlined", label: "Your data", render: databasePanel },
  { icon: "info-outline", label: "About", render: aboutPanel },
];

const SHORTCUTS = [
  { id: "newWindow", label: "New window", binding: "Ctrl+Shift+N" },
  { id: "editCard", label: "Edit the card under the pointer", binding: "E" },
  { id: "search", label: "Find in terminal", binding: "Ctrl+Shift+F" },
  { id: "copy", label: "Copy selection", binding: "Ctrl+Shift+C" },
  { id: "paste", label: "Paste", binding: "Ctrl+Shift+V" },
  { id: "zoomIn", label: "Zoom in", binding: "Ctrl+=" },
  { id: "zoomOut", label: "Zoom out", binding: "Ctrl+-" },
  { id: "zoomReset", label: "Reset zoom", binding: "Ctrl+0" },
];

export function createSettingsScreen(app) {
  let category = 0;
  const nav = h("nav", { class: "settings-nav", "aria-label": "Settings" });
  const content = h("div", { class: "settings-content on-card" });
  const view = page({ title: "Settings", sub: "Changes save on their own", className: "settings-screen" });
  view.list.append(h("div", { class: "settings-row" }, nav, content));

  function renderNav() {
    nav.replaceChildren(
      ...CATEGORIES.map((c, i) =>
        h(
          "button",
          { type: "button", class: ["settings-cat", i === category && "is-selected"], "aria-current": i === category ? "page" : null, onClick: () => choose(i) },
          icon(c.icon, 17),
          h("span", { text: c.label }),
        ),
      ),
    );
    nav.children[category].scrollIntoView({ block: "nearest", inline: "nearest" });
  }

  function choose(index) {
    category = index;
    renderNav();
    renderContent(true);
    view.scroll.scrollTop = 0;
  }

  function renderContent(force) {
    const active = document.activeElement;
    if (!force && content.contains(active) && active.matches("input, textarea")) return;
    const top = view.scroll.scrollTop;
    content.replaceChildren(...[CATEGORIES[category].render(app, () => renderContent(true))].flat().filter(Boolean));
    view.scroll.scrollTop = top;
  }

  return {
    el: view.el,
    update: () => renderContent(false),
    show() {
      renderNav();
      renderContent(true);
      app.loadAccount().then(() => renderContent(false));
    },
  };
}

const box = (...rows) => h("div", { class: "box" }, rows);

function row(title, note, ...end) {
  return h("div", { class: "box-row" }, h("div", { class: "card-text" }, h("b", { text: title }), note && h("small", { text: note })), end);
}

function saveSetting(app, key, value, rerender) {
  app.save((d) => {
    d.settings[key] = value;
  }).then(rerender);
}

function accountPanel(app, rerender) {
  const account = app.account;
  const { saving, updatedAt } = store.state;
  const pill = (good, text) => h("span", { class: ["pill", good && "is-ok"], text });

  const syncButton = button({
    variant: "outlined",
    size: "small",
    label: "Sync now",
    onClick: async () => {
      syncButton.disabled = true;
      syncButton.querySelector(".btn-label").textContent = "Syncing…";
      try {
        await store.refresh(true);
        snackbar("Everything is up to date", 2000);
      } catch (err) {
        snackbar(err.message);
      }
      rerender();
    },
  });

  return [
    box(
      h(
        "div",
        { class: "box-row" },
        h("span", { class: "avatar is-large", text: (account.email[0] || "?").toUpperCase() }),
        h("div", { class: "card-text" }, h("b", { text: account.email || "Your account" }), h("small", { text: location.host })),
        account.emailVerified ? pill(true, "Email verified") : h("span", { class: "pill is-warn", text: "Email not verified" }),
      ),
      row("Sync", saving ? "Saving your changes…" : updatedAt ? `Last change ${ago(updatedAt).toLowerCase()}` : "Nothing saved yet", syncButton),
      row("Password and devices", "Change your password or sign out other devices", h("a", { class: "btn btn-outlined btn-small", href: "/account", text: "Open" })),
    ),
    heading("Security"),
    box(
      row(
        "Two-factor sign-in",
        account.totpEnabled ? "A code from your phone is needed to sign in" : "Ask for a code from your phone when signing in",
        account.totpEnabled && pill(true, "On"),
        button({
          variant: "outlined",
          size: "small",
          label: account.totpEnabled ? "Turn off" : "Turn on",
          onClick: () => (account.totpEnabled ? disableTwoFactor(app, rerender) : enableTwoFactor(app, rerender)),
        }),
      ),
    ),
    h("p", { class: "note", text: "Your data is encrypted in this browser before it is sent, and every change is saved right away." }),
    heading("Leave"),
    box(
      row("Sign out", "Closes the sessions in this tab", button({ variant: "outlined", size: "small", label: "Sign out", onClick: app.signOut })),
      row("Delete account", "Removes the account and everything saved in it", button({ danger: true, size: "small", label: "Delete account", onClick: () => deleteAccount(app) })),
    ),
  ];
}

let showAllThemes = false;

function appearancePanel(app, rerender) {
  const themeName = store.setting("terminalTheme", "Connexia");
  const current = TERMINAL_THEMES.find((t) => t.name === themeName) || TERMINAL_THEMES[0];
  const few = TERMINAL_THEMES.slice(0, 6);
  if (!few.includes(current)) few[5] = current;
  const shown = showAllThemes ? TERMINAL_THEMES : few;
  const compact = switchControl({ checked: app.sidebar.isCompact(), label: "Compact sidebar", onChange: app.sidebar.setCompact });

  return [
    box(
      row(
        "Theme",
        "For this browser only",
        segmented({
          value: window.connexiaTheme.get() || "system",
          options: [
            { value: "light", label: "Light", icon: "light-mode-outlined" },
            { value: "dark", label: "Dark", icon: "dark-mode-outlined" },
            { value: "system", label: "System", icon: "computer-outlined" },
          ],
          onChange: (value) => window.connexiaTheme.set(value === "system" ? null : value),
        }).el,
      ),
      innerWidth >= 760 && row("Compact sidebar", "Show icons only", compact.el),
    ),
    heading("Terminal theme", showAllThemes ? TERMINAL_THEMES.length : `${shown.length} of ${TERMINAL_THEMES.length}`),
    h(
      "div",
      { class: "themes" },
      shown.map((theme) =>
        h(
          "button",
          { type: "button", class: "theme-card", "aria-pressed": String(theme === current), onClick: () => saveSetting(app, "terminalTheme", theme.name, rerender) },
          h(
            "span",
            { class: "theme-preview", style: { background: theme.background, color: theme.foreground } },
            h("span", {}, h("span", { style: { color: theme.green }, text: "you@server" }), ":", h("span", { style: { color: theme.blue }, text: "~" }), "$ ls"),
            h(
              "span",
              {},
              ...[["config", theme.cyan], ["logs", theme.yellow], ["app", theme.red]].map(([text, color]) => h("span", { style: { color }, text: text + "  " })),
            ),
          ),
          h("span", { class: "theme-name" }, h("span", { class: "ellipsis", text: theme.name }), theme === current && icon("check", 15)),
        ),
      ),
    ),
    button({
      variant: "outlined",
      label: showAllThemes ? "Show fewer" : `Show all ${TERMINAL_THEMES.length} themes`,
      className: "themes-more",
      onClick: () => {
        showAllThemes = !showAllThemes;
        rerender();
      },
    }),
  ];
}

function totpDialog({ heading: title, confirmLabel, body, confirm }) {
  let confirmButton = null;
  const code = textField({ label: "6-digit code", hint: "123456", maxLength: 6, inputMode: "numeric", autofocus: true, onInput: () => code.setError(null), onEnter: () => confirmButton?.click() });

  return openDialog({
    title,
    content: h("div", { class: "stack" }, body, h("div", { class: "sp-16" }), code.el),
    actions: [
      { label: "Cancel", value: false },
      {
        label: confirmLabel,
        variant: "filled",
        ref: (node) => (confirmButton = node),
        onClick: async (close) => {
          const value = code.value.trim();
          if (!value) return;
          confirmButton.disabled = true;
          try {
            await confirm(value);
            close(true);
          } catch {
            code.setError("That code is not right. Check your authenticator app and try again.");
            confirmButton.disabled = false;
          }
        },
      },
    ],
  }).then((result) => result === true);
}

async function enableTwoFactor(app, rerender) {
  let setup;
  try {
    setup = await api.post("/api/enable-2fa");
  } catch (err) {
    snackbar(err.message);
    return;
  }
  const ok = await totpDialog({
    heading: "Turn on two-factor sign-in",
    confirmLabel: "Turn on",
    body: h(
      "div",
      { class: "stack" },
      h("p", { text: "Add this key to your authenticator app (Google Authenticator, Authy, 1Password), then enter the code it shows." }),
      h("div", { class: "sp-12" }),
      h(
        "div",
        { class: "code-row" },
        h("code", { text: setup.secret }),
        iconButton({ icon: "content-copy-outlined", size: 17, tooltip: "Copy the key", onClick: () => copyToClipboard(setup.secret, "Key copied") }),
      ),
      h("div", { class: "sp-8" }),
      h("div", {}, button({ variant: "text", size: "small", icon: "link", label: "Copy as a setup link", onClick: () => copyToClipboard(setup.otpauthUrl, "Link copied") })),
    ),
    confirm: (code) => api.post("/api/confirm-2fa", { code }),
  });
  if (!ok) return;
  app.account.totpEnabled = true;
  rerender();
  snackbar("Two-factor sign-in is on");
}

async function disableTwoFactor(app, rerender) {
  const ok = await totpDialog({
    heading: "Turn off two-factor sign-in",
    confirmLabel: "Turn off",
    body: h("p", { text: "Enter the current code from your authenticator app to confirm." }),
    confirm: (code) => api.post("/api/disable-2fa", { code }),
  });
  if (!ok) return;
  app.account.totpEnabled = false;
  rerender();
  snackbar("Two-factor sign-in is off");
}

async function deleteAccount(app) {
  const email = app.account.email;
  const confirmed = await openDialog({
    title: "Delete account?",
    content: `This removes the account${email ? " " + email : ""} and everything saved in it: hosts, keys, snippets and logs.\n\nThis cannot be undone.`,
    actions: [
      { label: "Cancel", value: false },
      { label: "Delete account", variant: "filled", danger: true, value: true },
    ],
  });
  if (confirmed !== true) return;
  try {
    await api.post("/api/account/delete");
    app.signOut();
  } catch (err) {
    snackbar(err.message);
  }
}

function terminalPanel(app, rerender) {
  const fontSize = parseFloat(store.setting("fontSize", "14")) || 14;
  const scrollback = parseInt(store.setting("scrollback", "5000"), 10) || 5000;
  const maxConnects = Math.min(100, Math.max(1, parseInt(store.setting("maxConcurrentConnects", "4"), 10) || 4));
  const autoAccept = store.setting("autoAcceptHostKeys", "false") === "true";

  const double = (v) => (Number.isInteger(v) ? v.toFixed(1) : String(v));
  const autoAcceptSwitch = switchControl({
    checked: autoAccept,
    label: "Trust new servers without asking",
    onChange: (value) => saveSetting(app, "autoAcceptHostKeys", String(value), rerender),
  });

  return [
    box(
      row(
        "Text size",
        "You can also zoom with Ctrl and the mouse wheel",
        stepper({
          label: "Text size",
          value: fontSize,
          min: 8,
          max: 28,
          isDouble: true,
          lower: fontSize - 1,
          higher: fontSize + 1,
          change: (v) => saveSetting(app, "fontSize", double(v), rerender),
        }),
      ),
      row(
        "Lines to keep",
        "How far you can scroll back in a session",
        stepper({
          label: "Lines to keep",
          value: scrollback,
          min: 100,
          max: 100000,
          lower: Math.floor(scrollback / 2),
          higher: scrollback * 2,
          change: (v) => saveSetting(app, "scrollback", String(v), rerender),
        }),
      ),
      row(
        "Connect at the same time",
        "How many hosts start connecting at once. The others wait.",
        stepper({
          label: "Connections at the same time",
          value: maxConnects,
          min: 1,
          max: 100,
          lower: maxConnects - 1,
          higher: maxConnects + 1,
          change: (v) => saveSetting(app, "maxConcurrentConnects", String(v), rerender),
        }),
      ),
      row("Trust new servers without asking", "Less safe: you will not notice if someone pretends to be a new server", autoAcceptSwitch.el),
    ),
    h("p", { class: "note", text: "These settings are shared with the Connexia app. The terminal colors are under Appearance." }),
  ];
}

function stepper({ label, value, min, max, isDouble, lower, higher, change }) {
  const format = (v) => (isDouble ? (Number.isInteger(v) ? String(v) : v.toFixed(1)) : String(Math.round(v)));
  const clamp = (v) => Math.min(max, Math.max(min, v));
  const input = h("input", { class: "stepper-input", value: format(value), inputmode: isDouble ? "decimal" : "numeric", "aria-label": label });
  input.addEventListener("input", () => {
    input.value = input.value.replace(isDouble ? /[^0-9.]/g : /[^0-9]/g, "");
  });
  input.addEventListener("blur", () => {
    const parsed = isDouble ? parseFloat(input.value) : parseInt(input.value, 10);
    const next = Number.isNaN(parsed) ? value : clamp(parsed);
    input.value = format(next);
    if (next !== value) change(next);
  });
  input.addEventListener("keydown", (event) => {
    if (event.key === "Enter") input.blur();
  });
  return h(
    "div",
    { class: "stepper" },
    iconButton({ icon: "remove", size: 16, tooltip: "Less", disabled: value <= min, onClick: () => change(clamp(lower)) }),
    input,
    iconButton({ icon: "add", size: 16, tooltip: "More", disabled: value >= max, onClick: () => change(clamp(higher)) }),
  );
}

function customShortcuts() {
  try {
    const parsed = JSON.parse(store.setting("customShortcuts", "{}"));
    return parsed && typeof parsed === "object" ? parsed : {};
  } catch {
    return {};
  }
}

function saveShortcuts(app, map, rerender) {
  saveSetting(app, "customShortcuts", JSON.stringify(map), rerender);
}

function shortcutsPanel(app, rerender) {
  const custom = customShortcuts();
  return [
    box(
      row("Search or connect", null, h("kbd", { text: "Ctrl+K" })),
      SHORTCUTS.map((shortcut) => {
        const isCustom = Boolean(custom[shortcut.id]);
        return row(
          shortcut.label,
          isCustom ? `Normally ${shortcut.binding}` : null,
          h("kbd", { text: custom[shortcut.id] || shortcut.binding }),
          isCustom &&
            iconButton({
              icon: "restart-alt",
              size: 17,
              tooltip: "Use the normal keys again",
              onClick: () => {
                const next = customShortcuts();
                delete next[shortcut.id];
                saveShortcuts(app, next, rerender);
              },
            }),
          button({ variant: "outlined", size: "small", label: "Change", onClick: () => recordShortcut(app, shortcut, rerender) }),
        );
      }),
    ),
    h("p", { class: "note", text: "Your shortcuts are shared with the Connexia app. A browser keeps some keys for itself, so a few of them only work in the app." }),
  ];
}

const KEY_NAMES = { " ": "Space", ArrowUp: "Up", ArrowDown: "Down", ArrowLeft: "Left", ArrowRight: "Right", PageUp: "PageUp", PageDown: "PageDown" };

function chordOf(event) {
  const parts = [];
  if (event.ctrlKey) parts.push("Ctrl");
  if (event.shiftKey) parts.push("Shift");
  if (event.altKey) parts.push("Alt");
  if (event.metaKey) parts.push("Meta");
  let key;
  if (event.code.startsWith("Key")) key = event.code.slice(3);
  else if (event.code.startsWith("Digit")) key = event.code.slice(5);
  else if (event.code === "Equal") key = "=";
  else if (event.code === "Minus") key = "-";
  else key = KEY_NAMES[event.key] || event.key;
  parts.push(key);
  return parts.join("+");
}

function recordShortcut(app, shortcut, rerender) {
  let stopListening = () => {};
  openDialog({
    title: shortcut.label,
    content: (close) => {
      const onKey = (event) => {
        event.preventDefault();
        event.stopPropagation();
        if (["Control", "Shift", "Alt", "Meta"].includes(event.key)) return;
        if (event.key !== "Escape") {
          const next = customShortcuts();
          if (event.key === "Backspace" || event.key === "Delete") delete next[shortcut.id];
          else next[shortcut.id] = chordOf(event);
          saveShortcuts(app, next, rerender);
        }
        close();
      };
      window.addEventListener("keydown", onKey, true);
      stopListening = () => window.removeEventListener("keydown", onKey, true);
      return h(
        "div",
        { class: "stack" },
        h("div", { class: "record-box", text: "Press the new keys now" }),
        h("p", { class: "note", text: "Esc cancels, Backspace goes back to the normal keys." }),
      );
    },
    actions: [{ label: "Cancel" }],
  }).then(() => stopListening());
}

const TOTALS = [
  ["hosts", "Hosts"],
  ["groups", "Groups"],
  ["identities", "Keys"],
  ["snippets", "Snippets"],
  ["knownHosts", "Known hosts"],
  ["sessionLogs", "Logged sessions"],
];

const EXPORT_OPTIONS = [
  ["hosts", "Hosts", "dns-outlined"],
  ["groups", "Groups", "folder-outlined"],
  ["keys", "SSH keys", "key-outlined"],
  ["snippets", "Snippets", "code"],
  ["knownHosts", "Known hosts", "verified-user-outlined"],
];

function databasePanel(app, rerender) {
  const data = store.data();
  const { revision, updatedAt, blobBytes } = store.state;

  const refresh = () =>
    store
      .refresh(true)
      .catch((err) => snackbar(err.message))
      .then(rerender);

  return [
    h(
      "div",
      { class: "totals" },
      TOTALS.map(([table, label]) => h("div", { class: "total" }, h("small", { text: label }), h("b", { text: String(data[table].length) }))),
    ),
    box(
      row(
        "Saved copy on the server",
        [`${fmt.bytes(blobBytes)}, version ${revision}`, updatedAt && `saved ${fmt.minute(updatedAt)}`].filter(Boolean).join(", "),
        iconButton({ icon: "refresh", size: 18, tooltip: "Load it again", onClick: refresh }),
      ),
      row("Export", "Save your hosts, keys and snippets as a file", button({ variant: "outlined", size: "small", label: "Export", onClick: exportData })),
    ),
    h("p", { class: "note", text: "The saved copy is encrypted. The app on your other devices uses the same one." }),
  ];
}

async function exportData() {
  const selected = new Set(EXPORT_OPTIONS.map(([id]) => id));
  let exportButton = null;
  const choice = await openDialog({
    title: "Export",
    content: h(
      "div",
      { class: "stack" },
      h("p", { text: "Choose what goes in the file." }),
      h("div", { class: "sp-10" }),
      EXPORT_OPTIONS.map(([id, label, iconName]) =>
        checkboxTile({
          label,
          checked: true,
          trailingIcon: iconName,
          onChange: (checked) => {
            if (checked) selected.add(id);
            else selected.delete(id);
            exportButton.disabled = selected.size === 0;
          },
        }).el,
      ),
      h("div", { class: "sp-4" }),
      h("p", { class: "note", text: "Passwords and private keys stay encrypted in the file." }),
    ),
    actions: [
      { label: "Cancel", value: false },
      { label: "Export", variant: "filled", value: true, ref: (node) => (exportButton = node) },
    ],
  });
  if (choice !== true) return;

  const data = store.data();
  const now = new Date();
  const two = (n) => String(n).padStart(2, "0");
  const stamp = `${now.getFullYear()}${two(now.getMonth() + 1)}${two(now.getDate())}_${two(now.getHours())}${two(now.getMinutes())}${two(now.getSeconds())}`;
  const out = { app: "connexia", formatVersion: 1, exportedAt: now.toISOString() };
  const counts = [];
  const add = (id, key, items, noun) => {
    if (!selected.has(id)) return;
    out[key] = items;
    counts.push(`${items.length} ${noun}${items.length === 1 ? "" : "s"}`);
  };
  add("hosts", "hosts", data.hosts, "host");
  add("groups", "groups", data.groups, "group");
  add("keys", "keys", data.identities, "key");
  add("snippets", "snippets", data.snippets, "snippet");
  add("knownHosts", "knownHosts", data.knownHosts, "known host");

  const fileName = `connexia_export_${stamp}.json`;
  const url = URL.createObjectURL(new Blob([JSON.stringify(out, null, 2)], { type: "application/json" }));
  const link = h("a", { href: url, download: fileName });
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
  snackbar(`Exported ${counts.join(", ")} to ${fileName}`, 6000);
}

let latestVersion = null;

function aboutPanel() {
  const version = h("small", { text: latestVersion ? `Newest app: ${latestVersion}` : "Web version" });
  if (!latestVersion) {
    fetch("https://api.github.com/repos/Theyka/Connexia/releases/latest")
      .then((r) => (r.ok ? r.json() : null))
      .then((release) => {
        if (!release?.tag_name) return;
        latestVersion = release.tag_name.replace(/^v/, "");
        version.textContent = `Newest app: ${latestVersion}`;
      })
      .catch(() => {});
  }
  const link = (iconName, label, url) =>
    h("a", { class: "box-row is-link", href: url, target: "_blank", rel: "noopener" }, icon(iconName, 18), h("b", { text: label }), icon("open-in-new", 15));

  return [
    box(
      h("div", { class: "box-row" }, connexiaMark(44), h("div", { class: "card-text" }, h("b", { text: "Connexia" }), version)),
      h("p", { class: "box-text", text: "An SSH client for Windows, macOS, Linux, iOS, Android and the browser. Free and open source." }),
    ),
    box(link("language", "connexia.run", "https://connexia.run"), link("fa-github", "Source code on GitHub", "https://github.com/Theyka/Connexia")),
  ];
}
