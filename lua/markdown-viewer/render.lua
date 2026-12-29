--- Rendering: turns the Source text into the Preview content.
--- It never touches windows or runs processes.
local inline = require("markdown-viewer.inline")
local wrap = require("markdown-viewer.wrap")

local M = {}

local MARGIN = 2
local RULES = { "━", "─" }
--- Front matter, hidden from the reader.
local HIDDEN = { minus_metadata = true, plus_metadata = true }

---@class MarkdownViewer.Highlight
---@field line integer Preview line, 0-based
---@field start_col integer in bytes
---@field end_col integer in bytes
---@field group string

---@class MarkdownViewer.VirtualText virtual text at the start of a line
---@field line integer Preview line, 0-based
---@field chunks string[][] text and highlight group pairs, as in `virt_text`

---@class MarkdownViewer.Rendering
---@field lines string[]
---@field highlights MarkdownViewer.Highlight[]
---@field virtual MarkdownViewer.VirtualText[]
---@field map integer[] for each Preview line, the Source line it came from (1-based)

--- Top-level blocks, in order. Sections are traversed.
---@param node TSNode
---@param out TSNode[]
local function collect_blocks(node, out)
  for child in node:iter_children() do
    if child:type() == "section" then
      collect_blocks(child, out)
    else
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

--- Source rows (0-based, inclusive) taken by a block, without trailing blank ones.
---@param node TSNode
---@param source string[]
local function row_range(node, source)
  local first, _, last, last_col = node:range()
  if last_col == 0 then
    last = last - 1
  end
  last = math.min(last, #source - 1)
  while last >= first and not source[last + 1]:match("%S") do
    last = last - 1
  end
  return first, last
end

--- Content lines of a heading and the Source row (0-based) of the first one.
---@param node TSNode
---@param text string
---@return string[] lines
---@return integer row
local function heading_content(node, text)
  local content = node:field("heading_content")[1]
  if not content then
    return {}, (node:range())
  end
  local value = vim.treesitter.get_node_text(content, text)
  if node:type() == "atx_heading" then
    -- closing sequence: `## Title ##`
    value = vim.trim(value):gsub("^#+$", ""):gsub("%s+#+$", "")
  end
  return vim.split(value, "\n", { plain = true, trimempty = true }), (content:range())
end

---@param source string[] Source lines
---@param width integer width available in the Preview, margin included
---@return MarkdownViewer.Rendering
function M.render(source, width)
  local content_width = math.max(width - 2 * MARGIN, 1)
  ---@type MarkdownViewer.Rendering
  local result = { lines = {}, highlights = {}, virtual = {}, map = {} }

  --- Appends a line; `row` is the Source row, 0-based.
  ---@param line string
  ---@param row integer
  ---@param decoration? string[] virtual text after the margin
  local function emit(line, row, decoration)
    local index = #result.lines
    result.lines[index + 1] = line
    result.map[index + 1] = row + 1
    if line ~= "" or decoration then
      local chunks = { { (" "):rep(MARGIN) } }
      chunks[#chunks + 1] = decoration
      result.virtual[#result.virtual + 1] = { line = index, chunks = chunks }
    end
  end

  local function separate(row, level)
    if #result.lines > 0 then
      emit("", row)
      if level and level <= 2 then
        emit("", row)
      end
    end
  end

  --- Highlights a range of the next line to be emitted.
  ---@param start_col integer
  ---@param end_col integer
  ---@param group string
  local function add_highlight(start_col, end_col, group)
    result.highlights[#result.highlights + 1] =
      { line = #result.lines, start_col = start_col, end_col = end_col, group = group }
  end

  --- Highlights what the next line to be emitted has of `span`.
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
      add_highlight(start_col, end_col, span.group)
    end
  end

  --- Running text starting at Source row `row`, formatted and wrapped to the content width.
  ---@param content string[]
  ---@param row integer
  ---@param group? string of the whole text
  local function emit_text(content, row, group)
    local visible, spans = inline.format(table.concat(content, "\n"))
    table.sort(spans, function(left, right)
      return left.start_col < right.start_col
    end)
    if group then
      -- first, so that the inline groups apply over it
      table.insert(spans, 1, { start_col = 0, end_col = #visible, group = group })
    end
    -- the spans reaching the current line: the others are over or still to come
    local open, following = {}, 1
    for _, line in ipairs(wrap.words(visible, content_width)) do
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
      emit(line.text, row + line.row)
    end
  end

  --- Content without formatting of its own: the Source lines as they are.
  ---@param first integer
  ---@param last integer
  ---@param group? string
  local function plain(first, last, group)
    for row = first, last do
      for _, line in ipairs(wrap.preserve(source[row + 1], content_width)) do
        if group then
          add_highlight(0, #line, group)
        end
        emit(line, row)
      end
    end
  end

  -- the parser needs the final newline to recognize blocks on the last line
  local text = table.concat(source, "\n") .. "\n"
  local root = vim.treesitter.get_string_parser(text, "markdown"):parse()[1]:root()

  local next_row = 0

  --- Lines the parser put in no block still show up: nothing gets lost.
  local function emit_uncovered(stop)
    for row = next_row, stop - 1 do
      if source[row + 1]:match("%S") then
        separate(row)
        plain(row, row)
      end
    end
  end

  for _, node in ipairs(collect_blocks(root, {})) do
    local first, last = row_range(node, source)
    first = math.max(first, next_row)
    if HIDDEN[node:type()] then
      next_row = last + 1
    elseif last >= first then
      emit_uncovered(first)
      local level = heading_level(node)
      separate(first, level)

      if level then
        local content, row = heading_content(node, text)
        emit_text(content, row, "MarkdownViewerH" .. level)
        if RULES[level] then
          local rule = RULES[level]:rep(content_width)
          emit("", first, { rule, "MarkdownViewerH" .. level .. "Rule" })
        end
      elseif node:type() == "paragraph" then
        emit_text({ unpack(source, first + 1, last + 1) }, first)
      elseif node:type() == "thematic_break" then
        emit("", first, { ("─"):rep(content_width), "MarkdownViewerRule" })
      elseif node:type() == "html_block" then
        plain(first, last, "MarkdownViewerHtml")
      else
        plain(first, last)
      end
      next_row = last + 1
    end
  end
  emit_uncovered(#source)

  return result
end

return M
