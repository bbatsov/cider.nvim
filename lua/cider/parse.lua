-- Just enough of a Clojure reader to find forms: it knows about delimiters,
-- strings, character literals and comments, and nothing else.
local M = {}

local openers = { ["("] = true, ["["] = true, ["{"] = true }
local closers = { [")"] = true, ["]"] = true, ["}"] = true }

-- Scans TEXT and returns its delimited forms as { s, e, depth } tables (byte
-- offsets of the delimiters, inner forms before the ones enclosing them),
-- followed by the offsets of the delimiters left open, outermost first, and
-- whether TEXT ends inside a string.
function M.scan(text)
  local forms, stack = {}, {}
  local i, n = 1, #text
  while i <= n do
    local c = text:sub(i, i)
    if c == "\\" then
      i = i + 2
    elseif c == ";" then
      i = (text:find("\n", i, true) or n) + 1
    elseif c == '"' then
      i = i + 1
      while text:sub(i, i) ~= '"' do
        if i > n then
          return forms, stack, true
        end
        i = i + (text:sub(i, i) == "\\" and 2 or 1)
      end
      i = i + 1
    else
      if openers[c] then
        stack[#stack + 1] = i
      elseif closers[c] and #stack > 0 then
        forms[#forms + 1] = { s = table.remove(stack), e = i, depth = #stack }
      end
      i = i + 1
    end
  end
  return forms, stack, false
end

-- True when CODE has no unclosed delimiters or strings.
function M.is_complete(code)
  local _, open, in_string = M.scan(code)
  return #open == 0 and not in_string
end

-- Extends the start of a form over its reader prefix, as in #{}, #?() or '().
local function with_prefix(text, s)
  local form = s
  while s > 1 and text:sub(s - 1, s - 1):find("[#'`@?]") do
    s = s - 1
  end
  -- In ~@(...) the @ isn't a deref. An unquote means nothing outside of
  -- its syntax quote, so the form does without it.
  if text:sub(s - 1, s - 1) == "~" then
    return form
  end
  return s
end

-- Returns the start and end offsets of the form around OFFSET: the innermost
-- one, or with TOP the top-level one. Forms right inside a top-level
-- (comment ...) count as top-level, as that's where one experiments.
function M.form_at(text, offset, top)
  local best
  for _, form in ipairs(M.scan(text)) do
    -- The prefix is a part of the form, so the cursor on it is on the form.
    if with_prefix(text, form.s) <= offset and offset <= form.e then
      if not top then
        return with_prefix(text, form.s), form.e
      end
      if form.depth == 0 then
        if best and text:find("^%(comment%f[%s]", form.s) then
          return with_prefix(text, best.s), best.e
        end
        return with_prefix(text, form.s), form.e
      elseif form.depth == 1 then
        best = form
      end
    end
  end
end

-- The namespace declared by the first ns form in TEXT.
function M.ns(text)
  local _, e = text:find("^%(ns%s+")
  if not e then
    _, e = text:find("\n%(ns%s+")
  end
  if e then
    -- A comment between the ns and the name is nothing to read.
    local rest = text:sub(e + 1):gsub("^;[^\n]*%s*", "")
    -- Skip metadata on the name.
    while rest:find("^%^") do
      local stripped = rest:gsub("^%^%b{}%s*", ""):gsub("^%^[^%s{]+%s*", "")
      if stripped == rest then
        -- Metadata that's still being typed.
        return nil
      end
      rest = stripped
    end
    return rest:match("^[^%s%)]+")
  end
end

-- The symbol around the 0-based byte column COL of LINE, and the column
-- where it starts. With BEFORE only the part in front of COL is returned,
-- which is what's being typed when completing.
function M.symbol_at(line, col, before)
  local chars = "[%w%*%+!%-_'%?<>=/%.:%$&%%#]"
  local s = col
  while s > 0 and line:sub(s, s):find(chars) do
    s = s - 1
  end
  local e = col
  if not before then
    while e < #line and line:sub(e + 1, e + 1):find(chars) do
      e = e + 1
    end
  end
  local sym = line:sub(s + 1, e)
  local quote = sym:match("^#?'") or ""
  return sym:sub(#quote + 1), s + #quote
end

return M
