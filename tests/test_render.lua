local T = MiniTest.new_set()
local eq = MiniTest.expect.equality

local function render(source, width)
  return require("markdown-viewer.render").render(source, width or 40)
end

--- What shows on screen: the virtual text put where it goes, without the margin.
local function screen(source, width)
  local result = render(source, width)
  local lines = vim.deepcopy(result.lines)
  for index = #result.virtual, 1, -1 do
    local mark = result.virtual[index]
    local text = table.concat(vim.tbl_map(function(chunk)
      return chunk[1]
    end, mark.chunks))
    local col = mark.col or 0
    local line = lines[mark.line + 1]
    lines[mark.line + 1] = line:sub(1, col) .. text .. line:sub(col + 1)
  end
  return vim.tbl_map(function(line)
    return (line:gsub("^  ", ""))
  end, lines)
end

--- The text of each highlighted range, by group, in reading order.
local function highlighted(result)
  local marks = vim.deepcopy(result.highlights)
  table.sort(marks, function(left, right)
    if left.line ~= right.line then
      return left.line < right.line
    end
    return left.start_col < right.start_col
  end)
  local out = {}
  for _, mark in ipairs(marks) do
    local group = mark.group:gsub("^MarkdownViewer", "")
    out[group] = out[group] or {}
    table.insert(out[group], result.lines[mark.line + 1]:sub(mark.start_col + 1, mark.end_col))
  end
  return out
end

T["inline formatting loses its markers, combined too"] = function()
  local result = render({ "**bold *both*** ~~gone~~ ~too~ __b__ _i_ `a *b*` ``x ` y``" }, 80)
  eq(result.lines, { "bold both gone too b i a *b* x ` y" })
  eq(highlighted(result), {
    Bold = { "bold both", "b" },
    Italic = { "both", "i" },
    Strikethrough = { "gone", "too" },
    Code = { "a *b*", "x ` y" },
  })
end

T["formatting goes on when the line wraps or breaks in the middle of it"] = function()
  local result = render({ "a **one two", "three** `four five`" }, 14)
  eq(result.lines, { "a one two", "three four", "five" })
  eq(highlighted(result), { Bold = { "one two", "three" }, Code = { "four", "five" } })
  eq(result.map, { 1, 2, 2 })
end

T["headings are formatted too"] = function()
  local result = render({ "### A **b** `c`" })
  eq(result.lines, { "A b c" })
  eq(highlighted(result), { H3 = { "A b c" }, Bold = { "b" }, Code = { "c" } })
end

T["escapes and entities show as the final character"] = function()
  local result =
    render({ "\\*not\\* \\a &amp; &copy; &#35; &#x22; &hearts; &nope; `\\* &amp;`" }, 80)
  eq(result.lines, { '*not* \\a & © # " ♥ &nope; \\* &amp;' })
end

T["entities never put a control character in the Preview"] = function()
  eq(render({ "a&#10;b&NewLine;c&Tab;d&#0;" }).lines, { "a b c d\u{FFFD}" })
end

T["soft line breaks join the lines and hard ones keep them apart"] = function()
  local result = render({ "one  ", "two\\", "three", "four `a  ", "b`\\" })
  eq(result.lines, { "one", "two", "three four a b\\" })
  eq(result.map, { 1, 2, 3 })
end

T["a horizontal rule spans the content width as virtual text"] = function()
  local result = render({ "a", "", "***", "b" }, 12)
  eq(result.lines, { "a", "", "", "", "b" })
  eq(
    result.virtual[2],
    { line = 2, chunks = { { "  " }, { "────────", "MarkdownViewerRule" } } }
  )
  eq(result.map, { 1, 3, 3, 4, 4 })
end

T["embedded HTML shows as dimmed text"] = function()
  local result = render({ "<div>", "*x*", "</div>", "", "a <b>**c**</b> <!-- d -->" })
  eq(result.lines, { "<div>", "*x*", "</div>", "", "a <b>c</b> <!-- d -->" })
  eq(highlighted(result), {
    Html = { "<div>", "*x*", "</div>", "<b>", "</b>", "<!-- d -->" },
    Bold = { "c" },
  })
end

T["front matter is hidden and the line map skips it"] = function()
  for _, fence in ipairs({ "---", "+++" }) do
    local result = render({ fence, "title: x", "", "tags: []", fence, "", "# One", "two" })
    eq(result.lines, { "One", "", "", "two" })
    eq(result.map, { 7, 7, 8, 8 })
  end
end

T["front matter not closed yet stays visible"] = function()
  local result = render({ "---", "title: x" }, 12)
  eq(result.lines, { "", "", "title: x" })
end

T["syntax being typed stays visible"] = function()
  for _, line in ipairs({
    "**open",
    "~~open",
    "`open",
    "a *b",
    "&am",
    "&#;",
    "<span",
    "end\\",
    "$x",
  }) do
    eq({ render({ line }).lines }, { { line } })
  end
end

T["paragraph wraps to the width minus the margins"] = function()
  local result = render({ "one two three four five" }, 14)
  eq(result.lines, { "one two", "three four", "five" })
end

T["double-width characters count as two columns"] = function()
  local result = render({ "漢字漢字漢 ab" }, 10)
  eq(result.lines, { "漢字漢", "字漢", "ab" })
end

T["headings lose their markers and H1 and H2 get a rule as virtual text"] = function()
  local result =
    render({ "# One ##", "", "Two", "----", "", "### Three", "#### Q", "##### C", "###### S" }, 12)
  eq(result.lines, { "One", "", "", "", "Two", "", "", "Three", "", "Q", "", "C", "", "S" })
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
  eq(result.highlights[1], { line = 0, start_col = 0, end_col = 3, group = "MarkdownViewerH1" })
  eq(result.highlights[6], { line = 13, start_col = 0, end_col = 1, group = "MarkdownViewerH6" })
