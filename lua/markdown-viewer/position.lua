--- Reading position: keeps the Source part at the top of a Preview window across Renderings.
--- A `map` gives, for each Preview line, the Source line it came from (1-based).
local M = {}

---@class MarkdownViewer.Position
---@field view vim.fn.winsaveview.ret
---@field row integer Source line at the top
---@field nth integer which of the Preview lines of `row` is at the top

--- Where a line of the old Source is in the new one (both 1-based). Comparing the texts, and
--- not following each edit, also covers filters, reloads and whole-buffer rewrites.
---@param row integer
---@param old string[]
---@param new string[]
local function translate(row, old, new)
  local hunks = vim.text.diff(
    table.concat(old, "\n") .. "\n",
    table.concat(new, "\n") .. "\n",
    { result_type = "indices" }
  )
  ---@cast hunks integer[][]
  local offset = 0
  for _, hunk in ipairs(hunks) do
    local old_start, old_count, new_start, new_count = unpack(hunk)
    -- a pure insertion comes after `old_start`; the other hunks begin at it
    local first_after = old_start + math.max(old_count, 1)
    if row >= first_after then
      offset = offset + new_count - old_count
    elseif old_count > 0 and row >= old_start then
      -- inside the replaced lines: same offset, as far as the new ones go
      if new_count == 0 then
        return new_start + 1
      end
      return new_start + math.min(row - old_start, new_count - 1)
    else
      break
    end
  end
  return row + offset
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
---@param old string[] Source of the Rendering `position` was saved from
---@param new string[] Source of the Rendering `map` belongs to
local function find_top(position, map, old, new)
  -- someone at the start of the document wants to see what gets added there
  if position.view.topline == 1 then
    return 1
  end

  local row = translate(position.row, old, new)
  if not vim.list_contains(map, row) then
    while new[row] and not new[row]:match("%S") do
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
---@param old string[] Source of the previous Rendering
---@param new string[] Source of the new one
function M.restore(win, position, map, old, new)
  local view = position.view
  local top = find_top(position, map, old, new)
  view.lnum = math.min(top + view.lnum - view.topline, math.max(#map, 1))
  view.topline = top
  vim.api.nvim_win_call(win, function()
    vim.fn.winrestview(view)
  end)
end

return M
