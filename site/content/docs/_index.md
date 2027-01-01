---
title: Docs
description: How to install cider.nvim, connect it to an nREPL server and use its REPL, evaluation and code intelligence.
---

cider.nvim is a Clojure development environment for Neovim, in the spirit of
[CIDER](https://cider.mx). It talks to an [nREPL](https://nrepl.org) server
and needs only the ops that come with nREPL, so any recent server will do.
When the server has [cider-nrepl](https://github.com/clojure-emacs/cider-nrepl),
completion, docs, macroexpansion and running tests use it and are better
for it. [`:CiderJackIn`](connecting/#starting-a-server) adds it to the
servers it starts.

It's young. What's described here works, and [the
roadmap](https://github.com/bbatsov/cider.nvim/blob/main/ROADMAP.md) says
what may come next. Everything on these pages is also in Neovim itself,
under `:help cider`.

These pages have the rest:
