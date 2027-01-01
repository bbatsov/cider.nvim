-- An in-process language server backed by the nREPL connection. It makes
-- completion, hover, signature help and jumping to definitions work through
-- Neovim's LSP client, and so with whatever is already set up for it.
local api = vim.api
local cider = require("cider")
local parse = require("cider.parse")

local M = {}

local Kind = vim.lsp.protocol.CompletionItemKind
local kinds = {
  ["function"] = Kind.Function,
  macro = Kind.Function,
  ["special-form"] = Kind.Keyword,
  var = Kind.Variable,
  ["local"] = Kind.Variable,
  namespace = Kind.Module,
  class = Kind.Class,
  method = Kind.Method,
  ["static-method"] = Kind.Method,
  field = Kind.Field,
  ["static-field"] = Kind.Field,
  keyword = Kind.Keyword,
  resource = Kind.File,
}

-- Sends MSG for the namespace of BUF and calls CB with the response, which
-- is empty when there's no connection. When EMPTY says there's nothing in
-- it the request is repeated for the user namespace, as that of a file
-- doesn't exist until the file is loaded.
local function request(buf, msg, empty, cb)
  local conn = cider.conn
  if not conn then
    return cb({})
  end
  msg.ns = cider.buffer_ns(buf)
  conn:send(msg, function(response)
    if empty(response) and msg.ns ~= "user" and not conn.closed then
      conn:send(vim.tbl_extend("force", msg, { ns = "user" }), cb)
    else
      cb(response)
    end
  end)
end

-- Calls CB with what the server knows about SYM, or with nil. That's the
-- answer of cider-nrepl's info op where the server has it, which knows of
-- Java classes and their members too, and of nREPL's lookup otherwise.
-- EXTRA is more to ask the info op with.
local function lookup(buf, sym, cb, extra)
  if sym == "" then
    return cb(nil)
  end
  local op = cider.conn and cider.conn:cider_op("info")
  local msg = op and vim.tbl_extend("force", { op = op, sym = sym }, extra or {}) or { op = "lookup", sym = sym }
  -- The info op answers with the info itself, and lookup with it inside.
  local function found(response)
    local info = op and response or response.info or {}
    return (info.name or info.member or info.class or info.candidates) and info or nil
  end
  request(buf, msg, function(response)
    return not found(response)
  end, function(response)
    cb(found(response))
  end)
end

local function line_at(params)
  local buf = vim.uri_to_bufnr(params.textDocument.uri)
  local row, col = params.position.line, params.position.character
  return buf, api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or "", row, col
end

local function qualified_name(info)
  if info.member then
    return info.class .. "/" .. info.member
  end
  -- A class goes by its full name.
  local name = not info.ns and info.class or info.name
  -- A namespace is in none but itself.
  local ns = info.ns ~= "" and info.ns ~= name and info.ns
  return ns and (ns .. "/" .. name) or name
end

