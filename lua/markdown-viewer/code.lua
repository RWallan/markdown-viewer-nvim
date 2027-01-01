--- Code blocks: the box they are drawn in and the syntax colors of the code.
local wrap = require("markdown-viewer.wrap")

local M = {}

local BORDER = "MarkdownViewerBorder"
--- Columns the sides of the box take: a bar and a space on each.
local SIDES = 4
--- Columns a box always has inside: the mark and a double-width character.
local MIN_INNER = 4
--- Bytes of code whose colors are kept before starting over.
local CACHE_BYTES = 1000000
--- Starts a line that goes on from the one above.
local MARK = "↪ "

---@class MarkdownViewer.Code a code block of the Source
---@field label string language on the fence, empty without one
---@field lines string[] the code as in the Source, without fences and indentation
---@field row integer Source row the block starts at, 0-based
---@field code_row integer Source row of the first line of code
---@field last_row integer Source row the block ends at

--- Captures that mark something other than a color.
local NOT_COLORS = { spell = true, nospell = true, conceal = true }

---@class MarkdownViewer.Color a syntax highlight of a line of code, in bytes
---@field start_col integer
---@field end_col integer
---@field group string
---@field priority integer of the extmark

--- Goes past the markers of `quotes` quotes at the start of a line.
---@param line string
---@param quotes integer
---@return integer byte bytes taken
---@return integer col column reached
---@return integer content column where what is inside the quotes starts
local function past_quotes(line, quotes)
  local byte, col, content = 0, 0, 0
  for _ = 1, quotes do
    -- blanks, and the list markers that may be before a quote on its first line
    local before = line:match("^[ \t%d.)*+-]*", byte + 1)
    if line:sub(byte + #before + 1, byte + #before + 1) ~= ">" then
      break
    end
    for char in before:gmatch(".") do
      col = wrap.advance(col, char)
    end
    byte, col = byte + #before + 1, col + 1
    content = col
    -- one column of blank goes with the marker, even if it is only a part of a tab
    local after = line:sub(byte + 1, byte + 1)
    if after == " " or after == "\t" then
      byte, col, content = byte + 1, wrap.advance(col, after), col + 1
    end
  end
  return byte, col, content
end

--- Columns from what is inside the quotes of a line to its byte `to`.
---@param line string
---@param quotes integer
---@param to integer byte, 0-based
---@return integer
function M.column(line, quotes, to)
  local byte, col, content = past_quotes(line, quotes)
  for char in line:sub(byte + 1, to):gmatch(".") do
    col = wrap.advance(col, char)
  end
  return col - content
end

--- A Source line of code without what is around it: the quote markers and `indent` columns of
--- blank after them. A tab that goes past those columns leaves spaces for the rest of it.
---@param line string
---@param quotes integer
---@param indent integer
---@param marker? integer bytes that are taken even if not blank, as a list marker
---@return string
function M.dedent(line, quotes, indent, marker)
  local byte, col, content = past_quotes(line, quotes)
  local target = content + indent
  while col < target and byte < #line do
    local char = line:sub(byte + 1, byte + 1)
    if byte >= (marker or 0) and not char:match("[ \t]") then
      break
    end
    byte, col = byte + 1, wrap.advance(col, char)
  end
  return (" "):rep(col - target) .. line:sub(byte + 1)
end

---@alias MarkdownViewer.Languages table<string, string|false> parser of each fence label, if any

--- The language of an installed parser for what a fence names, be it a language or a file
--- extension.
---@param label string
---@return string?
local function language_of(label)
  local names = { label }
  if label:match("^[%w_+#-]+$") then
    names[2] = vim.filetype.match({ filename = "code." .. label })
  end
  for _, name in ipairs(names) do
    local lang = vim.treesitter.language.get_lang(name:lower())
    -- `add` refuses names that could lead to a file outside of the parser directories
    if lang and vim.treesitter.language.add(lang) then
      return lang
    end
  end
end

--- Where each byte of a line is once its tabs are expanded.
---@param line string
---@return table<integer, integer> by byte, 0-based, the end of the line included
local function expanded_columns(line)
  local _, sizes = wrap.expand_tabs(line)
  local columns, added, tab = {}, 0, 0
  for col = 0, #line do
    columns[col] = col + added
    if line:sub(col + 1, col + 1) == "\t" then
      tab = tab + 1
      added = added + sizes[tab] - 1
    end
  end
  return columns
end

--- What the highlight queries capture in each line of the code.
---@param lines string[]
---@param lang string
---@return MarkdownViewer.Color[][]
local function capture(lines, lang)
  ---@type MarkdownViewer.Color[][]
  local colors = {}
  local columns = {}
  for index, line in ipairs(lines) do
    colors[index], columns[index] = {}, expanded_columns(line)
  end
  local text = table.concat(lines, "\n")
  local parser = vim.treesitter.get_string_parser(text, lang)
  parser:parse(true)
  parser:for_each_tree(function(tree, language_tree)
    local query = vim.treesitter.query.get(language_tree:lang(), "highlights")
    if not query then
      return
    end
    for id, node, metadata in query:iter_captures(tree:root(), text) do
      local name = query.captures[id]
      if not (NOT_COLORS[name] or vim.startswith(name, "_")) then
        local priority = tonumber(metadata.priority or (metadata[id] and metadata[id].priority))
        local first_row, first_col, last_row, last_col = node:range()
        for row = first_row, math.min(last_row, #lines - 1) do
          local line = lines[row + 1]
          local start_col = row == first_row and first_col or 0
          local end_col = row == last_row and last_col or #line
          if start_col < end_col then
            -- the columns are of the line as drawn, with its tabs expanded
            table.insert(colors[row + 1], {
              start_col = columns[row + 1][start_col],
              end_col = columns[row + 1][end_col],
              group = "@" .. name .. "." .. language_tree:lang(),
              -- over the other highlights of the line, keeping the order among captures
              priority = vim.hl.priorities.user + (priority or 100) - 100,
            })
          end
        end
      end
    end
  end)
  return colors
end

--- Colors of code already parsed, so that typing elsewhere does not parse it again.
---@type table<string, MarkdownViewer.Color[][]> by language and code
local parsed, parsed_bytes = {}, 0

--- `capture`, once for the same code.
---@param lines string[]
---@param lang string
---@return MarkdownViewer.Color[][]
local function capture_once(lines, lang)
  local key = lang .. "\n" .. table.concat(lines, "\n")
  if not parsed[key] then
    local colors = capture(lines, lang)
    if parsed_bytes > CACHE_BYTES then
      parsed, parsed_bytes = {}, 0
    end
    parsed[key], parsed_bytes = colors, parsed_bytes + #key
  end
  return parsed[key]
end

--- Syntax colors of each line of the code, none when there is no parser for its language.
---@param code MarkdownViewer.Code
---@param languages MarkdownViewer.Languages
---@return MarkdownViewer.Color[][]
local function syntax_colors(code, languages)
  -- an optional parser that fails to load or to run must not take the Preview with it
  local ok, colors = pcall(function()
    local lang = languages[code.label]
    if lang == nil then
      lang = language_of(code.label) or false
      languages[code.label] = lang
    end
    return lang and capture_once(code.lines, lang)
  end)
  return ok and colors or {}
end

--- The top border, with the label in it.
---@param label string
---@param width integer of the box
local function top(label, width)
  -- the corners and one bar before the label
  local room = width - 3
  local title = label ~= "" and " " .. wrap.cut(label, math.max(room - 2, 1)) .. " " or ""
  return {
    { "╭─", BORDER },
    { title, "MarkdownViewerCodeInfo" },
    { ("─"):rep(room - vim.api.nvim_strwidth(title)) .. "╮", BORDER },
  }
end

--- The colors of each stretch of a wrapped line, relative to it and in the order they came.
---@param colors MarkdownViewer.Color[] of the whole line
---@param segments MarkdownViewer.Segment[]
---@return MarkdownViewer.Color[][]
local function split_colors(colors, segments)
  local split = {}
  for index = 1, #segments do
    split[index] = {}
  end
  for _, color in ipairs(colors) do
    -- binary search for the first stretch that ends after the color starts
    local low, high = 1, #segments
    while low < high do
      local middle = math.floor((low + high) / 2)
      if segments[middle].to > color.start_col then
        high = middle
      else
        low = middle + 1
      end
    end
    local index = low
    while segments[index] and segments[index].from < color.end_col do
      local segment = segments[index]
      local start_col = math.max(color.start_col, segment.from)
      local end_col = math.min(color.end_col, segment.to)
      if start_col < end_col then
        table.insert(split[index], {
          start_col = start_col - segment.from,
          end_col = end_col - segment.from,
          group = color.group,
          priority = color.priority,
        })
      end
      index = index + 1
    end
  end
  return split
end

--- Writes a line of code, in as many lines of the box as it takes.
---@param page MarkdownViewer.Page
---@param line string
---@param colors MarkdownViewer.Color[] of the line
---@param row integer Source row, 0-based
---@param inner integer columns inside the box
local function draw_line(page, line, colors, row, inner)
  -- continuation lines repeat the indent and add two columns, up to half of the box
  local indent = math.min(#line:match("^ *") + 2, math.floor(inner / 2), inner - MIN_INNER)
  local mark = (" "):rep(indent) .. MARK
  local mark_width = vim.api.nvim_strwidth(mark)
  local segments = wrap.code(line, inner, inner - mark_width)
  local split = split_colors(colors, segments)

  for index, segment in ipairs(segments) do
    local text = line:sub(segment.from + 1, segment.to)
    local before, used = { { "│ ", BORDER } }, vim.api.nvim_strwidth(text)
    if index > 1 then
      table.insert(before, { mark, "MarkdownViewerCodeInfo" })
      used = used + mark_width
    end
    for _, color in ipairs(split[index]) do
      page:highlight(color.start_col, color.end_col, color.group, color.priority)
    end
    page:emit(text, row, before, { { (" "):rep(inner - used) .. " │", BORDER } })
  end
end

--- Writes `code` in a box as wide as the space left. The box is all virtual text.
---@param page MarkdownViewer.Page
---@param code MarkdownViewer.Code
---@param languages MarkdownViewer.Languages filled in as the Rendering goes
function M.draw(page, code, languages)
  local inner = math.max(page:width() - SIDES, MIN_INNER)
  local width = inner + SIDES
  local first = #page.result.lines
  page:emit("", code.row, top(code.label, width))
  local colors = syntax_colors(code, languages)
  for index, line in ipairs(code.lines) do
    local row = code.code_row + index - 1
    draw_line(page, wrap.expand_tabs(line), colors[index] or {}, row, inner)
  end
  local bottom = "╰" .. ("─"):rep(width - 2) .. "╯"
  page:emit("", code.last_row, { { bottom, BORDER } })
  page:code_block(first, code.lines)
end

return M
