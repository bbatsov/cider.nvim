-- The REPL buffer: a prompt buffer where output streams in above the input.
local api = vim.api
local nrepl = require("cider.nrepl")
local parse = require("cider.parse")

local M = {}

local ns = api.nvim_create_namespace("cider.repl")
local history_max = 500

-- How many lines of output the REPL keeps. A long session's output adds
-- up, and it's all in memory.
M.max_lines = 10000

-- How values are printed: on several lines when they're long, and no more
-- than a megabyte of them, so that (range) doesn't take the server down.
local quota = 1024 * 1024
local print_options = {
  ["nrepl.middleware.print/print"] = "nrepl.util.print/pprint",
  ["nrepl.middleware.print/quota"] = quota,
}

for group, link in pairs({
  CiderReplPrompt = "Keyword",
  CiderReplStdout = "String",
  CiderReplStderr = "DiagnosticError",
  CiderReplInfo = "Comment",
}) do
  api.nvim_set_hl(0, group, { link = link, default = true })
end

local function history_file()
  return vim.fs.joinpath(vim.fn.stdpath("state"), "cider", "repl-history")
end

local function read_history()
  local entries = {}
  local f = io.open(history_file())
  if f then
    for line in f:lines() do
      local ok, entry = pcall(vim.json.decode, line)
      if ok and type(entry) == "string" then
        entries[#entries + 1] = entry
      end
    end
    f:close()
  end
  return entries
end

local function write_history(entries)
  local path = history_file()
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local f = io.open(path, "w")
  if f then
    for i = math.max(1, #entries - history_max + 1), #entries do
      f:write(vim.json.encode(entries[i]), "\n")
    end
    f:close()
  end
end

local Repl = {}
Repl.__index = Repl

-- The position right after the prompt, where the input starts (0-based).
function Repl:input_start()
  local mark = api.nvim_buf_get_mark(self.buf, ":")
  return mark[1] - 1, mark[2]
end

function Repl:input()
  local row, col = self:input_start()
  return table.concat(api.nvim_buf_get_text(self.buf, row, col, -1, -1, {}), "\n")
end

function Repl:set_input(text)
  local row, col = self:input_start()
  api.nvim_buf_set_text(self.buf, row, col, -1, -1, vim.split(text, "\n", { plain = true }))
  local last = api.nvim_buf_line_count(self.buf)
  for _, win in ipairs(vim.fn.win_findbuf(self.buf)) do
    api.nvim_win_set_cursor(win, { last, #api.nvim_buf_get_lines(self.buf, -2, -1, true)[1] })
  end
end

function Repl:highlight_prompt()
  local row, col = self:input_start()
  if col == 0 then
    -- No prompt to highlight while the running code reads from stdin.
    if self.prompt_mark then
      api.nvim_buf_del_extmark(self.buf, ns, self.prompt_mark)
      self.prompt_mark = nil
    end
    return
  end
  self.prompt_mark = api.nvim_buf_set_extmark(self.buf, ns, row, 0, {
    id = self.prompt_mark,
    end_col = col,
    hl_group = "CiderReplPrompt",
    priority = 200,
  })
end

-- The prompt shows the namespace, and is empty while the running code
-- reads from stdin.
function Repl:prompt()
  return self.need_input and "" or self.ns .. "=> "
end

function Repl:update_prompt()
  vim.fn.prompt_setprompt(self.buf, self:prompt())
  self:highlight_prompt()
end

-- Appends TEXT above the prompt. The buffer gets it in a moment, together
-- with whatever else arrives till then: a program that prints a lot sends
-- thousands of small pieces, and a change to the buffer for each of them
-- is slow.
function Repl:emit(text, hl)
  if text == "" then
    return
  end
  local last = self.pending[#self.pending]
  if last and last.hl == hl then
    last[#last + 1] = text
  else
    self.pending[#self.pending + 1] = { text, hl = hl }
  end
  self.mid_line = text:sub(-1) ~= "\n"
  if #self.pending == 1 and #self.pending[1] == 1 then
    -- The first piece since the last flush.
    vim.schedule(function()
      self:flush()
    end)
  end
end

-- Puts what emit() collected into the buffer.
function Repl:flush()
  local pending = self.pending
  self.pending = {}
  local buf = self.buf
  if #pending == 0 or not api.nvim_buf_is_valid(buf) then
    return
  end
  for _, piece in ipairs(pending) do
    self:write(table.concat(piece), piece.hl)
  end
  self:trim()
  -- Keep windows the user isn't typing in scrolled to the latest output.
  local line_count = api.nvim_buf_line_count(buf)
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    if win ~= api.nvim_get_current_win() then
      api.nvim_win_set_cursor(win, { line_count, 0 })
    end
  end
end

-- Removes the oldest output when there's more of it than max_lines.
function Repl:trim()
  local buf = self.buf
  local max = vim.g.cider_repl_max_lines or M.max_lines
  local extra = self:input_start() - max
  if max <= 0 or extra <= 0 then
    return
  end
  -- The highlights of what goes away go with it. They'd stay around as
  -- empty marks otherwise, and one that goes on below keeps what's left
  -- of it.
  for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, 0, { extra - 1, -1 }, { details = true })) do
    if (mark[4].end_row or mark[2]) < extra then
      api.nvim_buf_del_extmark(buf, ns, mark[1])
      if mark[1] == self.open_mark then
        self.open_mark = nil
      end
    end
  end
  api.nvim_buf_set_lines(buf, 0, extra, true, {})
end

-- Writes TEXT above the prompt. Output is a stream, so a chunk that
-- doesn't end in a newline leaves its last line open for the next chunk.
function Repl:write(text, hl)
  local buf = self.buf
  local function highlight(row, col, end_row, end_col)
    if hl then
      api.nvim_buf_set_extmark(buf, ns, row, col, {
        end_row = end_row,
        end_col = end_col,
        hl_group = hl,
        priority = 200,
      })
    end
  end

  local lines = vim.split(text, "\n", { plain = true })
  local open = lines[#lines] ~= ""
  if not open then
    lines[#lines] = nil
  end

  if self.open_mark then
    local row = api.nvim_buf_get_extmark_by_id(buf, ns, self.open_mark, {})[1]
    local first = table.remove(lines, 1) or ""
    local col = #api.nvim_buf_get_lines(buf, row, row + 1, true)[1]
    api.nvim_buf_set_text(buf, row, col, row, col, { first })
    highlight(row, col, row, col + #first)
    if #lines > 0 or not open then
      api.nvim_buf_del_extmark(buf, ns, self.open_mark)
      self.open_mark = nil
    end
  end

  if #lines > 0 then
    -- Not prompt_appendbuf(): it's documented to append whole lines, but
    -- in 0.12 it joins the text onto the last line of output instead.
    local prompt_row = self:input_start()
    api.nvim_buf_set_lines(buf, prompt_row, prompt_row, true, lines)
    local last = prompt_row + #lines - 1
    highlight(prompt_row, 0, last, #lines[#lines])
    if open then
      self.open_mark = api.nvim_buf_set_extmark(buf, ns, last, 0, {})
    end
  end
end

function Repl:fresh_line()
  if self.mid_line then
    self:emit("\n")
  end
end

-- Removes everything above the prompt.
function Repl:clear()
  self.pending = {}
  self.mid_line = false
  if self.open_mark then
    api.nvim_buf_del_extmark(self.buf, ns, self.open_mark)
    self.open_mark = nil
  end
  -- The highlights of the output too, which would stay around as empty
  -- marks.
  local prompt_row = self:input_start()
  api.nvim_buf_clear_namespace(self.buf, ns, 0, prompt_row)
  api.nvim_buf_set_lines(self.buf, 0, prompt_row, true, {})
end

-- How long an evaluation runs before the REPL says so, in milliseconds.
-- Most are over long before that.
M.busy_after = 300

-- Says above the prompt that something is running, which nothing else
-- does: the prompt is there for the next input right away.
function Repl:show_busy()
  local buf = self.buf
  if not api.nvim_buf_is_valid(buf) then
    return
  end
  if not self.busy or self.need_input then
    if self.busy_mark then
      api.nvim_buf_del_extmark(buf, ns, self.busy_mark)
      self.busy_mark = nil
    end
    return
  end
  self.busy_mark = api.nvim_buf_set_extmark(buf, ns, (self:input_start()), 0, {
    id = self.busy_mark,
    virt_lines = { { { ";; Evaluating, <C-c> interrupts it", "CiderReplInfo" } } },
    virt_lines_above = true,
  })
end

-- A note from cider.nvim itself.
function Repl:info(text)
  self:fresh_line()
  self:emit(text .. "\n", "CiderReplInfo")
end

-- Shows what's in a response. HIDE names the parts of it to leave out.
function Repl:handle(msg, hide)
  hide = hide or {}
  if not api.nvim_buf_is_valid(self.buf) then
    return
  end
  if msg.out then
    self:emit(msg.out, "CiderReplStdout")
  end
  if msg.err then
    self:emit(msg.err, "CiderReplStderr")
  end
  if msg.value and not hide.value then
    self:fresh_line()
    self:emit(msg.value:gsub("\n$", "") .. "\n")
    if nrepl.has_status(msg, "nrepl.middleware.print/truncated") then
      self:info(";; The value was cut off at 1 MB")
    end
  end
  if msg.ns and msg.ns ~= self.ns and not hide.ns then
    self.ns = msg.ns
    self:update_prompt()
  end
  if nrepl.has_status(msg, "need-input") then
    self.need_input = msg.id
    self:fresh_line()
    self:update_prompt()
    self:show_busy()
  end
  -- Once for what ran, and not for each one that waited for it.
  if nrepl.has_status(msg, "interrupted") and not msg.dropped then
    self:info(";; Interrupted")
  end
  if nrepl.has_status(msg, "done") then
    self:fresh_line()
    -- What waited for input is over, so the next line is code again.
    if self.need_input == msg.id then
      self.need_input = false
      self:update_prompt()
    end
    self.running = vim.tbl_filter(function(id)
      return id ~= msg.id
    end, self.running)
    self.busy = self.busy and #self.running > 0
    self:show_busy()
  end
end

-- Sends MSG, shows what comes back in the REPL (but for the parts HIDE
-- names) and keeps track of it as something that can be interrupted.
-- OBSERVER, if any, sees every response as well.
function Repl:request(msg, observer, hide)
  msg = vim.tbl_extend("keep", msg, print_options)
  local id = self.conn:send(msg, function(response)
    if observer then
      observer(response)
    end
    self:handle(response, hide)
  end, true)
  if id then
    self.running[#self.running + 1] = id
    vim.defer_fn(function()
      if vim.tbl_contains(self.running, id) then
        self.busy = true
        self:show_busy()
      end
    end, M.busy_after)
  end
  return id
end

-- Evaluates CODE, showing its output and result in the REPL.
function Repl:eval(code)
  return self:request({ op = "eval", code = code })
end

-- Prints the stack trace of the last error, which the server keeps in *e.
-- It's done in a copy of the session, as an evaluation in the session
-- itself would become its *1.
function Repl:last_error()
  local conn = self.conn
  conn:send({ op = "clone" }, function(clone)
    local session = clone["new-session"]
    local printed = false
    self:request({
      op = "eval",
      session = session,
      code = "(when *e ((requiring-resolve 'clojure.repl/pst) *e 50))",
    }, function(msg)
      printed = printed or msg.err ~= nil
      if nrepl.has_status(msg, "done") then
        if not printed then
          self:info(";; No error so far")
        end
        conn:send({ op = "close", session = session })
      end
    end, { value = true, ns = true })
  end)
end

function Repl:on_submit(text)
  -- The prompt for the next input shows up once this callback returns.
  self.prompt_mark = nil
  vim.schedule(function()
    self:highlight_prompt()
    self:show_busy()
  end)
  if self.conn.closed then
    self:info(";; Not connected")
  elseif self.need_input then
    self.need_input = false
    -- Not update_prompt(): the prompt to highlight isn't there yet.
    vim.fn.prompt_setprompt(self.buf, self:prompt())
    self.conn:stdin(text .. "\n")
  elseif text:find("%S") then
    if self.history[#self.history] ~= text then
      self.history[#self.history + 1] = text
      write_history(self.history)
    end
    self.history_index = nil
    self:eval(text)
  end
end

-- Interrupts what's running, and what waits for it to finish: that
-- would start right away otherwise.
function Repl:interrupt()
  if #self.running == 0 then
    return vim.notify("cider: nothing to interrupt")
  end
  for i = #self.running, 1, -1 do
    self.conn:interrupt(self.running[i])
  end
end

-- Submits the input when it's a complete form, and starts a new line
-- otherwise. While the running code waits for stdin every line is sent.
function Repl:enter()
  local submit = self.need_input or parse.is_complete(self:input())
  api.nvim_feedkeys(vim.keycode(submit and "<CR>" or "<S-CR>"), "ni", false)
end

function Repl:history_step(delta)
  local index = (self.history_index or #self.history + 1) + delta
  if index < 1 or index > #self.history + 1 then
    return
  end
  if not self.history_index then
    self.stashed_input = self:input()
  end
  self.history_index = index <= #self.history and index or nil
  self:set_input(self.history[index] or self.stashed_input)
end

function Repl:open()
  local win = vim.fn.win_findbuf(self.buf)[1]
  if win then
    api.nvim_set_current_win(win)
  else
    vim.cmd("botright 12split")
    api.nvim_win_set_buf(0, self.buf)
    vim.wo[0][0].number = false
    vim.wo[0][0].relativenumber = false
    vim.wo[0][0].signcolumn = "no"
    vim.wo[0][0].wrap = true
  end
  vim.cmd("startinsert!")
end

local function banner(conn)
  local v = conn.versions
  local parts = {}
  for _, name in ipairs({ "clojure", "babashka", "nrepl", "java" }) do
    if v[name] and v[name]["version-string"] then
      parts[#parts + 1] = name .. " " .. v[name]["version-string"]
    end
  end
  local text = (";; Connected to nrepl://%s:%d\n"):format(conn.host, conn.port)
  if #parts > 0 then
    text = text .. ";; " .. table.concat(parts, ", ") .. "\n"
  end
  return text
end

function M.new(conn)
  local buf = api.nvim_create_buf(true, true)
  local self = setmetatable({
    buf = buf,
    conn = conn,
    ns = "user",
    running = {},
    pending = {},
    history = read_history(),
  }, Repl)

  function conn.on_late_output(msg)
    self:handle({ out = msg.out, err = msg.err })
  end

  api.nvim_buf_set_name(buf, ("cider-repl://%s:%d"):format(conn.host, conn.port))
  vim.bo[buf].buftype = "prompt"
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].swapfile = false
  -- Output isn't something to undo, and Neovim would keep all of it for
  -- that, also what's long gone from the buffer.
  vim.bo[buf].undolevels = -1
  vim.bo[buf].filetype = "cider-repl"
  -- Completion plugins leave prompt buffers alone. This is how blink.cmp
  -- is told that this one wants it.
  vim.b[buf].completion = true
  if not pcall(vim.treesitter.start, buf, "clojure") then
    vim.bo[buf].syntax = "clojure"
  end

  vim.fn.prompt_setcallback(buf, function(text)
    self:on_submit(text)
  end)
  vim.fn.prompt_setinterrupt(buf, function()
    self:interrupt()
  end)
  self:update_prompt()
  self:emit(banner(conn), "CiderReplInfo")

  local function map(mode, lhs, rhs, desc)
    vim.keymap.set(mode, lhs, rhs, { buffer = buf, desc = desc })
  end
  map("i", "<CR>", function()
    self:enter()
  end, "Submit the form, or start a new line if it's incomplete")
  map("n", "<CR>", function()
    vim.cmd("startinsert!")
    self:enter()
  end, "Submit the form")
  map("n", "<C-c>", function()
    self:interrupt()
  end, "Interrupt the running evaluation")
  map({ "i", "n" }, "<C-l>", function()
    self:clear()
  end, "Clear the REPL")
  for lhs, delta in pairs({ ["<M-p>"] = -1, ["<M-n>"] = 1, ["<C-Up>"] = -1, ["<C-Down>"] = 1 }) do
    map({ "i", "n" }, lhs, function()
      self:history_step(delta)
    end, delta < 0 and "Previous input" or "Next input")
  end

  return self
end

return M
