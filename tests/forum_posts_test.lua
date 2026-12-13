-- Every Discord forum post in docs/forum/ fits in ONE message: Discord refuses
-- past 2,000 characters, and a post split over several is harder to read.
-- Run from the repo root: lua tests/forum_posts_test.lua

local LIMIT = 2000

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local windows = package.config:sub(1, 1) == '\\'
local list = io.popen(windows and 'dir /b "docs\\forum\\*.md"' or 'ls docs/forum')
local names = {}
for name in list:lines() do
  name = name:match('[^/\\]+$')
  if name:match('%.md$') and name ~= 'README.md' then names[#names + 1] = name end
end
list:close()
check(#names > 0, 'docs/forum has posts')

for _, name in ipairs(names) do
  local f = io.open('docs/forum/' .. name, 'rb')
  local text = f:read('a')
  f:close()
  -- What gets pasted: Discord drops the trailing newline, and a Windows
  -- checkout's carriage returns are not characters to it.
  text = text:gsub('\r\n', '\n'):gsub('%s+$', '')
  local length = utf8.len(text) or #text
  check(length <= LIMIT, string.format('%s is %d characters, over the %d of one message',
    name, length, LIMIT))
  check(not text:find('\226\128\148', 1, true), name .. ' has an em dash')
  print(string.format('%-24s %4d / %d', name, length, LIMIT))
end

print(string.format('\n%d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
