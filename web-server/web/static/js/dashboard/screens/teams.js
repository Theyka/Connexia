import { api } from "../api.js";
import { ago, fmt, h, icon } from "../dom.js";
import { button, confirmDialog, emptyState, iconButton, showMenu, snackbar } from "../ui.js";
import { heading, page, plural, tile } from "./common.js";

const ROLES = { owner: "Owner", admin: "Admin", member: "Member" };

function roleChip(role) {
  return h("span", { class: ["pill", role === "owner" && "is-ok"], text: ROLES[role] ?? role });
}

export function createTeamsScreen(app) {
  let workspaces = [];
  let loading = false;
  let error = null;
  const expanded = new Set();
  const details = new Map();

  const view = page({ title: "Teams", sub: "Shared hosts, keys and snippets, encrypted end to end" });

  async function refresh() {
    loading = true;
    render();
    try {
      const result = await api.get("/api/workspaces");
      workspaces = (result.workspaces || []).sort((a, b) => a.name.localeCompare(b.name));
      error = null;
    } catch (err) {
      error = err.message;
    }
    loading = false;
    render();
    for (const id of expanded) loadDetail(id);
  }

  async function loadDetail(id) {
    details.set(id, { loading: true });
    render();
    try {
      const [detail, audit] = await Promise.all([api.get(`/api/workspaces/${id}`), api.get(`/api/workspaces/${id}/audit`)]);
      details.set(id, { detail, audit: audit.events || [] });
    } catch (err) {
      details.set(id, { error: err.message });
    }
    render();
  }

  function render() {
    const top = view.scroll.scrollTop;
    let nodes;
    if (workspaces.length === 0 && loading) {
      nodes = [h("div", { class: "loading" }, h("div", { class: "spinner" }))];
    } else if (workspaces.length === 0 && !error) {
      nodes = [
        emptyState({
          icon: "groups-outlined",
          title: "No teams yet",
          message: "Create a workspace in the Connexia app and invite people there. Once you are in one, you can manage its members here.",
        }),
      ];
    } else {
      nodes = [
        error && h("div", { class: "banner is-bad" }, icon("error-outline", 18), h("span", { text: error })),
        h("div", { class: "teams" }, workspaces.map(workspaceCard)),
        h("p", { class: "note teams-note", text: "New workspaces, invitations and key changes are made in the Connexia app, because the keys are exchanged between the members' own devices." }),
      ].filter(Boolean);
    }
    view.list.replaceChildren(...nodes);
    view.scroll.scrollTop = top;
  }

  function workspaceCard(summary) {
    const open = expanded.has(summary.id);
    const header = h(
      "button",
      {
        type: "button",
        class: "team-head",
        "aria-expanded": String(open),
        onClick: () => {
          if (open) {
            expanded.delete(summary.id);
            render();
          } else {
            expanded.add(summary.id);
            loadDetail(summary.id);
          }
        },
      },
      tile("groups-outlined"),
      h(
        "span",
        { class: "card-text" },
        h("b", { text: summary.name }),
        h("small", { text: `${plural(summary.memberCount, "member")}, created ${summary.createdAt ? fmt.day(summary.createdAt) : "recently"}` }),
      ),
      roleChip(summary.role),
      icon("keyboard-arrow-down", 20, "team-chevron"),
    );
    return h("article", { class: "team-card on-card" }, header, open && workspaceDetail(summary.id));
  }

  function workspaceDetail(id) {
    const state = details.get(id);
    if (!state || state.loading) return h("div", { class: "team-body loading" }, h("div", { class: "spinner" }));
    if (state.error) return h("div", { class: "team-body note is-bad", text: state.error });

    const { detail, audit } = state;
    return h(
      "div",
      { class: "team-body" },
      h(
        "section",
        {},
        heading("Members", detail.members.length),
        detail.members.map((member) => memberRow(detail, member)),
        detail.myRole === "owner" &&
          button({ danger: true, size: "small", icon: "delete-outline", label: "Delete workspace", className: "team-delete", onClick: () => deleteWorkspace(detail) }),
      ),
      h(
        "section",
        {},
        heading("Activity"),
        audit.length === 0 ? h("p", { class: "note", text: "Nothing yet." }) : audit.slice(0, 50).map(auditRow),
        audit.length > 50 && h("p", { class: "note", text: "Only the 50 newest entries are shown." }),
      ),
    );
  }

  function memberRow(detail, member) {
    const canManage = detail.myRole === "owner" || (detail.myRole === "admin" && member.role !== "owner");
    const menuButton =
      canManage && member.role !== "owner"
        ? iconButton({
            icon: "more-horiz",
            size: 18,
            onClick: (event) =>
              showMenu({
                anchor: event.currentTarget,
                items: [
                  member.role !== "admin" && { icon: "admin-panel-settings-outlined", label: "Make admin", onSelect: () => setRole(detail, member, "admin") },
                  member.role !== "member" && { icon: "person-outline", label: "Make member", onSelect: () => setRole(detail, member, "member") },
                  "divider",
                  { icon: "person-remove-outlined", label: "Remove", danger: true, onSelect: () => removeMember(detail, member) },
                ],
              }),
          })
        : null;
    menuButton?.setAttribute("aria-label", "More for " + member.email);
    return h(
      "div",
      { class: "member-row" },
      h("span", { class: "avatar", text: member.email ? member.email[0].toUpperCase() : "?" }),
      h(
        "span",
        { class: "card-text" },
        h("b", { text: member.email }),
        h("small", { text: `Joined ${member.joinedAt ? fmt.day(member.joinedAt) : "recently"}` }),
      ),
      roleChip(member.role),
      menuButton,
    );
  }

  function auditRow(event) {
    return h(
      "div",
      { class: "audit-row", "data-tip": `${fmt.second(event.createdAt)}\n${event.ip}`, "data-tip-wait": "600" },
      h("span", { class: "audit-text" }, h("b", { text: event.actorEmail || event.actorId }), ` ${event.action}`, event.target && ` ${event.target}`, event.revision > 0 && ` (version ${event.revision})`),
      h("span", { class: "audit-time", text: ago(event.createdAt) }),
    );
  }

  async function setRole(detail, member, role) {
    try {
      await api.patch(`/api/workspaces/${detail.id}/members/${member.userId}`, { role });
    } catch (err) {
      snackbar(err.message);
    }
    loadDetail(detail.id);
  }

  async function removeMember(detail, member) {
    try {
      await api.delete(`/api/workspaces/${detail.id}/members/${member.userId}`);
    } catch (err) {
      snackbar(err.message);
    }
    refresh();
  }

  async function deleteWorkspace(detail) {
    const confirmed = await confirmDialog({
      title: "Delete workspace?",
      message: "This permanently deletes the workspace and its encrypted snapshot. Members will lose access immediately.",
    });
    if (!confirmed) return;
    try {
      await api.delete(`/api/workspaces/${detail.id}`);
      expanded.delete(detail.id);
    } catch (err) {
      error = err.message;
    }
    refresh();
  }

  return { el: view.el, show: refresh };
}
