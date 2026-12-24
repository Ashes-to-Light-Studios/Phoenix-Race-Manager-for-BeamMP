-- Headless test for ending a cup, in server/RaceManager/main.lua.
--
-- End Cup, and Start New Cup over a paused one, throw away a season's points.
--   * a moderator can do neither while there are points to lose
--   * the cup is written to a file of its own first, and one that cannot be
--     written stops it: the points stay
--   * that file put back as cup.json is the cup again
--   * a cup with nothing in it asks for nothing and leaves no file
--
-- Run from the repo root: lua tests/cup_keep_test.lua

local DATA = 'Resources/Server/PhoenixRM Server/Data'
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

-- 1 the owner, 2 the race director.
local connected = { [1] = 'Owner', [2] = 'Director' }
local sent, chat = {}, {}
MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (target, msg) chat[#chat + 1] = { target = target, msg = msg } end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (target, event, payload)
    sent[#sent + 1] = { target = target, event = event, payload = payload }
  end,
  RegisterEvent = function () end,
  CreateEventTimer = function () end,
  CancelEventTimer = function () end,
  RemoveVehicle = function () end,
  Settings = { Map = 0 },
  Get = function () return '/levels/gridmap_v2/info.json' end,
}
Util = {
  JsonEncode = function (t) return t end,
  JsonDecode = function (s)
    local f = load('return ' .. s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}'))
    if not f then error('json: parse failed', 0) end
    return f()
  end,
}

-- The files the server opens to write, and a switch to refuse the kept cups.
local realOpen = io.open
local kept, refuse = {}, false
io.open = function (path, mode)
  if mode == 'w' and path:find('/cups/', 1, true) then
    if refuse then return nil, 'disk full' end
    kept[#kept + 1] = path
  end
  return realOpen(path, mode)
end
local function read(path)
  local f = realOpen(path, 'r')
  if not f then return nil end
  local s = f:read('*a'); f:close(); return s
end
local function denied(pid)
  local n = 0
  for _, s in ipairs(sent) do if s.event == 'RM_Denied' and s.target == pid then n = n + 1 end end
  return n
end
local function said(needle, target)
  for _, c in ipairs(chat) do
    if c.target == target and c.msg:find(needle, 1, true) then return true end
  end
  return false
end
local function cupFile() return read(DATA .. '/cup.json') or '' end

local function boot()
  sent, chat = {}, {}
  dofile('server/RaceManager/main.lua')
  onInit()
  RM_onPlayerJoin(1); RM_onPlayerJoin(2)
  RM_onLogin(1, '{"password":"phoenix"}')
  RM_onChangePassword(1, '{"password":"tuesday","role":"moderator"}')
  RM_onLogin(2, '{"password":"tuesday"}')
  RM_onSetReadyCheck(1, '{"on":false}')
end

local function race()
  RM_onSetTotalLaps(1, '{"laps":1}')
  RM_onGenerateGrid(1)
  RM_onStartCountdown(1)
  for _ = 1, 3 do RM_CountdownTick() end
  RM_onLap(1, '{"lapTime":60}'); RM_onLap(2, '{"lapTime":61}')
  RM_onEndRace(1)
end

boot()

-- ---------------------------------------------------------------------------
-- 1. Nothing to lose, nothing to ask for
-- ---------------------------------------------------------------------------
RM_onCupStart(2, '{"name":"Spring"}')
check(cupFile():find('Spring', 1, true) ~= nil, 'a moderator starts a cup when none is running')
RM_onCupReset(2)
check(denied(2) == 0 and not cupFile():find('Spring', 1, true),
  'and ends one that has scored nothing')
check(#kept == 0, 'an empty cup leaves no file')

-- ---------------------------------------------------------------------------
-- 2. With points in it, a moderator can do neither
-- ---------------------------------------------------------------------------
RM_onCupStart(1, '{"name":"Winter Series"}')
race()
local full = cupFile()
check(full:find('"round":%s*1') ~= nil and full:find('Owner', 1, true) ~= nil, 'a round is banked')
RM_onCupReset(2)
check(cupFile() == full, 'End Cup from a moderator changes nothing')
check(denied(2) == 1, 'and is refused on the tier, which keeps them logged in')
RM_onCupStart(2, '{"name":"Mine"}')
check(cupFile() == full, 'nor does Start New Cup over it')
check(denied(2) == 2, 'refused the same way')
check(#kept == 0, 'and neither writes a copy')

-- ---------------------------------------------------------------------------
-- 3. No copy, no ending
-- ---------------------------------------------------------------------------
refuse = true
RM_onCupReset(1)
check(cupFile() == full, 'a cup whose copy cannot be written is not ended')
check(said('NOT ended', 1), 'and the admin is told why')
RM_onCupStart(1, '{"name":"Next"}')
check(cupFile() == full, 'nor started over')
refuse = false

-- ---------------------------------------------------------------------------
-- 4. Ended, kept, and put back
-- ---------------------------------------------------------------------------
RM_onCupReset(1)
check(not cupFile():find('Owner', 1, true), 'an admin ends it')
check(#kept == 1 and kept[1]:find('Winter_Series.json', 1, true) ~= nil,
  'and it is kept under its name: ' .. tostring(kept[1]))
check(read(kept[1]) == full, 'the copy is the cup as it stood')
check(said(kept[1], 1), 'the admin is told where')

local f = realOpen(DATA .. '/cup.json', 'w'); f:write(read(kept[1])); f:close()
boot()
RM_onCupSetEnabled(1, '{"enabled":true}')
check(cupFile() == full, 'copied back as cup.json, it is the cup again')

-- Two in one second, the same name: neither writes over the other.
os.date = function () return '2026-12-24_20-00-00' end
RM_onCupStart(1, '{"name":"Winter Series"}')
race()
RM_onCupReset(1)
check(#kept == 3 and kept[2] ~= kept[3] and read(kept[2]) ~= nil and read(kept[3]) ~= nil,
  'two cups ended in one second are two files')

if fails == 0 then
  print('cup_keep_test: ' .. checks .. ' checks, 0 failures')
else
  print('cup_keep_test: ' .. fails .. ' FAILURES of ' .. checks .. ' checks')
  os.exit(1)
end
