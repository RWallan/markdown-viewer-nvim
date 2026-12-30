--- Preview: the window and read-only buffer that show the Rendering.
local config = require("markdown-viewer.config")
local highlights = require("markdown-viewer.highlights")
local navigation = require("markdown-viewer.navigation")
local position = require("markdown-viewer.position")
local render = require("markdown-viewer.render")

local M = {}

local namespace = vim.api.nvim_create_namespace("markdown-viewer")

--- Time without changes before the Preview is rendered again, in milliseconds.
local DEBOUNCE = 100

--- Set in the Preview window.
local WINDOW_OPTIONS = {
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

--- Windows of a tab showing a Preview. They are found by buffer, not by a stored window, so
--- that splits of it and windows moved to another tab are reached too.
---@param win integer
local function is_preview(win)
  return vim.b[vim.api.nvim_win_get_buf(win)].markdown_viewer == true
end

---@param tab? integer the current one by default
---@return integer[]
local function preview_windows(tab)
  return vim.tbl_filter(is_preview, vim.api.nvim_tabpage_list_wins(tab or 0))
end

---@param win integer
local function is_floating(win)
  return vim.api.nvim_win_get_config(win).relative ~= ""
end

--- Windows of a tab where documents and code are edited.
---@param tab? integer the current one by default
---@return integer[]
local function editing_windows(tab)
  return vim.tbl_filter(function(win)
    return not (is_floating(win) or is_preview(win))
  end, vim.api.nvim_tabpage_list_wins(tab or 0))
end

---@param wins integer[]
---@param buf integer
---@return integer[] wins those of `wins` showing `buf`
local function showing(wins, buf)
  return vim.tbl_filter(function(win)
    return vim.api.nvim_win_get_buf(win) == buf
  end, wins)
end

---@param wins integer[]
local function close_windows(wins)
  for _, win in ipairs(wins) do
    -- Neovim cannot close the last window: it shows an empty buffer instead
    if not pcall(vim.api.nvim_win_close, win, true) then
      vim.api.nvim_set_option_value("winfixbuf", false, { scope = "local", win = win })
      vim.api.nvim_win_call(win, vim.cmd.enew)
    end
  end
end

function M.is_open()
  return #preview_windows() > 0
end

---@param buf integer
local function is_markdown(buf)
  return vim.list_contains(vim.split(vim.bo[buf].filetype, ".", { plain = true }), "markdown")
end

---@class MarkdownViewer.Session what a Preview buffer is showing
---@field buf integer Preview buffer
---@field source integer Source buffer
---@field source_win integer window the Source was last active in
---@field width? integer width of the last Rendering
---@field lines? string[] Source lines of the last Rendering
---@field map? integer[] line map of the last Rendering
---@field links? MarkdownViewer.Link[] of the last Rendering
---@field headings? MarkdownViewer.Heading[] of the last Rendering
---@field blocks? MarkdownViewer.CodeBlock[] of the last Rendering
---@field show? fun(win: integer) makes the Markdown of a window the Source, at once

---@type table<integer, MarkdownViewer.Session> by Preview buffer
local sessions = {}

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
  -- a deleted Source leaves its last content, which can still be wrapped again
  local lines = vim.api.nvim_buf_is_loaded(source)
      and vim.api.nvim_buf_get_lines(source, 0, -1, false)
    or assert(session.lines)
  local rendering = render.render(lines, width)

  local positions = {}
  if session.map then
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      positions[win] = position.save(win, session.map)
    end
  end
  local previous = session.lines
  session.width, session.lines, session.map = width, lines, rendering.map
  session.links, session.headings = rendering.links, rendering.headings
  session.blocks = rendering.blocks

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, rendering.lines)
  vim.bo[buf].modifiable = false

  vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
  for _, mark in ipairs(rendering.highlights) do
    vim.api.nvim_buf_set_extmark(buf, namespace, mark.line, mark.start_col, {
      end_col = mark.end_col,
      hl_group = mark.group,
      priority = mark.priority,
    })
  end
  for _, mark in ipairs(rendering.virtual) do
    vim.api.nvim_buf_set_extmark(buf, namespace, mark.line, mark.col or 0, {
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

---@param buf integer
---@param source_win integer
---@return integer win
local function create_window(buf, source_win)
  local width = config.options.width
  if width < 1 then
    width = vim.api.nvim_win_get_width(source_win) * width
  end
  -- a floating window cannot be split; the Preview then takes a side of the tab
  local win = vim.api.nvim_open_win(buf, false, {
    split = config.options.position,
    win = is_floating(source_win) and -1 or source_win,
    width = math.max(math.floor(width), 1),
  })

  for name, value in pairs(WINDOW_OPTIONS) do
    vim.api.nvim_set_option_value(name, value, { scope = "local", win = win })
  end
  return win
end

--- A floating window with a scratch buffer is documentation or a picker, not a Source.
---@param win integer
local function can_be_source(win)
  local buf = vim.api.nvim_win_get_buf(win)
  return is_markdown(buf) and not (is_floating(win) and vim.bo[buf].buftype == "nofile")
end

--- The Preview windows of `buf` in a tab.
---@param buf integer Preview buffer
---@param tab? integer the current one by default
local function windows_of(buf, tab)
  return showing(preview_windows(tab), buf)
end

--- The buffer to edit after the Source was deleted: the last one used.
---@return integer
local function next_buffer()
  local listed = vim.fn.getbufinfo({ buflisted = 1 })
  table.sort(listed, function(left, right)
    return left.lastused > right.lastused
  end)
  return listed[1] and listed[1].bufnr or vim.api.nvim_create_buf(true, false)
end

--- Gives back a window to edit in, next to a Preview that was left alone.
---@param preview_win integer
local function reopen_editing_window(preview_win)
  local width = vim.api.nvim_win_get_width(preview_win)
  -- entering a window of another tab would take the user there
  local enter = vim.api.nvim_win_get_tabpage(preview_win) == vim.api.nvim_get_current_tabpage()
  local win = vim.api.nvim_open_win(next_buffer(), enter, {
    split = config.options.position == "right" and "left" or "right",
    win = preview_win,
  })
  -- a split starts with the options of the window it comes from
  for name in pairs(WINDOW_OPTIONS) do
    vim.api.nvim_win_call(win, function()
      vim.cmd("setlocal " .. name .. "<")
    end)
  end
  -- the Preview was alone and as wide as the tab
  local share = config.options.width
  share = share < 1 and math.floor(width * share) or share
  vim.api.nvim_win_set_config(preview_win, { width = math.max(math.floor(share), 1) })
end

--- Closes the Preview left without its Source window, or without any window to edit in.
--- Deleting the Source buffer is not closing its window: the Preview stays.
---@param session MarkdownViewer.Session
---@param closed integer window about to close
local function close_orphan(session, closed)
  local tab = vim.api.nvim_win_get_tabpage(closed)
  local source = session.source
  if #windows_of(session.buf, tab) == 0 or is_preview(closed) then
    return
  end
  -- a float showing the Source is only a peek at it, unless the Source was edited there
  local was_source = vim.api.nvim_win_get_buf(closed) == source
    and (closed == session.source_win or not is_floating(closed))
  local was_listed = vim.api.nvim_buf_is_valid(source) and vim.bo[source].buflisted

  -- scheduled: the window is still there while `WinClosed` runs
  vim.schedule(function()
    if not (vim.api.nvim_tabpage_is_valid(tab) and vim.api.nvim_buf_is_valid(session.buf)) then
      return
    end
    local previews = windows_of(session.buf, tab)
    local editing = editing_windows(tab)
    local deleted = was_listed
      and not (vim.api.nvim_buf_is_valid(source) and vim.bo[source].buflisted)
    if deleted then
      if #editing == 0 and previews[1] then
        reopen_editing_window(previews[1])
      end
      return
    end
    if #editing == 0 or (was_source and #showing(editing, source) == 0) then
      close_windows(previews)
    end
  end)
end

--- Gets the Preview out of the way of a `:quit` in the last window to edit in, so that it
--- quits as it would without a Preview. It comes back if the quit is refused.
---@param session MarkdownViewer.Session
---@param schedule fun() asks for a new Rendering
local function yield_to_quit(session, schedule)
  -- how often to look again while a prompt is open, in milliseconds
  local PROMPT_POLL = 50
  local buf = session.buf
  local quitting = vim.api.nvim_get_current_win()
  local editing = editing_windows()
  local previews = windows_of(buf)
  if #previews == 0 or #editing ~= 1 or editing[1] ~= quitting then
    return
  end
  local width = vim.api.nvim_win_get_width(previews[1])
  local view = vim.api.nvim_win_call(previews[1], vim.fn.winsaveview)
  -- hidden rather than wiped, so that it can come back as it was
  vim.bo[buf].bufhidden = "hide"
  close_windows(previews)

  local function restore()
    if not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    -- `:confirm` is still asking: the quit is not settled yet
    if vim.api.nvim_get_mode().mode:find("^r") then
      vim.defer_fn(restore, PROMPT_POLL)
      return
    end
    -- the quit closed the tab, or another Preview was opened in the meantime
    if
      not vim.api.nvim_win_is_valid(quitting)
      or #preview_windows(vim.api.nvim_win_get_tabpage(quitting)) > 0
    then
      vim.api.nvim_buf_delete(buf, { force = true })
      return
    end
    vim.bo[buf].bufhidden = "wipe"
    local win = create_window(buf, quitting)
    vim.api.nvim_win_set_config(win, { width = width })
    vim.api.nvim_win_call(win, function()
      vim.fn.winrestview(view)
    end)
    schedule()
  end
  -- runs only if Neovim is still there after the command
  vim.schedule(restore)
end

--- Shows the active Source and renders it again whenever it or the width changes, until the
--- Preview buffer is gone.
---@param session MarkdownViewer.Session
local function follow(session)
  local buf = session.buf
  local timer = assert(vim.uv.new_timer())
  ---@type table<integer, true> Sources with a listener; there is no way to remove one
  local attached = {}

  local function update()
    if vim.api.nvim_buf_is_valid(buf) and width_of(buf) then
      draw(session)
    end
  end

  --- Restarts the wait: changes in a row end in a single Rendering.
  local function schedule()
    timer:start(DEBOUNCE, 0, vim.schedule_wrap(update))
  end

  local function on_change(_, source)
    if not vim.api.nvim_buf_is_valid(buf) then
      return true -- detaches from the Source
    end
    if source == session.source then
      schedule()
    end
  end

  local function attach()
    local source = session.source
    if not attached[source] then
      attached[source] = vim.api.nvim_buf_attach(source, false, {
        on_lines = on_change,
        on_reload = on_change,
        on_detach = function()
          attached[source] = nil
        end,
      }) or nil
    end
  end
  attach()

  --- Makes the Markdown in `win` the Source.
  ---@param win integer
  local function show(win)
    session.source_win = win
    local source = vim.api.nvim_win_get_buf(win)
    if source == session.source then
      return
    end
    -- the line map belongs to the old Source: there is no position to keep
    session.source, session.lines, session.map = source, nil, nil
    attach()
    timer:stop()
    update()
    for _, preview_win in ipairs(vim.fn.win_findbuf(buf)) do
      vim.api.nvim_win_call(preview_win, function()
        vim.fn.winrestview({ topline = 1, lnum = 1, col = 0, leftcol = 0 })
      end)
    end
  end
  session.show = show

  --- Switches to the Markdown in the current window, if this tab shows the Preview.
  local function retarget()
    if not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    local win = vim.api.nvim_get_current_win()
    if #windows_of(buf) > 0 and can_be_source(win) then
      show(win)
    end
  end

  local group = vim.api.nvim_create_augroup("markdown-viewer.preview." .. buf, {})
  -- scheduled: the filetype may not be set yet, and the switch may be only momentary
  vim.api.nvim_create_autocmd({ "BufEnter", "WinEnter", "FileType" }, {
    group = group,
    callback = function()
      vim.schedule(retarget)
    end,
  })
  -- `:edit!` detaches from the buffer it reloads
  vim.api.nvim_create_autocmd("BufReadPost", {
    group = group,
    callback = function(args)
      if args.buf == session.source then
        attach()
        schedule()
      end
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
  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(args)
      close_orphan(session, assert(tonumber(args.match)))
    end,
  })
  -- nested: closing the Preview here has to wipe its buffer as anywhere else
  vim.api.nvim_create_autocmd("QuitPre", {
    group = group,
    nested = true,
    callback = function()
      yield_to_quit(session, schedule)
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    buffer = buf,
    once = true,
    callback = function()
      timer:stop()
      timer:close()
      sessions[buf] = nil
      vim.api.nvim_del_augroup_by_id(group)
    end,
  })
end

--- The window where the Source of a Preview is edited, or else any window to edit in.
---@param session MarkdownViewer.Session
---@return integer? win
local function source_window(session)
  local editing = editing_windows()
  local on_source = showing(editing, session.source)
  local last = session.source_win
  return vim.list_contains(on_source, last) and last
    or on_source[1]
    or (vim.list_contains(editing, last) and last or editing[1])
end

---@param buf integer
---@param path string
local function is_file_of(buf, path)
  local name = vim.api.nvim_buf_get_name(buf)
  return name ~= "" and vim.uv.fs_realpath(name) == vim.uv.fs_realpath(path)
end

--- Opens a file in the Source window. The Preview shows it if it is Markdown.
---@param session MarkdownViewer.Session
---@param path string
---@return boolean shown whether the Preview shows it
local function edit_in_source(session, path)
  local win = source_window(session)
  if not win then
    vim.notify("MarkdownViewer: there is no window to open the file in", vim.log.levels.WARN)
    return false
  end
  -- editing the file already there would be refused with unsaved changes and 'hidden' off
  if not is_file_of(vim.api.nvim_win_get_buf(win), path) then
    local ok, err = pcall(vim.api.nvim_win_call, win, function()
      vim.cmd.edit({ args = { path }, magic = { file = false, bar = false } })
    end)
    if not ok then
      local reason = tostring(err):match("E%d+:[^\n]*") or tostring(err)
      vim.notify("MarkdownViewer: " .. reason, vim.log.levels.WARN)
      return false
    end
  end
  if not can_be_source(win) then
    return false
  end
  session.show(win)
  return true
end

---@param session MarkdownViewer.Session
local function follow_link(session)
  local url = navigation.link_under_cursor(session.links)
  if not url then
    return
  end
  navigation.follow(url, {
    name = vim.api.nvim_buf_is_valid(session.source) and vim.api.nvim_buf_get_name(session.source)
      or "",
    headings = function()
      return session.headings
    end,
    edit = function(path)
      return edit_in_source(session, path)
    end,
  })
end

--- Copies the code block under the cursor, as it is in the Source, to the register asked for.
---@param session MarkdownViewer.Session
local function copy_code(session)
  local line = vim.api.nvim_win_get_cursor(0)[1] - 1
  for _, block in ipairs(session.blocks) do
    if line >= block.first and line <= block.last then
      vim.fn.setreg(vim.v.register, block.lines, "l")
      return
    end
  end
  vim.notify("MarkdownViewer: there is no code block under the cursor", vim.log.levels.WARN)
end

--- Mappings inside the Preview, by the name they have in `keymaps`.
---@type table<string, { desc: string, run: fun(session: MarkdownViewer.Session) }>
local ACTIONS = {
  close = {
    desc = "Close the Preview",
    run = function()
      M.close()
    end,
  },
  follow_link = { desc = "Follow the link under the cursor", run = follow_link },
  copy_code = { desc = "Copy the code block under the cursor", run = copy_code },
  next_heading = {
    desc = "Go to the next heading",
    run = function(session)
      navigation.jump_heading(session.headings, vim.v.count1)
    end,
  },
  previous_heading = {
    desc = "Go to the previous heading",
    run = function(session)
      navigation.jump_heading(session.headings, -vim.v.count1)
    end,
  },
}

---@param buf integer
local function set_keymaps(buf)
  for name, action in pairs(ACTIONS) do
    local keys = config.options.keymaps[name]
    if type(keys) == "string" then
      keys = { keys }
    end
    for _, key in ipairs(keys or {}) do
      vim.keymap.set("n", key, function()
        action.run(sessions[buf])
      end, { buffer = buf, nowait = true, desc = action.desc })
    end
  end
end

---@return integer buf
local function create_buffer()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].modifiable = false
  vim.bo[buf].undolevels = -1
  vim.bo[buf].filetype = "markdownviewer"
  vim.b[buf].markdown_viewer = true
  set_keymaps(buf)
  return buf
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
  local source_win = vim.api.nvim_get_current_win()
  create_window(buf, source_win)
  local session = { buf = buf, source = source, source_win = source_win }
  sessions[buf] = session
  draw(session)
  follow(session)
end

--- Moves the cursor to the Preview, or from it back to the Source window.
function M.toggle_focus()
  local preview_win = preview_windows()[1]
  if not preview_win then
    vim.notify("MarkdownViewer: there is no Preview in this tab", vim.log.levels.WARN)
    return
  end
  if not vim.list_contains(preview_windows(), vim.api.nvim_get_current_win()) then
    vim.api.nvim_set_current_win(preview_win)
    return
  end
  local target = source_window(sessions[vim.api.nvim_win_get_buf(0)])
  if target then
    vim.api.nvim_set_current_win(target)
  end
end

function M.close()
  close_windows(preview_windows())
end

return M
