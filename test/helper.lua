local M = {}

M.root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")

function M.eq(expected, actual)
  if not vim.deep_equal(expected, actual) then
    error(("expected %s, got %s"):format(vim.inspect(expected), vim.inspect(actual)), 2)
  end
end

local function free_port()
  local tcp = vim.uv.new_tcp()
  tcp:bind("127.0.0.1", 0)
  local port = tcp:getsockname().port
  tcp:close()
  return port
end

local function listening(port)
  local tcp, result = vim.uv.new_tcp(), nil
  tcp:connect("127.0.0.1", port, function(err)
    result = not err
    tcp:close()
  end)
  vim.wait(1000, function()
    return result ~= nil
  end, 10)
  return result
end

-- Whether the tests talk to nREPL on the JVM (make test-jvm) and not to
-- babashka. The two differ here and there, see AGENTS.md.
-- With CIDER_TEST_SERVER=cider (make test-cider) it's nREPL on the JVM
-- with cider-nrepl, which has ops of its own for some of what we do.
M.cider = vim.env.CIDER_TEST_SERVER == "cider"
M.jvm = M.cider or vim.env.CIDER_TEST_SERVER == "jvm"

-- A directory on the server's classpath, with a space in its name, for
-- the files a test wants the server to find by itself.
local on_classpath = "on the classpath"

local jvm_deps = ('{:paths ["%s"] :deps {nrepl/nrepl {:mvn/version "1.3.1"}}}'):format(on_classpath)
local cider_deps = ('{:paths ["%s"] :deps {nrepl/nrepl {:mvn/version "1.8.0"} cider/cider-nrepl {:mvn/version "0.66.0-alpha2"}}}'):format(
  on_classpath
)

