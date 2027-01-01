local nrepl = require("cider.nrepl")
local parse = require("cider.parse")
local repl = require("cider.repl")

local M = {}

M.version = "0.1.0"

-- The current connection and its REPL.
M.conn = nil
M.repl = nil

-- The port in the .nrepl-port file of the project, which the server
-- writes when it starts.
function M.port_from_file()
  local file = vim.fs.find(".nrepl-port", { upward = true, type = "file" })[1]
  if file then
    return tonumber(vim.fn.readfile(file)[1])
  end
end

-- Parses "port" or "host:port". Returns the host and the port.
function M.parse_target(target)
  if target:find("^%d+$") then
    return "localhost", tonumber(target)
  end
  local host, port = target:match("^(.+):(%d+)$")
  return host, tonumber(port)
end

-- Bumped by every connect and quit, so that a connection that takes a while
-- to come up can tell it's no longer wanted.
local generation = 0

-- Connects to an nREPL server and opens its REPL. TARGET is "port" or
-- "host:port". Without it the port comes from the project's .nrepl-port.
function M.connect(target)
  local host, port = "localhost", nil
  if target and target ~= "" then
    host, port = M.parse_target(target)
    if not port then
      return vim.notify(("cider: %s isn't a port or a host:port"):format(target), vim.log.levels.ERROR)
    end
  else
    port = M.port_from_file()
    if not port then
      return vim.notify("cider: no port given and no .nrepl-port file found", vim.log.levels.ERROR)
    end
  end
  -- The server that :CiderJackIn started isn't needed anymore, unless
  -- it's the one to connect to: its .nrepl-port is found like any other.
  local jack_in = require("cider.jack_in")
  if not jack_in.serves(port) then
    jack_in.stop()
  end
  M.connect_to(host, port)
end

local disconnect

-- Connects to the nREPL server at HOST and PORT and opens its REPL, in
-- place of the connection that's there. FAILED, if given, is called when
-- it can't connect.
function M.connect_to(host, port, failed)
  disconnect()
  local mine = generation
  local this
  nrepl.connect({
    host = host,
    port = port,
    on_connect = function(conn, err)
      if not conn then
        if failed then
          failed()
        end
        return vim.notify(("cider: can't connect to %s:%d: %s"):format(host, port, err), vim.log.levels.ERROR)
      end
      if mine ~= generation then
        return conn:close()
      end
      this = conn
      M.conn = conn
      M.repl = repl.new(conn)
      local mine_repl = M.repl
      M.repl:open()
      -- Without its buffer there's no REPL, and so no point in the
      -- connection. A buffer that's deleted is still there, but no
      -- prompt buffer anymore.
      vim.api.nvim_create_autocmd({ "BufWipeout", "BufUnload" }, {
        buffer = M.repl.buf,
        callback = vim.schedule_wrap(function()
          -- Also when the server is gone already, and only the REPL is
          -- left.
          if M.repl == mine_repl then
            M.quit()
          end
        end),
      })
      require("cider.lsp").attach(M.repl.buf)
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "clojure" then
          require("cider.lsp").attach(buf)
        end
      end
    end,
    on_close = function()
      if M.conn ~= this then
        return
      end
      if M.repl then
        M.repl:info("\n;; Connection closed")
      end
      M.conn = nil
      require("cider.lsp").stop()
    end,
  })
end

-- The REPL to evaluate in, or nil, with a note saying why, when there's no
-- connection.
function M.connected_repl()
  if M.conn and M.repl then
    return M.repl
  end
  vim.notify("cider: not connected, use :CiderJackIn or :CiderConnect", vim.log.levels.WARN)
end

-- The namespace BUF is about: the one its file declares, the REPL's for
-- the REPL, the one in b:cider_ns, and user when there's none.
function M.buffer_ns(buf)
  if M.repl and M.repl.buf == buf then
    return M.repl.ns
  end
  -- A buffer that shows code of a namespace without being its file.
  if vim.b[buf].cider_ns then
    return vim.b[buf].cider_ns
  end
  -- The ns form is at the top of a file, so that's all that gets read.
  local top = vim.api.nvim_buf_get_lines(buf, 0, 500, false)
  return parse.ns(table.concat(top, "\n")) or "user"
end

function M.open_repl()
  if M.repl then
    M.repl:open()
  else
    M.connected_repl()
  end
end

-- A function that calls METHOD of the REPL, when there's a connection.
local function on_repl(method)
  return function()
    local connected = M.connected_repl()
    if connected then
      connected[method](connected)
    end
  end
end

M.interrupt = on_repl("interrupt")
M.last_error = on_repl("last_error")
M.clear_repl = on_repl("clear")

function disconnect()
  generation = generation + 1
  require("cider.lsp").stop()
  if M.conn then
    M.conn:close()
    M.conn = nil
  end
  local old = M.repl
  M.repl = nil
  if old then
    pcall(vim.api.nvim_buf_delete, old.buf, { force = true })
  end
end

-- Closes the connection and its REPL, and stops the server if it was
-- started with :CiderJackIn.
function M.quit()
  disconnect()
  require("cider.jack_in").stop()
end

function M.jack_in(tool)
  require("cider.jack_in").jack_in(tool)
end

return M
