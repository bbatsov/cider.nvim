// The page works without any of this: the recordings just don't play.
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

  // The recordings, once the player's script, which comes after this one,
  // has run too. Without it, the page goes back to how it is without
  // JavaScript, saying why there's nothing to play.
  document.addEventListener("DOMContentLoaded", function () {
    if (!window.AsciinemaPlayer) {
      root.classList.remove("js");
      return;
    }

    // A recording gets its player the first time it's shown, once the
    // font the player measures its cells with is in, the windows' own.
    var mono = getComputedStyle(root).getPropertyValue("--mono").trim();
    var fonts = document.fonts.load("13px Iosevka").catch(function () {});
    var still = matchMedia("(prefers-reduced-motion: reduce)");

    function player(cast, autoPlay) {
      if (!cast.player) {
        cast.player = fonts.then(function () {
          cast.classList.add("loaded");
          return AsciinemaPlayer.create(cast.dataset.cast, cast, {
            // A recording that says what terminal it's for, as the
            // themes' do, plays in that one's colors.
            theme: "auto/cider",
            terminalFontFamily: mono,
            terminalLineHeight: 1.3,
            poster: cast.dataset.poster && "npt:" + cast.dataset.poster,
            // Without it the poster's frame stays blank till it plays.
            preload: true,
            autoPlay: autoPlay
          });
        });
      }
      return cast.player;
    }

    // The ones in the text wait for a click, on the frame their poster
    // names.
    var inline = document.querySelectorAll(".text .cast, .doc .cast");
    var seen = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (!entry.isIntersecting) return;
        seen.unobserve(entry.target);
        player(entry.target, false);
      });
    }, { rootMargin: "200px" });
    inline.forEach(function (cast) { seen.observe(cast); });
  });
})();
