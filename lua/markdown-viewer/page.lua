--- Page: the lines of a Rendering being written. It puts before each one the margin, and the
--- indent and bars of the lists and quotes it is in.
local M = {}

local MARGIN = 2
local BAR = "▎  "

---@class MarkdownViewer.Highlight
---@field line integer Preview line, 0-based
---@field start_col integer in bytes
---@field end_col integer in bytes
---@field group string
---@field priority? integer of the extmark, when not the default one

---@class MarkdownViewer.VirtualText virtual text inserted in a line
---@field line integer Preview line, 0-based
---@field col? integer byte where it goes; the start of the line by default
---@field chunks string[][] text and highlight group pairs, as in `virt_text`

---@class MarkdownViewer.Link what a stretch of a Preview line leads to
---@field line integer Preview line, 0-based
---@field start_col integer in bytes
---@field end_col integer in bytes
---@field url string

---@class MarkdownViewer.Heading
---@field line integer first Preview line, 0-based
---@field slug string anchor of the heading

---@class MarkdownViewer.CodeBlock a code block as the Preview shows it
---@field first integer first Preview line, 0-based
---@field last integer last Preview line, 0-based
---@field lines string[] the code as in the Source, without fences and indentation

---@class MarkdownViewer.Rendering
---@field lines string[]
---@field links MarkdownViewer.Link[]
---@field headings MarkdownViewer.Heading[]
---@field blocks MarkdownViewer.CodeBlock[]
---@field highlights MarkdownViewer.Highlight[]
---@field virtual MarkdownViewer.VirtualText[]
---@field map integer[] for each Preview line, the Source line it came from (1-based)

---@class MarkdownViewer.Marker what starts the first line of a list item
---@field text string
---@field highlights { start_col: integer, end_col: integer, group: string }[]

---@class MarkdownViewer.Container a list item or a quote the next lines are in
---@field quote? true
---@field width integer columns it takes
---@field marker? MarkdownViewer.Marker until the first line of the item is written

---@class MarkdownViewer.Page
---@field result MarkdownViewer.Rendering
---@field private content_width integer
---@field private containers MarkdownViewer.Container[]
---@field private pending MarkdownViewer.Highlight[] of the next line, relative to its content
---@field private pending_links MarkdownViewer.Link[] the same, for links
local Page = {}
Page.__index = Page

--- Columns left for the content inside the current containers.
---@return integer
function Page:width()
  local width = self.content_width
  for _, container in ipairs(self.containers) do
    width = width - container.width
  end
  return math.max(width, 1)
end

function Page:push_quote()
  table.insert(self.containers, { quote = true, width = vim.api.nvim_strwidth(BAR) })
end

---@param marker MarkdownViewer.Marker
function Page:push_item(marker)
  local width = vim.api.nvim_strwidth(marker.text)
  table.insert(self.containers, { marker = marker, width = width })
end

function Page:pop()
  table.remove(self.containers)
end

--- Highlights a range of the content of the next line.
---@param start_col integer
---@param end_col integer
---@param group string
---@param priority? integer
function Page:highlight(start_col, end_col, group, priority)
  table.insert(self.pending, {
    line = #self.result.lines,
    start_col = start_col,
    end_col = end_col,
    group = group,
    priority = priority,
  })
end

