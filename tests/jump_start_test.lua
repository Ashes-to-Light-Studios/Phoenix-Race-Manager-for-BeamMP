-- Headless test for THE FREE START and the jump start, and the joker on lap 1,
-- in server/RaceManager/main.lua (Lua 5.3, same as BeamMP).
--
-- A free start lets go of the grid at the first countdown number. A client that
-- sees its car roll off before GO reports it, and the server rules at GO: the
-- seconds, or the joker owed twice. The ruling has to wait for GO because GO is
-- where a new session's tallies are set to zero.
--
-- Run from the repo root: lua5.3 tests/jump_start_test.lua

local connected = { [1] = 'Alice', [2] = 'Bob', [3] = 'Cara' }
local lastState, lastChat = nil, nil
local countdowns, notices = {}, {}
local timers = {}

MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (_, msg) lastChat = msg end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (target, event, payload)
    if event == 'RM_Update' then lastState = payload end
    if event == 'RM_Countdown' then countdowns[#countdowns + 1] = payload end
    if event == 'RM_Notice' then notices[#notices + 1] = { to = target, msg = payload.msg } end
  end,
  RemoveVehicle = function () end,
  RegisterEvent = function () end,
  CreateEventTimer = function (name) timers[name] = true end,
  CancelEventTimer = function (name) timers[name] = nil end,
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

-- Rules persist between boots: start from the defaults, not another suite's.
os.remove('Resources/Server/PhoenixRM Server/Data/rules.json')
dofile('server/RaceManager/main.lua')

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end
local function driver(name)
  for _, d in ipairs(lastState.drivers) do
    if d.name == name then return d end
  end
end
local function toldTo(pid, text)
  for _, n in ipairs(notices) do
    if n.to == pid and n.msg:find(text, 1, true) then return true end
  end
  return false
end
local function lap(pid) RM_onLap(pid, '{"lapTime":60}') end
local function lapAll() lap(1); lap(2); lap(3) end

onInit()
RM_onPlayerJoin(1); RM_onPlayerJoin(2); RM_onPlayerJoin(3)
RM_onLogin(1, '{"password":"phoenix"}'); RM_onSetReadyCheck(1, '{"on":false}')

-- The countdown up to its last number; GO is one more tick.
local function toLastNumber(laps)
  RM_onSetTotalLaps(1, '{"laps":' .. laps .. '}')
  RM_onGenerateGrid(1)
  countdowns, notices = {}, {}
  RM_onStartCountdown(1)
  RM_CountdownTick(); RM_CountdownTick()
end
local function endRace()
  RM_onEndRace(1)
  if lastState.phase ~= 'waiting' and lastState.phase ~= 'finished' then RM_onEndRace(1) end
  RM_onResetLeaderboard(1)
end

-- ---------------------------------------------------------------------------
-- As shipped: held to the green, lap 1 closed to the joker
-- ---------------------------------------------------------------------------
check(lastState.freeStart == false, 'the start is held as shipped')
check(lastState.jumpStartPenalty == 'time' and lastState.jumpStartSeconds == 5,
  'a jump start is 5 seconds as shipped')
check(lastState.jokerLap1 == false, 'lap 1 is closed to the joker as shipped')

toLastNumber(3)
check(countdowns[1] and countdowns[1].free == nil, 'a held countdown does not let go of the field')
RM_onJumpStart(2)
RM_CountdownTick()
check(lastState.phase == 'racing', 'GO')
check((driver('Bob').penaltySeconds or 0) == 0, 'a jump report on a held start is ignored')
endRace()

-- ---------------------------------------------------------------------------
-- A free start, jump ruled as time at GO
-- ---------------------------------------------------------------------------
RM_onSetFreeStart(1, '{"enabled":true}')
check(lastState.freeStart == true, 'the admin turns the free start on')
RM_onSetJumpStart(1, '{"mode":"sideways","seconds":7.3}')
check(lastState.jumpStartPenalty == 'time' and lastState.jumpStartSeconds == 7.5,
  'an unknown rule is ignored and the seconds go to the half second')
RM_onSetJumpStart(1, '{"mode":"time","seconds":5}')

toLastNumber(3)
check(countdowns[1] and countdowns[1].free == true, 'each countdown number tells the field it is free')
RM_onJumpStart(2)
RM_onJumpStart(2)
check((driver('Bob').penaltySeconds or 0) == 0, 'nothing goes on before GO')
RM_onSetFreeStart(1, '{"enabled":false}')
check(lastState.freeStart == true, 'the start rule is locked once the countdown runs')
RM_CountdownTick()
check(lastState.phase == 'racing', 'GO')
check(driver('Bob').penaltySeconds == 5, 'the jump is ruled at GO, once: +5s')
check(driver('Bob').cutPen == nil, 'not a skip, for his game to announce as one')
check(toldTo(2, 'JUMP START: +5.0s penalty'), 'and Bob is told')
check((driver('Alice').penaltySeconds or 0) == 0, 'a clean start costs nothing')

-- A report that crossed GO is ruled at once, inside the late window only.
RM_onJumpStart(3)
check(driver('Cara').penaltySeconds == 5, 'a report just after GO is ruled at once')
for _ = 1, 30 do RM_Tick() end
RM_onJumpStart(1)
check((driver('Alice').penaltySeconds or 0) == 0, 'long after GO a report is ignored')
endRace()

-- A countdown called off forgets its jumps.
toLastNumber(3)
RM_onJumpStart(2)
RM_onEndRace(1)
RM_onResetLeaderboard(1)
toLastNumber(3)
RM_CountdownTick()
check((driver('Bob').penaltySeconds or 0) == 0, 'a jump in a countdown called off does not carry over')
endRace()

-- ---------------------------------------------------------------------------
-- Rallycross: the joker owed twice
-- ---------------------------------------------------------------------------
RM_onStartPositionCount(1, '{"count":0,"positions":[],"jokerGates":3}')
RM_onSetJokerEnabled(1, '{"enabled":true}')
RM_onSetJumpStart(1, '{"mode":"joker","seconds":5}')
check(lastState.jumpStartPenalty == 'joker', 'the admin makes a jump start a double joker')

toLastNumber(4)
RM_onJumpStart(2)
RM_CountdownTick()
check(driver('Bob').jokerDue == 2 and (driver('Bob').penaltySeconds or 0) == 0,
  'the jumper owes the joker twice and no seconds')
check(toldTo(2, 'take the joker twice'), 'and is told')
check(driver('Alice').jokerDue == nil, 'everyone else owes it once')

lapAll()
RM_onJokerLap(1, '{"lap":2}')
RM_onJokerLap(2, '{"lap":2}')
RM_onJokerLap(3, '{"lap":2}')
lapAll()
RM_onJokerLap(2, '{"lap":3}')
check((driver('Bob').penaltySeconds or 0) == 0, 'his second run is owed, not an extra')
RM_onJokerLap(3, '{"lap":3}')
check(driver('Cara').penaltySeconds == 30, 'a second run by anyone else is still an extra')
lapAll(); lapAll()
for _ = 1, 70 do RM_Tick() end
check(driver('Bob').status == 'finished', 'both runs taken: classified')
endRace()

-- One run of two at the flag is a missed joker.
toLastNumber(4)
RM_onJumpStart(2)
RM_CountdownTick()
lapAll()
RM_onJokerLap(1, '{"lap":2}'); RM_onJokerLap(2, '{"lap":2}'); RM_onJokerLap(3, '{"lap":2}')
lapAll(); lapAll(); lapAll()
for _ = 1, 70 do RM_Tick() end
check(driver('Bob').status == 'dsq' and driver('Bob').outReason == 'Disqualified - Missed Joker',
  'one run of the two owed is a missed joker at the flag')
check(driver('Alice').status == 'finished', 'one run of one is classified')
endRace()

-- Two laps with lap 1 closed leave room for one run: the seconds instead.
toLastNumber(2)
RM_onJumpStart(2)
RM_CountdownTick()
check(driver('Bob').jokerDue == nil and driver('Bob').penaltySeconds == 5,
  'too few laps for two runs: the seconds')
endRace()

-- ...unless lap 1 is open.
RM_onSetJokerLap1(1, '{"enabled":true}')
check(lastState.jokerLap1 == true, 'the admin opens lap 1 to the joker')
toLastNumber(2)
RM_onJumpStart(2)
RM_CountdownTick()
check(driver('Bob').jokerDue == 2, 'with lap 1 open two laps hold both runs')
RM_onSetJokerLap1(1, '{"enabled":false}')
check(lastState.jokerLap1 == true, 'and lap 1 is locked mid-race')
endRace()

-- No joker lap armed: the seconds.
RM_onSetJokerEnabled(1, '{"enabled":false}')
toLastNumber(3)
RM_onJumpStart(2)
RM_CountdownTick()
check(driver('Bob').penaltySeconds == 5, 'a double joker with no joker lap armed is the seconds')
endRace()

-- Back to the shipped rules, so the next suite boots on them.
RM_onSetJokerLap1(1, '{"enabled":false}')
RM_onSetJumpStart(1, '{"mode":"time","seconds":5}')
RM_onSetFreeStart(1, '{"enabled":false}')
check(lastState.freeStart == false and lastState.jokerLap1 == false, 'rules put back')

if fails == 0 then
  print(string.format('jump_start_test: %d checks, 0 failures', checks))
else
  print(string.format('jump_start_test: %d FAILURES of %d checks', fails, checks))
  os.exit(1)
end
