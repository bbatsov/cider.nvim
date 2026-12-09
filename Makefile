test:
	nvim --headless --clean -l test/run.lua

# The same tests against nREPL on the JVM, which takes the Clojure CLI.
test-jvm:
	CIDER_TEST_SERVER=jvm nvim --headless --clean -l test/run.lua

.PHONY: test test-jvm
