local MiniTest = require("mini.test")
MiniTest.setup()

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
