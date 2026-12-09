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

local function server(dispatchers)
  local closing = false
  local request_id = 0
  local function exit()
    if not closing then
      closing = true
      dispatchers.on_exit(0, 0)
    end
  end
  return {
    request = function(method, params, cb)
      request_id = request_id + 1
      local handler = handlers[method]
      if handler then
        handler(params, cb)
      else
        cb({ code = vim.lsp.protocol.ErrorCodes.MethodNotFound, message = "method not found: " .. method })
      end
      return true, request_id
    end,
    notify = function(method)
      if method == "exit" then
        exit()
      end
      return true
    end,
    is_closing = function()
      return closing
    end,
    terminate = exit,
  }
end

-- Attaches the server to BUF. A buffer without a name has no URI for the
-- requests to find it by, so it does without.
function M.attach(buf)
  if api.nvim_buf_get_name(buf) == "" then
    return
  end
  vim.lsp.start({ name = "cider", cmd = server }, { bufnr = buf })
end

function M.stop()
  for _, client in ipairs(vim.lsp.get_clients({ name = "cider" })) do
    client:stop()
  end
end

return M
