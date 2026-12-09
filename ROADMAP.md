# Roadmap

cider.nvim covers the basics today: a REPL, evaluation, completion,
documentation and definitions, all with the ops that come with nREPL. This
is where it's likely to go from here. It's a plan and not a promise, and
it'll change with what people ask for.

The rule so far is that everything works with a plain nREPL server. Much of
what's below keeps to it, as nREPL and Clojure itself (`clojure.repl`,
`clojure.test`, `clojure.pprint`) can do more than we use today.

## 0.1: a first release

What's there, made solid.

- A busy indicator in the REPL. The next prompt shows up before the
  evaluation is done, so nothing says that something is still running.
- Results that don't fit next to the code: pretty-printed with nREPL's own
  print middleware, cut off at a size limit, and shown in a window of
  their own on demand.
- Output in batches. Every message from the server is a separate change to
  the REPL's buffer today, which gets slow with tens of thousands of
  printed lines. Decoding a single huge response is slow for the same kind
  of reason.
- The stack trace of the last error on demand (`*e` and `clojure.repl/pst`).
- An operator for evaluating a motion or a text object.
- Clearing the REPL, and bringing an earlier input back to the prompt.
- Better indentation for the lines of a form typed at the prompt.
- `:checkhealth cider`.
- Tests on a JVM nREPL server in CI, next to babashka, and on macOS.
- Trying it for real with clojure-lsp, tree-sitter highlighting in the
  REPL, and the popular completion plugins.

## 0.2: the things you reach for every day

- Starting the server from Neovim (CIDER's jack-in), for Clojure CLI,
  Leiningen and babashka projects.
- Running tests: the test at the cursor, a namespace, the whole project,
  with `clojure.test` and the failures in the quickfix list.
- Macroexpansion, `apropos` and `source`, all with a plain eval.
- Evaluating into a comment, and sending a form to the REPL's prompt.
- Namespaces: reloading one, and the list of what's loaded.
- An interrupt that says what it interrupted, and a timeout for
  evaluations started from a source buffer.

## 0.3: more than one REPL

- More than one connection, and a way to say which one a buffer uses.
- A session for tooling, apart from the one that evaluates your code.
- ClojureScript. Once a ClojureScript REPL runs in the session most things
  should work, but starting one (shadow-cljs, figwheel) needs some help.
- Other nREPL servers: nbb, Basilisp and friends. Nothing here is tied to
  the JVM on purpose, but nobody has tried them.

## Later, maybe

Optional features on top of
[cider-nrepl](https://github.com/clojure-emacs/cider-nrepl), when it's
there: the inspector, the debugger, richer stack traces, the test runner
with its diffs, tracing, find references. These are what make CIDER what
it is, and each of them is a lot of UI. Whether they come depends mostly on
how much interest there is in the project.

## The site and the docs

- A recording for each feature, next to the overview.
- A look that's more at home in Vim.
- The help file generated from the same source as the site's docs, so that
  they always say the same thing.
