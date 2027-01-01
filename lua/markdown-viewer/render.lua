--- Rendering: turns the Source text into the Preview content.
--- It never touches windows or runs processes.
local code = require("markdown-viewer.code")
local inline = require("markdown-viewer.inline")
local links = require("markdown-viewer.links")
local pages = require("markdown-viewer.page")
local wrap = require("markdown-viewer.wrap")

local M = {}

local RULES = { "━", "─" }
--- Front matter, hidden from the reader.
local HIDDEN = { minus_metadata = true, plus_metadata = true }
--- Bullet of each list level; the last one goes on for the deeper ones.
local BULLETS = { "•", "◦", "▪" }
--- Children of a list item or quote that are syntax, not content.
local SYNTAX = {
  block_continuation = true,
  block_quote_marker = true,
  list_marker_minus = true,
  list_marker_plus = true,
  list_marker_star = true,
  list_marker_dot = true,
  list_marker_parenthesis = true,
  task_list_marker_checked = true,
  task_list_marker_unchecked = true,
}
local TASKS = {
  task_list_marker_checked = { box = "☑", group = "MarkdownViewerDone" },
  task_list_marker_unchecked = { box = "☐", group = "MarkdownViewerTodo" },
}

---@class MarkdownViewer.Context what the blocks are rendered with
---@field source string[] Source lines
---@field prefixes table<integer, integer> by Source row, the bytes taken by lists and quotes
---@field page MarkdownViewer.Page
---@field depth integer lists the block is in
---@field definitions table<string, string> destination of each reference label
---@field slugs table<string, true> anchors already taken
---@field languages MarkdownViewer.Languages

