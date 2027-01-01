-- A small nREPL client: one TCP connection, one session.
local bencode = require("cider.bencode")

local M = {}

local Conn = {}
Conn.__index = Conn

local function has_status(msg, status)
  return msg.status ~= nil and vim.tbl_contains(msg.status, status)
end
M.has_status = has_status

-- Sends MSG and calls CB with every response to it. Returns the message id,
-- or nil when the connection is closed.
--
-- With IN_TURN it's sent when the ones before it are done. That's for
-- what the server runs one at a time anyway (evaluations, loading a file,
-- running tests). It looks for the namespace of an evaluation when the
-- request arrives, so one sent right after the file that creates its
-- namespace would fail. And interrupting what runs makes it forget what
-- it had waiting.
function Conn:send(msg, cb, in_turn)
  if self.closed then
    return nil
  end
  self.next_id = self.next_id + 1
  msg.id = tostring(self.next_id)
  msg.session = msg.session or self.session
  self.handlers[msg.id] = cb
  if in_turn and msg.session == self.session then
    -- The first one in the queue is the one that's running.
    self.queue[#self.queue + 1] = msg
    if #self.queue > 1 then
      return msg.id
    end
  end
  self.tcp:write(bencode.encode(msg))
  return msg.id
end

-- What the server calls cider-nrepl's op NAME, or nil when it doesn't
-- have it. The names without the prefix are the ones older versions have.
function Conn:cider_op(name)
  return self.ops["cider/" .. name] and "cider/" .. name or self.ops[name] and name or nil
end

function Conn:eval(code, cb, opts)
  return self:send(vim.tbl_extend("force", { op = "eval", code = code }, opts or {}), cb, true)
end

-- Interrupts the evaluation with that ID. One that still waits for its
-- turn is never sent, and gets the answer an interrupted one would.
function Conn:interrupt(id)
  for i = 2, #self.queue do
    if self.queue[i].id == id then
      table.remove(self.queue, i)
      vim.schedule(function()
        self:_dispatch({ id = id, status = { "done", "interrupted" }, dropped = true })
      end)
      return id
    end
  end
  -- An interrupt that gets there before the evaluation has started finds
  -- nothing to interrupt, so it's sent again for as long as that's the
  -- answer. If it stays the answer the server has lost the evaluation,
  -- and the ones after it have waited enough.
  local function try(left)
    return self:send({ op = "interrupt", ["interrupt-id"] = id }, function(msg)
      if not has_status(msg, "session-idle") then
        return
      end
      vim.defer_fn(function()
        if not (self.queue[1] and self.queue[1].id == id) then
          return
        elseif left > 0 then
          try(left - 1)
        else
          self:_dispatch({ id = id, status = { "done", "interrupted" } })
        end
      end, 20)
    end)
  end
  return try(50)
end

function Conn:stdin(text)
  return self:send({ op = "stdin", stdin = text })
end

function Conn:close()
  if not self.tcp:is_closing() then
    self.tcp:close()
  end
  self.closed = true
end

function Conn:_dispatch(msg)
  local cb = self.handlers[msg.id]
  if has_status(msg, "done") then
    self.handlers[msg.id] = nil
    if self.queue[1] and self.queue[1].id == msg.id then
      table.remove(self.queue, 1)
      if self.queue[1] and not self.closed then
        self.tcp:write(bencode.encode(self.queue[1]))
      end
    end
  end
  if cb then
    cb(msg)
  elseif self.on_late_output and (msg.out or msg.err) and msg.session == self.session then
    -- What an evaluation left running (a future, a thread) prints after
    -- it's done still comes with the evaluation's id.
    self.on_late_output(msg)
  end
end

function Conn:_on_read(err, chunk)
  if err or not chunk then
    vim.schedule(function()
      local was_closed = self.closed
      self:close()
      -- Nothing will answer the pending requests anymore.
      local handlers = self.handlers
      self.handlers, self.queue = {}, {}
      for id, cb in pairs(handlers) do
        cb({ id = id, status = { "done", "connection-closed" } })
      end
      if not was_closed and self.on_close then
        self.on_close(err)
      end
    end)
    return
  end
  -- A big value comes in many chunks. Decoding what's there after each of
  -- them would read the same text over and over, so that waits until
  -- there's as much as the message needs.
  self.unread[#self.unread + 1] = chunk
  self.unread_size = self.unread_size + #chunk
  if self.unread_size < self.unread_need then
    return
  end
  local msgs, rest, need = bencode.decode_all(table.concat(self.unread))
  self.unread, self.unread_size, self.unread_need = { rest }, #rest, need or 0
  if #msgs > 0 then
    vim.schedule(function()
      for _, msg in ipairs(msgs) do
        -- A handler that fails doesn't get to take the rest with it.
        local ok, failure = xpcall(self._dispatch, debug.traceback, self, msg)
        if not ok then
          vim.schedule(function()
            error(failure, 0)
          end)
        end
      end
    end)
  end
end

-- Tries each address in turn, as "localhost" may resolve to an IPv6
-- address the server isn't listening on.
local function connect_any(addrs, port, i, cb)
  local addr = addrs[i]
  if not addr then
    return cb(nil, "connection refused")
  end
  local tcp = vim.uv.new_tcp()
  tcp:connect(addr.addr, port, function(err)
    if err then
      tcp:close()
      return connect_any(addrs, port, i + 1, cb)
    end
    cb(tcp)
  end)
end

-- Connects to the server at opts.host:opts.port, creates a session and asks
-- the server to describe itself. Calls opts.on_connect with the connection,
-- or with nil and an error message. opts.on_close runs when the server goes
-- away.
function M.connect(opts)
  local finished = false
  local on_connect = vim.schedule_wrap(function(conn, err)
    if not finished then
      finished = true
      opts.on_connect(conn, err)
    end
  end)
  vim.uv.getaddrinfo(opts.host, nil, { socktype = "stream" }, function(err, addrs)
    if err then
      return on_connect(nil, err)
    end
    connect_any(addrs, opts.port, 1, function(tcp, connect_err)
      if not tcp then
        return on_connect(nil, connect_err)
      end
      local conn = setmetatable({
        host = opts.host,
        port = opts.port,
        tcp = tcp,
        handlers = {},
        queue = {},
        next_id = 0,
        unread = {},
        unread_size = 0,
        unread_need = 0,
      }, Conn)
      -- Whatever listens on the port may not be an nREPL server: it can
      -- hang up on us, or never answer.
      function conn.on_close(close_err)
        if finished then
          if opts.on_close then
            opts.on_close(close_err)
          end
        else
          on_connect(nil, close_err or "the server closed the connection")
        end
      end
      vim.defer_fn(function()
        if not finished then
          conn:close()
          on_connect(nil, "no answer, is that an nREPL server?")
        end
      end, opts.timeout or 5000)
      tcp:read_start(function(read_err, chunk)
        conn:_on_read(read_err, chunk)
      end)
      conn:send({ op = "clone" }, function(clone)
        conn.session = clone["new-session"]
        conn:send({ op = "describe" }, function(desc)
          conn.ops = desc.ops or {}
          conn.versions = desc.versions or {}
          on_connect(conn)
        end)
      end)
    end)
  end)
end

return M
