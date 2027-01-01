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
    "<pre>",
    "      two three four five six",
    "",
    "</pre>",
    "",
    "",
    "| a | b |",
    "|---|---|",
  }
  eq(render(source, 24).lines, {
    "<pre>",
    "      two three four",
    "      five six",
    "",
    "</pre>",
    "",
    "| a | b |",
    "|---|---|",
  })
end

T["the line map points each Preview line to its Source line"] = function()
  local result = render({ "", "# One", "two three", "four", "", "", "    a", "    b" }, 12)
  eq(result.lines, { "One", "", "", "two", "three", "four", "", "", "a", "b", "" })
  eq(result.map, { 2, 2, 3, 3, 3, 4, 7, 7, 7, 8, 8 })
end

T["empty and incomplete Sources render without error"] = function()
  eq(render({ "" }).lines, {})
  eq(render({ "#" }).lines, { "" })
  eq(screen({ "```" }, 8), { "╭──────╮", "╰──────╯" })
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
  eq(screen({ "- # A", "", "  ***", "", "  ```", "  x = 1", "  ```", "  <br>" }, 16), {
    "• A",
    "  ━━━━━━━━━━",
    "",
    "  ──────────",
    "",
    "  ╭────────╮",
    "  │ x = 1  │",
    "  ╰────────╯",
    "",
    "  <br>",
  })
  eq(screen({ "> Ti", "> two", "> ---", ">", "> ```", "> abcdefg hij", "> ```" }, 18), {
    "▎  Ti two",
    "▎  ───────────",
    "▎  ",
    "▎  ╭─────────╮",
    "▎  │ abcdefg │",
    "▎  │   ↪ hij │",
    "▎  ╰─────────╯",
  })
  eq(screen({ "- a", "", "      code" }, 20), {
    "• a",
    "",
    "  ╭────────────╮",
    "  │ code       │",
    "  ╰────────────╯",
  })
end

T["an empty quote line shows nothing of its own"] = function()
  eq(screen({ "> a", ">", "", "text" }), { "▎  a", "", "text" })
  eq(screen({ "- a", "  > " }), { "• a", "  ▎  " })
end

--- The text and destination of each link, in reading order.
local function links(result)
  return vim.tbl_map(function(link)
    local text = result.lines[link.line + 1]:sub(link.start_col + 1, link.end_col)
    return { text, link.url }
  end, result.links)
end

T["inline and reference links show only their highlighted text"] = function()
  local result = render({
    "[a **b**](http://x.dev/p 'title') [c][Ref Name] [ref  name][] [Ref Name]",
    "[d](<my file.md>) [e](u\\)&amp;) [no] [no][such]",
    "",
    "[ref name]: other.md#part",
  }, 100)
  eq(result.lines, { "a b c ref name Ref Name d e [no] [no][such]" })
  eq(links(result), {
    { "a b", "http://x.dev/p" },
    { "c", "other.md#part" },
    { "ref name", "other.md#part" },
    { "Ref Name", "other.md#part" },
    { "d", "my file.md" },
    { "e", "u)&" },
  })
  eq(highlighted(result).Link, { "a b", "c", "ref name", "Ref Name", "d", "e" })
  eq(highlighted(result).Bold, { "b" })
end

T["bare URLs and URLs between angle brackets are links"] = function()
  local result = render({
    "see http://a.dev/x_(y)?q=1. (https://b.dev/__init__.py) **www.c.dev**",
    "<https://d.dev> <me@e.dev> [http://f.dev] xhttp://no.dev www.",
  }, 200)
  eq(links(result), {
    { "http://a.dev/x_(y)?q=1", "http://a.dev/x_(y)?q=1" },
    { "https://b.dev/__init__.py", "https://b.dev/__init__.py" },
    { "www.c.dev", "www.c.dev" },
    { "https://d.dev", "https://d.dev" },
    { "me@e.dev", "mailto:me@e.dev" },
    { "http://f.dev", "http://f.dev" },
  })
  eq(highlighted(result).Bold, { "www.c.dev" })
end

T["URLs inside code and HTML are not links"] = function()
  local result = render({
    "`http://a.dev` <a href='http://b.dev'>x</a>",
    "",
    "```",
    "http://c.dev",
    "```",
    "",
    "    http://d.dev",
  }, 80)
  eq(result.links, {})
end

