local M = {}

---@class MarkdownViewer.Config
---@field position "right"|"left" side the Preview opens on
---@field width number fraction of the Source window if below 1; otherwise a number of columns
---@field keymaps MarkdownViewer.Keymaps mappings inside the Preview; `false` disables one

---@class MarkdownViewer.Keymaps
---@field close string|false

---@type MarkdownViewer.Config
local defaults = {
  position = "right",
  width = 0.5,
  keymaps = { close = "q" },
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
  vim.validate("keymaps.close", merged.keymaps.close, function(value)
    return value == false or (type(value) == "string" and value ~= "")
  end, "a key or `false`")
  M.options = merged
end

return M
