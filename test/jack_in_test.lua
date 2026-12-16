local helper = require("helper")
local eq = helper.eq
local jack_in = require("cider.jack_in")

test("jack-in: reads the address a server prints", function()
  eq(
    { "127.0.0.1", 49778 },
    { jack_in.address("nREPL server started on port 49778 on host 127.0.0.1 - nrepl://127.0.0.1:49778\n") }
  )
  eq({ "127.0.0.1", 49776 }, { jack_in.address("Started nREPL server at 127.0.0.1:49776\nFor more info...") })
  -- Not from a line that's still arriving.
  eq({}, { jack_in.address("Started nREPL server at 127.0.0.1:49") })
  eq({}, { jack_in.address("nREPL server started on port 49778 on host 127.0") })
  -- Not yet: the port may still be arriving.
  eq({}, { jack_in.address("Downloading: nrepl/nrepl/1.8.0/nrepl-1.8.0.pom from clojars\n") })
end)

test("jack-in: the Clojure CLI gets the aliases asked for, and ours last", function()
  local command = jack_in.tool("clojure-cli").command
  eq("-M:cider/nrepl", command()[4])
  assert(command()[3]:find('cider/cider-nrepl {:mvn/version "' .. jack_in.cider_nrepl_version, 1, true))
  eq({
    "lein", "update-in", ":dependencies", "conj", '[nrepl/nrepl "' .. jack_in.nrepl_version .. '"]', "--",
    "update-in", ":plugins", "conj", '[cider/cider-nrepl "' .. jack_in.cider_nrepl_version .. '"]', "--",
    "repl", ":headless",
  }, jack_in.tool("lein").command())
  vim.g.cider_clojure_cli_aliases = ":dev:test"
  eq("-M:dev:test:cider/nrepl", command()[4])
  vim.g.cider_clojure_cli_aliases = nil
end)

-- The tool that's there to start a server with: where the tests run with
-- nREPL on the JVM there may be no babashka, and the other way around.
-- `complaint` is some of what it says about a file that ends too early.
local tool = helper.jvm
    and { name = "clojure-cli", marker = "deps.edn", command = "clojure", complaint = "Error building classpath" }
  or { name = "babashka", marker = "bb.edn", command = "bb", complaint = "EOF" }

-- A child that isn't connected, in a file of a project with FILES, a map
-- of names to contents.
local function project(files)
  local dir = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)/")) .. "/" .. vim.fn.fnamemodify(vim.fn.tempname(), ":t")
  vim.fn.mkdir(dir .. "/src/demo", "p")
  for name, contents in pairs(files) do
    vim.fn.writefile(vim.split(contents, "\n"), dir .. "/" .. name)
  end
  vim.fn.writefile({ "(ns demo.core)", "", "(def answer 42)" }, dir .. "/src/demo/core.clj")
  local child = helper.nvim()
  child.lua("require('cider').quit() vim.cmd.stopinsert() vim.cmd.edit(...)", dir .. "/src/demo/core.clj")
  child.dir = dir

  function child.connected()
    assert(vim.wait(120000, function()
      return child.lua("return require('cider').repl ~= nil")
    end, 50), "it didn't connect:\n" .. child.messages())
  end

  return child
end

local function pid_of_server(child)
  return child.lua([[
    for _, pid in ipairs(vim.api.nvim_get_proc_children(vim.fn.getpid())) do
      return pid
    end
  ]])
end

local function alive(pid)
  return vim.uv.kill(pid, 0) == 0
end

test("jack-in: starts the server of a project and connects", function()
  local child = project({ [tool.marker] = '{:paths ["src"]}' })
  child.lua("vim.cmd.CiderJackIn()")
  child.connected()
  assert(child.messages():find("cider: starting nREPL with " .. tool.command .. " in", 1, true), child.messages())
  -- It runs in the project, so the project's code is there.
  child.keys("(require 'demo.core) demo.core/answer<CR>")
  child.wait_for("42")

  local pid = pid_of_server(child)
  assert(pid and alive(pid))
  child.lua("vim.cmd.CiderQuit()")
  assert(vim.wait(5000, function()
    return not alive(pid)
  end, 20), "the server is still running")
  eq(false, child.lua("return require('cider.jack_in').running()"))
end)

