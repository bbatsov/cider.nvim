-- Evaluating code from source buffers.
local api = vim.api
local cider = require("cider")
local nrepl = require("cider.nrepl")
local parse = require("cider.parse")

local M = {}

local ns = api.nvim_create_namespace("cider.eval")

api.nvim_set_hl(0, "CiderResult", { link = "DiagnosticVirtualTextHint", default = true })
api.nvim_set_hl(0, "CiderResultError", { link = "DiagnosticVirtualTextError", default = true })

-- How many characters of a result show up next to the code.
M.max_result = 200

local function buffer_text(buf)
  return table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
end

-- Converts a byte offset in TEXT to a 0-based row and column.
local function position(text, offset)
  local before = text:sub(1, offset - 1)
  local _, row = before:gsub("\n", "")
  return row, #before:match("[^\n]*$")
end

-- Shows RESULT after the last line of the evaluated code, until the buffer
-- changes or something else is evaluated.
local function show_result(buf, row, result, hl)
  if not api.nvim_buf_is_valid(buf) then
    return
  end
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  -- On one line, and only the start of something long. All of it is in
  -- the REPL.
  -- It can be a megabyte, of which the start will do.
  result = vim.fn.strcharpart(result, 0, 10 * M.max_result):gsub("%s*\n%s*", " ")
  if vim.fn.strchars(result) > M.max_result then
    result = vim.fn.strcharpart(result, 0, M.max_result) .. " ..."
  end
  api.nvim_buf_set_extmark(buf, ns, math.min(row, api.nvim_buf_line_count(buf) - 1), 0, {
    virt_text = { { " => " .. result, hl } },
  })
  api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = api.nvim_create_augroup("cider.eval." .. buf, { clear = true }),
    buffer = buf,
    once = true,
    callback = function()
      api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    end,
  })
end

