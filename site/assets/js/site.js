// The page works without any of this.
(function () {
  "use strict";

  var root = document.documentElement;

  // Light or dark, overriding the system preference once picked.
  var toggle = document.querySelector(".theme-toggle");
  if (toggle) {
    toggle.addEventListener("click", function () {
      var dark = root.dataset.theme
        ? root.dataset.theme === "dark"
        : matchMedia("(prefers-color-scheme: dark)").matches;
      root.dataset.theme = dark ? "light" : "dark";
      try { localStorage.setItem("theme", root.dataset.theme); } catch (e) {}
    });
  }

  function flash(button, text) {
    button.textContent = text;
    setTimeout(function () { button.textContent = "copy"; }, 1500);
  }

  document.addEventListener("click", function (event) {
    var copyButton = event.target.closest("[data-copy]");
    if (copyButton && navigator.clipboard) {
      navigator.clipboard.writeText(copyButton.dataset.copy).then(
        function () { flash(copyButton, "copied"); },
        function () { flash(copyButton, "couldn't copy"); });
    }
  });
})();
