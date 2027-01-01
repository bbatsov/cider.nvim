# Working on cider.nvim

A Clojure development environment for Neovim, in the spirit of CIDER. It
needs Neovim 0.12 and has no dependencies. It needs only the ops that come
with nREPL (`eval`, `load-file`, `interrupt`, `stdin`, `lookup`,
`completions`). Where cider-nrepl has an op that does something better
(completion, info, macroexpansion, running tests), it's used when the
server has it, with nREPL's own op or an eval as the fallback. Nothing may need it.

## Where things are

- `lua/cider/bencode.lua`, `lua/cider/nrepl.lua`: the wire format and the
  client. One TCP connection, one session, responses routed by message id.
- `lua/cider/parse.lua`: a reader that knows delimiters, strings, character
  literals and comments, and nothing else. It finds the form at the cursor,
  tells whether the REPL's input is complete, and reads the `ns` form.
  There's no tree-sitter in the logic, on purpose: the Clojure parser
  doesn't come with Neovim.
- `lua/cider/init.lua`: the connection and its REPL, and what the commands
  call. `lua/cider/health.lua`: `:checkhealth cider`.
- `lua/cider/jack_in.lua`: starts the nREPL server of a project and
  connects to it.
- `lua/cider/repl.lua`: the REPL, a prompt buffer. `indent/cider-repl.vim`
  indents what's typed there.
- `lua/cider/eval.lua`: evaluation from source buffers.
- `lua/cider/macroexpand.lua`: macroexpansion, in a buffer of its own.
- `lua/cider/test.lua`: running tests, with the failures in the quickfix
  list and as diagnostics.
- `lua/cider/lsp.lua`: a language server that runs inside Neovim and answers
  from the nREPL connection. Completion, hover, signature help and
  definitions go through it, so there's no UI of our own for them.
- `plugin/cider.lua`: the commands. `ftplugin/clojure.lua`: the mappings.
- `doc/cider.txt`: the help file. `site`: the site, built with Hugo, with
  the docs in `site/content/docs`. The README stays short and points there.
  A feature gets documented in both the help file and the site.

## Tests

`make test` runs everything in `test/*_test.lua` with `test/run.lua`, a
runner of our own. It needs babashka, which is the nREPL server the tests
talk to.

Tests of anything interactive go through `helper.nvim()`, which starts a
second Neovim and drives it over RPC. Typing has to go through the real
input loop: keys fed to a headless Neovim from a `-l` script never reach
Insert mode.

`make test-jvm` runs the same tests against nREPL on the JVM (it takes the
Clojure CLI), plus the ones for what babashka doesn't do, which are inside
`if helper.jvm`. Run it after changing anything about stdin or definitions.

`make test-cider` is `make test-jvm` with cider-nrepl in the server. Run
it after changing anything that has an op of cider-nrepl's and a fallback,
and run `make test-jvm` for the fallback. A recent babashka has some of
those ops as well (`cider/macroexpand`, `cider/test`, `cider/info`,
`cider/complete`), so `make test` doesn't say much about the fallback.
babashka's take few of the options, though: its `cider/info` has no views
and its `cider/complete` no context.

The tests with a real clojure-lsp (`test/clojure_lsp_test.lua`) run when
it's installed, and those with blink.cmp and nvim-cmp
(`test/completion_plugins_test.lua`) after `make deps` has fetched them
into `.deps`. Otherwise they're skipped, and say so. Run them after
changing anything in `lua/cider/lsp.lua`.

The tests share one server, so namespaces outlive a test.
`helper.source_buffer()` gives each test a namespace of its own.

## Looking at it

The tests can't see colors, windows or menus. `dev/look.sh` can: it runs a
tape (keys to type, see the docstring of `site/casts/record.py`) in a real
terminal, with Neovim, this checkout of the plugin and a babashka nREPL
server in a copy of `site/casts/demo`, and writes what was on the screen as
PNGs to read:

    dev/look.sh my.tape /tmp/look 4.5 12

That gives `/tmp/look/last.png` and a frame for each second asked for. A
tape that waits for something that never shows up leaves a
`look.cast.failed`, which `site/casts/frame-at.sh` renders too. The Neovim
in there has the config in `site/casts/init.lua` and `,` as the local
leader.

Do this after changing anything visible, and before saying that it works.

## Recordings

`site/casts` has a tape for each recording on the site, and
`site/casts/record-all.sh` records them into `site/static/casts` and makes
the README's GIF in `doc/images`. Record again after changing what a tape
shows, and look at a few frames of the result.

## Releases

The version is in `lua/cider/init.lua` (`M.version`), the header of
`doc/cider.txt` and the heading of the release in `CHANGELOG.md`, and a
test checks that they agree. The tag is the version with a `v` in front,
and the site takes the current release from the latest GitHub release,
whose notes are that version's part of the changelog.

## Reviews

[CodeRabbit](https://coderabbit.ai) reviews pull requests, by
`.coderabbit.yaml`: what to look for in each part of the code, and checks
for the CHANGELOG entry, the tests, the docs, new dependencies and
anything that needs cider-nrepl. A rule added here that a reviewer could
check goes there too.

## Things that bit us

- `prompt_appendbuf()` is documented to append whole lines, but in 0.12 it
  joins the text onto the last line of output. The REPL inserts lines with
  `nvim_buf_set_lines()` instead.
- An `expr` mapping in Insert mode can run before the last typed character
  is in the buffer. The REPL's `<CR>` is a regular Lua mapping.
- nREPL checks that an eval's `ns` exists when the request arrives, not when
  it runs, so an eval sent right after a `load-file` of a new namespace
  would fail with `namespace-not-found`. The client holds back what's
  sent with `in_turn` (evaluations, loading a file, running tests) until
  the one before it is done.
- A successful `interrupt` makes nREPL forget what the session had
  waiting, and those requests never get a `done`. That's one more reason
  for them to wait in the client.
- An `interrupt` that arrives before its evaluation has started is answered
  with `session-idle`, and the evaluation runs on. The client sends it
  again.
- babashka doesn't ask for stdin (`need-input`), and reports the files of
  built-in vars as relative paths. The tests for stdin and for jumping
  into jars only run with `make test-jvm`.
- babashka's `cider/test-all` finds no tests, as it knows of no project.
  The tests of everything loaded are run with an eval then.
- Neovim keeps the cursor's column when it jumps to a line, so the cursor
  is often in the indentation of a form and not on it. Evaluation treats
  that as being on the line's first character.
- Keys sent to a child Neovim all at once are read in one go, and
  `TextChangedI` doesn't fire for each of them. nvim-cmp goes by that
  event, so the tests for it type a key at a time.
- Neovim 0.13 has a new zip plugin, and a file in a jar is
  `zip://{jar}/{path}` for it. For the old one it's `zipfile://{jar}::{path}`,
  and that name gives an empty buffer in 0.13. CI's stable Neovim is newer
  than the one you have more often than you'd think.
- An in-process LSP server has to call `dispatchers.on_exit` when it gets
  the `exit` notification, or the client never goes away.