-- The top-level form around the cursor, up to column COL of it. By
-- convention such a form starts in the first column.
local function form_before(buf, row, col)
  -- In the REPL it's what's typed at the prompt. Above it is output,
  -- which is no code.
  local repl = cider.repl
  if repl and repl.buf == buf then
    local start_row, start_col = repl:input_start()
    if row < start_row then
      return ""
    end
    local typed = api.nvim_buf_get_text(buf, start_row, start_col, row, math.max(col, row == start_row and start_col or 0), {})
    return table.concat(typed, "\n")
  end
  local lines = api.nvim_buf_get_lines(buf, 0, row + 1, false)
  local first = #lines
  while first > 1 and not lines[first]:find("^%(") do
    first = first - 1
  end
  lines[#lines] = lines[#lines]:sub(1, col)
  return table.concat(lines, "\n", first)
end

local closing = { ["("] = ")", ["["] = "]", ["{"] = "}" }

-- TEXT with the delimiters it leaves open closed, or nil when it ends
-- inside a string.
local function closed(text)
  local _, open, in_string = parse.scan(text)
  if in_string then
    return nil
  end
  -- On a line of their own, as the symbol's line can end in a comment.
  text = text .. "\n"
  for i = #open, 1, -1 do
    text = text .. closing[text:sub(open[i], open[i])]
  end
  return text
end

-- Where the symbol between the columns START and FINISH of ROW is, the
-- way cider-nrepl wants to be told: its top-level form with `__prefix__`
-- in place of the symbol. That's how it knows the locals and the class of
-- what a method is called on. The form is cut off after the symbol's line
-- and closed there, as it's rarely complete while it's being typed.
local function context(buf, row, start, finish)
  -- The REPL's buffer has no top-level forms to find.
  if vim.bo[buf].buftype ~= "" then
    return nil
  end
  local line = api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
  return closed(form_before(buf, row, start) .. "__prefix__" .. line:sub(finish + 1))
end

-- The text of a Java doc comment, which comes in FRAGMENTS of text and of
-- HTML, as Markdown.
local function javadoc(fragments)
  local parts = {}
  for _, fragment in ipairs(fragments) do
    local text = fragment.content
    if fragment.type == "html" then
      text = text
        :gsub("<table.-</table>", "")
        :gsub("<pre>(.-)</pre>%s?", function(code)
          -- A block of code starts on a line of its own.
          if code:find("^%s*\n") then
            return ("\n```java\n%s\n```\n"):format((code:gsub("^%s*\n", ""):gsub("%s+$", "")))
          end
          return ("`%s`"):format((code:gsub("%s+", " ")))
        end)
        :gsub("<i>(.-)</i>", "*%1*")
        :gsub("<[^>]+>", "")
        :gsub("&nbsp;", " ")
        :gsub("&lt;", "<")
        :gsub("&gt;", ">")
        :gsub("&amp;", "&")
    end
    parts[#parts + 1] = text
  end
  return vim.trim(table.concat(parts))
end

-- The docs of INFO as Markdown: its name, its arglists and its docstring.
local function describe(info)
  if info.candidates then
    -- A method that more than one class has, and no telling which it is.
    local all = vim.tbl_map(describe, vim.tbl_values(info.candidates))
    table.sort(all)
    return table.concat(all, "\n\n")
  end
  local header = { qualified_name(info) }
  local arglists = info["arglists-str"]
  if info["forms-str"] then
    header[#header + 1] = info["forms-str"]
  elseif info.member and not info.returns and info.type then
    -- A field.
    header[#header + 1] = "^" .. info.type
  elseif info["annotated-arglists"] then
    vim.list_extend(header, info["annotated-arglists"])
  elseif arglists and arglists ~= "" and arglists ~= "nil" then
    -- The info op has an arglist a line, and lookup has the list of them.
    header[#header + 1] = arglists:find("^%(") and arglists or ("(%s)"):format(arglists:gsub("\n", " "))
  end
  local text = { "```clojure\n" .. table.concat(header, "\n") .. "\n```" }
  if info["special-form"] then
    text[1] = text[1] .. "\nSpecial form"
  end
  if info["doc-fragments"] then
    text[#text + 1] = javadoc(info["doc-fragments"])
    text[#text + 1] = javadoc(info["doc-block-tags-fragments"] or {})
  elseif info.doc then
    text[#text + 1] = (info.doc:gsub("\n%s+", "\n"))
  end
  if type(info["see-also"]) == "table" and #info["see-also"] > 0 then
    text[#text + 1] = "See also: `" .. table.concat(info["see-also"], "`, `") .. "`"
  end
  local url = info.url or info.javadoc
  if url and url:find("^https?://") then
    text[#text + 1] = ("<%s>"):format(url)
  end
  return table.concat(
    vim.tbl_filter(function(part)
      return part ~= ""
    end, text),
    "\n\n"
  )
end

-- Converts the location in a lookup response to a URI. Sources inside a jar
-- are opened through the zip plugin that comes with Neovim. That's a new
-- one since 0.13, with names of its own. The old one has an autocommand
-- group when it's there, also in 0.13 for those who load it.
local function uri(file)
  local jar, entry = file:match("^jar:file:(.+)!/(.+)$")
  if jar then
    -- In a URL a space is %20.
    jar, entry = vim.uri_decode(jar), vim.uri_decode(entry)
    if vim.fn.exists("#zip") == 1 then
      return "zipfile://" .. jar .. "::" .. entry
    end
    return "zip://" .. jar .. "/" .. entry
  end
  if file:find("^file:") then
    file = vim.uri_decode((file:gsub("^file:", "")))
  end
  if file:find("^/") then
    return vim.uri_from_fname(file)
  end
end

local handlers = {}

function handlers.initialize(_, cb)
  cb(nil, {
    capabilities = {
      positionEncoding = "utf-8",
      completionProvider = { triggerCharacters = { "/", "." }, resolveProvider = true },
      hoverProvider = true,
      definitionProvider = true,
      signatureHelpProvider = { triggerCharacters = { " " } },
    },
    serverInfo = { name = "cider.nvim" },
  })
end

function handlers.shutdown(_, cb)
  cb(nil, nil)
end

handlers["textDocument/completion"] = function(params, cb)
  local buf, line, row, col = line_at(params)
  local prefix, start = parse.symbol_at(line, col, true)
  if prefix == "" then
    return cb(nil, { isIncomplete = true, items = {} })
  end
  -- cider-nrepl's op for it knows more than nREPL's: the locals, the
  -- keywords, and the methods of what they're called on.
  local op = cider.conn and cider.conn:cider_op("complete")
  -- All of the symbol gets replaced, also what's after the cursor.
  local finish = start + #parse.symbol_at(line:sub(start + 1), 0)
  local where = op and context(buf, row, start, finish)
  local msg = op and { op = op, prefix = prefix, context = where } or { op = "completions", prefix = prefix }
  request(buf, msg, function(msg)
    return #(msg.completions or {}) == 0
  end, function(msg)
    local items = {}
    for _, c in ipairs(msg.completions or {}) do
      items[#items + 1] = {
        label = c.candidate,
        kind = kinds[c.type],
        detail = c.ns,
        data = { buf = buf, type = c.type, context = where },
        textEdit = {
          newText = c.candidate,
          range = {
            start = { line = row, character = start },
            ["end"] = { line = row, character = finish },
          },
        },
      }
    end
    cb(nil, { isIncomplete = true, items = items })
  end)
end

-- The docs of a candidate are fetched when it's the one selected.
handlers["completionItem/resolve"] = function(item, cb)
  local data = type(item.data) == "table" and item.data or {}
  -- A local or a keyword has none, whatever var has the same name.
  if not data.buf or not api.nvim_buf_is_valid(data.buf) or data.type == "local" or data.type == "keyword" then
    return cb(nil, item)
  end
  lookup(data.buf, item.label, function(info)
    if info then
      item.documentation = { kind = "markdown", value = describe(info) }
    end
    cb(nil, item)
  end, { context = data.context })
end

-- Looks up the symbol at the cursor and calls CB with what's known of it,
-- or with nil.
local function lookup_at(params, cb)
  local buf, line, row, col = line_at(params)
  local sym, start = parse.symbol_at(line, col)
  lookup(buf, sym, cb, { context = context(buf, row, start, start + #sym) })
end

handlers["textDocument/hover"] = function(params, cb)
  lookup_at(params, function(info)
    cb(nil, info and { contents = { kind = "markdown", value = describe(info) } } or nil)
  end)
end

handlers["textDocument/definition"] = function(params, cb)
  lookup_at(params, function(info)
    local locations = {}
    for _, found in ipairs(info and (info.candidates and vim.tbl_values(info.candidates) or { info }) or {}) do
      local target = found.file and uri(found.file)
      if target then
        local pos = { line = (found.line or 1) - 1, character = (found.column or 1) - 1 }
        locations[#locations + 1] = { uri = target, range = { start = pos, ["end"] = pos } }
      end
    end
    table.sort(locations, function(a, b)
      return a.uri < b.uri
    end)
    -- A list only when there's more than a place to go to.
    cb(nil, #locations > 1 and locations or locations[1])
  end)
end

-- The signatures of a function, from what the eldoc view of the info op
-- says of it: the arglists as lists of names and, for a Java method, the
-- types that go with them.
local function signatures_of(info)
  local name = info.name
  if info.kind == "method" then
    name = "." .. name
  elseif info.kind == "constructor" then
    name = name .. "."
  elseif info.kind == "static-method" and info.class then
    name = info.class:match("[^.]+$") .. "/" .. name
  end
  local fragments = info["doc-first-sentence-fragments"]
  local doc = fragments and { kind = "markdown", value = javadoc(fragments) } or info.doc
  local signatures = {}
  for i, arglist in ipairs(info.arglists) do
    local args = {}
    for j, arg in ipairs(arglist) do
      local argtype = ((info.argtypes or {})[i] or {})[j] or ""
      args[#args + 1] = argtype ~= "" and ("^%s %s"):format(argtype, arg) or arg
    end
    signatures[#signatures + 1] = {
      label = ("(%s)"):format(table.concat(vim.list_extend({ name }, args), " ")),
      documentation = doc,
    }
  end
  return signatures
end

handlers["textDocument/signatureHelp"] = function(params, cb)
  local buf, _, row, col = line_at(params)
  -- The call is somewhere in the top-level form around the cursor.
  local text = form_before(buf, row, col)
  -- The function being called is the head of the innermost open list.
  local _, open = parse.scan(text)
  local head, where
  for i = #open, 1, -1 do
    if text:sub(open[i], open[i]) == "(" then
      head = parse.symbol_at(text, open[i])
      -- With the arguments typed so far, which say what class a method
      -- is called on.
      where = vim.bo[buf].buftype == ""
        and closed(text:sub(1, open[i]) .. "__prefix__" .. text:sub(open[i] + #head + 1))
      break
    end
  end
  lookup(buf, head or "", function(info)
    -- A server that knows of no views answers with all of the info.
    if info and info.kind and type(info.arglists) == "table" then
      local signatures = signatures_of(info)
      return cb(nil, #signatures > 0 and { signatures = signatures, activeSignature = 0 } or nil)
    end
    info = info or {}
    local signatures = {}
    -- A special form has forms to show and no arglists.
    for form in (info["forms-str"] or ""):gmatch("[^\n]+") do
      signatures[#signatures + 1] = { label = form, documentation = info.doc }
    end
    -- A member of a Java class goes by another name.
    local name = info.name
    if not name and info.member then
      local static = vim.inspect(info.modifiers or ""):find("static", 1, true)
      name = static and (info.class:match("[^.]+$") .. "/" .. info.member) or "." .. info.member
    end
    local arglists = name and info["arglists-str"] or ""
    for args in arglists:gmatch("%b[]") do
      signatures[#signatures + 1] = {
        label = ("(%s%s)"):format(name, args == "[]" and "" or " " .. args:sub(2, -2)),
        documentation = info.doc,
      }
    end
    cb(nil, #signatures > 0 and { signatures = signatures, activeSignature = 0 } or nil)
  end, { view = "eldoc", context = where or nil })
end

-- With another language server attached to a buffer (clojure-lsp, most
-- likely) both it and the REPL can answer most questions. The REPL goes
-- first, as it knows the program that's running:
--
-- * Docs, definitions and signatures come from the REPL, and from the other
--   server only when the REPL has nothing. Neovim asks every server that
--   says it can answer and shows all it gets, so for as long as we're
--   connected the other servers stop saying so, and we ask them ourselves.
--   That goes for the servers that have no buffers but ours.
-- * Completion comes from both, as only the other server knows the locals
--   and what isn't loaded yet. Candidates it has too are left out of ours.
local providers = {
  ["textDocument/hover"] = "hoverProvider",
  ["textDocument/definition"] = "definitionProvider",
  ["textDocument/signatureHelp"] = "signatureHelpProvider",
}

-- What the other servers said they provide, by client id, before it got
-- hidden from Neovim.
local taken = {}

local function take_over(client)
  local capabilities = client.server_capabilities
  if taken[client.id] or not capabilities then
    return
  end
  local was = {}
  for _, provider in pairs(providers) do
    was[provider] = capabilities[provider]
    capabilities[provider] = false
  end
  taken[client.id] = was
end

local function give_back(id)
  local client = vim.lsp.get_client_by_id(id)
  if client and taken[id] then
    for _, provider in pairs(providers) do
      client.server_capabilities[provider] = taken[id][provider]
    end
  end
  taken[id] = nil
end

local function has_cider(buf)
  return #vim.lsp.get_clients({ bufnr = buf, name = "cider" }) > 0
end

-- What a server says it provides goes for all of its buffers, so only a
-- server that has none but ours is taken over. One that's also attached
-- to other buffers (a spell checker, say) keeps answering Neovim itself.
local function reconcile()
  for _, client in ipairs(vim.lsp.get_clients()) do
    if client.name ~= "cider" then
      local bufs = vim.tbl_keys(client.attached_buffers)
      if #bufs > 0 and vim.iter(bufs):all(has_cider) then
        take_over(client)
      else
        give_back(client.id)
      end
    end
  end
end

-- The other servers attached to BUF that can answer METHOD.
local function others(buf, method)
  return vim.tbl_filter(function(client)
    if client.name == "cider" then
      return false
    end
    local provider = providers[method]
    if provider then
      return (taken[client.id] or {})[provider]
    end
    return client:supports_method(method, buf)
  end, vim.lsp.get_clients({ bufnr = buf }))
end

-- How long the other servers get to answer, in milliseconds. One that's
-- still starting up can take a while.
M.patience = 1000

local function has_answer(result)
  if type(result) ~= "table" then
    return false
  end
  local items = result.items or result.signatures or result.contents or result
  if type(items) == "string" then
    return vim.trim(items) ~= ""
  elseif type(items.value) == "string" then
    -- A hover's text, as MarkupContent or a MarkedString.
    return vim.trim(items.value) ~= ""
  end
  return not vim.tbl_isempty(items)
end

-- PARAMS as CLIENT expects them: positions are in bytes here, and in
-- UTF-16 code units for most servers.
local function params_for(client, params)
  if client.offset_encoding == "utf-8" then
    return params
  end
  local _, line, row, col = line_at(params)
  local character = vim.str_utfindex(line, client.offset_encoding, math.min(col, #line), false)
  return vim.tbl_extend("force", params, { position = { line = row, character = character } })
end

-- The RESULT of CLIENT for METHOD, as an answer of ours: with the
-- positions in bytes.
local function adopt(client, method, result)
  if client.offset_encoding == "utf-8" then
    return result
  end
  if method == "textDocument/hover" then
    -- What the docs are for, which nothing shows.
    result.range = nil
  elseif method == "textDocument/definition" then
    local locations = {}
    local items = vim.lsp.util.locations_to_items(vim.islist(result) and result or { result }, client.offset_encoding)
    for _, item in ipairs(items) do
      local pos = { line = item.lnum - 1, character = item.col - 1 }
      locations[#locations + 1] = {
        uri = item.user_data.uri or item.user_data.targetUri,
        range = { start = pos, ["end"] = pos },
      }
    end
    return locations
  end
  return result
end

-- Asks CLIENTS for METHOD and calls CB with the first answer that has
-- something in it and the client it's from, or with nothing when there's
-- no such answer in time. Returns a function that gives up on it, after
-- which CB isn't called.
local function ask(clients, method, params, cb)
  local buf = vim.uri_to_bufnr(params.textDocument.uri)
  local waiting, settled, timer = #clients, false, nil
  local asked = {}
  local function settle(...)
    if settled then
      return
    end
    settled = true
    -- Unless it's the timer that got us here, which closes itself.
    if not timer:is_closing() then
      timer:close()
    end
    -- Whoever hasn't answered yet doesn't have to anymore.
    for client, id in pairs(asked) do
      client:cancel_request(id)
    end
    if cb then
      cb(...)
    end
  end
  timer = vim.defer_fn(settle, M.patience)
  for _, client in ipairs(clients) do
    local answered = false
    local ok, id = client:request(method, params_for(client, params), function(err, result)
      answered = true
      asked[client] = nil
      waiting = waiting - 1
      if not err and has_answer(result) then
        settle(result, client)
      elseif waiting == 0 then
        settle()
      end
    end, buf)
    if not ok then
      waiting = waiting - 1
    elseif not answered then
      asked[client] = id
    end
  end
  if waiting == 0 then
    settle()
  end
  return function()
    cb = nil
    settle()
  end
end

-- Answers METHOD: CB gets the response. Returns a function that gives up
-- on what's asked of other servers for it.
local function answer(method, params, cb)
  local handler = handlers[method]
  local clients = method:find("^textDocument/") and others(vim.uri_to_bufnr(params.textDocument.uri), method) or {}
  if #clients == 0 then
    handler(params, cb)
    return function() end
  end
  if providers[method] then
    local cancel = function() end
    handler(params, function(err, result)
      if err or has_answer(result) then
        return cb(err, result)
      end
      cancel = ask(clients, method, params, function(theirs, client)
        cb(nil, theirs and adopt(client, method, theirs) or nil)
      end)
    end)
    return function()
      cancel()
    end
  end
  -- Completion. Both get asked at once, and what the others have too is
  -- left out of ours.
  local ours, theirs, asked = nil, nil, false
  local function merge()
    if not ours or not asked then
      return
    end
    local known = {}
    for _, item in ipairs(theirs and (theirs.items or theirs) or {}) do
      known[item.label] = true
    end
    if ours.result then
      ours.result.items = vim.tbl_filter(function(item)
        return not known[item.label]
      end, ours.result.items)
    end
    cb(ours.err, ours.result)
  end
  handler(params, function(err, result)
    ours = { err = err, result = result }
    merge()
  end)
  return ask(clients, method, params, function(result)
    theirs, asked = result, true
    merge()
  end)
end

local function server(dispatchers)
  local closing = false
  local request_id = 0
  -- How to give up on the requests that haven't got their response yet,
  -- by id.
  local cancels = {}
  local function exit()
    if not closing then
      closing = true
      vim.tbl_map(give_back, vim.tbl_keys(taken))
      dispatchers.on_exit(0, 0)
    end
  end
  return {
    -- ANSWERED is how Neovim learns that the request is over.
    request = function(method, params, cb, answered)
      request_id = request_id + 1
      local id = request_id
      local done = false
      -- A request gets one response, whether it's cancelled or not.
      local function respond(...)
        if not done then
          done = true
          cancels[id] = nil
          if answered then
            answered(id)
          end
          cb(...)
        end
      end
      if not handlers[method] then
        respond({ code = vim.lsp.protocol.ErrorCodes.MethodNotFound, message = "method not found: " .. method })
        return true, id
      end
      local cancel = answer(method, params, respond)
      if not done then
        cancels[id] = function()
          cancel()
          respond({ code = vim.lsp.protocol.ErrorCodes.RequestCancelled, message = "cancelled" })
        end
      end
      return true, id
    end,
    notify = function(method, params)
      if method == "exit" then
        exit()
      elseif method == "$/cancelRequest" and cancels[params.id] then
        cancels[params.id]()
      end
      return true
    end,
    is_closing = function()
      return closing
    end,
    terminate = exit,
  }
end

local group = "cider.lsp"

-- Attaches the server to BUF. A buffer without a name has no URI for the
-- requests to find it by, so it does without.
function M.attach(buf)
  if api.nvim_buf_get_name(buf) == "" then
    return
  end
  -- Whatever else is attached to a buffer of ours, now or later, leaves
  -- the docs, definitions and signatures to us.
  api.nvim_create_autocmd({ "LspAttach", "LspDetach" }, {
    group = api.nvim_create_augroup(group, { clear = true }),
    callback = function()
      -- After the event, when who's attached to what is up to date.
      vim.schedule(reconcile)
    end,
  })
  vim.lsp.start({ name = "cider", cmd = server }, { bufnr = buf })
end

function M.stop()
  pcall(api.nvim_del_augroup_by_name, group)
  vim.tbl_map(give_back, vim.tbl_keys(taken))
  for _, client in ipairs(vim.lsp.get_clients({ name = "cider" })) do
    client:stop()
  end
end

return M
