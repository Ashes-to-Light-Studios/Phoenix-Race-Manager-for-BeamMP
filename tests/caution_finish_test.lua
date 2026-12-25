-- Headless test for NO FINISH UNDER CAUTION and race control's +1 / -1 lap, in
-- server/RaceManager/caution.lua.
--
-- A race used to end under the yellow: the leader completed the last lap behind
-- the field and took the checkered at caution speed. With cautionLastLaps N, a
-- lap the leader completes under caution in the last N laps does not count and
-- the race goes a lap further, so it always ends green, with N green laps after
-- the last caution. Race control can also add or take off laps mid-race, never
-- below the lap the leader is on.
--
-- Run from the repo root: lua5.3 tests/caution_finish_test.lua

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
-- A driver reaching a checkpoint, NOW. Only a count that goes UP stamps a
-- split, which is the whole mechanism the gap is built out of -- so every
-- position in this file walks forward, exactly as a car does.
local function at(pid, cp, dist)
  RM_onProgress(pid, string.format('{"lap":%d,"cp":%d,"dist":%.1f}',
    driver(pid).currentLap, cp, dist or 100.0))
end
local function status(pid) return driver(pid) and driver(pid).status end
local function round() lap(1); lap(2); lap(3); seconds(1) end
local function said(pat)
  for _, m in ipairs(chatLog) do if m:find(pat, 1, true) then return true end end
  return false
end

onInit()
RM_onLogin(0, '{"password":"phoenix"}'); RM_onSetReadyCheck(0, '{"on":false}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetTotalLaps(0, '{"laps":10}')

check(lastState.cautionLastLaps == 0, 'off as shipped, like every scoring rule')
RM_onSetCautionLastLaps(1, '{"laps":3}')
check(lastState.cautionLastLaps == 0, 'a driver cannot set it')
RM_onSetCautionLastLaps(0, '{"laps":3}')
check(lastState.cautionLastLaps == 3, 'an admin sets it: caution laps in the last 3 do not count')
RM_onAdjustLaps(0, '{"laps":1}')
check(said('only while a lap race runs') and lastState.sessionLaps == 10,
  'between sessions +1 lap is refused: the race length is the setting for that')

RM_onGenerateGrid(0)
RM_onStartCountdown(0)
RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
check(lastState.phase == 'racing', 'the race is running')
for _ = 1, 6 do round() end
check(driver(1).currentLap == 7, 'six laps in, Alice is on lap 7 of 10')

-- ---------------------------------------------------------------------------
-- A caution on lap 7: official at the leader's crossing, then laps under it
-- ---------------------------------------------------------------------------
RM_onCaution(0)
round()                         -- lap 7: the caution goes official, not a lap under it
check(lastState.caution == true and lastState.sessionLaps == 10,
  'the crossing that makes the caution official is not a lap under it')
round()                         -- lap 8 under caution: inside the last 3
check(lastState.sessionLaps == 11 and lastState.extraLaps == 1,
  'a lap under caution in the last 3 does not count: the race is 11 laps (got '
  .. tostring(lastState.sessionLaps) .. ')')
check(said('Caution lap not counted'), 'and everyone is told')
round(); round()                -- laps 9 and 10 under caution
check(status(1) == 'racing', 'the leader completes lap 10 under caution and is NOT flagged home')
check(lastState.sessionLaps == 13, 'each caution lap adds one: 13 laps')

-- The restart: the leader's crossing that takes the green was a lap under it.
RM_onRestart(0)
round()                         -- lap 11
check(lastState.caution == false, 'green again')
check(lastState.sessionLaps == 14, 'the restart lap was run under caution too: 14 laps')

-- ---------------------------------------------------------------------------
-- Race control: +1 / -1
-- ---------------------------------------------------------------------------
round()                         -- lap 12, Alice on lap 13
RM_onAdjustLaps(1, '{"laps":1}')
check(lastState.sessionLaps == 14, 'a driver cannot change the distance')
chatLog = {}
RM_onAdjustLaps(0, '{"laps":-5}')
check(lastState.sessionLaps == 14 and said('already on lap 13'),
  'never shorter than the lap the leader is on')
RM_onAdjustLaps(0, '{"laps":1}')
check(lastState.sessionLaps == 15 and said('the race is now 15 laps'), 'race control adds a lap, and says so')
RM_onAdjustLaps(0, '{"laps":-2}')
check(lastState.sessionLaps == 13, 'and takes two off, down to the lap the leader is on')
check(lastState.extraLaps == 3, 'the added laps: 4 for the caution, -1 by race control')
round()                         -- lap 13: the finish
check(status(1) == 'finished', 'Alice takes the checkered on lap 13, green')
RM_onAdjustLaps(0, '{"laps":1}')
check(lastState.sessionLaps == 13, 'with the flag out the distance is final')

-- ---------------------------------------------------------------------------
-- A new session starts at the set distance
-- ---------------------------------------------------------------------------
RM_onEndRace(0)
-- Straight into another race, with no Reset between them: GO clears it.
RM_onGenerateGrid(0)
RM_onStartCountdown(0)
for _ = 1, 4 do RM_CountdownTick() end
check(lastState.phase == 'racing' and lastState.sessionLaps == 10 and lastState.extraLaps == nil,
  'the next race is back to 10 laps')
RM_onAdjustLaps(0, '{"laps":2}')
RM_onCaution(0)
check(lastState.sessionLaps == 12 and lastState.cautionPending == true, 'two laps added, and a caution called')
RM_onEndRace(0)
RM_onResetLeaderboard(0)
check(lastState.sessionLaps == 10 and lastState.extraLaps == nil, 'a new session is back to 10 laps')
check(lastState.caution ~= true and lastState.cautionPending ~= true, 'with no caution left on it')

-- Off: the old behaviour, a caution in the last laps adds nothing.
RM_onSetCautionLastLaps(0, '{"laps":0}')
RM_onSetSpectating(0, '{"spectating":true}')
RM_onGenerateGrid(0)
RM_onStartCountdown(0)
RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
for _ = 1, 8 do round() end
RM_onCaution(0)
round(); round()
check(lastState.sessionLaps == 10 and status(1) == 'finished', 'off, the race ends at 10 laps, under caution')

if fails == 0 then
  print(string.format('caution_finish_test: %d checks, 0 failures', checks))
else
  print(string.format('caution_finish_test: %d FAILURES of %d checks', fails, checks))
  os.exit(1)
end
