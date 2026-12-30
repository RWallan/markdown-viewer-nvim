--- Times the Rendering of 1,000-line Sources and fails when one is over the limit. The goal of
--- the spec is 50 ms; the default limit is far above it, so that a slow machine does not fail.
dofile("scripts/minimal_init.lua")

local render = require("markdown-viewer.render").render

local LINES, WIDTH, RUNS = 1000, 80, 5
local limit = tonumber(vim.env.LIMIT) or 250

local example = vim.fn.readfile("tests/fixtures/example.md")
local document = {}
while #document < LINES do
  vim.list_extend(document, example)
  -- or the last line of a copy would join the first of the next
  document[#document + 1] = ""
end

--- The worst case for inline text: one paragraph, formatted all over.
local paragraph = {}
for index = 1, LINES do
  paragraph[index] = "some **bold** and *italic* `code` &amp; \\* text here"
end

local cases = {
  { name = "example document", source = vim.list_slice(document, 1, LINES) },
  { name = "one dense paragraph", source = paragraph },
}

local over = false
for _, case in ipairs(cases) do
  -- the fastest run is the one least disturbed by the rest of the machine
  local best = math.huge
  for _ = 1, RUNS do
    local start = vim.uv.hrtime()
    render(case.source, WIDTH)
    best = math.min(best, (vim.uv.hrtime() - start) / 1e6)
  end
  over = over or best > limit
  io.write(("%-20s %6.1f ms\n"):format(case.name, best))
end

if over then
  io.write(("over the limit of %d ms\n"):format(limit))
  os.exit(1)
end
