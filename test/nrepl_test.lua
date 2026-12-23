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

test("nrepl: an evaluation waits for the one that creates its namespace", function()
  local conn = assert(connect(helper.server()))
  local value, status
  conn:send({ op = "load-file", file = "(ns waits.core)\n(def answer 42)\n", ["file-name"] = "core.clj" }, nil, true)
  conn:eval("answer", function(msg)
    value = msg.value or value
    status = nrepl.has_status(msg, "done") and msg.status or status
  end, { ns = "waits.core" })
  -- It's not sent before the file has loaded.
  eq(2, #conn.queue)
  vim.wait(5000, function()
    return status
  end, 10)
  eq({ "42", { "done" } }, { value, status })
  eq({}, conn.queue)
  conn:close()
end)

test("nrepl: an interrupted evaluation that waits is never sent", function()
  local conn = assert(connect(helper.server()))
  local first, second
  local running = conn:eval("(Thread/sleep 60000)", function(msg)
    first = nrepl.has_status(msg, "done") and msg.status or first
  end)
  local waiting = conn:eval("(def never-evaluated 1)", function(msg)
    second = msg.status
  end)
  conn:interrupt(waiting)
  vim.wait(2000, function()
    return second
  end, 10)
  eq({ "done", "interrupted" }, second)
  eq(1, #conn.queue)
  -- What comes next still gets its turn.
  local value
  conn:eval("(resolve 'never-evaluated)", function(msg)
    value = msg.value or value
  end)
  conn:interrupt(running)
  vim.wait(5000, function()
    return value
  end, 10)
  assert(vim.tbl_contains(first, "interrupted"), vim.inspect(first))
  eq("nil", value)
  conn:close()
end)

test("nrepl: an interrupt sent right after its evaluation still stops it", function()
  local conn = assert(connect(helper.server()))
  local status
  conn:interrupt(conn:eval("(Thread/sleep 60000)", function(msg)
    status = nrepl.has_status(msg, "done") and msg.status or status
  end))
  vim.wait(5000, function()
    return status
  end, 10)
  assert(status and vim.tbl_contains(status, "interrupted"), vim.inspect(status))
  conn:close()
end)

test("nrepl: a handler that fails doesn't keep the next evaluation waiting", function()
  local conn = assert(connect(helper.server()))
  local value
  conn:eval('(do (println "x") 1)', function(msg)
    if msg.out or msg.value then
      error("failing on purpose")
    end
  end)
  conn:eval("2", function(msg)
    value = msg.value or value
  end)
  -- The error is reported once the responses have been handled.
  local reported = {}
  local notify = vim.schedule
  vim.schedule = function(fn)
    notify(function()
      local ok, err = pcall(fn)
      reported[#reported + 1] = not ok and err or nil
    end)
  end
  vim.wait(5000, function()
    return value
  end, 10)
  vim.schedule = notify
  eq("2", value)
  assert(#reported > 0 and reported[1]:find("failing on purpose", 1, true), vim.inspect(reported))
  conn:close()
end)

-- A server that loses an evaluation: it never answers it, and has nothing
-- to interrupt.
test("nrepl: an evaluation the server has lost doesn't keep the next one waiting", function()
  local bencode = require("cider.bencode")
  local server, client, evaluated = vim.uv.new_tcp(), vim.uv.new_tcp(), {}
  server:bind("127.0.0.1", 0)
  server:listen(1, function()
    server:accept(client)
    client:read_start(function(_, chunk)
      for _, msg in ipairs(chunk and bencode.decode_all(chunk) or {}) do
        local answer = { id = msg.id, status = { "done" } }
        if msg.op == "clone" then
          answer["new-session"] = "s"
        elseif msg.op == "interrupt" then
          answer.status = { "done", "session-idle" }
        elseif msg.op == "eval" then
          evaluated[#evaluated + 1] = msg.code
        end
        if msg.code ~= "lost" then
          client:write(bencode.encode(answer))
        end
      end
    end)
  end)
  local conn = assert(connect(server:getsockname().port, { host = "127.0.0.1" }))
  local lost, found
  local id = conn:eval("lost", function(msg)
    lost = msg.status
  end)
  conn:eval("found", function(msg)
    found = msg.status
  end)
  conn:interrupt(id)
  vim.wait(5000, function()
    return found
  end, 10)
  eq({ { "done", "interrupted" }, { "done" }, { "lost", "found" } }, { lost, found, evaluated })
  conn:close()
  client:close()
  server:close()
end)

if helper.cider then
  test("nrepl: interrupting a test run leaves nothing behind it waiting forever", function()
    local conn = assert(connect(helper.server()))
    local loaded, tests, waiting
    conn:send({
      op = "load-file",
      file = "(ns slow.core-test (:require [clojure.test :refer [deftest]]))\n(deftest slow (Thread/sleep 60000))\n",
      ["file-name"] = "core_test.clj",
    }, function(msg)
      loaded = loaded or nrepl.has_status(msg, "done")
    end, true)
    local run = conn:send({ op = "cider/test", ns = "slow.core-test" }, function(msg)
      tests = nrepl.has_status(msg, "done") and msg.status or tests
    end, true)
    local eval = conn:eval(":waiting", function(msg)
      waiting = msg.status or waiting
    end)
    vim.wait(5000, function()
      return loaded
    end, 10)
    conn:interrupt(eval)
    conn:interrupt(run)
    vim.wait(5000, function()
      return tests and waiting
    end, 10)
    eq({ "done", "interrupted" }, waiting)
    assert(tests, "the tests never finished")
    local value
    -- The tests share the server, and nobody else wants to run this one.
    conn:eval("(do (remove-ns 'slow.core-test) (+ 1 2))", function(msg)
      value = msg.value or value
    end)
    vim.wait(5000, function()
      return value
    end, 10)
    eq("3", value)
    conn:close()
  end)
end
