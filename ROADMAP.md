# Roadmap

cider.nvim is a prototype that covers the basics: a REPL, evaluation,
completion, documentation and definitions, all on top of the ops that come
with nREPL. This is what's likely to come next, in no particular order. It's
a list of ideas, not a promise.

## Soon

- Recordings on the site, and a look that's more at home in Vim.
- A busy indicator in the REPL, as the next prompt shows up before the
  evaluation is done.
- An operator for evaluating a motion or a text object.
- Pretty-printed results, in a window of their own when they're big.
- Starting the nREPL server from Neovim (CIDER's jack-in).
- ClojureScript. It should mostly work once a ClojureScript REPL is
  running in the session, but nobody has tried it yet.

## Later

- More than one connection, and a way to pick the one a buffer uses.
- Optional features built on [cider-nrepl](https://github.com/clojure-emacs/cider-nrepl)
  when it's there: the test runner, the inspector, stack traces, macro
  expansion.
