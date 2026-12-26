-- Headless test for GREEN-WHITE-CHECKERED and the flags a caution holds back,
-- in server/RaceManager/caution.lua.
--
-- With gwcAttempts N, a caution that would end the race goes on: under it the
-- distance stays two laps past the leader, so the restart leaves a green lap
-- and a white flag lap. A green that does so uses an attempt; a caution before
-- the white is another; after the Nth the race can end under caution. A
-- caution after the white ends the race as before.
--
-- The two bugs this came with: the client waved the checkered every caution
-- lap (the server extends the distance only at the crossing), and a restart
-- whose green fell short of the line made that crossing green, so the race
-- ended at the restart.
--
-- Run from the repo root: lua5.3 tests/gwc_test.lua

local connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob', [3] = 'Cara' }
local lastState = nil
local chatLog   = {}
local timers    = {}

MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (target, msg) chatLog[#chatLog + 1] = msg end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (target, event, payload)
    if event == 'RM_Update' then lastState = payload end
  end,
  RegisterEvent = function () end,
  CreateEventTimer = function (name) timers[name] = true end,
  CancelEventTimer = function (name) timers[name] = nil end,
  RemoveVehicle = function () end,
  Settings = { Map = 0 },
  Get = function () return '/levels/gridmap_v2/info.json' end,
}

Util = {
  JsonEncode = function (t) return t end,
  JsonDecode = function (s)
    local body = s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}')
    return load('return ' .. body)()
  end,
}

-- Rules outlive a boot (rules.lua): start from config.json's, not the last test's.
os.remove('Resources/Server/PhoenixRM Server/Data/rules.json')
dofile('server/RaceManager/main.lua')

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end
local function driver(pid)
  for _, d in ipairs(lastState.drivers) do
    if d.id == pid then return d end
  end
end
local function seconds(n)
  for _ = 1, math.floor(n * 10) do RM_Tick() end
end
local function lap(pid) RM_onLap(pid, '{"lapTime":60.0}') end
local function status(pid) return driver(pid) and driver(pid).status end
local function round() lap(1); lap(2); lap(3); seconds(1) end
local function said(pat)
  for _, m in ipairs(chatLog) do if m:find(pat, 1, true) then return true end end
  return false
end
local function laps() return lastState.sessionLaps end
local function alice() return driver(1).currentLap end
-- The leader on the last leg, half a meter from the line: restartWatch drops
-- the green there, short of the crossing.
local function nearLine()
  RM_onProgress(1, string.format('{"lap":%d,"cp":2,"dist":0.5}', alice()))
  seconds(0.5)
end
local function newRace()
  RM_onEndRace(0)
  RM_onResetLeaderboard(0)
  RM_onSetSpectating(0, '{"spectating":true}')
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
  chatLog = {}
end

