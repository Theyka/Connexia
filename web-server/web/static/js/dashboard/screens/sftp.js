import { ago, fmt, h, icon, osIconName, toDate } from "../dom.js";
import { askAnswers, autoAcceptHostKeys, checkHostKey, detectOs, markConnected, openClient, promptCredentials, resolveAuth, trustHostKey } from "../ssh/client.js";
import * as store from "../store.js";
import { button, checkbox, confirmDialog, copyToClipboard, emptyState, iconButton, noResults, openDialog, textField } from "../ui.js";
import { colorFromInt, filterChips, listBox, listRow, moreButton, openMenu, plural, searchBox, tile } from "./common.js";

const MAX_RUNNING = 3;
const DRAG_TYPE = "application/x-connexia-sftp";
const canOpenFolders = typeof window.showDirectoryPicker === "function";

const FILE_ICONS = {
  sh: "terminal", bash: "terminal",
  zip: "archive-outlined", tar: "archive-outlined", gz: "archive-outlined", bz2: "archive-outlined",
  png: "image-outlined", jpg: "image-outlined", jpeg: "image-outlined", gif: "image-outlined", svg: "image-outlined",
  md: "description-outlined", txt: "description-outlined", log: "description-outlined",
};

function fileIcon(name) {
  const dot = name.lastIndexOf(".");
  return (dot > 0 && FILE_ICONS[name.slice(dot + 1).toLowerCase()]) || "insert-drive-file-outlined";
}

