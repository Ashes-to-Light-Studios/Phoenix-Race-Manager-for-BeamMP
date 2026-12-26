-- Headless test for PITTING UNDER CAUTION in server/RaceManager/caution.lua
-- (caution.pitted, caution.checkPitRejoin, caution.pitRejoinSlot).
--
-- A stop in a stall while the order is frozen gives the car's place up, and it
-- restarts WHERE IT REJOINS THE FIELD: behind every car of its lap that went by
-- while it was stopped, ahead of those that had not reached it. It used to keep
-- its frozen place, every car that drove by it in the pits was told it had
-- passed under caution and to give the place back, and the car rejoined where
-- it had stopped.
--
--   * From the stop to the rejoin the car is out of the pass watch both ways,
--     and passes on it still owed are owed no more.
--   * It rejoins at the first gate it clears after the stop: directly behind
--     the lowest car on the board, of its own lap, ahead of it on the road.
--   * Still in the pits at the green, it is placed from the road then.
--
-- Run from the repo root: lua5.3 tests/caution_pit_test.lua
local connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob', [3] = 'Cara', [4] = 'Dan' }
local lastState = nil
local chatLog   = {}
local resultsText = nil
MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (target, msg) chatLog[#chatLog + 1] = { to = target, msg = msg } end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (target, event, payload)
    if event == 'RM_Update' and target == -1 then lastState = payload end
    if event == 'RM_ResultsFile' then resultsText = payload.text end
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
    local body = s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}')
    return load('return ' .. body)()
  end,
}

local RULES_FILE = 'Resources/Server/PhoenixRM Server/Data/rules.json'
os.remove(RULES_FILE)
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
local function chatTo(pid, text)
  for _, m in ipairs(chatLog) do
    if (pid == nil or m.to == pid) and m.msg:find(text, 1, true) then return m.msg end
  end
  return nil
end
local function chatClear() chatLog = {} end
local function seconds(n)
  for _ = 1, math.floor(n * 10 + 0.5) do RM_Tick() end
end
local function lap(pid) RM_onLap(pid, '{"lapTime":60.0}') end
local function report(pid, lapNum, cp, dist)
  RM_onProgress(pid, string.format('{"lap":%d,"cp":%d,"dist":%.1f}', lapNum, cp, dist))
