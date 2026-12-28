-- PROTÓTIPO DESCARTÁVEL. Não é o plugin.
-- Pergunta: que aparência devem ter títulos, código, citações, alertas, tabelas e a margem?
--
--   nvim prototype/exemplo.md -c 'luafile prototype/aparencia.lua'
--
-- Escolhido: Tít A, Cód C com quebra de linha, Cit A, Alerta A, Tab B, Margem A.
-- O parsing é um leitor de linhas ingênuo, suficiente só para o exemplo.

local api = vim.api
local dw = vim.fn.strdisplaywidth
local ns = api.nvim_create_namespace("mv_proto")

local ELEMENTS = {
  { key = "t", id = "titulos", name = "Tít" },
  { key = "c", id = "codigo", name = "Cód" },
  { key = "q", id = "citacao", name = "Cit" },
  { key = "a", id = "alerta", name = "Alerta" },
  { key = "b", id = "tabela", name = "Tab" },
  { key = "m", id = "margem", name = "Margem" },
}
local choice = { titulos = "A", codigo = "C", citacao = "A", alerta = "A", tabela = "B", margem = "A" }

local MARGINS = {
  A = { left = 2, right = 2 },
  B = { left = 6, right = 6, max = 80 },
  C = { left = 1, right = 0 },
}

local ALERTS = {
  NOTE = { icon = "󰋽", label = "Note", from = "DiagnosticInfo" },
  TIP = { icon = "󰌶", label = "Tip", from = "DiagnosticOk" },
  IMPORTANT = { icon = "󰅾", label = "Important", from = "Keyword" },
  WARNING = { icon = "󰀪", label = "Warning", from = "DiagnosticWarn" },
  CAUTION = { icon = "󰳦", label = "Caution", from = "DiagnosticError" },
}

---------------------------------------------------------------- cores

local function attr(group, key)
  return api.nvim_get_hl(0, { name = group, link = false })[key]
end

local function blend(fg, bg, a)
  local out = 0
  for _, shift in ipairs({ 16, 8, 0 }) do
    local f = bit.band(bit.rshift(fg, shift), 255)
    local b = bit.band(bit.rshift(bg, shift), 255)
    out = out + bit.lshift(math.floor(f * a + b * (1 - a)), shift)
  end
  return out
end

local function highlights()
  local set = function(name, val)
    api.nvim_set_hl(0, "MarkdownViewer" .. name, val)
  end
  local normal_bg = attr("Normal", "bg") or 0x1e1e2e
  local normal_fg = attr("Normal", "fg") or 0xcdd6f4
  for i = 1, 4 do
    local src = "@markup.heading." .. i .. ".markdown"
    local fg = attr(src, "fg") or attr("Title", "fg") or normal_fg
    set("H" .. i, { fg = fg, bold = true })
    set("H" .. i .. "Band", { fg = fg, bg = blend(fg, normal_bg, 0.16), bold = true })
    set("H" .. i .. "Rule", { fg = blend(fg, normal_bg, 0.5) })
  end
  set("Bold", { bold = true })
  set("Italic", { italic = true })
  set("Code", { link = "@markup.raw" })
  set("Link", { link = "@markup.link.label" })
  set("Dim", { link = "Comment" })
  set("Quote", { link = "@markup.quote" })
  set("Bullet", { link = "@markup.list" })
  set("Done", { link = "@markup.list.checked" })
  set("Todo", { link = "@markup.list.unchecked" })
  set("Border", { fg = attr("WinSeparator", "fg") or blend(normal_fg, normal_bg, 0.3) })
  if (attr("MarkdownViewerBorder", "fg") or 0) == (attr("Normal", "bg") or 1) then
    set("Border", { fg = blend(normal_fg, normal_bg, 0.3) })
  end
  set("CodeBg", { bg = attr("NormalFloat", "bg") or blend(normal_fg, normal_bg, 0.05) })
  set("QuoteBg", { bg = blend(normal_fg, normal_bg, 0.06) })
  set("Zebra", { bg = blend(normal_fg, normal_bg, 0.06) })
  set("TableHead", { bg = blend(normal_fg, normal_bg, 0.14), bold = true })
  for kind, a in pairs(ALERTS) do
    local fg = attr(a.from, "fg") or normal_fg
    set("Alert" .. kind, { fg = fg })
    set("Alert" .. kind .. "Title", { fg = fg, bold = true })
  end
