local M = {}

---@class MarkdownViewer.Config
---@field position "right"|"left" side the Preview opens on
---@field width number fraction of the Source window if below 1; otherwise a number of columns
---@field keymaps MarkdownViewer.Keymaps mappings inside the Preview; `false` disables one

---@class MarkdownViewer.Keymaps
---@field close MarkdownViewer.Keys
---@field follow_link MarkdownViewer.Keys
---@field copy_code MarkdownViewer.Keys
---@field next_heading MarkdownViewer.Keys
---@field previous_heading MarkdownViewer.Keys

---@alias MarkdownViewer.Keys string|string[]|false

---@type MarkdownViewer.Config
local defaults = {
  position = "right",
  width = 0.5,
  keymaps = {
    close = "q",
    follow_link = { "<CR>", "gx" },
    copy_code = "yc",
    next_heading = "]]",
    previous_heading = "[[",
  },
}

---@type MarkdownViewer.Config
M.options = vim.deepcopy(defaults)

---@param options? table
function M.setup(options)
  local merged = vim.tbl_deep_extend("force", vim.deepcopy(defaults), options or {})
  vim.validate("position", merged.position, function(value)
    return value == "right" or value == "left"
  end, '"right" or "left"')
  vim.validate("width", merged.width, function(value)
    return type(value) == "number" and value > 0
  end, "a number greater than zero")
  local function is_key(value)
    return type(value) == "string" and value ~= ""
  end
  for name in pairs(defaults.keymaps) do
    vim.validate("keymaps." .. name, merged.keymaps[name], function(value)
      return value == false or is_key(value) or (vim.islist(value) and vim.iter(value):all(is_key))
    end, "a key, a list of keys or `false`")
  end
  M.options = merged
end

return M
