-- Starting an nREPL server for the project and connecting to it, which
-- CIDER calls jacking in.
local M = {}

-- The nREPL that the Clojure CLI and Leiningen are told to start.
-- babashka comes with its own.
M.nrepl_version = "1.8.0"

-- The cider-nrepl they get too, unless g:cider_inject_cider_nrepl is
-- false. Everything works without it. With it some things work better
-- (macroexpansion, for one), and the server isn't slower to start.
M.cider_nrepl_version = "0.65.1"

local function with_cider_nrepl()
  local wanted = vim.g.cider_inject_cider_nrepl
  -- 0 is how Vim script says no.
  return wanted ~= false and wanted ~= 0
end

-- The build tools, in the order they're offered in. Each has the file
-- that says a project is its own, and a function that returns the command
-- that starts the server on a port of its choosing.
M.tools = {
  {
    name = "clojure-cli",
    marker = "deps.edn",
    command = function()
      -- The alias has the last word on what gets run, whatever the
      -- aliases of the project say.
      local deps = ('{:deps {nrepl/nrepl {:mvn/version "%s"}%s} :aliases {:cider/nrepl {:main-opts ["-m" "nrepl.cmdline"%s]}}}'):format(
        M.nrepl_version,
        with_cider_nrepl() and (' cider/cider-nrepl {:mvn/version "%s"}'):format(M.cider_nrepl_version) or "",
        with_cider_nrepl() and ' "--middleware" "[cider.nrepl/cider-middleware]"' or ""
      )
      return { "clojure", "-Sdeps", deps, "-M" .. (vim.g.cider_clojure_cli_aliases or "") .. ":cider/nrepl" }
    end,
  },
  {
    name = "lein",
    marker = "project.clj",
    command = function()
      local command = { "lein", "update-in", ":dependencies", "conj", ('[nrepl/nrepl "%s"]'):format(M.nrepl_version), "--" }
      if with_cider_nrepl() then
        -- As a plugin, which adds its middleware to the server.
        local plugin = ('[cider/cider-nrepl "%s"]'):format(M.cider_nrepl_version)
        vim.list_extend(command, { "update-in", ":plugins", "conj", plugin, "--" })
      end
      return vim.list_extend(command, { "repl", ":headless" })
    end,
  },
  {
    name = "babashka",
    marker = "bb.edn",
    command = function()
      return { "bb", "nrepl-server", "localhost:0" }
    end,
  },
}

function M.tool(name)
  return vim.iter(M.tools):find(function(tool)
    return tool.name == name
  end)
end

function M.tool_names()
  return vim.tbl_map(function(tool)
    return tool.name
  end, M.tools)
end

-- The host and the port in what a server prints once it's up:
--   nREPL server started on port 49778 on host 127.0.0.1 - nrepl://...
--   Started nREPL server at 127.0.0.1:49776
-- Only whole lines count, as the output arrives in pieces that end
-- anywhere.
function M.address(output)
  output = "\n" .. output
  local port, host = output:match("\nnREPL server started on port (%d+) on host (%S+)[^\n]*\n")
  if not port then
    host, port = output:match("\nStarted nREPL server at (%S+):(%d+)%s*\n")
  end
  return host, tonumber(port)
end

-- Stops PROCESS, a vim.system() one that was started with `detach`, along
-- with whatever it started. Such a process leads a process group of its
-- own, which is how the JVM that a script like lein's started goes away
-- too.
function M.kill(process)
  if vim.fn.has("win32") == 1 or vim.uv.kill(-process.pid, "sigterm") ~= 0 then
    process:kill("sigterm")
  end
end

-- The server that was started here, if any: its process, its port once
-- it's known, and whether it's being stopped.
local server = nil

-- Stops the server started by jacking in.
function M.stop()
  local mine = server
  server = nil
  if mine then
    mine.stopping = true
    M.kill(mine.process)
  end
end

function M.running()
  return server ~= nil
end

