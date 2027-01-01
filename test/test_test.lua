local helper = require("helper")
local eq = helper.eq

local source = [=[
(ns %s
  (:require [clojure.test :refer [deftest is testing]]))

(deftest adds
  (is (= 2 (+ 1 1))))

(deftest ^:slow fails
  (testing "sums"
    (is (= 3 (+ 1 1)) "sums are hard")
    (is (= 5 (+ 2 2)))))

(deftest throws
  (println "about to throw")
  (is (= 1 (/ 1 0))))

(def answer 42)
]=]

local count = 0

-- A buffer with tests in a child Neovim, in a namespace of its own.
local function setup()
  count = count + 1
  local child = helper.nvim()
  child.ns = ("shop.cart%d-test"):format(count)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir .. "/shop", "p")
  child.file = vim.uv.fs_realpath(dir) .. ("/shop/cart%d_test.clj"):format(count)
  vim.fn.writefile(vim.split(source:format(child.ns), "\n"), child.file)
  child.lua("vim.cmd.stopinsert() vim.cmd('wincmd p') vim.cmd.edit(...)", child.file)

  -- Runs COMMAND with the cursor on LINE and returns what the tests left
  -- behind: the last message and the quickfix list.
  function child.run(command, line)
    child.lua("vim.fn.setqflist({}, 'r', { title = 'none', items = {} }) vim.cmd('messages clear')")
    child.lua("vim.api.nvim_win_set_cursor(0, { ..., 2 })", line or 1)
    child.lua("pcall(vim.cmd, ...)", command)
    assert(
      vim.wait(10000, function()
        return child.lua("return vim.fn.getqflist({ title = 1 }).title") ~= "none" or child.messages():find("cider:")
      end, 20),
      "the tests didn't finish\n" .. child.messages()
    )
    local list = child.lua([[
      return vim.tbl_map(function(item)
        return { item.bufnr > 0 and vim.api.nvim_buf_get_name(item.bufnr) or "", item.lnum, item.text }
      end, vim.fn.getqflist())
    ]])
    return vim.trim(child.messages()), list
  end

  -- The lines and messages of the diagnostics in the buffer.
  function child.diagnostics()
    return child.lua([[
      local list = vim.tbl_map(function(d)
        return { d.lnum + 1, d.message }
      end, vim.diagnostic.get(0))
      table.sort(list, function(a, b) return a[1] < b[1] end)
      return list
    ]])
  end

  return child
end

test("test: the name of the test a form defines", function()
  local name = require("cider.test").test_name
  eq("adds", name("(deftest adds (is true))"))
  eq("adds", name("(deftest ^:slow ^{:doc \"x y\"} adds\n  (is true))"))
  eq("adds", name("(t/deftest adds)"))
  eq("holds", name("(defspec holds 100 (prop/for-all [] true))"))
  eq(nil, name("(defn adds [])"))
  eq(nil, name("42"))
end)

test("test: runs the test at the cursor", function()
  local child = setup()
  local message, list = child.run("CiderTest", 5)
  eq("cider: 1 test, 1 assertion, all passed", message)
  eq({}, list)
  child.wait_for(";; Testing " .. child.ns .. "/adds")
  child.wait_for(";; 1 test, 1 assertion, all passed")
  eq({}, child.diagnostics())
end)

