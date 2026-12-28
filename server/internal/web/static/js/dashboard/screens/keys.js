import { b64ToBytes, bytesToB64, generateSshKey, isEncryptedPrivateKey, publicKeyFromPrivate } from "../crypto.js";
import { h, icon, uuid } from "../dom.js";
import * as store from "../store.js";
import {
  button, confirmDialog, copyToClipboard, emptyState, iconButton, noResults, openDialog, openPanel, panelHeader, panelLayout,
  segmented, snackbar, switchTile, textField,
} from "../ui.js";
import {
  gap, listBox, listRow, moreButton, moreOptions, multiSelect, openMenu, page, plural, replaceKeepingScroll, searchBox, step,
  tile, trackHover,
} from "./common.js";

const KEY_TYPES = [
  { value: "ED25519", label: "ED25519", info: "The best choice for almost every server." },
  { value: "ECDSA", label: "ECDSA", info: "For servers that do not accept ED25519." },
  { value: "RSA", label: "RSA", info: "For old servers and network devices." },
  { value: "ML-DSA", label: "ML-DSA", info: "Safe against quantum computers. Only very new servers accept it." },
];

const CIPHERS = [
  { value: "aes256-ctr", label: "AES-256" },
  { value: "aes128-ctr", label: "AES-128" },
  { value: "3des-cbc", label: "3DES" },
  { value: "des-cbc", label: "DES" },
];

// "ssh-ed25519 AAAA..." -> ED25519
function keyType(identity) {
  const type = (identity.publicKey || "").trim().split(/\s+/)[0];
  if (type.includes("ed25519")) return "ED25519";
  if (type.startsWith("ecdsa")) return "ECDSA";
  if (type.includes("rsa")) return "RSA";
  return type ? type.toUpperCase() : "";
}

async function fingerprintOf(publicKey) {
  const body = (publicKey || "").trim().split(/\s+/)[1];
  if (!body) return "";
  try {
    const hash = await crypto.subtle.digest("SHA-256", b64ToBytes(body));
    return "SHA256:" + bytesToB64(new Uint8Array(hash)).replace(/=+$/, "");
  } catch {
    return "";
  }
}

