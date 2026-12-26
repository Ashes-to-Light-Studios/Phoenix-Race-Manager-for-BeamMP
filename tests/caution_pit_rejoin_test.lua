-- Headless test for WHERE A CAR REJOINS after the pits under a caution, in
-- server/RaceManager/caution.lua (caution.checkPitRejoin, caution.pitPlaceKnown,
-- caution.pitRejoinSlot), and what outlives the visit. caution_pit_test.lua
-- covers the ordinary stop; each case here starts its own race.
--
-- Run from the repo root: lua5.3 tests/caution_pit_rejoin_test.lua
local connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob', [3] = 'Cara', [4] = 'Dan' }
local lastState, chatLog, resultsText = nil, {}, nil
MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (target, msg) chatLog[#chatLog + 1] = { to = target, msg = msg } end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  GetPlayerVehicles = function () return { [0] = 'x' } end,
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
local function lane(pid, lapNum, cp, dist, inside)
  RM_onProgress(pid, string.format('{"lap":%d,"cp":%d,"dist":%.1f,"pit":%s}', lapNum, cp, dist, tostring(inside)))
end
local function pitStop(pid) RM_onPitStop(pid, '{"stall":1}') end
local function order()
  local out = {}
  for _, d in ipairs(lastState.drivers) do
    if not d.spectating then out[#out + 1] = d.id end
  end
  return table.concat(out, ',')
end
local function results()
  RM_onEndRace(0)
  if lastState.phase ~= 'waiting' and lastState.phase ~= 'finished' then RM_onEndRace(0) end
  return resultsText or ''
end
-- A race under way: Alice, Bob and Cara on lap 3, Dan a lap down.
local function newRace()
  os.remove(RULES_FILE)
  lastState, resultsText = nil, nil
  dofile('server/RaceManager/main.lua')
  onInit()
  RM_onLogin(0, '{"password":"phoenix"}'); RM_onSetReadyCheck(0, '{"on":false}')
  RM_onSetResultsSave(0, '{"admins":true}')
  for pid in pairs(connected) do RM_onPlayerJoin(pid) end
  RM_onSetSpectating(0, '{"spectating":true}')
  RM_onSetTotalLaps(0, '{"laps":20}')
  RM_onSetPaceLap(0, '{"enabled":false}')
  RM_onSetCautionMode(0, '{"mode":"call"}')
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
  lap(1); lap(2); lap(3); lap(4)
  lap(1); lap(2); lap(3)
  lane(1, 3, 2, 100, false); lane(2, 3, 1, 50, false)
  lane(3, 3, 1, 300, false); lane(4, 2, 1, 50, false)
  seconds(0.5)
  chatClear()
end

-- ---------------------------------------------------------------------------
-- 1. In the pit lane as the green falls: the road alone, and no pass
-- ---------------------------------------------------------------------------
newRace()
lane(1, 3, 1, 100, false); lane(2, 3, 1, 150, false); lane(3, 3, 1, 200, false)
seconds(0.3)
RM_onCaution(0)
lane(2, 3, 1, 100, true); seconds(0.3)
pitStop(2); seconds(0.3)
lane(2, 3, 2, 100, true); seconds(1.2)   -- through a checkpoint in the lane, ahead of Alice
check(driver(2).pitRejoin == true, 'still in the lane, Bob is still in the pits')
chatClear()
RM_onSetFlag(0, '{"flag":"green"}')
check(chatTo(2, 'REJOINED at the head of your lap') ~= nil, 'placed from the road at the green')
check(chatTo(nil, 'PASSED UNDER CAUTION') == nil, 'and told of no pass he has no time to give back')
check(results():find('Passed under caution', 1, true) == nil, 'nor does the results file have one')

-- ---------------------------------------------------------------------------
-- 2. Pit Out on a bend: the distance to the next gate places nobody
-- ---------------------------------------------------------------------------
newRace()
lane(1, 3, 2, 300, false); lane(2, 3, 2, 320, false); lane(3, 3, 2, 340, false)
seconds(0.3)
RM_onCaution(0)
lane(2, 3, 2, 310, true); seconds(0.3)
pitStop(2); seconds(0.3)
lane(1, 3, 2, 280, false); lane(3, 3, 2, 290, false); seconds(0.6)
-- Both are by him, and out where the leg bends away: he reads the closer.
lane(2, 3, 2, 250, false); seconds(0.3)
check(driver(2).pitRejoin == true, 'out on the leg he shares with Cara, his place waits for the next gate')
lane(1, 3, 3, 400, false); seconds(0.6)
lane(3, 3, 3, 400, false); seconds(0.9)
check(driver(2).pitRejoin == nil and order() == '1,3,2,4',
  'Cara is through it first: he rejoins behind her (got ' .. order() .. ')')
lane(2, 3, 3, 400, false); seconds(1)
check(driver(3).ucPassed == nil and driver(2).ucPassed == nil, 'and nobody owes anybody a place')

-- The same way out, with Cara still behind him on the road.
newRace()
lane(1, 3, 2, 300, false); lane(2, 3, 2, 320, false); lane(3, 3, 2, 340, false)
seconds(0.3)
RM_onCaution(0)
lane(2, 3, 2, 310, true); seconds(0.3)
lane(2, 3, 2, 250, false); seconds(0.3)
lane(1, 3, 3, 400, false); seconds(0.3)
lane(2, 3, 3, 400, false); seconds(0.3)
check(driver(2).pitRejoin == nil and order() == '1,2,3,4',
  'through the gate before Cara, he keeps his place ahead of her (got ' .. order() .. ')')

-- Nobody to wait for: placed as he leaves.
newRace()
RM_onCaution(0)
lane(2, 3, 1, 40, true); seconds(0.3)
lane(1, 3, 3, 50, false); lane(3, 3, 2, 80, false); seconds(0.3)
lane(2, 3, 1, 20, false); seconds(0.3)
check(driver(2).pitRejoin == nil and order() == '1,3,2,4',
  'Cara a gate up as he leaves: placed there and then (got ' .. order() .. ')')

-- Two out together go by who is through the next gate first.
newRace()
lane(1, 3, 2, 100, false); lane(2, 3, 2, 200, false); lane(3, 3, 2, 300, false)
seconds(0.3)
RM_onCaution(0)
lane(2, 3, 2, 190, true); lane(3, 3, 2, 290, true); seconds(0.3)
lane(1, 3, 3, 200, false); seconds(0.3)
lane(3, 3, 2, 60, false); lane(2, 3, 2, 80, false); seconds(0.3)
lane(3, 3, 3, 300, false); seconds(0.3)
lane(2, 3, 3, 300, false); seconds(0.5)
check(order() == '1,3,2,4', 'Cara left the pits first and is ahead of Bob (got ' .. order() .. ')')
check(driver(2).pitRejoin == nil and driver(3).pitRejoin == nil, 'both back in the order')

-- ---------------------------------------------------------------------------
-- 3. Laps back: a car owed a lap gains nothing on the others owed one
-- ---------------------------------------------------------------------------
newRace()
RM_onSetLapsBack(0, '{"enabled":true}')
lap(4)
lane(1, 3, 4, 100, false); lane(2, 3, 4, 150, false); lap(1); lap(2)
lane(1, 4, 3, 100, false); lane(2, 4, 3, 150, false)
lane(3, 3, 2, 50, false); lane(4, 3, 2, 90, false); seconds(0.6)
RM_onCaution(0); seconds(0.3)
check(driver(3).lapsOwed == 1 and driver(4).lapsOwed == 1, '(Cara and Dan are each owed a lap)')
check(order() == '1,2,3,4', '(Cara ahead of Dan)')
chatClear()
lane(4, 3, 2, 80, true); seconds(0.3)
lane(3, 3, 2, 20, false); seconds(0.3)
lane(4, 3, 2, 60, false); seconds(0.3)
lane(3, 3, 3, 95, false); seconds(0.3)
lane(4, 3, 3, 99, false); seconds(0.3)
check(order() == '1,2,3,4', 'Dan drove through the pits and is still behind Cara (got ' .. order() .. ')')
check(chatTo(4, 'REJOINED behind Cara') ~= nil, 'and is told so')

-- ---------------------------------------------------------------------------
-- 4. A pit lane that runs through the line: one visit
-- ---------------------------------------------------------------------------
newRace()
RM_onCaution(0)
lane(2, 3, 1, 40, true); seconds(0.3)
lane(1, 3, 3, 50, false); lane(3, 3, 2, 80, false); seconds(0.3)
lane(2, 3, 5, 5, true); seconds(0.3)
chatClear()
lap(2)
seconds(0.3)   -- a push between the lap and the next position report
check(driver(2).pitRejoin == true and chatTo(2, 'REJOINED') == nil, 'over the line in the pit lane: still in the pits')
lane(2, 4, 0, 300, true); seconds(0.3)
check(chatTo(2, 'PITTED UNDER CAUTION') == nil, 'and not sent into them again')
lane(2, 4, 0, 200, false); seconds(0.3)
local _, visits = results():gsub('through the pits under caution', '')
check(visits == 1, 'the results file has the one visit (got ' .. visits .. ')')

-- ---------------------------------------------------------------------------
-- 5. Stopped before the caution was called: not a drive through
-- ---------------------------------------------------------------------------
newRace()
lane(2, 3, 1, 40, true); pitStop(2); seconds(0.3)
RM_onCaution(0); seconds(0.3)
lane(1, 3, 3, 50, false); lane(3, 3, 2, 80, false); seconds(0.3)
lane(2, 3, 1, 20, false); seconds(0.3)
-- And in again, this time without stopping.
lane(2, 3, 1, 18, true); seconds(0.3)
lane(2, 3, 1, 10, false); seconds(0.3)
local text = results()
check(text:find('Pitted under caution 1: Bob, lap 3', 1, true) ~= nil, 'a stop begun before the call is a stop')
check(text:find('Drove through the pits under caution 1: Bob, lap 3', 1, true) ~= nil,
  'and the next visit starts with none made')

-- ---------------------------------------------------------------------------
-- 6. Out of the race in the pit lane, and put back in
-- ---------------------------------------------------------------------------
newRace()
lane(1, 3, 5, 50, false); lap(1); lane(1, 4, 0, 200, false)
lane(2, 3, 5, 60, false); lap(2); lane(2, 4, 0, 300, false)
lane(3, 3, 5, 40, false); seconds(0.3)
RM_onCaution(0); seconds(0.3)
lane(2, 4, 0, 290, true); seconds(0.3)
check(driver(2).pitRejoin == true, '(Bob is in the pits)')
RM_onRetire(2); seconds(0.3)
chatClear()
RM_onSteward(0, '{"action":"putin","pid":2}')
local ok, err = pcall(seconds, 1)
check(ok, 'put in with a car still to take the line: no error (got ' .. tostring(err) .. ')')
check(driver(2).status == 'racing' and driver(2).joinOut == true, '(Bob is in, a ghost until the line)')
check(driver(2).pitRejoin == nil and driver(2).cautionDown == nil and chatTo(2, 'REJOINED') == nil,
  'and he has no place until he crosses it')

print(string.format('caution_pit_rejoin_test: %d checks, %d failures', checks, fails))
os.remove(RULES_FILE)
if fails > 0 then os.exit(1) end
