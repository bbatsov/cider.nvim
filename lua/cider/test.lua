-- Running tests: the one at the cursor, those of a namespace, or all of
-- them. What fails goes to the quickfix list, to the REPL, and next to the
-- code as diagnostics.
local api = vim.api
local cider = require("cider")
local nrepl = require("cider.nrepl")

local M = {}

local diagnostics = api.nvim_create_namespace("cider.test")

-- What failed in the last run of each test, by "ns/var". That's what the
-- diagnostics show, as a run of one test says nothing about the others.
local failed = {}

local function note(text, level)
  vim.notify("cider: " .. text, level or vim.log.levels.WARN)
end

-- Runs the tests with clojure.test, for a server without cider-nrepl. %s
-- is the code that runs them. Its value is JSON, which a string of
-- Clojure's is as long as it's printed readably.
local runner = [==[
(do
  (require 'clojure.test 'clojure.string)
  (let [failures (atom [])
        counts (atom {:test 0 :pass 0 :fail 0 :error 0})
        json (fn json [x]
               (cond
                 (string? x) (pr-str x)
                 (number? x) (str x)
                 (nil? x) "null"
                 (map? x) (str "{" (clojure.string/join "," (map (fn [[k v]] (str (pr-str (name k)) ":" (json v))) x)) "}")
                 (sequential? x) (str "[" (clojure.string/join "," (map json x)) "]")
                 :else (pr-str (str x))))
        ;; The start of a value will do, and all of a big one wouldn't
        ;; make it through the limit on what an eval sends back.
        show (fn [x]
               (let [s (pr-str x)]
                 (if (> (count s) 2000) (str (subs s 0 2000) " ...") s)))
        report (fn [m]
                 (case (:type m)
                   :begin-test-var (swap! counts update :test inc)
                   :pass (swap! counts update :pass inc)
                   (:fail :error)
                   (let [v (meta (first clojure.test/*testing-vars*))
                         actual (:actual m)
                         error? (= :error (:type m))]
                     (swap! counts update (:type m) inc)
                     (swap! failures conj
                            {:type (name (:type m))
                             :ns (str (:ns v))
                             :var (str (:name v))
                             :line (when-not error? (:line m))
                             :source (:file m)
                             :message (some-> (:message m) str)
                             :context (when (seq clojure.test/*testing-contexts*)
                                        (clojure.test/testing-contexts-str))
                             :expected (show (:expected m))
                             :actual (when-not error? (show actual))
                             :error (when error?
                                      (if (instance? Throwable actual) (str actual) (show actual)))}))
                   nil))
        ;; What's thrown outside of a test, by a fixture most likely, would
        ;; end the run with nothing to show for it.
        guarded (fn [ns f]
                  (try
                    (f)
                    (catch Throwable e
                      (swap! counts update :error inc)
                      (swap! failures conj
                             {:type "error" :ns (str ns) :var "unknown"
                              :message "Uncaught exception, not in a test"
                              :error (str e)}))))]
    (binding [clojure.test/report report]
      %s)
    (json {:summary @counts :failures @failures})))
]==]

-- The code that loads the namespace NS from its file. One that was loaded
-- from a buffer, with no file where the server looks for one, is fine as
-- it is.
local function require_code(ns)
  return ("(try (require '%s :reload) (catch Exception e (when-not (and (find-ns '%s) (re-find #\"FileNotFound|Could not (find|locate)\" (str e))) (throw e))))"):format(
    ns,
    ns
  )
end

-- The code that runs the tests of SCOPE, for the runner.
local function runner_code(scope)
  if scope.var then
    return ("(guarded '%s #(clojure.test/test-vars [#'%s/%s]))"):format(scope.ns, scope.ns, scope.var)
  elseif scope.ns then
    local load = scope.load and (require_code(scope.ns) .. " ") or ""
    return ("(do %s(guarded '%s #(clojure.test/test-ns '%s)))"):format(load, scope.ns, scope.ns)
  end
  return "(doseq [n (all-ns)] (guarded (ns-name n) #(clojure.test/test-ns n)))"
end

-- What cider-nrepl's op for the tests of SCOPE is called, if the server
-- has it, and the request for it.
local function op_request(conn, scope)
  local op = conn:cider_op(scope.ns and "test" or "test-all")
  if not op then
    return nil
  end
  local msg = { op = op, ns = scope.ns, tests = scope.var and { scope.var } }
  -- Loads the namespaces of the project, so that there's something to
  -- test in a REPL that was just started. It's no way to load the one
  -- that's asked for by name.
  if not scope.ns then
    msg["load?"] = "true"
  end
  return msg
end

-- How much of a value is shown. The runner cuts what it sends as well.
local max_value = 2000

local function text(value)
  -- nil arrives as an empty list.
  value = type(value) == "string" and vim.trim(value) or ""
  if #value > max_value then
    -- All of a big one is a line of a megabyte in the REPL.
    value = value:sub(1, max_value) .. " ..."
  end
  return value ~= "" and value or nil
end

-- Makes of the response of cider-nrepl's op what the runner returns.
local function from_op(msg)
  local failures = {}
  for ns, vars in pairs(msg.results) do
    for var, results in pairs(vars) do
      for _, result in ipairs(results) do
        if result.type ~= "pass" then
          local is_error = result.type == "error"
          failures[#failures + 1] = {
            type = result.type,
            ns = ns,
            var = var,
            -- That of an error is where it was thrown, which may be
            -- anywhere.
            line = not is_error and result.line or nil,
            source = text(result.file),
            message = text(result.message),
            context = text(result.context),
            expected = text(result.expected),
            actual = not is_error and text(result.actual) or nil,
            error = text(result.error),
          }
        end
      end
    end
  end
  local summary = msg.summary
  return {
    failures = failures,
    summary = { test = summary.var, pass = summary.pass, fail = summary.fail, error = summary.error },
  }
end

-- Why the tests of SCOPE couldn't be run, from what the server printed.
local function not_loaded(scope, err)
  local why = vim.trim(err):gsub("%s*\n%s*", " ")
  -- The second is how babashka puts it.
  if scope.load and (why:find("FileNotFoundException", 1, true) or why:find("Could not find namespace", 1, true)) then
    return ("there's no namespace %s to test"):format(scope.ns)
  end
  return why ~= "" and why or "the tests couldn't be run"
end

-- Runs the tests of SCOPE and calls CB with what came of it: a summary and
-- the failures. With nothing when there's nothing to say, and with nil and
-- a message when it went wrong.
local function execute(repl, scope, cb, without_op)
  local conn = repl.conn
  local msg = not without_op and op_request(conn, scope) or nil
  local with_op = msg ~= nil
  if with_op and scope.load then
    -- The op doesn't load a namespace, so that comes first.
    local err, failed, stopped = {}, false, false
    return repl:request({ op = "eval", code = require_code(scope.ns), ns = "user" }, function(response)
      err[#err + 1] = response.err
      failed = failed or response.ex ~= nil or nrepl.has_status(response, "eval-error")
      stopped = stopped or nrepl.has_status(response, "interrupted") or nrepl.has_status(response, "connection-closed")
      if not nrepl.has_status(response, "done") then
        return
      elseif stopped then
        return cb(nil, nil)
      elseif failed then
        return cb(nil, not_loaded(scope, table.concat(err)))
      end
      execute(repl, vim.tbl_extend("force", scope, { load = false }), cb)
    end, { value = true, ns = true })
  end
  if not with_op then
    msg = { op = "eval", code = runner:format(runner_code(scope)), ns = "user" }
  end
  local values, err, result, failure = {}, {}, nil, nil
  -- In the REPL's session, so that what the tests print shows up there and
  -- they can be interrupted like anything else that runs.
  repl:request(msg, function(response)
    values[#values + 1] = response.value
    err[#err + 1] = response.err
    if response.results then
      result = from_op(response)
    end
    if nrepl.has_status(response, "namespace-not-found") then
      failure = ("there's no namespace %s to test"):format(scope.ns)
    elseif nrepl.has_status(response, "interrupted") or nrepl.has_status(response, "connection-closed") then
      -- The REPL says what happened.
      failure = false
    elseif nrepl.has_status(response, "eval-error") or nrepl.has_status(response, "error") then
      failure = failure or not_loaded(scope, table.concat(err))
    end
    if not nrepl.has_status(response, "done") then
      return
    end
    if failure ~= nil then
      return cb(nil, failure or nil)
    end
    if not with_op then
      -- The value is a string as Clojure prints it, with JSON in it.
      local ok, decoded = pcall(function()
        return vim.json.decode(vim.json.decode(table.concat(values)), { luanil = { object = true } })
      end)
      result = ok and decoded or nil
    end
    if not result then
      return cb(nil, "the tests' results made no sense")
    end
    -- The op runs the tests of the project, and babashka's finds none, as
    -- it knows of no project. Then it's the tests of whatever is loaded.
    if with_op and not scope.ns and result.summary.test == 0 then
      return execute(repl, scope, cb, true)
    end
    cb(result)
  end, { value = true, ns = true })
end

-- A path from the file of a lookup response.
local function path(file)
  -- It's a URL when it has the scheme, with a space as %20.
  if file and file:find("^file:") then
    file = vim.uri_decode((file:gsub("^file:", "")))
  end
  return file and file:find("^/") and file or nil
end

-- Finds the file of every failure in FAILURES, and the line of those that
-- have none, which is that of their test. Then calls CB.
local function locate(conn, failures, cb)
  local vars, pending = {}, 0
  for _, failure in ipairs(failures) do
    vars[failure.ns .. "/" .. failure.var] = {}
  end
  local function finish()
    for _, failure in ipairs(failures) do
      local info = vars[failure.ns .. "/" .. failure.var]
      failure.file = path(info.file)
      local line = type(failure.line) == "number" and failure.line > 0 and failure.line or nil
      -- An assertion in a function of another file has a line of that
      -- file. Then it's the test that gets pointed at.
      if failure.source and failure.file and vim.fs.basename(failure.source) ~= vim.fs.basename(failure.file) then
        line = nil
      end
      failure.line = line or info.line
    end
    -- In the order of the code, whatever order they came in.
    for i, failure in ipairs(failures) do
      failure.order = i
    end
    table.sort(failures, function(a, b)
      if a.ns ~= b.ns then
        return a.ns < b.ns
      elseif (a.line or 0) ~= (b.line or 0) then
        return (a.line or 0) < (b.line or 0)
      end
      return a.order < b.order
    end)
    cb()
  end
  for var, info in pairs(vars) do
    pending = pending + 1
    conn:send({ op = "lookup", sym = var, ns = "user" }, function(msg)
      if msg.info then
        info.file, info.line = msg.info.file, msg.info.line
      end
      if nrepl.has_status(msg, "done") then
        pending = pending - 1
        if pending == 0 then
          finish()
        end
      end
    end)
  end
  if pending == 0 then
    finish()
  end
end

-- What a failure is about, on one line.
local function headline(failure)
  local parts = { failure.context, failure.message }
  if failure.error then
    parts[#parts + 1] = failure.error
  else
    parts[#parts + 1] = ("expected %s, actual %s"):format(failure.expected or "?", failure.actual or "?")
  end
  return (table.concat(vim.tbl_filter(function(part)
    return part ~= nil
  end, parts), ": "):gsub("%s*\n%s*", " "))
end

-- Writes FAILURE to the REPL the way clojure.test would.
local function print_failure(repl, failure)
  local where = failure.file and (" (%s:%s)"):format(vim.fs.basename(failure.file), failure.line or "?") or ""
  local lines = {
    ("%s in %s/%s%s"):format(failure.type == "error" and "ERROR" or "FAIL", failure.ns, failure.var, where),
  }
  local about = table.concat(vim.tbl_filter(function(part)
    return part ~= nil
  end, { failure.context, failure.message }), ": ")
  if about ~= "" then
    lines[#lines + 1] = about
  end
  if failure.expected then
    lines[#lines + 1] = "expected: " .. failure.expected
  end
  lines[#lines + 1] = "  actual: " .. (failure.error or failure.actual or "?")
  repl:fresh_line()
  repl:emit(table.concat(lines, "\n") .. "\n\n", "CiderReplStderr")
end

-- Shows what's in `failed` next to the code, in the buffers that are open.
local function show_diagnostics()
  -- By name, as bufnr() would take a path for a pattern.
  local by_buffer, buffers = {}, {}
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) then
      buffers[api.nvim_buf_get_name(buf)] = buf
    end
    if #vim.diagnostic.get(buf, { namespace = diagnostics }) > 0 then
      by_buffer[buf] = {}
    end
  end
  for _, failures in pairs(failed) do
    for _, failure in ipairs(failures) do
      local buf = failure.file and buffers[failure.file]
      if buf then
        by_buffer[buf] = by_buffer[buf] or {}
        local lnum = math.min(failure.line or 1, api.nvim_buf_line_count(buf)) - 1
        local line = api.nvim_buf_get_lines(buf, lnum, lnum + 1, false)[1] or ""
        table.insert(by_buffer[buf], {
          lnum = lnum,
          col = #line:match("^%s*"),
          end_col = #line,
          message = headline(failure),
          severity = vim.diagnostic.severity.ERROR,
          source = "cider",
        })
      end
    end
  end
  for buf, list in pairs(by_buffer) do
    vim.diagnostic.set(diagnostics, buf, list)
  end
end

-- Forgets what's known about the tests of SCOPE, which are about to say
-- how they're doing now.
local function forget(scope)
  for var in pairs(failed) do
    local ns = var:match("^(.*)/")
    if not scope.ns or (ns == scope.ns and (not scope.var or var == scope.ns .. "/" .. scope.var)) then
      failed[var] = nil
    end
  end
end

local function plural(count, word)
  return ("%d %s%s"):format(count, word, count == 1 and "" or "s")
end

-- Tells the world how the tests of SCOPE went.
local function report(repl, scope, result)
  local summary, failures = result.summary, result.failures
  forget(scope)
  local items = {}
  for _, failure in ipairs(failures) do
    local var = failure.ns .. "/" .. failure.var
    failed[var] = failed[var] or {}
    table.insert(failed[var], failure)
    print_failure(repl, failure)
    items[#items + 1] = {
      filename = failure.file,
      lnum = failure.line,
      text = ("%s: %s"):format(failure.var, headline(failure)),
      type = "E",
    }
  end
  show_diagnostics()
  vim.fn.setqflist({}, " ", { title = "cider: " .. scope.title, items = items })

  if summary.test == 0 and #failures == 0 then
    repl:info(";; No tests")
    return note(("no tests in %s"):format(scope.ns or "the namespaces that are loaded"))
  end
  local line = ("%s, %s"):format(
    plural(summary.test, "test"),
    plural(summary.pass + summary.fail + summary.error, "assertion")
  )
  if #failures == 0 then
    line = line .. ", all passed"
  else
    line = ("%s, %s, %s"):format(line, plural(summary.fail, "failure"), plural(summary.error, "error"))
  end
  repl:info(";; " .. line)
  note(line .. (#failures > 0 and ", see the quickfix list" or ""), #failures > 0 and vim.log.levels.WARN or vim.log.levels.INFO)
end

local function run(repl, scope)
  repl:info(";; Testing " .. scope.title)
  execute(repl, scope, function(result, err)
    if not result then
      return err and note(err, vim.log.levels.ERROR)
    end
    locate(repl.conn, result.failures, function()
      report(repl, scope, result)
    end)
  end)
end

-- The name of the test that the top-level form CODE defines, if it's one.
local function test_name(code)
  local head, rest = code:match("^%(%s*([^%s%(%)%[%]{}\"]+)%s+(.*)")
  if not head or not (head:find("deftest", 1, true) or head:find("defspec", 1, true)) then
    return nil
  end
  -- Past the metadata, as in (deftest ^:slow adds ...).
  while true do
    local skipped = rest:match("^%^%b{}%s*(.*)") or rest:match("^%^[^%s{]+%s+(.*)")
    if not skipped then
      break
    end
    rest = skipped
  end
  return rest:match("^[^%s%(%)%[%]{}\"]+")
end
M.test_name = test_name

-- Loads the buffer, so that the tests that run are the ones in it, and
-- then calls FN. Only a buffer with a file in it is something to load:
-- the REPL isn't, and neither is an expansion.
local function loaded(fn)
  if vim.bo.buftype ~= "" then
    return fn()
  end
  require("cider.eval").buffer(function(ok)
    if ok then
      fn()
    end
  end)
end

-- Runs the test at the cursor.
function M.at_cursor()
  local repl = cider.connected_repl()
  if not repl then
    return
  end
  local code = vim.bo.buftype == "" and require("cider.eval").form_at_cursor(true)
  if code == nil then
    return
  end
  local var = code and test_name(code)
  if not var then
    return note("no test at the cursor")
  end
  local ns = cider.buffer_ns(api.nvim_get_current_buf())
  loaded(function()
    run(repl, { ns = ns, var = var, title = ns .. "/" .. var })
  end)
end

-- Runs the tests of the buffer's namespace. For a namespace that isn't
-- one of tests that's the one named after it, as in foo.bar-test for
-- foo.bar.
function M.ns()
  local repl = cider.connected_repl()
  if not repl then
    return
  end
  local ns = cider.buffer_ns(api.nvim_get_current_buf())
  if ns:find("%-test$") then
    return loaded(function()
      run(repl, { ns = ns, title = ns })
    end)
  end
  ns = ns .. "-test"
  run(repl, { ns = ns, load = true, title = ns })
end

-- Runs all the tests there are.
function M.all()
  local repl = cider.connected_repl()
  if repl then
    run(repl, { title = "everything" })
  end
end

return M
