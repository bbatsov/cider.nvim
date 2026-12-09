local bencode = require("cider.bencode")
local eq = require("helper").eq

test("bencode: encodes with sorted dictionary keys", function()
  eq("d4:code7:(+ 1 2)2:op4:evale", bencode.encode({ op = "eval", code = "(+ 1 2)" }))
  eq("li1ei-2e1:ae", bencode.encode({ 1, -2, "a" }))
end)

test("bencode: decodes nested values", function()
  local msgs, rest = bencode.decode_all("d2:id1:16:statusl4:doneee")
  eq({ { id = "1", status = { "done" } } }, msgs)
  eq("", rest)
end)

test("bencode: string lengths are in bytes", function()
  eq("2:é", bencode.encode("é"))
  eq({ "é" }, (bencode.decode_all("2:é")))
end)

test("bencode: keeps an incomplete message for the next chunk", function()
  local whole = bencode.encode({ value = "42", id = "7" }) .. bencode.encode({ out = "hello\n" })
  for cut = 1, #whole - 1 do
    local msgs, rest = bencode.decode_all(whole:sub(1, cut))
    local more = bencode.decode_all(rest .. whole:sub(cut + 1))
    eq({ { value = "42", id = "7" }, { out = "hello\n" } }, vim.list_extend(msgs, more))
  end
end)

test("bencode: says how much of a cut off string is missing", function()
  local whole = bencode.encode({ value = ("x"):rep(100), id = "1" })
  local msgs, rest, need = bencode.decode_all(whole .. whole:sub(1, 30))
  eq(1, #msgs)
  eq(whole:sub(1, 30), rest)
  -- The string ends a few bytes before the message does.
  assert(need > 100 and need <= #whole, need)
  eq(nil, select(3, bencode.decode_all(whole)))
end)
