--- Text wrapping by display width, double-width characters included.
local M = {}

local width_of = vim.api.nvim_strwidth
local TABSTOP = 4

--- Splits `text` at the longest head that fits in `width`, with at least one character.
---@param text string
---@param width integer
---@return string head
---@return string tail
function M.cut(text, width)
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
        local head, tail = M.cut(word, width)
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

--- The column after `char` at column `col`, tabs going to the next stop.
---@param col integer
---@param char string one byte of indentation or syntax
---@return integer
function M.advance(col, char)
  return char == "\t" and col + TABSTOP - col % TABSTOP or col + 1
end

--- The line with spaces up to the next tab stop in the place of each tab.
---@param line string
---@return string expanded
---@return integer[] sizes spaces that took the place of each tab
function M.expand_tabs(line)
  local pieces, sizes, used = {}, {}, 0
  for index, piece in ipairs(vim.split(line, "\t", { plain = true })) do
    if index > 1 then
      local size = TABSTOP - used % TABSTOP
      sizes[#sizes + 1], used = size, used + size
      pieces[#pieces + 1] = (" "):rep(size)
    end
    pieces[#pieces + 1] = piece
    used = used + width_of(piece)
  end
  return table.concat(pieces), sizes
end

--- Characters of code a line may be broken after.
local BREAKS = { [" "] = true, ["("] = true, [","] = true, ["."] = true }

---@class MarkdownViewer.Segment a stretch of a line, in bytes
---@field from integer first one, 0-based
---@field to integer exclusive

--- Wraps a line of code, which has no tabs, breaking after spaces, `(`, `,` and `.`. A word is
--- only split when there is no such place. The spaces where it breaks are left out.
---@param line string
---@param width integer of the first line
---@param next_width integer of the other ones
---@return MarkdownViewer.Segment[]
function M.code(line, width, next_width)
  local chars = vim.fn.split(line, "\\zs")
  local segments = {}
  local first, from, room = 1, 0, width
  local function skip_spaces()
    while chars[first] == " " do
      first, from = first + 1, from + 1
    end
  end
  -- an indent that takes the whole line would leave it empty
  if #line:match("^ *") >= width then
    skip_spaces()
  end

  repeat
    local at, used, has_text, cut_after = first, 0, false, nil
    while chars[at] do
      used = used + width_of(chars[at])
      if used > room and at > first then
        break
      end
      has_text = has_text or chars[at] ~= " "
      if has_text and BREAKS[chars[at]] then
        cut_after = at
      end
      at = at + 1
    end
    -- the rest fits, or a space is what does not
    if not chars[at] or chars[at] == " " or not cut_after then
      cut_after = at - 1
    end

    local head = table.concat(chars, "", first, cut_after)
    local to = from + #head
    if chars[cut_after + 1] then
      head = head:gsub(" +$", "")
    end
    segments[#segments + 1] = { from = from, to = from + #head }
    first, from, room = cut_after + 1, to, next_width
    skip_spaces()
  until not chars[first]
  return segments
end

--- Wraps a line keeping its spaces, repeating the indent on continuation lines.
---@param line string
---@param width integer
---@return string[]
function M.preserve(line, width)
  local rest = M.expand_tabs(line)
  local indent = rest:match("^ *")
  if #indent > width / 2 then
    indent = ""
  end
  local lines = {}
  while width_of(rest) > width do
    local head, tail = M.cut(rest, width)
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
    if width_of(rest) > width and M.cut(rest, width) == indent then
      rest = tail
    end
  end
  lines[#lines + 1] = rest
  return lines
end

return M
