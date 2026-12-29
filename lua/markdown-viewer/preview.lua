--- Preview: the window and read-only buffer that show the Rendering.
local config = require("markdown-viewer.config")
local highlights = require("markdown-viewer.highlights")
local render = require("markdown-viewer.render")

local M = {}

local namespace = vim.api.nvim_create_namespace("markdown-viewer")

--- Windows of the current tab showing a Preview. They are found by buffer, not by a stored
--- window, so that splits of it and windows moved to another tab are reached too.
---@return integer[]
local function windows()
  return vim.tbl_filter(function(win)
    return vim.b[vim.api.nvim_win_get_buf(win)].markdown_viewer == true
  end, vim.api.nvim_tabpage_list_wins(0))
end

function M.is_open()
  return #windows() > 0
end

---@param buf integer
local function is_markdown(buf)
  return vim.list_contains(vim.split(vim.bo[buf].filetype, ".", { plain = true }), "markdown")
end

---@param win integer Preview window
---@param source integer Source buffer
local function draw(win, source)
  local width = vim.api.nvim_win_get_width(win)
  local rendering = render.render(vim.api.nvim_buf_get_lines(source, 0, -1, false), width)
  local buf = vim.api.nvim_win_get_buf(win)

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, rendering.lines)
  vim.bo[buf].modifiable = false

  vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
  for _, mark in ipairs(rendering.highlights) do
    vim.api.nvim_buf_set_extmark(buf, namespace, mark.line, mark.start_col, {
      end_col = mark.end_col,
      hl_group = mark.group,
    })
  end
  for _, mark in ipairs(rendering.virtual) do
    vim.api.nvim_buf_set_extmark(buf, namespace, mark.line, 0, {
      virt_text = mark.chunks,
      virt_text_pos = "inline",
      right_gravity = false,
    })
  end
end

---@return integer buf
local function create_buffer()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].modifiable = false
  vim.bo[buf].filetype = "markdownviewer"
  vim.b[buf].markdown_viewer = true

  local close = config.options.keymaps.close
  if close then
    vim.keymap.set("n", close, M.close, { buffer = buf, nowait = true, desc = "Close the Preview" })
  end
  return buf
end

---@param buf integer
---@param source_win integer
---@return integer win
local function create_window(buf, source_win)
  local width = config.options.width
  if width < 1 then
    width = vim.api.nvim_win_get_width(source_win) * width
  end
  -- a floating window cannot be split; the Preview then takes a side of the tab
  local floating = vim.api.nvim_win_get_config(source_win).relative ~= ""
  local win = vim.api.nvim_open_win(buf, false, {
    split = config.options.position,
    win = floating and -1 or source_win,
    width = math.max(math.floor(width), 1),
  })

  local options = {
    number = false,
    relativenumber = false,
    signcolumn = "no",
    foldcolumn = "0",
    statuscolumn = "",
    colorcolumn = "",
    wrap = false,
    list = false,
    spell = false,
    cursorline = false,
    foldenable = false,
    winfixbuf = true,
  }
  for name, value in pairs(options) do
    vim.api.nvim_set_option_value(name, value, { scope = "local", win = win })
  end
  return win
end

--- Opens the Preview of the current buffer, leaving the cursor where it is.
function M.open()
  if M.is_open() then
    return
  end
  local source = vim.api.nvim_get_current_buf()
  if not is_markdown(source) then
    vim.notify("MarkdownViewer: the current buffer is not Markdown", vim.log.levels.WARN)
    return
  end

  highlights.setup()
  draw(create_window(create_buffer(), vim.api.nvim_get_current_win()), source)
end

function M.close()
  for _, win in ipairs(windows()) do
    -- Neovim cannot close the last window: it shows an empty buffer instead
    if not pcall(vim.api.nvim_win_close, win, true) then
      vim.api.nvim_set_option_value("winfixbuf", false, { scope = "local", win = win })
      vim.api.nvim_win_call(win, vim.cmd.enew)
    end
  end
end

return M