-- Whether the server started here is the one listening on PORT.
function M.serves(port)
  return server ~= nil and server.port == port
end

local function notify(text, level)
  vim.notify("cider: " .. text, level)
end

local function start(tool, root)
  local command = tool.command()
  if vim.fn.executable(command[1]) == 0 then
    return notify(("%s isn't installed, or not on the PATH"):format(command[1]), vim.log.levels.ERROR)
  end
  local cider = require("cider")
  -- The connection and the server that are there go first.
  cider.quit()

  local mine = { stopping = false }
  -- What the server printed, apart for stdout and stderr, as a piece of
  -- one can arrive in the middle of a line of the other.
  local output, connecting = { stdout = "", stderr = "" }, false
  local function reader(stream)
    return function(_, data)
      if not data or connecting then
        return
      end
      output[stream] = output[stream] .. data
      local host, port = M.address(output[stream])
      if port then
        connecting = true
        vim.schedule(function()
          if server == mine then
            mine.port = port
            -- A server that can't be connected to is of no use.
            cider.connect_to(host, port, M.stop)
          end
        end)
      end
    end
  end
  -- Short enough to fit the command line, which the command itself and
  -- the path of the project often aren't.
  notify(("starting nREPL with %s in %s"):format(command[1], vim.fs.basename(root)))
  local opts = { cwd = root, text = true, detach = true, stdout = reader("stdout"), stderr = reader("stderr") }
  mine.process = vim.system(command, opts, function(result)
    vim.schedule(function()
      if server == mine then
        server = nil
      end
      if not mine.stopping and not connecting then
        -- The start and the end of it. The error is at one of them, and
        -- between them there can be screens of downloads or of a stack
        -- trace.
        local lines = vim.split(vim.trim(output.stderr .. output.stdout), "\n")
        if #lines > 20 then
          lines = vim.list_extend(vim.list_extend(vim.list_slice(lines, 1, 10), { "..." }), vim.list_slice(lines, #lines - 9))
        end
        local said = table.concat(lines, "\n")
        notify(("%s exited with code %d:\n%s"):format(command[1], result.code, said), vim.log.levels.ERROR)
      end
    end)
  end)
  server = mine
end

-- Starts an nREPL server for the project of the current buffer and
-- connects to it. NAME says which build tool to start it with, for a
-- project that has the files of several, or for a directory that has
-- none.
function M.jack_in(name)
  local dir = vim.fs.dirname(vim.api.nvim_buf_get_name(0))
  if not dir or not vim.uv.fs_stat(dir) then
    dir = vim.fn.getcwd()
  end
  if name and name ~= "" then
    local tool = M.tool(name)
    if not tool then
      return notify(("%s isn't one of %s"):format(name, table.concat(M.tool_names(), ", ")), vim.log.levels.ERROR)
    end
    return start(tool, vim.fs.root(dir, tool.marker) or vim.fn.getcwd())
  end

  local markers = vim.tbl_map(function(tool)
    return tool.marker
  end, M.tools)
  local root = vim.fs.root(dir, markers)
  if not root then
    return notify(
      ("no %s here. To start a server anyway say which one, e.g. :CiderJackIn babashka"):format(
        table.concat(markers, ", "):gsub(", ([^,]+)$", " or %1")
      ),
      vim.log.levels.ERROR
    )
  end
  local found = vim.tbl_filter(function(tool)
    return vim.uv.fs_stat(vim.fs.joinpath(root, tool.marker)) ~= nil
  end, M.tools)
  if #found == 1 then
    return start(found[1], root)
  end
  vim.ui.select(found, {
    prompt = "Start the server with",
    format_item = function(tool)
      return ("%s (%s)"):format(tool.name, tool.marker)
    end,
  }, function(tool)
    if tool then
      -- With the list still on the screen what start() says would take
      -- an Enter to get past.
      vim.cmd.redraw()
      start(tool, root)
    end
  end)
end

return M