export function createKeysScreen(app) {
  let query = "";
  let panel = null;
  const details = new Map(); // what has to be worked out from a key: is it locked, and its fingerprint

  const search = searchBox("Search keys", (value) => {
    query = value;
    render();
  });
  const view = page({
    title: "Keys",
    sub: "Sign in without typing a password. Private keys are always encrypted.",
    actions: [
      button({ variant: "outlined", icon: "upload-file", iconSize: 17, label: "Add a key", onClick: () => openKeyForm(null) }),
      button({ icon: "add", iconSize: 18, label: "Create key", onClick: openGenerator }),
    ],
    tools: search.el,
  });
  const hover = trackHover(view.scroll);
  const select = multiSelect(view, app, {
    isMarked: (key) => panel?.targetId === key,
    actions: () => [{ icon: "delete-outline", label: "Delete", danger: true, onClick: deleteSelection }],
  });

  async function readKeys() {
    let changed = false;
    for (const identity of store.data().identities) {
      const known = details.get(identity.id);
      if (known && known.pem === identity.encryptedKeyPem && known.publicKey === identity.publicKey) continue;
      const pem = await store.vault.decrypt(identity.encryptedKeyPem);
      details.set(identity.id, {
        pem: identity.encryptedKeyPem,
        publicKey: identity.publicKey,
        locked: pem ? isEncryptedPrivateKey(pem) : false,
        fingerprint: await fingerprintOf(identity.publicKey),
      });
      changed = true;
    }
    if (changed) render();
  }

  function render() {
    const { identities, hosts, groups } = store.data();
    const q = query.trim().toLowerCase();
    const filtered = identities.filter((i) => !q || [i.name, i.comment, i.publicKey, details.get(i.id)?.fingerprint].some((v) => (v || "").toLowerCase().includes(q)));

    let nodes;
    if (identities.length === 0) {
      nodes = [
        emptyState({
          icon: "vpn-key-outlined",
          title: "No keys yet",
          message: "Create a new key, or add one you already have.",
          action: button({ icon: "add", iconSize: 18, label: "Create key", onClick: openGenerator }),
        }),
      ];
    } else if (filtered.length === 0) {
      nodes = [noResults("Nothing matches your search")];
    } else {
      nodes = [listBox(filtered.map((identity) => keyRow(identity, hosts, groups)), "keys-list")];
    }
    replaceKeepingScroll(view, nodes);
    select.redrawn(filtered.map((i) => i.id));
  }

  function keyRow(identity, hosts, groups) {
    const { locked, fingerprint } = details.get(identity.id) ?? {};
    const sharedBy = new Set(groups.filter((group) => group.keyId === identity.id).map((group) => group.id));
    const used = hosts.filter((host) => host.keyId === identity.id || (!host.authType && sharedBy.has(host.groupId))).length;
    const open = (at) =>
      openMenu(at, [
        { icon: "edit-outlined", label: "Edit", onSelect: () => openKeyForm(identity) },
        identity.publicKey && { icon: "content-copy-outlined", label: "Copy public key", onSelect: () => copyPublic(identity) },
        { icon: "lock-outline", label: "Set passphrase", onSelect: () => setPassphrase(identity) },
        select.menuItem(identity.id),
        "divider",
        { icon: "delete-outline", label: "Delete", danger: true, onSelect: () => deleteKey(identity) },
      ]);
    const copy = iconButton({ icon: "content-copy-outlined", size: 17, tooltip: "Copy public key", disabled: !identity.publicKey, onClick: () => copyPublic(identity) });
    copy.addEventListener("click", (event) => event.stopPropagation());
    return listRow({
      key: identity.id,
      tile: tile("vpn-key-outlined", null, true),
      title: identity.name,
      extras: locked && h("span", { class: "key-lock", "data-tip": "Protected with a passphrase" }, icon("lock-outline", 14)),
      sub: [keyType(identity), identity.comment].filter(Boolean).join(", "),
      cells: [h("span", { class: "mono ellipsis", text: fingerprint ?? "" }), h("span", { text: used ? `Used by ${plural(used, "host")}` : "Not used" })],
      actions: [copy, moreButton(identity.name, open)],
      onClick: select.click(identity.id, () => openKeyForm(identity)),
      onMenu: open,
    });
  }

  const copyPublic = (identity) => copyToClipboard(identity.publicKey, "Public key copied");

  async function setPassphrase(identity) {
    const field = textField({ label: "Passphrase", type: "password", autofocus: true });
    const confirmed = await openDialog({
      title: "Set passphrase",
      content: field.el,
      actions: [
        { label: "Cancel", value: false },
        { label: "Save", variant: "filled", value: true },
      ],
    });
    if (!confirmed) return;
    const passphrase = field.value;
    app.save(async (d) => {
      const row = d.identities.find((i) => i.id === identity.id);
      if (row) row.encryptedPassphrase = await store.vault.encrypt(passphrase, d);
    });
  }

  async function deleteKey(identity) {
    const confirmed = await confirmDialog({ title: "Delete key?", message: `Delete "${identity.name}"? Hosts that use it will ask for another way to sign in.` });
    if (!confirmed) return;
    await app.save((d) => {
      d.identities = d.identities.filter((i) => i.id !== identity.id);
    });
  }

  async function deleteSelection() {
    const ids = [...select.picked];
    if (ids.length === 0) return;
    const confirmed = await confirmDialog({ title: "Delete keys?", message: `Delete ${plural(ids.length, "key")}? This cannot be undone.` });
    if (!confirmed) return;
    await app.save((d) => {
      d.identities = d.identities.filter((i) => !ids.includes(i.id));
    });
  }

  function openEditor(targetId, build) {
    panel?.close();
    panel = openPanel(view.el, {
      build,
      onClose: () => {
        panel = null;
        select.sync();
      },
    });
    panel.targetId = targetId;
    select.sync();
  }

  function openKeyForm(identity) {
    openEditor(identity?.id ?? null, (p) => keyForm(app, p, identity, () => deleteKey(identity)));
  }

  function openGenerator() {
    openEditor(null, (p) => generateForm(app, p, (id) => openKeyForm(store.data().identities.find((i) => i.id === id))));
  }

  return {
    el: view.el,
    update() {
      render();
      readKeys();
      if (panel?.targetId && !store.data().identities.some((i) => i.id === panel.targetId)) {
        panel.close();
      }
    },
    show() {
      select.show();
      render();
      readKeys();
    },
    hide: select.hide,
    editHovered() {
      const identity = store.data().identities.find((i) => i.id === hover.key);
      if (identity) openKeyForm(identity);
      return Boolean(identity);
    },
  };
}

