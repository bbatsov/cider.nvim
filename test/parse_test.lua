local parse = require("cider.parse")
local eq = require("helper").eq

test("parse: is_complete", function()
  for code, expected in pairs({
    ["(+ 1 2)"] = true,
    ["42"] = true,
    ["(defn f [x]"] = false,
    ["{:a [1 2"] = false,
    ['(str "unclosed'] = false,
    ['(str "a ) paren")'] = true,
    ['(str "an escaped \\" quote")'] = true,
    ["(str \\( \\\")"] = true,
    ["(+ 1 2) ; (unclosed"] = true,
    ["(+ 1 ; )\n"] = false,
    ["(+ 1 2))"] = true,
  }) do
    eq({ code, expected }, { code, parse.is_complete(code) })
  end
end)

local function form(text, top)
  -- The cursor is at the | in TEXT.
  local offset = text:find("|", 1, true)
  text = text:gsub("|", "", 1)
  local s, e = parse.form_at(text, offset, top)
  return s and text:sub(s, e)
end

test("parse: the innermost form around the cursor", function()
  eq("(* x x)", form("(defn f [x] (* x| x))"))
  eq("[x]", form("(defn f [|x] (* x x))"))
  eq("(* x x)", form("(defn f [x] |(* x x))"))
  eq("#{1 2}", form("(conj #{1 |2} 3)"))
  eq("@(future 1)", form("(inc @(future |1))"))
  -- An unquote isn't part of the form, and the @ after one isn't a deref.
  eq("(rest body)", form("`(do ~@(rest |body))"))
  eq("(first body)", form("`(do ~(first |body))"))
  eq(nil, form("(a) | (b)"))
  -- On the prefix of a form the cursor is on the form.
  eq("@(deref x)", form("(comment\n  |@(deref x))"))
  eq("#{1 2}", form("(conj |#{1 2} 3)"))
end)

test("parse: the top-level form around the cursor", function()
  eq("(defn f [x] (* x x))", form("(def a 1)\n(defn f [x] (* x| x))\n(def b 2)", true))
  eq('(str ")" x)', form('(str ")" |x)', true))
  eq("#?(:clj 1 :cljs 2)", form("#?(:clj |1 :cljs 2)", true))
  eq("#?(:clj 1 :cljs 2)", form("|#?(:clj 1 :cljs 2)", true))
  eq("'(1 2 3)", form("(def a 1)\n|'(1 2 3)", true))
end)

test("parse: forms in a comment form are top-level", function()
  local text = "(comment\n  (+ 1 2)\n  (map inc [1 |2 3])\n  )"
  eq("(map inc [1 2 3])", form(text, true))
  eq("#{1 2}", form("(comment\n  |#{1 2})", true))
  eq("(comment (+ 1 2) )", form("(comment (+ 1 2) |)", true))
  eq("(commentary (+ 1 2))", form("(commentary (+ 1 |2))", true))
end)

test("parse: the namespace of a file", function()
  eq("demo.core", parse.ns("(ns demo.core\n  (:require [clojure.string :as str]))"))
  eq("demo.core", parse.ns(";; A comment\n\n(ns ^:no-doc ^{:author \"me\"} demo.core)"))
  eq("demo.core", parse.ns("(ns ; the core\n  demo.core)"))
  eq(nil, parse.ns("(println :no-ns)"))
  -- Metadata that's still being typed.
  eq(nil, parse.ns('(ns ^{:author "me'))
  eq(nil, parse.ns("(ns ^\n"))
end)

test("parse: the symbol around a column", function()
  eq({ "str/join", 1 }, { parse.symbol_at("(str/join xs)", 5) })
  eq({ "str/jo", 1 }, { parse.symbol_at("(str/join xs)", 7, true) })
  eq({ "foo", 3 }, { parse.symbol_at("(#'foo)", 5) })
  eq({ "", 3 }, { parse.symbol_at("(a  b)", 3) })
end)
