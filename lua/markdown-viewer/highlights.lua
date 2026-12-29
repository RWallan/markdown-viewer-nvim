--- Grupos `MarkdownViewer*`, derivados do colorscheme. O usuário pode redefini-los.
local M = {}

---@param name string
---@param key "fg"|"bg"
---@return integer?
local function color(name, key)
  return vim.api.nvim_get_hl(0, { name = name, link = false })[key]
end

--- Mistura `fg` sobre `bg` na proporção `alpha`.
local function blend(fg, bg, alpha)
  local result = 0
  for _, shift in ipairs({ 16, 8, 0 }) do
    local top = bit.band(bit.rshift(fg, shift), 255)
    local bottom = bit.band(bit.rshift(bg, shift), 255)
    result = result + bit.lshift(math.floor(top * alpha + bottom * (1 - alpha)), shift)
  end
  return result
end

local function define()
  local dark = vim.o.background == "dark"
  local normal_fg = color("Normal", "fg") or (dark and 0xffffff or 0x000000)
  -- fundo transparente: assume o extremo de `background` só para misturar
  local normal_bg = color("Normal", "bg") or (dark and 0x000000 or 0xffffff)

  for level = 1, 6 do
    local fg = color("@markup.heading." .. level .. ".markdown", "fg")
      or color("Title", "fg")
      or normal_fg
    local name = "MarkdownViewerH" .. level
    vim.api.nvim_set_hl(0, name, { fg = fg, bold = true, default = true })
    if level <= 2 then
      vim.api.nvim_set_hl(0, name .. "Rule", { fg = blend(fg, normal_bg, 0.5), default = true })
    end
  end
end

--- Define os grupos e os recalcula a cada troca de colorscheme.
function M.setup()
  define()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("markdown-viewer.highlights", { clear = true }),
    callback = define,
  })
end

return M
