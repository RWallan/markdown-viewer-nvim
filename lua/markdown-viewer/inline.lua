--- Inline syntax: turns the text of a block into what the reader sees.
local M = {}

local STYLES = {
  emphasis = "MarkdownViewerItalic",
  strong_emphasis = "MarkdownViewerBold",
  strikethrough = "MarkdownViewerStrikethrough",
  code_span = "MarkdownViewerCode",
  html_tag = "MarkdownViewerHtml",
}

local HIDDEN = { emphasis_delimiter = true, code_span_delimiter = true }

---@class MarkdownViewer.Span
---@field start_col integer byte offset in the text, 0-based
---@field end_col integer exclusive
---@field group string

---@class MarkdownViewer.Edit what replaces a range of the text
---@field start_col integer
---@field end_col integer
---@field value string

---@param node TSNode
---@return integer start_col
---@return integer end_col
local function byte_range(node)
  local _, _, start_col = node:start()
  local _, _, end_col = node:end_()
  return start_col, end_col
end

--- A code span loses one space on each side, if it has both and is not all spaces.
---@param node TSNode
---@param text string
---@param edits MarkdownViewer.Edit[]
local function strip_code(node, text, edits)
  local open, close = node:child(0), node:child(node:child_count() - 1)
  local _, first = byte_range(assert(open))
  local last = byte_range(assert(close))
  local body = text:sub(first + 1, last)
  if body:match("^ .* $") and body:match("[^ ]") then
    edits[#edits + 1] = { start_col = first, end_col = first + 1, value = "" }
    edits[#edits + 1] = { start_col = last - 1, end_col = last, value = "" }
  end
end

--- The character a numeric reference stands for. Invalid ones become U+FFFD.
---@param code integer
local function character(code)
  if code == 0 or code > 0x10FFFF or (code >= 0xD800 and code <= 0xDFFF) then
    code = 0xFFFD
  end
  return vim.fn.nr2char(code, true)
end

--- What each node is replaced with; `nil` keeps it as it is.
---@type table<string, fun(node_text: string): string?>
local REPLACEMENTS = {
  backslash_escape = function(node_text)
    return node_text:sub(2)
  end,
  entity_reference = function(node_text)
    return require("markdown-viewer.entities")[node_text:sub(2, -2)]
  end,
  numeric_character_reference = function(node_text)
    local hex = node_text:match("^&#[xX](%x+);$")
    return character(tonumber(hex or node_text:match("%d+"), hex and 16 or 10))
  end,
  -- "\r" is the forced break of `wrap.words`; the "\n" keeps the count of Source lines
  hard_line_break = function()
    return "\r\n"
  end,
}

--- Nodes whose content is not inline Markdown.
local VERBATIM = {
  html_tag = true,
  uri_autolink = true,
  email_autolink = true,
  latex_block = true,
}

---@param node TSNode
---@param text string
---@param edits MarkdownViewer.Edit[]
---@param spans MarkdownViewer.Span[]
local function visit(node, text, edits, spans)
  for child in node:iter_children() do
    local kind = child:type()
    local start_col, end_col = byte_range(child)
    if HIDDEN[kind] then
      edits[#edits + 1] = { start_col = start_col, end_col = end_col, value = "" }
    elseif REPLACEMENTS[kind] then
      local value = REPLACEMENTS[kind](text:sub(start_col + 1, end_col))
      if value then
        -- a reference must not add line ends nor control characters
        if kind ~= "hard_line_break" then
          value = value:gsub("[%z\1-\31\127]", " ")
        end
        edits[#edits + 1] = { start_col = start_col, end_col = end_col, value = value }
      end
    elseif child:named() then
      -- `~~a~~` comes as a strikethrough inside another
      if STYLES[kind] and kind ~= node:type() then
        spans[#spans + 1] = { start_col = start_col, end_col = end_col, group = STYLES[kind] }
      end
      if kind == "code_span" then
        strip_code(child, text, edits)
      end
      if not VERBATIM[kind] then
        visit(child, text, edits, spans)
      end
    end
  end
end

--- Applies the edits and finds where the text of each span ended up.
---@param text string
---@param edits MarkdownViewer.Edit[] not overlapping
---@param spans MarkdownViewer.Span[]
---@return string
---@return MarkdownViewer.Span[] moved
local function apply(text, edits, spans)
  table.sort(edits, function(left, right)
    return left.start_col < right.start_col
  end)
  local pieces, done, length = {}, 0, 0
  ---@type integer[][] input offset where a kept run starts and ends, and its output offset
  local runs = {}

  local function keep(stop)
    runs[#runs + 1] = { done, stop, length }
    pieces[#pieces + 1] = text:sub(done + 1, stop)
    length = length + stop - done
  end

  for _, edit in ipairs(edits) do
    keep(edit.start_col)
    pieces[#pieces + 1] = edit.value
    length = length + #edit.value
    done = edit.end_col
  end
  keep(#text)

  --- Output offset of the input offset `col`; removed text counts as what comes after it.
  local function move(col)
    local low, high = 1, #runs
    while low < high do
      local middle = math.floor((low + high) / 2)
      if col <= runs[middle][2] then
        high = middle
      else
        low = middle + 1
      end
    end
    local first, _, at = unpack(runs[low])
    return at + math.max(col - first, 0)
  end

  local moved = vim.tbl_map(function(span)
    return { start_col = move(span.start_col), end_col = move(span.end_col), group = span.group }
  end, spans)
  return table.concat(pieces), moved
end

--- Removes the inline syntax from the text of a block, whose lines are joined with "\n".
--- The result keeps those line ends, and has "\r\n" where the line break is a forced one.
---@param text string
---@return string visible
---@return MarkdownViewer.Span[] spans of `visible`
function M.format(text)
  -- parsing costs time on every change: most text has nothing to remove or highlight
  if not (text:find("[*_~`\\&<]") or text:find("  \n", 1, true)) then
    return text, {}
  end
  local root = vim.treesitter.get_string_parser(text, "markdown_inline"):parse()[1]:root()
  ---@type MarkdownViewer.Edit[], MarkdownViewer.Span[]
  local edits, spans = {}, {}
  visit(root, text, edits, spans)
  return apply(text, edits, spans)
end

return M
