--- `:checkhealth markdown-viewer`
local M = {}

--- The programs `vim.ui.open` uses, one for each system.
local OPENERS = { "open", "xdg-open", "wslview", "explorer.exe", "lemonade", "rundll32" }

--- Languages with a parser and the queries that color their code, the Markdown ones aside.
---@return string[]
local function code_languages()
  local found = {}
  for _, path in ipairs(vim.api.nvim_get_runtime_file("parser/*", true)) do
    local lang = vim.fn.fnamemodify(path, ":t:r")
    local colors = #vim.api.nvim_get_runtime_file("queries/" .. lang .. "/highlights.scm", false)
    if lang ~= "markdown" and lang ~= "markdown_inline" and colors > 0 then
      found[lang] = true
    end
  end
  local languages = vim.tbl_keys(found)
  table.sort(languages)
  return languages
end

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

  local languages = code_languages()
  local optional = "Optional parsers, for syntax colors in code blocks: "
  if #languages > 0 then
    vim.health.ok(optional .. table.concat(languages, ", "))
  else
    vim.health.info(optional .. "none found, so code shows without colors")
  end
  vim.health.info("to add one, install its parser and queries, as nvim-treesitter does")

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
