---
title: Connecting
weight: 20
description: Starting an nREPL server for your project, or connecting to one.
---

There are two ways to get a REPL: have cider.nvim start an nREPL server
for your project, or connect to one that's already running.

## Starting a server

```vim
:CiderJackIn
```

That starts a server for the project of the current buffer and connects to
it. Which one depends on what's in the project's directory:

| File | Server |
|---|---|
| `deps.edn` | nREPL, started with the Clojure CLI (`clojure`) |
| `project.clj` | nREPL, started with Leiningen (`lein repl :headless`) |
| `bb.edn` | babashka's own (`bb nrepl-server`) |

A project that has more than one of these gets you a question. You can
also say it yourself, e.g. `:CiderJackIn babashka`, which is the way to
start a server in a directory that has none of them too. The names are
`clojure-cli`, `lein` and `babashka`.

You don't need nREPL in your `deps.edn` or `project.clj`, as it's added to
the command that starts the server. A JVM takes a few seconds to come up,
and longer the first time, when the dependencies get downloaded.

The server belongs to Neovim. `:CiderQuit` stops it, connecting to another
server stops it, and so does leaving Neovim.

If the server doesn't come up, you get what it printed. `:CiderJackIn`
hasn't been tried on Windows yet, and neither has the rest of cider.nvim.

The Clojure CLI and Leiningen servers get
[cider-nrepl](https://github.com/clojure-emacs/cider-nrepl) as well.
Nothing needs it, but
[completion and docs](../code-intelligence/),
[macroexpansion](../evaluation/#macroexpansion) and
[running tests](../testing/#all-the-tests) are nicer with it. To start them
without it:

```lua
vim.g.cider_inject_cider_nrepl = false
```

To start the Clojure CLI with aliases of your project, name them in your
config:

```lua
vim.g.cider_clojure_cli_aliases = ":dev:test"
```

## Connecting to a running server

Start the server the way you normally do:

```shell
lein repl
clj -M:nrepl
bb nrepl-server
```

For `clj` you need an alias that starts nREPL, like this one in your
`deps.edn`:

```clojure
{:aliases
 {:nrepl {:extra-deps {nrepl/nrepl {:mvn/version "1.8.0"}}
          :main-opts ["-m" "nrepl.cmdline"]}}}
```

Then connect to it:

```vim
:CiderConnect
:CiderConnect 7888
:CiderConnect example.org:7888
```

Without an argument, `:CiderConnect` reads the port from the `.nrepl-port`
file that the server writes when it starts. It looks for the file in the
current directory and the ones above it. The host is `localhost` unless you
give one.

Once connected, the [REPL](../repl/) opens in a split at the bottom. Its
first lines say what you're connected to.

## When something's off

`:checkhealth cider` tells you whether you're connected, to what, and which
ops the server has. cider.nvim needs `eval`, `load-file`, `interrupt`,
`stdin`, `lookup` and `completions`. A server that's missing one of them
still works for everything else. It also says which of cider-nrepl's ops
are used in place of them.

## One connection

There's one connection at a time, with a single nREPL session.
`:CiderConnect` and `:CiderJackIn` close the connection you had before
they open a new one.

`:CiderQuit` closes the connection and deletes the REPL. If the server goes
away, the REPL says so and stays around, so you can still read it.
