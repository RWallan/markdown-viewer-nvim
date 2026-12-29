--- Renderização: transforma o texto da Fonte no conteúdo do Preview.
--- Não toca em janelas nem executa processos.
local wrap = require("markdown-viewer.wrap")

local M = {}

local MARGIN = 2
local RULES = { "━", "─" }

---@class MarkdownViewer.Highlight
---@field line integer linha do Preview, a partir de 0
---@field start_col integer em bytes
---@field end_col integer em bytes
---@field group string

---@class MarkdownViewer.VirtualText texto virtual no começo de uma linha
---@field line integer linha do Preview, a partir de 0
---@field chunks string[][] pares de texto e grupo, como em `virt_text`

---@class MarkdownViewer.Rendering
---@field lines string[]
---@field highlights MarkdownViewer.Highlight[]
---@field virtual MarkdownViewer.VirtualText[]
---@field map integer[] para cada linha do Preview, a linha da Fonte de onde ela veio (a partir de 1)

--- Blocos de primeiro nível, na ordem. Seções são atravessadas.
---@param node TSNode
---@param out TSNode[]
local function collect_blocks(node, out)
  for child in node:iter_children() do
    if child:type() == "section" then
      collect_blocks(child, out)
    else
      out[#out + 1] = child
    end
  end
  return out
end

---@param node TSNode
---@return integer? level
local function heading_level(node)
  if node:type() == "atx_heading" then
    return tonumber(node:child(0):type():match("atx_h(%d)_marker"))
  end
  if node:type() == "setext_heading" then
    for child in node:iter_children() do
      local level = child:type():match("setext_h(%d)_underline")
      if level then
        return tonumber(level)
      end
    end
  end
end

--- Linhas da Fonte, a partir de 0 e inclusive, ocupadas por um bloco, sem as vazias no fim.
---@param node TSNode
---@param source string[]
local function row_range(node, source)
  local first, _, last, last_col = node:range()
  if last_col == 0 then
    last = last - 1
  end
  last = math.min(last, #source - 1)
  while last >= first and not source[last + 1]:match("%S") do
    last = last - 1
  end
  return first, last
end

--- Linhas do conteúdo de um título e a linha da Fonte (a partir de 0) da primeira.
---@param node TSNode
---@param text string
---@return string[] lines
---@return integer row
local function heading_content(node, text)
  local content = node:field("heading_content")[1]
  if not content then
    return {}, (node:range())
  end
  local value = vim.treesitter.get_node_text(content, text)
  if node:type() == "atx_heading" then
    -- sequência de fechamento: `## Título ##`
    value = vim.trim(value):gsub("^#+$", ""):gsub("%s+#+$", "")
  end
  return vim.split(value, "\n", { plain = true, trimempty = true }), (content:range())
end

---@param source string[] linhas da Fonte
---@param width integer largura disponível no Preview, incluindo a margem
---@return MarkdownViewer.Rendering
function M.render(source, width)
  local content_width = math.max(width - 2 * MARGIN, 1)
  ---@type MarkdownViewer.Rendering
  local result = { lines = {}, highlights = {}, virtual = {}, map = {} }

  --- Acrescenta uma linha; `row` é a linha da Fonte, a partir de 0.
  ---@param line string
  ---@param row integer
  ---@param decoration? string[] texto virtual depois da margem
  local function emit(line, row, decoration)
    local index = #result.lines
    result.lines[index + 1] = line
    result.map[index + 1] = row + 1
    if line ~= "" or decoration then
      local chunks = { { (" "):rep(MARGIN) } }
      chunks[#chunks + 1] = decoration
      result.virtual[#result.virtual + 1] = { line = index, chunks = chunks }
    end
  end

  local function separate(row, level)
    if #result.lines > 0 then
      emit("", row)
      if level and level <= 2 then
        emit("", row)
      end
    end
  end

  --- Texto corrido, a partir da linha `row` da Fonte, quebrado na largura do conteúdo.
  ---@param content string[]
  ---@param row integer
  ---@param group? string
  local function emit_wrapped(content, row, group)
    local lines, origins = wrap.words(content, content_width)
    for index, line in ipairs(lines) do
      if group then
        result.highlights[#result.highlights + 1] = {
          line = #result.lines,
          start_col = 0,
          end_col = #line,
          group = group,
        }
      end
      emit(line, row + origins[index] - 1)
    end
  end

  --- Texto sem formatação própria: as linhas da Fonte como estão.
  local function plain(first, last)
    for row = first, last do
      for _, line in ipairs(wrap.preserve(source[row + 1], content_width)) do
        emit(line, row)
      end
    end
  end

  -- a quebra final é necessária para o parser reconhecer blocos na última linha
  local text = table.concat(source, "\n") .. "\n"
  local root = vim.treesitter.get_string_parser(text, "markdown"):parse()[1]:root()

  local next_row = 0

  --- Linhas que o parser não pôs em nenhum bloco aparecem assim mesmo: nada some.
  local function emit_uncovered(stop)
    for row = next_row, stop - 1 do
      if source[row + 1]:match("%S") then
        separate(row)
        plain(row, row)
      end
    end
  end

  for _, node in ipairs(collect_blocks(root, {})) do
    local first, last = row_range(node, source)
    first = math.max(first, next_row)
    if last >= first then
      emit_uncovered(first)
      local level = heading_level(node)
      separate(first, level)

      if level then
        local content, row = heading_content(node, text)
        emit_wrapped(content, row, "MarkdownViewerH" .. level)
        if RULES[level] then
          local rule = RULES[level]:rep(content_width)
          emit("", first, { rule, "MarkdownViewerH" .. level .. "Rule" })
        end
      elseif node:type() == "paragraph" then
        emit_wrapped({ unpack(source, first + 1, last + 1) }, first)
      else
        plain(first, last)
      end
      next_row = last + 1
    end
  end
  emit_uncovered(#source)

  return result
end

return M
