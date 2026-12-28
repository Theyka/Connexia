// Light and dark theme for the website. Follows the system until the visitor
// picks one. Loaded in <head> without defer, so the page never flashes.
(function () {
  "use strict";
  var KEY = "cnx_theme";
  var root = document.documentElement;
  var system = window.matchMedia("(prefers-color-scheme: dark)");

  function saved() {
    try {
      return localStorage.getItem(KEY);
    } catch (e) {
      return null;
    }
  }
  function apply(choice) {
    root.dataset.theme = choice || (system.matches ? "dark" : "light");
  }

  function choose(choice) {
    try {
      if (choice) localStorage.setItem(KEY, choice);
      else localStorage.removeItem(KEY);
    } catch (e) {
      /* Storage is blocked: the choice lasts until the page reloads. */
    }
    apply(choice);
  }

  // Used by the dashboard settings: "light", "dark" or null to follow the system.
  window.connexiaTheme = { get: saved, set: choose };

  apply(saved());
  system.addEventListener("change", function () {
    apply(saved());
  });
  // Keep other open tabs in step.
  window.addEventListener("storage", function (e) {
    if (e.key === KEY) apply(e.newValue);
  });
  document.addEventListener("click", function (e) {
    if (!e.target.closest("[data-theme-toggle]")) return;
    choose(root.dataset.theme === "dark" ? "light" : "dark");
  });
})();
