--- Text wrapping by display width, double-width characters included.
local M = {}

local width_of = vim.api.nvim_strwidth
local TABSTOP = 4

--- Splits `text` at the longest head that fits in `width`, with at least one character.
local function cut(text, width)
  local used, bytes = 0, 0
  for _, char in ipairs(vim.fn.split(text, "\\zs")) do
    local size = width_of(char)
    if used + size > width and bytes > 0 then
      break
    end
    used, bytes = used + size, bytes + #char
  end
  return text:sub(1, bytes), text:sub(bytes + 1)
end

---@class MarkdownViewer.Piece where a stretch of a wrapped line came from
---@field from integer first byte in the text, 0-based
---@field to integer exclusive
---@field col integer byte where it starts in the line

---@class MarkdownViewer.Line
---@field text string
---@field row integer line of the text it starts at, 0-based
---@field pieces MarkdownViewer.Piece[]

--- Joins the words with one space and wraps between them. A word longer than a line is split.
--- A "\r" forces a new line.
---@param text string
---@param width integer
---@return MarkdownViewer.Line[]
function M.words(text, width)
  local lines = {}
  ---@type MarkdownViewer.Line?
  local line

  local function push()
    lines[#lines + 1] = line
    line = nil
  end

  local function start(word, from, row)
    line = { text = word, row = row, pieces = { { from = from, to = from + #word, col = 0 } } }
  end

  local row, seen = 0, 1
  for at, word in text:gmatch("()(%S+)") do
    local from = assert(tonumber(at)) - 1
    for char in text:sub(seen, from):gmatch("[\r\n]") do
      if char == "\n" then
        row = row + 1
      elseif line then
        push()
      else
        lines[#lines + 1] = { text = "", row = row, pieces = {} }
      end
    end
    seen = from + 1
    if line and width_of(line.text) + 1 + width_of(word) <= width then
      line.pieces[#line.pieces + 1] = { from = from, to = from + #word, col = #line.text + 1 }
      line.text = line.text .. " " .. word
    else
      if line then
        push()
      end
      while width_of(word) > width do
        local head, tail = cut(word, width)
        if tail == "" then
          break
        end
        start(head, from, row)
        push()
        word, from = tail, from + #head
      end
      start(word, from, row)
    end
  end
  if line then
    push()
  end
  return lines
end

local function expand_tabs(line)
  local out = ""
  for index, piece in ipairs(vim.split(line, "\t", { plain = true })) do
    if index > 1 then
      out = out .. (" "):rep(TABSTOP - width_of(out) % TABSTOP)
    end
    out = out .. piece
  end
  return out
end

--- Wraps a line keeping its spaces, repeating the indent on continuation lines.
---@param line string
---@param width integer
---@return string[]
function M.preserve(line, width)
  local rest = expand_tabs(line)
  local indent = rest:match("^ *")
  if #indent > width / 2 then
    indent = ""
  end
  local lines = {}
  while width_of(rest) > width do
    local head, tail = cut(rest, width)
    -- prefer cutting at the last space, if there is text before it
    local before = (head .. tail:sub(1, 1)):match("^(.*%S)%s")
    if before and before:match("%S") then
      head, tail = before, rest:sub(#before + 1)
    end
    lines[#lines + 1] = head
    tail = tail:gsub("^ +", "")
    if tail == "" then
      return lines
    end
    rest = indent .. tail
    if width_of(rest) > width and cut(rest, width) == indent then
      rest = tail
    end
  end
  lines[#lines + 1] = rest
  return lines
end

return M
