-- Runs the test suite: nvim --headless --clean -l test/run.lua
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/test/?.lua;" .. package.path

local helper = require("helper")
local tests = {}

function _G.test(name, fn)
  tests[#tests + 1] = { name = name, fn = fn }
end

for _, file in ipairs(vim.fn.sort(vim.fn.glob(root .. "/test/*_test.lua", false, true))) do
  dofile(file)
end

local failed = 0
for _, t in ipairs(tests) do
  local ok, err = xpcall(t.fn, debug.traceback)
  helper.stop_children()
  if ok then
    print("ok   " .. t.name)
  else
    failed = failed + 1
    print("FAIL " .. t.name .. "\n" .. err)
  end
end
helper.stop_server()
print(("\n%d tests, %d failed"):format(#tests, failed))
os.exit(failed == 0 and 0 or 1)