-- Evaluates CODE, which starts at ROW and COL of BUF and ends on END_ROW.
-- The result is shown inline, and in the REPL along with any output.
local function eval(buf, code, row, col, end_row)
  local repl = cider.connected_repl()
  if not repl then
    return
  end
  local buffer_ns = cider.buffer_ns(buf)
  local msg = { op = "eval", code = code, line = row + 1, column = col + 1 }
  local file = api.nvim_buf_get_name(buf)
  if file ~= "" then
    msg.file = file
  end
  -- The ns form creates the namespace, so it can't be evaluated in it.
  if not code:find("^%(ns%s") then
    msg.ns = buffer_ns
  end

  local values, err = {}, nil
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local summary = code:match("[^\n]*")
  repl:info((";; %s%s"):format(summary, #summary < #code and " ..." or ""))
  repl:request(msg, function(response)
    if response.value then
      values[#values + 1] = response.value
    end
    err = err or response.err
    if nrepl.has_status(response, "namespace-not-found") then
      err = ("namespace %s isn't loaded, evaluate the buffer first"):format(buffer_ns)
      vim.notify("cider: " .. err, vim.log.levels.WARN)
    end
    if nrepl.has_status(response, "done") then
      if #values > 0 then
        show_result(buf, end_row, table.concat(values, " "), "CiderResult")
      elseif err then
        show_result(buf, end_row, vim.trim(err), "CiderResultError")
      end
    end
  end, { ns = true })
end

-- The form around the cursor: the innermost one, or with TOP the
-- top-level one. Returns its text and the 0-based rows and columns of its
-- first and last characters, or nothing, with a note, when there's none.
function M.form_at_cursor(top)
  local buf = api.nvim_get_current_buf()
  local text = buffer_text(buf)
  local cursor = api.nvim_win_get_cursor(0)
  -- In the indentation of a line the cursor is as good as on its first
  -- character.
  local col = math.max(cursor[2], #api.nvim_get_current_line():match("^%s*"))
  local s, e = parse.form_at(text, api.nvim_buf_get_offset(buf, cursor[1] - 1) + col + 1, top)
  if not s then
    return vim.notify("cider: no form at the cursor", vim.log.levels.WARN)
  end
  local row, start_col = position(text, s)
  local end_row, end_col = position(text, e)
  return text:sub(s, e), row, start_col, end_row, end_col
end

-- Evaluates the form around the cursor: the innermost one, or with TOP the
-- top-level one.
function M.form(top)
  local code, row, col, end_row = M.form_at_cursor(top)
  if code then
    eval(api.nvim_get_current_buf(), code, row, col, end_row)
  end
end

-- Evaluates the text from FROM to TO, positions like those of getpos(), as
-- a selection of TYPE would have it.
local function eval_region(from, to, type, exclusive)
  local lines = vim.fn.getregion(from, to, { type = type, exclusive = exclusive })
  eval(api.nvim_get_current_buf(), table.concat(lines, "\n"), from[2] - 1, type == "V" and 0 or from[3] - 1, to[2] - 1)
end

-- Evaluates the visual selection.
function M.selection()
  local from, to = vim.fn.getpos("v"), vim.fn.getpos(".")
  if from[2] > to[2] or (from[2] == to[2] and from[3] > to[3]) then
    from, to = to, from
  end
  local mode = vim.fn.mode()
  api.nvim_feedkeys(vim.keycode("<Esc>"), "n", false)
  eval_region(from, to, mode)
end

-- Evaluates what a motion moves over. It's for an expr mapping: it returns
-- the keys that make Vim wait for the motion.
function M.operator()
  vim.o.operatorfunc = "v:lua.require'cider.eval'.motion"
  return "g@"
end

-- The 'operatorfunc' of operator().
function M.motion(kind)
  -- The marks are on the first and the last character, whatever
  -- 'selection' says.
  eval_region(vim.fn.getpos("'["), vim.fn.getpos("']"), kind == "line" and "V" or "v", false)
end

-- Loads the whole buffer with the load-file op, which is how a namespace
-- gets its definitions into the REPL. DONE, if any, is called when it's
-- over, with whether it worked.
function M.buffer(done)
  local repl = cider.connected_repl()
  if not repl then
    return
  end
  local buf = api.nvim_get_current_buf()
  -- The REPL and an expansion are no files to load.
  if vim.bo[buf].buftype ~= "" then
    return vim.notify("cider: there's no file in this buffer to load", vim.log.levels.WARN)
  end
  local path = api.nvim_buf_get_name(buf)
  local name = vim.fs.basename(path)
  -- Whoever waits for it has something of their own to say.
  local quiet = type(done) == "function"
  local failed, interrupted = false, false
  repl:info((";; Loading %s"):format(name))
  -- The value of a file is that of its last form, which is just noise.
  repl:request({
    op = "load-file",
    file = buffer_text(buf),
    ["file-path"] = path,
    ["file-name"] = name,
  }, function(msg)
    -- Not msg.err: a file that loads fine can still print warnings.
    failed = failed or msg.ex ~= nil or nrepl.has_status(msg, "eval-error")
    -- An interrupted one isn't loaded, or not all of it. The REPL says
    -- that it was interrupted.
    -- Neither is one the server went away on, which the REPL says too.
    interrupted = interrupted or nrepl.has_status(msg, "interrupted") or nrepl.has_status(msg, "connection-closed")
    if nrepl.has_status(msg, "done") then
      if interrupted then
        failed = true
      elseif failed then
        vim.notify(("cider: loading %s failed, see the REPL"):format(name), vim.log.levels.ERROR)
      elseif not quiet then
        vim.notify(("cider: loaded %s"):format(name))
      end
      if quiet then
        done(not failed)
      end
    end
  end, { ns = true, value = true })
end

-- Switches the REPL to the namespace of the current buffer.
function M.set_repl_ns()
  local repl = cider.connected_repl()
  if repl then
    -- The prompt says where we are, so the namespace object in-ns returns
    -- is left out.
    local code = ("(in-ns '%s)"):format(cider.buffer_ns(api.nvim_get_current_buf()))
    repl:request({ op = "eval", code = code }, nil, { value = true })
  end
end

return M
