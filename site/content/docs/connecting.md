---
title: Connecting
weight: 20
description: Starting an nREPL server and connecting to it.
---

cider.nvim doesn't start the nREPL server for you yet. Start one in your
project the way you normally do:

```shell
lein repl
clj -M:nrepl
bb nrepl-server
```

For `clj` you need an alias that starts nREPL, like this one in your
`deps.edn`:

```clojure
{:aliases
 {:nrepl {:extra-deps {nrepl/nrepl {:mvn/version "1.3.1"}}
          :main-opts ["-m" "nrepl.cmdline"]}}}
```

## Connecting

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
still works for everything else.

## One connection

There's one connection at a time, with a single nREPL session.
`:CiderConnect` closes the connection you had before it opens a new one.

`:CiderQuit` closes the connection and deletes the REPL. If the server goes
away, the REPL says so and stays around, so you can still read it.
