local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "-u", "scripts/minimal_init.lua" })
      child.o.lines, child.o.columns = 20, 80
      child.cmd("runtime plugin/markdown-viewer.lua")
    end,
    post_once = child.stop,
  },
})

--- Opens a new Markdown buffer. It is one call, so that no Rendering sees it half made.
local function markdown(lines)
  child.lua(
    [[
      vim.cmd.enew()
      vim.api.nvim_buf_set_lines(0, 0, -1, false, ...)
      vim.cmd.setfiletype("markdown")
    ]],
    { lines or { "# Title", "", "A paragraph." } }
  )
end

--- The windows in the order they show on screen.
local function windows()
  return child.lua([[
    return vim.tbl_map(function(win)
      local buf = vim.api.nvim_win_get_buf(win)
      return {
        filetype = vim.bo[buf].filetype,
        width = vim.api.nvim_win_get_width(win),
        current = win == vim.api.nvim_get_current_win(),
        lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false),
      }
    end, vim.api.nvim_tabpage_list_wins(0))
  ]])
end

local function filetypes()
  return vim.tbl_map(function(win)
    return win.filetype
  end, windows())
end

local function screen_row(row)
  child.cmd("redraw")
  return child.lua(
    [[
      local row, chars = ..., {}
      for col = 1, vim.o.columns do
        chars[#chars + 1] = vim.fn.screenstring(row, col)
      end
      return table.concat(chars)
    ]],
    { row }
  )
end

local function preview_lines()
  return windows()[2].lines
end

local function preview_tick()
  return child.lua_get("vim.api.nvim_buf_get_changedtick(vim.fn.winbufnr(2))")
end

--- Makes a change and waits until the Preview is rendered again. The timeout is generous so
--- that a slow machine does not fail the test.
local function rerender(change)
  local before = preview_tick()
  change()
  local deadline = vim.uv.hrtime() + 5e9
  while preview_tick() == before do
    assert(vim.uv.hrtime() < deadline, "the Preview was not rendered again")
    vim.uv.sleep(10)
  end
end

T[":MarkdownViewer opens the Preview on the right with half the width, then closes it"] = function()
  markdown()
  child.cmd("MarkdownViewer")
  local wins = windows()
  eq(filetypes(), { "markdown", "markdownviewer" })
  eq(wins[1].current, true)
  eq(wins[2].width, 40)
  eq(wins[2].lines, { "Title", "", "", "A paragraph." })
  eq(screen_row(1):find("│  Title", 1, true) ~= nil, true)
  eq(screen_row(2):find("│  " .. ("━"):rep(36) .. "  ", 1, true) ~= nil, true)

  child.cmd("MarkdownViewer")
  eq(filetypes(), { "markdown" })
end

T["open and close work whatever the current state"] = function()
  markdown()
  child.cmd("MarkdownViewer close")
  eq(filetypes(), { "markdown" })
  child.cmd("MarkdownViewer open")
  child.cmd("MarkdownViewer open")
  eq(filetypes(), { "markdown", "markdownviewer" })
  child.cmd("wincmd l | MarkdownViewer")
  eq(filetypes(), { "markdown" })
end

T["the Preview is read-only and copying it leaves out margin and rules"] = function()
  markdown()
  child.cmd("MarkdownViewer | wincmd l")
  eq(child.bo.modifiable, false)
  child.cmd("%yank")
  eq(child.fn.getreg('"'), "Title\n\n\nA paragraph.\n")
end

T["side and width are configurable"] = function()
  markdown()
  child.lua([[require("markdown-viewer").setup({ position = "left", width = 30 })]])
  child.cmd("MarkdownViewer")
  eq(filetypes(), { "markdownviewer", "markdown" })
  eq(windows()[1].width, 30)
end

T["a buffer that is not Markdown gets a warning and no Preview"] = function()
  child.lua([[vim.notify = function(message, level) _G.notified = { message, level } end]])
  child.cmd("MarkdownViewer")
  eq(#windows(), 1)
  eq(child.lua_get("notified[2]"), child.lua_get("vim.log.levels.WARN"))
  eq(child.lua_get("notified[1]:find('Markdown') ~= nil"), true)
end

T["q closes the Preview and has a description"] = function()
  markdown()
  child.cmd("MarkdownViewer | wincmd l")
  eq(child.lua_get([[vim.fn.maparg("q", "n", false, true).desc]]), "Close the Preview")
  child.type_keys("q")
  eq(filetypes(), { "markdown" })
end

T["the close key can be changed"] = function()
  markdown()
  child.lua([[require("markdown-viewer").setup({ keymaps = { close = "x" } })]])
  child.cmd("MarkdownViewer | wincmd l")
  eq(child.fn.maparg("q", "n"), "")
  child.type_keys("x")
  eq(filetypes(), { "markdown" })
end

T["closing the Preview left as the only window does not fail"] = function()
  markdown()
  child.cmd("MarkdownViewer | wincmd l | wincmd T | tabonly")
  eq(filetypes(), { "markdownviewer" })
  child.type_keys("q")
  eq(#windows(), 1)
  eq(windows()[1].filetype, "")
end

T["closing also closes a split made from the Preview"] = function()
  markdown()
  child.cmd("MarkdownViewer | wincmd l | split")
  child.cmd("wincmd h | MarkdownViewer close")
  eq(filetypes(), { "markdown" })
end

T["a Preview moved to another tab can still be closed there"] = function()
  markdown()
  child.cmd("MarkdownViewer | wincmd l | wincmd T")
  child.type_keys("q")
  eq(child.fn.tabpagenr("$"), 1)
  eq(filetypes(), { "markdown" })
end

T["an empty close key is rejected by setup"] = function()
  MiniTest.expect.error(function()
    child.lua([[require("markdown-viewer").setup({ keymaps = { close = "" } })]])
  end, "keymaps.close")
end

T["colors come from the colorscheme and follow it when it changes"] = function()
  local function colors()
    return child.lua([[
      local function fg(name)
        return vim.api.nvim_get_hl(0, { name = name, link = false }).fg
      end
      return { fg("MarkdownViewerH1"), fg("@markup.heading.1.markdown") or fg("Title"),
        fg("MarkdownViewerH1Rule") }
    ]])
  end
  markdown()
  child.cmd("colorscheme default | MarkdownViewer")
  local before = colors()
  eq(before[1], before[2])
  child.cmd("colorscheme blue")
  local after = colors()
  eq(after[1], after[2])
  MiniTest.expect.no_equality(after[1], before[1])
  MiniTest.expect.no_equality(after[3], before[3])
end

T["checkhealth reports the Neovim version and the parsers"] = function()
  child.cmd("checkhealth markdown-viewer")
  local report = table.concat(child.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  local version = "Neovim " .. child.lua_get("tostring(vim.version())")
  for _, expected in ipairs({ version, "markdown`", "markdown_inline`" }) do
    MiniTest.expect.no_equality(report:find(expected, 1, true), nil)
  end
  eq(report:find("ERROR"), nil)
  -- the parsers that only add syntax colors are listed apart, as optional
  local optional = report:match("Optional parsers[^\n]*\n?[^\n]*")
  MiniTest.expect.no_equality(optional:find("lua", 1, true), nil)
  eq(optional:find("markdown", 1, true), nil)
end

T["typing updates the Preview, unsaved, shortly after the last key"] = function()
  markdown({ "one" })
  child.cmd("MarkdownViewer")
  rerender(function()
    -- typing and reading in one call leaves no time for the update to run in between
    local at_once = child.lua([[
      vim.api.nvim_feedkeys("A two", "xt", false)
      return vim.api.nvim_buf_get_lines(vim.fn.winbufnr(2), 0, -1, false)
    ]])
    eq(at_once, { "one" })
  end)
  eq(preview_lines(), { "one two" })
end

T["changes in a row produce a single Rendering"] = function()
  markdown({ "one" })
  child.cmd("MarkdownViewer")
  local before = preview_tick()
  rerender(function()
    child.type_keys("A")
    for _, key in ipairs({ " ", "t", "w", "o" }) do
      child.type_keys(key)
      vim.uv.sleep(20)
    end
  end)
  eq(preview_lines(), { "one two" })
  eq(preview_tick(), before + 1)
end

T["undo, paste, reload and changes from elsewhere update the Preview"] = function()
  local path = child.fn.tempname() .. ".md"
  child.fn.writefile({ "one" }, path)
  child.cmd("edit " .. path .. " | MarkdownViewer")
  rerender(function()
    child.type_keys("yy", "p")
  end)
  eq(preview_lines(), { "one one" })
  rerender(function()
    child.type_keys("u")
  end)
  eq(preview_lines(), { "one" })
  local source = child.api.nvim_get_current_buf()
  child.cmd("enew")
  rerender(function()
    child.api.nvim_buf_set_lines(source, 0, -1, false, { "two" })
  end)
  eq(preview_lines(), { "two" })
  child.cmd("buffer! " .. source)
  child.fn.writefile({ "three" }, path)
  rerender(function()
    child.cmd("edit!")
  end)
  eq(preview_lines(), { "three" })
  rerender(function()
    child.type_keys("A", " four")
  end)
  eq(preview_lines(), { "three four" })
end

T["resizing the Preview wraps the text again"] = function()
  markdown({ "one two three four five six seven eight" })
  child.cmd("MarkdownViewer")
  eq(preview_lines(), { "one two three four five six seven", "eight" })
  rerender(function()
    child.cmd("wincmd l | vertical resize 16 | wincmd h")
  end)
  eq(preview_lines(), { "one two", "three four", "five six", "seven eight" })
  rerender(function()
    child.cmd("set columns=120 | wincmd =")
  end)
  eq(preview_lines(), { "one two three four five six seven eight" })
end

--- Paragraphs "p1" to "p40", one blank line apart.
local function paragraphs()
  local lines = {}
  for i = 1, 40 do
    vim.list_extend(lines, { "p" .. i, "" })
  end
  return lines
end

--- Text at the top of the Preview.
local function preview_top()
  return child.lua_get(
    [[vim.fn.getbufline(vim.fn.winbufnr(2), vim.fn.line("w0", vim.fn.win_getid(2)))[1] ]]
  )
end

--- Scrolls the Preview until `text` is at its top, leaving the cursor in the Source.
local function scroll_preview_to(text)
  child.lua(
    [[
      local text = ...
      vim.api.nvim_win_call(vim.fn.win_getid(2), function()
        local line = vim.fn.search("^" .. text .. "$", "nw")
        vim.fn.winrestview({ topline = line, lnum = line })
      end)
    ]],
    { text }
  )
  eq(preview_top(), text)
end

T["the top of the Preview stays put while lines come and go above it"] = function()
  markdown(paragraphs())
  child.cmd("MarkdownViewer")
  scroll_preview_to("p20")

  rerender(function()
    child.api.nvim_buf_set_lines(0, 0, 0, false, { "new", "", "newer", "" })
  end)
  eq(preview_top(), "p20")

  rerender(function()
    child.type_keys("gg", "d9j")
  end)
  eq(preview_top(), "p20")

  rerender(function()
    child.type_keys("u")
  end)
  eq(preview_top(), "p20")
end

T["the top of the Preview stays put when the whole Source is rewritten"] = function()
  local path = child.fn.tempname() .. ".md"
  local lines = paragraphs()
  child.fn.writefile(lines, path)
  child.cmd("edit " .. path .. " | MarkdownViewer")
  scroll_preview_to("p20")

  rerender(function()
    child.cmd("%!cat")
  end)
  eq(preview_top(), "p20")

  local function with_more_above(count)
    local new = {}
    for i = 1, count do
      vim.list_extend(new, { "added " .. i, "" })
    end
    return vim.list_extend(new, lines)
  end

  rerender(function()
    child.api.nvim_buf_set_lines(0, 0, -1, false, with_more_above(2))
  end)
  eq(preview_top(), "p20")

  child.fn.writefile(with_more_above(5), path)
  rerender(function()
    child.cmd("edit!")
  end)
  eq(preview_top(), "p20")

  child.o.autoread = true
  child.fn.writefile(with_more_above(9), path)
  rerender(function()
    child.cmd("checktime")
  end)
  eq(preview_top(), "p20")
end

T["a Preview at its first line stays there when text is added above"] = function()
  markdown(paragraphs())
  child.cmd("MarkdownViewer")
  rerender(function()
    child.api.nvim_buf_set_lines(0, 0, 0, false, { "new", "" })
  end)
  eq(preview_top(), "new")
end

T["the top of the Preview stays put when resizing changes the wrapping"] = function()
  local lines = paragraphs()
  for i = 1, 19, 2 do
    lines[i] = ("word "):rep(12)
  end
  markdown(lines)
  child.cmd("MarkdownViewer")
  scroll_preview_to("p20")
  rerender(function()
    child.cmd("wincmd l | vertical resize 20 | wincmd h")
  end)
  eq(preview_top(), "p20")
end

T["switching to another Markdown buffer shows it and follows its changes"] = function()
  markdown({ "one" })
  local first = child.api.nvim_get_current_buf()
  child.cmd("MarkdownViewer")
  rerender(function()
    markdown({ "two" })
  end)
  eq(preview_lines(), { "two" })
  rerender(function()
    child.type_keys("A", " more")
  end)
  eq(preview_lines(), { "two more" })
  rerender(function()
    child.type_keys("<Esc>")
    child.cmd("buffer " .. first)
  end)
  eq(preview_lines(), { "one" })
end

T["another Markdown buffer is shown from its start"] = function()
  markdown(paragraphs())
  child.cmd("MarkdownViewer")
  scroll_preview_to("p20")
  rerender(function()
    markdown(paragraphs())
  end)
  eq(preview_top(), "p1")
end

T["a buffer that is not Markdown keeps the last content"] = function()
  markdown({ "one" })
  local source = child.api.nvim_get_current_buf()
  child.cmd("MarkdownViewer")
  local before = preview_tick()
  child.cmd("enew | setfiletype lua")
  child.api.nvim_buf_set_lines(0, 0, -1, false, { "local x = 1" })
  vim.uv.sleep(250)
  eq(preview_lines(), { "one" })
  eq(preview_tick(), before)
  -- the Source left behind is still followed
  rerender(function()
    child.api.nvim_buf_set_lines(source, 0, -1, false, { "changed" })
  end)
  eq(preview_lines(), { "changed" })
end

T["a floating documentation window does not take over the Preview"] = function()
  markdown({ "one" })
  child.cmd("MarkdownViewer")
  child.lua([[
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "hover" })
    vim.api.nvim_open_win(buf, true, { relative = "editor", row = 1, col = 1, width = 10, height = 2 })
    vim.bo[buf].filetype = "markdown"
  ]])
  vim.uv.sleep(250)
  eq(preview_lines(), { "one" })
end

T["each tab has its own Preview"] = function()
  markdown({ "one" })
  child.cmd("MarkdownViewer")
  child.cmd("tabnew | setfiletype markdown")
  child.api.nvim_buf_set_lines(0, 0, -1, false, { "two" })
  child.cmd("MarkdownViewer")
  eq(preview_lines(), { "two" })
  rerender(function()
    markdown({ "three" })
  end)
  eq(preview_lines(), { "three" })
  child.cmd("tabprevious")
  eq(filetypes(), { "markdown", "markdownviewer" })
  eq(preview_lines(), { "one" })
  child.cmd("MarkdownViewer close")
  child.cmd("tabnext")
  eq(filetypes(), { "markdown", "markdownviewer" })
end

local function toggle_focus()
  child.lua([[require("markdown-viewer").toggle_focus()]])
end

T["toggling the focus goes to the Preview and back to the Source window"] = function()
  markdown()
  child.cmd("split")
  child.cmd("MarkdownViewer")
  local source = child.api.nvim_get_current_win()
  toggle_focus()
  eq(child.bo.filetype, "markdownviewer")
  toggle_focus()
  eq(child.api.nvim_get_current_win(), source)
end

T["toggling the focus returns to the Source, not to the code window it came from"] = function()
  markdown()
  child.cmd("MarkdownViewer")
  local source = child.api.nvim_get_current_win()
  child.cmd("split | enew | setfiletype lua")
  toggle_focus()
  eq(child.bo.filetype, "markdownviewer")
  toggle_focus()
  eq(child.api.nvim_get_current_win(), source)
end

T["toggling the focus without a Preview only warns"] = function()
  markdown()
  child.lua([[vim.notify = function(message, level) _G.notified = { message, level } end]])
  toggle_focus()
  eq(#windows(), 1)
  eq(child.lua_get("notified[2]"), child.lua_get("vim.log.levels.WARN"))
end

--- Sends keys that quit Neovim and waits for the process to end.
local function exits(keys)
  -- the channel may be gone before the request that sends the keys is answered
  pcall(child.type_keys, keys)
  return vim.fn.jobwait({ child.job.id }, 5000)[1] == 0
end

T["closing the Source window closes the Preview"] = function()
  markdown()
  child.cmd("vnew | setfiletype lua | wincmd p | MarkdownViewer")
  child.cmd("close")
  vim.uv.sleep(100)
  eq(filetypes(), { "lua" })
end

T["closing one of two windows on the Source keeps the Preview"] = function()
  markdown()
  child.cmd("MarkdownViewer | split")
  child.cmd("close")
  vim.uv.sleep(100)
  eq(filetypes(), { "markdown", "markdownviewer" })
end

T["closing another window keeps the Preview"] = function()
  markdown()
  child.cmd("MarkdownViewer | split | enew | setfiletype lua")
  child.cmd("close")
  vim.uv.sleep(100)
  eq(filetypes(), { "markdown", "markdownviewer" })
end

for _, keys in ipairs({ ":q<CR>", ":wq<CR>", "ZZ", "ZQ", ":qa<CR>" }) do
  T["quitting the last editing window quits Neovim: " .. keys] = function()
    local path = child.fn.tempname() .. ".md"
    child.fn.writefile({ "one" }, path)
    child.cmd("edit " .. path .. " | MarkdownViewer")
    eq(exits(keys), true)
  end
end

T["quitting a code window that is the last editing window quits too"] = function()
  markdown()
  child.cmd("set nomodified | MarkdownViewer | enew | setfiletype lua")
  eq(exits(":q<CR>"), true)
end

T["quitting with unsaved changes keeps the window and the Preview"] = function()
  markdown()
  child.cmd("MarkdownViewer")
  MiniTest.expect.error(function()
    child.type_keys(":q<CR>")
  end, "E162")
  vim.uv.sleep(100)
  eq(filetypes(), { "markdown", "markdownviewer" })
  rerender(function()
    child.type_keys("A", " more")
  end)
end

T["quitting the last editing window of a tab closes the tab"] = function()
  markdown()
  child.cmd("tabnew")
  child.cmd("setfiletype markdown | MarkdownViewer")
  child.type_keys(":q<CR>")
  vim.uv.sleep(100)
  eq(child.fn.tabpagenr("$"), 1)
  eq(filetypes(), { "markdown" })
end

T["closing the last editing window leaves an empty buffer, not the Preview"] = function()
  markdown()
  child.cmd("MarkdownViewer | close")
  vim.uv.sleep(100)
  eq(#windows(), 1)
  eq(windows()[1].filetype, "")
end

for _, command in ipairs({ "bdelete!", "bwipeout!", "bunload!" }) do
  T["deleting the Source buffer raises no error: " .. command] = function()
    child.cmd("edit " .. child.fn.tempname())
    markdown()
    local source = child.api.nvim_get_current_buf()
    child.cmd("split | MarkdownViewer | wincmd j | buffer #")
    child.cmd(command .. " " .. source)
    child.cmd("wincmd l | vertical resize 20")
    vim.uv.sleep(250)
    eq(child.v.errmsg, "")
  end
end

for _, command in ipairs({ "bdelete", "bwipeout" }) do
  T["deleting the only Source keeps the Preview and shows another buffer: " .. command] = function()
    local other, path = child.fn.tempname() .. ".md", child.fn.tempname() .. ".md"
    child.fn.writefile({ "other" }, other)
    child.fn.writefile({ "one" }, path)
    child.cmd("edit " .. other .. " | edit " .. path .. " | MarkdownViewer")
    child.cmd(command)
    vim.uv.sleep(200)
    eq(filetypes(), { "markdown", "markdownviewer" })
    eq(windows()[1].lines, { "other" })
    eq(preview_lines(), { "other" })
    eq(child.lua_get("{ vim.wo.winfixbuf, vim.wo.wrap }"), { false, true })
  end
end

T["deleting the Source from another tab leaves the cursor there"] = function()
  markdown({ "other" })
  markdown({ "one" })
  local source = child.api.nvim_get_current_buf()
  child.cmd("set hidden | MarkdownViewer | tabnew | setfiletype lua")
  child.cmd("bdelete! " .. source)
  vim.uv.sleep(200)
  eq(child.fn.tabpagenr(), 2)
  eq(child.bo.filetype, "lua")
  child.cmd("tabprevious")
  eq(filetypes(), { "markdown", "markdownviewer" })
end

T["toggling the focus goes back to the window that still shows the Source"] = function()
  markdown()
  child.cmd("MarkdownViewer")
  local source = child.api.nvim_get_current_win()
  child.cmd("split")
  child.cmd("enew | setfiletype lua")
  toggle_focus()
  toggle_focus()
  eq(child.api.nvim_get_current_win(), source)
end

T["a refused quit gives the Preview back as it was"] = function()
  markdown(paragraphs())
  local source = child.api.nvim_get_current_buf()
  child.cmd("MarkdownViewer | wincmd l | vertical resize 20 | wincmd h")
  scroll_preview_to("p20")
  -- the Source is wiped, and the buffer now in the window has unsaved changes
  child.cmd("enew | setfiletype lua")
  child.api.nvim_buf_set_lines(0, 0, -1, false, { "local x" })
  child.cmd("bwipeout! " .. source)
  MiniTest.expect.error(function()
    child.type_keys(":q<CR>")
  end, "E162")
  vim.uv.sleep(200)
  eq(filetypes(), { "lua", "markdownviewer" })
  eq(windows()[2].width, 20)
  eq(preview_top(), "p20")
end

--- Answers the `:confirm quit` dialog of a modified Source. A headless Neovim only asks when
--- a UI is attached.
---@param answer string key pressed in the dialog
---@return string path of the Source file
local function confirm_quit(answer)
  -- made here: the temporary directory of the child goes away with it
  local path = vim.fn.tempname() .. ".md"
  vim.fn.writefile({ "one" }, path)
  child.cmd("edit " .. path .. " | MarkdownViewer")
  child.type_keys("A", " two", "<Esc>")
  child.api.nvim_ui_attach(80, 20, {})
  child.api.nvim_input(":confirm quit<CR>")
  local asked = vim.wait(5000, function()
    return child.api.nvim_get_mode().mode == "r?"
  end)
  eq(asked, true)
  -- time for the plugin to act while the question is still open
  vim.uv.sleep(200)
  pcall(child.api.nvim_input, answer)
  return path
end

for answer, saved in pairs({ y = "one two", n = "one" }) do
  T["answering a :confirm quit leaves Neovim: " .. answer] = function()
    local path = confirm_quit(answer)
    eq(vim.fn.jobwait({ child.job.id }, 5000)[1], 0)
    eq(vim.fn.readfile(path), { saved })
  end
end

T["cancelling a :confirm quit brings the Preview back"] = function()
  confirm_quit("c")
  vim.uv.sleep(300)
  eq(filetypes(), { "markdown", "markdownviewer" })
end

T["closing the Preview with an update pending raises no error"] = function()
  markdown()
  child.cmd("MarkdownViewer")
  child.type_keys("A", " more", "<Esc>")
  child.cmd("MarkdownViewer close")
  -- nothing gets rendered to wait for: give a leftover timer the time to fire
  vim.uv.sleep(250)
  child.type_keys("A", " still", "<Esc>")
  vim.uv.sleep(250)
  eq(child.v.errmsg, "")
  eq(filetypes(), { "markdown" })
end

--- A directory with the files, and the first one opened with its Preview, which has the focus.
--- `vim.ui.open` and `vim.notify` are recorded instead of run.
local function browse(files)
  local dir = child.lua(
    [[
      local files = ...
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir .. "/sub", "p")
      for _, file in ipairs(files) do
        vim.fn.writefile(file[2], dir .. "/" .. file[1])
      end
      _G.opened, _G.notified = {}, {}
      vim.ui.open = function(url)
        table.insert(opened, url)
      end
      vim.notify = function(message)
        table.insert(notified, message)
      end
      vim.cmd.edit(dir .. "/" .. files[1][1])
      return dir
    ]],
    { files }
  )
  child.cmd("MarkdownViewer | wincmd l")
  return dir
end

--- Puts the cursor on the first occurrence of `text` in the Preview.
local function cursor_on(text)
  child.fn.search("\\V" .. text, "cw")
end

local function cursor_line()
  return child.api.nvim_get_current_line()
end

T["Enter and gx open a URL in the browser"] = function()
  browse({ { "a.md", { "[one](http://a.dev) and www.b.dev" } } })
  cursor_on("one")
  child.type_keys("<CR>")
  cursor_on("www")
  child.type_keys("gx")
  eq(child.lua_get("opened"), { "http://a.dev", "http://www.b.dev" })
end

T["a link to another Markdown opens it in the Source window"] = function()
  local dir = browse({
    { "a.md", { "[other](sub/b%20c.md#the-end)" } },
    { "sub/b c.md", { "# B", "", "text", "", "## The end", "", "[back](../a.md)" } },
  })
  cursor_on("other")
  child.type_keys("<CR>")
  local wins = windows()
  eq(filetypes(), { "markdown", "markdownviewer" })
  eq(wins[1].lines[1], "# B")
  eq(wins[2].current, true)
  eq(cursor_line(), "The end")
  eq(child.fn.fnamemodify(child.fn.bufname(child.fn.winbufnr(1)), ":p"), dir .. "/sub/b c.md")

  cursor_on("back")
  child.type_keys("<CR>")
  eq(windows()[2].lines, { "other" })
end

T["a link to a section goes to its heading in the Preview"] = function()
  local lines = { "[go](#caf%C3%A9-1) [or](#Café)", "" }
  for _ = 1, 30 do
    vim.list_extend(lines, { "text", "" })
  end
  vim.list_extend(lines, { "## Café", "", "## Café" })
  browse({ { "a.md", lines } })

  cursor_on("go")
  child.type_keys("<CR>")
  eq(cursor_line(), "Café")
  -- the last line is the rule under the H2
  eq(child.fn.line("."), child.fn.line("$") - 1)
  child.type_keys("<C-o>")
  eq(child.fn.line("."), 1)
  cursor_on("or")
  child.type_keys("<CR>")
  eq(child.fn.line("."), child.fn.line("$") - 5)
end

T["a destination that does not exist gets a warning"] = function()
  browse({ { "a.md", { "[file](no.md) [section](#no) [empty]() plain" } } })
  for _, text in ipairs({ "file", "section", "empty", "plain" }) do
    cursor_on(text)
    child.type_keys("<CR>")
  end
  local notified = child.lua_get("notified")
  eq(#notified, 3)
  eq(notified[1]:find("no.md", 1, true) ~= nil, true)
  eq(notified[2]:find("#no", 1, true) ~= nil, true)
  eq(child.v.errmsg, "")
end

T["a link to the file being edited keeps its unsaved changes"] = function()
  browse({ { "a.md", { "[self](a.md#two)", "", "## Two" } } })
  child.lua([[vim.o.hidden = false]])
  child.lua([[vim.api.nvim_buf_set_lines(vim.fn.winbufnr(1), -1, -1, false, { "more" })]])
  cursor_on("self")
  child.type_keys("<CR>")
  eq(cursor_line(), "Two")
  eq(child.lua_get("notified"), {})
end

T["an anchor in a file that is not Markdown is left alone"] = function()
  browse({ { "a.md", { "[code](b.lua#two)", "", "## Two" } }, { "b.lua", { "return 1" } } })
  cursor_on("code")
  child.type_keys("<CR>")
  eq(child.fn.line("."), 1)
  eq(windows()[1].lines, { "return 1" })
  eq(child.lua_get("notified"), {})
end

T["only web and mail addresses and regular files are opened"] = function()
  browse({
    { "a.md", { "[a](file:///etc/passwd) [b](javascript:x) [c](sub) [d](mailto:a@b.dev)" } },
  })
  for _, text in ipairs({ "a", "b", "c", "d" }) do
    cursor_on(text)
    child.type_keys("<CR>")
  end
  eq(child.lua_get("opened"), { "mailto:a@b.dev" })
  eq(#child.lua_get("notified"), 3)
  eq(filetypes(), { "markdown", "markdownviewer" })
  eq(windows()[1].lines[1]:sub(1, 3), "[a]")
end

T["]] and [[ go to the next and the previous heading"] = function()
  browse({ { "a.md", { "# One", "", "text", "", "## Two", "", "text", "", "### Three" } } })
  child.type_keys("]]")
  eq(cursor_line(), "Two")
  child.type_keys("]]")
  eq(cursor_line(), "Three")
  child.type_keys("]]")
  eq(cursor_line(), "Three")
  child.type_keys("2[[")
  eq(cursor_line(), "One")
end

T["the mappings of the Preview have descriptions and can be changed"] = function()
  local function description(key)
    return child.lua_get(([[vim.fn.maparg(%q, "n", false, true).desc]]):format(key))
  end
  markdown()
  child.cmd("MarkdownViewer | wincmd l")
  for _, key in ipairs({ "<CR>", "gx", "]]", "[[", "yc" }) do
    eq(type(description(key)), "string")
  end
  child.cmd("MarkdownViewer close")

  child.lua([[
    require("markdown-viewer").setup({
      keymaps = { follow_link = "o", next_heading = { "n", "]h" }, previous_heading = false },
    })
  ]])
  child.cmd("MarkdownViewer | wincmd l")
  eq(description("o"), "Follow the link under the cursor")
  eq(description("]h"), "Go to the next heading")
  eq(description("n"), "Go to the next heading")
  eq(description("<CR>"), vim.NIL)
  eq(description("[["), vim.NIL)
end

T["yc copies the code block under the cursor as it is in the Source"] = function()
  local long = "\tprint('" .. ("long "):rep(20) .. "')"
  browse({ { "a.md", { "text", "", "```lua", long, "return", "```" } } })
  child.fn.setreg('"', "")
  cursor_on("return")
  child.type_keys("yc")
  eq(child.fn.getreg('"'), long .. "\nreturn\n")
  eq(child.fn.getregtype('"'), "V")

  -- the border is part of the block, and a register can be named
  child.fn.search("return", "cw")
  child.type_keys("j", '"ayc')
  eq(child.fn.getreg("a"), long .. "\nreturn\n")
  eq(child.lua_get("notified"), {})
end

T["yc outside of a code block only warns"] = function()
  browse({ { "a.md", { "text", "", "```", "code", "```" } } })
  child.fn.setreg('"', "before")
  cursor_on("text")
  child.type_keys("yc")
  eq(child.fn.getreg('"'), "before")
  eq(child.lua_get("notified"), { "MarkdownViewer: there is no code block under the cursor" })
end

return T
