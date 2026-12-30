--- Inline syntax: turns the text of a block into what the reader sees.
local links = require("markdown-viewer.links")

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
---@field url? string destination, when it is a link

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

--- Text of a destination as it is meant: without "<>", escapes or references.
---@param value string
local function unescape(value)
  value = value:match("^<(.*)>$") or value
  return (
    value:gsub("\\(%p)", "%1"):gsub("&#?%w+;", function(reference)
      if reference:sub(2, 2) == "#" then
        return REPLACEMENTS.numeric_character_reference(reference)
      end
      return require("markdown-viewer.entities")[reference:sub(2, -2)]
    end)
  )
end

M.unescape = unescape

---@class MarkdownViewer.Found what the walk over the inline tree collects
---@field edits MarkdownViewer.Edit[]
---@field spans MarkdownViewer.Span[]
---@field literal { start_col: integer, end_col: integer }[] ranges where no bare URL is looked for
---@field definitions table<string, string> destination of each reference label

---@param node TSNode
---@param kind string
---@return TSNode?
local function child_of(node, kind)
  for child in node:iter_children() do
    if child:type() == kind then
      return child
    end
  end
end

--- Where a link node leads; `nil` when it is not a link after all.
---@param node TSNode
---@param text string
---@param definitions table<string, string>
---@return string? url
local function destination_of(node, text, definitions)
  local function inner(child)
    local start_col, end_col = byte_range(child)
    return text:sub(start_col + 1, end_col)
  end

  if node:type() == "inline_link" then
    local destination = child_of(node, "link_destination")
    return destination and unescape(inner(destination)) or ""
  end
  local label = child_of(node, "link_label")
  if label then
    return definitions[links.label(inner(label):sub(2, -2))]
  end
  local content = child_of(node, "link_text")
  return content and definitions[links.label(inner(content))]
end

local LINKS = {
  inline_link = true,
  full_reference_link = true,
  collapsed_reference_link = true,
  shortcut_link = true,
}

--- What goes before the address of each kind of link between "<>".
local AUTOLINKS = { uri_autolink = "", email_autolink = "mailto:" }

---@param node TSNode
---@param text string
---@param found MarkdownViewer.Found
local function visit(node, text, found)
  local edits, spans = found.edits, found.spans

  local function hide(start_col, end_col)
    edits[#edits + 1] = { start_col = start_col, end_col = end_col, value = "" }
  end

  local function add_link(start_col, end_col, url)
    spans[#spans + 1] =
      { start_col = start_col, end_col = end_col, group = "MarkdownViewerLink", url = url }
  end

  for child in node:iter_children() do
    local kind = child:type()
    local start_col, end_col = byte_range(child)
    local url = LINKS[kind] and destination_of(child, text, found.definitions)
    if VERBATIM[kind] or kind == "code_span" or kind == "image" or url then
      found.literal[#found.literal + 1] = { start_col = start_col, end_col = end_col }
    end

    if HIDDEN[kind] then
      hide(start_col, end_col)
    elseif url then
      -- only the text of the link stays
      local content = child_of(child, "link_text")
      if content then
        local first, last = byte_range(content)
        hide(start_col, first)
        hide(last, end_col)
        add_link(first, last, url)
        visit(content, text, found)
      else
        hide(start_col, end_col)
      end
    elseif AUTOLINKS[kind] then
      hide(start_col, start_col + 1)
      hide(end_col - 1, end_col)
      add_link(start_col + 1, end_col - 1, AUTOLINKS[kind] .. text:sub(start_col + 2, end_col - 1))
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
        visit(child, text, found)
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
    return {
      start_col = move(span.start_col),
      end_col = move(span.end_col),
      group = span.group,
      url = span.url,
    }
  end, spans)
  return table.concat(pieces), moved
end

--- Makes links of the bare URLs, which keep their characters as they are.
---@param text string
---@param found MarkdownViewer.Found
local function add_bare_urls(text, found)
  local function overlaps(url)
    for _, range in ipairs(found.literal) do
      if url.start_col < range.end_col and range.start_col < url.end_col then
        return true
      end
    end
    return false
  end

  for _, url in ipairs(links.find_urls(text)) do
    if not overlaps(url) then
      local function outside(range)
        return range.start_col < url.start_col or range.end_col > url.end_col
      end
      -- `__init__` in an address is not emphasis
      found.edits = vim.tbl_filter(outside, found.edits)
      found.spans = vim.tbl_filter(outside, found.spans)
      table.insert(found.spans, {
        start_col = url.start_col,
        end_col = url.end_col,
        group = "MarkdownViewerLink",
        url = text:sub(url.start_col + 1, url.end_col),
      })
    end
  end
end

--- Whether there may be something to remove or highlight. Parsing costs time on every change.
---@param text string
local function has_syntax(text)
  return text:find("[*_~`\\&<%[]")
    or text:find("  \n", 1, true)
    or text:find("://", 1, true)
    or text:find("[Ww][Ww][Ww]%.")
end

--- Removes the inline syntax from the text of a block, whose lines are joined with "\n".
--- The result keeps those line ends, and has "\r\n" where the line break is a forced one.
---@param text string
---@param definitions? table<string, string> destination of each reference label
---@return string visible
---@return MarkdownViewer.Span[] spans of `visible`
function M.format(text, definitions)
  if not has_syntax(text) then
    return text, {}
  end
  local root = vim.treesitter.get_string_parser(text, "markdown_inline"):parse()[1]:root()
  ---@type MarkdownViewer.Found
  local found = { edits = {}, spans = {}, literal = {}, definitions = definitions or {} }
  visit(root, text, found)
  add_bare_urls(text, found)
  return apply(text, found.edits, found.spans)
end

return M
