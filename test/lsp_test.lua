local helper = require("helper")
local eq = helper.eq

-- Opens the source file, loads it and puts LINE at its end, with the cursor
-- at the | in it. Returns the child and its function for LSP requests.
local function setup(line)
  local child = helper.source_buffer()
  child.load()
  local col = line:find("|", 1, true) - 1
  child.lua("vim.api.nvim_buf_set_lines(0, -1, -1, false, { ... })", (line:gsub("|", "", 1)))
  child.lua("vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), ... })", col)
  return child, child.request
end

test("lsp: completes from the REPL", function()
  local child, request = setup("(gre| )")
  local item = vim.iter(request("textDocument/completion").items):find(function(item)
    return item.label == "greet"
  end)
  eq(child.ns, item.detail)
  eq(vim.lsp.protocol.CompletionItemKind.Function, item.kind)
  eq({ start = { line = 13, character = 1 }, ["end"] = { line = 13, character = 4 } }, item.textEdit.range)
end)

test("lsp: completes through a namespace alias", function()
  local child, request = setup("(str/jo| )")
  eq({ "str/join" }, vim.tbl_map(function(item)
    return item.label
  end, request("textDocument/completion").items))
end)

test("lsp: hover shows the arglists and the docstring", function()
  local child, request = setup("(gr|eet 1)")
  eq(
    ("```clojure\n%s/greet\n([name])\n```\n\nGreets NAME."):format(child.ns),
    request("textDocument/hover").contents.value
  )
end)

test("lsp: hover on something unknown is empty", function()
  local child, request = setup("(no-such-|thing 1)")
  eq(vim.NIL, request("textDocument/hover"))
end)

test("lsp: finds the definition of a var", function()
  local child, request = setup("(gr|eet 1)")
  local result = request("textDocument/definition")
  eq(child.lua("return vim.uri_from_bufnr(0)"), result.uri)
  eq({ line = 3, character = 0 }, result.range.start)
end)

test("lsp: signature help for the function being called", function()
  local child, request = setup("(str (greet |")
  eq({ { label = "(greet name)", documentation = "Greets NAME." } }, request("textDocument/signatureHelp").signatures)
  child, request = setup("(str/join |")
  eq({ "(join coll)", "(join separator coll)" }, vim.tbl_map(function(signature)
    return signature.label
  end, request("textDocument/signatureHelp").signatures))
end)

test("lsp: detaches when the connection is closed", function()
  local child = helper.source_buffer()
  eq(1, child.lua("return #vim.lsp.get_clients({ bufnr = 0, name = 'cider' })"))
  child.lua("require('cider').quit()")
  vim.wait(2000, function()
    return child.lua("return #vim.lsp.get_clients({ name = 'cider' })") == 0
  end, 20)
  eq(0, child.lua("return #vim.lsp.get_clients({ name = 'cider' })"))
end)

test("lsp: works at the REPL prompt, in the namespace of the REPL", function()
  local child = helper.source_buffer()
  child.load()
  child.lua("require('cider').open_repl()")
  child.keys(("(in-ns '%s)<CR>"):format(child.ns))
  child.wait_for(child.ns .. "=> ")
  child.keys("(gre")
  vim.wait(100)
  local labels = vim.tbl_map(function(item)
    return item.label
  end, child.request("textDocument/completion").items)
  assert(vim.tbl_contains(labels, "greet"), vim.inspect(labels))
end)

test("lsp: survives reconnecting", function()
  local child = helper.source_buffer()
  child.lua("vim.cmd.stopinsert() require('cider').connect(...)", "127.0.0.1:" .. helper.server())
  assert(vim.wait(5000, function()
    return child.lua("return require('cider').conn ~= nil and vim.fn.bufnr('core') > 0")
  end, 20))
  child.lua("vim.cmd.stopinsert() vim.cmd.buffer(vim.fn.bufnr('core'))")
  vim.wait(300)
  eq(1, child.lua("return #vim.lsp.get_clients({ bufnr = 0, name = 'cider' })"))
  child.lua("vim.api.nvim_win_set_cursor(0, { 4, 1 })")
  local result = child.request("textDocument/hover")
  assert(result.contents.value:find("defn"), vim.inspect(result))
end)
