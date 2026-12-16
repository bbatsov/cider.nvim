if vim.g.loaded_cider then
  return
end
vim.g.loaded_cider = true

if vim.fn.has("nvim-0.12") == 0 then
  vim.notify("cider.nvim needs Neovim 0.12 or newer", vim.log.levels.ERROR)
  return
end

local function command(name, fn, opts, module)
  vim.api.nvim_create_user_command(name, function(args)
    require(module or "cider")[fn](args.args)
  end, opts)
end

command("CiderConnect", "connect", { nargs = "?", desc = "Connect to an nREPL server ([host:]port)" })
command("CiderJackIn", "jack_in", {
  nargs = "?",
  desc = "Start an nREPL server for the project and connect to it",
  complete = function(lead)
    return vim.tbl_filter(function(name)
      return vim.startswith(name, lead)
    end, require("cider.jack_in").tool_names())
  end,
})
command("CiderRepl", "open_repl", { desc = "Switch to the REPL" })
command("CiderReplClear", "clear_repl", { desc = "Clear the REPL" })
command("CiderLastError", "last_error", { desc = "Print the stack trace of the last error in the REPL" })
command("CiderInterrupt", "interrupt", { desc = "Interrupt the running evaluation" })
command("CiderQuit", "quit", { desc = "Close the connection and its REPL, and stop a server that :CiderJackIn started" })

-- A server that was started from here doesn't outlive Neovim.
vim.api.nvim_create_autocmd("VimLeavePre", {
  group = vim.api.nvim_create_augroup("cider", { clear = true }),
  callback = function()
    if package.loaded["cider.jack_in"] then
      require("cider.jack_in").stop()
    end
  end,
})
command("CiderMacroexpand", "one", { desc = "Expand the form at the cursor once" }, "cider.macroexpand")
command("CiderMacroexpandAll", "all", { desc = "Expand the form at the cursor all the way" }, "cider.macroexpand")
command("CiderTest", "at_cursor", { desc = "Run the test at the cursor" }, "cider.test")
command("CiderTestNs", "ns", { desc = "Run the tests of the namespace" }, "cider.test")
command("CiderTestAll", "all", { desc = "Run all the tests" }, "cider.test")
command("CiderEvalBuffer", "buffer", { desc = "Load the current buffer" }, "cider.eval")
command("CiderReplSetNs", "set_repl_ns", { desc = "Switch the REPL to the namespace of the current buffer" }, "cider.eval")