function keyForm(app, panel, identity, onDelete) {
  const editing = Boolean(identity);
  const id = identity?.id ?? uuid();

  const label = textField({ label: "Name", hint: "Work laptop", value: identity?.name, autofocus: !editing });
  const privateKey = textField({
    label: "Private key",
    hint: "-----BEGIN OPENSSH PRIVATE KEY-----",
    multiline: true,
    rows: 8,
    mono: true,
    onInput: () => privateKey.setError(null),
  });
  const publicKey = textField({ label: "Public key", optional: true, hint: "ssh-ed25519 AAAA...", multiline: true, rows: 4, mono: true, value: identity?.publicKey });
  const certificate = textField({ label: "Certificate", optional: true, multiline: true, rows: 4, mono: true, value: identity?.certificate });
  const passphrase = textField({
    label: "Passphrase",
    optional: true,
    hint: identity?.encryptedPassphrase != null ? "Saved. Type here to replace it" : "",
    reveal: "passphrase",
    helper: "Only if the private key is protected with one",
  });

  const loadText = (text) => {
    privateKey.value = text;
    privateKey.setError(null);
    if (!publicKey.value.trim()) publicKey.value = publicKeyFromPrivate(text) ?? "";
  };
  const readFile = (file) => {
    file.text().then(loadText, (err) => snackbar(`Could not read file: ${err.message}`));
  };

  const fileInput = h("input", { type: "file", hidden: true });
  fileInput.addEventListener("change", () => {
    if (fileInput.files[0]) readFile(fileInput.files[0]);
    fileInput.value = "";
  });

  const drop = h(
    "button",
    { type: "button", class: "drop-area", onClick: () => fileInput.click() },
    icon("upload-file", 22),
    h("b", { text: "Choose a key file" }),
    h("span", { text: "or drop it here" }),
  );
  drop.addEventListener("dragover", (event) => {
    event.preventDefault();
    drop.classList.add("is-dragging");
  });
  drop.addEventListener("dragleave", () => drop.classList.remove("is-dragging"));
  drop.addEventListener("drop", (event) => {
    event.preventDefault();
    drop.classList.remove("is-dragging");
    const file = event.dataTransfer.files[0];
    if (file) readFile(file);
  });

  const saveButton = button({ label: "Save key", block: true, disabled: editing, onClick: save });
  if (editing) {
    store.vault.decrypt(identity.encryptedKeyPem).then((pem) => {
      if (pem != null) privateKey.value = pem;
      saveButton.disabled = false;
    });
  }

  async function save() {
    const pem = privateKey.value.trim();
    if (!pem) {
      privateKey.setError("Paste a private key or choose a file");
      return;
    }
    const secret = passphrase.value;
    const ok = await app.save(async (d) => {
      const existing = d.identities.find((i) => i.id === id);
      const fields = {
        id,
        name: label.value.trim() || "SSH key",
        encryptedKeyPem: await store.vault.encrypt(pem, d),
        publicKey: publicKey.value.trim(),
        certificate: certificate.value.trim(),
      };
      if (secret) fields.encryptedPassphrase = await store.vault.encrypt(secret, d);
      else if (existing?.encryptedPassphrase == null) fields.encryptedPassphrase = null;
      if (existing) Object.assign(existing, fields);
      else d.identities.push({ comment: "", createdAt: new Date().toISOString(), workspaceId: null, ...fields });
    });
    if (ok) panel.close();
  }

  const extra = [publicKey.el, gap(12), certificate.el];
  return panelLayout({
    header: panelHeader({
      tile: tile("vpn-key-outlined"),
      title: editing ? identity.name : "Add a key",
      subtitle: editing ? [keyType(identity), identity.comment].filter(Boolean).join(", ") || "SSH key" : "A key you already have",
      onClose: () => panel.close(),
    }),
    children: [
      h("section", { class: "step" }, label.el, gap(12), !editing && [drop, gap(12)], privateKey.el, gap(12), passphrase.el, fileInput),
      editing ? h("section", { class: "step" }, extra, gap(12), drop) : moreOptions("Public key, certificate", extra),
    ],
    footer: [
      editing
        ? button({ danger: true, icon: "delete-outline", iconSize: 18, tooltip: "Delete key", className: "btn-square", onClick: onDelete })
        : button({ variant: "outlined", label: "Cancel", onClick: () => panel.close() }),
      saveButton,
    ],
  });
}

