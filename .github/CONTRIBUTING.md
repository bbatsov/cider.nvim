# Contributing

Bug reports and pull requests are welcome on
[GitHub](https://github.com/bbatsov/cider.nvim).

## Reporting a bug

Say which Neovim (`nvim --version`) and which nREPL server you're using
(the first lines of the REPL have its versions), and what you did. Check
that the problem is still there with a minimal config:

```shell
nvim --clean --cmd "set rtp^=/path/to/cider.nvim"
```

## Changing the code

- `make test` runs the tests. They need [babashka](https://babashka.org),
  as they talk to its nREPL server. `make test-jvm` runs them against nREPL
  on the JVM and `make test-cider` with cider-nrepl in it (both take the
  Clojure CLI). `make deps` fetches the completion plugins that some of the
  tests try the plugin with.
- A change in behavior comes with a test. Most tests drive a real Neovim
  connected to a real server, so they're easy to write for anything a user
  can do.
- The tests can't see what the screen looks like. `dev/look.sh` runs a
  script of keys in a real terminal and gives you screenshots of it.
- cider.nvim needs only the ops that come with nREPL. An op of
  [cider-nrepl](https://github.com/clojure-emacs/cider-nrepl) can be used
  when the server has it, as long as there's a fallback that does without.
- Add a line to the [changelog](../CHANGELOG.md) for anything users will
  notice, and update the docs: the help file in `doc/cider.txt` and the
  site in `site/content/docs`.
