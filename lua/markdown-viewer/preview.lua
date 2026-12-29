--- Preview: a janela e o buffer somente leitura que mostram a Renderização.
local config = require("markdown-viewer.config")
local highlights = require("markdown-viewer.highlights")
local render = require("markdown-viewer.render")

local M = {}

local namespace = vim.api.nvim_create_namespace("markdown-viewer")

---@class MarkdownViewer.Preview
---@field win integer
---@field buf integer

--- Há no máximo um Preview por aba.
---@type table<integer, MarkdownViewer.Preview>
local previews = {}

---@return MarkdownViewer.Preview?
local function current()
  local tab = vim.api.nvim_get_current_tabpage()
  local preview = previews[tab]
  if
    preview
    and vim.api.nvim_win_is_valid(preview.win)
    and vim.api.nvim_win_get_buf(preview.win) == preview.buf
  then
    return preview
  end
  previews[tab] = nil
end

function M.is_open()
  return current() ~= nil
end

---@param buf integer
local function is_markdown(buf)
  return vim.list_contains(vim.split(vim.bo[buf].filetype, ".", { plain = true }), "markdown")
end

---@param preview MarkdownViewer.Preview
---@param source integer buffer da Fonte
local function draw(preview, source)
  local width = vim.api.nvim_win_get_width(preview.win)
  local rendering = render.render(vim.api.nvim_buf_get_lines(source, 0, -1, false), width)
  local buf = preview.buf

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

  local close = config.options.keymaps.close
  if close then
    vim.keymap.set("n", close, M.close, { buffer = buf, nowait = true, desc = "Fechar o Preview" })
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
  -- uma janela flutuante não pode ser dividida; nesse caso o Preview ocupa a lateral da aba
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

--- Abre o Preview do buffer atual, mantendo o cursor onde está.
function M.open()
  if current() then
    return
  end
  local source = vim.api.nvim_get_current_buf()
  if not is_markdown(source) then
    vim.notify("MarkdownViewer: o buffer atual não é Markdown", vim.log.levels.WARN)
    return
  end

  highlights.setup()
  local buf = create_buffer()
  local preview = { buf = buf, win = create_window(buf, vim.api.nvim_get_current_win()) }
  previews[vim.api.nvim_get_current_tabpage()] = preview
  draw(preview, source)
end

function M.close()
  local preview = current()
  if not preview then
    return
  end
  previews[vim.api.nvim_get_current_tabpage()] = nil

  -- o Neovim não fecha a última janela: ela passa a mostrar um buffer vazio
  if not pcall(vim.api.nvim_win_close, preview.win, true) then
    vim.api.nvim_set_option_value("winfixbuf", false, { scope = "local", win = preview.win })
    vim.api.nvim_win_call(preview.win, vim.cmd.enew)
  end
end

return M