end

---------------------------------------------------------------- leitura do exemplo

local function parse(lines)
  local blocks, i = {}, 1
  local function add(b)
    b.src = b.src or i
    blocks[#blocks + 1] = b
  end
  if lines[1] == "---" then
    i = 2
    while lines[i] and lines[i] ~= "---" do
      i = i + 1
    end
    i = i + 1
  end
  while i <= #lines do
    local l = lines[i]
    local hashes, title = l:match("^(#+)%s+(.*)")
    if l == "" then
      i = i + 1
    elseif hashes then
      add({ t = "heading", level = math.min(#hashes, 4), text = title })
      i = i + 1
    elseif l:match("^```") then
      local b = { t = "code", lang = l:match("^```(%S*)"), lines = {}, src = i }
      i = i + 1
      while lines[i] and not lines[i]:match("^```") do
        b.lines[#b.lines + 1] = lines[i]
        i = i + 1
      end
      add(b)
      i = i + 1
    elseif l:match("^>") then
      local b = { t = "quote", lines = {}, src = i }
      while lines[i] and lines[i]:match("^>") do
        local body = lines[i]:gsub("^>%s?", "")
        local kind = body:match("^%[!(%u+)%]")
        if kind and ALERTS[kind] then
          b.t, b.kind = "alert", kind
        else
          b.lines[#b.lines + 1] = body
        end
        i = i + 1
      end
      add(b)
    elseif l:match("^|") then
      local b = { t = "table", rows = {}, src = i }
      while lines[i] and lines[i]:match("^|") do
        if not lines[i]:match("^|[%s%-:|]+$") then
          local row = {}
          for cell in lines[i]:gsub("^|", ""):gmatch("([^|]*)|") do
            row[#row + 1] = vim.trim(cell)
          end
          b.rows[#b.rows + 1] = row
        end
        i = i + 1
      end
      add(b)
    elseif l:match("^%s*[-*]%s") or l:match("^%s*%d+%.%s") then
      local b = { t = "list", items = {}, src = i }
      while lines[i] and (lines[i]:match("^%s*[-*]%s") or lines[i]:match("^%s*%d+%.%s")) do
        local indent, marker, text = lines[i]:match("^(%s*)(%S+)%s+(.*)")
        local task, rest = text:match("^%[([ x])%]%s+(.*)")
        b.items[#b.items + 1] = {
          depth = math.floor(#indent / 2),
          num = marker:match("%d+%."),
          task = task,
          text = rest or text,
        }
        i = i + 1
      end
      add(b)
    elseif l:match("^%-%-%-+$") then
      add({ t = "rule" })
      i = i + 1
    elseif l:match("^<") then
      add({ t = "html", text = l })
      i = i + 1
    elseif l:match("^!%[") then
      add({ t = "image", alt = l:match("^!%[(.-)%]") })
      i = i + 1
    else
      add({ t = "para", text = l })
      i = i + 1
    end
  end
  return blocks
end

---------------------------------------------------------------- texto, spans e quebra

-- Um span é { texto, grupo? }. Uma linha é uma lista de spans.

local function inline(s, base)
  local out, plain = {}, ""
  local function push(text, hl)
    if text ~= "" then
      local groups = {}
      if base then
        groups[#groups + 1] = base
      end
      if hl then
        groups[#groups + 1] = hl
      end
      out[#out + 1] = { text, #groups > 0 and groups or nil }
    end
  end
  local patterns = {
    { "^`([^`]+)`", "MarkdownViewerCode" },
    { "^%*%*(.-)%*%*", "MarkdownViewerBold" },
    { "^%*([^*]+)%*", "MarkdownViewerItalic" },
    { "^%[([^%]]+)%]%([^)]*%)", "MarkdownViewerLink" },
  }
  local i = 1
  while i <= #s do
    local hit
    for _, p in ipairs(patterns) do
      local a, b, text = s:find(p[1], i)
      if a then
        push(plain)
        plain = ""
        push(text, p[2])
        i, hit = b + 1, true
        break
      end
    end
    if not hit then
      plain = plain .. s:sub(i, i)
      i = i + 1
    end
  end
  push(plain)
  return out
end

local function width_of(spans)
  local w = 0
  for _, s in ipairs(spans) do
    w = w + dw(s[1])
  end
  return w
end

local function cut(text, max)
  local head, w, n = "", 0, 0
  for _, ch in ipairs(vim.fn.split(text, "\\zs")) do
    if w + dw(ch) > max and n > 0 then
      break
    end
    head, w, n = head .. ch, w + dw(ch), n + 1
  end
  return head, text:sub(#head + 1)
end

-- Quebra por palavras. Palavras maiores que a largura são partidas.
local function wrap(spans, width)
  width = math.max(width, 1)
  local words, cur = {}, nil
  local space
  for _, s in ipairs(spans) do
    for sp, word in s[1]:gmatch("(%s*)(%S*)") do
      if sp ~= "" then
        cur, space = nil, { " ", s[2] }
      end
      if word ~= "" then
        if not cur then
          cur = { space = space, parts = {} }
          words[#words + 1] = cur
        end
        cur.parts[#cur.parts + 1] = { word, s[2] }
      end
    end
  end
  local lines, line, w = {}, {}, 0
  local function flush()
    lines[#lines + 1] = line
    line, w = {}, 0
  end
  for _, word in ipairs(words) do
    local ww = width_of(word.parts)
    if w > 0 and w + 1 + ww > width then
      flush()
    end
    if w > 0 and word.space then
      line[#line + 1] = word.space
      w = w + 1
    end
    for _, part in ipairs(word.parts) do
      local text = part[1]
      while w + dw(text) > width do
        local head, tail = cut(text, width - w)
        if w > 0 and w + dw(head) > width then
          flush()
        else
          line[#line + 1] = { head, part[2] }
          w = w + dw(head)
          text = tail
          if text ~= "" then
            flush()
          end
        end
      end
      if text ~= "" then
        line[#line + 1] = { text, part[2] }
        w = w + dw(text)
      end
    end
  end
  if #line > 0 or #lines == 0 then
    flush()
  end
  return lines
end

local function join(...)
  local out = {}
  for _, list in ipairs({ ... }) do
    vim.list_extend(out, list)
  end
  return out
end

local function pad(spans, width, hl)
  local rest = width - width_of(spans)
  if rest > 0 then
    return join(spans, { { string.rep(" ", rest), hl } })
  end
  return spans
end

-- Soma um grupo de fundo a todos os spans e completa até a largura.
local function fill(spans, width, bg)
  local out = {}
  for _, s in ipairs(spans) do
    local groups = type(s[2]) == "table" and vim.list_extend({ bg }, s[2]) or { bg, s[2] }
    out[#out + 1] = { s[1], groups }
  end
  return pad(out, width, bg)
end

---------------------------------------------------------------- variantes

local V = { titulos = {}, codigo = {}, citacao = {}, alerta = {}, tabela = {} }
local function sp(n)
  return { string.rep(" ", n) }
end

-- Títulos -------------------------------------------------------

V.titulos.A = function(b, width, out)
  local hl = "MarkdownViewerH" .. b.level
  for _, l in ipairs(wrap(inline(b.text, hl), width)) do
    out(l)
  end
  if b.level <= 2 then
    local ch = b.level == 1 and "━" or "─"
    out({ { ch:rep(width), "MarkdownViewerH" .. b.level .. "Rule" } })
  end
end

V.titulos.B = function(b, width, out)
  if b.level == 1 then
    out({})
  end
  local indent = ({ 0, 0, 1, 2 })[b.level]
  local hl = "MarkdownViewerH" .. b.level
  local text = b.level == 1 and vim.fn.toupper(b.text) or b.text
  local spans = inline(text, hl)
  if b.level == 4 then
    spans = inline(text, "MarkdownViewerItalic")
    for _, s in ipairs(spans) do
      s[2] = { hl, "MarkdownViewerItalic" }
    end
  end
  for _, l in ipairs(wrap(spans, width - indent)) do
    out(join({ sp(indent) }, l))
  end
end

V.titulos.C = function(b, width, out)
  local hl = "MarkdownViewerH" .. b.level .. "Band"
  if b.level == 1 then
    out({ { string.rep(" ", width), hl } })
  end
  for _, l in ipairs(wrap(inline(b.text, hl), width - 4)) do
    local spans = join({ { "  ", hl } }, l)
    if b.level <= 2 then
      out(pad(spans, width, hl))
    elseif b.level == 3 then
      out(join(spans, { { "  ", hl } }))
    else
      out(join({ { "▌ ", "MarkdownViewerH4" } }, inline(b.text, "MarkdownViewerH4")))
      break
    end
  end
  if b.level == 1 then
    out({ { string.rep(" ", width), hl } })
  end
end

-- Código --------------------------------------------------------

local function code_spans(b)
  local result = {}
  for i, l in ipairs(b.lines) do
    result[i] = { { l, nil } }
  end
  local src = table.concat(b.lines, "\n")
  local ok, parser = pcall(vim.treesitter.get_string_parser, src, b.lang)
  if not ok or not parser then
    return result
  end
  local query = vim.treesitter.query.get(b.lang, "highlights")
  if not query then
    return result
  end
  local groups = {} -- groups[linha][byte] = grupo
  local tree = parser:parse()[1]
  for id, node in query:iter_captures(tree:root(), src) do
    local name = query.captures[id]
    if name:sub(1, 1) ~= "_" and name ~= "spell" and name ~= "nospell" then
      local sr, sc, er, ec = node:range()
      for row = sr, math.min(er, #b.lines - 1) do
        groups[row] = groups[row] or {}
        for col = (row == sr and sc or 0), (row == er and ec or #b.lines[row + 1]) - 1 do
          groups[row][col] = "@" .. name .. "." .. b.lang
        end
      end
    end
  end
  for i, l in ipairs(b.lines) do
    local spans, g = {}, groups[i - 1] or {}
    local start = 1
    for col = 2, #l + 1 do
      if col > #l or g[col - 1] ~= g[start - 1] then
        spans[#spans + 1] = { l:sub(start, col - 1), g[start - 1] }
        start = col
      end
    end
    result[i] = spans
  end
  return result
end

local code_wrap = true -- tecla w alterna entre quebrar e rolar

-- Quebra uma linha de código sem perder espaços nem cores. Corta de preferência
-- depois de um espaço; as continuações repetem o recuo e ganham "↪ ".
local function wrap_code(spans, width)
  local chars, text = {}, ""
  for _, s in ipairs(spans) do
    text = text .. s[1]
    for _, ch in ipairs(vim.fn.split(s[1], "\\zs")) do
      chars[#chars + 1] = { ch, s[2] }
    end
  end
  if not code_wrap or dw(text) <= width then
    return { spans }
  end
  local indent = math.min(#text:match("^ *") + 2, math.floor(width / 2))
  local lines, i = {}, 1
  while i <= #chars do
    local prefix = #lines > 0 and { sp(indent), { "↪ ", "MarkdownViewerDim" } } or {}
    local room = math.max(width - width_of(prefix), 1)
    local w, last, space = 0, i - 1, nil
    while last < #chars and w + dw(chars[last + 1][1]) <= room do
      last = last + 1
      w = w + dw(chars[last][1])
      if chars[last][1] == " " and last - i > room / 2 then
        space = last
      end
    end
    if last < #chars and space then
      last = space
    end
    last = math.max(last, i)
    local line = prefix
    for j = i, last do
      local prev = line[#line]
      if j > i and prev[2] == chars[j][2] then
        prev[1] = prev[1] .. chars[j][1]
      else
        line[#line + 1] = { chars[j][1], chars[j][2] }
      end
    end
    lines[#lines + 1] = line
    i = last + 1
  end
  return lines
end

local function wrapped_code(b, width)
  local lines = {}
  for _, l in ipairs(code_spans(b)) do
    vim.list_extend(lines, wrap_code(l, width))
  end
  return lines
end

V.codigo.A = function(b, width, out)
  local bg = "MarkdownViewerCodeBg"
  local border = "MarkdownViewerBorder"
  local top = { { "╭─", border }, { " " .. b.lang .. " ", "MarkdownViewerDim" } }
  top[#top + 1] = { ("─"):rep(width - width_of(top)), border }
  out(fill(top, width, bg))
  for _, l in ipairs(wrapped_code(b, width - 4)) do
    out(fill(join({ sp(2) }, l), width, bg))
  end
  out(fill({}, width, bg))
end

V.codigo.B = function(b, _, out)
  local bar = { "│  ", "MarkdownViewerBorder" }
  if b.lang ~= "" then
    out({ bar, { b.lang, "MarkdownViewerDim" } })
  end
  for _, l in ipairs(wrapped_code(b, width - 3)) do
    out(join({ bar }, l))
  end
end

local function box(width, title, title_hl, border_hl, body, out)
  local top = { { "╭─", border_hl } }
  if title ~= "" then
    vim.list_extend(top, { { " " .. title .. " ", title_hl } })
  end
  top[#top + 1] = { ("─"):rep(width - width_of(top) - 1) .. "╮", border_hl }
  out(top)
  for _, l in ipairs(body) do
    local spans = join({ { "│ ", border_hl } }, l)
    if width_of(spans) <= width - 2 then
      spans = join(pad(spans, width - 2), { { " │", border_hl } })
    end
    out(spans) -- linha larga demais: a borda direita some
  end
  out({ { "╰" .. ("─"):rep(width - 2) .. "╯", border_hl } })
end

V.codigo.C = function(b, width, out)
  box(width, b.lang, "MarkdownViewerDim", "MarkdownViewerBorder", wrapped_code(b, width - 4), out)
end

-- Citações e alertas --------------------------------------------

-- Linhas de uma citação são unidas em um parágrafo, como no VS Code.
local function body_lines(b, width, base)
  return wrap(inline(table.concat(b.lines, " "), base), width)
end

V.citacao.A = function(b, width, out)
  for _, l in ipairs(body_lines(b, width - 3, "MarkdownViewerQuote")) do
    out(join({ { "▎  ", "MarkdownViewerBorder" } }, l))
  end
end

V.citacao.B = function(b, width, out)
  for _, l in ipairs(body_lines(b, width - 8, "MarkdownViewerDim")) do
    for _, s in ipairs(l) do
      s[2] = join(type(s[2]) == "table" and s[2] or { s[2] }, { "MarkdownViewerItalic" })
    end
    out(join({ sp(4) }, l))
  end
end

V.citacao.C = function(b, width, out)
  local bg = "MarkdownViewerQuoteBg"
  for _, l in ipairs(body_lines(b, width - 5)) do
    out(fill(join({ { "▌  ", "MarkdownViewerDim" } }, l), width, bg))
  end
end

V.alerta.A = function(b, width, out)
  local a, hl = ALERTS[b.kind], "MarkdownViewerAlert" .. b.kind
  local bar = { "▎  ", hl }
  out({ bar, { a.icon .. "  " .. a.label, hl .. "Title" } })
  for _, l in ipairs(body_lines(b, width - 3)) do
    out(join({ bar }, l))
  end
end

V.alerta.B = function(b, width, out)
  local a, hl = ALERTS[b.kind], "MarkdownViewerAlert" .. b.kind
  out({ { a.icon .. "  " .. a.label:upper(), hl .. "Title" } })
  for _, l in ipairs(body_lines(b, width - 3)) do
    out(join({ sp(3) }, l))
  end
end

V.alerta.C = function(b, width, out)
  local a, hl = ALERTS[b.kind], "MarkdownViewerAlert" .. b.kind
  box(width, a.icon .. "  " .. a.label, hl .. "Title", hl, body_lines(b, width - 4), out)
end

-- Tabelas -------------------------------------------------------

-- Larguras das colunas: natural se couber; senão encolhe quem tem folga.
-- Nenhuma coluna fica menor que sua maior palavra (até 14); aí a tabela rola.
local function columns(rows, available)
  local nat, min = {}, {}
  for _, row in ipairs(rows) do
    for i, cell in ipairs(row) do
      local spans = inline(cell)
      local text = ""
      for _, s in ipairs(spans) do
        text = text .. s[1]
      end
      nat[i] = math.max(nat[i] or 1, dw(text))
      for word in text:gmatch("%S+") do
        min[i] = math.max(min[i] or 1, math.min(dw(word), 14))
      end
    end
  end
  local total_nat, total_min = 0, 0
  for i = 1, #nat do
    min[i] = min[i] or 1
    total_nat, total_min = total_nat + nat[i], total_min + min[i]
  end
  if total_nat <= available then
    return nat
  end
  if total_min >= available then
    return min
  end
  local w, used = {}, 0
  local ratio = (available - total_min) / (total_nat - total_min)
  for i = 1, #nat do
    w[i] = min[i] + math.floor((nat[i] - min[i]) * ratio)
    used = used + w[i]
  end
  for i = 1, #nat do
    if used < available and w[i] < nat[i] then
      w[i], used = w[i] + 1, used + 1
    end
  end
  return w
end

-- Devolve as linhas físicas de uma linha lógica da tabela.
local function row_lines(row, w, head, left, sep, right)
  local cells, height = {}, 1
  for i = 1, #w do
    cells[i] = wrap(inline(row[i] or "", head), w[i])
    height = math.max(height, #cells[i])
  end
  local lines = {}
  for n = 1, height do
    local line = { left }
    for i = 1, #w do
      vim.list_extend(line, pad(cells[i][n] or {}, w[i]))
      line[#line + 1] = i < #w and sep or right
    end
    lines[#lines + 1] = line
  end
  return lines
end

V.tabela.A = function(b, width, out)
  local n = #b.rows[1]
  local w = columns(b.rows, width - (3 * n + 1))
  local border = "MarkdownViewerBorder"
  local function rule(l, m, r)
    local parts = {}
    for i = 1, n do
      parts[i] = ("─"):rep(w[i] + 2)
    end
    out({ { l .. table.concat(parts, m) .. r, border } })
  end
  rule("┌", "┬", "┐")
  for i, row in ipairs(b.rows) do
    local head = i == 1 and "MarkdownViewerBold" or nil
    for _, l in ipairs(row_lines(row, w, head, { "│ ", border }, { " │ ", border }, { " │", border })) do
      out(l)
    end
    if i < #b.rows then
      rule("├", "┼", "┤")
    end
  end
  rule("└", "┴", "┘")
end

V.tabela.B = function(b, width, out)
  local n = #b.rows[1]
  local w = columns(b.rows, width - 3 * (n - 1) - 2)
  local total = 3 * (n - 1) + 2
  for i = 1, n do
    total = total + w[i]
  end
  local function rule(ch)
    out({ { ch:rep(total), "MarkdownViewerBorder" } })
  end
  rule("━")
  for i, row in ipairs(b.rows) do
    local head = i == 1 and "MarkdownViewerBold" or nil
    for _, l in ipairs(row_lines(row, w, head, { " " }, { "   " }, { " " })) do
      out(l)
    end
    rule(i == #b.rows and "━" or "─")
  end
end

V.tabela.C = function(b, width, out)
  local n = #b.rows[1]
  local w = columns(b.rows, width - 3 * (n - 1) - 2)
  local total = 3 * (n - 1) + 2
  for i = 1, n do
    total = total + w[i]
  end
  for i, row in ipairs(b.rows) do
    local bg = i == 1 and "MarkdownViewerTableHead" or (i % 2 == 1 and "MarkdownViewerZebra" or nil)
    for _, l in ipairs(row_lines(row, w, nil, { " " }, { "   " }, { " " })) do
      out(bg and fill(l, total, bg) or l)
    end
  end
end

---------------------------------------------------------------- blocos comuns

local function render_block(b, width, out)
  if b.t == "heading" then
    V.titulos[choice.titulos](b, width, out)
  elseif b.t == "code" then
    V.codigo[choice.codigo](b, width, out)
  elseif b.t == "quote" then
    V.citacao[choice.citacao](b, width, out)
  elseif b.t == "alert" then
    V.alerta[choice.alerta](b, width, out)
  elseif b.t == "table" then
    V.tabela[choice.tabela](b, width, out)
  elseif b.t == "para" then
    for _, l in ipairs(wrap(inline(b.text), width)) do
      out(l)
    end
  elseif b.t == "list" then
    for _, it in ipairs(b.items) do
      local marker
      if it.task then
        marker = it.task == "x" and { "☑ ", "MarkdownViewerDone" } or { "☐ ", "MarkdownViewerTodo" }
      elseif it.num then
        marker = { it.num .. " ", "MarkdownViewerBullet" }
      else
        marker = { ({ "• ", "◦ ", "▪ " })[math.min(it.depth + 1, 3)], "MarkdownViewerBullet" }
      end
      local indent = it.depth * 2
      local hang = indent + dw(marker[1])
      for n, l in ipairs(wrap(inline(it.text), width - hang)) do
        out(join(n == 1 and { sp(indent), marker } or { sp(hang) }, l))
      end
    end
  elseif b.t == "rule" then
    out({ { ("─"):rep(width), "MarkdownViewerBorder" } })
  elseif b.t == "html" then
    for _, l in ipairs(wrap({ { b.text, "MarkdownViewerDim" } }, width)) do
      out(l)
    end
  elseif b.t == "image" then
    out({ { "󰋩  " .. b.alt, "MarkdownViewerDim" } })
  end
end

---------------------------------------------------------------- janelas

local source_buf = api.nvim_get_current_buf()
local source_win = api.nvim_get_current_win()
local preview_buf = api.nvim_create_buf(false, true)
vim.bo[preview_buf].filetype = "markdownviewer"
pcall(api.nvim_buf_set_name, preview_buf, "Preview (protótipo)")
local preview_win = api.nvim_open_win(preview_buf, true, {
  split = "right",
  win = source_win,
  width = math.floor(vim.o.columns / 2),
})
for opt, val in pairs({
  number = false,
  relativenumber = false,
  signcolumn = "no",
  foldcolumn = "0",
  statuscolumn = "",
  wrap = false,
  list = false,
  cursorline = false,
  spell = false,
  sidescrolloff = 0,
}) do
  vim.wo[preview_win][0][opt] = val
end

local block_at = {} -- linha do Preview -> índice do bloco

local function render()
  if not api.nvim_win_is_valid(preview_win) or not api.nvim_buf_is_valid(source_buf) then
    return
  end
  -- guarda o bloco no topo para a comparação não perder o lugar
  local view = api.nvim_win_call(preview_win, vim.fn.winsaveview)
  local top_block = block_at[view.topline]
  local top_offset = 0
  while top_block and block_at[view.topline - top_offset - 1] == top_block do
    top_offset = top_offset + 1
  end
  local cursor_offset = view.lnum - view.topline

  local m = MARGINS[choice.margem]
  local win_width = api.nvim_win_get_width(preview_win)
  local width = win_width - m.left - m.right
  local left = m.left
  if m.max and width > m.max then
    width = m.max
    left = math.floor((win_width - width) / 2)
  end
  width = math.max(width, 20)

  local text, marks, blocks_of = {}, {}, {}
  local current
  local indent = 0
  local function out(spans)
    local line, col = string.rep(" ", left + indent), left + indent
    for _, s in ipairs(spans) do
      local piece = s[1]
      if s[2] and #piece > 0 then
        marks[#marks + 1] = { #text, col, col + #piece, s[2] }
      end
      line, col = line .. piece, col + #piece
    end
    text[#text + 1] = line
    blocks_of[#text] = current
  end

  for i, b in ipairs(parse(api.nvim_buf_get_lines(source_buf, 0, -1, false))) do
    current = i
    if i > 1 or choice.margem ~= "C" then
      indent = 0
      out({})
      if b.t == "heading" and b.level <= 2 and i > 1 then
        out({})
      end
    end
    -- na variante B de títulos, o corpo fica recuado
    indent = (choice.titulos == "B" and b.t ~= "heading") and 3 or 0
    render_block(b, width - indent, out)
  end

  vim.bo[preview_buf].modifiable = true
  api.nvim_buf_set_lines(preview_buf, 0, -1, false, text)
  vim.bo[preview_buf].modifiable = false
  api.nvim_buf_clear_namespace(preview_buf, ns, 0, -1)
  for _, mk in ipairs(marks) do
    api.nvim_buf_set_extmark(preview_buf, ns, mk[1], mk[2], { end_col = mk[3], hl_group = mk[4] })
  end
  block_at = blocks_of

  if top_block then
    for lnum = 1, #text do
      if blocks_of[lnum] == top_block then
        view.topline = math.min(lnum + top_offset, #text)
        view.lnum = math.min(view.topline + cursor_offset, #text)
        api.nvim_win_call(preview_win, function()
          vim.fn.winrestview(view)
        end)
        break
      end
    end
  end

  local parts = {}
  for _, e in ipairs(ELEMENTS) do
    parts[#parts + 1] = ("%%#Comment#%s:%%#Normal#%s %%#Title#%s"):format(e.key, e.name, choice[e.id])
  end
  vim.wo[preview_win][0].winbar = "%<%#Comment# 1-3 │ " .. table.concat(parts, "  ")
    .. "  %#Comment#w:%#Normal#Linha %#Title#" .. (code_wrap and "quebra" or "rola") .. " %*"
end

local function map(lhs, fn)
  vim.keymap.set("n", lhs, fn, { buffer = preview_buf, nowait = true })
end
for n, letter in ipairs({ "A", "B", "C" }) do
  map(tostring(n), function()
    for _, e in ipairs(ELEMENTS) do
      choice[e.id] = letter
    end
    render()
  end)
end
for _, e in ipairs(ELEMENTS) do
  map(e.key, function()
    choice[e.id] = ({ A = "B", B = "C", C = "A" })[choice[e.id]]
    render()
  end)
end
map("w", function()
  code_wrap = not code_wrap
  render()
end)
map("Q", function()
  vim.cmd("qa!")
end)

local group = api.nvim_create_augroup("mv_proto", { clear = true })
api.nvim_create_autocmd({ "WinResized", "VimResized" }, { group = group, callback = render })
api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, { group = group, buffer = source_buf, callback = render })
api.nvim_create_autocmd("ColorScheme", {
  group = group,
  callback = function()
    highlights()
    render()
  end,
})
-- o protótipo não deve sobrescrever a sessão salva deste diretório
api.nvim_create_autocmd("User", {
  group = group,
  pattern = "VeryLazy",
  callback = vim.schedule_wrap(function()
    pcall(function()
      require("auto-session").disable_auto_save()
    end)
  end),
})

highlights()
render()
api.nvim_create_autocmd("VimEnter", { group = group, once = true, callback = vim.schedule_wrap(render) })
