---
tagline: CIDER for Neovim
intro: >-
  cider.nvim is a Clojure development environment for Neovim, in the spirit
  of [CIDER](https://cider.mx). You get a proper REPL, evaluation from your
  source buffers, macroexpansion, a test runner, completion, documentation
  and jumping to definitions. It talks to any [nREPL](https://nrepl.org)
  server and needs no middleware and no other plugins.
installLabel: >-
  Add it to your `init.lua`, on Neovim 0.12
install: 'vim.pack.add({ "https://github.com/bbatsov/cider.nvim" })'
hero:
  cast: overview
  poster: end
  caption: >-
    Loading a file and evaluating the forms in its `(comment ...)`, with the
    results next to the code and the output in the REPL. Then the docs of a
    function with `K`, and a new function typed at the REPL, where Enter
    starts a new line until the form is complete and completion comes from
    the running program.

steps:
  - >-
    Install the plugin with the line at the top of this page, or with [your
    plugin manager](docs/installation/). There's nothing to configure.
  - >-
    Open a file of your project and run `:CiderJackIn`. It starts an nREPL
    server with the Clojure CLI, Leiningen or babashka, and opens the REPL.
  - >-
    Got a server running already? `:CiderConnect` finds its port in the
    project's `.nrepl-port`.
  - >-
    Load the file with `<LocalLeader>eb`, then evaluate forms with
    `<LocalLeader>ee` and look things up with `K`.
stepsNote: >-
  `:help cider` has everything, and so do [the docs](docs/).
outro: Keep hacking!
---
