(function () {
  "use strict";

  const $ = (id) => document.getElementById(id);
  const DAY = 86400000;
  const TINTS = ["#a9f0cf", "#c4d8ff", "#ffe0a8", "#ffd0c4", "#dfd0ff", "#c5ecf5"];

  const state = {
    users: [],
    me: "",
    workspaces: 0,
    settings: null,
    stats: {},
    days: 30,
    filter: "all",
    query: "",
    sort: "createdAt",
    desc: true,
  };

  // ---------- Small helpers ----------
  /** Builds an element. Text always goes through textContent, never HTML. */
  function h(tag, props, ...children) {
    const el = document.createElement(tag);
    for (const [k, v] of Object.entries(props || {})) {
      if (k === "class") el.className = v;
      else if (k === "style") el.style.cssText = v;
      else if (k.startsWith("on")) el.addEventListener(k.slice(2), v);
      else el.setAttribute(k, v);
    }
    el.append(...children.filter((c) => c != null));
    return el;
  }
  function svg(tag, attrs, text) {
    const el = document.createElementNS("http://www.w3.org/2000/svg", tag);
    for (const [k, v] of Object.entries(attrs || {})) el.setAttribute(k, v);
    if (text != null) el.textContent = text;
    return el;
  }
  function icon(name) {
    const el = svg("svg", { class: "ico", "aria-hidden": "true" });
    el.append(svg("use", { href: "/assets/img/icons.svg#i-" + name }));
    return el;
  }

  const plural = (n, one, many) => n + " " + (n === 1 ? one : many || one + "s");
  const percent = (n, of) => (of ? Math.round((n / of) * 100) : 0);
  const time = (iso) => (iso ? Date.parse(iso) || 0 : 0);
  const dateOf = (iso) =>
    time(iso) ? new Date(iso).toLocaleDateString(undefined, { day: "numeric", month: "short", year: "numeric" }) : "—";
  function bytes(n) {
    for (const [unit, size] of [
      ["GB", 2 ** 30],
      ["MB", 2 ** 20],
      ["KB", 2 ** 10],
    ]) {
      if (n >= size) return [(n / size).toFixed(1), unit];
    }
    return [String(n || 0), "B"];
  }
  const size = (n) => bytes(n).join(" ");
  function ago(iso) {
    if (!time(iso)) return "Never";
    const s = Math.max(0, (Date.now() - time(iso)) / 1000);
    if (s < 60) return "Just now";
    if (s < 3600) return Math.floor(s / 60) + " min ago";
    if (s < 86400) return Math.floor(s / 3600) + " h ago";
    return s < 30 * 86400 ? plural(Math.floor(s / 86400), "day") + " ago" : dateOf(iso);
  }
  function avatar(user) {
    let hash = 0;
    for (const c of user.id) hash = (hash * 31 + c.charCodeAt(0)) >>> 0;
    return h(
      "span",
      { class: "avatar", style: "--c:" + TINTS[hash % TINTS.length], "aria-hidden": "true" },
      user.email.slice(0, 2).toUpperCase(),
    );
  }

  let toastTimer;
  function toast(text, isError) {
    $("toast").textContent = text;
    $("toast").className = "toast on" + (isError ? " err" : "");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => $("toast").classList.remove("on"), isError ? 6000 : 3200);
  }

  async function api(path, body, token) {
    const headers = {};
    const auth = token || sessionStorage.getItem("token");
    if (auth) headers.Authorization = "Bearer " + auth;
    if (body) headers["Content-Type"] = "application/json";
    try {
      const r = await fetch(path, { method: body ? "POST" : "GET", headers, body: body && JSON.stringify(body) });
      return { ok: r.ok, status: r.status, json: await r.json().catch(() => ({})) };
    } catch (e) {
      return { ok: false, status: 0, json: { error: "Can't reach the server. Check your connection and try again." } };
    }
  }

  // ---------- Setup and sign-in ----------
  function gate(form, message, ok) {
    $("app").hidden = true;
    $("gate").hidden = false;
    for (const id of ["setup", "login", "totp"]) $(id).hidden = id !== form;
    gateMsg(message, ok);
    const first = $(form).querySelector("input");
    if (first) first.focus();
  }
  function gateMsg(message, ok) {
    $("gate-msg").className = "auth-msg" + (message ? (ok ? " ok" : " err") : "");
    $("gate-msg").textContent = message || "";
  }
  /** Runs a form's action once at a time. */
  function onSubmit(id, action) {
    $(id).addEventListener("submit", async (e) => {
      e.preventDefault();
      const button = $(id).querySelector("[type=submit]");
      if (button.disabled) return;
      button.disabled = true;
      gateMsg();
      try {
        await action();
      } finally {
        button.disabled = false;
      }
    });
  }

  async function start() {
    const { ok, json } = await api("/api/setup/status");
    if (!ok) return gate("login", json.error);
    if (!json.adminExists) return gate("setup");
    if (!sessionStorage.getItem("token")) return gate("login");
    const error = await load();
    if (error) gate("login", error);
  }

  async function enter(token) {
    const { status } = await api("/api/admin/users", null, token);
    if (status === 401) return gate("login", "This account isn't an admin.");
    sessionStorage.setItem("token", token);
    $("l-pass").value = $("t-code").value = "";
    const error = await load();
    if (error) gate("login", error);
  }

  onSubmit("setup", async () => {
    const email = $("s-email").value.trim(),
      password = $("s-pass").value;
    if (!email) return gateMsg("Enter your email.");
    if (password.length < 8) return gateMsg("The password needs at least 8 characters.");
    if (password !== $("s-pass2").value) return gateMsg("The passwords don't match.");
    const { ok, json } = await api("/api/register", { email, password });
    if (!ok) return gateMsg(json.error || "Couldn't create the account.");
    if (!json.isAdmin) return gate("login", "This server already has an admin. Sign in with that account.");
    $("l-email").value = email;
    $("l-pass").value = password;
    gate("login", "Admin account created. Sign in to continue.", true);
  });

  let challengeToken = "";
  onSubmit("login", async () => {
    const { ok, json } = await api("/api/login", { email: $("l-email").value.trim(), password: $("l-pass").value });
    if (!ok) {
      return gateMsg(
        json.error === "emailNotVerified"
          ? "This email isn't confirmed yet. Confirm it with the code we sent, then sign in again."
          : json.error || "Wrong email or password.",
      );
    }
    if (json.needsTotp) {
      challengeToken = json.challengeToken;
      return gate("totp");
    }
    await enter(json.token);
  });
  onSubmit("totp", async () => {
    const { ok, json } = await api("/api/login/2fa", { challengeToken, code: $("t-code").value.trim() });
    if (!ok) return gateMsg(json.error || "That code didn't work.");
    await enter(json.token);
  });
  $("t-back").addEventListener("click", () => gate("login"));
  $("signout").addEventListener("click", () => {
    sessionStorage.removeItem("token");
    gate("login");
  });

  // ---------- Data ----------
  /** Reloads everything. Returns an error message, or nothing when it worked. */
  async function load() {
    $("app").classList.add("busy");
    const [users, settings, stats] = await Promise.all([
      api("/api/admin/users"),
      api("/api/admin/settings"),
      api("/api/public/stats"),
    ]);
    $("app").classList.remove("busy");
    if (users.status === 401) return "Sign in with an admin account.";
    if (!users.ok) return users.json.error || "Couldn't load the accounts.";
    state.users = users.json.users || [];
    state.me = users.json.me;
    state.workspaces = users.json.workspaces || 0;
    if (settings.ok) state.settings = settings.json;
    if (stats.ok) state.stats = stats.json;
    $("gate").hidden = true;
    $("app").hidden = false;
    render();
  }
  async function reload() {
    const error = await load();
    if (!error) return true;
    if (!sessionStorage.getItem("token") || error.startsWith("Sign in")) gate("login", error);
    else toast(error, true);
  }
  $("refresh").addEventListener("click", async () => {
    if (await reload()) toast("Up to date");
  });

  // ---------- Navigation ----------
  const VIEWS = { overview: "Overview", accounts: "Accounts", settings: "Settings" };
  function route() {
    const name = VIEWS[location.hash.slice(1)] ? location.hash.slice(1) : "overview";
    for (const id of Object.keys(VIEWS)) $("view-" + id).hidden = id !== name;
    document.querySelectorAll("[data-nav]").forEach((a) => {
      if (a.dataset.nav === name) a.setAttribute("aria-current", "page");
      else a.removeAttribute("aria-current");
    });
    $("crumb").textContent = VIEWS[name];
    if (name !== "accounts" && state.query) {
      state.query = $("q").value = "";
      renderAccounts();
    }
    if (name === "overview") drawChart();
  }
  window.addEventListener("hashchange", () => {
    route();
    window.scrollTo(0, 0);
  });

  function showAccounts(filter, sort) {
    state.filter = filter;
    state.query = $("q").value = "";
    if (sort) [state.sort, state.desc] = [sort, true];
    renderAccounts();
    location.hash = "accounts";
  }

  function pressed(group, match) {
    group.querySelectorAll("button").forEach((b) => b.setAttribute("aria-pressed", String(match(b))));
  }

  // ---------- Overview ----------
  function render() {
    renderOverview();
    renderAccounts();
    renderSettings();
    route();
  }

  function renderOverview() {
    const { users } = state;
    const since = Date.now() - state.days * DAY;
    const now = new Date();
    const hour = now.getHours();
    const items = attention();
    $("date").textContent = now.toLocaleDateString(undefined, { weekday: "long", day: "numeric", month: "long" });
    $("hello").textContent = hour < 5 || hour >= 18 ? "Good evening" : hour < 12 ? "Good morning" : "Good afternoon";
    $("status").textContent = items.length
      ? plural(items.length, "thing needs", "things need") + " your attention."
      : "Everything looks good.";
    pressed($("range"), (b) => +b.dataset.days === state.days);

    const me = users.find((u) => u.id === state.me);
    $("me").textContent = me ? me.email.slice(0, 2).toUpperCase() : "";
    $("me").setAttribute("aria-label", me ? "Your account, " + me.email : "Your account");

    const added = users.filter((u) => time(u.createdAt) >= since).length;
    const active = users.filter((u) => time(u.lastSync) >= since).length;
    const secured = users.filter((u) => u.totpEnabled).length;
    const total = users.reduce((sum, u) => sum + u.blobBytes, 0);
    const [amount, unit] = bytes(total);
    const stat = (name, tint, ink, label, value, small, note) =>
      h(
        "div",
        { class: "stat", style: `--tint:${tint};--ink:${ink}` },
        h("h3", null, icon(name), label),
        h("b", null, value, h("small", null, small)),
        h("p", null, note),
      );
    $("stats").replaceChildren(
      stat("users", "#dcf8ea", "#08734b", "Accounts", String(users.length), "", `${added} new in ${state.days} days`),
      stat(
        "refresh",
        "#e2ecfd",
        "#1f56b8",
        "Synced",
        percent(active, users.length) + "%",
        "",
        `${active} of ${users.length} in ${state.days} days`,
      ),
      stat(
        "shield",
        "#ece6fd",
        "#5b3cc4",
        "Two-factor",
        percent(secured, users.length) + "%",
        "",
        `${secured} of ${users.length} accounts`,
      ),
      stat(
        "database",
        "#fdefd3",
        "#8a5300",
        "Encrypted data",
        amount,
        unit,
        plural(users.filter((u) => u.blobBytes > 0).length, "snapshot"),
      ),
    );

    $("recent").replaceChildren(
      ...[...users]
        .sort((a, b) => time(b.createdAt) - time(a.createdAt))
        .slice(0, 5)
        .map((u) =>
          h(
            "tr",
            null,
            h("td", null, who(u)),
            h("td", null, emailPill(u)),
            h("td", null, totpPill(u)),
            h("td", null, dateOf(u.createdAt)),
            h("td", { class: "num" }, size(u.blobBytes)),
          ),
        ),
    );

    $("attention").replaceChildren(
      h(
        "div",
        { class: "card-h" },
        h("h2", null, "Needs attention"),
        items.length ? h("span", { class: "muted" }, String(items.length)) : null,
      ),
      ...(items.length
        ? items.map((it) =>
            h(
              "div",
              { class: "todo" },
              h("span", { class: "pill " + it.tone }, it.tag),
              h("p", null, it.text),
              h(
                "div",
                null,
                h("small", null, it.note),
                h("button", { class: "btn ghost sm", type: "button", onclick: it.run }, it.action),
              ),
            ),
          )
        : [h("p", { class: "fine" }, "Nothing right now.")]),
    );

    const top = users
      .filter((u) => u.blobBytes > 0)
      .sort((a, b) => b.blobBytes - a.blobBytes)
      .slice(0, 6);
    $("storage-note").textContent = top.length ? `${size(total)} across all accounts` : "Nobody has synced anything yet.";
    $("storage").replaceChildren(
      ...top.map((u) =>
        h(
          "li",
          { style: `--w:${(u.blobBytes / top[0].blobBytes) * 100}%` },
          h("span", { title: u.email }, u.email),
          h("b", null, size(u.blobBytes)),
        ),
      ),
    );
    $("storage-all").hidden = !top.length;
  }

  function attention() {
    const { users, settings } = state;
    const items = [];
    const openSettings = () => {
      location.hash = "settings";
    };
    const weak = users.filter((u) => u.isAdmin && !u.totpEnabled);
    if (weak.length) {
      items.push({
        tag: "Security",
        tone: "no",
        text: weak.length === 1 ? "An admin signs in without two-factor" : weak.length + " admins sign in without two-factor",
        note: weak.length === 1 ? weak[0].email : "Admins can delete any account",
        action: "Show",
        run: () => showAccounts("admins"),
      });
    }
    if (settings && settings.webSSHEnabled && settings.webSSHAllowPrivate) {
      items.push({
        tag: "Network",
        tone: "warn",
        text: "Web SSH can reach this server's private network",
        note: "Fine if you trust everyone",
        action: "Review",
        run: openSettings,
      });
    }
    if (settings && !settings.requireEmailVerification) {
      items.push({
        tag: "Sign-up",
        tone: "warn",
        text: "New accounts don't have to confirm their email",
        note: "Anyone can use any address",
        action: "Review",
        run: openSettings,
      });
    }
    const waiting = users.filter((u) => !u.emailVerified).length;
    if (waiting) {
      items.push({
        tag: "Accounts",
        tone: "admin",
        text: plural(waiting, "account hasn't", "accounts haven't") + " confirmed an email",
        note: "They can't sign in yet",
        action: "Show",
        run: () => showAccounts("unverified"),
      });
    }
    return items;
  }

  $("range").addEventListener("click", (e) => {
    const b = e.target.closest("button");
    if (!b) return;
    state.days = +b.dataset.days;
    renderOverview();
    drawChart();
  });
  $("storage-all").addEventListener("click", (e) => {
    e.preventDefault();
    showAccounts("all", "blobBytes");
  });

  // ---------- Chart ----------
  /** One point per day: how many of today's accounts existed at its end. */
  function series() {
    const start = new Date();
    start.setHours(0, 0, 0, 0);
    start.setDate(start.getDate() - state.days + 1);
    const joined = state.users.map((u) => time(u.createdAt));
    return Array.from({ length: state.days }, (_, i) => {
      const from = new Date(start),
        to = new Date(start);
      from.setDate(start.getDate() + i);
      to.setDate(start.getDate() + i + 1);
      return {
        date: from,
        total: joined.filter((t) => t < +to).length,
        added: joined.filter((t) => t >= +from && t < +to).length,
      };
    });
  }
  function niceMax(n) {
    if (n <= 4) return 4;
    const p = 10 ** Math.floor(Math.log10(n));
    return [1, 2, 4, 5, 8, 10].map((m) => m * p).find((m) => m >= n && m % 4 === 0) || Math.ceil(n / 4) * 4;
  }
  let point = -1;
  function drawChart() {
    const box = $("chart");
    const w = box.clientWidth,
      ht = box.clientHeight;
    if (!w || $("app").hidden) return;
    point = -1;
    const data = series();
    const max = niceMax(data[data.length - 1].total);
    const left = 12 + String(max).length * 8,
      right = 10,
      top = 10,
      bottom = 28;
    const x = (i) => left + (i / (data.length - 1)) * (w - left - right);
    const y = (v) => top + (1 - v / max) * (ht - top - bottom);
    const day = (d) => d.toLocaleDateString(undefined, { day: "numeric", month: "short" });

    const root = svg("svg", { viewBox: `0 0 ${w} ${ht}`, "aria-hidden": "true" });
    const fill = svg("linearGradient", { id: "area", x1: 0, y1: 0, x2: 0, y2: 1 });
    fill.append(
      svg("stop", { offset: 0, class: "area-top" }),
      svg("stop", { offset: 1, class: "area-end" }),
    );
    const defs = svg("defs");
    defs.append(fill);
    root.append(defs);
    for (let i = 0; i <= 4; i++) {
      const v = (max / 4) * i;
      root.append(
        svg("line", { class: "grid", x1: left, x2: w - right, y1: y(v), y2: y(v) }),
        svg("text", { x: left - 10, y: y(v) + 4, "text-anchor": "end" }, v),
      );
    }
    const ticks = Math.min(w < 480 ? 3 : 5, data.length);
    for (let t = 0; t < ticks; t++) {
      const i = Math.round((t / (ticks - 1)) * (data.length - 1));
      root.append(
        svg(
          "text",
          { x: x(i), y: ht - 6, "text-anchor": t === 0 ? "start" : t === ticks - 1 ? "end" : "middle" },
          day(data[i].date),
        ),
      );
    }
    const path = data.map((d, i) => `${i ? "L" : "M"}${x(i).toFixed(1)} ${y(d.total).toFixed(1)}`).join("");
    root.append(
      svg("path", { d: `${path}L${x(data.length - 1)} ${y(0)}L${left} ${y(0)}Z`, fill: "url(#area)" }),
      svg("path", { class: "line", d: path }),
    );
    const cross = svg("line", { class: "cross", y1: top, y2: y(0) });
    const dot = svg("circle", { class: "dot", r: 5 });
    const tip = h("div", { class: "tip", hidden: "" });
    box.replaceChildren(root, tip);

    const added = data.reduce((sum, d) => sum + d.added, 0);
    $("chart-note").textContent = `${plural(added, "new account")} in ${state.days} days`;
    box.setAttribute(
      "aria-label",
      `Accounts over the last ${state.days} days: from ${data[0].total} to ${data[data.length - 1].total}.`,
    );

    const show = (i) => {
      point = Math.max(0, Math.min(data.length - 1, i));
      const d = data[point],
        px = x(point);
      cross.setAttribute("x1", px);
      cross.setAttribute("x2", px);
      dot.setAttribute("cx", px);
      dot.setAttribute("cy", y(d.total));
      root.append(cross, dot);
      tip.replaceChildren(h("b", null, plural(d.total, "account")), day(d.date) + (d.added ? `, ${d.added} new` : ""));
      tip.hidden = false;
      const tw = tip.offsetWidth;
      tip.style.transform = `translate(${Math.max(0, Math.min(w - tw, px + 14 + tw > w ? px - tw - 14 : px + 14))}px, ${Math.max(0, Math.min(ht - 80, y(d.total) - 60))}px)`;
    };
    const hide = () => {
      cross.remove();
      dot.remove();
      tip.hidden = true;
      point = -1;
    };
    box.onpointermove = box.onpointerdown = (e) =>
      show(Math.round(((e.clientX - box.getBoundingClientRect().left - left) / (w - left - right)) * (data.length - 1)));
    box.onpointerleave = box.onblur = hide;
    box.onkeydown = (e) => {
      if (e.key !== "ArrowLeft" && e.key !== "ArrowRight") return;
      e.preventDefault();
      show(point < 0 ? data.length - 1 : point + (e.key === "ArrowLeft" ? -1 : 1));
    };
  }
  let chartWidth = 0;
  new ResizeObserver(([entry]) => {
    if (Math.abs(entry.contentRect.width - chartWidth) < 1) return;
    chartWidth = entry.contentRect.width;
    drawChart();
  }).observe($("chart"));

  // ---------- Accounts ----------
  const FILTERS = {
    all: () => true,
    admins: (u) => u.isAdmin,
    unverified: (u) => !u.emailVerified,
    no2fa: (u) => !u.totpEnabled,
  };
  const who = (u) =>
    h(
      "div",
      { class: "who" },
      avatar(u),
      h(
        "div",
        null,
        h("b", { title: u.email }, u.email),
        h("small", null, [u.isAdmin ? "Admin" : "Member", u.id === state.me ? "you" : ""].filter(Boolean).join(", ")),
      ),
    );
  const emailPill = (u) =>
    h("span", { class: "pill " + (u.emailVerified ? "ok" : "warn") }, u.emailVerified ? "Confirmed" : "Unconfirmed");
  const totpPill = (u) =>
    h("span", { class: "pill " + (u.totpEnabled ? "ok" : u.isAdmin ? "no" : "") }, u.totpEnabled ? "On" : "Off");

  document.querySelectorAll("th[data-sort]").forEach((th) => {
    const button = h("button", { type: "button" }, th.textContent);
    button.addEventListener("click", () => {
      const key = th.dataset.sort;
      [state.sort, state.desc] = [key, state.sort === key ? !state.desc : key !== "email"];
      renderAccounts();
    });
    th.replaceChildren(button);
  });

  function renderAccounts() {
    const q = state.query.trim().toLowerCase();
    const list = state.users.filter((u) => FILTERS[state.filter](u) && u.email.toLowerCase().includes(q));
    const key = state.sort;
    list.sort((a, b) => (a[key] < b[key] ? -1 : a[key] > b[key] ? 1 : 0) * (state.desc ? -1 : 1));
    pressed($("filter"), (b) => b.dataset.f === state.filter);
    document.querySelectorAll("th[data-sort]").forEach((th) => {
      if (th.dataset.sort === key) th.setAttribute("aria-sort", state.desc ? "descending" : "ascending");
      else th.removeAttribute("aria-sort");
    });
    $("rows").replaceChildren(
      ...list.map((u) =>
        h(
          "tr",
          null,
          h("td", null, who(u)),
          h("td", null, emailPill(u)),
          h("td", null, totpPill(u)),
          h("td", { class: "num" }, String(u.sessions)),
          h("td", null, ago(u.lastSync)),
          h("td", null, dateOf(u.createdAt)),
          h("td", { class: "num" }, size(u.blobBytes)),
          h(
            "td",
            null,
            h(
              "div",
              { class: "acts" },
              h(
                "button",
                { class: "btn ghost sm", type: "button", onclick: () => setRole(u) },
                u.isAdmin ? "Remove admin" : "Make admin",
              ),
              h("button", { class: "btn ghost sm del", type: "button", onclick: () => deleteUser(u) }, "Delete"),
            ),
          ),
        ),
      ),
    );
    $("empty").hidden = list.length > 0;
    $("count").textContent = `Showing ${list.length} of ${plural(state.users.length, "account")}`;
  }
  $("filter").addEventListener("click", (e) => {
    const b = e.target.closest("button");
    if (!b) return;
    state.filter = b.dataset.f;
    renderAccounts();
  });
  $("clear").addEventListener("click", () => showAccounts("all"));
  $("q").addEventListener("input", () => {
    state.query = $("q").value;
    renderAccounts();
    if (state.query && location.hash !== "#accounts") location.hash = "accounts";
  });

  /** Asks before doing something that is hard to undo. */
  function confirmed(title, text, action, danger) {
    const dialog = $("confirm");
    $("c-title").textContent = title;
    $("c-text").textContent = text;
    $("c-ok").textContent = action;
    $("c-ok").className = "btn " + (danger ? "danger" : "primary");
    dialog.returnValue = "";
    dialog.showModal();
    return new Promise((done) => dialog.addEventListener("close", () => done(dialog.returnValue === "ok"), { once: true }));
  }
  async function deleteUser(u) {
    const self = u.id === state.me;
    if (
      !(await confirmed(
        self ? "Delete your own account?" : "Delete this account?",
        `${u.email} and all its synced data will be removed from this server. This can't be undone.`,
        "Delete account",
        true,
      ))
    )
      return;
    const { ok, json } = await api("/api/admin/users/delete", { id: u.id });
    if (!ok) return toast(json.error || "Couldn't delete the account.", true);
    if (self) {
      sessionStorage.removeItem("token");
      return gate("login", "Your account was deleted.", true);
    }
    if (await reload()) toast("Account deleted");
  }
  async function setRole(u) {
    const make = !u.isAdmin;
    if (
      !(await confirmed(
        make ? "Make this account an admin?" : "Remove admin access?",
        make
          ? `${u.email} will be able to delete accounts and change server settings.`
          : `${u.email} will no longer be able to open this page.`,
        make ? "Make admin" : "Remove admin",
      ))
    )
      return;
    const { ok, json } = await api("/api/admin/users/role", { id: u.id, isAdmin: make });
    if (!ok) return toast(json.error || "Couldn't change the role.", true);
    if (await reload()) toast(make ? "Admin access given" : "Admin access removed");
  }

  // ---------- Settings ----------
  const SETTINGS = {
    "req-verify": "requireEmailVerification",
    "web-ssh": "webSSHEnabled",
    "web-ssh-private": "webSSHAllowPrivate",
  };
  function renderSettings() {
    for (const [id, key] of Object.entries(SETTINGS)) {
      $(id).disabled = !state.settings;
      $(id).checked = !!(state.settings && state.settings[key]);
    }
    const s = state.stats;
    const rows = [
      ["Uptime", s.uptime || "—"],
      ["Accounts", state.users.length],
      ["Team workspaces", state.workspaces],
      ["Encrypted data", size(state.users.reduce((n, u) => n + u.blobBytes, 0))],
      ["Address", location.host],
    ];
    $("server").replaceChildren(...rows.map(([k, v]) => h("div", null, h("dt", null, k), h("dd", null, String(v)))));
  }
  for (const [id, key] of Object.entries(SETTINGS)) {
    $(id).addEventListener("change", async () => {
      $(id).disabled = true;
      const { ok, json } = await api("/api/admin/settings", { [key]: $(id).checked });
      if (ok) state.settings = json;
      renderSettings();
      renderOverview();
      toast(ok ? "Saved" : json.error || "Couldn't save the setting.", !ok);
    });
  }

  start();
})();
