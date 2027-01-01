# cider.nvim

[![Tests](https://github.com/bbatsov/cider.nvim/actions/workflows/test.yml/badge.svg)](https://github.com/bbatsov/cider.nvim/actions/workflows/test.yml)

A Clojure development environment for Neovim, in the spirit of
[CIDER](https://cider.mx). It talks to an [nREPL](https://nrepl.org) server
and needs only the ops that come with nREPL, so there's no middleware to
install and nothing to configure. When the server has
[cider-nrepl](https://github.com/clojure-emacs/cider-nrepl), a few things
use it and are better for it.

![cider.nvim: evaluating code from a Clojure buffer, the docs of a function, and the REPL](doc/images/overview.gif)

It's young, and it covers the basics:

- starting an nREPL server for your project and connecting to it
- a proper REPL, with a prompt, streaming output, multi-line input,
  interrupts and a history
- evaluating the form at the cursor, the top-level form, the selection or
  the whole buffer, with the result next to the code
- macroexpansion, in a buffer where you can expand further
- running `clojure.test` tests, with the failures in the quickfix list and
  next to the code
- completion, documentation and jumping to definitions, answered by the
  REPL through Neovim's LSP client

The docs are at <https://bbatsov.github.io/cider.nvim/>, and in Neovim under
`:help cider`.

## Installation

cider.nvim needs Neovim 0.12 or newer, and has no dependencies. With
Neovim's own plugin manager:

```lua
vim.pack.add({ "https://github.com/bbatsov/cider.nvim" })
```

With lazy.nvim:

```lua
{ "bbatsov/cider.nvim" }
```

## A taste of it

Open a file of your project and start a REPL for it:

```vim
:CiderJackIn
```

That starts an nREPL server (with the Clojure CLI, Leiningen or babashka,
whichever the project uses) and opens the REPL. `:CiderConnect` connects
to a server that's already running. In a Clojure buffer:

| Key               | What it does                                  |
|-------------------|-----------------------------------------------|
| `<LocalLeader>eb` | Load the buffer                               |
| `<LocalLeader>ee` | Evaluate the form at the cursor               |
| `<LocalLeader>er` | Evaluate the top-level form                   |
| `<LocalLeader>z`  | Switch to the REPL                            |
| `K`               | Show the docs of the symbol at the cursor     |
| `C-]`             | Jump to its definition                        |
| `C-x C-o`         | Complete                                      |

The docs have the rest:
[the REPL](https://bbatsov.github.io/cider.nvim/docs/repl/),
[evaluation](https://bbatsov.github.io/cider.nvim/docs/evaluation/),
[running tests](https://bbatsov.github.io/cider.nvim/docs/testing/),
[completion, docs and definitions](https://bbatsov.github.io/cider.nvim/docs/code-intelligence/),
and a page for people [coming from
CIDER](https://bbatsov.github.io/cider.nvim/docs/coming-from-cider/).

## Background

I've been using Emacs for over 20 years, and I've been working on CIDER for
most of the time it has existed. In 2025 I decided to [take another look at
Vim and Neovim](https://batsov.com/articles/2025/05/20/rediscovering-vim/),
mostly because I was curious, and I've been spending a lot of time with them
ever since. At some point I started to wonder what CIDER would look like in
Neovim, and I finally decided it might be worth it to develop an "official"
port.

Feature parity with CIDER for Emacs is not a goal for me at this point. This
is a small plugin that does the basics with plain nREPL, and a bit more
with cider-nrepl. We'll see how
things go from here, especially if other people are interested in the
project. The [roadmap](ROADMAP.md) has a few ideas.

## Hacking

`make test` runs the tests. It needs [babashka](https://babashka.org), which
provides the nREPL server the tests talk to. See
[CONTRIBUTING.md](.github/CONTRIBUTING.md) for more.

## License

Copyright © 2026 Bozhidar Batsov and contributors.

Distributed under the MIT License. See [LICENSE](LICENSE) for details.
