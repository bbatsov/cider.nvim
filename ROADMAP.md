# Roadmap

cider.nvim covers the basics today: starting a server, a REPL, evaluation,
macroexpansion, completion, documentation and definitions, all with the
ops that come with nREPL. This is where it's likely to go from here. It's a
plan and not a promise, and it'll change with what people ask for.

The rule so far is that everything works with a plain nREPL server. Much of
what's below keeps to it, as nREPL and Clojure itself (`clojure.repl`,
`clojure.test`, `clojure.pprint`) can do more than we use today.

## 0.1: a first release

What's there made solid, plus the things you reach for every day.

- Running tests: the test at the cursor, a namespace, the whole project,
  with the failures in the quickfix list.
- Evaluations that wait their turn. One that's sent while its namespace
  is still being loaded fails today, as nREPL looks for the namespace when
  the request arrives.
- A limit on how much the REPL keeps, as a long session's output adds up.
- Jumping into a jar on Linux. The location is right, but in CI the zip
  plugin opened an empty buffer for it.
- Trying tree-sitter highlighting in the REPL for real.

Running tests is where
[cider-nrepl](https://github.com/clojure-emacs/cider-nrepl) does a much
better job than anything we can evaluate ourselves. The plan is the one
macroexpansion follows: use its ops when the server has them, and fall back
to a plain eval (`clojure.test`) when it doesn't, so that the rule above
still holds. `:CiderJackIn` adds cider-nrepl to the servers it starts.

## 0.2: more of the same

- `apropos` and `source`, with a plain eval.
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

More on top of cider-nrepl, when it's there: the inspector, the debugger,
richer stack traces, tracing, find references. These are what make CIDER what
it is, and each of them is a lot of UI. Whether they come depends mostly on
how much interest there is in the project.

## The site and the docs

- A recording for each feature, next to the overview.
- A look that's more at home in Vim.
- The help file generated from the same source as the site's docs, so that
  they always say the same thing.