function formatSize(bytes) {
  if (bytes == null || bytes < 0) return "";
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  if (bytes < 1024 * 1024 * 1024) return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

function normalizePath(path) {
  const parts = [];
  for (const part of path.split("/")) {
    if (!part || part === ".") continue;
    if (part === "..") parts.pop();
    else parts.push(part);
  }
  return "/" + parts.join("/");
}

const joinPath = (dir, name) => (dir === "/" ? "/" + name : `${dir}/${name}`);
const parentPath = (path) => normalizePath(path.slice(0, path.lastIndexOf("/")) || "/");
const colorOf = (host) => colorFromInt(host.color ?? store.data().groups.find((group) => group.id === host.groupId)?.color);
const byName = (a, b) => (a.isDir !== b.isDir ? (a.isDir ? -1 : 1) : a.name.toLowerCase().localeCompare(b.name.toLowerCase()));

function remoteState(name) {
  return {
    name,
    host: null,
    handle: null,
    sftp: null,
    connecting: false,
    error: null,
    path: "/",
    items: [],
    loading: false,
    listError: null,
    picker: null,
    picked: new Set(),
    scroller: h("div", { class: "files-list" }),
    resetScroll: false,
  };
}

export function createSftpScreen(app) {
  const right = remoteState("right");
  const leftRemote = remoteState("leftRemote");
  const left = { isRemote: false, picker: false };
  const local = { stack: [], items: [], loading: false, error: null, picked: new Set(), scroller: h("div", { class: "files-list" }), resetScroll: false };
  const transfers = [];
  const errors = [];
  let dragging = null;

  const leftRoot = h("section", { class: "pane", "aria-label": "Your files" });
  const rightRoot = h("section", { class: "pane", "aria-label": "Files on the host" });
  const transfersBox = h("section", { class: "transfers on-card", "aria-label": "Transfers" });
  const errorStack = h("div", { class: "files-errors" });
  // A phone shows one side at a time.
  const sides = filterChips({
    value: "right",
    options: [
      { value: "right", label: "Host" },
      { value: "left", label: "This device" },
    ],
    onChange: (value) => (files.dataset.side = value),
  });
  const files = h("div", { class: "files", dataset: { side: "right" } }, h("div", { class: "files-sides" }, sides.el), h("div", { class: "panes" }, leftRoot, rightRoot), transfersBox);
  const el = h("section", { class: "screen" }, files, errorStack);

  function showError(message) {
    const existing = errors.find((entry) => entry.message === message);
    if (existing) clearTimeout(existing.timer);
    const entry = existing ?? { message };
    if (!existing) errors.push(entry);
    entry.timer = setTimeout(() => dismissError(entry), 6000);
    renderErrors();
  }

  function dismissError(entry) {
    clearTimeout(entry.timer);
    const index = errors.indexOf(entry);
    if (index >= 0) errors.splice(index, 1);
    renderErrors();
  }

  function renderErrors() {
    errorStack.replaceChildren(
      ...errors.map((entry) =>
        h(
          "div",
          { class: "banner is-bad", role: "alert" },
          icon("error-outline", 17),
          h("span", { text: entry.message }),
          iconButton({ icon: "close", size: 16, tooltip: "Close", onClick: () => dismissError(entry) }),
        ),
      ),
    );
  }

  // ---------- Transfers ----------

  const isWorking = (task) => task.state === "waiting" || task.state === "active";

  // Waits its turn, then calls run(task). A few run at the same time.
  function addTransfer({ name, to, download, total = 0, run }) {
    const task = { name, to, download, total, run, sent: 0, state: "waiting", canceled: false, cancel: null, error: null, startedAt: 0, lastTick: 0, el: null };
    transfers.push(task);
    renderTransfers();
    startNext();
  }

  async function startNext() {
    if (transfers.filter((task) => task.state === "active").length >= MAX_RUNNING) return;
    const task = transfers.find((entry) => entry.state === "waiting");
    if (!task) return;
    Object.assign(task, { state: "active", startedAt: Date.now(), sent: 0, error: null });
    renderTransfers();
    startNext();
    let ended;
    task.ended = new Promise((resolve) => (ended = resolve));
    try {
      await task.run(task);
      if (task.state === "active") Object.assign(task, { state: "done", sent: task.total || task.sent });
    } catch (err) {
      if (task.state === "active") Object.assign(task, { state: "failed", error: err?.message || String(err) });
    }
    task.cancel = null;
    ended();
    renderTransfers();
    startNext();
  }

  function updateTransfer(task, bytes) {
    task.sent = bytes;
    const now = Date.now();
    if (now - task.lastTick < 200) return;
    task.lastTick = now;
    syncTransfer(task);
  }

  function cancelTransfer(task) {
    if (!isWorking(task)) return;
    task.state = "canceled";
    task.canceled = true;
    task.cancel?.();
    renderTransfers();
    startNext();
  }

  async function retryTransfer(task) {
    await task.ended; // a canceled transfer may still be removing its unfinished file
    if (isWorking(task)) return;
    Object.assign(task, { state: "waiting", canceled: false, sent: 0, error: null });
    renderTransfers();
    startNext();
  }

  function removeTransfers(which) {
    for (const task of transfers.filter(which)) transfers.splice(transfers.indexOf(task), 1);
    renderTransfers();
  }

  function transferText(task) {
    const total = task.total > 0 ? formatSize(task.total) : "";
    if (task.state === "waiting") return ["Waiting", total];
    if (task.state === "done") return ["Done", total];
    if (task.state === "canceled") return ["Canceled", ""];
    if (task.state === "failed") return ["Failed", ""];
    const seconds = (Date.now() - task.startedAt) / 1000;
    const speed = seconds > 0.5 ? task.sent / seconds : 0;
    const amount = total ? `${formatSize(task.sent)} of ${total}` : formatSize(task.sent);
    return [speed ? `${formatSize(speed)}/s` : "Starting", amount];
  }

  function syncTransfer(task) {
    if (!task.el) return;
    const share = task.state === "done" ? 1 : task.total > 0 ? Math.min(1, task.sent / task.total) : 0;
    const [status, amount] = transferText(task);
    task.el.bar.style.width = `${share * 100}%`;
    task.el.status.textContent = status;
    task.el.amount.textContent = amount;
  }

  function transferRow(task) {
    const parts = { bar: h("i"), status: h("span", { class: "transfer-status" }), amount: h("span", { class: "transfer-amount" }) };
    task.el = parts;
    const row = h(
      "div",
      { class: ["transfer", "is-" + task.state] },
      icon(task.download ? "arrow-downward" : "arrow-upward", 17),
      h("div", { class: "card-text" }, h("b", { text: task.name }), h("small", { text: task.error ?? task.to, "data-tip": task.error ?? task.to })),
      h("span", { class: "bar" }, parts.bar),
      parts.amount,
      parts.status,
      ["failed", "canceled"].includes(task.state) ? iconButton({ icon: "refresh", size: 17, tooltip: "Try again", onClick: () => retryTransfer(task) }) : h("span"),
      isWorking(task)
        ? iconButton({ icon: "close", size: 17, tooltip: "Cancel", onClick: () => cancelTransfer(task) })
        : iconButton({ icon: "close", size: 17, tooltip: "Remove from the list", onClick: () => removeTransfers((entry) => entry === task) }),
    );
    syncTransfer(task);
    return row;
  }

  function renderTransfers() {
    const list = transfersBox.querySelector(".transfers-list");
    const top = list?.scrollTop ?? 0;
    const working = transfers.filter(isWorking).length;
    const finished = transfers.length - working;
    transfersBox.hidden = transfers.length === 0;
    transfersBox.replaceChildren(
      h(
        "header",
        {},
        h("b", { text: "Transfers" }),
        h("span", { class: "transfers-sum", text: working ? `${finished} of ${transfers.length} finished` : `${plural(transfers.length, "file")}, all finished` }),
        working > 0 && button({ variant: "outlined", size: "small", label: "Cancel all", onClick: () => transfers.filter(isWorking).forEach(cancelTransfer) }),
        finished > 0 && button({ variant: "outlined", size: "small", label: "Clear finished", onClick: () => removeTransfers((task) => !isWorking(task)) }),
      ),
      h("div", { class: "transfers-list" }, transfers.map(transferRow)),
    );
    transfersBox.querySelector(".transfers-list").scrollTop = top;
    app.refreshNav();
  }

  function promptText(title, label, initial = "", confirmLabel = "Save") {
    let okButton = null;
    const field = textField({ label, value: initial, autofocus: true, onEnter: () => okButton?.click() });
    return openDialog({
      title,
      content: field.el,
      actions: [
        { label: "Cancel", value: null },
        { label: confirmLabel, variant: "filled", ref: (node) => (okButton = node), onClick: (close) => close(field.value.trim()) },
      ],
    }).then((value) => (value == null ? null : value));
  }

  async function verifyHostKey(host, address, port, wireType, fingerprint) {
    const check = checkHostKey(address, port, wireType, fingerprint);
    if (check.status === "trusted") return true;
    if (check.status === "changed") {
      showError(check.message);
      return check.message;
    }
    if (autoAcceptHostKeys()) {
      await trustHostKey(app, address, port, check.keyType, fingerprint);
      return true;
    }
    const accepted = await confirmDialog({
      title: "Do you trust this server?",
      message: h(
        "div",
        { class: "stack" },
        h("p", { text: `This is the first time you connect to ${address}. If you know its fingerprint, check that it matches.` }),
        h("p", { class: "note", text: check.keyType }),
        h("div", { class: "code-row" }, h("code", { text: fingerprint })),
      ),
      confirmLabel: "Trust and connect",
      danger: false,
    });
    if (!accepted) return "You chose not to trust this server.";
    await trustHostKey(app, address, port, check.keyType, fingerprint);
    return true;
  }

  function resetSide(side) {
    const { sftp, handle } = side;
    Object.assign(side, { handle: null, sftp: null, host: null, connecting: false, error: null, path: "/", items: [], loading: false, listError: null });
    side.picked.clear();
    sftp?.close();
    handle?.close();
  }

  async function connectRemote(side, host) {
    if (app.account.webSSH === false) {
      showError("Connecting from the browser is turned off on this server. An admin can turn it on in the admin page.");
      return;
    }
    resetSide(side);
    Object.assign(side, { host, connecting: true, error: null });
    if (side === leftRemote) Object.assign(left, { picker: false, isRemote: true });
    render();

    const stillWanted = () => side.host === host && side.connecting;
    try {
      let auth = await resolveAuth(host);
      if (!auth.username) {
        const entered = await promptCredentials(host);
        if (!entered) {
          if (!stillWanted()) return;
          resetSide(side);
          if (side === leftRemote) Object.assign(left, { picker: true, isRemote: false });
          render();
          return;
        }
        auth = { ...auth, username: entered.username, password: entered.password, privateKey: null, passphrase: null };
      } else if (auth.fatal) {
        throw new Error(auth.missing);
      }
      markConnected(app, host.id);
      const address = host.address;
      const port = parseInt(host.port, 10) || 22;
      let handle = null;
      handle = await openClient({
        address,
        port,
        auth,
        verifyHostKey: (wireType, fingerprint) => verifyHostKey(host, address, port, wireType, fingerprint),
        prompt: (name, instruction, questions, echos) => askAnswers(host.name, name, instruction, questions, echos),
        onClose: (reason) => {
          if (!handle || side.handle !== handle) return;
          showError(`Disconnected from ${host.name}${reason ? `: ${reason}` : ""}`);
          dropSide(side);
        },
      });
      if (!stillWanted()) {
        handle.close();
        return;
      }
      detectOs(app, handle, { hostId: host.id, address, port });
      const sftp = await handle.sftp();
      if (!stillWanted()) {
        handle.close();
        return;
      }
      Object.assign(side, { handle, sftp, connecting: false, path: "/", items: [], listError: null, resetScroll: true });
      render();
      await list(side);
    } catch (err) {
      if (!stillWanted()) return;
      side.connecting = false;
      side.error = err?.message || String(err);
      render();
    }
  }

  function dropSide(side) {
    resetSide(side);
    if (side === leftRemote) Object.assign(left, { isRemote: false, picker: false });
    render();
  }

  function disconnectRight() {
    transfers.filter(isWorking).forEach(cancelTransfer);
    for (const entry of [...errors]) dismissError(entry);
    dropSide(right);
  }

  async function list(side) {
    if (!side.sftp) return;
    const path = side.path;
    side.loading = true;
    side.listError = null;
    render();
    try {
      const entries = await side.sftp.list(path);
      if (side.path !== path) return;
      side.items = entries.sort(byName);
      keepPicked(side);
    } catch (err) {
      if (side.path !== path) return;
      side.listError = `Failed to list: ${err.message}`;
    }
    side.loading = false;
    render();
  }

  // Forget ticks on files that are gone.
  function keepPicked(state) {
    for (const name of state.picked) if (!state.items.some((item) => item.name === name)) state.picked.delete(name);
  }

  function navigate(side, path) {
    side.path = normalizePath(path);
    side.items = [];
    side.picked.clear();
    side.resetScroll = true;
    list(side);
  }

  async function navigateInput(side, input) {
    const value = input.trim();
    if (!value) return;
    if (value === "~" || value.startsWith("~/")) {
      const home = await side.sftp.home();
      navigate(side, home + value.slice(1));
      return;
    }
    navigate(side, value.startsWith("/") ? value : "/" + value);
  }

  async function newRemoteFolder(side) {
    if (!side.sftp) return;
    const name = await promptText("New folder", "Name", "", "Create");
    if (!name) return;
    try {
      await side.sftp.mkdir(joinPath(side.path, name));
      await list(side);
    } catch (err) {
      showError(`Failed to create folder: ${err.message}`);
    }
  }

  async function renameRemote(side, item) {
    const name = await promptText("Rename", "New name", item.name, "Rename");
    if (!name || name === item.name) return;
    try {
      await side.sftp.rename(joinPath(side.path, item.name), joinPath(side.path, name));
      await list(side);
    } catch (err) {
      showError(`Rename failed: ${err.message}`);
    }
  }

  async function chmodRemote(side, item) {
    let applyButton = null;
    const field = textField({
      label: "Permissions",
      helper: "644: everyone can read, only the owner can change. 755: everyone can also run it.",
      value: item.mode != null ? (item.mode & 0o7777).toString(8) : "644",
      inputMode: "numeric",
      autofocus: true,
      onEnter: () => applyButton?.click(),
    });
    const result = await openDialog({
      title: `Permissions of ${item.name}`,
      content: field.el,
      actions: [
        { label: "Cancel", value: null },
        { label: "Save", variant: "filled", ref: (node) => (applyButton = node), onClick: (close) => close(field.value) },
      ],
    });
    if (result == null) return;
    if (!/^[0-7]{1,4}$/.test(result.trim())) {
      showError("Permissions are 3 or 4 digits from 0 to 7, like 644.");
      return;
    }
    try {
      await side.sftp.chmod(joinPath(side.path, item.name), parseInt(result.trim(), 8));
      await list(side);
    } catch (err) {
      showError(`Could not change the permissions: ${err.message}`);
    }
  }

  async function deleteRemote(side, item) {
    const ok = await confirmDialog({ title: item.isDir ? "Delete folder?" : "Delete file?", message: `Delete "${item.name}" from ${side.host.name}? This cannot be undone.` });
    if (!ok) return;
    try {
      const target = joinPath(side.path, item.name);
      if (item.isDir) await side.sftp.rmdir(target);
      else await side.sftp.remove(target);
      side.items = side.items.filter((entry) => entry.name !== item.name);
      render();
    } catch (err) {
      showError(`Delete failed: ${err.message}`);
    }
  }

  const folder = () => local.stack[local.stack.length - 1]?.handle ?? null;

  async function openFolder() {
    try {
      const handle = await window.showDirectoryPicker({ mode: "readwrite" });
      local.stack = [{ name: handle.name, handle }];
      local.resetScroll = true;
      await listLocal();
    } catch (err) {
      if (err?.name !== "AbortError") showError(`Could not open the folder: ${err.message}`);
    }
  }

  async function listLocal() {
    const dir = folder();
    if (!dir) {
      render();
      return;
    }
    local.loading = true;
    local.error = null;
    render();
    try {
      const items = [];
      for await (const entry of dir.values()) {
        const item = { name: entry.name, isDir: entry.kind === "directory", handle: entry, size: null, mtime: null };
        if (!item.isDir) {
          try {
            const file = await entry.getFile();
            item.size = file.size;
            item.mtime = file.lastModified;
          } catch {
            item.size = null;
          }
        }
        items.push(item);
      }
      if (folder() !== dir) return;
      local.items = items.sort(byName);
      keepPicked(local);
    } catch (err) {
      local.error = `Failed to list: ${err.message}`;
    }
    local.loading = false;
    render();
  }

  function enterLocal(item) {
    local.stack.push({ name: item.name, handle: item.handle });
    local.items = [];
    local.picked.clear();
    local.resetScroll = true;
    listLocal();
  }

  function localCrumb(index) {
    local.stack = local.stack.slice(0, index + 1);
    local.items = [];
    local.picked.clear();
    local.resetScroll = true;
    listLocal();
  }

  async function newLocalFolder() {
    const dir = folder();
    if (!dir) return;
    const name = await promptText("New folder", "Name", "", "Create");
    if (!name) return;
    try {
      await dir.getDirectoryHandle(name, { create: true });
      await listLocal();
    } catch (err) {
      showError(`Failed to create folder: ${err.message}`);
    }
  }

  async function renameLocal(item) {
    if (typeof item.handle.move !== "function") {
      showError("This browser can't rename files on your computer.");
      return;
    }
    const name = await promptText("Rename", "New name", item.name, "Rename");
    if (!name || name === item.name) return;
    try {
      await item.handle.move(name);
      await listLocal();
    } catch (err) {
      showError(`Rename failed: ${err.message}`);
    }
  }

  async function deleteLocal(item) {
    const ok = await confirmDialog({
      title: item.isDir ? "Delete folder?" : "Delete file?",
      message: `Delete "${item.name}" from this computer? This cannot be undone.`,
    });
    if (!ok) return;
    try {
      await folder().removeEntry(item.name, { recursive: item.isDir });
      local.items = local.items.filter((entry) => entry.name !== item.name);
      render();
    } catch (err) {
      showError(`Delete failed: ${err.message}`);
    }
  }

  // Closes the file on the server. An unfinished one is removed, so nobody takes it for the whole file.
  async function endWrite(writer, finished, side, sftp, path) {
    if (!writer) return;
    await writer.close().catch(() => {});
    if (!finished) await sftp.remove(path).catch(() => {});
    if (side.sftp === sftp && joinPath(side.path, path.split("/").pop()) === path) await list(side);
  }

  function uploadFile(file) {
    const side = right;
    if (!side.sftp) {
      showError("Connect to a host first.");
      return;
    }
    const sftp = side.sftp;
    const dir = side.path;
    const path = joinPath(dir, file.name);
    addTransfer({
      name: file.name,
      to: `to ${side.host.name}, ${dir}`,
      total: file.size,
      run: async (task) => {
        let writer = null;
        let reader = null;
        let finished = false;
        try {
          writer = await sftp.openWrite(path);
          if (task.canceled) return;
          reader = file.stream().getReader();
          task.cancel = () => reader.cancel().catch(() => {});
          let sent = 0;
          for (;;) {
            const { done, value } = await reader.read();
            if (task.canceled) return;
            if (done) break;
            await writer.write(value);
            sent += value.length;
            updateTransfer(task, sent);
          }
          await writer.close();
          finished = true;
        } finally {
          await endWrite(writer, finished, side, sftp, path);
        }
      },
    });
  }

  async function uploadLocalItem(item) {
    if (item.isDir) return;
    try {
      uploadFile(await item.handle.getFile());
    } catch (err) {
      showError(`Could not read "${item.name}": ${err.message}`);
    }
  }

  function saveBlob(blob, name) {
    const url = URL.createObjectURL(blob);
    const link = h("a", { href: url, download: name, hidden: true });
    document.body.append(link);
    link.click();
    link.remove();
    setTimeout(() => URL.revokeObjectURL(url), 60000);
  }

  function download(item) {
    const side = right;
    if (!side.sftp || item.isDir) return;
    const sftp = side.sftp;
    const path = joinPath(side.path, item.name);
    const dir = folder();
    addTransfer({
      name: item.name,
      to: dir ? `to this computer, ${local.stack.map((entry) => entry.name).join("/")}` : "to your downloads",
      download: true,
      total: item.size ?? 0,
      run: async (task) => {
        let reader = null;
        let writable = null;
        try {
          reader = await sftp.openRead(path);
          if (task.canceled) return;
          task.cancel = () => reader.close();
          let received = 0;
          if (dir) {
            const fileHandle = await dir.getFileHandle(item.name, { create: true });
            writable = await fileHandle.createWritable();
            await reader.readAll((chunk) => {
              if (task.canceled) return false;
              received += chunk.length;
              updateTransfer(task, received);
              return writable.write(chunk);
            });
            if (task.canceled) return;
            await writable.close();
            writable = null;
            if (folder() === dir) await listLocal();
          } else {
            const chunks = [];
            await reader.readAll((chunk) => {
              if (task.canceled) return false;
              chunks.push(chunk);
              received += chunk.length;
              updateTransfer(task, received);
              return true;
            });
            if (!task.canceled) saveBlob(new Blob(chunks), item.name);
          }
        } finally {
          // Dropping the unfinished copy leaves a file that was there before as it was.
          await writable?.abort().catch(() => {});
          reader?.close();
        }
      },
    });
  }

  function copyBetween(src, dst, item) {
    if (!src.sftp || !dst.sftp || item.isDir) return;
    const [from, to] = [src.sftp, dst.sftp];
    const [fromPath, toPath] = [joinPath(src.path, item.name), joinPath(dst.path, item.name)];
    addTransfer({
      name: item.name,
      to: `from ${src.host.name} to ${dst.host.name}, ${dst.path}`,
      download: dst === leftRemote,
      total: item.size ?? 0,
      run: async (task) => {
        let reader = null;
        let writer = null;
        let finished = false;
        try {
          reader = await from.openRead(fromPath);
          if (reader.size > 0) task.total = reader.size;
          if (task.canceled) return;
          writer = await to.openWrite(toPath);
          if (task.canceled) return;
          task.cancel = () => reader.close();
          let copied = 0;
          await reader.readAll((chunk) => {
            if (task.canceled) return false;
            return writer.write(chunk).then(() => {
              copied += chunk.length;
              updateTransfer(task, copied);
            });
          });
          if (task.canceled) return;
          await writer.close();
          finished = true;
        } finally {
          reader?.close();
          await endWrite(writer, finished, dst, to, toPath);
        }
      },
    });
  }

  // Send one file to the other side, whatever is open there.
  function sendRight(item) {
    if (!right.sftp) showError("Connect to a host on the right first.");
    else if (left.isRemote) copyBetween(leftRemote, right, item);
    else uploadLocalItem(item);
  }

  function sendLeft(item) {
    if (left.isRemote) copyBetween(right, leftRemote, item);
    else download(item);
  }

  async function importLocalFiles(files) {
    const dir = folder();
    if (!dir) {
      showError("Open a folder on this computer first.");
      return;
    }
    for (const file of files) {
      try {
        const handle = await dir.getFileHandle(file.name, { create: true });
        await file.stream().pipeTo(await handle.createWritable());
      } catch (err) {
        showError(`Import "${file.name}" failed: ${err.message}`);
      }
    }
    await listLocal();
  }

  function droppedFiles(dataTransfer) {
    return [...dataTransfer.items]
      .filter((item) => item.kind === "file")
      .map((item) => ({ entry: item.webkitGetAsEntry?.(), file: item.getAsFile() }))
      .filter(({ entry, file }) => file && !entry?.isDirectory)
      .map(({ file }) => file);
  }

  function acceptsDrop(sideName, event) {
    const types = [...event.dataTransfer.types];
    if (dragging && types.includes(DRAG_TYPE)) {
      if (sideName === "right") return dragging.from !== "right" && Boolean(right.sftp);
      if (dragging.from !== "right") return false;
      return left.isRemote ? Boolean(leftRemote.sftp) : true;
    }
    if (!types.includes("Files")) return false;
    if (sideName === "right") return Boolean(right.sftp);
    return !left.isRemote && Boolean(folder());
  }

  function setupDrop(root, sideName) {
    let depth = 0;
    const clear = () => {
      depth = 0;
      root.classList.remove("is-drop");
    };
    root.addEventListener("dragenter", (event) => {
      if (!acceptsDrop(sideName, event)) return;
      event.preventDefault();
      depth++;
      root.classList.add("is-drop");
    });
    root.addEventListener("dragover", (event) => {
      if (!acceptsDrop(sideName, event)) return;
      event.preventDefault();
      event.dataTransfer.dropEffect = "copy";
    });
    root.addEventListener("dragleave", () => {
      depth = Math.max(0, depth - 1);
      if (depth === 0) root.classList.remove("is-drop");
    });
    root.addEventListener("drop", (event) => {
      const accepted = acceptsDrop(sideName, event);
      clear();
      if (!accepted) return;
      event.preventDefault();
      const drag = dragging;
      dragging = null;
      if (drag) {
        const item = drag.items.find((entry) => entry.name === drag.name);
        if (!item) return;
        // Dragging a ticked file takes all ticked files along.
        const picked = drag.picked.has(item.name) ? drag.items.filter((entry) => drag.picked.has(entry.name)) : [item];
        picked.forEach(sideName === "right" ? sendRight : sendLeft);
        return;
      }
      const dropped = droppedFiles(event.dataTransfer);
      if (sideName === "right") dropped.forEach(uploadFile);
      else importLocalFiles(dropped);
    });
  }

  setupDrop(leftRoot, "left");
  setupDrop(rightRoot, "right");
  document.addEventListener("dragend", () => {
    dragging = null;
    leftRoot.classList.remove("is-drop");
    rightRoot.classList.remove("is-drop");
  });

  // ---------- Panes ----------

  function paneHead({ tile: tileNode, title, sub, actions }) {
    return h("header", { class: "pane-head" }, tileNode, h("div", { class: "card-text" }, h("b", { text: title }), sub && h("small", { text: sub })), actions);
  }

  function crumbBar(crumbs, onCrumb, onEdit) {
    const trail = h(
      "nav",
      { class: "crumbs", "aria-label": "Folder" },
      crumbs.map((crumb, i) => [
        i > 0 && icon("chevron-right", 14),
        h("button", { type: "button", class: "crumb-btn", "aria-current": i === crumbs.length - 1 ? "page" : null, text: crumb, onClick: () => onCrumb(i) }),
      ]),
      onEdit && iconButton({ icon: "edit-outlined", size: 15, tooltip: "Type a path", onClick: onEdit }),
    );
    requestAnimationFrame(() => (trail.scrollLeft = trail.scrollWidth));
    return trail;
  }

  function fileRow({ item, state, from, onOpen, send, menuItems, onPick }) {
    const open = (at) => openMenu(at, menuItems(item));
    const tick = item.isDir ? null : checkbox({ checked: state.picked.has(item.name), label: "Select " + item.name, onChange: (on) => onPick(item.name, on) });
    const row = h(
      "div",
      {
        class: ["file-row", item.isDir && "is-dir", state.picked.has(item.name) && "is-selected"],
        draggable: !item.isDir,
        dataset: { name: item.name },
        onClick: (event) => {
          if (event.target.closest(".checkbox, button")) return;
          if (item.isDir) onOpen(item);
          else onPick(item.name, !state.picked.has(item.name));
        },
        onDblclick: (event) => {
          if (!item.isDir && !event.target.closest(".checkbox, button")) send.one(item);
        },
        onContextmenu: (event) => {
          event.preventDefault();
          event.stopPropagation();
          open({ x: event.clientX, y: event.clientY });
        },
      },
      h("span", { class: "file-tick" }, tick?.el),
      icon(item.isDir ? "folder" : fileIcon(item.name), 18, "file-icon"),
      item.isDir ? h("button", { type: "button", class: "file-name", text: item.name, onClick: () => onOpen(item) }) : h("span", { class: "file-name", text: item.name }),
      h("span", { class: "file-size", text: item.isDir ? "" : formatSize(item.size) }),
      h("span", { class: "file-time", text: item.mtime ? ago(item.mtime) : "", "data-tip": item.mtime ? fmt.minute(toDate(item.mtime)) : null }),
      h(
        "span",
        { class: "file-actions" },
        !item.isDir && iconButton({ icon: send.icon, size: 16, tooltip: send.label, onClick: () => send.one(item) }),
        moreButton(item.name, open),
      ),
    );
    if (!item.isDir) {
      row.addEventListener("dragstart", (event) => {
        dragging = { from, name: item.name, items: state.items, picked: new Set(state.picked) };
        event.dataTransfer.setData(DRAG_TYPE, item.name);
        event.dataTransfer.effectAllowed = "copy";
        row.classList.add("is-dragging");
      });
      row.addEventListener("dragend", () => row.classList.remove("is-dragging"));
    }
    return row;
  }

  // The table of files with its footer: tick some and send them to the other side.
  function fileTable({ state, from, onOpen, send, menuItems, paneMenu, emptyText }) {
    const items = state.items;
    const selectable = items.filter((item) => !item.isDir);
    const all = checkbox({
      checked: false,
      label: "Select all files",
      onChange: (on) => {
        state.picked = new Set(on ? selectable.map((item) => item.name) : []);
        render();
      },
    });
    all.input.disabled = selectable.length === 0;
    const summary = h("span", { class: "pane-sum" });
    const sendButton = button({
      icon: send.icon,
      size: "small",
      label: send.verb,
      onClick: () => {
        const picked = selectable.filter((item) => state.picked.has(item.name));
        state.picked.clear();
        picked.forEach(send.one);
        render();
      },
    });
    const sync = () => {
      const picked = selectable.filter((item) => state.picked.has(item.name));
      const size = picked.reduce((sum, item) => sum + (item.size || 0), 0);
      summary.textContent = picked.length ? `${picked.length} selected, ${formatSize(size)}` : plural(items.length, "item");
      sendButton.disabled = picked.length === 0;
      all.input.checked = picked.length > 0 && picked.length === selectable.length;
      all.input.indeterminate = picked.length > 0 && picked.length < selectable.length;
    };
    const onPick = (name, on) => {
      if (on) state.picked.add(name);
      else state.picked.delete(name);
      const row = [...state.scroller.children].find((entry) => entry.dataset.name === name);
      row?.classList.toggle("is-selected", on);
      const input = row?.querySelector("input");
      if (input) input.checked = on;
      sync();
    };
    const scroller = state.scroller;
    const top = state.resetScroll ? 0 : scroller.scrollTop;
    state.resetScroll = false;
    scroller.replaceChildren(
      ...(items.length ? items.map((item) => fileRow({ item, state, from, onOpen, send, menuItems, onPick })) : [h("div", { class: "no-results", text: emptyText })]),
    );
    scroller.oncontextmenu = (event) => {
      event.preventDefault();
      openMenu({ x: event.clientX, y: event.clientY }, paneMenu());
    };
    requestAnimationFrame(() => (scroller.scrollTop = top));
    sync();
    return [
      h("div", { class: "file-row is-head" }, h("span", { class: "file-tick" }, all.el), h("span", { class: "file-name", text: "Name" }), h("span", { class: "file-size", text: "Size" }), h("span", { class: "file-time", text: "Changed" })),
      scroller,
      h("footer", { class: "pane-foot" }, summary, sendButton),
    ];
  }

  const centered = (...children) => h("div", { class: "pane-center" }, children);
  const loadingView = () => centered(h("div", { class: "spinner" }));
  const paneError = (message) => centered(icon("error-outline", 30, "is-bad"), h("p", { text: message }));

  function remotePane(side, send, onDisconnect) {
    const editPath = async () => {
      const input = await promptText("Go to a folder", "Path", side.path, "Open");
      if (input != null) navigateInput(side, input);
    };
    const refresh = () => list(side);
    const up = iconButton({ icon: "arrow-upward", size: 17, tooltip: "Up one folder", disabled: side.path === "/", onClick: () => navigate(side, parentPath(side.path)) });
    const paneMenu = () => [
      side === right && { icon: "upload-file", label: "Upload files from this device", onSelect: pickFiles },
      { icon: "create-new-folder-outlined", label: "New folder", onSelect: () => newRemoteFolder(side) },
      { icon: "folder-open-outlined", label: "Go to a folder", onSelect: editPath },
      { icon: "refresh", label: "Refresh", onSelect: refresh },
      "divider",
      { icon: "link-off", label: side === leftRemote ? "Back to this computer" : "Disconnect", onSelect: onDisconnect },
    ];
    const parts = side.path.split("/").filter(Boolean);
    let content;
    if (side.listError) content = paneError(side.listError);
    else if (side.loading && side.items.length === 0) content = loadingView();
    else {
      content = fileTable({
        state: side,
        from: side.name,
        onOpen: (item) => navigate(side, joinPath(side.path, item.name)),
        send,
        paneMenu,
        emptyText: "This folder is empty",
        menuItems: (item) => [
          !item.isDir && { icon: send.icon, label: send.label, onSelect: () => send.one(item) },
          item.isDir && { icon: "folder-open-outlined", label: "Open", onSelect: () => navigate(side, joinPath(side.path, item.name)) },
          { icon: "drive-file-rename-outline", label: "Rename", onSelect: () => renameRemote(side, item) },
          { icon: "lock-outline", label: "Permissions", onSelect: () => chmodRemote(side, item) },
          { icon: "content-copy-outlined", label: "Copy path", onSelect: () => copyToClipboard(joinPath(side.path, item.name), "Path copied") },
          "divider",
          { icon: "delete-outline", label: "Delete", danger: true, onSelect: () => deleteRemote(side, item) },
        ],
      });
    }
    return [
      paneHead({
        tile: tile(osIconName(side.host?.os), colorOf(side.host)),
        title: side.host.name,
        sub: side.host.username ? `${side.host.username}@${side.host.address}` : side.host.address,
        actions: [
          up,
          iconButton({ icon: "create-new-folder-outlined", size: 18, tooltip: "New folder", onClick: () => newRemoteFolder(side) }),
          iconButton({ icon: "refresh", size: 18, tooltip: "Refresh", onClick: refresh }),
          moreButton(side.host.name, (at) => openMenu(at, paneMenu())),
        ],
      }),
      crumbBar(["/", ...parts], (i) => navigate(side, "/" + parts.slice(0, i).join("/")), editPath),
      content,
    ];
  }

  function chooseLeft() {
    left.picker = true;
    render();
  }

  function localPane() {
    const localTile = () => tile("computer-outlined");
    const paneMenu = () => [
      folder() && { icon: "create-new-folder-outlined", label: "New folder", onSelect: newLocalFolder },
      canOpenFolders && { icon: "folder-open-outlined", label: folder() ? "Open another folder" : "Open a folder", onSelect: openFolder },
      folder() && { icon: "refresh", label: "Refresh", onSelect: listLocal },
      { icon: "dns-outlined", label: "Show files of another host here", onSelect: chooseLeft },
    ];
    const more = moreButton("this computer", (at) => openMenu(at, paneMenu()));
    if (!folder()) {
      return [
        paneHead({ tile: localTile(), title: "This computer", sub: "Your files", actions: more }),
        centered(
          h("h3", { text: canOpenFolders ? "Open a folder to start" : "Send files from here" }),
          h("p", {
            text: canOpenFolders
              ? "You can then move files between this computer and a host, and downloads are saved in that folder."
              : "This browser can't show folders of your computer. Choose files to upload, or drop them on the host. Downloads go to your downloads folder.",
          }),
          h(
            "div",
            { class: "pane-buttons" },
            canOpenFolders && button({ icon: "folder-open-outlined", iconSize: 17, label: "Open a folder", onClick: openFolder }),
            button({ variant: canOpenFolders ? "outlined" : "filled", icon: "upload-file", iconSize: 17, label: "Upload files", onClick: pickFiles }),
          ),
        ),
      ];
    }
    const send = { icon: "arrow-forward", verb: "Upload", label: "Upload", one: sendRight };
    let content;
    if (local.loading && local.items.length === 0) content = loadingView();
    else if (local.error) content = paneError(local.error);
    else {
      content = fileTable({
        state: local,
        from: "local",
        onOpen: enterLocal,
        send,
        paneMenu,
        emptyText: "This folder is empty",
        menuItems: (item) => [
          item.isDir ? { icon: "folder-open-outlined", label: "Open", onSelect: () => enterLocal(item) } : { icon: send.icon, label: send.label, onSelect: () => sendRight(item) },
          { icon: "drive-file-rename-outline", label: "Rename", onSelect: () => renameLocal(item) },
          "divider",
          { icon: "delete-outline", label: "Delete", danger: true, onSelect: () => deleteLocal(item) },
        ],
      });
    }
    return [
      paneHead({
        tile: localTile(),
        title: "This computer",
        sub: "Your files",
        actions: [
          iconButton({ icon: "arrow-upward", size: 17, tooltip: "Up one folder", disabled: local.stack.length < 2, onClick: () => localCrumb(local.stack.length - 2) }),
          iconButton({ icon: "create-new-folder-outlined", size: 18, tooltip: "New folder", onClick: newLocalFolder }),
          iconButton({ icon: "refresh", size: 18, tooltip: "Refresh", onClick: listLocal }),
          more,
        ],
      }),
      crumbBar(local.stack.map((entry) => entry.name), localCrumb),
      content,
    ];
  }

  function pickFiles() {
    if (!right.sftp) {
      showError("Connect to a host first.");
      return;
    }
    const input = h("input", { type: "file", multiple: true, hidden: true });
    input.addEventListener("change", () => {
      [...input.files].forEach(uploadFile);
      input.remove();
    });
    document.body.append(input);
    input.click();
  }

  // ---------- Choosing a host ----------

  function pickerFor(side, onConnect) {
    if (side.picker) return side.picker;
    const listEl = h("div", { class: "picker-list" });
    let query = "";
    const search = searchBox("Search hosts", (value) => {
      query = value;
      side.picker.render();
    });
    const groups = filterChips({ options: [{ value: "", label: "All" }], value: "", onChange: () => side.picker.render() });
    side.picker = {
      nodes: [h("div", { class: "picker-tools" }, search.el, groups.el), listEl],
      render() {
        const data = store.data();
        const groupName = (host) => data.groups.find((group) => group.id === host.groupId)?.name ?? "";
        const used = data.groups.filter((group) => data.hosts.some((host) => host.groupId === group.id));
        groups.el.hidden = used.length === 0;
        groups.set([{ value: "", label: "All" }, ...used.map((group) => ({ value: group.id, label: group.name }))]);
        const q = query.trim().toLowerCase();
        const time = (host) => toDate(host.lastConnected)?.getTime() ?? 0;
        const hosts = data.hosts
          .filter((host) => (host.protocol || "ssh") === "ssh" && (!groups.value || host.groupId === groups.value))
          .filter((host) => !q || [host.name, host.address, host.username, host.tags, groupName(host)].some((value) => (value || "").toLowerCase().includes(q)))
          .sort((a, b) => time(b) - time(a) || a.name.localeCompare(b.name));
        listEl.replaceChildren(
          data.hosts.length === 0
            ? emptyState({ icon: "dns-outlined", title: "No hosts yet", message: "Add a host first, then open its files here.", action: button({ label: "Go to hosts", onClick: () => app.go("hosts") }) })
            : hosts.length === 0
              ? noResults("Nothing matches your search")
              : listBox(
                  hosts.map((host) =>
                    listRow({
                      key: host.id,
                      tile: tile(osIconName(host.os), colorOf(host), true),
                      title: host.name,
                      extras: host.favorite && icon("star", 14, "host-fav"),
                      sub: host.username ? `${host.username}@${host.address}` : host.address,
                      cells: [h("span", { class: "ellipsis", text: groupName(host) })],
                      actions: button({ variant: "outlined", size: "small", label: "Open" }),
                      onClick: () => onConnect(host),
                    }),
                  ),
                ),
        );
      },
    };
    return side.picker;
  }

  function pickerView(side, head, onConnect) {
    const picker = pickerFor(side, onConnect);
    picker.render();
    return [head, ...picker.nodes];
  }

  function connectingView(side) {
    return centered(
      h("div", { class: "spinner is-large" }),
      h("h3", { text: `Connecting to ${side.host?.name ?? "the host"}` }),
      button({
        variant: "outlined",
        label: "Cancel",
        onClick: () => dropSide(side),
      }),
    );
  }

  function connectErrorView(side, onBack) {
    const host = side.host;
    return centered(
      icon("error-outline", 32, "is-bad"),
      h("h3", { text: `Could not connect to ${host?.name ?? "the host"}` }),
      h("p", { text: side.error }),
      h("div", { class: "pane-buttons" }, button({ variant: "outlined", label: "Other host", onClick: onBack }), button({ icon: "refresh", label: "Try again", onClick: () => connectRemote(side, host) })),
    );
  }

  function leftView() {
    if (left.picker) {
      const back = iconButton({
        icon: "close",
        size: 18,
        tooltip: "Back to this computer",
        onClick: () => {
          left.picker = false;
          render();
        },
      });
      return pickerView(leftRemote, paneHead({ tile: tile("dns-outlined"), title: "Choose a host", sub: "Its files open on this side", actions: back }), (host) => connectRemote(leftRemote, host));
    }
    if (left.isRemote && leftRemote.connecting) return connectingView(leftRemote);
    if (left.isRemote && leftRemote.error) {
      return connectErrorView(leftRemote, () => {
        resetSide(leftRemote);
        Object.assign(left, { isRemote: false, picker: true });
        render();
      });
    }
    if (left.isRemote && leftRemote.sftp) {
      return remotePane(leftRemote, { icon: "arrow-forward", verb: "Copy", label: "Copy to the other host", one: sendRight }, () => dropSide(leftRemote));
    }
    return localPane();
  }

  function rightView() {
    if (right.connecting) return connectingView(right);
    if (right.error) {
      return connectErrorView(right, () => {
        resetSide(right);
        render();
      });
    }
    if (right.sftp) {
      const send = left.isRemote
        ? { icon: "arrow-back", verb: "Copy", label: "Copy to the other host", one: sendLeft }
        : { icon: "file-download-outlined", verb: "Download", label: "Download", one: sendLeft };
      return remotePane(right, send, disconnectRight);
    }
    return pickerView(right, paneHead({ tile: tile("dns-outlined"), title: "Choose a host", sub: "Open its files to move them here and there" }), (host) => connectRemote(right, host));
  }

  function render() {
    if (el.hidden) return;
    leftRoot.replaceChildren(...[leftView()].flat(Infinity).filter(Boolean));
    rightRoot.replaceChildren(...[rightView()].flat(Infinity).filter(Boolean));
    sides.set([
      { value: "right", label: right.host?.name ?? "Host" },
      { value: "left", label: left.isRemote ? (leftRemote.host?.name ?? "Other host") : "This device" },
    ]);
  }

  renderTransfers();

  return {
    el,
    show: render,
    update() {
      if (left.picker) leftRemote.picker?.render();
      if (!right.host) right.picker?.render();
    },
    busy: () => Boolean(right.handle || leftRemote.handle || transfers.some(isWorking)),
    activeTransfers: () => transfers.filter(isWorking).length,
  };
}
