local M = {}

---@class MarkdownViewer.Config
---@field position "right"|"left" lado em que o Preview abre
---@field width number fração da janela da Fonte, se menor que 1; senão, número de colunas
---@field keymaps MarkdownViewer.Keymaps atalhos internos do Preview; `false` desativa um deles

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
  end, '"right" ou "left"')
  vim.validate("width", merged.width, function(value)
    return type(value) == "number" and value > 0
  end, "um número maior que zero")
  vim.validate("keymaps.close", merged.keymaps.close, function(value)
    return value == false or (type(value) == "string" and value ~= "")
  end, "uma tecla ou `false`")
  M.options = merged
end

return M