--- Makes a link of a range of the content of the next line.
---@param start_col integer
---@param end_col integer
---@param url string
function Page:link(start_col, end_col, url)
  table.insert(
    self.pending_links,
    { line = #self.result.lines, start_col = start_col, end_col = end_col, url = url }
  )
end

--- The next line is the first one of a heading.
---@param slug string
function Page:heading(slug)
  table.insert(self.result.headings, { line = #self.result.lines, slug = slug })
end

--- The lines written since `first` show a code block.
---@param first integer Preview line, 0-based
---@param lines string[] the code as in the Source
function Page:code_block(first, lines)
  table.insert(self.result.blocks, { first = first, last = #self.result.lines - 1, lines = lines })
end

---@class MarkdownViewer.Layout what goes before the content of a line
---@field prefix string indent and markers, as text of the line
---@field kept integer bytes of the prefix that stay when there is no content
---@field quoted boolean
---@field highlights MarkdownViewer.Highlight[] of the markers
---@field virtual table<integer, string[][]> chunks of virtual text, by column

---@param layout MarkdownViewer.Layout
---@param chunks string[][] virtual text
---@param col? integer byte where it goes; after the prefix so far by default
local function decorate(layout, chunks, col)
  col = col or #layout.prefix
  layout.virtual[col] = layout.virtual[col] or {}
  vim.list_extend(layout.virtual[col], chunks)
end

--- Goes through the containers of a line. The markers of the items are used up.
---@param containers MarkdownViewer.Container[]
---@param index integer of the line, 0-based
---@return MarkdownViewer.Layout
local function lay_out(containers, index)
  ---@type MarkdownViewer.Layout
  local layout = {
    prefix = "",
    kept = 0,
    quoted = false,
    highlights = {},
    virtual = { [0] = { { (" "):rep(MARGIN) } } },
  }
  for _, container in ipairs(containers) do
    local col = #layout.prefix
    if container.quote then
      layout.quoted, layout.kept = true, col
      decorate(layout, { { BAR, "MarkdownViewerBorder" } })
    elseif container.marker then
      for _, highlight in ipairs(container.marker.highlights) do
        table.insert(layout.highlights, {
          line = index,
          start_col = col + highlight.start_col,
          end_col = col + highlight.end_col,
          group = highlight.group,
        })
      end
      local shown = container.marker.text:gsub(" +$", "")
      layout.kept = col + #shown
      layout.prefix = layout.prefix .. container.marker.text
      container.marker = nil
    else
      layout.prefix = layout.prefix .. (" "):rep(container.width)
    end
  end
  return layout
end

--- Moves ranges of the content to where it is in the line, and adds them to `out`.
---@param pending (MarkdownViewer.Highlight|MarkdownViewer.Link)[] the page's own, not copied
---@param offset integer
---@param out (MarkdownViewer.Highlight|MarkdownViewer.Link)[]
local function shift(pending, offset, out)
  for _, range in ipairs(pending) do
    range.start_col = range.start_col + offset
    range.end_col = range.end_col + offset
    table.insert(out, range)
  end
end

---@param content string
---@param row integer Source row, 0-based
---@param before? string[][] virtual text before the content
---@param after? string[][] virtual text after it
function Page:emit(content, row, before, after)
  local result = self.result
  local index = #result.lines
  local layout = lay_out(self.containers, index)
  local prefix = layout.prefix
  if before then
    decorate(layout, before)
  end

  local line = prefix .. content
  if content == "" and not before then
    line = line:sub(1, layout.kept)
  end
  result.lines[index + 1] = line
  result.map[index + 1] = row + 1

  vim.list_extend(result.highlights, layout.highlights)
  -- first, so that what is in the quote applies over it
  if layout.quoted and content ~= "" then
    table.insert(
      result.highlights,
      { line = index, start_col = #prefix, end_col = #line, group = "MarkdownViewerQuote" }
    )
  end
  shift(self.pending, #prefix, result.highlights)
  shift(self.pending_links, #prefix, result.links)
  self.pending, self.pending_links = {}, {}

  if after then
    decorate(layout, after, #line)
  end

  if line ~= "" or before or layout.quoted then
    local cols = vim.tbl_keys(layout.virtual)
    table.sort(cols)
    for _, col in ipairs(cols) do
      -- the start of the line goes without `col`
      table.insert(
        result.virtual,
        { line = index, col = col > 0 and col or nil, chunks = layout.virtual[col] }
      )
    end
  end
end

--- Writes the blank lines that go before a block, if there is something above it.
---@param row integer Source row of the block, 0-based
---@param level? integer of a heading
function Page:separate(row, level)
  if #self.result.lines == 0 then
    return
  end
  self:emit("", row)
  if level and level <= 2 then
    self:emit("", row)
  end
end

---@param width integer of the Preview, margin included
---@return MarkdownViewer.Page
function M.new(width)
  return setmetatable({
    result = {
      lines = {},
      links = {},
      headings = {},
      blocks = {},
      highlights = {},
      virtual = {},
      map = {},
    },
    content_width = math.max(width - 2 * MARGIN, 1),
    containers = {},
    pending = {},
    pending_links = {},
  }, Page)
end

return M
