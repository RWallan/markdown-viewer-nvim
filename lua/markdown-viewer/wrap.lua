--- Quebra de texto por largura de exibição, inclusive com caracteres de largura dupla.
local M = {}

local width_of = vim.api.nvim_strwidth
local TABSTOP = 4

--- Parte `text` no maior começo que cabe em `width`, com ao menos um caractere.
local function cut(text, width)
  local used, bytes = 0, 0
  for _, char in ipairs(vim.fn.split(text, "\\zs")) do
    local size = width_of(char)
    if used + size > width and bytes > 0 then
      break
    end
    used, bytes = used + size, bytes + #char
  end
  return text:sub(1, bytes), text:sub(bytes + 1)
end

--- Junta as palavras com um espaço e quebra entre elas. Palavra maior que a linha é partida.
---@param source string[] linhas a juntar
---@param width integer
---@return string[] lines
---@return integer[] origins índice em `source` da linha em que cada linha do resultado começa
function M.words(source, width)
  local lines, origins = {}, {}
  local line, origin = "", 1

  local function push(value, from)
    lines[#lines + 1] = value
    origins[#origins + 1] = from
  end

  for index, part in ipairs(source) do
    for word in part:gmatch("%S+") do
      if line ~= "" and width_of(line) + 1 + width_of(word) <= width then
        line = line .. " " .. word
      else
        if line ~= "" then
          push(line, origin)
        end
        while width_of(word) > width do
          local head
          head, word = cut(word, width)
          if word == "" then
            word = head
            break
          end
          push(head, index)
        end
        line, origin = word, index
      end
    end
  end
  if line ~= "" then
    push(line, origin)
  end
  return lines, origins
end

local function expand_tabs(line)
  local out = ""
  for index, piece in ipairs(vim.split(line, "\t", { plain = true })) do
    if index > 1 then
      out = out .. (" "):rep(TABSTOP - width_of(out) % TABSTOP)
    end
    out = out .. piece
  end
  return out
end

--- Quebra uma linha sem mexer nos espaços dela, repetindo o recuo nas continuações.
---@param line string
---@param width integer
---@return string[]
function M.preserve(line, width)
  local rest = expand_tabs(line)
  local indent = rest:match("^ *")
  if #indent > width / 2 then
    indent = ""
  end
  local lines = {}
  while width_of(rest) > width do
    local head, tail = cut(rest, width)
    -- prefere cortar no último espaço, se houver texto antes dele
    local before = (head .. tail:sub(1, 1)):match("^(.*%S)%s")
    if before and before:match("%S") then
      head, tail = before, rest:sub(#before + 1)
    end
    lines[#lines + 1] = head
    tail = tail:gsub("^ +", "")
    if tail == "" then
      return lines
    end
    rest = indent .. tail
    if width_of(rest) > width and cut(rest, width) == indent then
      rest = tail
    end
  end
  lines[#lines + 1] = rest
  return lines
end

return M
