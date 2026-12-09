---
title: Evaluating code
weight: 40
description: Evaluating forms, selections and buffers, where the results go, and the mappings.
---

Most of the time you don't type in the REPL. You evaluate code from the
buffer you're editing.

## Mappings

Clojure buffers get these mappings:

| Mapping            | What it does                                     |
|--------------------|--------------------------------------------------|
| `<LocalLeader>ee`  | Evaluate the form at the cursor                  |
| `<LocalLeader>er`  | Evaluate the top-level form at the cursor        |
| `<LocalLeader>e`   | Evaluate the selection, in Visual mode           |
| `<LocalLeader>E`   | Evaluate what a motion moves over                |
| `<LocalLeader>eb`  | Load the buffer                                  |
| `<LocalLeader>ei`  | Interrupt the running evaluation                 |
| `<LocalLeader>se`  | Print the stack trace of the last error          |
| `<LocalLeader>sn`  | Switch the REPL to the namespace of the buffer   |
| `<LocalLeader>z`   | Switch to the REPL                               |

The form at the cursor is the innermost list, vector, map or set around it.

`<LocalLeader>E` is an operator, so it takes a motion or a text object:
`<LocalLeader>Ea(` evaluates the list around the cursor, `<LocalLeader>Eip`
the paragraph, and `<LocalLeader>E_` the line.

To define your own mappings, set `vim.g.cider_no_mappings = true` and map
the functions yourself, for instance in `after/ftplugin/clojure.lua`:

```lua
local eval = require("cider.eval")

vim.keymap.set("n", "<C-c><C-c>", function() eval.form(true) end, { buffer = true })
vim.keymap.set("n", "<C-c><C-e>", function() eval.form(false) end, { buffer = true })
vim.keymap.set("x", "<C-c><C-e>", eval.selection, { buffer = true })
vim.keymap.set("n", "<C-c><C-k>", eval.buffer, { buffer = true })
```

## Results

The result shows up after the code, at the end of the form's last line. It
stays there until you change the buffer or evaluate something else. An
error shows up in the same place.

The REPL gets the result too, under the first line of the code you
evaluated, together with everything the code printed. Next to the code you
get one line of the result, and only its first 200 characters. All of it is
in the REPL, printed on several lines when it's long.

## Errors

An error shows up next to the code and in the REPL, as the message of the
exception. `<LocalLeader>se`, or `:CiderLastError`, prints the stack trace
of the last one in the REPL. That's `(clojure.repl/pst *e)`, so you can
type it at the prompt as well.

## Namespaces

Code is evaluated in the namespace that its file declares, so that
namespace has to exist in the REPL. Load the buffer once with
`<LocalLeader>eb` and you're set. Until then cider.nvim tells you that the
namespace isn't loaded.

The `ns` form itself can always be evaluated.

Loading a buffer sends its text with the `load-file` op, so what gets loaded
is what's in the buffer, saved or not. Vars get the right file and line, and
that's what makes [jumping to definitions](../code-intelligence/#definitions)
work for your own code.

## Comment forms

Forms right inside a top-level `(comment ...)` count as top-level forms:

```clojure
(comment
  (greet "nvim")
  (/ 1 0))
```

With the cursor in `(greet "nvim")`, `<LocalLeader>er` evaluates just that
form, and not the whole `comment`.

## Colors

The highlight groups are `CiderResult` and `CiderResultError`.
