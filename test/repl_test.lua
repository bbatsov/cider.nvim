local helper = require("helper")
local eq = helper.eq

test("repl: greets with a banner and a prompt", function()
  local child = helper.nvim()
  local lines = child.lines()
  assert(lines[1]:find("^;; Connected to nrepl://127.0.0.1:%d+$"), lines[1])
  assert(lines[2]:find("^;; clojure .+, nrepl "), lines[2])
  eq("user=> ", lines[#lines])
end)

test("repl: evaluates the input and shows the value", function()
  local child = helper.nvim()
  child.keys("(+ 1 2)<CR>")
  child.wait_for("user=> (+ 1 2)\n3\nuser=> ")
end)

test("repl: joins output that arrives in pieces", function()
  local child = helper.nvim()
  child.keys('(do (print "a") (flush) (Thread/sleep 50) (print "b") (println "c") (print "d") 42)<CR>')
  child.wait_for("\nabc\nd\n42\nuser=> ")
end)

test("repl: Enter starts a new line until the form is complete", function()
  local child = helper.nvim()
  child.keys("(defn square [x]<CR>(* x x))<CR>")
  child.wait_for("#'user/square")
  local lines = child.lines()
  eq("user=> (defn square [x]", lines[3])
  -- Indented like in a Clojure buffer.
  assert(lines[4]:find("^%s+%(%* x x%)%)$"), lines[4])
  child.keys("(square 7)<CR>")
  child.wait_for("\n49\n")
end)

test("repl: output goes above the form being typed", function()
  local child = helper.nvim()
  child.keys('(do (Thread/sleep 200) (println "late"))<CR>')
  child.keys("(+ 1")
  child.wait_for("late\nnil\n")
  local lines = child.lines()
  eq("user=> (+ 1", lines[#lines])
end)

test("repl: the prompt follows the namespace", function()
  local child = helper.nvim()
  child.keys("(ns foo.bar)<CR>")
  child.wait_for("foo.bar=> ")
  local lines = child.lines()
  eq("foo.bar=> ", lines[#lines])
end)

test("repl: shows errors", function()
  local child = helper.nvim()
  child.keys("(/ 1 0)<CR>")
  child.wait_for("Divide by zero")
end)

test("repl: steps through the input history", function()
  local child = helper.nvim()
  child.keys("(+ 1 2)<CR>")
  child.wait_for("\n3\n")
  child.keys(":second<CR>")
  child.wait_for("\n:second\nuser=> ")
  child.keys("draft<M-p><M-p>")
  child.wait_for("user=> (+ 1 2)")
  child.keys("<M-n>")
  child.wait_for("user=> :second")
  child.keys("<M-n>")
  child.wait_for("user=> draft")
end)

test("repl: C-c interrupts the running evaluation", function()
  local child = helper.nvim()
  child.keys("(Thread/sleep 60000)<CR>")
  child.wait_for("(Thread/sleep 60000)\nuser=> ")
  child.keys("<C-c>")
  -- babashka prints the exception after that, and after it's done.
  child.wait_for(";; Interrupted\n")
  eq({}, child.lua("return require('cider').repl.running"))
end)

test("repl: keeps only the last lines of the output", function()
  local child = helper.nvim()
  child.lua("vim.g.cider_repl_max_lines = 5")
  child.keys("(dotimes [i 20] (println i))<CR>")
  child.wait_for("19\nnil\n")
  eq({ "16", "17", "18", "19", "nil", "user=> " }, child.lines())
  -- The highlight of what's left is still there, and nothing of what's
  -- gone: no marks without text. The output comes in one piece or in
  -- many, with a mark each.
  local rows, empty = unpack(child.lua([[
    local ns = vim.api.nvim_get_namespaces()["cider.repl"]
    local rows, empty = {}, 0
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })) do
      local d = mark[4]
      if d.end_row == mark[2] and d.end_col == mark[3] then
        empty = empty + 1
      end
      for row = mark[2], d.end_row do
        rows[row + 1] = d.hl_group
      end
    end
    return { rows, empty }
  ]]))
  eq({ "CiderReplStdout", "CiderReplStdout", "CiderReplStdout", "CiderReplStdout", vim.NIL, "CiderReplPrompt" }, rows)
  eq(0, empty)
  -- More of it pushes out what was there.
  child.keys(":more<CR>")
  child.wait_for("\n:more\nuser=> ")
  eq({ "18", "19", "nil", "user=> :more", ":more", "user=> " }, child.lines())
end)

test("repl: keeps all of the output when told to", function()
  local child = helper.nvim()
  child.lua("vim.g.cider_repl_max_lines = 0 require('cider.repl').max_lines = 5")
  child.keys("(dotimes [i 20] (println i))<CR>")
  child.wait_for("19\nnil\n")
  -- The banner, the input, the numbers, the value and the prompt.
  eq(2 + 1 + 20 + 1 + 1, #child.lines())
end)

test("repl: undo doesn't take the output back", function()
  local child = helper.nvim()
  child.keys("(+ 1 2)<CR>")
  child.wait_for("\n3\nuser=> ")
  child.keys("<Esc>u")
  vim.wait(100)
  child.wait_for("\n3\nuser=> ")
end)

test("repl: C-c interrupts what waits for the running evaluation too", function()
  local child = helper.nvim()
  child.keys("(Thread/sleep 60000)<CR>")
  child.wait_for("(Thread/sleep 60000)\nuser=> ")
  child.keys("(+ 1 2)<CR>")
  child.wait_for("(+ 1 2)\nuser=> ")
  child.keys("<C-c>")
  assert(vim.wait(5000, function()
    return #child.lua("return require('cider').repl.running") == 0
  end, 20), "something is still running")
  local text = table.concat(child.lines(), "\n")
  eq(nil, text:find("\n3\n", 1, true))
  -- It says so once, and not for each of them.
  eq(1, select(2, text:gsub(";; Interrupted\n", "")))
end)

test("repl: shows what's printed after the evaluation is done", function()
  local child = helper.nvim()
  child.keys('(do (future (Thread/sleep 300) (println "printed" "late")) 1)<CR>')
  child.wait_for("\n1\n")
  child.wait_for("\nprinted late\n")
end)

test("repl: the scrollback can't be edited", function()
  local child = helper.nvim()
  local before = child.lines()
  child.keys("<Esc>ggddx")
  vim.wait(100)
  eq(before, child.lines())
end)

test("repl: reads the target of a connection", function()
  local cider = require("cider")
  eq({ "localhost", 7888 }, { cider.parse_target("7888") })
  eq({ "example.org", 7888 }, { cider.parse_target("example.org:7888") })
  eq({ "::1", 7888 }, { cider.parse_target("::1:7888") })
  eq({}, { cider.parse_target("devbox") })
  eq({}, { cider.parse_target("node42") })
end)

test("repl: wiping its buffer closes the connection", function()
  local child = helper.nvim()
  child.lua("vim.cmd.stopinsert() vim.cmd('bwipeout!')")
  assert(vim.wait(2000, function()
    return child.lua("return require('cider').conn == nil and require('cider').repl == nil")
  end, 20), "still connected")
end)

test("repl: deleting its buffer closes the connection too", function()
  local child = helper.nvim()
  child.lua("vim.cmd.stopinsert() vim.cmd('bdelete!')")
  assert(vim.wait(2000, function()
    return child.lua("return require('cider').conn == nil and require('cider').repl == nil")
  end, 20), "still connected")
  eq("", vim.trim(child.messages()))
  -- And the REPL of a server that's gone goes as well.
  child = helper.nvim()
  child.lua("require('cider').conn.tcp:shutdown() require('cider').conn:_on_read(nil, nil)")
  child.wait_for(";; Connection closed")
  child.lua("vim.cmd.stopinsert() vim.cmd('bdelete!')")
  assert(vim.wait(2000, function()
    return child.lua("return require('cider').repl == nil")
  end, 20), "the REPL is still there")
end)

test("repl: the prompt's highlight follows the prompt", function()
  local child = helper.nvim()
  child.keys("(ns a.rather.long.namespace)<CR>")
  child.wait_for("a.rather.long.namespace=> ")
  child.keys("(in-ns 'user)<CR>")
  child.wait_for("\nuser=> ")
  vim.wait(100)
  local last = child.lua([[
    local repl = require("cider").repl
    local ns = vim.api.nvim_get_namespaces()["cider.repl"]
    local row = vim.api.nvim_buf_line_count(repl.buf) - 1
    local found = {}
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(repl.buf, ns, { row, 0 }, { row, -1 }, { details = true })) do
      if mark[4].hl_group == "CiderReplPrompt" then
        found[#found + 1] = { mark[3], mark[4].end_col }
      end
    end
    return found
  ]])
  eq({ { 0, 7 } }, last)
end)

test("repl: keeps up with a program that prints a lot", function()
  local child = helper.nvim()
  child.keys("(dotimes [i 5000] (println i))<CR>")
  child.wait_for("\n4999\nnil\nuser=> ")
  local lines = child.lines()
  -- The banner, the input, the numbers, nil and the prompt.
  eq(5000 + 5, #lines)
  eq("2500", lines[2503 + 1])
end)

test("repl: shows megabytes of output", function()
  local child = helper.nvim()
  child.keys("(println (apply str (repeat 3000000 \\x)))<CR>")
  assert(vim.wait(10000, function()
    return child.lua("return #vim.api.nvim_buf_get_lines(0, -4, -3, false)[1]") == 3000000
  end, 50), "the output didn't show up")
end)

test("repl: long values are printed on several lines", function()
  local child = helper.nvim()
  child.keys("{:a (vec (range 40)) :b (vec (range 40))}<CR>")
  child.wait_for("\n :b\n")
  local lines = child.lines()
  eq("{:a", lines[4])
  eq("user=> ", lines[#lines])
end)

test("repl: a value without an end is cut off", function()
  local child = helper.nvim()
  child.keys("(range)<CR>")
  -- A megabyte takes its time on CI's macOS runners.
  child.wait_for(";; The value was cut off at 1 MB\nuser=> ", 20000)
end)

test("repl: prints the stack trace of the last error", function()
  local child = helper.nvim()
  child.lua("require('cider').last_error()")
  child.wait_for(";; No error so far\n")
  child.keys("(/ 1 0)<CR>")
  child.wait_for("Divide by zero")
  child.keys("(+ 40 2)<CR>")
  child.wait_for("\n42\n")
  child.lua("require('cider').last_error()")
  child.wait_for("ArithmeticException Divide by zero\n\t")
  -- It leaves the last values alone.
  child.keys("*1<CR>")
  child.wait_for("user=> *1\n42\n")
end)

-- The line above the prompt that says something is running.
local function busy(child)
  return child.lua([[
    local ns = vim.api.nvim_get_namespaces()["cider.repl"]
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })) do
      if mark[4].virt_lines then
        return { mark[2] + 1, mark[4].virt_lines[1][1][1] }
      end
    end
  ]])
end

test("repl: says that an evaluation is still running", function()
  local child = helper.nvim()
  child.lua("require('cider.repl').busy_after = 50")
  child.keys("(+ 1 2)<CR>")
  child.wait_for("\n3\n")
  vim.wait(150)
  eq(vim.NIL, busy(child))
  child.keys('(do (Thread/sleep 600) (println "done"))<CR>')
  assert(vim.wait(500, function()
    return busy(child) ~= vim.NIL
  end, 20), "nothing says it's running")
  -- It's above the prompt, wherever that is.
  eq({ #child.lines(), ";; Evaluating, <C-c> interrupts it" }, busy(child))
  child.wait_for("done\nnil\n")
  eq(vim.NIL, busy(child))
end)

test("repl: C-l clears it", function()
  local child = helper.nvim()
  child.keys("(+ 1 2)<CR>")
  child.wait_for("\n3\n")
  child.keys("(+ 3<C-l>")
  vim.wait(100)
  eq({ "user=> (+ 3" }, child.lines())
  -- Just the prompt's highlight is left.
  eq(1, child.lua("return #vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_get_namespaces()['cider.repl'], 0, -1, {})"))
  child.keys(" 4)<CR>")
  child.wait_for("user=> (+ 3 4)\n7\nuser=> ")
end)

-- babashka's server never asks for input.
if helper.jvm then
  test("repl: code that reads from stdin gets what's typed", function()
    local child = helper.nvim()
    child.keys("(read-line)<CR>")
    assert(vim.wait(5000, function()
      return child.lua("return require('cider').repl.need_input ~= nil")
    end, 20), "the server didn't ask for input")
    -- No prompt while the input is for the running code.
    local lines = child.lines()
    eq("", lines[#lines])
    child.keys("hello there<CR>")
    child.wait_for('"hello there"\nuser=> ')
  end)

  test("repl: interrupting code that reads from stdin gets the prompt back", function()
    local child = helper.nvim()
    child.keys("(read-line)<CR>")
    assert(vim.wait(5000, function()
      return child.lua("return require('cider').repl.need_input ~= nil")
    end, 20), "the server didn't ask for input")
    child.keys("<C-c>")
    child.wait_for(";; Interrupted\nuser=> ")
    -- What's typed next is code, and not input for what's gone.
    child.keys("(+ 1 2)<CR>")
    child.wait_for("user=> (+ 1 2)\n3\nuser=> ")
  end)
end
