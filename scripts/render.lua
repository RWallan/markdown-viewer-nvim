--- Prints the Rendering of a file as text, to check the layout without opening a UI.
--- Colors are not shown.
dofile("scripts/minimal_init.lua")

local file = vim.env.FILE ~= "" and vim.env.FILE or "tests/fixtures/example.md"
local width = tonumber(vim.env.WIDTH) or 60
local rendering = require("markdown-viewer.render").render(vim.fn.readfile(file), width)

local lines = rendering.lines
-- from the end of each line, so that the columns still hold
for index = #rendering.virtual, 1, -1 do
  local mark = rendering.virtual[index]
  local text = table.concat(vim.tbl_map(function(chunk)
    return chunk[1]
  end, mark.chunks))
  local line, col = lines[mark.line + 1], mark.col or 0
  lines[mark.line + 1] = line:sub(1, col) .. text .. line:sub(col + 1)
end

for _, line in ipairs(lines) do
  io.write(line, "\n")
end
