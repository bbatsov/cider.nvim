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

-- Calls CB with what the server knows about SYM, or with nil.
local function lookup(buf, sym, cb)
  if sym == "" then
    return cb(nil)
  end
  local function found(msg)
    return msg.info and msg.info.name
  end
  request(buf, { op = "lookup", sym = sym }, function(msg)
    return not found(msg)
  end, function(msg)
    cb(found(msg) and msg.info or nil)
  end)
end

local function line_at(params)
  local buf = vim.uri_to_bufnr(params.textDocument.uri)
  local row, col = params.position.line, params.position.character
  return buf, api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or "", row, col
end

local function qualified_name(info)
  return info.ns and info.ns ~= "" and (info.ns .. "/" .. info.name) or info.name
end

-- Converts the location in a lookup response to a URI. Sources inside a jar
-- are opened through the zip plugin that comes with Neovim.
local function uri(file)
  local jar, entry = file:match("^jar:file:(.+)!/(.+)$")
  if jar then
    return "zipfile://" .. jar .. "::" .. entry
  end
  file = file:gsub("^file:", "")
  if file:find("^/") then
    return vim.uri_from_fname(file)
  end
end

local handlers = {}

function handlers.initialize(_, cb)
  cb(nil, {
    capabilities = {
      positionEncoding = "utf-8",
      completionProvider = { triggerCharacters = { "/", "." } },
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
  request(buf, { op = "completions", prefix = prefix }, function(msg)
    return #(msg.completions or {}) == 0
  end, function(msg)
    local items = {}
    for _, c in ipairs(msg.completions or {}) do
      items[#items + 1] = {
        label = c.candidate,
        kind = kinds[c.type],
        detail = c.ns,
        textEdit = {
          newText = c.candidate,
          range = {
            start = { line = row, character = start },
            ["end"] = { line = row, character = col },
          },
        },
      }
    end
    cb(nil, { isIncomplete = true, items = items })
  end)
end

handlers["textDocument/hover"] = function(params, cb)
  local buf, line, _, col = line_at(params)
  lookup(buf, (parse.symbol_at(line, col)), function(info)
    if not info then
      return cb(nil, nil)
    end
    local header = { qualified_name(info) }
    if info["arglists-str"] and info["arglists-str"] ~= "" then
      header[#header + 1] = info["arglists-str"]
    end
    local text = "```clojure\n" .. table.concat(header, "\n") .. "\n```"
    if info["special-form"] then
      text = text .. "\nSpecial form"
    end
    if info.doc then
      text = text .. "\n\n" .. info.doc:gsub("\n%s+", "\n")
    end
    cb(nil, { contents = { kind = "markdown", value = text } })
  end)
end

handlers["textDocument/definition"] = function(params, cb)
  local buf, line, _, col = line_at(params)
  lookup(buf, (parse.symbol_at(line, col)), function(info)
    local target = info and info.file and uri(info.file)
    if not target then
      return cb(nil, nil)
    end
    local pos = { line = (info.line or 1) - 1, character = (info.column or 1) - 1 }
    cb(nil, { uri = target, range = { start = pos, ["end"] = pos } })
  end)
end

handlers["textDocument/signatureHelp"] = function(params, cb)
  local buf, _, row, col = line_at(params)
  -- The call is somewhere in the top-level form around the cursor, which
  -- by convention starts in the first column.
  local lines = api.nvim_buf_get_lines(buf, 0, row + 1, false)
  local first = #lines
  while first > 1 and not lines[first]:find("^%(") do
    first = first - 1
  end
  lines[#lines] = lines[#lines]:sub(1, col)
  local text = table.concat(lines, "\n", first)
  -- The function being called is the head of the innermost open list.
  local _, open = parse.scan(text)
  local head
  for i = #open, 1, -1 do
    if text:sub(open[i], open[i]) == "(" then
      head = parse.symbol_at(text, open[i])
      break
    end
  end
  lookup(buf, head or "", function(info)
    local arglists = info and info["arglists-str"] or ""
    local signatures = {}
    for args in arglists:gmatch("%b[]") do
      signatures[#signatures + 1] = {
        label = ("(%s%s)"):format(info.name, args == "[]" and "" or " " .. args:sub(2, -2)),
        documentation = info.doc,
      }
    end
    cb(nil, #signatures > 0 and { signatures = signatures, activeSignature = 0 } or nil)
  end)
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