end
local function pitStop(pid) RM_onPitStop(pid, '{"stall":1}') end
local function order()
  local out = {}
  for _, d in ipairs(lastState.drivers) do
    if not d.spectating then out[#out + 1] = d.id end
  end
  return table.concat(out, ',')
end

onInit()
RM_onLogin(0, '{"password":"phoenix"}'); RM_onSetReadyCheck(0, '{"on":false}')
RM_onSetResultsSave(0, '{"admins":true}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetTotalLaps(0, '{"laps":20}')
RM_onSetPaceLap(0, '{"enabled":false}')
RM_onSetCautionMode(0, '{"mode":"call"}')

-- Alice, Bob, Cara on the lead lap; Dan a lap down.
RM_onGenerateGrid(0)
RM_onStartCountdown(0)
RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
lap(1); lap(2); lap(3); lap(4)
lap(1); lap(2); lap(3)
report(1, 3, 2, 100.0)
report(2, 3, 1, 50.0)
report(3, 3, 1, 300.0)
report(4, 2, 1, 50.0)
seconds(0.5)
check(order() == '1,2,3,4', 'the live order is Alice, Bob, Cara, Dan (got ' .. order() .. ')')

-- ---------------------------------------------------------------------------
-- 1. Not under caution: a stop is only a stop
-- ---------------------------------------------------------------------------
pitStop(2)
check(driver(2).pitRejoin == nil, 'a stop under green gives no place up')

RM_onCaution(0)
check(lastState.caution == true and order() == '1,2,3,4', 'frozen at the call')

-- ---------------------------------------------------------------------------
-- 2. A stop under caution: out of the order, and no pass on it is owed
-- ---------------------------------------------------------------------------
-- Cara goes by Bob before he stops: a pass, owed.
report(3, 3, 2, 150.0)
seconds(1)
check(driver(3).ucPassed == 'Bob', 'Cara passing Bob under caution is a pass (got '
  .. tostring(driver(3).ucPassed) .. ')')

chatClear()
pitStop(2)
check(driver(2).pitRejoin == true, 'Bob pits under caution: out of the order until he rejoins')
check(chatTo(2, 'PITTED UNDER CAUTION: you restart where you rejoin the field') ~= nil,
  'and is told where he restarts')
check(chatTo(0, 'Race control: Bob pitted under caution') ~= nil, 'race control is told')
seconds(0.5)
check(driver(3).ucPassed == nil, 'Cara owes Bob nothing: he was in the pits, not passed')
check(chatTo(3, 'No need to give the place back to Bob: they pitted') ~= nil, 'and she is told')
pitStop(2)
check(#lastState.cautionPasses == 1 and lastState.cautionPasses[1].pitted == true,
  'the pass is kept, marked as not owed')

-- Dan, a lap down, goes by on the road: never a pass on a car in the pits.
report(4, 2, 3, 10.0)
seconds(1)
check(driver(4).ucPassed == nil, 'a car going by a car in the pits passes nobody')

-- ---------------------------------------------------------------------------
-- 3. Rejoining: behind the cars of its lap that went by
-- ---------------------------------------------------------------------------
check(driver(2).pitRejoin == true, 'still in the pits until he clears a gate')
chatClear()
report(2, 3, 2, 190.0)          -- out, through gate 2 behind Alice and Cara
seconds(0.5)
check(driver(2).pitRejoin == nil, 'through the next gate, Bob is back in the order')
check(order() == '1,3,2,4', 'behind Cara, who went by, ahead of Dan a lap down (got '
  .. order() .. ')')
check(chatTo(2, 'REJOINED behind Cara') ~= nil, 'Bob is told where he restarts')
check(chatTo(0, 'Race control: Bob rejoined behind Cara') ~= nil, 'and so is race control')
seconds(1)
check(driver(2).ucPassed == nil and driver(3).ucPassed == nil, 'nobody owes anybody')

-- The leader pits and comes out still ahead of the field: P1 is still his.
pitStop(1)
report(1, 3, 3, 100.0)
seconds(0.5)
check(order() == '1,3,2,4', 'out ahead of everybody, Alice keeps the lead (got ' .. order() .. ')')
check(chatTo(1, 'REJOINED at the head of your lap') ~= nil, 'and is told so')

-- ---------------------------------------------------------------------------
-- 4. Still in the pits at the green: placed from the road
-- ---------------------------------------------------------------------------
report(2, 3, 3, 50.0)           -- Bob closes up past Cara's gate...
pitStop(3)                      -- ...as Cara stops
chatClear()
RM_onSetFlag(0, '{"flag":"green"}')
check(lastState.caution == false, 'the green falls with Cara still in the pits')
check(chatTo(3, 'REJOINED behind Bob') ~= nil, 'she is placed behind Bob, who went by')
check(driver(3).pitRejoin == nil, 'and nothing of it outlives the caution')

-- ---------------------------------------------------------------------------
-- 5. Pit entry to pit exit, where the cars say they are in the pit lane
-- ---------------------------------------------------------------------------
local function lane(pid, lapNum, cp, dist, inside)
  RM_onProgress(pid, string.format('{"lap":%d,"cp":%d,"dist":%.1f,"pit":%s}', lapNum, cp, dist, tostring(inside)))
end
-- Alice, Bob, Cara one behind the other on the lead lap.
lane(1, 3, 4, 100, false); lane(2, 3, 4, 200, false); lane(3, 3, 4, 300, false)
seconds(1)
RM_onCaution(0)
check(order() == '1,2,3,4', 'frozen again (got ' .. order() .. ')')
chatClear()
lane(2, 3, 4, 150, true)
seconds(0.5)
check(driver(2).pitRejoin == true, 'through the pit entry, Bob is out of the order before he stops')
lane(1, 3, 5, 50, false); seconds(0.5)
lane(3, 3, 5, 100, false)
seconds(1)
check(driver(3).ucPassed == nil, 'Cara goes by him and owes nothing')
lane(2, 3, 5, 200, true)
seconds(0.5)
check(driver(2).pitRejoin == true, 'a checkpoint inside the pit lane does not put him back')
lane(2, 3, 5, 150, false)
seconds(0.5)
check(driver(2).pitRejoin == nil and order() == '1,3,2,4',
  'the pit exit does: he drove through and lost the place (got ' .. order() .. ')')
-- A short cut through the pits gains nothing.
lane(2, 3, 5, 140, true); seconds(0.5)
lane(2, 3, 6, 10, false); seconds(0.5)
check(order() == '1,3,2,4', 'out ahead of cars that stayed out, he is still behind them (got ' .. order() .. ')')
seconds(1)
check(driver(2).ucPassed == 'Alice, Cara', 'and is told to let them by (got ' .. tostring(driver(2).ucPassed) .. ')')
-- In the lane as the green falls: placed once, from the road.
lane(1, 3, 6, 100, true)
seconds(0.5)
chatClear()
RM_onSetFlag(0, '{"flag":"green"}')
check(driver(1).pitRejoin == nil, 'in the pit lane at the green, placed then')
local said = 0
for _, m in ipairs(chatLog) do
  if m.to == 1 and m.msg:find('PITTED UNDER CAUTION', 1, true) then said = said + 1 end
end
check(said == 0, 'and not sent back into the pits by it')

RM_onEndRace(0)
if lastState.phase ~= 'waiting' and lastState.phase ~= 'finished' then RM_onEndRace(0) end
check(resultsText and resultsText:find('Pitted under caution 1: Bob, lap 3, rejoined behind Cara', 1, true) ~= nil,
  'the results file lists each stop under caution and where the car rejoined: '
    .. tostring(resultsText and resultsText:match('[^\n]*Pitted under[^\n]*')))
check(resultsText and resultsText:find('rejoined at the head of their lap', 1, true) ~= nil,
  'including a car that came out in front')
check(resultsText and resultsText:find('Passed under caution: Cara on Bob, lap 3 (not owed: pitted)', 1, true) ~= nil,
  'and a pass on a car that pitted as not owed')

check(resultsText and resultsText:find('Drove through the pits under caution 2: Bob, lap 3, rejoined behind Cara', 1, true) ~= nil,
  'a drive through is listed as one')

print(string.format('caution_pit_test: %d checks, %d failures', checks, fails))
os.remove(RULES_FILE)
if fails > 0 then os.exit(1) end