function generateForm(app, panel, onGenerated) {
  let type = "ED25519";
  let curve = 521;
  let rsaBits = 4096;
  let cipher = "aes256-ctr";
  let generating = false;

  const label = textField({ label: "Name", optional: true, hint: "Work laptop", autofocus: true });
  const rounds = textField({ label: "Rounds", helper: "More rounds make a passphrase harder to guess, but slower to check", value: "100", inputMode: "numeric", onInput: () => rounds.setError(null) });
  const passphrase = textField({ label: "Passphrase", optional: true, hint: "Leave empty for no passphrase", reveal: "passphrase" });
  const savePassphrase = switchTile({
    title: "Save passphrase",
    subtitle: "So you are not asked for it when connecting",
    checked: true,
  });

  const infoText = h("p", { class: "note" });
  const options = h("div", { class: "stack" });
  const choice = (label, control) => h("div", { class: "field" }, h("span", { class: "tf-label", text: label }), control.el);
  const sizes = (label, values, value, onChange) => choice(label, segmented({ options: values.map((v) => ({ value: v, label: String(v) })), value, onChange }));

  const renderType = () => {
    infoText.textContent = KEY_TYPES.find((t) => t.value === type).info;
    if (type === "ED25519") {
      options.replaceChildren(rounds.el);
    } else if (type === "ECDSA") {
      options.replaceChildren(sizes("Size", [521, 384, 256], curve, (v) => (curve = v)));
    } else if (type === "RSA") {
      options.replaceChildren(sizes("Size", [4096, 2048, 1024], rsaBits, (v) => (rsaBits = v)));
    } else {
      options.replaceChildren(sizes("Strength", [87, 65, 44], 87));
    }
  };
  renderType();

  const typeControl = segmented({
    options: KEY_TYPES,
    value: type,
    onChange: (value) => {
      type = value;
      renderType();
    },
  });

  const generateButton = button({ label: "Create key", block: true, onClick: generate });

  async function generate() {
    if (generating) return;
    if (type === "ED25519") {
      const n = parseInt(rounds.value.trim(), 10);
      if (!(n >= 1)) {
        rounds.setError("Enter a valid round count");
        return;
      }
    }
    if (type === "ML-DSA") {
      snackbar("ML-DSA keys require OpenSSH 9.9 or newer, which the browser can't run. Generate them in the Connexia app.");
      return;
    }
    if (passphrase.value) {
      snackbar("Passphrase-protected keys are generated by ssh-keygen in the Connexia app. Leave the passphrase empty to generate the key here.");
      return;
    }

    generating = true;
    generateButton.disabled = true;
    generateButton.replaceChildren(h("div", { class: "spinner is-small" }), h("span", { class: "btn-label", text: "Creating" }));
    try {
      const comment = label.value.trim() || "connexia";
      const generated = await generateSshKey({ type, bits: type === "ECDSA" ? curve : rsaBits, comment });
      const id = uuid();
      const ok = await app.save(async (d) => {
        d.identities.push({
          id,
          name: label.value.trim() || `${type} key`,
          encryptedKeyPem: await store.vault.encrypt(generated.privatePem, d),
          encryptedPassphrase: null,
          comment: `${type} (generated)`,
          publicKey: generated.publicKey,
          certificate: "",
          createdAt: new Date().toISOString(),
          workspaceId: null,
        });
      });
      if (ok) onGenerated(id);
    } catch (err) {
      snackbar(err.name === "NotSupportedError" ? `This browser can't generate ${type} keys.` : `Could not generate key: ${err.message}`);
    } finally {
      generating = false;
      generateButton.disabled = false;
      generateButton.replaceChildren(h("span", { class: "btn-label", text: "Create key" }));
    }
  }

  return panelLayout({
    header: panelHeader({ tile: tile("vpn-key-outlined"), title: "Create key", subtitle: "Made in your browser and saved encrypted", onClose: () => panel.close() }),
    children: [
      step(1, "Key", [label.el, gap(12), typeControl.el, gap(8), infoText]),
      step(2, "Protection", [passphrase.el, gap(14), savePassphrase.el]),
      moreOptions("Size, encryption", [options, gap(12), choice("Encryption", segmented({ options: CIPHERS, value: cipher, onChange: (v) => (cipher = v) }))]),
    ],
    footer: [button({ variant: "outlined", label: "Cancel", onClick: () => panel.close() }), generateButton],
  });
}
