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

local function markdown(lines)
  child.cmd("enew | setfiletype markdown")
  child.api.nvim_buf_set_lines(0, 0, -1, false, lines or { "# Title", "", "A paragraph." })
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

--- Waits past the delay of a pending update.
local function settle()
  vim.uv.sleep(250)
end

local function preview_tick()
  return child.lua_get("vim.api.nvim_buf_get_changedtick(vim.fn.winbufnr(2))")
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
  child.cmd("MarkdownViewer | quit")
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
end

T["typing updates the Preview, unsaved, shortly after the last key"] = function()
  markdown({ "one" })
  child.cmd("MarkdownViewer")
  child.type_keys("A", " two")
  eq(preview_lines(), { "one" })
  settle()
  eq(preview_lines(), { "one two" })
end

T["changes in a row produce a single Rendering"] = function()
  markdown({ "one" })
  child.cmd("MarkdownViewer")
  local before = preview_tick()
  child.type_keys("A")
  for _, key in ipairs({ " ", "t", "w", "o" }) do
    child.type_keys(key)
    vim.uv.sleep(20)
  end
  settle()
  eq(preview_lines(), { "one two" })
  eq(preview_tick(), before + 1)
end

T["undo, paste, reload and changes from elsewhere update the Preview"] = function()
  local path = child.fn.tempname() .. ".md"
  child.fn.writefile({ "one" }, path)
  child.cmd("edit " .. path .. " | MarkdownViewer")
  child.type_keys("yy", "p")
  settle()
  eq(preview_lines(), { "one one" })
  child.type_keys("u")
  settle()
  eq(preview_lines(), { "one" })
  local source = child.api.nvim_get_current_buf()
  child.cmd("enew")
  child.api.nvim_buf_set_lines(source, 0, -1, false, { "two" })
  settle()
  eq(preview_lines(), { "two" })
  child.cmd("buffer! " .. source)
  child.fn.writefile({ "three" }, path)
  child.cmd("edit!")
  settle()
  eq(preview_lines(), { "three" })
  child.type_keys("A", " four")
  settle()
  eq(preview_lines(), { "three four" })
end

T["resizing the Preview wraps the text again"] = function()
  markdown({ "one two three four five six seven eight" })
  child.cmd("MarkdownViewer")
  eq(preview_lines(), { "one two three four five six seven", "eight" })
  child.cmd("wincmd l | vertical resize 16 | wincmd h")
  settle()
  eq(preview_lines(), { "one two", "three four", "five six", "seven eight" })
  child.o.columns = 120
  child.cmd("wincmd =")
  settle()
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

  child.api.nvim_buf_set_lines(0, 0, 0, false, { "new", "", "newer", "" })
  settle()
  eq(preview_top(), "p20")

  child.type_keys("gg", "d9j")
  settle()
  eq(preview_top(), "p20")

  child.type_keys("u")
  settle()
  eq(preview_top(), "p20")
end

T["the top of the Preview stays put when the whole Source is rewritten"] = function()
  local path = child.fn.tempname() .. ".md"
  local lines = paragraphs()
  child.fn.writefile(lines, path)
  child.cmd("edit " .. path .. " | MarkdownViewer")
  scroll_preview_to("p20")

  child.cmd("%!cat")
  settle()
  eq(preview_top(), "p20")

  local function with_more_above(count)
    local new = {}
    for i = 1, count do
      vim.list_extend(new, { "added " .. i, "" })
    end
    return vim.list_extend(new, lines)
  end

  child.api.nvim_buf_set_lines(0, 0, -1, false, with_more_above(2))
  settle()
  eq(preview_top(), "p20")

  child.fn.writefile(with_more_above(5), path)
  child.cmd("edit!")
  settle()
  eq(preview_top(), "p20")

  child.o.autoread = true
  child.fn.writefile(with_more_above(9), path)
  child.cmd("checktime")
  settle()
  eq(preview_top(), "p20")
end

T["a Preview at its first line stays there when text is added above"] = function()
  markdown(paragraphs())
  child.cmd("MarkdownViewer")
  child.api.nvim_buf_set_lines(0, 0, 0, false, { "new", "" })
  settle()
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
  child.cmd("wincmd l | vertical resize 20 | wincmd h")
  settle()
  eq(preview_top(), "p20")
end

T["closing the Preview with an update pending raises no error"] = function()
  markdown()
  child.cmd("MarkdownViewer")
  child.type_keys("A", " more", "<Esc>")
  child.cmd("MarkdownViewer close")
  settle()
  child.type_keys("A", " still", "<Esc>")
  settle()
  eq(child.v.errmsg, "")
  eq(filetypes(), { "markdown" })
end

return T
