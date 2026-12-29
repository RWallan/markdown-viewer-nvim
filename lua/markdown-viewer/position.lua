--- Reading position: keeps the Source part at the top of a Preview window across Renderings.
--- A `map` gives, for each Preview line, the Source line it came from (1-based).
local M = {}

---@class MarkdownViewer.Position
---@field view vim.fn.winsaveview.ret
---@field row integer Source line at the top
---@field nth integer which of the Preview lines of `row` is at the top

--- Follows a change in the Source, so that `map` keeps pointing at the same text.
--- The arguments are the ones of `on_lines`: 0-based, end-exclusive.
---@param map integer[] changed in place
---@param first integer
---@param last integer
---@param new_last integer
function M.shift(map, first, last, new_last)
  for index, row in ipairs(map) do
    if row > last then
      map[index] = row + new_last - last
    elseif row > first then
      -- inside the replaced lines: same offset, as far as the new ones go
      map[index] = math.max(math.min(row, new_last), first + 1)
    end
  end
end

---@param win integer
---@param map integer[] of the lines the window shows
---@return MarkdownViewer.Position
function M.save(win, map)
  local view = vim.api.nvim_win_call(win, vim.fn.winsaveview)
  local row, nth = map[view.topline] or 1, 0
  for index = 1, view.topline do
    if map[index] == row then
      nth = nth + 1
    end
  end
  return { view = view, row = row, nth = nth }
end

--- Preview line that shows what `position` had at the top.
---@param position MarkdownViewer.Position
---@param map integer[]
---@param source string[]
local function find_top(position, map, source)
  -- someone at the start of the document wants to see what gets added there
  if position.view.topline == 1 then
    return 1
  end

  local row = position.row
  if not vim.list_contains(map, row) then
    while source[row] and not source[row]:match("%S") do
      row = row + 1
    end
  end

  local top, seen = 1, 0
  for index, from in ipairs(map) do
    if from == row then
      top, seen = index, seen + 1
      if seen == position.nth then
        break
      end
    elseif from < row then
      -- `row` may have no line of its own: it was joined to an earlier one
      top = index
    end
  end
  return top
end

--- Scrolls back to `position` after the window got new lines. The cursor keeps its distance
--- from the top.
---@param win integer
---@param position MarkdownViewer.Position
---@param map integer[] of the new lines
---@param source string[]
function M.restore(win, position, map, source)
  local view = position.view
  local top = find_top(position, map, source)
  view.lnum = math.min(top + view.lnum - view.topline, math.max(#map, 1))
  view.topline = top
  vim.api.nvim_win_call(win, function()
    vim.fn.winrestview(view)
  end)
end

return M
