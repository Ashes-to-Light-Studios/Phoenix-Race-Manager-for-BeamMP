-- Every Discord forum post in docs/forum/ fits in ONE message: Discord refuses
-- past 2,000 characters, and a post split over several is harder to read.
-- No emojis and no em dashes in them either.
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
  -- No emojis: pictographs, the dingbat and symbol blocks, and the emoji
  -- presentation selector that turns a plain symbol into one.
  local emoji = nil
  for _, cp in utf8.codes(text) do
    if cp >= 0x1F000 or (cp >= 0x2600 and cp <= 0x27BF)
       or (cp >= 0x2B00 and cp <= 0x2BFF) or cp == 0xFE0F then
      emoji = cp
      break
    end
  end
  check(emoji == nil, string.format('%s has an emoji (U+%04X)', name, emoji or 0))
  print(string.format('%-24s %4d / %d', name, length, LIMIT))
end

print(string.format('\n%d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
