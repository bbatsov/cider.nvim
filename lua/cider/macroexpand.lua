-- Macroexpansion of the form at the cursor, shown in a buffer of its own.
local api = vim.api
local cider = require("cider")
local nrepl = require("cider.nrepl")

local M = {}

local name = "cider-macroexpansion://expansion"

-- What to call for each way of expanding, when it's done with an eval.
local functions = {
  ["macroexpand-1"] = "macroexpand-1",
  ["macroexpand-all"] = "clojure.walk/macroexpand-all",
}

-- What the eval prints ahead of the expansion, to tell it from what the
-- macro itself may have printed while it was being expanded.
local marker = ";; cider.nvim expansion"

local function note(text)
  vim.notify("cider: " .. text, vim.log.levels.WARN)
end

-- Expands CODE in the namespace NS with EXPANDER, and calls CB with the
-- text of the expansion, or with nil and what went wrong.
local function expand(conn, code, ns, expander, cb)
  local expansion, err, failed = {}, {}, false
  -- TEXT is the key of a response that has the expansion, and CLEAN makes
  -- the expansion of all that came.
  local function collect(text, clean)
    return function(msg)
      expansion[#expansion + 1] = msg[text]
      -- Not an error by itself: a macro can warn about something and
      -- still expand.
      err[#err + 1] = msg.err
      if nrepl.has_status(msg, "namespace-not-found") then
        err = { ("namespace %s isn't loaded, evaluate the buffer first"):format(ns) }
        failed = true
      end
      failed = failed or nrepl.has_status(msg, "eval-error") or nrepl.has_status(msg, "macroexpand-error")
      if nrepl.has_status(msg, "done") then
        local result = vim.trim(clean(table.concat(expansion)))
        if failed or result == "" then
          local why = vim.trim(table.concat(err))
          cb(nil, why ~= "" and why or "the server sent nothing back")
        else
          cb(result)
        end
        return true
      end
    end
  end

  -- cider-nrepl has an op for it, which is better at it than we are: it
  -- writes the symbols the way the namespace would, with its aliases.
  -- It waits its turn like an evaluation, so that it finds the namespace
  -- of a buffer that's still being loaded.
  local op = conn:cider_op("macroexpand")
  if op then
    return conn:send({
      op = op,
      code = code,
      ns = ns,
      expander = expander,
      ["display-namespaces"] = "tidy",
      ["nrepl.middleware.print/print"] = "cider.nrepl.pprint/pprint",
    }, collect("expansion", function(text)
      return text
    end), true)
  end

  -- Without it the form gets expanded by an eval, and printed as code. In
  -- a session of its own, so that *1 and the like stay what they were.
  local eval = ([[(do (require 'clojure.pprint 'clojure.walk) (let [form (%s '%s)] (println "%s") (clojure.pprint/with-pprint-dispatch clojure.pprint/code-dispatch (clojure.pprint/pprint form))))]]):format(
    functions[expander],
    code,
    marker
  )
  conn:send({ op = "clone" }, function(clone)
    local session = clone["new-session"]
    local done = collect("out", function(text)
      local _, e = text:find(marker, 1, true)
      return e and text:sub(e + 1) or ""
    end)
    conn:send({ op = "eval", code = eval, ns = ns, session = session }, function(msg)
      if done(msg) then
        conn:send({ op = "close", session = session })
      end
    end)
  end)
end

-- The buffer that shows expansions, in a window, with LINES in it.
local function show(lines, ns)
  local buf = vim.fn.bufnr(name)
  if buf == -1 then
    buf = api.nvim_create_buf(false, true)
    api.nvim_buf_set_name(buf, name)
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].swapfile = false
    vim.keymap.set("n", "q", "<Cmd>close<CR>", { buffer = buf, desc = "Close the expansion" })
  end
  -- Before the filetype, which is when things start asking for it.
  vim.b[buf].cider_ns = ns
  -- What's shown is where undoing stops: there's no going back to the
  -- expansion that was here before, or to an empty buffer.
  local undolevels = vim.bo[buf].undolevels
  vim.bo[buf].undolevels = -1
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].undolevels = undolevels
  local win = vim.fn.bufwinid(buf)
  if win == -1 then
    vim.cmd("botright split")
    win = api.nvim_get_current_win()
    api.nvim_win_set_buf(win, buf)
    -- As tall as the other windows leave it, which with the REPL open is
    -- a third of the screen.
    vim.w[win].cider_height = api.nvim_win_get_height(win)
  else
    api.nvim_set_current_win(win)
  end
  -- And no taller than the expansion.
  api.nvim_win_set_height(win, math.min(#lines, vim.w[win].cider_height or #lines))
  -- Set after the buffer is in a window, for the mappings of Clojure
  -- buffers, which expand further from here.
  if vim.bo[buf].filetype ~= "clojure" then
    vim.bo[buf].filetype = "clojure"
  end
  api.nvim_win_set_cursor(win, { 1, 0 })
end

-- Expands the form at the cursor with EXPANDER ("macroexpand-1" or
-- "macroexpand-all") and shows the expansion in a buffer of its own. In
-- that buffer the expansion takes the place of the form.
local function run(expander)
  if not cider.connected_repl() then
    return
  end
  local buf = api.nvim_get_current_buf()
  local code, row, col, end_row, end_col = require("cider.eval").form_at_cursor(false)
  if not code then
    return
  end
  local ns = cider.buffer_ns(buf)
  expand(cider.conn, code, ns, expander, function(expansion, err)
    if not expansion then
      return note(err)
    end
    local lines = vim.split(expansion, "\n")
    if not api.nvim_buf_is_valid(buf) then
      return
    end
    if api.nvim_buf_get_name(buf) ~= name then
      return show(lines, ns)
    end
    -- The form may be gone by now, or somewhere else.
    local ok, there = pcall(api.nvim_buf_get_text, buf, row, col, end_row, end_col + 1, {})
    if not ok or table.concat(there, "\n") ~= code then
      return note("the buffer changed, so the expansion has nowhere to go")
    end
    -- The lines after the first start where the form does.
    local before = api.nvim_buf_get_lines(buf, row, row + 1, false)[1]:sub(1, col)
    for i = 2, #lines do
      lines[i] = (" "):rep(vim.fn.strdisplaywidth(before)) .. lines[i]
    end
    api.nvim_buf_set_text(buf, row, col, end_row, end_col + 1, lines)
  end)
end

function M.one()
  run("macroexpand-1")
end

function M.all()
  run("macroexpand-all")
end

return M