onInit()
RM_onLogin(0, '{"password":"phoenix"}'); RM_onSetReadyCheck(0, '{"on":false}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
-- A saved layout gives race.slotCount, which restartWatch needs.
local cps = '[{"x":0,"y":0,"z":0,"hx":0,"hy":1},'
  .. '{"x":100,"y":0,"z":0,"hx":1,"hy":0},'
  .. '{"x":100,"y":100,"z":0,"hx":0,"hy":-1}]'
RM_onSaveLayout(0, '{"name":"Oval","width":20,"checkpoints":' .. cps .. '}')
RM_onLoadLayout(0, '{"name":"Oval"}')
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetTotalLaps(0, '{"laps":10}')

check(lastState.gwcAttempts == 0, 'off as shipped')
RM_onSetGwcAttempts(1, '{"attempts":2}')
check(lastState.gwcAttempts == 0, 'a driver cannot set it')
RM_onSetGwcAttempts(0, '{"attempts":99}')
check(lastState.gwcAttempts == 10, 'clamped to 10')
RM_onSetGwcAttempts(0, '{"attempts":2}')
check(lastState.gwcAttempts == 2, 'an admin sets two attempts')

RM_onGenerateGrid(0)
RM_onStartCountdown(0)
RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
check(lastState.phase == 'racing', 'the race is running')
for _ = 1, 6 do round() end
check(alice() == 7, 'six laps in, Alice is on lap 7 of 10')

-- ---------------------------------------------------------------------------
-- 1. Two attempts, both spoiled, then a finish under caution
-- ---------------------------------------------------------------------------
RM_onCaution(0)
check(lastState.flagsHeld == true, 'racing back to the line, the white and checkered are held')
round()                         -- lap 7: official, Alice on 8
check(lastState.caution == true and laps() == 10, 'two laps left past lap 8: nothing to add yet')
round()                         -- lap 8 under caution, Alice on 9
check(laps() == 11 and lastState.extraLaps == 1,
  'the distance stays two past the leader: 11 laps (got ' .. tostring(laps()) .. ')')
check(said('GREEN-WHITE-CHECKERED: the race is now 11 laps'), 'and everyone is told')
check(lastState.flagsHeld == true and laps() - alice() == 2,
  'no white or checkered on a lap under it')
round()                         -- lap 9 under caution, Alice on 10
check(laps() == 12, 'each caution lap adds one: 12')

RM_onRestart(0)
round()                         -- lap 10: the green at the line
check(lastState.caution == false and laps() == 12, 'green at lap 10, still 12 laps')
check(lastState.gwcTried == 1 and said('attempt 1 of 2'), 'that green is attempt 1 of 2')
check(lastState.flagsHeld == nil and alice() == laps() - 1, 'the white flag is next time by')

-- A caution on the green lap, before the white: another attempt.
RM_onCaution(0)
round()                         -- lap 11: official, Alice on 12
check(laps() == 14 and status(1) == 'racing', 'before the white, the race goes on: 14 laps')
RM_onRestart(0)
round()                         -- lap 12: the green
check(lastState.gwcTried == 2 and said('Last attempt'), 'attempt 2 of 2, and it is the last')
check(laps() == 14, 'a green lap and a white flag lap: 14')

chatLog = {}
RM_onCaution(0)
round()                         -- lap 13: official, Alice on 14
check(laps() == 14 and said('all 2 attempts used'), 'out of attempts, the race is not extended')
check(lastState.flagsHeld == nil, 'so the white and checkered wave under the yellow')
round()                         -- lap 14 under caution
check(status(1) == 'finished', 'the race ends under caution')

-- ---------------------------------------------------------------------------
-- 2. A caution after the white ends the race, either rule
-- ---------------------------------------------------------------------------
newRace()
for _ = 1, 9 do round() end
check(alice() == 10, 'Alice has the white, on lap 10 of 10')
RM_onCaution(0)
check(lastState.flagsHeld == nil, 'called on the last lap, nothing is held')
round()
check(laps() == 10 and status(1) == 'finished', 'racing back: the race ends at the line')

RM_onEndRace(0)
RM_onSetCautionMode(0, '{"mode":"call"}')
check(lastState.cautionMode == 'call', 'freeze at the call')
newRace()
for _ = 1, 9 do round() end
RM_onCaution(0)
check(lastState.caution == true and laps() == 10, 'frozen at the call on the last lap: not extended')
round()
check(status(1) == 'finished', 'and the race ends at the line')

-- Frozen on lap 9, before the white: lap 9 is green until the call, and the
-- leader runs lap 9 under it, so the distance goes to 11.
newRace()
for _ = 1, 8 do round() end
RM_onCaution(0)
check(laps() == 11, 'frozen before the white: 11 laps (got ' .. tostring(laps()) .. ')')
RM_onEndRace(0)
RM_onSetCautionMode(0, '{"mode":"line"}')
check(lastState.cautionMode == 'line', 'racing back to the line again')

-- ---------------------------------------------------------------------------
-- 3. The green short of the line (restartWatch)
-- ---------------------------------------------------------------------------
-- Green-white-checkered: the restart crossing is still the caution's lap.
RM_onSetGwcAttempts(0, '{"attempts":1}')
newRace()
for _ = 1, 8 do round() end
RM_onCaution(0)
round()                         -- lap 9: official, Alice on 10
check(laps() == 12, 'two past the leader: 12')
RM_onRestart(0)
nearLine()
check(lastState.caution == false and said('attempt 1 of 1'), 'the green falls short of the line')
round()                         -- lap 10
check(laps() == 12 and alice() == 11 and lastState.flagsHeld == nil,
  'one green lap, then the white: 12 laps')
round(); round()
check(status(1) == 'finished' and laps() == 12, 'checkered at 12')

-- No finish under caution: the restart used to end the race.
RM_onSetGwcAttempts(0, '{"attempts":0}')
RM_onSetCautionLastLaps(0, '{"laps":1}')
newRace()
for _ = 1, 8 do round() end
RM_onCaution(0)
round()                         -- lap 9: official
round()                         -- lap 10 under caution: not counted
check(laps() == 11 and alice() == 11, 'Alice on lap 11 of 11 under caution')
check(lastState.flagsHeld == true, 'so the checkered is held on this approach')
RM_onRestart(0)
nearLine()
check(lastState.caution == false, 'green just short of the line')
lap(1)                          -- lap 11: run under caution
check(status(1) == 'racing' and laps() == 12,
  'the restart lap is a caution lap: the race does not end at the green (got '
    .. tostring(status(1)) .. ', ' .. tostring(laps()) .. ' laps)')
lap(2); lap(3); seconds(1)
round()
check(status(1) == 'finished' and laps() == 12, 'one green lap, then the checkered')

-- The rule it replaces: off while green-white-checkered is on.
RM_onSetGwcAttempts(0, '{"attempts":3}')
RM_onSetCautionLastLaps(0, '{"laps":5}')
newRace()
for _ = 1, 4 do round() end
RM_onCaution(0)
round(); round()                -- lap 6 under caution, Alice on 7
check(laps() == 10, 'green-white-checkered on, the last-laps rule adds nothing')

if fails == 0 then
  print(string.format('gwc_test: %d checks, 0 failures', checks))
else
  print(string.format('gwc_test: %d FAILURES of %d checks', fails, checks))
  os.exit(1)
end