end

T["unformatted content shows as plain text, keeping its lines and indentation"] = function()
  local source = {
    "    one",
    "      two three four five six",
    "",
    "",
    "```lua",
    "\tlocal x = 1",
    "",
    "```",
    "| a | b |",
    "|---|---|",
    "[ref]: https://example.dev",
  }
  eq(render(source, 24).lines, {
    "    one",
    "      two three four",
    "      five six",
    "",
    "```lua",
    "    local x = 1",
    "",
    "```",
    "",
    "| a | b |",
    "|---|---|",
    "[ref]:",
    "https://example.dev",
  })
end

T["the line map points each Preview line to its Source line"] = function()
  local result = render({ "", "# One", "two three", "four", "", "", "    a", "    b" }, 12)
  eq(result.lines, { "One", "", "", "two", "three", "four", "", "    a", "    b" })
  eq(result.map, { 2, 2, 3, 3, 3, 4, 7, 7, 8 })
end

T["empty and incomplete Sources render without error"] = function()
  eq(render({ "" }).lines, {})
  eq(render({ "#" }).lines, { "" })
  eq(render({ "```lua" }).lines, { "```lua" })
  eq(render({ "**open [link](" }).lines, { "**open [link](" })
  eq(screen({ "> " }), { "▎  " })
  eq(screen({ "-" }), { "•" })
  eq(render({ "漢" }, 1).lines, { "漢" })
  eq(render({ "a\\", "\\", "b" }).lines, { "a", "", "b" })
  eq(render({ "` `" }).lines, {})
end

T["list markers follow the level and wrapped lines keep the indent"] = function()
  local result =
    screen({ "- one two three", "  * four", "    + five six seven", "      - two" }, 16)
  eq(result, {
    "• one two",
    "  three",
    "  ◦ four",
    "    ▪ five",
    "      six",
    "      seven",
    "      ▪ two",
  })
end

T["numbered lists count from their first number, aligned"] = function()
  local result = render({ "9) a", "9) b c d", "9) e" }, 10)
  eq(result.lines, { " 9. a", "10. b", "    c", "    d", "11. e" })
  eq(result.map, { 1, 2, 2, 2, 3 })
  eq(highlighted(result), { Bullet = { "9.", "10.", "11." } })
end

T["tasks show as boxes"] = function()
  local result = render({ "- [x] done", "- [ ] to do", "- [X] too", "", "1. [ ] first" })
  eq(result.lines, { "☑ done", "☐ to do", "☑ too", "", "1. ☐ first" })
  eq(highlighted(result), { Done = { "☑", "☑" }, Todo = { "☐", "☐" }, Bullet = { "1." } })
end

T["quotes have a bar as virtual text in every line"] = function()
  local result = render({ "> one two", "> **three**", "four", ">", "> > five" }, 16)
  eq(result.lines, { "one two", "three", "four", "", "five" })
  eq(result.map, { 1, 2, 3, 5, 5 })
  eq(result.virtual[1], { line = 0, chunks = { { "  " }, { "▎  ", "MarkdownViewerBorder" } } })
  eq(highlighted(result), {
    Quote = { "one two", "three", "four", "five" },
    Bold = { "three" },
  })
  eq(screen({ "> one two", ">", "> > five six" }, 16), {
    "▎  one two",
    "▎  ",
    "▎  ▎  five",
    "▎  ▎  six",
  })
end

T["lists inside quotes and quotes inside lists"] = function()
  eq(screen({ "> - a b c d e", ">   - f", "> - g" }, 14), {
    "▎  • a b c",
    "▎    d e",
    "▎    ◦ f",
    "▎  • g",
  })
  eq(screen({ "- a", "  > b c d e f", "  > g", "- h" }, 14), {
    "• a",
    "  ▎  b c d",
    "  ▎  e f g",
    "• h",
  })
  eq(screen({ "- > a" }), { "• ▎  a" })
end

T["items with several paragraphs and loose lists are spaced out"] = function()
  local result = render({ "- a", "", "  b", "  c", "- d", "", "after" })
  eq(result.lines, { "• a", "", "  b c", "", "• d", "", "after" })
  eq(result.map, { 1, 3, 3, 5, 5, 7, 7 })
  eq(render({ "> - a", ">", "> - b" }).lines, { "• a", "", "• b" })
end

T["any block fits inside a list or a quote, in the width left over"] = function()
  eq(screen({ "- # A", "", "  ***", "", "  ```", "  x = 1", "  ```", "  <br>" }, 12), {
    "• A",
    "  ━━━━━━",
    "",
    "  ──────",
    "",
    "  ```",
    "  x = 1",
    "  ```",
    "",
    "  <br>",
  })
  eq(screen({ "> Ti", "> two", "> ---", ">", "> ```", "> abcdef ghijk", "> ```" }, 14), {
    "▎  Ti two",
    "▎  ───────",
    "▎  ",
    "▎  ```",
    "▎  abcdef",
    "▎  ghijk",
    "▎  ```",
  })
  eq(screen({ "- a", "", "      code" }, 20), { "• a", "", "      code" })
end

T["an empty quote line shows nothing of its own"] = function()
  eq(screen({ "> a", ">", "", "text" }), { "▎  a", "", "text" })
  eq(screen({ "- a", "  > " }), { "• a", "  ▎  " })
end

return T
