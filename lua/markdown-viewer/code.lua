--- Code blocks: the box they are drawn in and the syntax colors of the code.
local wrap = require("markdown-viewer.wrap")

local M = {}

local BORDER = "MarkdownViewerBorder"
--- Columns the sides of the box take: a bar and a space on each.
local SIDES = 4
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

--- What the highlight queries capture in each line of the code.
---@param lines string[]
---@param lang string
---@return MarkdownViewer.Color[][]
local function capture(lines, lang)
  ---@type MarkdownViewer.Color[][]
  local colors = {}
  for index = 1, #lines do
    colors[index] = {}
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
            if line:find("\t", 1, true) then
              start_col = #wrap.expand_tabs(line:sub(1, start_col))
              end_col = #wrap.expand_tabs(line:sub(1, end_col))
            end
            table.insert(colors[row + 1], {
              start_col = start_col,
              end_col = end_col,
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
    return lang and capture(code.lines, lang)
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

--- Writes a line of code, in as many lines of the box as it takes.
---@param page MarkdownViewer.Page
---@param line string
---@param colors MarkdownViewer.Color[] of the line
---@param row integer Source row, 0-based
---@param inner integer columns inside the box
local function draw_line(page, line, colors, row, inner)
  -- continuation lines repeat the indent and add two columns, up to half of the box
  local indent = math.min(#line:match("^ *") + 2, math.floor(inner / 2))
  local mark = (" "):rep(indent) .. MARK
  local mark_width = vim.api.nvim_strwidth(mark)
  local segments = wrap.code(line, inner, math.max(inner - mark_width, 1))

  for index, segment in ipairs(segments) do
    local text = line:sub(segment.from + 1, segment.to)
    local before, used = { { "│ ", BORDER } }, vim.api.nvim_strwidth(text)
    if index > 1 then
      table.insert(before, { mark, "MarkdownViewerCodeInfo" })
      used = used + mark_width
    end
    for _, color in ipairs(colors) do
      local start_col = math.max(color.start_col, segment.from)
      local end_col = math.min(color.end_col, segment.to)
      if start_col < end_col then
        page:highlight(
          start_col - segment.from,
          end_col - segment.from,
          color.group,
          color.priority
        )
      end
    end
    page:emit(text, row, before, { { (" "):rep(inner - used) .. " │", BORDER } })
  end
end

--- Writes `code` in a box as wide as the space left. The box is all virtual text.
---@param page MarkdownViewer.Page
---@param code MarkdownViewer.Code
---@param languages MarkdownViewer.Languages filled in as the Rendering goes
function M.draw(page, code, languages)
  local width = page:width()
  local inner = math.max(width - SIDES, 1)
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