test("test: what fails goes to the quickfix list, the REPL and the diagnostics", function()
  local child = setup()
  -- With the mapping, somewhere inside the test.
  local message, list = child.run("normal \\tt", 9)
  eq("cider: 1 test, 2 assertions, 2 failures, 0 errors, see the quickfix list", message)
  eq(2, #list)
  eq({ child.file, 9 }, { list[1][1], list[1][2] })
  assert(list[1][3]:find("^fails: sums: sums are hard: expected "), list[1][3])
  eq({ child.file, 10 }, { list[2][1], list[2][2] })
  child.wait_for("FAIL in " .. child.ns .. "/fails (" .. vim.fs.basename(child.file) .. ":9)\nsums: sums are hard\nexpected: ")
  local diagnostics = child.diagnostics()
  eq({ 9, 10 }, { diagnostics[1][1], diagnostics[2][1] })
  assert(diagnostics[1][2]:find("^sums: sums are hard: expected "), diagnostics[1][2])
end)

test("test: runs the tests of the namespace", function()
  local child = setup()
  local message, list = child.run("CiderTestNs")
  eq("cider: 3 tests, 4 assertions, 2 failures, 1 error, see the quickfix list", message)
  eq(3, #list)
  -- An error is at its test, as it may have been thrown anywhere.
  eq({ child.file, 12 }, { list[3][1], list[3][2] })
  assert(list[3][3]:find("^throws: .*Divide by zero"), list[3][3])
  child.wait_for("about to throw")
  child.wait_for("ERROR in " .. child.ns .. "/throws")
end)

test("test: a test that passes now loses its diagnostics", function()
  local child = setup()
  child.run("CiderTestNs")
  eq(3, #child.diagnostics())
  -- Fixed in the buffer, and not saved: what runs is what's in it.
  child.lua([[
    vim.api.nvim_buf_set_lines(0, 8, 10, false, { '    (is (= 2 (+ 1 1)) "sums are hard")', "    (is (= 4 (+ 2 2)))))" })
  ]])
  local message, list = child.run("CiderTest", 9)
  eq("cider: 1 test, 2 assertions, all passed", message)
  eq({}, list)
  -- The other test's stays.
  eq({ 12 }, vim.tbl_map(function(d)
    return d[1]
  end, child.diagnostics()))
end)

test("test: says so when there's no test at the cursor", function()
  local child = setup()
  eq("cider: no test at the cursor", (child.run("CiderTest", 16)))
end)

test("test: a buffer that doesn't load runs no tests", function()
  local child = setup()
  child.lua("vim.api.nvim_buf_set_lines(0, -1, -1, false, { '(def broken (nope))' })")
  local message = child.run("CiderTestNs")
  assert(message:find("loading .* failed, see the REPL"), message)
  assert(not table.concat(child.lines(), "\n"):find(";; Testing", 1, true))
end)

test("test: a run the server went away on says nothing odd", function()
  local child = setup()
  child.lua([[
    local cider = require("cider")
    vim.cmd("messages clear")
    cider.open_repl()
    vim.cmd.CiderTestAll()
    cider.conn.tcp:shutdown()
    cider.conn:_on_read(nil, nil)
  ]])
  child.wait_for(";; Connection closed")
  eq(nil, child.messages():find("cider:", 1, true))
end)

test("test: the namespace of a source file is the one named after it", function()
  local child = helper.source_buffer()
  local message
  child.lua("vim.cmd('messages clear') pcall(vim.cmd.CiderTestNs)")
  assert(vim.wait(10000, function()
    message = child.messages()
    return message:find("cider:") ~= nil
  end, 20), "nothing was said")
  -- There's no such file for the server to load.
  assert(message:find(child.ns .. "-test", 1, true), message)
  child.wait_for(";; Testing " .. child.ns .. "-test")
end)

test("test: the tests of a source file are loaded first, also from a path with a space", function()
  local child = helper.source_buffer()
  local file = ("%s/%s_test.clj"):format(helper.classpath, (child.ns:gsub("%.", "/")))
  vim.fn.mkdir(vim.fs.dirname(file), "p")
  vim.fn.writefile({
    ("(ns %s-test (:require [clojure.test :refer [deftest is]]))"):format(child.ns),
    "(deftest passes (is (= 1 1)))",
    "(deftest fails (is (= 1 2)))",
  }, file)
  child.lua("vim.fn.setqflist({}, 'r', { title = 'none', items = {} }) vim.cmd('messages clear') pcall(vim.cmd.CiderTestNs)")
  assert(vim.wait(10000, function()
    return child.messages():find("cider:") ~= nil
  end, 20), "nothing was said")
  local message = vim.trim(child.messages())
  local item = child.lua([[
    local item = vim.fn.getqflist()[1]
    return item and { vim.uv.fs_realpath(vim.api.nvim_buf_get_name(item.bufnr)), item.lnum }
  ]])
  -- And so is where its vars are defined.
  child.lua("vim.api.nvim_buf_set_lines(0, -1, -1, false, { ... }) vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), 0 })", child.ns .. "-test/passes")
  local definition = child.request("textDocument/definition")
  definition = definition and vim.uv.fs_realpath(vim.uri_to_fname(definition.uri))
  -- The tests share the server, and the others have no use for a project
  -- with tests in it.
  vim.fn.delete(file)
  child.lua("require('cider').repl:eval(...)", ("(remove-ns '%s-test)"):format(child.ns))
  child.idle()
  eq("cider: 2 tests, 2 assertions, 1 failure, 0 errors, see the quickfix list", message)
  eq({ file, 3 }, item)
  eq(file, definition)
end)

test("test: the tests of a source file can be ones that were loaded from a buffer", function()
  local child = setup()
  child.run("CiderTestNs")
  -- Its source file, as far as the names go.
  child.lua("vim.cmd.enew() vim.bo.filetype = 'clojure' vim.api.nvim_buf_set_lines(0, 0, -1, false, { ... })", ("(ns %s)"):format((child.ns:gsub("%-test$", ""))))
  local message = child.run("CiderTestNs")
  assert(message:find("^cider: 3 tests, "), message)
end)

test("test: runs all the tests", function()
  local child = setup()
  child.lua("require('cider.eval').buffer()")
  child.wait_for(";; Loading")
  assert(vim.wait(5000, function()
    return child.messages():find("loaded") ~= nil
  end, 20))
  local message, list = child.run("CiderTestAll")
  assert(message:find("^cider: %d+ tests?, %d+ assertions?, %d+ failures?, %d+ errors?, see the quickfix list$"), message)
  local ours = vim.tbl_filter(function(item)
    return item[1] == child.file
  end, list)
  eq(3, #ours)
end)

test("test: odd messages and big values make it through", function()
  local child = setup()
  child.lua([[
    vim.api.nvim_buf_set_lines(0, -1, -1, false, {
      "(deftest odd",
      "  (is (= 1 2) :not-a-string)",
      "  (is (= 1 (vec (range 250000)))))",
    })
  ]])
  local message, list = child.run("CiderTest", 18)
  eq("cider: 1 test, 2 assertions, 2 failures, 0 errors, see the quickfix list", message)
  assert(list[1][3]:find("^odd: :not%-a%-string: expected "), list[1][3])
  eq({ child.file, 20 }, { list[2][1], list[2][2] })
  -- Cut short, wherever it came from.
  assert(#list[2][3] < 5000, #list[2][3])
end)

test("test: a fixture that throws is an error, and not the end of the run", function()
  local child = setup()
  child.lua([[
    vim.api.nvim_buf_set_lines(0, -1, -1, false, {
      "(clojure.test/use-fixtures :once (fn [f] (throw (ex-info \"no database\" {}))))",
    })
  ]])
  local message, list = child.run("CiderTestNs")
  assert(message:find("1 error, see the quickfix list", 1, true), message)
  assert(list[1][3]:find("no database", 1, true), list[1][3])
end)

test("test: in the REPL it's the tests of the REPL's namespace, and nothing gets loaded", function()
  local child = setup()
  child.run("CiderTestNs")
  child.lua("require('cider.eval').set_repl_ns() require('cider').open_repl()")
  child.wait_for(child.ns .. "=>")
  local message = child.run("CiderTestNs")
  eq("cider: 3 tests, 4 assertions, 2 failures, 1 error, see the quickfix list", message)
  assert(not table.concat(child.lines(), "\n"):find(";; Loading 127", 1, true))
  eq("cider: no test at the cursor", (child.run("CiderTest")))
end)
