--- `MarkdownViewer*` groups, derived from the colorscheme. Users may redefine them.
local M = {}

--- Groups that only follow one of the colorscheme.
local LINKS = {
  Bold = "@markup.strong",
  Italic = "@markup.italic",
  Strikethrough = "@markup.strikethrough",
  Code = "@markup.raw.markdown_inline",
  CodeInfo = "Comment",
  Html = "Comment",
  Rule = "WinSeparator",
  Border = "WinSeparator",
  Quote = "@markup.quote",
  Bullet = "@markup.list",
  Done = "@markup.list.checked",
  Todo = "@markup.list.unchecked",
  Link = "@markup.link.label",
}

---@param name string
---@param key "fg"|"bg"
---@return integer?
local function color(name, key)
  return vim.api.nvim_get_hl(0, { name = name, link = false })[key]
end

--- Blends `fg` over `bg` at ratio `alpha`.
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
  -- transparent background: assume the extreme of `background`, only for blending
  local normal_bg = color("Normal", "bg") or (dark and 0x000000 or 0xffffff)

  for name, link in pairs(LINKS) do
    vim.api.nvim_set_hl(0, "MarkdownViewer" .. name, { link = link, default = true })
  end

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

--- Defines the groups and recomputes them on every colorscheme change.
function M.setup()
  define()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("markdown-viewer.highlights", { clear = true }),
    callback = define,
  })
end

return M
