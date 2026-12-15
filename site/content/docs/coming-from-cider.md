---
title: Coming from CIDER
weight: 60
description: The commands you know from CIDER for Emacs, what they're called here, and what isn't there.
---

cider.nvim tries to stay close to [CIDER](https://cider.mx) in spirit. You
connect to an nREPL server, you get a REPL, and you spend most of your time
evaluating code from source buffers. The keys are Vim's, though.

## What you know, and where it is

| CIDER                                         | cider.nvim                          |
|-----------------------------------------------|-------------------------------------|
| `cider-jack-in`                               | `:CiderJackIn`                      |
| `cider-connect`                               | `:CiderConnect`                     |
| `cider-quit`                                  | `:CiderQuit`                        |
| `cider-eval-last-sexp` (`C-x C-e`)            | `<LocalLeader>ee`, the form at the cursor |
| `cider-eval-defun-at-point` (`C-c C-c`)       | `<LocalLeader>er`                   |
| `cider-eval-region`                           | `<LocalLeader>e` in Visual mode     |
| `cider-load-buffer` (`C-c C-k`)               | `<LocalLeader>eb`                   |
| `cider-interrupt` (`C-c C-b`)                 | `<LocalLeader>ei`, `C-c` in the REPL |
| `cider-switch-to-repl-buffer` (`C-c C-z`)     | `<LocalLeader>z`                    |
| `cider-repl-set-ns` (`C-c M-n n`)             | `<LocalLeader>sn`                   |
| `cider-doc` (`C-c C-d d`)                     | `K`                                 |
| `cider-find-var` (`M-.`)                      | `C-]`                               |
| `cider-pop-back` (`M-,`)                      | `C-t`                               |
| Completion                                    | `C-x C-o`, or your completion plugin |
| Eldoc                                         | `C-s` in Insert mode                |
| `M-p` and `M-n` in the REPL                   | The same                            |

## What's the same

- Evaluating the top-level form inside a `(comment ...)` evaluates the form
  you're in, as with `clojure-toplevel-inside-comment-form`.
- Results show up next to the code, and what the code prints goes to the
  REPL.
- `Enter` in the REPL only submits a complete form.
- Code is evaluated in the namespace of its file.

## What's different

- There's no "last sexp". The cursor is on a form in Vim, not after it, so
  `<LocalLeader>ee` evaluates the innermost form around the cursor.
- cider.nvim uses only the ops that come with nREPL. It doesn't inject
  cider-nrepl, and doesn't use it when it's there.
- Completion, docs and definitions go through Neovim's LSP client, so they
  look and behave like they do for every other language you use.
- The REPL keeps a log of what you evaluate from source buffers: the first
  line of the code, then its output and its value.

## What isn't there

Everything that needs cider-nrepl: the debugger, the inspector, the test
runner, stack trace buffers, macroexpansion, tracing, the namespace browser
and the rest. Some of these may come later as optional features.

Also missing for now: ClojureScript, more than one connection, and
evaluating to a comment or to the REPL's prompt.
