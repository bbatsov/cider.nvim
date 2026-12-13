-- Completion through the popular completion plugins, which `make deps`
-- fetches into .deps.
local helper = require("helper")
local eq = helper.eq

local deps = helper.root .. "/.deps/"

local function fetched(...)
  local dirs = vim.tbl_map(function(name)
    return deps .. name
  end, { ... })
  if vim.iter(dirs):all(function(dir)
    return vim.uv.fs_stat(dir) ~= nil
  end) then
    return dirs
  end
  print(("skip the tests with %s, which `make deps` fetches"):format((...)))
end

-- Types TEXT a key at a time. Neovim reads keys that arrive together in
-- one go and doesn't say that the text changed after each of them, and
-- nvim-cmp goes by that.
local function type(child, text)
  for key in text:gmatch(".") do
    child.keys(key)
    child.lua("vim.wait(20)")
  end
end

-- Waits for LABEL to be among what LABELS, Lua code for the child, returns.
local function wait_for_candidate(child, labels, label)
  local got
  local found = vim.wait(5000, function()
    got = child.lua(labels)
    return vim.tbl_contains(got, label)
  end, 20)
  if not found then
    error(("no %s among %s"):format(label, vim.inspect(got)), 2)
  end
end

-- Completes in a source buffer and at the REPL's prompt, with the plugins
-- in DIRS set up by SETUP. LABELS returns the candidates in the menu.
-- Both are Lua code for the child.
local function completes(name, dirs, setup, labels)
  test(name .. ": completes in a source buffer", function()
    local child = helper.source_buffer(dirs)
    child.lua(setup)
    child.load()
    child.lua("vim.api.nvim_win_set_cursor(0, { 11, 0 })")
    child.keys("O")
    type(child, "(gre")
    wait_for_candidate(child, labels, "greet")
    child.keys("<C-y>")
    child.lua("vim.wait(100)")
    -- With nothing after it: brackets are for other languages.
    eq("  (greet", child.lua("return vim.api.nvim_get_current_line()"))
  end)

  test(name .. ": completes at the REPL's prompt", function()
    local child = helper.nvim(dirs)
    child.lua(setup)
    -- The plugins get going when Insert mode starts.
    child.keys("<Esc>")
    child.lua("vim.wait(50)")
    child.keys("i")
    type(child, "(reduce-")
    wait_for_candidate(child, labels, "reduce-kv")
    child.keys("<C-y>")
    child.lua("vim.wait(100)")
    type(child, " + 0 {1 2})")
    child.keys("<CR>")
    child.wait_for("user=> (reduce-kv + 0 {1 2})\n3")
  end)
end

local blink = fetched("blink.cmp")
if blink then
  completes(
    "blink.cmp",
    blink,
    [[
      require("blink.cmp").setup({
        -- The one in Rust is a download.
        fuzzy = { implementation = "lua" },
        sources = { default = { "lsp" } },
        completion = { accept = { auto_brackets = { blocked_filetypes = { "cider-repl" } } } },
      })
    ]],
    [[
      return vim.tbl_map(function(item)
        return item.label
      end, require("blink.cmp").is_visible() and require("blink.cmp.completion.list").items or {})
    ]]
  )
end

local cmp = fetched("nvim-cmp", "cmp-nvim-lsp")
if cmp then
  completes(
    "nvim-cmp",
    cmp,
    [[
      local cmp = require("cmp")
      require("cmp_nvim_lsp").setup()
      cmp.setup({
        sources = { { name = "nvim_lsp" } },
        mapping = cmp.mapping.preset.insert({ ["<C-y>"] = cmp.mapping.confirm({ select = true }) }),
      })
      -- It leaves prompt buffers alone unless told otherwise.
      cmp.setup.filetype("cider-repl", { enabled = true })
    ]],
    [[
      local cmp = require("cmp")
      return vim.tbl_map(function(entry)
        return entry.completion_item.label
      end, cmp.visible() and cmp.get_entries() or {})
    ]]
  )
end