-- Starts an nREPL server, shared by all tests, and returns its port.
function M.server()
  -- It's started once. When that failed, trying again for every test
  -- only takes long.
  assert(not M.server_error, M.server_error)
  if not M.port then
    local port = free_port()
    local command = { "bb", "nrepl-server", tostring(port) }
    if M.jvm then
      command = { "clojure", "-Sdeps", jvm_deps, "-M", "-m", "nrepl.cmdline", "--port", tostring(port) }
    end
    if M.cider then
      command[3] = cider_deps
      vim.list_extend(command, { "--middleware", "[cider.nrepl/cider-middleware]" })
    end
    -- In a directory of its own, so that it doesn't write a .nrepl-port
    -- file here.
    local dir = vim.fn.tempname()
    M.classpath = vim.fs.joinpath(dir, on_classpath)
    vim.fn.mkdir(M.classpath, "p")
    M.classpath = vim.uv.fs_realpath(M.classpath)
    vim.fn.writefile({ ('{:paths ["%s"]}'):format(on_classpath) }, vim.fs.joinpath(dir, "bb.edn"))
    local output = {}
    local function collect(_, data)
      output[#output + 1] = data
    end
    local exited = false
    -- In a process group of its own, which is how to stop the JVM that
    -- the clojure script starts along with the script.
    M.server_process = vim.system(command, { cwd = dir, detach = true, stdout = collect, stderr = collect }, function()
      exited = true
    end)
    local started = vim.wait(120000, function()
      return exited or listening(port)
    end, 100)
    if exited or not started then
      M.stop_server()
      M.server_error = ("the nREPL server (%s) didn't start:\n%s"):format(command[1], table.concat(output))
      error(M.server_error)
    end
    M.port = port
  end
  return M.port
end

-- The Neovims the running test started. The runner stops them when the
-- test is over, whichever way it went.
M.children = {}

function M.stop_children()
  for _, child in ipairs(M.children) do
    child.stop()
  end
  M.children = {}
end

function M.stop_server()
  if M.server_process then
    require("cider.jack_in").kill(M.server_process)
  end
end

-- Starts a Neovim with the plugin loaded, connected to the test server and
-- driven over RPC, so that typing goes through the real input loop.
-- PLUGINS are the directories of other plugins to load in it.
function M.nvim(plugins)
  local socket = vim.fn.tempname()
  local rtp = table.concat(vim.list_extend({ M.root }, plugins or {}), ",")
  local job = vim.fn.jobstart(
    { vim.v.progpath, "--headless", "--clean", "--listen", socket, "--cmd", "set rtp^=" .. rtp },
    { env = { XDG_STATE_HOME = vim.fn.tempname(), XDG_DATA_HOME = vim.fn.tempname() } }
  )
  assert(vim.wait(5000, function()
    return vim.uv.fs_stat(socket) ~= nil
  end, 20), "the child Neovim didn't start")
  local channel = vim.fn.sockconnect("pipe", socket, { rpc = true })

  local child = {}
  M.children[#M.children + 1] = child

  function child.lua(code, ...)
    return vim.rpcrequest(channel, "nvim_exec_lua", code, { ... })
  end

  function child.keys(keys)
    vim.rpcrequest(channel, "nvim_input", keys)
  end

  function child.lines()
    return child.lua("return vim.api.nvim_buf_get_lines(require('cider').repl.buf, 0, -1, false)")
  end

  -- Waits until the REPL buffer contains TEXT, a string that may span lines.
  -- TIMEOUT is in milliseconds, for what takes long on a slow machine.
  function child.wait_for(text, timeout)
    local buffer
    local found = vim.wait(timeout or 5000, function()
      buffer = table.concat(child.lines(), "\n")
      return buffer:find(text, 1, true) ~= nil
    end, 20)
    if not found then
      error(("timed out waiting for %q in:\n%s"):format(text, buffer), 2)
    end
  end

  function child.messages()
    return child.lua("return vim.fn.execute('messages')")
  end

  -- Makes an LSP request at the cursor and returns its result.
  function child.request(method)
    return child.lua([[
      local client = vim.lsp.get_clients({ bufnr = 0, name = "cider" })[1]
      local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
      local response = client:request_sync(..., params, 2000, 0)
      return response and response.result
    ]], method)
  end

  function child.stop()
    pcall(vim.rpcrequest, channel, "nvim_command", "qa!")
    vim.fn.jobstop(job)
  end

  child.lua("require('cider').connect(...)", "127.0.0.1:" .. M.server())
  assert(vim.wait(5000, function()
    return child.lua("return require('cider').repl ~= nil")
  end, 20), "the REPL didn't open")
  return child
end

local source = [[
(ns %s
  (:require [clojure.string :as str]))

(defn greet
  "Greets NAME."
  [name]
  (str "Hello, " name))

(comment
  (greet "nvim")
  (println "printed")
  (/ 1 0))
]]

local count = 0

-- Opens a source file in a child Neovim connected to the test server. The
-- tests share the server, so each gets a namespace of its own. PLUGINS
-- are as for M.nvim().
function M.source_buffer(plugins)
  count = count + 1
  local ns = "demo.core" .. count
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir .. "/demo", "p")
  local file = ("%s/demo/core%d.clj"):format(dir, count)
  vim.fn.writefile(vim.split(source:format(ns), "\n"), file)
  local child = M.nvim(plugins)
  child.ns = ns
  child.lua("vim.cmd.stopinsert() vim.cmd('wincmd p') vim.cmd.edit(...)", file)

  -- Waits for the evaluations to finish.
  function child.idle()
    assert(vim.wait(5000, function()
      return #child.lua("return require('cider').repl.running") == 0
    end, 20), "the evaluation didn't finish")
  end

  -- The inline result in the source buffer: its line, text and highlight.
  function child.result()
    child.idle()
    return child.lua([[
      local ns = vim.api.nvim_get_namespaces()["cider.eval"]
      local mark = vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })[1]
      return mark and { mark[2] + 1, mark[4].virt_text[1][1], mark[4].virt_text[1][2] }
    ]])
  end

  function child.eval_at(line, col, top)
    child.lua("vim.api.nvim_win_set_cursor(0, {...})", line, col)
    child.lua("require('cider.eval').form(...)", top)
  end

  function child.load()
    child.lua("require('cider.eval').buffer()")
    child.idle()
  end

  return child
end

return M
