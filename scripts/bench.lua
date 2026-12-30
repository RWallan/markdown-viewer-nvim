--- Times the Rendering of 1,000-line Sources and fails when one is over the limit. The goal of
--- the spec is 50 ms; the default limit is far above it, so that a slow machine does not fail.
--- With BASE, the lua/ of that revision is timed on the same documents, to tell what the code
--- costs apart from what the documents do.
dofile("scripts/minimal_init.lua")

-- set in the child that times another revision
if vim.env.BENCH_ROOT then
  vim.opt.runtimepath:prepend(vim.env.BENCH_ROOT)
end

local render = require("markdown-viewer.render").render

local LINES, WIDTH, RUNS = 1000, 80, 5
local limit = tonumber(vim.env.LIMIT) or 250

local example = vim.fn.readfile("tests/fixtures/example.md")
local document = {}
while #document < LINES do
  vim.list_extend(document, example)
  -- or the last line of a copy would join the first of the next
  document[#document + 1] = ""
end

--- The worst case for inline text: one paragraph, formatted all over.
local paragraph = {}
for index = 1, LINES do
  paragraph[index] = "some **bold** and *italic* `code` &amp; \\* text here"
end

local cases = {
  { name = "example document", source = vim.list_slice(document, 1, LINES) },
  { name = "one dense paragraph", source = paragraph },
}

---@return table<string, number> times by case name, in milliseconds
local function measure()
  local times = {}
  for _, case in ipairs(cases) do
    -- the fastest run is the one least disturbed by the rest of the machine
    local best = math.huge
    for _ = 1, RUNS do
      local start = vim.uv.hrtime()
      render(case.source, WIDTH)
      best = math.min(best, (vim.uv.hrtime() - start) / 1e6)
    end
    times[case.name] = best
  end
  return times
end

---@param command string[]
---@param options table for `vim.system`
---@return string stdout
local function run(command, options)
  local result = vim.system(command, options):wait()
  assert(result.code == 0, result.stderr)
  return result.stdout
end

--- Times of the code in `root`, from a new Neovim.
---@param root string
local function time_root(root)
  local output = run({ vim.v.progpath, "--clean", "-l", "scripts/bench.lua" }, {
    env = { BASE = "", BENCH_ROOT = root, LIMIT = "1000000" },
  })
  local times = {}
  -- `nvim -l` writes to stdout with "\r\n" on some systems
  for name, time in output:gmatch("([^\r\n]-)%s+([%d.]+) ms") do
    times[name] = tonumber(time)
  end
  return times
end

--- Times the working tree and the revision `base` in turns, so that both get the same machine.
---@param base string
---@return table<string, number> current
---@return table<string, number> before
local function compare(base)
  local ROUNDS = 5
  local root = vim.fn.tempname()
  vim.fn.mkdir(root, "p")
  run({ "tar", "-xf", "-", "-C", root }, { stdin = run({ "git", "archive", base, "lua" }, {}) })

  local current, before = {}, {}
  local function keep_best(best, times)
    for name, time in pairs(times) do
      best[name] = math.min(best[name] or math.huge, time)
    end
  end
  for _ = 1, ROUNDS do
    keep_best(before, time_root(root))
    keep_best(current, time_root(assert(vim.uv.cwd())))
  end
  vim.fn.delete(root, "rf")
  return current, before
end

local base = vim.env.BASE ~= "" and vim.env.BASE or nil
local times, before = nil, {}
if base then
  times, before = compare(base)
else
  times = measure()
end

local over = false
for _, case in ipairs(cases) do
  local time = times[case.name]
  over = over or time > limit
  local compared = ""
  if before[case.name] then
    local old = before[case.name]
    compared = ("  (%s: %.1f ms, %+.1f)"):format(base, old, time - old)
  end
  io.write(("%-20s %6.1f ms%s\n"):format(case.name, time, compared))
end

if over then
  io.write(("over the limit of %d ms\n"):format(limit))
  os.exit(1)
end
