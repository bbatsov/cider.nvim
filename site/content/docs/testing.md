---
title: Running tests
weight: 45
description: Running clojure.test tests from Neovim, with the failures in the quickfix list and next to the code.
---

cider.nvim runs `clojure.test` tests in the REPL, so there's no JVM to wait
for every time.

| Mapping            | Command          | What it runs                          |
|--------------------|------------------|---------------------------------------|
| `<LocalLeader>tt`  | `:CiderTest`     | The test at the cursor                |
| `<LocalLeader>tn`  | `:CiderTestNs`   | The tests of the buffer's namespace   |
| `<LocalLeader>ta`  | `:CiderTestAll`  | All the tests                         |

The first two load the buffer before they run anything, so what's tested is
what you see, saved or not. Keep in mind that this loads only the buffer
with the tests. If you changed the code they test, load that too
(`<LocalLeader>eb`).

In a buffer that isn't one of tests `:CiderTestNs` runs the tests of the
namespace named after it, e.g. those of `bakery.orders-test` for
`bakery.orders`.

## Results

You get a line that says how it went:

```
cider: 3 tests, 4 assertions, 2 failures, 1 error, see the quickfix list
```

What failed is in three places:

- The quickfix list has an entry for every failed assertion, so `:copen`
  shows them and `]q` and `[q` jump from one to the next.
- The lines of the failed assertions are marked in the buffer, as
  diagnostics. They're gone when the test passes. A test that threw an
  exception is marked at its first line, as the exception can come from
  anywhere.
- The REPL has each failure in full, the way `clojure.test` prints it, along
  with whatever the tests printed.

Tests are stopped like everything else that runs, with `<LocalLeader>ei` or
`:CiderInterrupt`.

## All the tests

When the server has
[cider-nrepl](https://github.com/clojure-emacs/cider-nrepl) (the servers
that [`:CiderJackIn`](../connecting/#starting-a-server) starts have it),
`:CiderTestAll` loads the namespaces of the project and runs their tests.
It works right after the REPL is started.

Without it, and with babashka, it runs the tests of the namespaces that are
loaded already. cider-nrepl also shows what's different between the expected
and the actual value in a nicer way.
