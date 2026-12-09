-- The config of the Neovim in the recordings: cider.nvim and as little
-- else as it takes to show it.
vim.opt.runtimepath:prepend(vim.env.CIDER_NVIM)
vim.g.maplocalleader = ","

vim.o.termguicolors = true
vim.o.swapfile = false
vim.o.shortmess = vim.o.shortmess .. "I"
vim.o.showcmd = false
vim.o.ruler = false
vim.o.completeopt = "menuone,noselect,popup"
vim.o.splitbelow = true
vim.o.winborder = "rounded"

-- Completion as you type, from whatever language servers are attached.
vim.api.nvim_create_autocmd("LspAttach", {
  callback = function(args)
    vim.lsp.completion.enable(true, args.data.client_id, args.buf)
    vim.api.nvim_create_autocmd("InsertCharPre", {
      buffer = args.buf,
      callback = function()
        if vim.v.char:find("[%w/.-]") and vim.fn.pumvisible() == 0 then
          vim.schedule(vim.lsp.completion.get)
        end
      end,
    })
  end,
})
