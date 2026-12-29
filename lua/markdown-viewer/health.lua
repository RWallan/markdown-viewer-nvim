--- `:checkhealth markdown-viewer`
local M = {}

function M.check()
  vim.health.start("markdown-viewer")

  local version = tostring(vim.version())
  if vim.fn.has("nvim-0.12") == 1 then
    vim.health.ok("Neovim " .. version)
  else
    vim.health.error("Neovim " .. version .. ": é necessário o 0.12 ou mais recente")
  end

  for _, lang in ipairs({ "markdown", "markdown_inline" }) do
    local loaded, err = vim.treesitter.language.add(lang)
    if loaded then
      vim.health.ok("Parser Tree-sitter `" .. lang .. "`")
    else
      vim.health.error("Parser Tree-sitter `" .. lang .. "` ausente: " .. tostring(err))
    end
  end
end

return M
