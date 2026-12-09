# Working on cider.nvim

A Clojure development environment for Neovim, in the spirit of CIDER. It
needs Neovim 0.12 and has no dependencies. It uses only the ops that come
with nREPL (`eval`, `load-file`, `interrupt`, `stdin`, `lookup`,
`completions`), never middleware.

## Where things are

- `lua/cider/bencode.lua`, `lua/cider/nrepl.lua`: the wire format and the
  client. One TCP connection, one session, responses routed by message id.
- `lua/cider/parse.lua`: a reader that knows delimiters, strings, character
  literals and comments, and nothing else. It finds the form at the cursor,
  tells whether the REPL's input is complete, and reads the `ns` form.
  There's no tree-sitter in the logic, on purpose: the Clojure parser
  doesn't come with Neovim.
- `lua/cider/repl.lua`: the REPL, a prompt buffer.
- `lua/cider/eval.lua`: evaluation from source buffers.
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

The tests share one server, so namespaces outlive a test.
`helper.source_buffer()` gives each test a namespace of its own.

## Things that bit us

- `prompt_appendbuf()` is documented to append whole lines, but in 0.12 it
  joins the text onto the last line of output. The REPL inserts lines with
  `nvim_buf_set_lines()` instead.
- An `expr` mapping in Insert mode can run before the last typed character
  is in the buffer. The REPL's `<CR>` is a regular Lua mapping.
- nREPL checks that an eval's `ns` exists when the request arrives, not when
  it runs, so an eval sent right after a `load-file` of a new namespace can
  fail with `namespace-not-found`.
- babashka doesn't ask for stdin (`need-input`), and reports the files of
  built-in vars as relative paths. Check stdin and jumping into jars on a
  JVM server.
- An in-process LSP server has to call `dispatchers.on_exit` when it gets
  the `exit` notification, or the client never goes away.
