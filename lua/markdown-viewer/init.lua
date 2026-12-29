--- Public interface of the plugin.
local config = require("markdown-viewer.config")
local preview = require("markdown-viewer.preview")

local M = {}

--- Optional: the defaults apply when it is not called.
---@param options? table see `MarkdownViewer.Config`
function M.setup(options)
  config.setup(options)
end

function M.open()
  preview.open()
end

function M.close()
  preview.close()
end

--- Moves the cursor between the Source and the Preview.
function M.toggle_focus()
  preview.toggle_focus()
end

function M.toggle()
  if preview.is_open() then
    preview.close()
  else
    preview.open()
  end
end

return M
