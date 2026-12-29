local MiniTest = require("mini.test")
MiniTest.setup()

-- the reporter always colors its output: outside a terminal the codes are only noise
if vim.uv.guess_handle(1) ~= "tty" then
  local stdout = io.stdout
  ---@diagnostic disable-next-line: assign-type-mismatch
  io.stdout = {
    write = function(_, text)
      stdout:write((text:gsub("\27%[[%d;]*m", "")))
    end,
  }
end

local file, filter = vim.env.FILE or "", vim.env.FILTER or ""

MiniTest.run({
  collect = {
    find_files = function()
      return file ~= "" and { file } or vim.fn.globpath("tests", "**/test_*.lua", true, true)
    end,
    filter_cases = function(case)
      return filter == "" or table.concat(case.desc, " "):find(filter) ~= nil
    end,
  },
})
