--- `:checkhealth markdown-viewer`
local M = {}

--- The programs `vim.ui.open` uses, one for each system.
local OPENERS = { "open", "xdg-open", "wslview", "explorer.exe", "lemonade", "rundll32" }

function M.check()
  vim.health.start("markdown-viewer")

  local version = tostring(vim.version())
  if vim.fn.has("nvim-0.12") == 1 then
    vim.health.ok("Neovim " .. version)
  else
    vim.health.error("Neovim " .. version .. ": 0.12 or newer is required")
  end

  for _, lang in ipairs({ "markdown", "markdown_inline" }) do
    local loaded, err = vim.treesitter.language.add(lang)
    if loaded then
      vim.health.ok("Tree-sitter parser `" .. lang .. "`")
    else
      vim.health.error("Tree-sitter parser `" .. lang .. "` missing: " .. tostring(err))
    end
  end

  local opener
  for _, program in ipairs(OPENERS) do
    if vim.fn.executable(program) == 1 then
      opener = program
      break
    end
  end
  if opener then
    vim.health.ok("`" .. opener .. "` opens the links to URLs")
  else
    vim.health.warn("no program to open URLs: links to them only warn", {
      "install one of: " .. table.concat(OPENERS, ", "),
    })
  end
end

return M
