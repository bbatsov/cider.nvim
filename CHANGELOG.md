# Changelog

## main (unreleased)

### New features

- Add an nREPL client that needs nothing but the ops built into nREPL.
- Add a REPL buffer with streaming output, multi-line input, a namespace prompt, interrupts, stdin and a persistent history.
- Evaluate the form at the cursor, the top-level form, the selection or the whole buffer, with the result shown next to the code.
- Provide completion, documentation, signature help and jumping to definitions through a language server that answers from the REPL.
- [#1](https://github.com/bbatsov/cider.nvim/pull/1): Indent the lines of a form typed at the REPL's prompt like in a Clojure buffer.
