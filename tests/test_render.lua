local T = MiniTest.new_set()
local eq = MiniTest.expect.equality

local function render(source, width)
  return require("markdown-viewer.render").render(source, width or 40)
end

T["paragraph wraps to the width minus the margins"] = function()
  local result = render({ "um dois três quatro cinco" }, 14)
  eq(result.lines, { "um dois", "três", "quatro", "cinco" })
end

T["double-width characters count as two columns"] = function()
  local result = render({ "漢字漢字漢 ab" }, 10)
  eq(result.lines, { "漢字漢", "字漢", "ab" })
end

T["headings lose their markers and H1 and H2 get a rule as virtual text"] = function()
  local result =
    render({ "# Um ##", "", "Dois", "----", "", "### Três", "#### Q", "##### C", "###### S" }, 12)
  eq(result.lines, { "Um", "", "", "", "Dois", "", "", "Três", "", "Q", "", "C", "", "S" })
  eq(result.virtual, {
    { line = 0, chunks = { { "  " } } },
    { line = 1, chunks = { { "  " }, { "━━━━━━━━", "MarkdownViewerH1Rule" } } },
    { line = 4, chunks = { { "  " } } },
    { line = 5, chunks = { { "  " }, { "────────", "MarkdownViewerH2Rule" } } },
    { line = 7, chunks = { { "  " } } },
    { line = 9, chunks = { { "  " } } },
    { line = 11, chunks = { { "  " } } },
    { line = 13, chunks = { { "  " } } },
  })
  eq(result.highlights[1], { line = 0, start_col = 0, end_col = 2, group = "MarkdownViewerH1" })
  eq(result.highlights[6], { line = 13, start_col = 0, end_col = 1, group = "MarkdownViewerH6" })
end

T["unformatted content shows as plain text, keeping its lines and indentation"] = function()
  local source = {
    "- um",
    "  - dois três quatro cinco seis",
    "",
    "",
    "```lua",
    "\tlocal x = 1",
    "",
    "```",
    "| a | b |",
    "|---|---|",
    "[ref]: https://exemplo.dev",
  }
  eq(render(source, 24).lines, {
    "- um",
    "  - dois três quatro",
    "  cinco seis",
    "",
    "```lua",
    "    local x = 1",
    "",
    "```",
    "",
    "| a | b |",
    "|---|---|",
    "[ref]:",
    "https://exemplo.dev",
  })
end

T["the line map points each Preview line to its Source line"] = function()
  local result = render({ "", "# Um", "dois três", "quatro", "", "", "    a", "    b" }, 12)
  eq(result.lines, { "Um", "", "", "dois", "três", "quatro", "", "    a", "    b" })
  eq(result.map, { 2, 2, 3, 3, 3, 4, 7, 7, 8 })
end

T["empty and incomplete Sources render without error"] = function()
  eq(render({ "" }).lines, {})
  eq(render({ "#" }).lines, { "" })
  eq(render({ "```lua" }).lines, { "```lua" })
  eq(render({ "**aberto [link](" }).lines, { "**aberto [link](" })
  eq(render({ "> " }).lines, { "> " })
  eq(render({ "漢" }, 1).lines, { "漢" })
end

return T
