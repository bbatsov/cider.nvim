---
title: Installation
weight: 10
description: Installing cider.nvim with Neovim's plugin manager or with lazy.nvim, and what it needs.
---

cider.nvim needs Neovim 0.12 or newer. It has no dependencies, and there's
no `setup()` to call.

## With vim.pack

Neovim 0.12 comes with a plugin manager. Add this to your `init.lua`:

```lua
vim.pack.add({ "https://github.com/bbatsov/cider.nvim" })
```

## With lazy.nvim

```lua
{ "bbatsov/cider.nvim" }
```

## What it needs

- An nREPL server to connect to. Completion and lookups use the
  `completions` and `lookup` ops, which came with nREPL 0.8.
  [babashka](https://babashka.org)'s nREPL server works too.
- Nothing else. If you have the tree-sitter parser for Clojure, the REPL
  uses it for highlighting, and otherwise it uses the syntax file that
  comes with Neovim.

There's no middleware to add to your project. cider.nvim doesn't need
[cider-nrepl](https://github.com/clojure-emacs/cider-nrepl), though it
uses it for a few things when the server has it.

cider.nvim is developed on macOS and tested on Linux as well. Nobody has
tried it on Windows yet.

## Options

There's not much to set, and nothing you have to. These are global
variables, to set before you open a Clojure buffer:

| Option                          | What it does                                                                  |
|---------------------------------|-------------------------------------------------------------------------------|
| `vim.g.cider_no_mappings`       | `true` keeps cider.nvim from defining [its mappings](../evaluation/#mappings) |
| `vim.g.cider_repl_max_lines`    | How many lines of output [the REPL](../repl/#output) keeps, 10000 by default  |
| `vim.g.cider_clojure_cli_aliases` | The aliases [`:CiderJackIn`](../connecting/#starting-a-server) starts the Clojure CLI with, e.g. `":dev:test"` |
| `vim.g.cider_inject_cider_nrepl` | `false` keeps `:CiderJackIn` from adding cider-nrepl to the servers it starts |

## Other Clojure plugins

cider.nvim defines its mappings under `<LocalLeader>e`, which is where
[Conjure](https://github.com/Olical/conjure) has its own. Don't load both
in Clojure buffers, or [turn off the mappings](../evaluation/#mappings) of
one of them.
