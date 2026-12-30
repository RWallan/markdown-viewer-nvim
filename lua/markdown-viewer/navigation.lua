--- Moving around from a Preview window: following links and jumping between headings.
local links = require("markdown-viewer.links")

local M = {}

--- What goes to the system opener. A document must not start programs through other schemes.
local OPENED = { http = true, https = true, mailto = true }

---@param message string
local function warn(message)
  vim.notify("MarkdownViewer: " .. message, vim.log.levels.WARN)
end

---@param line integer Preview line, 0-based
local function go_to(line)
  -- in the jump list, so that <C-o> goes back
  vim.cmd("normal! m'")
  vim.api.nvim_win_set_cursor(0, { line + 1, 0 })
end

--- The link under the cursor of the current window.
---@param found MarkdownViewer.Link[]
---@return string? url
function M.link_under_cursor(found)
  local line, col = unpack(vim.api.nvim_win_get_cursor(0))
  for _, link in ipairs(found) do
    if link.line == line - 1 and col >= link.start_col and col < link.end_col then
      return link.url
    end
  end
end

--- Puts the heading of `anchor` at the top of the current window.
---@param headings MarkdownViewer.Heading[]
---@param anchor string
local function jump_to_anchor(headings, anchor)
  for _, wanted in ipairs({ anchor, vim.fn.tolower(anchor) }) do
    for _, heading in ipairs(headings) do
      if heading.slug == wanted then
        go_to(heading.line)
        vim.cmd("normal! zt")
        return
      end
    end
  end
  warn("there is no heading for #" .. anchor)
end

--- Moves to the heading `count` headings after the cursor, or before it if negative.
---@param headings MarkdownViewer.Heading[]
---@param count integer
function M.jump_heading(headings, count)
  local current = vim.api.nvim_win_get_cursor(0)[1] - 1
  local beyond = vim.tbl_filter(function(heading)
    if count > 0 then
      return heading.line > current
    end
    return heading.line < current
  end, headings)
  local index = count > 0 and math.min(count, #beyond) or math.max(#beyond + count + 1, 1)
  if beyond[index] then
    go_to(beyond[index].line)
  end
end

---@class MarkdownViewer.Browsing what following a link needs to know about the Preview
---@field name string file name of the Source, empty if it has none
---@field headings fun(): MarkdownViewer.Heading[] of what the Preview shows now
---@field edit fun(path: string): boolean opens a file; whether the Preview now shows it

--- Follows a destination from the current window.
---@param url string
---@param browsing MarkdownViewer.Browsing
function M.follow(url, browsing)
  local destination = links.destination(url)
  if destination.kind == "url" then
    if not OPENED[destination.url:match("^[^:]*"):lower()] then
      warn("only web and mail addresses are opened, not " .. destination.url)
      return
    end
    local _, err = vim.ui.open(destination.url)
    if err then
      warn(err)
    end
    return
  end
  if destination.kind == "anchor" then
    jump_to_anchor(browsing.headings(), destination.anchor)
    return
  end

  local path = assert(destination.path)
  if path == "" then
    if not destination.anchor then
      warn("the link has no destination")
      return
    end
  else
    if not vim.startswith(path, "/") then
      local dir = browsing.name == "" and vim.uv.cwd() or vim.fs.dirname(browsing.name)
      path = vim.fs.joinpath(dir, path)
    end
    -- a link must not expand environment variables
    path = vim.fs.normalize(path, { expand_env = false })
    local stat = vim.uv.fs_stat(path)
    if not stat then
      warn("file not found: " .. path)
      return
    end
    -- reading a pipe or a device may never end
    if stat.type ~= "file" then
      warn("not a file: " .. path)
      return
    end
    -- the headings at hand are of another document
    if not browsing.edit(path) then
      return
    end
  end
  if destination.anchor then
    jump_to_anchor(browsing.headings(), destination.anchor)
  end
end

return M
