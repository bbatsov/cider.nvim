---
title: Completion, docs and definitions
weight: 50
description: The language server inside cider.nvim, which answers from the REPL.
---

While you're connected, cider.nvim runs a small language server inside
Neovim. It doesn't analyze your code. It asks the REPL, so it knows
everything that's loaded there, including what you evaluated a moment ago.

The server is attached to Clojure buffers and to the REPL, under the name
`cider`. What you already have set up for LSP works with it: the default
keys, your own mappings and your plugins.

## Completion

`C-x C-o` completes the symbol before the cursor. A completion plugin that
has LSP as a source gets the candidates too.

Candidates come with their type and their namespace, and with their docs
when the completion menu asks for them. Aliases work, so `str/jo` completes
to `str/join` when the namespace has `clojure.string` as `str`.

When the server has
[cider-nrepl](https://github.com/clojure-emacs/cider-nrepl), completion
knows a lot more: the locals of the form you're in, keywords, and the
methods of what they're called on, so `(.toUp "abc")` completes to
`.toUpperCase`.

### Completion plugins

In Clojure buffers [blink.cmp](https://github.com/saghen/blink.cmp) and
[nvim-cmp](https://github.com/hrsh7th/nvim-cmp) (with
[cmp-nvim-lsp](https://github.com/hrsh7th/cmp-nvim-lsp)) need nothing
extra. The REPL is a prompt buffer, though, and both leave those alone by
default.

blink.cmp completes in the REPL as it is. It adds `()` after a function
there, as it doesn't know that the REPL is for Clojure, so turn that off:

```lua
require("blink.cmp").setup({
  completion = {
    accept = { auto_brackets = { blocked_filetypes = { "cider-repl" } } },
  },
})
```

nvim-cmp has to be told to complete in the REPL:

```lua
require("cmp").setup.filetype("cider-repl", { enabled = true })
```

`<CR>` in the REPL is cider.nvim's (it submits the form), so accept a
candidate with another key there, e.g. `C-y`.

## Documentation

`K` shows the arglists and the docstring of the symbol at the cursor:

```
clojure.string/join
([coll] [separator coll])

Returns a string of all elements in coll, as returned by (seq coll),
separated by an optional separator.
```

`C-s` in Insert mode shows the arglists of the function you're calling.

With cider-nrepl both know Java as well. `K` on `String/valueOf` shows its
overloads with their types, its Javadoc and a link to it online, and `C-s`
shows the types of the arguments. That one takes cider-nrepl 0.66, which
`:CiderJackIn` doesn't start yet, and older versions show the arguments
without their types. Special forms get their docs too, and
vars their "see also" list.

## Definitions

`C-]` jumps to the definition of the symbol at the cursor, and `C-t` takes
you back. A mapping of yours for `vim.lsp.buf.definition()` does the same.

Definitions in the jars of your dependencies open too, with the
zip plugin that comes with Neovim.

With cider-nrepl `C-]` on a Java class or one of its members opens its
source, when the sources of the JDK (or the sources jar of the library) are
there.

babashka reports the files of its built-in vars as relative paths, so
there's nowhere to jump for those.

## Namespaces that aren't loaded

A namespace doesn't exist in the REPL until its file has been loaded. Until
then symbols are looked up in the `user` namespace, so `clojure.core` still
completes, but the aliases of the file don't. [Load the
buffer](../evaluation/#namespaces) to get the rest.

## With clojure-lsp

With another language server attached to the buffer there are two places
an answer can come from. clojure-lsp knows your code from reading it, and
the REPL knows the program that's running. When you're connected, the REPL
goes first:

| | Comes from |
|---|---|
| Docs (`K`) | The REPL. The other server, when the REPL doesn't know the symbol. |
| Definitions | The REPL. The other server, when the REPL doesn't know the symbol. |
| Signature help | The REPL. The other server, when the REPL doesn't know the function. |
| Completion | Both. A candidate that both have shows up once. |
| Everything else (references, rename, diagnostics, formatting) | The other server, as always. |

Completion is the exception, because each side knows things the other
doesn't. Only clojure-lsp knows the code you haven't loaded yet (and
without cider-nrepl the locals), and only the REPL knows what you've
defined at the prompt.

The REPL doesn't know a symbol when its namespace isn't loaded, so load the
file (`<LocalLeader>eb`) to get the REPL's answers for it.

Here's how it works. Neovim asks every server that says it has docs,
definitions or signatures, and shows all the answers it gets. To get you a
single answer, cider.nvim makes the other servers stop saying so for as
long as you're connected, and asks them itself when it has to. They get a
second to answer. After `:CiderQuit` everything is back the way it was.

That's done only to servers that have no buffers but Clojure ones.
Something that's attached to all kinds of buffers, like a spell checker,
is left alone and keeps answering next to the REPL.
