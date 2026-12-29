--- Prints the Rendering of a file as text, to check the layout without opening a UI.
--- Colors are not shown.
dofile("scripts/minimal_init.lua")

local file = vim.env.FILE ~= "" and vim.env.FILE or "tests/fixtures/example.md"
local width = tonumber(vim.env.WIDTH) or 60
local rendering = require("markdown-viewer.render").render(vim.fn.readfile(file), width)

local virtual = {}
for _, mark in ipairs(rendering.virtual) do
  virtual[mark.line] = table.concat(vim.tbl_map(function(chunk)
    return chunk[1]
  end, mark.chunks))
end

for index, line in ipairs(rendering.lines) do
  io.write((virtual[index - 1] or ""), line, "\n")
end
