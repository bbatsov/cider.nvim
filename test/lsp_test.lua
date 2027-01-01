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

test("lsp: a candidate replaces all of the symbol, also what's after the cursor", function()
  local _, request = setup("(gre|et 1)")
  local item = vim.iter(request("textDocument/completion").items):find(function(item)
    return item.label == "greet"
  end)
  eq({ start = { line = 13, character = 1 }, ["end"] = { line = 13, character = 6 } }, item.textEdit.range)
end)

test("lsp: completes through a namespace alias", function()
  local child, request = setup("(str/jo| )")
  eq({ "str/join" }, vim.tbl_map(function(item)
    return item.label
  end, request("textDocument/completion").items))
end)

test("lsp: the docs of a candidate come when it's asked for them", function()
  local child, request = setup("(gre| )")
  local doc = child.lua([[
    local client = vim.lsp.get_clients({ bufnr = 0, name = "cider" })[1]
    local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
    local items = client:request_sync("textDocument/completion", params, 2000, 0).result.items
    local item = vim.iter(items):find(function(item)
      return item.label == "greet"
    end)
    return client:request_sync("completionItem/resolve", item, 2000, 0).result.documentation.value
  ]])
  eq(("```clojure\n%s/greet\n([name])\n```\n\nGreets NAME."):format(child.ns), doc)
end)

-- babashka knows of Java members, but not what their arguments are called.
if helper.jvm then
  test("lsp: signature help for a Java method, if the server knows of those", function()
    local _, request = setup("(String/valueOf |")
    local result = request("textDocument/signatureHelp")
    if helper.cider then
      assert(result.signatures[1].label:find("^%(String/valueOf "), vim.inspect(result))
    else
      eq(vim.NIL, result)
    end
  end)
end

-- What takes cider-nrepl's ops for info and completion.
if helper.cider then
  local function labels(result)
    return vim.tbl_map(function(item)
      return item.label
    end, result.items or result.signatures)
  end

  test("lsp: completes the locals", function()
    local _, request = setup("(let [width 1] (+ wid| 2))")
    local items = request("textDocument/completion").items
    eq({ "width" }, labels({ items = items }))
    eq(vim.lsp.protocol.CompletionItemKind.Variable, items[1].kind)
  end)

  test("lsp: completes the methods of what they're called on", function()
    local _, request = setup('(.sub| "a")')
    local found = labels(request("textDocument/completion"))
    table.sort(found)
    eq({ ".subSequence", ".substring" }, found)
  end)

  test("lsp: completes in the middle of a symbol", function()
    local _, request = setup("(let [width 1] (+ wi|dth 2))")
    assert(vim.tbl_contains(labels(request("textDocument/completion")), "width"))
  end)

  test("lsp: hover knows the class of what a method is called on", function()
    local _, request = setup('(.len|gth "abc")')
    local text = request("textDocument/hover").contents.value
    assert(text:find("^```clojure\njava.lang.String/length\n"), text)
    assert(not text:find("StringBuilder/length", 1, true), text)
  end)

  test("lsp: a namespace goes by its name", function()
    local _, request = setup("clojure.str|ing")
    assert(request("textDocument/hover").contents.value:find("^```clojure\nclojure.string\n```"))
  end)

  test("lsp: completes while the form is still open, and after a comment", function()
    local _, request = setup("(let [width 1] (+ wid| ; the width")
    eq({ "width" }, labels(request("textDocument/completion")))
  end)

  test("lsp: hover knows the members of Java classes", function()
    local _, request = setup("(String/value|Of 1)")
    local text = request("textDocument/hover").contents.value
    assert(text:find("```clojure\njava.lang.String/valueOf\n^String [", 1, true), text)
    assert(text:find("<https://docs.oracle.com/.+/java/lang/String.html#valueOf%("), text)
  end)

  test("lsp: hover knows the special forms", function()
    local _, request = setup("(i|f 1 2)")
    local text = request("textDocument/hover").contents.value
    assert(text:find("```clojure\nif\n(if test then else?)\n```\nSpecial form\n\nEvaluates test.", 1, true), text)
    assert(text:find("See also: `clojure.core/cond`", 1, true), text)
    assert(text:find("<https://clojure.org/special_forms#if>", 1, true), text)
  end)

  test("lsp: signature help for a Java method has the types", function()
    local _, request = setup("(String/valueOf |")
    local signatures = labels(request("textDocument/signatureHelp"))
    assert(
      vim.iter(signatures):any(function(label)
        return label:find("^%(String/valueOf %^char%[%] %S+ %^int %S+ %^int %S+%)$") ~= nil
      end),
      vim.inspect(signatures)
    )
    _, request = setup('(.toUpperCase "a" |')
    eq("(.toUpperCase this)", labels(request("textDocument/signatureHelp"))[1])
  end)

  test("lsp: signature help for a special form", function()
    local _, request = setup("(if |")
    eq({ "(if test then else?)" }, labels(request("textDocument/signatureHelp")))
  end)
