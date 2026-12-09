-- Bencode, the wire format of nREPL's default transport.
local M = {}

function M.encode(v)
  local t = type(v)
  if t == "number" then
    return ("i%de"):format(v)
  elseif t == "string" then
    return #v .. ":" .. v
  elseif t == "table" then
    local out = {}
    if vim.islist(v) then
      for _, x in ipairs(v) do
        out[#out + 1] = M.encode(x)
      end
      return "l" .. table.concat(out) .. "e"
    end
    for k, x in vim.spairs(v) do
      out[#out + 1] = M.encode(k) .. M.encode(x)
    end
    return "d" .. table.concat(out) .. "e"
  end
  error("cannot bencode a " .. t)
end

-- Decodes the value starting at index I of S. Returns the value and the
-- index right after it, or nil when S ends before the value does.
local function decode(s, i)
  local c = s:sub(i, i)
  if c == "" then
    return nil
  elseif c == "i" then
    local e = s:find("e", i, true)
    if not e then
      return nil
    end
    return tonumber(s:sub(i + 1, e - 1)), e + 1
  elseif c == "l" or c == "d" then
    local items, j = {}, i + 1
    while s:sub(j, j) ~= "e" do
      local v, next_j, need = decode(s, j)
      if next_j == nil then
        return nil, nil, need
      end
      items[#items + 1] = v
      j = next_j
    end
    if c == "l" then
      return items, j + 1
    end
    local dict = {}
    for k = 1, #items, 2 do
      dict[items[k]] = items[k + 1]
    end
    return dict, j + 1
  end
  local colon = s:find(":", i, true)
  if not colon then
    return nil
  end
  local len = tonumber(s:sub(i, colon - 1))
  if #s < colon + len then
    -- How long S has to get before it's worth another try.
    return nil, nil, colon + len
  end
  return s:sub(colon + 1, colon + len), colon + len + 1
end

-- Decodes every complete message in S. Returns the messages and whatever
-- is left over, to be prepended to the next chunk read from the socket.
-- When what's left over is cut off inside a string, the third value is how
-- long the leftover has to get, at least, to be complete.
function M.decode_all(s)
  local msgs, i, need = {}, 1, nil
  while i <= #s do
    local v, next_i
    v, next_i, need = decode(s, i)
    if next_i == nil then
      break
    end
    msgs[#msgs + 1] = v
    i = next_i
  end
  return msgs, s:sub(i), need and need - i + 1 or nil
end

return M
