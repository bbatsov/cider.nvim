-- :checkhealth cider
local M = {}

-- The ops cider.nvim sends, and what's missing without each of them.
local ops = {
  { "eval", "nothing can be evaluated" },
  { "load-file", "buffers can't be loaded" },
  { "interrupt", "evaluations can't be interrupted" },
  { "stdin", "code that reads from standard input gets nothing" },
  { "lookup", "there are no docs, definitions or signatures" },
  { "completions", "there's no completion" },
}

function M.check()
  local health = vim.health
  local cider = require("cider")

  health.start("cider.nvim " .. cider.version)
  if vim.fn.has("nvim-0.12") == 1 then
    health.ok("Neovim " .. tostring(vim.version()))
  else
    health.error("Neovim 0.12 or newer is needed, and this is " .. tostring(vim.version()))
  end
  if vim.g.cider_no_mappings and vim.g.cider_no_mappings ~= 0 then
    health.info("The mappings are turned off with g:cider_no_mappings")
  elseif vim.g.maplocalleader == nil then
    health.info("maplocalleader isn't set, so the mappings in Clojure buffers start with a backslash")
  else
    health.ok(("The mappings in Clojure buffers start with %q"):format(vim.g.maplocalleader))
  end
  local has_parser, added = pcall(vim.treesitter.language.add, "clojure")
  if has_parser and added then
    health.ok("The REPL is highlighted with the Clojure tree-sitter parser")
  else
    health.info("There's no Clojure tree-sitter parser, so the REPL is highlighted with the syntax file")
  end

  health.start("cider.nvim: the connection")
  local conn = cider.conn
  if not conn or conn.closed then
    local port = cider.port_from_file()
    if port then
      health.info(("Not connected. :CiderConnect would use port %s, from .nrepl-port"):format(port))
    else
      health.info("Not connected, and there's no .nrepl-port file in or above " .. vim.fn.getcwd())
    end
    return
  end
  health.ok(("Connected to nrepl://%s:%d"):format(conn.host, conn.port))
  for name, version in vim.spairs(conn.versions) do
    if type(version) == "table" and version["version-string"] then
      health.info(name .. " " .. version["version-string"])
    end
  end
  local extras = vim.tbl_filter(function(name)
    return conn:cider_op(name) ~= nil
  end, { "complete", "info", "macroexpand", "test" })
  if #extras > 0 then
    health.info("cider-nrepl's ops are used for: " .. table.concat(extras, ", "))
  else
    health.info("The server has none of cider-nrepl's ops, and everything works without them")
  end
  for _, op in ipairs(ops) do
    if conn.ops[op[1]] then
      health.ok(("The server has the %s op"):format(op[1]))
    else
      health.warn(("The server doesn't have the %s op, so %s"):format(op[1], op[2]))
    end
  end

  local others = {}
  for _, client in ipairs(vim.lsp.get_clients()) do
    if client.name ~= "cider" and vim.iter(vim.tbl_keys(client.attached_buffers)):any(function(buf)
      return #vim.lsp.get_clients({ bufnr = buf, name = "cider" }) > 0
    end) then
      others[#others + 1] = client.name
    end
  end
  if #others > 0 then
    health.info(
      ("%s shares buffers with cider.nvim. Docs, definitions and signatures come from the REPL first, see :help cider-lsp"):format(
        table.concat(others, ", ")
      )
    )
  end
end

return M
