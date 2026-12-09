---
tagline: CIDER for Neovim
intro: >-
  cider.nvim is a Clojure development environment for Neovim, in the spirit
  of [CIDER](https://cider.mx). You get a proper REPL, evaluation from your
  source buffers, completion, documentation and jumping to definitions. It
  talks to any [nREPL](https://nrepl.org) server and needs no middleware and
  no other plugins.
installLabel: >-
  Add it to your `init.lua`, on Neovim 0.12
install: 'vim.pack.add({ "https://github.com/bbatsov/cider.nvim" })'
hero:
  title: cider-repl://localhost:7888
  screen: |-
    <span class="dim">;; Connected to nrepl://localhost:7888
    ;; clojure 1.12.5, nrepl 1.3.1, java 21.0.5</span>
    <span class="prompt">user=&gt;</span> (defn greet [name]
             (str "Hello, " name "!"))
    #'user/greet
    <span class="prompt">user=&gt;</span> (greet "Neovim")
    "Hello, Neovim!"
    <span class="prompt">user=&gt;</span> (run! println (range 3))
    <span class="out">0
    1
    2</span>
    nil
    <span class="prompt">user=&gt;</span> <span class="out">&#9608;</span>
  caption: >-
    The REPL is a regular buffer with a prompt at the bottom. Enter starts a
    new line until the form is complete, and output streams in above the
    prompt while you type.

steps:
  - >-
    Install the plugin with the line at the top of this page, or with [your
    plugin manager](docs/installation/). There's nothing to configure.
  - >-
    Start an nREPL server in your project: `lein repl`, `clj -M:nrepl` or
    `bb nrepl-server` will do.
  - >-
    Open a file of the project and run `:CiderConnect`. It finds the port in
    the project's `.nrepl-port` and opens the REPL.
  - >-
    Load the file with `<LocalLeader>eb`, then evaluate forms with
    `<LocalLeader>ee` and look things up with `K`.
stepsNote: >-
  `:help cider` has everything, and so do [the docs](docs/).
outro: Keep hacking!
---
