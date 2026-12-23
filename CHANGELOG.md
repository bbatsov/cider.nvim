# Changelog

## main (unreleased)

### New features

- Add an nREPL client that needs nothing but the ops built into nREPL.
- Add a REPL buffer with streaming output, multi-line input, a namespace prompt, interrupts, stdin and a persistent history.
- Evaluate the form at the cursor, the top-level form, the selection or the whole buffer, with the result shown next to the code.
- Provide completion, documentation, signature help and jumping to definitions through a language server that answers from the REPL.
- [#1](https://github.com/bbatsov/cider.nvim/pull/1): Work next to other language servers (e.g. clojure-lsp): docs, definitions and signature help come from the REPL and from the other server only when the REPL has nothing, and completion comes from both without duplicates.
- [#1](https://github.com/bbatsov/cider.nvim/pull/1): Say in the REPL that an evaluation is still running when it takes more than a moment.
- [#1](https://github.com/bbatsov/cider.nvim/pull/1): Add `:CiderReplClear` and `<C-l>` in the REPL, which clear it.
- [#1](https://github.com/bbatsov/cider.nvim/pull/1): Pretty-print the values in the REPL, and cut them off after 1 MB.
- [#1](https://github.com/bbatsov/cider.nvim/pull/1): Add `:CiderLastError` (`<LocalLeader>se`), which prints the stack trace of the last error.
- [#1](https://github.com/bbatsov/cider.nvim/pull/1): Add an operator, `<LocalLeader>E`, that evaluates what a motion moves over.
- [#1](https://github.com/bbatsov/cider.nvim/pull/1): Add `:checkhealth cider`.
- [#1](https://github.com/bbatsov/cider.nvim/pull/1): Indent the lines of a form typed at the REPL's prompt like in a Clojure buffer.
- [#2](https://github.com/bbatsov/cider.nvim/pull/2): Complete in the REPL with blink.cmp, which leaves prompt buffers alone unless they ask for it.
- [#3](https://github.com/bbatsov/cider.nvim/pull/3): Add `:CiderJackIn`, which starts an nREPL server for the project (with the Clojure CLI, Leiningen or babashka) and connects to it.
- [#4](https://github.com/bbatsov/cider.nvim/pull/4): Add `:CiderMacroexpand` (`<LocalLeader>mm`) and `:CiderMacroexpandAll` (`<LocalLeader>ma`), which show the expansion of the form at the cursor in a buffer where it can be expanded further.
- [#4](https://github.com/bbatsov/cider.nvim/pull/4): Add cider-nrepl to the Clojure CLI and Leiningen servers that `:CiderJackIn` starts, unless `g:cider_inject_cider_nrepl` is `false`.
- [#5](https://github.com/bbatsov/cider.nvim/pull/5): Add `:CiderTest` (`<LocalLeader>tt`), `:CiderTestNs` (`<LocalLeader>tn`) and `:CiderTestAll` (`<LocalLeader>ta`), which run `clojure.test` tests in the REPL and put the failures in the quickfix list and next to the code.
- [#6](https://github.com/bbatsov/cider.nvim/pull/6): Use cider-nrepl's `cider/complete` and `cider/info` when the server has them, so completion knows the locals, keywords and Java methods, and docs, definitions and signature help cover Java classes and their members.
- [#6](https://github.com/bbatsov/cider.nvim/pull/6): Give completion plugins the docs of the selected candidate.
- [#8](https://github.com/bbatsov/cider.nvim/pull/8): Run evaluations one at a time and in the order they were sent, so evaluating a form right after loading its buffer no longer fails with a missing namespace.

### Changes

- [#8](https://github.com/bbatsov/cider.nvim/pull/8): Interrupting also drops the evaluations, buffer loads and test runs that wait for the running one.
- [#9](https://github.com/bbatsov/cider.nvim/pull/9): Keep only the last 10000 lines of output in the REPL (see `g:cider_repl_max_lines`), and turn off undo there.
- [#1](https://github.com/bbatsov/cider.nvim/pull/1): Show only the first 200 characters of a result next to the code.
- [#1](https://github.com/bbatsov/cider.nvim/pull/1): Write the output to the REPL in batches, which makes programs that print a lot much faster to follow.

### Bugs fixed

- [#10](https://github.com/bbatsov/cider.nvim/pull/10): Fix jumping to a definition in a jar opening an empty buffer on Neovim 0.13.
