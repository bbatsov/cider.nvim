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
command("CiderRepl", "open_repl", { desc = "Switch to the REPL" })
command("CiderReplClear", "clear_repl", { desc = "Clear the REPL" })
command("CiderLastError", "last_error", { desc = "Print the stack trace of the last error in the REPL" })
command("CiderInterrupt", "interrupt", { desc = "Interrupt the running evaluation" })
command("CiderQuit", "quit", { desc = "Close the connection and its REPL" })
command("CiderEvalBuffer", "buffer", { desc = "Load the current buffer" }, "cider.eval")
command("CiderReplSetNs", "set_repl_ns", { desc = "Switch the REPL to the namespace of the current buffer" }, "cider.eval")