--- Blocks of a node, in order. Sections are traversed.
---@param node TSNode
---@param out TSNode[]
local function collect_blocks(node, out)
  for child in node:iter_children() do
    if child:type() == "section" then
      collect_blocks(child, out)
    elseif child:named() and not SYNTAX[child:type()] then
      out[#out + 1] = child
    end
  end
  return out
end

---@param node TSNode
---@return integer? level
local function heading_level(node)
  if node:type() == "atx_heading" then
    return tonumber(node:child(0):type():match("atx_h(%d)_marker"))
  end
  if node:type() == "setext_heading" then
    for child in node:iter_children() do
      local level = child:type():match("setext_h(%d)_underline")
      if level then
        return tonumber(level)
      end
    end
  end
end

--- The part of a Source line that is inside its lists and quotes.
---@param context MarkdownViewer.Context
---@param row integer 0-based
---@param col? integer byte where it starts, when known
local function stripped(context, row, col)
  return context.source[row + 1]:sub((col or context.prefixes[row] or 0) + 1)
end

--- Source rows (0-based, inclusive) taken by a block, without trailing blank ones. The first
--- one stays: an empty quote is still a quote.
---@param context MarkdownViewer.Context
---@param node TSNode
local function row_range(context, node)
  local first, _, last, last_col = node:range()
  if last_col <= (context.prefixes[last] or 0) then
    last = last - 1
  end
  last = math.min(last, #context.source - 1)
  while last > first and not stripped(context, last):match("%S") do
    last = last - 1
  end
  return first, last
end

--- Source lines of a block, without what belongs to the lists and quotes around it.
---@param context MarkdownViewer.Context
---@param node TSNode
---@return string[] lines
---@return integer row Source row of the first one, 0-based
local function node_lines(context, node)
  local first, last = row_range(context, node)
  local _, col = node:start()
  local lines = {}
  for row = first, last do
    lines[#lines + 1] = stripped(context, row, row == first and col or nil)
  end
  return lines, first
end

--- Running text starting at Source row `row`, formatted and wrapped to the width left.
---@param context MarkdownViewer.Context
---@param visible string as `inline.format` returns it
---@param spans MarkdownViewer.Span[]
---@param row integer
---@param group? string of the whole text
local function emit_formatted(context, visible, spans, row, group)
  local page = context.page
  spans = vim.list_slice(spans)
  table.sort(spans, function(left, right)
    return left.start_col < right.start_col
  end)
  if group then
    -- first, so that the inline groups apply over it
    table.insert(spans, 1, { start_col = 0, end_col = #visible, group = group })
  end

  --- Highlights what the next line has of `span`.
  ---@param pieces MarkdownViewer.Piece[]
  ---@param span MarkdownViewer.Span
  local function highlight(pieces, span)
    local start_col, end_col
    for _, piece in ipairs(pieces) do
      local first, last = math.max(span.start_col, piece.from), math.min(span.end_col, piece.to)
      if first < last then
        start_col = start_col or piece.col + first - piece.from
        end_col = piece.col + last - piece.from
      end
    end
    if start_col then
      page:highlight(start_col, end_col, span.group)
      if span.url then
        page:link(start_col, end_col, span.url)
      end
    end
  end

  -- the spans reaching the current line: the others are over or still to come
  local open, following = {}, 1
  for _, line in ipairs(wrap.words(visible, page:width())) do
    local first, last = line.pieces[1], line.pieces[#line.pieces]
    if first then
      while spans[following] and spans[following].start_col < last.to do
        open[#open + 1] = spans[following]
        following = following + 1
      end
      open = vim.tbl_filter(function(span)
        return span.end_col > first.from
      end, open)
      for _, span in ipairs(open) do
        highlight(line.pieces, span)
      end
    end
    page:emit(line.text, row + line.row)
  end
end

---@param context MarkdownViewer.Context
---@param content string[]
---@param row integer
local function emit_text(context, content, row)
  local visible, spans = inline.format(table.concat(content, "\n"), context.definitions)
  emit_formatted(context, visible, spans, row)
end

--- What a heading shows, without the HTML tags, which its anchor leaves out.
---@param visible string
---@param spans MarkdownViewer.Span[]
local function anchor_text(visible, spans)
  local tags = vim.tbl_filter(function(span)
    return span.group == "MarkdownViewerHtml"
  end, spans)
  table.sort(tags, function(left, right)
    return left.start_col > right.start_col
  end)
  for _, tag in ipairs(tags) do
    visible = visible:sub(1, tag.start_col) .. visible:sub(tag.end_col + 1)
  end
  return (visible:gsub("\r?\n", " "))
end

--- Footnotes look like reference definitions, but show as the text they are.
---@param context MarkdownViewer.Context
---@param node TSNode
local function is_hidden(context, node)
  if node:type() == "link_reference_definition" then
    local row, col = node:start()
    return not stripped(context, row, col):match("^%s*%[%^")
  end
  return HIDDEN[node:type()]
end

--- Content without formatting of its own: the lines as they are.
---@param context MarkdownViewer.Context
---@param lines string[]
---@param row integer Source row of the first one, 0-based
---@param group? string
local function emit_plain(context, lines, row, group)
  local page = context.page
  for index, source_line in ipairs(lines) do
    for _, line in ipairs(wrap.preserve(source_line, page:width())) do
      if group then
        page:highlight(0, #line, group)
      end
      page:emit(line, row + index - 1)
    end
  end
end

local emit_block

--- Blocks inside a list item or a quote.
---@param context MarkdownViewer.Context
---@param node TSNode
---@param tight boolean whether no blank line goes between them
local function emit_children(context, node, tight)
  local written = #context.page.result.lines
  for _, child in ipairs(collect_blocks(node, {})) do
    local first, last = row_range(context, child)
    if last >= first and not is_hidden(context, child) then
      if #context.page.result.lines > written and not tight then
        context.page:separate(first, heading_level(child))
      end
      emit_block(context, child)
    end
  end
  -- an empty item or quote still shows up
  if #context.page.result.lines == written then
    context.page:emit("", (node:range()))
  end
end

--- A list is loose, and spaced out, when a blank line parts its items or what is in one.
---@param context MarkdownViewer.Context
---@param items TSNode[]
local function is_loose(context, items)
  local function parted(nodes)
    local previous
    for _, node in ipairs(nodes) do
      local first, last = row_range(context, node)
      if previous and first > previous + 1 then
        return true
      end
      previous = last
    end
    return false
  end

  if parted(items) then
    return true
  end
  for _, item in ipairs(items) do
    if parted(collect_blocks(item, {})) then
      return true
    end
  end
  return false
end

--- The markers of the items of a list: bullets of its level, or numbers aligned to the right.
---@param context MarkdownViewer.Context
---@param items TSNode[]
---@return MarkdownViewer.Marker[]
local function markers_of(context, items)
  local first = assert(items[1]:child(0))
  local ordered = first:type() == "list_marker_dot" or first:type() == "list_marker_parenthesis"
  local start = 0
  if ordered then
    local row, col = first:start()
    start = assert(tonumber(context.source[row + 1]:match("%d+", col + 1)))
  end
  local digits = #tostring(start + #items - 1)
  local bullet = BULLETS[math.min(context.depth + 1, #BULLETS)]

  local markers = {}
  for index, item in ipairs(items) do
    local marker = { text = "", highlights = {} }
    local function add(text, group)
      local col = #marker.text
      table.insert(marker.highlights, { start_col = col, end_col = col + #text, group = group })
      marker.text = marker.text .. text .. " "
    end

    local second = item:child(1)
    local task = second and TASKS[second:type()]
    if ordered then
      local number = tostring(start + index - 1)
      marker.text = (" "):rep(digits - #number)
      add(number .. ".", "MarkdownViewerBullet")
    end
    if task then
      add(task.box, task.group)
    elseif not ordered then
      add(bullet, "MarkdownViewerBullet")
    end
    markers[index] = marker
  end
  return markers
end

--- What is around the lines of a code block: the quotes, and the columns that the list item
--- takes inside the innermost one.
---@param context MarkdownViewer.Context
---@param node TSNode
---@return integer quotes
---@return integer columns
local function around_code(context, node)
  local quotes, item = 0, nil
  local parent = node:parent()
  while parent do
    if parent:type() == "block_quote" then
      quotes = quotes + 1
    elseif parent:type() == "list_item" and quotes == 0 then
      item = item or parent
    end
    parent = parent:parent()
  end
  if not item then
    return quotes, 0
  end
  local row, _, _, marker_end = assert(item:child(0)):range()
  return quotes, code.column(context.source[row + 1], quotes, marker_end)
end

---@param context MarkdownViewer.Context
---@param node TSNode
local function emit_fenced_code(context, node)
  local first, last = row_range(context, node)
  local _, col = node:start()
  local quotes = around_code(context, node)
  -- an indented fence takes as much indentation out of the code
  local opening = context.source[first + 1]
  local indent = code.column(opening, quotes, opening:find("[^ \t]", col + 1) - 1)
  local label, closing = "", nil
  for child in node:iter_children() do
    if child:type() == "info_string" then
      local language = child:named_child(0)
      if language then
        local row, from, _, to = language:range()
        label = context.source[row + 1]:sub(from + 1, to)
      end
    elseif child:type() == "fenced_code_block_delimiter" and child:start() > first then
      closing = child:start()
    end
  end

  if not closing then
    -- the blank lines at the end are code too
    local end_row, end_col = node:end_()
    if end_col <= (context.prefixes[end_row] or 0) then
      end_row = end_row - 1
    end
    last = math.min(end_row, #context.source - 1)
  end

  local lines = {}
  for row = first + 1, closing and closing - 1 or last do
    lines[#lines + 1] = code.dedent(context.source[row + 1], quotes, indent)
  end
  code.draw(context.page, {
    label = label,
    lines = lines,
    row = first,
    code_row = first + 1,
    last_row = closing or last,
  }, context.languages)
end

---@param context MarkdownViewer.Context
---@param node TSNode
local function emit_indented_code(context, node)
  local first, last = row_range(context, node)
  local _, col = node:start()
  local quotes, columns = around_code(context, node)
  local lines = {}
  for row = first, last do
    -- four columns make it a code block; its first line may have a list marker before it
    local marker = row == first and col or 0
    lines[#lines + 1] = code.dedent(context.source[row + 1], quotes, columns + 4, marker)
  end
  code.draw(context.page, {
    label = "",
    lines = lines,
    row = first,
    code_row = first,
    last_row = last,
  }, context.languages)
end

---@type table<string, fun(context: MarkdownViewer.Context, node: TSNode)>
local BLOCKS = {
  fenced_code_block = emit_fenced_code,
  indented_code_block = emit_indented_code,
  paragraph = function(context, node)
    local lines, row = node_lines(context, node)
    emit_text(context, lines, row)
  end,
  thematic_break = function(context, node)
    local rule = ("─"):rep(context.page:width())
    context.page:emit("", (node:range()), { { rule, "MarkdownViewerRule" } })
  end,
  html_block = function(context, node)
    local lines, row = node_lines(context, node)
    emit_plain(context, lines, row, "MarkdownViewerHtml")
  end,
  block_quote = function(context, node)
    context.page:push_quote()
    emit_children(context, node, false)
    context.page:pop()
  end,
  list = function(context, node)
    local items = collect_blocks(node, {})
    local tight = not is_loose(context, items)
    local markers = markers_of(context, items)
    context.depth = context.depth + 1
    for index, item in ipairs(items) do
      if index > 1 and not tight then
        context.page:separate((item:range()))
      end
      context.page:push_item(markers[index])
      emit_children(context, item, tight)
      context.page:pop()
    end
    context.depth = context.depth - 1
  end,
}

---@param context MarkdownViewer.Context
---@param node TSNode
local function emit_heading(context, node)
  local level = assert(heading_level(node))
  local group = "MarkdownViewerH" .. level
  local first = node:range()
  local content = node:field("heading_content")[1]
  local lines, row = {}, first
  if content then
    lines, row = node_lines(context, content)
  end
  if node:type() == "atx_heading" and lines[1] then
    -- closing sequence: `## Title ##`
    lines = { (vim.trim(lines[1]):gsub("^#+$", ""):gsub("%s+#+$", "")) }
  end
  local visible, spans = inline.format(table.concat(lines, "\n"), context.definitions)
  context.page:heading(links.unique(links.slug(anchor_text(visible, spans)), context.slugs))
  emit_formatted(context, visible, spans, row, group)
  if RULES[level] then
    local rule = RULES[level]:rep(context.page:width())
    context.page:emit("", first, { { rule, group .. "Rule" } })
  end
end

BLOCKS.atx_heading, BLOCKS.setext_heading = emit_heading, emit_heading

---@param context MarkdownViewer.Context
---@param node TSNode
function emit_block(context, node)
  local render_block = BLOCKS[node:type()]
  if render_block then
    render_block(context, node)
  else
    local lines, row = node_lines(context, node)
    emit_plain(context, lines, row)
  end
end

--- By Source row, the bytes that lists and quotes take at the start of the line.
---@param root TSNode
---@param text string
---@return table<integer, integer>
local function find_prefixes(root, text)
  local query =
    vim.treesitter.query.parse("markdown", "[(block_continuation) (block_quote_marker)] @prefix")
  local prefixes = {}
  for _, node in query:iter_captures(root, text) do
    local _, _, row, col = node:range()
    prefixes[row] = math.max(prefixes[row] or 0, col)
  end
  return prefixes
end

--- Fills in the destination of each reference label defined anywhere in the Source.
---@param context MarkdownViewer.Context
---@param root TSNode
---@param text string
local function find_definitions(context, root, text)
  local query = vim.treesitter.query.parse(
    "markdown",
    "(link_reference_definition (link_label) @label (link_destination) @destination)"
  )
  for _, match in query:iter_matches(root, text) do
    local found = {}
    for id, nodes in pairs(match) do
      found[query.captures[id]] = vim.treesitter.get_node_text(nodes[1], text)
    end
    local label = links.label(found.label:sub(2, -2))
    -- the first definition of a label wins
    if not vim.startswith(label, "^") then
      context.definitions[label] = context.definitions[label] or inline.unescape(found.destination)
    end
  end
end

---@param source string[] Source lines
---@param width integer width available in the Preview, margin included
---@return MarkdownViewer.Rendering
function M.render(source, width)
  -- the parser needs the final newline to recognize blocks on the last line
  local text = table.concat(source, "\n") .. "\n"
  local root = vim.treesitter.get_string_parser(text, "markdown"):parse()[1]:root()
  local page = pages.new(width)
  ---@type MarkdownViewer.Context
  local context = {
    source = source,
    prefixes = find_prefixes(root, text),
    page = page,
    depth = 0,
    definitions = {},
    slugs = {},
    languages = {},
  }
  find_definitions(context, root, text)

  local next_row = 0

  --- Lines the parser put in no block still show up: nothing gets lost.
  local function emit_uncovered(stop)
    for row = next_row, stop - 1 do
      if stripped(context, row):match("%S") then
        page:separate(row)
        emit_plain(context, { source[row + 1] }, row)
      end
    end
  end

  for _, node in ipairs(collect_blocks(root, {})) do
    local first, last = row_range(context, node)
    first = math.max(first, next_row)
    if is_hidden(context, node) then
      next_row = last + 1
    elseif last >= first then
      emit_uncovered(first)
      page:separate(first, heading_level(node))
      emit_block(context, node)
      next_row = last + 1
    end
  end
  emit_uncovered(#source)

  return page.result
end

return M
