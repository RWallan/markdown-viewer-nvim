--- Links as text: finding bare URLs, naming the anchors of headings and telling what a
--- destination is. Nothing here touches windows or files.
local M = {}

---@class MarkdownViewer.Destination
---@field kind "url"|"anchor"|"file"
---@field url? string
---@field path? string
---@field anchor? string without the "#"

--- What can come right before a bare URL, besides spaces and the start of the text.
local BEFORE_URL = "[%s%*_~%(%[\"']"
local URL_STARTS = { "[Hh][Tt][Tt][Pp][Ss]?://", "[Ww][Ww][Ww]%." }

---@param url string
---@param open string
---@param close string
local function unbalanced(url, open, close)
  local _, opened = url:gsub("%" .. open, "")
  local _, closed = url:gsub("%" .. close, "")
  return url:sub(-1) == close and closed > opened
end

--- Punctuation at the end belongs to the sentence, not to the URL.
---@param url string
local function trim_url(url)
  while true do
    local trimmed = url:gsub("[%?!%.,:;%*_~'\"\\]+$", "")
    if unbalanced(trimmed, "(", ")") or unbalanced(trimmed, "[", "]") then
      trimmed = trimmed:sub(1, -2)
    end
    if trimmed == url then
      return url
    end
    url = trimmed
  end
end

--- Byte ranges (0-based, end exclusive) of the bare URLs in `text`, in order.
---@param text string
---@return { start_col: integer, end_col: integer }[]
function M.find_urls(text)
  local found = {}
  for _, pattern in ipairs(URL_STARTS) do
    local init = 1
    while true do
      local first, last = text:find(pattern, init)
      if not first then
        break
      end
      local url = trim_url(text:match("^[^%s<]*", first))
      local before = text:sub(first - 1, first - 1)
      -- something has to come after the scheme or the "www."
      if (first == 1 or before:match(BEFORE_URL)) and #url > last - first + 1 then
        found[#found + 1] = { start_col = first - 1, end_col = first - 1 + #url }
        init = first + #url
      else
        init = last + 1
      end
    end
  end
  table.sort(found, function(left, right)
    return left.start_col < right.start_col
  end)
  -- `http://www.` is found twice
  local outer, done = {}, 0
  for _, url in ipairs(found) do
    if url.start_col >= done then
      outer[#outer + 1] = url
      done = url.end_col
    end
  end
  return outer
end

--- The anchor of a heading, as GitHub and VS Code name it.
---@param text string what the heading shows
---@return string
function M.slug(text)
  local chars = vim.fn.split(vim.fn.tolower(vim.trim(text)), "\\zs")
  local kept = vim.tbl_filter(function(char)
    -- 2 is a word character; above 3 are other scripts
    local class = vim.fn.charclass(char)
    return char == " " or char == "-" or char == "_" or class == 2 or class > 3
  end, chars)
  return (table.concat(kept):gsub(" ", "-"))
end

--- Repeated headings get "-1", "-2" and so on.
---@param slug string
---@param used table<string, true> updated with the result
function M.unique(slug, used)
  local result, count = slug, 0
  while used[result] do
    count = count + 1
    result = slug .. "-" .. count
  end
  used[result] = true
  return result
end

--- Reference labels match whatever their case and spacing.
---@param label string without the brackets
function M.label(label)
  return vim.fn.tolower(vim.trim((label:gsub("%s+", " "))))
end

--- `vim.uri_decode` is deprecated in 0.13 and its replacement is not in 0.12.
---@param value string
local function percent_decode(value)
  return (value:gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

---@param url string
---@return MarkdownViewer.Destination
function M.destination(url)
  if url:sub(1, 1) == "#" then
    return { kind = "anchor", anchor = percent_decode(url:sub(2)) }
  end
  if url:match("^[Ww][Ww][Ww]%.") then
    return { kind = "url", url = "http://" .. url }
  end
  if url:sub(1, 2) == "//" then
    return { kind = "url", url = "https:" .. url }
  end
  -- two characters or more: one letter is a Windows drive
  if url:match("^%a[%w+.-]+:") then
    return { kind = "url", url = url }
  end
  local path, anchor = url:match("^([^#]*)#?(.*)$")
  return {
    kind = "file",
    path = percent_decode(path),
    anchor = anchor ~= "" and percent_decode(anchor) or nil,
  }
end

return M
