--- Interface pública do plugin.
local config = require("markdown-viewer.config")
local preview = require("markdown-viewer.preview")

local M = {}

--- Opcional: sem chamá-la, valem os padrões.
---@param options? table veja `MarkdownViewer.Config`
function M.setup(options)
  config.setup(options)
end

function M.open()
  preview.open()
end

function M.close()
  preview.close()
end

function M.toggle()
  if preview.is_open() then
    preview.close()
  else
    preview.open()
  end
end

return M