T["a link broken in more than one line is one in each"] = function()
  local result = render({ "- a [one two three](u.md)", "> http://abcdefgh.dev" }, 14)
  eq(links(result), {
    { "one", "u.md" },
    { "two", "u.md" },
    { "three", "u.md" },
    { "http://", "http://abcdefgh.dev" },
    { "abcdefg", "http://abcdefgh.dev" },
    { "h.dev", "http://abcdefgh.dev" },
  })
end

T["link reference definitions are hidden, but not footnotes"] = function()
  local result = render({ "[a]", "", "[a]: u.md", "[^1]: note", "", "> [b]: v.md" }, 40)
  eq(result.lines, { "a", "", "[^1]: note", "", "" })
end

T["headings have the anchor GitHub gives them"] = function()
  local result = render({
    "# Café Menu: the `<b>` and the *rest*!",
    "## Again",
    "> ## Again",
    "## Again-1",
    "## Again",
    "Two <kbd>A</kbd> — [link](u)",
    "---",
  }, 80)
  eq(
    vim.tbl_map(function(heading)
      return { result.lines[heading.line + 1], heading.slug }
    end, result.headings),
    {
      { "Café Menu: the <b> and the rest!", "café-menu-the-b-and-the-rest" },
      { "Again", "again" },
      { "Again", "again-1" },
      { "Again-1", "again-1-1" },
      { "Again", "again-2" },
      { "Two <kbd>A</kbd> — link", "two-a--link" },
    }
  )
end

T["code blocks are boxed, with the language on the top border"] = function()
  eq(screen({ "``` lua title", "local x", "", "```", "~~~", "y", "~~~", "", "    z" }, 16), {
    "╭─ lua ────╮",
    "│ local x  │",
    "│          │",
    "╰──────────╯",
    "",
    "╭──────────╮",
    "│ y        │",
    "╰──────────╯",
    "",
    "╭──────────╮",
    "│ z        │",
    "╰──────────╯",
  })
end

T["the borders of a code box are virtual text and its lines map to the Source"] = function()
  local result = render({ "```txt", "a", "b", "```" }, 16)
  eq(result.lines, { "", "a", "b", "" })
  eq(result.map, { 1, 2, 3, 4 })
  eq(highlighted(result), {})
end