end

test("lsp: hover shows the arglists and the docstring", function()
  local child, request = setup("(gr|eet 1)")
  eq(
    ("```clojure\n%s/greet\n([name])\n```\n\nGreets NAME."):format(child.ns),
    request("textDocument/hover").contents.value
  )
end)

test("lsp: signature help at the REPL prompt doesn't read the output", function()
  local child = helper.nvim()
  -- A string that never ends, as far as a reader can tell.
  child.keys([[(println "(an \" in the output")<CR>]])
  child.wait_for('(an " in the output\nnil\n')
  child.keys("(str/join (map inc ")
  vim.wait(100)
  local labels = vim.tbl_map(function(signature)
    return signature.label
  end, child.request("textDocument/signatureHelp").signatures)
  assert(vim.tbl_contains(labels, "(map f coll)"), vim.inspect(labels))
  -- There's no call to find with the cursor in the output.
  child.lua("vim.cmd.stopinsert() vim.api.nvim_win_set_cursor(0, { 3, 5 })")
  eq(vim.NIL, child.request("textDocument/signatureHelp"))
end)

-- babashka has no jars to point to.
if helper.jvm then
  test("lsp: finds the definition of a var in a jar", function()
    local child, request = setup("(str/jo|in 1)")
    local result = request("textDocument/definition")
    assert(result.uri:find("^zip%a*:///.+clojure.+%.jar[:/]+clojure/string%.clj$"), result.uri)
    assert(result.range.start.line > 0)
    -- Neovim's zip plugin opens it, which takes unzip.
    local lines = child.lua([[
      local buf = vim.uri_to_bufnr(...)
      vim.fn.bufload(buf)
      return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    ]], result.uri)
    assert(#lines > result.range.start.line, ("%d lines in the buffer"):format(#lines))
    local line = lines[result.range.start.line + 1]
    assert(line:find("(defn ^String join", 1, true), line)
  end)
end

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

-- Attaches a second language server to the buffer. It answers with what's
-- in the global `other`, by the last part of the method's name, and not at
-- all when other.silent is set. What it's notified of goes to
-- other.notified.
local function attach_other(child)
  child.lua([[
    other = {}
    vim.lsp.start({
      name = "other",
      cmd = function()
        return {
          request = function(method, _, cb)
            if method == "initialize" then
              cb(nil, { capabilities = { hoverProvider = true, definitionProvider = true, completionProvider = {} } })
            elseif not other.silent then
              cb(nil, other[method:match("[^/]+$")])
            end
            return true, 1
          end,
          notify = function(method)
            other.notified = method
            return true
          end,
          is_closing = function() return false end,
          terminate = function() end,
        }
      end,
    }, { bufnr = 0 })
  ]])
  assert(vim.wait(2000, function()
    return child.lua("local c = vim.lsp.get_clients({ bufnr = 0, name = 'other' })[1] return c ~= nil and c.initialized")
  end, 20), "the other server didn't start")
  -- Who answers what is settled a moment after it attaches.
  child.lua("vim.wait(50)")
end

local other_supports = "return vim.lsp.get_clients({ name = 'other' })[1]:supports_method('textDocument/hover', 0)"

test("lsp: the REPL's docs win over another server's", function()
  local child, request = setup("(gr|eet 1)")
  attach_other(child)
  child.lua("other.hover = { contents = { kind = 'markdown', value = 'from the other server' } }")
  -- Neovim doesn't ask the other server anymore, so nothing shows twice.
  eq(false, child.lua(other_supports))
  assert(request("textDocument/hover").contents.value:find("Greets NAME.", 1, true))
end)

test("lsp: another server's docs show when the REPL has none", function()
  local child, request = setup("(no-such-|thing 1)")
  attach_other(child)
  child.lua("other.hover = { contents = { kind = 'markdown', value = 'from the other server' } }")
  eq("from the other server", request("textDocument/hover").contents.value)
  -- Docs with nothing in them are no answer.
  child.lua("other.hover = { contents = { kind = 'markdown', value = ' ' } }")
  eq(vim.NIL, request("textDocument/hover"))
end)

test("lsp: another server's definition is used when the REPL has none", function()
  local child, request = setup("(no-such-|thing 1)")
  attach_other(child)
  -- The other server counts in UTF-16 code units, and we count in bytes.
  child.lua([[
    vim.api.nvim_buf_set_lines(0, -1, -1, false, { ";; λ é here" })
    local last = vim.api.nvim_buf_line_count(0) - 1
    local pos = { line = last, character = 7 }
    other.definition = { uri = vim.uri_from_bufnr(0), range = { start = pos, ["end"] = pos } }
  ]])
  local location = request("textDocument/definition")[1]
  eq(9, location.range.start.character)
end)

test("lsp: completes with what another server doesn't have", function()
  local child, request = setup("(gre| )")
  attach_other(child)
  local function labels()
    return vim.tbl_map(function(item)
      return item.label
    end, request("textDocument/completion").items)
  end
  child.lua("other.completion = { isIncomplete = false, items = { { label = 'greet' } } }")
  assert(not vim.tbl_contains(labels(), "greet"))
  child.lua("other.completion = { isIncomplete = false, items = { { label = 'local-thing' } } }")
  assert(vim.tbl_contains(labels(), "greet"))
end)

test("lsp: doesn't wait forever for another server", function()
  local child, request = setup("(gre| )")
  attach_other(child)
  child.lua("other.silent = true require('cider.lsp').patience = 50")
  assert(#request("textDocument/completion").items > 0)
  eq("", child.lua("return vim.v.errmsg"))
end)

test("lsp: a cancelled request cancels what it asked of another server", function()
  local child = setup("(gre| )")
  attach_other(child)
  child.lua([[
    other.silent = true
    local client = vim.lsp.get_clients({ bufnr = 0, name = "cider" })[1]
    local _, id = client:request("textDocument/completion", vim.lsp.util.make_position_params(0, "utf-8"), function() end, 0)
    client:cancel_request(id)
  ]])
  assert(vim.wait(1000, function()
    return child.lua("return other.notified") == "$/cancelRequest"
  end, 20), "the other server never heard of it")
end)

test("lsp: a server with other buffers keeps answering for itself", function()
  local child = setup("(gr|eet 1)")
  attach_other(child)
  eq(false, child.lua(other_supports))
  -- What it says it provides goes for all of its buffers.
  child.lua([[
    local scratch = vim.api.nvim_create_buf(true, false)
    vim.lsp.buf_attach_client(scratch, vim.lsp.get_clients({ name = "other" })[1].id)
  ]])
  assert(vim.wait(1000, function()
    return child.lua(other_supports) == true
  end, 20), "it's still taken over")
end)

test("lsp: hover with nothing to show from anyone doesn't fail", function()
  local child = setup("(no-such-|thing 1)")
  attach_other(child)
  child.lua("vim.v.errmsg = '' vim.lsp.buf.hover() vim.lsp.buf.definition() vim.lsp.buf.signature_help()")
  vim.wait(300)
  eq("", child.lua("return vim.v.errmsg"))
  local messages = child.messages()
  assert(not messages:find("attempt to index", 1, true), messages)
  -- Nothing is left waiting for an answer.
  eq(0, child.lua("return vim.tbl_count(vim.lsp.get_clients({ name = 'cider' })[1].requests)"))
end)

test("lsp: other servers get their say back after disconnecting", function()
  local child = setup("(gr|eet 1)")
  attach_other(child)
  eq(false, child.lua(other_supports))
  child.lua("require('cider').quit()")
  eq(true, child.lua(other_supports))
end)
