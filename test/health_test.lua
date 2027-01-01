local helper = require("helper")

-- What :checkhealth cider says in CHILD.
local function report(child)
  child.lua("vim.cmd.stopinsert() vim.cmd('checkhealth cider')")
  return child.lua("return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\\n')")
end

test("health: reports on the connection and the server's ops", function()
  local child = helper.nvim()
  local text = report(child)
  assert(text:find("Connected to nrepl://127.0.0.1:%d+"), text)
  assert(text:find("The server has the completions op", 1, true), text)
  -- babashka has some of cider-nrepl's ops, and plain nREPL has none.
  local extras = helper.jvm and not helper.cider and "none of cider-nrepl's ops" or "cider-nrepl's ops are used for: complete, info, macroexpand, test"
  assert(text:find(extras, 1, true), text)
  assert(not text:find("ERROR", 1, true), text)
end)

test("health: the version is the one in the help file and the changelog", function()
  local version = require("cider").version
  local child = helper.nvim()
  assert(report(child):find("cider.nvim " .. version, 1, true))
  local function read(path)
    return table.concat(vim.fn.readfile(path), "\n")
  end
  assert(read("doc/cider.txt"):find("\nVersion: " .. version .. "\n", 1, true))
  assert(read("CHANGELOG.md"):find("\n## " .. version .. " (", 1, true))
end)

test("health: says so when there's no connection", function()
  local child = helper.nvim()
  child.lua("require('cider').quit()")
  local text = report(child)
  assert(text:find("Not connected", 1, true), text)
end)