--- The lines inside the only code box of a Source, borders left out.
local function code_lines(line, width)
  local result = screen({ "```", line, "```" }, width)
  return vim.tbl_map(function(boxed)
    return (boxed:gsub("^│ ", ""):gsub(" *│$", ""))
  end, vim.list_slice(result, 2, #result - 1))
end

T["long code lines break after spaces, ( , and . with a mark and the indent plus 2"] = function()
  eq(code_lines("one two three four", 18), { "one two", "  ↪ three", "  ↪ four" })
  eq(
    code_lines("  call(alpha,beta.gamma)", 20),
    { "  call(", "    ↪ alpha,", "    ↪ beta.", "    ↪ gamma)" }
  )
end

T["a word of code is only split when it does not fit a line"] = function()
  eq(code_lines("abcdefghijklmnop", 18), { "abcdefghij", "  ↪ klmnop" })
  eq(code_lines("if abcdefgh then", 18), { "if", "  ↪ abcdef", "  ↪ gh", "  ↪ then" })
  eq(code_lines("a b" .. (" "):rep(20), 18), { "a b" })
end

T["the right border of wrapped code stays aligned and the mark is not copied"] = function()
  local source = { "```", "one two three", "```" }
  eq(screen(source, 18), {
    "╭────────────╮",
    "│ one two    │",
    "│   ↪ three  │",
    "╰────────────╯",
  })
  local result = render(source, 18)
  eq(result.lines, { "", "one two", "three", "" })
  eq(result.map, { 1, 2, 2, 3 })
end

T["tabs and double-width characters keep the code box aligned"] = function()
  eq(screen({ "```", "a\tb", "\t漢字漢字漢字", "```" }, 18), {
    "╭────────────╮",
    "│ a   b      │",
    "│     漢字漢 │",
    "│      ↪ 字  │",
    "│      ↪ 漢  │",
    "│      ↪ 字  │",
    "╰────────────╯",
  })
end

T["code loses the indentation of its fence, list and quote, and nothing else"] = function()
  eq(render({ "  ```", "  a", " b", "    c", "  ```" }).lines, { "", "a", "b", "  c", "" })
  eq(render({ "- x", "", "      one", "        two", "", "      three", "y" }).lines, {
    "• x",
    "",
    "  ",
    "  one",
    "    two",
    "  ",
    "  three",
    "  ",
    "",
    "y",
  })
  eq(render({ "> ```", ">   a", ">", "> ```" }).lines, { "", "  a", "", "" })
  eq(render({ ">     q", ">     r" }).lines, { "", "q", "r", "" })
  eq(render({ "\tone", "\t\ttwo" }).lines, { "", "one", "    two", "" })
  eq(
    screen({ "- ```", "  a", "  ```" }, 14),
    { "• ╭──────╮", "  │ a    │", "  ╰──────╯" }
  )
end

--- The highlights that syntax colors add, by capture.
local function syntax(source, width)
  local found = {}
  for group, texts in pairs(highlighted(render(source, width))) do
    if group:sub(1, 1) == "@" then
      found[group] = texts
    end
  end
  return found
end

T["code has the syntax colors of its language, through lines that wrap"] = function()
  -- the Lua parser comes with Neovim
  local found = syntax({ "```lua", '\tlocal x = "one two"', "```" }, 22)
  eq(found["@keyword.lua"], { "local" })
  eq(found["@string.lua"], { '"one', 'two"' })
  eq(found["@variable.lua"], { "x" })
end

T["colors go on across the lines of the code"] = function()
  eq(syntax({ "> ```lua", "> --[[ a", "> b ]]", "> ```" })["@comment.lua"], { "--[[ a", "b ]]" })
end

T["code with no parser for its language shows without colors and without error"] = function()
  for _, label in ipairs({ "nope", "c++", "../../lua", "", "{.lua}" }) do
    local source = { "```" .. label, "local x", "```" }
    eq(syntax(source), {})
    eq(render(source).lines, { "", "local x", "" })
  end
end

T["each code box keeps its code as in the Source, tabs and long lines whole"] = function()
  local long = "\techo " .. ("x"):rep(30)
  local result = render({ "a", "", "> - ```sh", ">   " .. long, ">", ">   y", ">   ```", "" }, 20)
  eq(#result.blocks, 1)
  local block = result.blocks[1]
  eq(block.lines, { long, "", "y" })
  eq({ block.first, block.last }, { 2, #result.lines - 1 })
  eq(render({ "    a", "    \tb" }).blocks[1].lines, { "a", "\tb" })
end

T["code indented past the box starts with its text, not with an empty line"] = function()
  local indented = (" "):rep(12) .. "x"
  eq(code_lines(indented, 16), { "x" })
  eq(render({ "```", indented, "```" }, 16).blocks[1].lines, { indented })
end

T["a tab that also indents the list or quote of the code keeps its other columns"] = function()
  local function code(source)
    return render(source).blocks[1].lines
  end
  eq(code({ "- a", "", "  ```", "\tx", "\t\ty", "  ```" }), { "  x", "  \ty" })
  eq(code({ "> ```", ">\tx", "> ```" }), { "  x" })
  eq(code({ "- a", "", "\t\tx", "\t\ty" }), { "  x", "  y" })
  eq(code({ ">\t\tx" }), { "  x" })
  eq(code({ "> - ```", ">   >>> a", ">   >b", ">   ```" }), { ">>> a", ">b" })
  eq(code({ "> > ```", ">>  x", "> > ```" }), { " x" })
  eq(code({ "-     x", "      y" }), { "x", "y" })
  eq(code({ "- > ```", "  >   x", "  > ```" }), { "  x" })
end

T["a fence not closed yet keeps the blank lines at its end"] = function()
  eq(render({ "```", "a", "", "" }).blocks[1].lines, { "a", "", "" })
  eq(render({ "> ```", "> a", ">", "", "text" }).blocks[1].lines, { "a", "" })
end

T["a very narrow code box stays aligned with double-width characters"] = function()
  eq(screen({ "```lua", "漢字a", "```" }, 8), {
    "╭─ lua ╮",
    "│ 漢字 │",
    "│ ↪ a  │",
    "╰──────╯",
  })
end

T["code parsed once keeps its colors and new code gets its own"] = function()
  local source = { "```lua", "local x", "```" }
  eq(syntax(source), syntax(source))
  eq(syntax({ "```lua", "return x", "```" })["@keyword.return.lua"], { "return" })
  eq(syntax({ "```vim", "local x", "```" })["@keyword.lua"], nil)
end

T["a very long line of code with tabs renders quickly"] = function()
  local source = { "```lua", "local t = {" .. ("\t1, 'a',"):rep(2000) .. "}", "```" }
  local start = vim.uv.hrtime()
  local found = syntax(source, 80)
  -- far above what it takes, so that a slow machine does not fail
  eq((vim.uv.hrtime() - start) / 1e6 < 1000, true)
  eq(#found["@number.lua"], 2000)
end

return T
