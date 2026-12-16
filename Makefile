test:
	nvim --headless --clean -l test/run.lua

# The same tests against nREPL on the JVM, which takes the Clojure CLI.
test-jvm:
	CIDER_TEST_SERVER=jvm nvim --headless --clean -l test/run.lua

# And against nREPL with cider-nrepl, for what uses its ops when they're
# there.
test-cider:
	CIDER_TEST_SERVER=cider nvim --headless --clean -l test/run.lua

# The completion plugins that test/completion_plugins_test.lua tries the
# plugin with. Without them those tests are skipped.
deps:
	mkdir -p .deps
	test -d .deps/blink.cmp || git -c advice.detachedHead=false clone -q --depth 1 --branch v1.10.2 https://github.com/saghen/blink.cmp .deps/blink.cmp
	test -d .deps/nvim-cmp || git clone -q --depth 1 https://github.com/hrsh7th/nvim-cmp .deps/nvim-cmp
	test -d .deps/cmp-nvim-lsp || git clone -q --depth 1 https://github.com/hrsh7th/cmp-nvim-lsp .deps/cmp-nvim-lsp

.PHONY: test test-jvm test-cider deps
