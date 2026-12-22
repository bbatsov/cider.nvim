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
| `cider-macroexpand-1` (`C-c C-m`)             | `<LocalLeader>mm`                   |
| `cider-macroexpand-all` (`C-c M-m`)           | `<LocalLeader>ma`                   |
| `cider-test-run-test` (`C-c C-t t`)           | `<LocalLeader>tt`                   |
| `cider-test-run-ns-tests` (`C-c C-t n`)       | `<LocalLeader>tn`                   |
| `cider-test-run-project-tests` (`C-c C-t p`)  | `<LocalLeader>ta`                   |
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
- cider.nvim needs only the ops that come with nREPL. `:CiderJackIn` adds
  cider-nrepl to the server it starts, and completion, docs, macroexpansion
  and the tests use it when it's there, but everything works without it
  too.
- There's no test report buffer. Failed tests go to the quickfix list and
  show up next to the code as diagnostics, and the REPL has the details.
- Completion, docs and definitions go through Neovim's LSP client, so they
  look and behave like they do for every other language you use.
- The REPL keeps a log of what you evaluate from source buffers: the first
  line of the code, then its output and its value.

## What isn't there

Most of what needs cider-nrepl: the debugger, the inspector, stack trace
buffers, tracing, the namespace browser and the rest. Some of these may
come later.

Also missing for now: ClojureScript, more than one connection, and
evaluating to a comment or to the REPL's prompt.
