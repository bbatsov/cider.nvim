local nrepl = require("cider.nrepl")
local helper = require("helper")
local eq = helper.eq

local function connect(port, opts)
  local conn, err, done
  nrepl.connect(vim.tbl_extend("force", {
    host = "localhost",
    port = port,
    on_connect = function(c, e)
      conn, err, done = c, e, true
    end,
  }, opts or {}))
  vim.wait(5000, function()
    return done
  end, 10)
  return conn, err
end

test("nrepl: connects, creates a session and describes the server", function()
  local conn = assert(connect(helper.server()))
  assert(conn.session, "no session")
  assert(conn.ops.eval, "the server doesn't list the eval op")
  conn:close()
end)

test("nrepl: eval streams output, the value and a final done", function()
  local conn = assert(connect(helper.server()))
  local out, value, done = "", nil, false
  conn:eval('(do (println "hi") (+ 1 2))', function(msg)
    out = out .. (msg.out or "")
    value = msg.value or value
    done = done or nrepl.has_status(msg, "done")
  end)
  vim.wait(5000, function()
    return done
  end, 10)
  eq({ "hi\n", "3", true }, { out, value, done })
  eq({}, conn.handlers)
  conn:close()
end)

test("nrepl: reports a refused connection", function()
  local conn, err = connect(1)
  eq(nil, conn)
  assert(err, "no error")
end)

test("nrepl: reports a server that hangs up instead of answering", function()
  local server = vim.uv.new_tcp()
  server:bind("127.0.0.1", 0)
  server:listen(1, function()
    local client = vim.uv.new_tcp()
    server:accept(client)
    client:close()
  end)
  local conn, err = connect(server:getsockname().port)
  server:close()
  eq(nil, conn)
  assert(err, "no error")
end)

test("nrepl: gives up on a server that never answers", function()
  local server, clients = vim.uv.new_tcp(), {}
  server:bind("127.0.0.1", 0)
  server:listen(1, function()
    clients[#clients + 1] = vim.uv.new_tcp()
    server:accept(clients[#clients])
  end)
  local conn, err = connect(server:getsockname().port, { host = "127.0.0.1", timeout = 200 })
  server:close()
  eq({ nil, "no answer, is that an nREPL server?" }, { conn, err })
end)

test("nrepl: answers pending requests when the connection goes away", function()
  local conn = assert(connect(helper.server()))
  local status
  conn:eval("(Thread/sleep 60000)", function(msg)
    status = msg.status
  end)
  conn.tcp:shutdown()
  conn:_on_read(nil, nil)
  vim.wait(2000, function()
    return status
  end, 10)
  eq({ "done", "connection-closed" }, status)
  eq(nil, conn:send({ op = "describe" }))
end)
