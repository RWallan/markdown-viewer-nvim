--- Preview: the window and read-only buffer that show the Rendering.
local config = require("markdown-viewer.config")
local highlights = require("markdown-viewer.highlights")
local position = require("markdown-viewer.position")
local render = require("markdown-viewer.render")

local M = {}

local namespace = vim.api.nvim_create_namespace("markdown-viewer")

--- Time without changes before the Preview is rendered again, in milliseconds.
local DEBOUNCE = 100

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

---@class MarkdownViewer.Session what a Preview buffer is showing
---@field buf integer Preview buffer
---@field source integer Source buffer
---@field width? integer width of the last Rendering
---@field lines? string[] Source lines of the last Rendering
---@field map? integer[] line map of the last Rendering

--- Width to render at. Splits of the Preview share its content; the first window decides.
---@param buf integer Preview buffer
---@return integer? width `nil` when no window shows it
local function width_of(buf)
  local win = vim.fn.win_findbuf(buf)[1]
  return win and vim.api.nvim_win_get_width(win)
end

---@param session MarkdownViewer.Session
local function draw(session)
  local buf, source = session.buf, session.source
  local width = assert(width_of(buf))
  local lines = vim.api.nvim_buf_get_lines(source, 0, -1, false)
  local rendering = render.render(lines, width)

  local positions = {}
  if session.map then
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      positions[win] = position.save(win, session.map)
    end
  end
  local previous = session.lines
  session.width, session.lines, session.map = width, lines, rendering.map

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

  for win, saved in pairs(positions) do
    ---@cast previous string[] set whenever a position was saved
    position.restore(win, saved, rendering.map, previous, lines)
  end
end

--- Renders again whenever the Source or the width changes, until the Preview buffer is gone.
---@param session MarkdownViewer.Session
local function follow(session)
  local buf, source = session.buf, session.source
  local timer = assert(vim.uv.new_timer())

  local function update()
    local shown = vim.api.nvim_buf_is_valid(buf) and width_of(buf) ~= nil
    if shown and vim.api.nvim_buf_is_loaded(source) then
      draw(session)
    end
  end

  --- Restarts the wait: changes in a row end in a single Rendering.
  local function schedule()
    if not vim.api.nvim_buf_is_valid(buf) then
      return true -- detaches from the Source
    end
    timer:start(DEBOUNCE, 0, vim.schedule_wrap(update))
  end

  local attached = false
  local function attach()
    if not attached then
      attached = vim.api.nvim_buf_attach(source, false, {
        on_lines = schedule,
        on_reload = schedule,
        on_detach = function()
          attached = false
        end,
      })
    end
  end
  attach()

  local group = vim.api.nvim_create_augroup("markdown-viewer.preview." .. buf, {})
  -- `:edit!` detaches from the buffer it reloads
  vim.api.nvim_create_autocmd("BufReadPost", {
    group = group,
    buffer = source,
    callback = function()
      attach()
      schedule()
    end,
  })
  vim.api.nvim_create_autocmd("WinResized", {
    group = group,
    callback = function()
      local width = width_of(buf)
      if width and width ~= session.width then
        schedule()
      end
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    buffer = buf,
    once = true,
    callback = function()
      timer:stop()
      timer:close()
      vim.api.nvim_del_augroup_by_id(group)
    end,
  })
end

---@return integer buf
local function create_buffer()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].modifiable = false
  vim.bo[buf].undolevels = -1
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
  local buf = create_buffer()
  create_window(buf, vim.api.nvim_get_current_win())
  local session = { buf = buf, source = source }
  draw(session)
  follow(session)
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
