-- Headless test for the shared file helpers (server/RaceManager/disk.lua) and
-- the process ones the full install adds (hosttools.lua).
--
--   * Loading either alone defines nothing.
--   * A write is read back: one that came up short is a failure, tried again
--     only as often as asked.
--   * A job starts through the module's own process calls, from its own folder,
--     and one that does not start says so.
--
-- Run from the repo root: lua5.3 tests/disk_test.lua

local check, done = dofile('tests/lib/check.lua')('disk_test')
package.path = 'server/RaceManager/?.lua;' .. package.path

local before = {}
for k in pairs(_G) do before[k] = true end
local disk, tools = require('disk'), require('hosttools')
for k in pairs(_G) do check(before[k], 'they define no globals (got ' .. tostring(k) .. ')') end

-- ---------------------------------------------------------------------------
-- 1. Files
-- ---------------------------------------------------------------------------
check(disk.under('', 'a/b') == 'a/b', 'on a server a path is its own')
check(disk.under('scratch', 'a/b') == 'scratch/a/b', 'in a test it is under the scratch folder')
check(disk.under('scratch', '/a') == '/a' and disk.under('scratch', 'C:/a') == 'C:/a', 'unless it is absolute')

local PATH = os.tmpname()
local BYTES = 'one\r\ntwo\n\0three'
check(disk.write(PATH, BYTES) and disk.read(PATH) == BYTES, 'bytes go in and come out as they were')
check(disk.exists(PATH), 'the file is there')
os.remove(PATH)
check(not disk.exists(PATH) and disk.read(PATH) == nil, 'and then it is not')
check(disk.write('no/such/folder/x', 'a') == false, 'a folder that is not there is a failure, not an error')

-- A full disk: the write says yes and the file is short.
do
  local realOpen, opened, short, waits = io.open, 0, 0, 0
  io.open = function (path, mode)
    if mode ~= 'wb' then return realOpen(path, mode) end
    opened = opened + 1
    local f = assert(realOpen(path, mode))
    if opened > short then return f end
    return { write = function () f:write('sh'); return f end, close = function () f:close() end }
  end
  local realPause = disk.pause
  disk.pause = function () waits = waits + 1 end

  short = 1
  check(disk.write(PATH, BYTES) == false and opened == 1, 'a short write is a failure, tried once')
  opened, short = 0, 2
  check(disk.write(PATH, BYTES, 4) and opened == 3 and waits == 2, 'or tried again until it is whole')
  opened, short, waits = 0, 9, 0
  check(disk.write(PATH, BYTES, 4) == false and opened == 4 and waits == 3, 'and given up after the last try')
  io.open, disk.pause = realOpen, realPause
  os.remove(PATH)
end

-- ---------------------------------------------------------------------------
-- 2. Jobs
-- ---------------------------------------------------------------------------
local ran, asked, says = {}, 0, true
local function module(root)
  return {
    paths = { root = root },
    sys = {
      execute = function (cmd) ran[#ran + 1] = cmd; return says end,
      popen = function ()
        asked = asked + 1
        return { read = function () return 'C:\\BeamMP Server\r' end, close = function () end }
      end,
    },
  }
end

local M = module('')
check(tools.folder(M) == 'C:/BeamMP Server', 'the folder, with forward slashes and no line end')
check(tools.folder(M) == 'C:/BeamMP Server' and asked == 1, 'asked for once')
check(tools.folder(module('/scratch')) == '/scratch' and asked == 1, "a test's folder is not asked for")
M = module('')
M.sys.popen = function () error('no shell here') end
check(tools.folder(M) == nil, 'a host that refuses: no folder, no error')

M = module('')
check(tools.spawn(M, "/srv/it's/post.sh", '/srv') == true and #ran == 1, 'a job is started once')
check(ran[1]:find(tools.native("it''s/post.sh"), 1, true) or ran[1]:find("it'\\''s/post.sh", 1, true),
  'with its path quoted (got ' .. ran[1] .. ')')
says = nil
check(tools.spawn(M, '/srv/post.sh', '/srv') == false, 'one that does not start says so')
M.sys.execute = function () error('no process here') end
check(tools.spawn(M, '/srv/post.sh', '/srv') == false, 'and so does a host that refuses')

done()
