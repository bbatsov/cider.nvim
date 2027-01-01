local helper = require("helper")
local eq = helper.eq

local name = "cider-macroexpansion://expansion"

-- The expansions of (unless false [1 2]), once and all the way. A syntax
-- quote makes a symbol's full name of it, and that's what the eval prints.
-- The op of cider-nrepl, which some babashkas have too, writes it the way
-- the namespace would.
local when, expanded

local function expect(child)
  local short = child.lua("local ops = require('cider').conn.ops return (ops['cider/macroexpand'] or ops.macroexpand) ~= nil")
  when = short and "(when (not false) (str/join [1 2]))"
    or "(clojure.core/when (clojure.core/not false) (clojure.string/join [1 2]))"
  expanded = short and "(if (not false) (do (str/join [1 2])))"
    or "(if (clojure.core/not false) (do (clojure.string/join [1 2])))"
end

-- A loaded source buffer with a macro and uses of it at its end.
local function setup()
  local child = helper.source_buffer()
  child.lua([[
    vim.api.nvim_buf_set_lines(0, -1, -1, false, {
      "(defmacro unless [test & body]",
      "  `(when (not ~test) (str/join ~@body)))",
      "",
      "(unless false [1 2])",
    })
  ]])
  child.load()
  expect(child)

  -- The lines of the expansion buffer, once it has them.
  function child.expansion(expected)
    local lines
    local found = vim.wait(5000, function()
      lines = child.lua("local buf = vim.fn.bufnr(...) return buf ~= -1 and vim.api.nvim_buf_get_lines(buf, 0, -1, false)", name)
      return vim.deep_equal(lines, expected)
    end, 20)
    if not found then
      error(("expected %s, got %s\n%s"):format(vim.inspect(expected), vim.inspect(lines), child.messages()), 2)
    end
  end

  return child
end

test("macroexpand: expands the form at the cursor once, in a buffer of its own", function()
  local child = setup()
  child.lua("vim.api.nvim_win_set_cursor(0, { 17, 3 }) vim.cmd.CiderMacroexpand()")
  child.expansion({ when })
  -- That's where the cursor is now, in a buffer that's Clojure's.
  eq({ name, "clojure" }, child.lua("return { vim.api.nvim_buf_get_name(0), vim.bo.filetype }"))
  -- The REPL knows nothing of it.
  eq("1", child.lua("require('cider').repl:eval('(inc 0) *1') return '1'"))
  assert(not table.concat(child.lines(), "\n"):find("unless", 1, true))
end)

test("macroexpand: expands further in the expansion's buffer", function()
  local child = setup()
  child.lua("vim.api.nvim_win_set_cursor(0, { 17, 3 }) vim.cmd.CiderMacroexpand()")
  child.expansion({ when })
  -- With the mapping this time, on the (when ...) that's left.
  child.keys("\\mm")
  child.expansion({ expanded })
  child.keys("u")
  child.expansion({ when })
  child.keys("q")
  eq(-1, child.lua("return vim.fn.bufwinid(vim.fn.bufnr(...))", name))
end)

test("macroexpand: expands all the way", function()
  local child = setup()
  child.lua("vim.api.nvim_win_set_cursor(0, { 17, 3 }) vim.cmd.CiderMacroexpandAll()")
  child.expansion({ expanded })
end)

test("macroexpand: what the macro prints isn't part of the expansion", function()
  local child = setup()
  child.lua([[
    vim.api.nvim_buf_set_lines(0, -1, -1, false, {
      "(defmacro noisy [x]",
      "  (println \"expanding\")",
      "  (binding [*out* *err*] (println \"WARNING: noisy is deprecated\"))",
      "  x)",
      "",
      "(noisy (inc 1))",
    })
  ]])
  child.load()
  child.lua("vim.api.nvim_win_set_cursor(0, { 23, 3 }) vim.cmd.CiderMacroexpand()")
  child.expansion({ "(inc 1)" })
end)

test("macroexpand: an expansion that comes too late goes nowhere", function()
  local child = setup()
  child.lua("vim.api.nvim_win_set_cursor(0, { 17, 3 }) vim.cmd.CiderMacroexpand()")
  child.expansion({ when })
  -- Twice, without waiting for the first one.
  child.lua("require('cider.macroexpand').one() require('cider.macroexpand').one()")
  child.expansion({ expanded })
  assert(vim.wait(5000, function()
    return child.messages():find("the buffer changed", 1, true) ~= nil
  end, 20), child.messages())
  child.expansion({ expanded })
  -- And into a buffer that's gone by then.
  child.lua("require('cider.macroexpand').one() vim.cmd.close()")
  child.lua("vim.wait(300)")
  eq("", child.lua("return vim.v.errmsg"))
end)

test("macroexpand: the window is as tall as the expansion, within limits", function()
  local child = setup()
  child.lua("vim.api.nvim_win_set_cursor(0, { 17, 3 }) vim.cmd.CiderMacroexpand()")
  child.expansion({ when })
  eq(1, child.lua("return vim.api.nvim_win_get_height(0)"))
  -- Back to the code, for something longer.
  child.lua([=[
    vim.cmd("wincmd t")
    vim.api.nvim_buf_set_lines(0, -1, -1, false, { "(for [x [1 2] y [3 4]] (* x y))" })
    vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), 1 })
    vim.cmd.CiderMacroexpandAll()
  ]=])
  assert(vim.wait(5000, function()
    return child.lua("return vim.api.nvim_buf_get_name(0) == ... and vim.api.nvim_buf_line_count(0) > 5", name)
  end, 20), "no expansion")
  assert(child.lua("return vim.api.nvim_win_get_height(0)") > 3)
  -- Undoing doesn't go back past what's shown.
  local lines = child.lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)")
  child.keys("uu")
  child.lua("vim.wait(100)")
  eq(lines, child.lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"))
end)

test("macroexpand: says so when the namespace isn't loaded", function()
  local child = helper.source_buffer()
  child.lua("vim.api.nvim_win_set_cursor(0, { 10, 3 }) vim.cmd.CiderMacroexpand()")
  assert(vim.wait(5000, function()
    return child.messages():find("isn't loaded, evaluate the buffer first", 1, true) ~= nil
  end, 20), child.messages())
  eq(-1, child.lua("return vim.fn.bufnr(...)", name))
end)

-- Only the op waits: the eval is in a session of its own. And babashka
-- is done loading before the next request gets there.
if helper.cider then
  test("macroexpand: waits for the buffer that's being loaded", function()
    local child = helper.source_buffer()
    child.lua([[
      vim.cmd("messages clear")
      vim.api.nvim_buf_set_lines(0, -1, -1, false, { "(when-not false 1)" })
      vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), 0 })
      require("cider.eval").buffer(function() end)
      require("cider.macroexpand").one()
    ]])
    local lines
    assert(vim.wait(5000, function()
      lines = child.lua("local buf = vim.fn.bufnr(...) return buf ~= -1 and vim.api.nvim_buf_get_lines(buf, 0, -1, false)", name)
      return lines and lines[1] == "(if false nil (do 1))"
    end, 20), vim.inspect(lines) .. child.messages())
  end)
end
