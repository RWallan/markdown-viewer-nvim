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
  child.api.nvim_buf_set_lines(0, 0, -1, false, lines or { "# Título", "", "Um parágrafo." })
end

--- As janelas na ordem em que aparecem na tela.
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

T[":MarkdownViewer opens the Preview on the right with half the width, then closes it"] = function()
  markdown()
  child.cmd("MarkdownViewer")
  local wins = windows()
  eq(filetypes(), { "markdown", "markdownviewer" })
  eq(wins[1].current, true)
  eq(wins[2].width, 40)
  eq(wins[2].lines, { "Título", "", "", "Um parágrafo." })
  eq(screen_row(1):find("│  Título", 1, true) ~= nil, true)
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
  eq(child.fn.getreg('"'), "Título\n\n\nUm parágrafo.\n")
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
  eq(child.lua_get([[vim.fn.maparg("q", "n", false, true).desc]]), "Fechar o Preview")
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

return T
