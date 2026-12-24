# Roadmap

cider.nvim covers the basics today: starting a server, a REPL, evaluation,
macroexpansion, running tests, completion, documentation and definitions,
all with the ops that come with nREPL. This is where it's likely to go from
here. It's a plan and not a promise, and it'll change with what people ask
for.

The rule so far is that everything works with a plain nREPL server. Much of
what's below keeps to it, as nREPL and Clojure itself (`clojure.repl`,
`clojure.test`, `clojure.pprint`) can do more than we use today.

## 0.1: a first release

What's there made solid, plus the things you reach for every day. That part
is done, and what's left is the release itself.

Completion, docs, macroexpansion and running tests use
[cider-nrepl](https://github.com/clojure-emacs/cider-nrepl) when the server
has it, and what comes with nREPL when it doesn't, so that the rule above still
holds. That's the plan for whatever else it does better than we can.
`:CiderJackIn` adds cider-nrepl to the servers it starts.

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

Highlighting only the code in the REPL. Today everything there is
highlighted as Clojure (with tree-sitter when you have the parser), and the
output is no code: a single `"` in something that got printed changes the
colors of what comes after it. Neovim has no public way yet to parse just
parts of a buffer.

## The site and the docs

- A recording for each feature, next to the overview.
- A look that's more at home in Vim.
- The help file generated from the same source as the site's docs, so that
  they always say the same thing.
