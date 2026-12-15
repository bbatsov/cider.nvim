-- The plugin next to a real clojure-lsp. These need clojure-lsp installed.
local helper = require("helper")
local eq = helper.eq

if vim.fn.executable("clojure-lsp") == 0 then
  print("skip the tests with clojure-lsp, which isn't installed")
  return
end

-- Opens the source file with clojure-lsp attached to it.
local function setup()
  local child = helper.source_buffer()
  child.lua([[
    local root = vim.fs.dirname(vim.fs.dirname(vim.api.nvim_buf_get_name(0)))
    vim.lsp.start({ name = "clojure-lsp", cmd = { "clojure-lsp" }, root_dir = root }, { bufnr = 0 })
  ]])
  assert(vim.wait(60000, function()
    return child.lua([[
      local client = vim.lsp.get_clients({ bufnr = 0, name = "clojure-lsp" })[1]
      return client ~= nil and client.initialized == true
    ]])
  end, 50), "clojure-lsp didn't start")
  -- Who answers what is settled a moment after it attaches.
  child.lua("vim.wait(50)")

  -- Puts the cursor OFFSET characters into the first TEXT in the buffer.
  function child.at(text, offset)
    child.lua([[
      local text, offset = ...
      for row, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
        local col = line:find(text, 1, true)
        if col then
          return vim.api.nvim_win_set_cursor(0, { row, col - 1 + offset })
        end
      end
      error("no " .. text .. " in the buffer")
    ]], text, offset or 0)
  end

  -- The candidates each server has at the cursor, by the server's name.
  function child.candidates()
    return child.lua([[
      local labels = {}
      for _, client in ipairs(vim.lsp.get_clients({ bufnr = 0 })) do
        local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
        local response = client:request_sync("textDocument/completion", params, 5000, 0)
        local result = response and response.result or {}
        labels[client.name] = vim.tbl_map(function(item)
          return item.label
        end, result.items or result)
      end
      return labels
    ]])
  end

  return child
end

test("clojure-lsp: its docs show for a file that isn't loaded", function()
  local child = setup()
  child.at("(defn greet", 6)
  local text = child.request("textDocument/hover").contents.value
  -- clojure-lsp says where the var is, which we don't.
  assert(text:find("Greets NAME.", 1, true) and text:find("core%d+%.clj"), text)
end)

test("clojure-lsp: the REPL's docs show once the file is loaded", function()
  local child = setup()
  child.load()
  child.at("(defn greet", 6)
  eq(
    ("```clojure\n%s/greet\n([name])\n```\n\nGreets NAME."):format(child.ns),
    child.request("textDocument/hover").contents.value
  )
end)

test("clojure-lsp: K shows the docs once", function()
  local child = setup()
  child.load()
  child.at("(defn greet", 6)
  child.keys("K")
  local floats
  assert(vim.wait(5000, function()
    floats = child.lua([[
      local floats = {}
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        if vim.api.nvim_win_get_config(win).relative ~= "" then
          floats[#floats + 1] = table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false), "\n")
        end
      end
      return floats
    ]])
    return #floats > 0
  end, 20), "no docs showed up")
  eq(1, #floats)
  -- Ours, and not the two of them one after the other.
  local _, count = floats[1]:gsub("Greets NAME.", "")
  eq(1, count)
end)

test("clojure-lsp: it finds the locals, which the REPL doesn't know", function()
  local child = setup()
  child.load()
  -- A local with the name of a var (the name in greet, say) is that var
  -- for the REPL, so this one has a name of its own.
  child.lua("vim.api.nvim_buf_set_lines(0, -1, -1, false, { '(defn shout [phrase]', '  (str phrase \\'!\\'))' })")
  -- clojure-lsp reads the change a moment later.
  child.lua("vim.wait(300)")
  child.at("(str phrase", 6)
  local location = child.request("textDocument/definition")[1]
  -- The parameter, with its position in bytes like the rest of ours.
  eq({ line = 13, character = 13 }, location.range.start)
end)

test("clojure-lsp: completion has what either of them knows, once", function()
  local child = setup()
  child.load()
  child.lua("require('cider').repl:eval(...)", ("(in-ns '%s) (def made-at-the-repl 1)"):format(child.ns))
  child.idle()
  child.lua("vim.api.nvim_buf_set_lines(0, -1, -1, false, { '(gre )', '(made-at )' })")
  -- clojure-lsp reads the change a moment later.
  child.lua("vim.wait(300)")

  child.at("(gre )", 4)
  local candidates = child.candidates()
  assert(vim.tbl_contains(candidates["clojure-lsp"], "greet"), vim.inspect(candidates))
  assert(not vim.tbl_contains(candidates.cider, "greet"), vim.inspect(candidates))

  child.at("(made-at )", 8)
  candidates = child.candidates()
  eq({ "made-at-the-repl" }, candidates.cider)
  eq({}, candidates["clojure-lsp"])
end)
