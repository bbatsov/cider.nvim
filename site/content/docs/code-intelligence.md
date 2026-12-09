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

Candidates come with their type and their namespace. Aliases work, so
`str/jo` completes to `str/join` when the namespace has `clojure.string`
as `str`.

## Documentation

`K` shows the arglists and the docstring of the symbol at the cursor:

```
clojure.string/join
([coll] [separator coll])

Returns a string of all elements in coll, as returned by (seq coll),
separated by an optional separator.
```

`C-s` in Insert mode shows the arglists of the function you're calling.

## Definitions

`C-]` jumps to the definition of the symbol at the cursor, and `C-t` takes
you back. A mapping of yours for `vim.lsp.buf.definition()` does the same.

Definitions in the jars of your dependencies open too, with the
zip plugin that comes with Neovim.

babashka reports the files of its built-in vars as relative paths, so
there's nowhere to jump for those.

## Namespaces that aren't loaded

A namespace doesn't exist in the REPL until its file has been loaded. Until
then symbols are looked up in the `user` namespace, so `clojure.core` still
completes, but the aliases of the file don't. [Load the
buffer](../evaluation/#namespaces) to get the rest.

## With clojure-lsp

If clojure-lsp is attached to the buffer as well, both servers answer. You
get candidates from both, and `K` shows what each of them has to say. This
combination hasn't been tested much yet.
