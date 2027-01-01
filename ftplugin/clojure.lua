-- Nothing here loads the plugin: that waits for a connection or a mapping.
local cider = package.loaded["cider"]
if cider and cider.conn then
  require("cider.lsp").attach(0)
end

-- 0 is how Vim script says no.
if vim.g.cider_no_mappings and vim.g.cider_no_mappings ~= 0 then
  return
end

-- Maps LHS, after the local leader, to FN of MODULE, called with ARG.
local function map(mode, lhs, module, fn, arg, desc)
  vim.keymap.set(mode, "<LocalLeader>" .. lhs, function()
    require(module)[fn](arg)
  end, { buffer = true, desc = desc })
end

map("n", "ee", "cider.eval", "form", false, "Evaluate the form at the cursor")
map("n", "er", "cider.eval", "form", true, "Evaluate the top-level form")
map("n", "eb", "cider.eval", "buffer", nil, "Load the buffer")
map("x", "e", "cider.eval", "selection", nil, "Evaluate the selection")
vim.keymap.set("n", "<LocalLeader>E", function()
  return require("cider.eval").operator()
end, { buffer = true, expr = true, desc = "Evaluate what a motion moves over" })
map("n", "mm", "cider.macroexpand", "one", nil, "Expand the form at the cursor once")
map("n", "ma", "cider.macroexpand", "all", nil, "Expand the form at the cursor all the way")
map("n", "tt", "cider.test", "at_cursor", nil, "Run the test at the cursor")
map("n", "tn", "cider.test", "ns", nil, "Run the tests of the namespace")
map("n", "ta", "cider.test", "all", nil, "Run all the tests")
map("n", "se", "cider", "last_error", nil, "Print the stack trace of the last error")
map("n", "ei", "cider", "interrupt", nil, "Interrupt the running evaluation")
map("n", "z", "cider", "open_repl", nil, "Switch to the REPL")
map("n", "sn", "cider.eval", "set_repl_ns", nil, "Switch the REPL to this namespace")
