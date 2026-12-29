// The two remote desktops on the home page. Each one plays a short scene in a
// loop, and stops as soon as a visitor moves the mouse over it: then the
// windows can be dragged, closed and opened again from the taskbar or dock.
// Without this file the drawings are shown as still pictures.
(() => {
  "use strict";

  const NS = "http://www.w3.org/2000/svg";
  const play = document.getElementById("rd-play");
  if (!play || !window.fetch || !window.IntersectionObserver) return;

  const ease = (t) => (t < 0.5 ? 2 * t * t : 1 - (2 - 2 * t) ** 2 / 2);
  const STOP = Symbol("stop");

  class Desktop {
    constructor(svg) {
      this.svg = svg;
      this.run = null;
      this.hovered = false;
      this.wins = {};
      svg.querySelectorAll(".win").forEach((el) => {
        this.wins[el.dataset.win] = { el, x: 0, y: 0, box: el.querySelector("[data-drag]") };
      });
      // Windows are stacked just before this node.
      this.top = [...svg.querySelectorAll(".win")].pop().nextSibling;
      this.lines = [...svg.querySelectorAll(".line")].map((el) => ({
        el,
        parts: [...el.children].map((node) => ({ node, text: node.textContent, typed: node.classList.contains("typed") })),
      }));
      this.waves = [...svg.querySelectorAll("[data-wave]")].map((el) => [el, ...el.dataset.wave.split(" ").map(Number)]);
      this.cpu = svg.querySelector(".cpu");

      this.pointer = document.createElementNS(NS, "path");
      this.pointer.setAttribute("class", "pointer");
      this.pointer.setAttribute("d", "M0 0v15.500l3.700-3.500 2.500 5.700 2.500-1.100-2.500-5.500h5z");
      this.pointer.setAttribute("fill", "#fff");
      this.pointer.setAttribute("stroke", "#111");
      this.pointer.style.opacity = 0;
      svg.append(this.pointer);
      this.at = { x: 330, y: 330 };
      this.listen();
    }

    // ---------- What a window can do ----------
    place(win, x, y) {
      // Part of the title bar always stays on the desktop.
      const b = win.box;
      const [bx, by, bw] = ["x", "y", "width"].map((k) => +b.getAttribute(k));
      win.x = Math.max(60 - bx - bw, Math.min(580 - bx, x));
      win.y = Math.max(-by, Math.min(325 - by, y));
      win.el.setAttribute("transform", `translate(${win.x.toFixed(1)} ${win.y.toFixed(1)})`);
    }
    raise(name) {
      this.svg.insertBefore(this.wins[name].el, this.top);
    }
    show(name, open) {
      this.wins[name].el.classList.toggle("closed", !open);
      this.svg.querySelectorAll(`[data-ind="${name}"]`).forEach((el) => el.classList.toggle("off", !open));
      if (open) this.raise(name);
    }
    isOpen(name) {
      return !this.wins[name].el.classList.contains("closed");
    }
    select(y) {
      this.svg.querySelector(".sel")?.setAttribute("y", y);
    }
    press(el) {
      const win = el.closest(".win");
      if (win) this.raise(win.dataset.win);
      if (el.dataset.act) this.show(win.dataset.win, false);
      if (el.dataset.row) this.select(el.dataset.row);
      if (el.dataset.open) {
        // Like a real taskbar: a second click on the front window hides it.
        const name = el.dataset.open;
        const front = this.wins[name].el.nextSibling === this.top;
        this.show(name, !(this.isOpen(name) && front));
      }
    }

    // ---------- The visitor's mouse ----------
    point(e) {
      const p = new DOMPoint(e.clientX, e.clientY).matrixTransform(this.svg.getScreenCTM().inverse());
      return { x: p.x, y: p.y };
    }
    listen() {
      let drag = null;
      this.svg.addEventListener("pointerenter", (e) => {
        if (e.pointerType !== "mouse") return;
        this.hovered = true;
        this.stop();
      });
      this.svg.addEventListener("pointerleave", () => {
        this.hovered = false;
        update(1500);
      });
      this.svg.addEventListener("pointerdown", (e) => {
        if (e.button !== 0) return;
        const hit = e.target.closest(".hit");
        const el = e.target.closest(".win");
        if (!hit && !el) return;
        this.stop();
        if (hit) this.press(hit);
        else this.raise(el.dataset.win);
        // Fingers scroll the page, so only the mouse and pen drag windows.
        if (!hit?.dataset.drag || e.pointerType === "touch") return;
        const win = this.wins[el.dataset.win];
        const from = this.point(e);
        drag = { win, dx: win.x - from.x, dy: win.y - from.y };
        this.svg.setPointerCapture(e.pointerId);
        this.svg.classList.add("dragging");
        e.preventDefault();
      });
      this.svg.addEventListener("pointermove", (e) => {
        if (!drag) return;
        const p = this.point(e);
        this.place(drag.win, p.x + drag.dx, p.y + drag.dy);
      });
      const drop = () => {
        drag = null;
        this.svg.classList.remove("dragging");
      };
      this.svg.addEventListener("pointerup", drop);
      this.svg.addEventListener("pointercancel", drop);
    }

    // ---------- Steps the scenes are made of ----------
    // Every step checks that its run is still the current one, so stopping is
    // immediate and two runs can never overlap.
    async frames(run, ms, draw) {
      const start = performance.now();
      for (;;) {
        const now = await new Promise(requestAnimationFrame);
        if (this.run !== run) throw STOP;
        const t = Math.max(0, Math.min(1, (now - start) / ms));
        draw?.(ease(t));
        if (t === 1) return;
      }
    }
    async wait(run, ms) {
      await new Promise((done) => setTimeout(done, ms));
      if (this.run !== run) throw STOP;
    }
    movePointer(x, y) {
      this.at = { x, y };
      this.pointer.setAttribute("transform", `translate(${x.toFixed(1)} ${y.toFixed(1)})`);
    }
    async go(run, x, y, carry) {
      const a = { ...this.at };
      const from = carry && { x: carry.x, y: carry.y };
      const far = Math.hypot(x - a.x, y - a.y);
      await this.frames(run, 260 + far * (carry ? 4 : 2.2), (t) => {
        this.movePointer(a.x + (x - a.x) * t, a.y + (y - a.y) * t);
        if (carry) this.place(carry, from.x + (x - a.x) * t, from.y + (y - a.y) * t);
      });
    }
    // Moves to a control, wherever its window is now, and clicks it.
    async click(run, selector) {
      const el = this.svg.querySelector(selector);
      const win = this.wins[el.closest(".win")?.dataset.win] || { x: 0, y: 0 };
      const num = (k) => +el.getAttribute(k);
      await this.go(run, num("x") + Math.min(num("width") / 2, 90) + win.x, num("y") + num("height") / 2 + win.y);
      await this.wait(run, 180);
      this.press(el);
    }
    async drag(run, name, dx, dy) {
      const win = this.wins[name];
      const num = (k) => +win.box.getAttribute(k);
      await this.go(run, num("x") + num("width") * 0.55 + win.x, num("y") + 14 + win.y);
      this.raise(name);
      await this.wait(run, 220);
      await this.go(run, this.at.x + dx, this.at.y + dy, win);
      await this.wait(run, 250);
    }
    async home(run) {
      const all = Object.values(this.wins).map((win) => ({ win, x: win.x, y: win.y }));
      if (!all.some((w) => Math.hypot(w.x, w.y) > 1)) return;
      await this.frames(run, 600, (t) => all.forEach(({ win, x, y }) => this.place(win, x * (1 - t), y * (1 - t))));
    }

    // ---------- Terminal ----------
    clear() {
      this.lines.forEach((line) => line.parts.forEach((p) => (p.node.textContent = "")));
    }
    fill() {
      this.lines.forEach((line) => line.parts.forEach((p) => (p.node.textContent = p.text)));
    }
    async type(run, from, to) {
      for (const line of this.lines.slice(from, to)) {
        const command = line.parts.some((p) => p.typed);
        if (!command) {
          for (const p of line.parts) {
            p.node.textContent = p.text;
            if (/^(done|passed)$/.test(line.parts[1]?.text) && p === line.parts[0]) await this.wait(run, 650);
          }
          await this.wait(run, 170);
          continue;
        }
        const caret = document.createElementNS(NS, "tspan");
        caret.setAttribute("class", "caret");
        caret.setAttribute("fill", "#eee");
        caret.textContent = "█";
        line.parts.forEach((p) => !p.typed && (p.node.textContent = p.text));
        line.el.append(caret);
        try {
          await this.wait(run, 700);
          for (const p of line.parts.filter((part) => part.typed)) {
            for (let i = 1; i <= p.text.length; i++) {
              p.node.textContent = p.text.slice(0, i);
              await this.wait(run, 45 + Math.random() * 60);
            }
          }
          await this.wait(run, 350);
        } finally {
          caret.remove();
        }
      }
    }

    // ---------- Running and stopping ----------
    drift(run) {
      let last = 0;
      let cpuAt = 0;
      const step = (now) => {
        if (this.run !== run) return;
        requestAnimationFrame(step);
        if (now - last < 50) return;
        last = now;
        for (const [el, base, size, phase] of this.waves) {
          let points = "";
          for (let i = 0; i <= 40; i++) {
            const k = i + now / 260;
            points += `${(284 + i * 8.1).toFixed(1)},${(base + size * Math.sin(k * 0.55 + phase) * Math.cos(k * 0.21 + phase)).toFixed(1)} `;
          }
          el.setAttribute("points", points);
        }
        if (now - cpuAt > 1400) {
          cpuAt = now;
          this.cpu.textContent = `4 cores, ${24 + Math.round(Math.random() * 16)}%`;
        }
      };
      if (this.waves.length) requestAnimationFrame(step);
    }
    start(scene) {
      if (this.run) return;
      const run = (this.run = {});
      this.pointer.style.opacity = 1;
      this.movePointer(this.at.x, this.at.y);
      this.drift(run);
      (async () => {
        for (;;) await scene(this, run);
      })().catch((err) => {
        if (err !== STOP) throw err;
      });
    }
    stop() {
      if (!this.run) return;
      this.run = null;
      this.pointer.style.opacity = 0;
      this.fill();
    }
  }

  // ---------- The scenes ----------
  async function windowsScene(d, run) {
    d.show("term", false);
    d.show("files", true);
    await d.home(run);
    d.clear();
    await d.wait(run, 500);
    await d.click(run, '[data-row="119"]');
    await d.wait(run, 450);
    await d.click(run, '[data-row="203"]');
    await d.wait(run, 450);
    await d.click(run, '[data-open="term"]');
    await d.type(run, 0);
    await d.wait(run, 700);
    await d.drag(run, "term", -96, -58);
    await d.wait(run, 900);
    await d.drag(run, "files", 84, 34);
    await d.wait(run, 900);
    await d.click(run, '[data-open="term"]');
    await d.wait(run, 1300);
    await d.click(run, '[data-win="term"] [data-act]');
    await d.wait(run, 700);
  }

  async function linuxScene(d, run) {
    d.show("monitor", true);
    d.show("term", true);
    await d.home(run);
    d.clear();
    await d.type(run, 0, 5);
    await d.wait(run, 500);
    await d.drag(run, "term", 60, -48);
    await d.type(run, 5);
    await d.wait(run, 900);
    await d.click(run, '[data-win="monitor"] [data-drag]');
    await d.wait(run, 300);
    await d.drag(run, "monitor", -110, 30);
    await d.wait(run, 1800);
    await d.click(run, '[data-open="term"]');
    await d.wait(run, 1400);
  }

  // ---------- When to play ----------
  const desktops = [];
  const calm = window.matchMedia("(prefers-reduced-motion: reduce)");
  let paused = calm.matches;
  let seen = false;
  let timer = 0;

  function update(delay = 0) {
    clearTimeout(timer);
    play.classList.toggle("paused", paused);
    play.setAttribute("aria-label", paused ? "Play the desktop demo" : "Pause the desktop demo");
    play.title = paused ? "Play" : "Pause";
    timer = setTimeout(() => {
      desktops.forEach(({ desktop, panel, scene }) => {
        const go = !paused && seen && !document.hidden && panel.classList.contains("on");
        if (!go) desktop.stop();
        else if (!desktop.hovered) desktop.start(scene);
      });
    }, delay);
  }

  async function load(id, scene) {
    const panel = document.getElementById(id);
    const img = panel.querySelector("img");
    const res = await fetch(img.src);
    if (!res.ok) return;
    const doc = new DOMParser().parseFromString(await res.text(), "image/svg+xml");
    if (doc.querySelector("parsererror")) return;
    const svg = document.importNode(doc.documentElement, true);
    svg.setAttribute("preserveAspectRatio", "xMidYMax slice");
    svg.setAttribute("role", "img");
    svg.setAttribute("aria-label", img.alt);
    const desktop = new Desktop(svg);
    img.replaceWith(svg);
    desktops.push({ desktop, panel, scene });
    play.hidden = false;
    update();
  }

  play.addEventListener("click", () => {
    paused = !paused;
    update();
  });
  calm.addEventListener("change", () => {
    paused = calm.matches;
    update();
  });
  document.addEventListener("desktopchange", () => update());
  document.addEventListener("visibilitychange", () => update());

  const view = document.querySelector(".lp-rd-view");
  let loaded = false;
  new IntersectionObserver(
    ([entry]) => {
      seen = entry.isIntersecting;
      if (seen && !loaded) {
        loaded = true;
        load("rd-1", windowsScene).catch(console.error);
        load("rd-2", linuxScene).catch(console.error);
      }
      update();
    },
    { threshold: 0.25 },
  ).observe(view);
})();