test("jack-in: the server goes away with Neovim", function()
  local child = project({ [tool.marker] = "{}" })
  child.lua("vim.cmd.CiderJackIn()")
  child.connected()
  local pid = pid_of_server(child)
  child.stop()
  assert(vim.wait(5000, function()
    return not alive(pid)
  end, 20), "the server is still running")
end)

test("jack-in: connecting elsewhere stops the server", function()
  local child = project({ [tool.marker] = "{}" })
  child.lua("vim.cmd.CiderJackIn()")
  child.connected()
  local pid = pid_of_server(child)
  child.lua("vim.cmd.stopinsert() require('cider').connect(...)", "127.0.0.1:" .. helper.server())
  assert(vim.wait(5000, function()
    return not alive(pid)
  end, 20), "the server is still running")
  child.connected()
end)

test("jack-in: connecting to the server it started keeps it", function()
  local child = project({ [tool.marker] = "{}" })
  child.lua("vim.cmd.CiderJackIn()")
  child.connected()
  local pid = pid_of_server(child)
  local port = child.lua("return require('cider').conn.port")
  child.lua("vim.cmd.stopinsert() require('cider').connect(...)", tostring(port))
  child.lua("vim.wait(300)")
  child.connected()
  assert(alive(pid), "the server was stopped")
  -- And it still answers.
  child.lua("require('cider').repl:eval('(* 6 7)')")
  child.wait_for("42")
end)

test("jack-in: says what the server printed when it doesn't start", function()
  local child = project({ [tool.marker] = "{:paths" })
  child.lua("vim.cmd.CiderJackIn()")
  local messages
  assert(vim.wait(60000, function()
    messages = child.messages()
    return messages:find(tool.command .. " exited with code", 1, true) ~= nil
  end, 50), messages)
  assert(messages:find(tool.complaint, 1, true), messages)
  eq(false, child.lua("return require('cider.jack_in').running()"))
end)

test("jack-in: asks which tool to use when a project has the files of several", function()
  local child = project({ ["bb.edn"] = "{}", ["deps.edn"] = "{}" })
  child.lua([[
    local name = ...
    vim.ui.select = function(items, opts, choose)
      offered = vim.tbl_map(opts.format_item, items)
      choose(vim.iter(items):find(function(item)
        return item.name == name
      end))
    end
    vim.cmd.CiderJackIn()
  ]], tool.name)
  child.connected()
  eq({ "clojure-cli (deps.edn)", "babashka (bb.edn)" }, child.lua("return offered"))
  assert(child.messages():find("cider: starting nREPL with " .. tool.command .. " in", 1, true), child.messages())
end)

test("jack-in: needs to be told the tool where there's no project", function()
  local child = project({})
  -- An error message is an error for whoever runs the command from Lua.
  child.lua("pcall(vim.cmd.CiderJackIn)")
  assert(child.messages():find("no deps.edn, project.clj or bb.edn here", 1, true), child.messages())
  child.lua("pcall(vim.cmd.CiderJackIn, 'no-such-tool')")
  assert(child.messages():find("no-such-tool isn't one of clojure-cli, lein, babashka", 1, true), child.messages())
  child.lua("vim.cmd.CiderJackIn(...)", tool.name)
  child.connected()
end)

if helper.jvm then
  test("jack-in: the Clojure CLI starts the nREPL we ask for, with cider-nrepl", function()
    local child = project({ ["deps.edn"] = "{}" })
    child.lua("vim.cmd.CiderJackIn()")
    child.connected()
    child.wait_for("nrepl " .. jack_in.nrepl_version)
    assert(child.lua("return require('cider').conn.ops['cider/macroexpand'] ~= nil"))
  end)

  test("jack-in: cider-nrepl can be left out", function()
    local child = project({ ["deps.edn"] = "{}" })
    child.lua("vim.g.cider_inject_cider_nrepl = false vim.cmd.CiderJackIn()")
    child.connected()
    eq(false, child.lua("return require('cider').conn.ops['cider/macroexpand'] ~= nil"))
  end)
end
