---
title: The REPL
weight: 30
description: Typing at the prompt, output, interrupts, standard input and the history.
---

The REPL is a regular Neovim buffer with a prompt at the bottom. The prompt
shows the current namespace. Everything above it is the session so far,
which you can move around in, search and yank from, but not change.

`:CiderRepl` takes you to the REPL from anywhere, and so does
`<LocalLeader>z` in a Clojure buffer.

## Typing

`Enter` evaluates the input when it's a complete form. When a
delimiter or a string is still open, it starts a new line instead, so
you can type a form of several lines without thinking about it:

```
user=> (defn greet [name]
         (str "Hello, " name "!"))
#'user/greet
```

`Enter` does the same in Normal mode, so you can go back, fix the form with
the usual Vim commands and submit it from where you are.

## Output

Output is a stream. What your code prints shows up above the prompt as it
arrives, even while you're typing the next form. Values come after it, and
errors are highlighted.

A long value is pretty-printed, on as many lines as it takes. No more than
1 MB of a value gets printed, and the REPL says so when it cuts one off.
That's what keeps `(range)` from taking down both the server and Neovim.

The next prompt shows up right away, before the evaluation is done. You can
keep typing and submit more forms. They're evaluated one after another.
When an evaluation takes more than a moment, a line above the prompt says
that it's still running.

`C-l` clears the REPL, in Insert and in Normal mode, and keeps what you've
typed at the prompt. `:CiderReplClear` does the same from any buffer.

The REPL keeps the last 10000 lines of output and drops the oldest ones
beyond that, as the output of a long session adds up. To keep more, or
less:

```lua
vim.g.cider_repl_max_lines = 50000
```

With `0` it keeps everything. There's no undo in the REPL (`u` would take
back the output and not what you typed).

## Interrupting

`C-c` interrupts the running evaluation, in Insert and in Normal mode.
`:CiderInterrupt` does the same from any buffer.

Evaluations run one at a time, in the order you sent them. An interrupt
also drops what was waiting for the running one to finish, be it an
evaluation, a buffer to load or tests to run.

## Standard input

Code that reads from standard input gets the next line you submit:

```
user=> (str "Hi, " (read-line))
Bozhidar
"Hi, Bozhidar"
```

The prompt is empty while the code waits for input.

babashka's nREPL server doesn't ask for input, so there `read-line` returns
`nil` right away.

## History

| Key              | What it does                      |
|------------------|-----------------------------------|
| `M-p`, `C-Up`    | The previous input in the history |
| `M-n`, `C-Down`  | The next input in the history     |

The history is kept between sessions, in `repl-history` in the `cider`
directory of `stdpath("state")`.

## The namespace

The REPL starts in `user`. `(in-ns 'my.app)` changes the namespace, and the
prompt follows. `:CiderReplSetNs`, or `<LocalLeader>sn`, switches the REPL
to the namespace of the Clojure buffer you're in.

## Completion and docs

[Completion, `K` and the rest](../code-intelligence/) work at the prompt as
they do in Clojure buffers, in the namespace of the REPL.

## Colors

The highlight groups are `CiderReplPrompt`, `CiderReplStdout`,
`CiderReplStderr` and `CiderReplInfo`. They're links, so they follow your
colorscheme until you set them to something else.

The code in the REPL is highlighted as Clojure, with tree-sitter when you
have its Clojure parser and with Vim's syntax file otherwise. Both look at
the output as well, so a single `"` in something that got printed can change
the colors of what comes after it. `C-l` gets you a clean REPL.
