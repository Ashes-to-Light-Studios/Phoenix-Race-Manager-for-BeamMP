-- Headless test for THE RESET PENALTY, in server/RaceManager/penalties.lua
-- (penalties.resetFor and the functions beside it) and
-- lua/ge/extensions/raceManager.lua.
--
-- A reset in a race with the rule on costs seconds under green, served in a
-- pit stall as the rule says (required within a lap as shipped), and under a
-- caution the tail of the car's own lap instead. Cautions are called by hand
-- after the crash, so resets just before the call go to the tail too, their
-- seconds taken back. Race control can still place any of them by hand.
--
-- Run from the repo root: lua5.3 tests/reset_penalty_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

-- ===========================================================================
-- PART 1: THE SERVER
-- ===========================================================================
local connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob', [3] = 'Cara', [4] = 'Dan' }
local lastState, chatLog, registered, noticeLog = nil, {}, {}, {}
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
    if event == 'RM_Notice' then noticeLog[#noticeLog + 1] = { to = target, msg = payload.msg } end
  end,
  RegisterEvent = function (event, fn) registered[event] = fn end,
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

os.remove('Resources/Server/PhoenixRM Server/Data/rules.json')
dofile('server/RaceManager/main.lua')

local function driver(pid)
  for _, d in ipairs(lastState.drivers) do
    if d.id == pid then return d end
  end
end
local function chatTo(pid, text)
  for _, c in ipairs(chatLog) do
    if c.to == pid and c.msg:find(text, 1, true) then return c.msg end
  end
end
local function noticeTo(pid, text)
  for _, n in ipairs(noticeLog) do
    if n.to == pid and type(n.msg) == 'string' and n.msg:find(text, 1, true) then return n.msg end
  end
end
local function clear() chatLog, noticeLog = {}, {} end
local function seconds(n)
  for _ = 1, math.floor(n * 10 + 0.5) do RM_Tick() end
end
local function lap(pid) RM_onLap(pid, '{"lapTime":60}') end
local function reset(pid) RM_onVehicleReset(pid) end
local function pitStop(pid) RM_onPitStop(pid, '{"stall":1}') end
local function served(pid, s) RM_onPenaltyServed(pid, string.format('{"seconds":%s}', s)) end
local function report(pid, lapNum, cp, dist)
  RM_onProgress(pid, string.format('{"lap":%d,"cp":%d,"dist":%.1f}', lapNum, cp, dist))
end
local function order()
  local out = {}
  for _, d in ipairs(lastState.drivers) do
    if not d.spectating then out[#out + 1] = d.id end
  end
  return table.concat(out, ',')
end
local function setRule(json) RM_onSetResetPenalty(0, json) end
local function startRace()
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  for _ = 1, 70 do
    if lastState.phase == 'racing' then break end
    RM_CountdownTick()
  end
end
local function endRace()
  RM_onEndRace(0)
  if lastState.phase ~= 'finished' then RM_onEndRace(0) end
end
local GATES = '[{"x":0,"y":0,"z":0,"hx":0,"hy":1},{"x":100,"y":0,"z":0,"hx":1,"hy":0},'
  .. '{"x":100,"y":100,"z":0,"hx":0,"hy":-1}]'
local function loadLayout(name, withPits)
  RM_onSaveLayout(0, '{"name":"' .. name .. '","width":20,"checkpoints":' .. GATES
    .. (withPits and ',"pits":[{"x":-50,"y":0,"z":0,"hx":0,"hy":1}]' or '') .. '}')
  RM_onLoadLayout(0, '{"name":"' .. name .. '"}')
end

onInit()
check(registered.RM_SetResetPenalty == 'RM_onSetResetPenalty', 'RM_SetResetPenalty is registered')
RM_onLogin(0, '{"password":"phoenix"}'); RM_onSetReadyCheck(0, '{"on":false}')
RM_onSetResultsSave(0, '{"admins":true}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetTotalLaps(0, '{"laps":20}')
RM_onSetPaceLap(0, '{"enabled":false}')
RM_onSetCautionMode(0, '{"mode":"call"}')
loadLayout('Pit Lane', true)

-- ---------------------------------------------------------------------------
-- 1. Off as shipped, with the defaults it turns on with
-- ---------------------------------------------------------------------------
local r = lastState.resetRule
check(r and r.enabled == false and r.seconds == 5 and r.serve == 'required' and r.laps == 1
  and r.tail == true and r.before == 10 and r.mode == 'off',
  'off as shipped: +5 s, served in the pits within 1 lap, the tail under caution, 10 s before a call')

startRace()
reset(1)
check(driver(1).resets == 1 and driver(1).penaltySeconds == nil, 'off: a reset costs nothing')
endRace()

-- The setter clamps, and ignores what it does not know.
setRule('{"enabled":true,"seconds":61.3,"serve":"bogus","laps":0,"before":99}')
r = lastState.resetRule
check(r.enabled == true and r.seconds == 60 and r.serve == 'required' and r.laps == 1
  and r.before == 60, 'seconds clamp at 60, laps at 1, before at 60; an unknown serve is ignored')
check(r.mode == 'required', 'required in force: the layout has a stall')
setRule('{"seconds":5,"laps":30,"before":10}')
check(lastState.resetRule.laps == 20, 'laps clamp at 20')
setRule('{"serve":"optional"}')
check(lastState.resetRule.mode == 'optional', 'optional is optional, stalls or not')
setRule('{"serve":"off"}')
check(lastState.resetRule.mode == 'off', 'and off is off')
setRule('{"serve":"required","laps":1}')

-- ---------------------------------------------------------------------------
-- 2. Under green: seconds, served in the pits within the window
-- ---------------------------------------------------------------------------
loadLayout('Pit Lane', true)
startRace()
setRule('{"enabled":false}')
check(lastState.resetRule.enabled == true, 'locked once the race is under way')

clear()
reset(1)
local d = driver(1)
check(d.penaltySeconds == 5 and d.resetPen == 5 and d.resetOwed == 5,
  'Alice resets under green: +5 s, all of it to serve')
check(d.cutPen == nil, 'none of it the skip rule\'s')
check(d.resetServeBy == (d.currentLap or 0) + 1, 'within one lap of the one she is on')
check(noticeTo(1, 'RESET PENALTY: +5.0s - serve it in the pits within 1 lap') ~= nil,
  'she is told, with the window')
check(chatTo(0, 'Race control: Alice reset: +5.0s') ~= nil, 'race control is told')

-- A stop serves it, with the checkpoint-skip rule off altogether.
pitStop(1)
seconds(6)
served(1, 5)
d = driver(1)
check(d.penaltySeconds == nil and d.resetOwed == nil and d.resetServeBy == nil,
  'a stop serves the reset penalty, though the cut rule serves nothing (got '
    .. tostring(d.penaltySeconds) .. ')')
check(chatTo(1, 'Penalty served: 5.0s') ~= nil, 'and says so')

-- Not served in the window: disqualified at the flag.
clear()
reset(2)
local by = driver(2).resetServeBy
lap(2)
seconds(0.2)
check(driver(2).pitMissed == nil, 'Bob is still inside the window on the next lap')
lap(2)
seconds(0.2)
check(driver(2).pitMissed == true and driver(2).resetServeBy == nil,
  'past lap ' .. tostring(by) .. ' with the seconds owed: missed')
check(chatTo(2, 'Reset penalty not served in the pits within 1 lap: disqualified at the flag') ~= nil,
  'Bob is told')
pitStop(2)
seconds(6)
served(2, 5)
check(driver(2).penaltySeconds == 5, 'a stop no longer serves anything once missed')

-- Two resets: the seconds add up and the window starts again.
reset(3); reset(3)
check(driver(3).penaltySeconds == 10 and driver(3).resetOwed == 10, 'two resets: +10 s')

-- ---------------------------------------------------------------------------
-- 3. The cut rule's seconds are not the reset rule's to serve
-- ---------------------------------------------------------------------------
RM_onSteward(0, '{"pid":4,"action":"time","seconds":5}')
reset(4)
d = driver(4)
check(d.penaltySeconds == 10 and d.resetOwed == 5, 'Dan: 5 s by hand and 5 s for a reset')
pitStop(4)
seconds(11)
served(4, 10)
d = driver(4)
check(d.penaltySeconds == 5 and d.resetOwed == nil,
  'his stop serves the reset\'s 5 s, not the time race control gave (got '
    .. tostring(d.penaltySeconds) .. ')')
-- Race control taking time off takes it off a reset's first.
reset(4)
check(driver(4).resetOwed == 5, 'another reset: 5 s to serve')
RM_onSteward(0, '{"pid":4,"action":"time","seconds":-7}')
check(driver(4).penaltySeconds == 3 and driver(4).resetOwed == nil,
  'race control takes 7 s off: the reset\'s 5 s first, so 3 s left and none of it to serve')

-- Not on the grid, and not on the pace lap: a car racing.
endRace()

-- ---------------------------------------------------------------------------
-- 4. Under caution: the tail of its own lap
-- ---------------------------------------------------------------------------
loadLayout('Pit Lane', true)
startRace()
lap(1); lap(2); lap(3); lap(4)
report(1, 2, 2, 100.0)
report(2, 2, 1, 50.0)
report(3, 2, 1, 300.0)
report(4, 2, 0, 50.0)
seconds(0.5)
check(order() == '1,2,3,4', 'the live order is Alice, Bob, Cara, Dan (got ' .. order() .. ')')
RM_onCaution(0)
check(lastState.caution == true, 'caution, frozen at the call')

clear()
reset(1)
d = driver(1)
check(d.penaltySeconds == nil and d.resetPen == nil, 'Alice resets under caution: no seconds')
check(order() == '2,3,4,1', 'she goes to the back of her lap (got ' .. order() .. ')')
check(d.resetTail == true, 'and is out of position until she is there')
check(noticeTo(1, 'RESET UNDER CAUTION: you restart at the tail of your lap') ~= nil, 'she is told')
check(chatTo(0, 'Race control: Alice reset under caution: to the tail of their lap') ~= nil,
  'race control is told')
seconds(0.5)
check(driver(1).tailBehind == 'Dan', 'she has to drop behind Dan (got '
  .. tostring(driver(1).tailBehind) .. ')')
check(driver(1).ucPassed == nil, 'ahead of them on the road, she is not reported passing them')

-- She drops back behind Dan: in position.
clear()
report(1, 2, 0, 80.0)
seconds(1.5)
check(driver(1).resetTail == nil and driver(1).tailBehind == nil, 'behind Dan: in position')
check(chatTo(1, 'IN POSITION: you restart P4 at the tail of your lap') ~= nil, 'and told so')

-- Race control can place a car sent to the tail: its ruling stands.
reset(2)
check(driver(2).resetTail == true and order() == '3,4,1,2', 'Bob resets too: behind Alice')
clear()
RM_onSteward(0, '{"pid":2,"action":"place","pos":1}')
check(order() == '2,3,4,1', 'race control puts Bob back at P1 (got ' .. order() .. ')')
check(driver(2).resetTail == nil, 'and he is no longer sent to the tail')

-- Not at the tail when the green falls: the seconds instead.
reset(3)
check(driver(3).resetTail == true, 'Cara resets under caution')
seconds(0.5)
RM_onRestart(0)
check(chatTo(0, 'Cara is OUT OF POSITION after a reset') ~= nil,
  'calling the restart tells race control who still has to drop back')
clear()
-- The frozen leader (Bob, placed P1) takes the line: the green.
lap(2)
check(lastState.caution ~= true, 'green')
d = driver(3)
check(d.resetTail == nil and d.penaltySeconds == 5,
  'Cara was never there: the reset penalty instead (got ' .. tostring(d.penaltySeconds) .. ')')
check(chatTo(3, 'GREEN FLAG: you were not at the tail of your lap') ~= nil, 'she is told why')
endRace()

-- Sent to the tail and then pitting: the stop must not put the car back where
-- it rejoins, ahead of the field it was sent behind.
loadLayout('Pit Lane', true)
startRace()
lap(1); lap(2); lap(3); lap(4)
report(1, 2, 1, 100.0)
report(2, 2, 1, 200.0)
report(3, 2, 1, 300.0)
report(4, 2, 1, 400.0)
seconds(0.5)
RM_onCaution(0)
reset(1)
check(order() == '2,3,4,1' and driver(1).resetTail == true, 'Alice resets: to the tail')
pitStop(1)
seconds(2)
check(order():sub(-1) == '1', 'in the pits she stays at the back (got ' .. order() .. ')')
report(1, 2, 2, 100.0)  -- out again, still ahead of everybody on the road
seconds(1.5)
check(order() == '2,3,4,1', 'rejoining ahead of the field does not undo it (got ' .. order() .. ')')
check(driver(1).resetTail == true and driver(1).tailBehind == 'Dan',
  'she still has to drop behind Dan (got ' .. tostring(driver(1).tailBehind) .. ')')
endRace()

-- An open pass on the car that resets is moot: it restarts behind everybody.
loadLayout('Pit Lane', true)
startRace()
lap(1); lap(2); lap(3); lap(4)
report(1, 2, 2, 100.0)
report(2, 2, 1, 50.0)
report(3, 2, 1, 300.0)
seconds(0.5)
RM_onCaution(0)
report(3, 2, 2, 100.0)
report(2, 2, 1, 40.0)
seconds(1.5)
check(driver(3).ucPassed == 'Bob', 'Cara passes Bob under caution (got '
  .. tostring(driver(3).ucPassed) .. ')')
clear()
reset(2)
check(chatTo(3, 'No need to give the place back to Bob: they reset and restart at the tail') ~= nil,
  'Bob resets: Cara no longer has a place to give back')
seconds(0.5)
check(driver(3).ucPassed == nil, 'and is no longer shown as having passed him')
endRace()

-- ---------------------------------------------------------------------------
-- 5. The crash the caution was called for
-- ---------------------------------------------------------------------------
loadLayout('Pit Lane', true)
startRace()
lap(1); lap(2); lap(3); lap(4)
report(1, 2, 2, 100.0)
report(2, 2, 1, 50.0)
report(3, 2, 1, 300.0)
report(4, 2, 0, 50.0)
reset(4)                -- long before: a penalty that stands
seconds(20)
reset(2)                -- the crash: Bob, then Cara
seconds(1)
reset(3)
seconds(3)
check(driver(2).penaltySeconds == 5 and driver(3).penaltySeconds == 5, 'under green, both pay first')
clear()
RM_onCaution(0)
check(driver(2).penaltySeconds == nil and driver(3).penaltySeconds == nil
  and driver(2).resetOwed == nil and driver(2).resetServeBy == nil,
  'the call takes the crash resets\' seconds back')
check(driver(4).penaltySeconds == 5, 'Dan\'s reset 24 s earlier keeps its penalty')
check(order() == '1,4,2,3', 'Bob and Cara go to the back in the order they reset (got '
  .. order() .. ')')
check(chatTo(2, 'CAUTION: your reset penalty (5.0s) is taken back') ~= nil, 'Bob is told')
check(chatTo(0, 'Bob reset just before the caution: 5.0s taken back') ~= nil, 'race control too')
endRace()

-- Race back to the line: placed when its place locks.
RM_onSetCautionMode(0, '{"mode":"line"}')
loadLayout('Pit Lane', true)
startRace()
lap(1); lap(2); lap(3); lap(4)
RM_onCaution(0)
clear()
reset(1)
check(driver(1).resetTail == nil, 'racing back to the line: not placed yet')
check(noticeTo(1, 'once your place locks at the line') ~= nil, 'Alice is told when she will be')
lap(1)                  -- the leader makes it official and locks
lap(2); lap(3); lap(4)
check(lastState.caution == true and driver(1).resetTail == true, 'locked: sent to the tail')
check(order():sub(-1) == '1', 'last of her lap (got ' .. order() .. ')')
endRace()

-- A caution withdrawn before it went official: nobody restarts at a tail, so
-- the resets cost their seconds, the ones taken back at the call included.
loadLayout('Pit Lane', true)
startRace()
lap(1); lap(2); lap(3); lap(4)
reset(2)                -- the crash, just before the call
RM_onCaution(0)
reset(1)                -- racing back to the line
check(driver(1).penaltySeconds == nil and driver(2).penaltySeconds == nil,
  'racing back to the line: no seconds yet')
clear()
RM_onSetFlag(0, '{"flag":"green"}')
check(lastState.cautionPending ~= true and lastState.caution ~= true, 'the caution is withdrawn')
check(driver(1).penaltySeconds == 5 and driver(2).penaltySeconds == 5,
  'the resets cost their seconds after all (got ' .. tostring(driver(1).penaltySeconds)
    .. ', ' .. tostring(driver(2).penaltySeconds) .. ')')
check(noticeTo(1, 'RESET PENALTY: +5.0s (caution withdrawn)') ~= nil, 'and Alice is told why')
seconds(20)
RM_onCaution(0)         -- another caution, nobody having reset for it
lap(1); lap(2); lap(3); lap(4)
check(lastState.caution == true and driver(1).resetTail == nil and driver(2).resetTail == nil
  and order() == '1,2,3,4', 'and the next caution sends nobody to the tail (got ' .. order() .. ')')
endRace()

-- With no seconds set, only the caution rule runs: the crash still goes back.
RM_onSetCautionMode(0, '{"mode":"call"}')
setRule('{"seconds":0}')
loadLayout('Pit Lane', true)
startRace()
lap(1); lap(2); lap(3); lap(4)
reset(1)
check(driver(1).penaltySeconds == nil, 'no seconds set: a reset under green costs none')
seconds(2)
clear()
RM_onCaution(0)
check(order() == '2,3,4,1' and driver(1).resetTail == true,
  'but the caution it was called for sends it to the tail (got ' .. order() .. ')')
check(chatTo(1, 'taken back') == nil, 'with nothing to take back')
endRace()
setRule('{"seconds":5}')

-- Seconds race control already took off are not taken off a second time.
loadLayout('Pit Lane', true)
startRace()
lap(1); lap(2); lap(3); lap(4)
RM_onSteward(0, '{"pid":2,"action":"time","seconds":8}')
reset(2)
RM_onSteward(0, '{"pid":2,"action":"time","seconds":-5}')
check(driver(2).penaltySeconds == 8, 'Bob: the reset forgiven, 8 s by hand left')
RM_onCaution(0)
check(driver(2).penaltySeconds == 8, 'the caution does not take the 8 s as well (got '
  .. tostring(driver(2).penaltySeconds) .. ')')
check(driver(2).resetTail == true, 'he still goes to the tail')
endRace()

-- Off: the seconds apply under caution too.
RM_onSetCautionMode(0, '{"mode":"call"}')
setRule('{"tail":false}')
loadLayout('Pit Lane', true)
startRace()
lap(1); lap(2)
RM_onCaution(0)
reset(1)
check(driver(1).penaltySeconds == 5 and driver(1).resetTail == nil,
  'tail off: a reset under caution costs the seconds')
endRace()
setRule('{"tail":true}')

-- ---------------------------------------------------------------------------
-- 5b. A cut's window and a reset's closing on the same lap: one ruling
-- ---------------------------------------------------------------------------
RM_onSetCheckpointSkip(0, '{"enabled":true,"warnings":0,"type":"time","penaltySec":5,'
  .. '"pitServe":"required","pitLaps":1}')
loadLayout('Pit Lane', true)
startRace()
lap(2)
RM_onCheckpointSkip(2, '{"lap":2,"to":2,"skipped":1}')
reset(2)
d = driver(2)
check(d.penaltySeconds == 10 and d.resetOwed == 5 and d.resetServeBy == 3 and d.pitServeBy == 3,
  'Bob owes a cut\'s 5 s and a reset\'s, both by lap 3')
clear()
lap(2); lap(2)
seconds(0.3)
check(chatTo(2, '] Penalty not served in the pits within 1 lap: disqualified') ~= nil
  and chatTo(2, 'Reset penalty not served') == nil, 'both missed: he is told once')
check(driver(2).resetServeBy == nil and driver(2).pitServeBy == nil, 'and both windows are closed')
endRace()
RM_onSetCheckpointSkip(0, '{"enabled":false,"warnings":1,"pitServe":"off"}')

-- ---------------------------------------------------------------------------
-- 6. Serving without stalls, and the results file
-- ---------------------------------------------------------------------------
loadLayout('No Pits', false)
check(lastState.resetRule.mode == 'optional', 'without stalls, required runs as optional')
startRace()
reset(1)
check(driver(1).penaltySeconds == 5 and driver(1).resetServeBy == nil,
  'no window to miss: the seconds go on the time if not served')
check(noticeTo(1, 'RESET PENALTY: +5.0s - serve it in the pits to clear it') ~= nil, 'and says so')
endRace()
check(resultsText and resultsText:find('Reset penalty: +5.0s', 1, true) ~= nil,
  'the results header states the rule')
check(resultsText and resultsText:find('reset: +5.0s', 1, true) ~= nil,
  'and the race control block lists the penalty')

-- The disqualification at the flag (section 2's Bob) is the cut rule's own
-- ruling, pinned by pit_penalty_test; this one checks it reaches a reset.
loadLayout('Pit Lane', true)
RM_onSetTotalLaps(0, '{"laps":3}')
startRace()
reset(2)
lap(2); lap(2)
seconds(0.2)
lap(2)
seconds(0.2)
check(driver(2).pitMissed == true, 'Bob misses the window')
endRace()
check(resultsText and resultsText:find('Disqualified - Penalty Not Served', 1, true) ~= nil,
  'and is disqualified at the flag')
check(resultsText and resultsText:find('reset penalty not served in the pits', 1, true) ~= nil,
  'the race control block says it was the reset penalty')

local serverChecks, serverFails = checks, fails
print(string.format('reset_penalty_test (server): %d checks, %d failures', serverChecks, serverFails))

-- ===========================================================================
-- PART 2: THE CLIENT
-- ===========================================================================
-- The mocks, a two-gate circuit and one stall at (50, 0): as pit_penalty_test.
local sent, handlers, notices = {}, {}, {}
local routeState = nil
local VEH_ID = 7
local veh = { id = VEH_ID, x = 0, y = 0, z = 0, speed = 0 }
function veh:getID() return self.id end
function veh:getPosition() return { x = self.x, y = self.y, z = self.z } end
function veh:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
function veh:getDirectionVector() return { x = 0, y = 1, z = 0 } end
function veh:getVelocity() return { x = 0, y = self.speed, z = 0 } end
function veh:getJBeamFilename() return 'etk800' end
function veh:setPositionRotation(x, y, z) self.x, self.y, self.z = x, y, z end
function veh:queueLuaCommand() end
function veh:setMeshAlpha() end
function veh:getSpawnWorldOOBB() return nil end

getPlayerVehicle = function () return veh end
be = { getPlayerVehicle = function () return veh end, enterVehicle = function () end }
getAllVehicles = function () return { veh } end
getObjectByID = function (id) return id == VEH_ID and veh or nil end
MPVehicleGE = {
  isOwn = function (id) return id == VEH_ID end,
  getVehicles = function () return { { ownerID = 1, gameVehicleID = VEH_ID } } end,
}
core_vehicleBridge = { executeAction = function () end }
core_input_actionFilter = { setGroup = function () end, addAction = function () end }
core_vehicle_partmgmt = { getConfig = function () return { parts = {}, vars = {} } end }
core_vehicles = { removeCurrent = function () end }
beamng_version = '0.39.4.0'
local V = {}
V.__index = V
V.__add = function (a, b) return setmetatable({ x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }, V) end
V.__mul = function (a, s) return setmetatable({ x = a.x * s, y = a.y * s, z = a.z * s }, V) end
vec3 = function (x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, V) end
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
log = function () end
local lastUpdate = nil
guihooks = { trigger = function (e, p)
  if e == 'RaceManagerRoute' then routeState = p end
  if e == 'RaceManagerNotice' then notices[#notices + 1] = p end
  if e == 'RaceManagerUpdate' then lastUpdate = p end
end }
ColorF = function () return {} end
ColorI = function () return {} end
String = function (s) return s end
debugDrawer = {
  drawCylinder = function () end, drawTextAdvanced = function () end,
  drawSphere = function () end, drawLine = function () end,
  drawQuadSolid = function () end, drawTriSolid = function () end,
}
MPGameNetwork = {}
MPConfig = { getPlayerServerID = function () return 1 end }
TriggerServerEvent = function (e, p) sent[#sent + 1] = { event = e, payload = p } end
AddEventHandler = function (e, fn) handlers[e] = fn end
jsonEncode = function (t) return t end
jsonDecode = function (v) return v end
math.atan2 = math.atan2 or function (y, x) return math.atan(y, x) end

package.path = 'lua/ge/extensions/?.lua;' .. package.path
local RM = dofile('lua/ge/extensions/raceManager.lua')
raceManager = RM
RM.onExtensionLoaded()

-- Timed around a fuel and repair stop. The full service (tires too) is the
-- shipped default; pit_service_test.lua pins it.
RM.setPitService('tires', false)

local function frames(s, step)
  step = step or 0.1
  for _ = 1, math.floor(s / step + 0.5) do RM.onUpdate(step) end
end
local function lastSent(e)
  for i = #sent, 1, -1 do if sent[i].event == e then return sent[i].payload end end
end
local function countSent(e)
  local n = 0
  for _, x in ipairs(sent) do if x.event == e then n = n + 1 end end
  return n
end
local function noticeHas(text)
  for _, n in ipairs(notices) do
    if type(n.msg) == 'string' and n.msg:find(text, 1, true) then return n.msg end
  end
end
-- The server's push, with our own row owing `pen` seconds.
local function state(t)
  local s = { rmProtocol = 2, raceTime = 0, phase = 'racing', sessionKind = 'race',
    maxResets = -1, totalLaps = 5,
    cpSkip = { enabled = true, warnings = 0, type = 'time', penaltySec = 5, liftSec = 3,
      liftWindow = 30, maxGates = 2, pitServe = t.mode or 'optional', pitMode = t.mode or 'optional',
      pitLaps = 3, pitStalls = 1 },
    drivers = { { id = 1, name = 'Me', status = 'racing', currentLap = 2,
      penaltySeconds = t.pen, pitServeBy = t.serveBy, pitMissed = t.missed } } }
  for k, v in pairs(t.extra or {}) do s[k] = v end
  handlers['RM_Update'](s)
end
-- Out of the stall and past the cooldown, so the next case starts fresh.
local function leaveStall()
  veh.x, veh.y = 0, 0
  frames(9)
end
local function intoStall()
  veh.x, veh.y, veh.speed = 50, 0, 0
end

-- A two-gate circuit and one stall at (50, 0).
RM.setEditorTarget('main')
veh.x, veh.y = 0, 200; RM.editorAdd()
veh.x, veh.y = 0, 400; RM.editorAdd()
RM.setEditorTarget('pit')
veh.x, veh.y = 50, 0; RM.editorAdd()
RM.setEditorTarget('main')
veh.x, veh.y = 0, 0

-- The server's push: our row owing `pen` seconds, `rpen` of them a reset's
-- and `cpen` the skip rule's.
local function state(t)
  local s = { rmProtocol = 2, raceTime = 0, phase = 'racing', sessionKind = 'race',
    maxResets = -1, totalLaps = 5, caution = t.caution, paceLap = t.paced,
    cpSkip = { enabled = t.cut == true, warnings = 0, type = 'time', penaltySec = 5, liftSec = 3,
      liftWindow = 30, maxGates = 2, pitServe = t.cutMode or 'off', pitMode = t.cutMode or 'off',
      pitLaps = 3, pitStalls = 1 },
    resetRule = { enabled = not t.ruleOff, seconds = 5, serve = 'required', mode = t.mode or 'required',
      laps = 1, tail = true, before = 10 },
    drivers = { { id = 1, name = 'Me', status = 'racing', currentLap = 2, position = 4,
      penaltySeconds = t.pen, resetPen = t.rpen, cutPen = t.cpen, resetOwed = t.owed, resetServeBy = t.by,
      resetTail = t.tail, tailBehind = t.behind,
      cautionDown = t.caution and 0 or nil } } }
  handlers['RM_Update'](s)
end
local function leaveStall()
  veh.x, veh.y = 0, 0
  frames(9)
end
local function intoStall()
  veh.x, veh.y, veh.speed = 50, 0, 0
end

-- A stop serves a reset's seconds with the cut rule off.
state({ pen = 0 })
frames(0.3)
state({ pen = 5, rpen = 5, owed = 5, by = 3 })
frames(0.3)
sent = {}
intoStall()
frames(0.2)
check(lastSent('RM_PitStop') and lastSent('RM_PitStop').serving == 5,
  'a stop serves the reset penalty\'s 5 s, the cut rule off')
frames(11)
check(countSent('RM_PenaltyServed') == 1 and lastSent('RM_PenaltyServed').seconds == 5,
  'and reports them served')
leaveStall()

-- Only the reset's: seconds race control gave are not served here.
state({ pen = 10, rpen = 5, owed = 5, by = 3 })
frames(0.3)
sent = {}
intoStall()
frames(0.2)
check(lastSent('RM_PitStop') and lastSent('RM_PitStop').serving == 5,
  'with 10 s on the time and 5 of them a reset\'s, the stop serves 5')
frames(11)
leaveStall()

-- The reset rule serving nothing: nothing served.
state({ pen = 5, rpen = 5, owed = 0, mode = 'off' })
frames(0.3)
sent = {}
intoStall()
frames(0.2)
local p = lastSent('RM_PitStop')
check(p == nil or p.serving == 0, 'serving off: the stop serves nothing')
frames(6)
leaveStall()

-- A reset's seconds are never announced as a checkpoint skip, cut rule on.
state({ pen = 0, cut = true })
frames(0.3)
notices = {}
state({ pen = 5, rpen = 5, owed = 5, by = 3, cut = true })
check(noticeHas('Checkpoint skipped') == nil, 'a reset penalty is not called a checkpoint skip')
-- ...while a real skip still is.
notices = {}
state({ pen = 10, rpen = 5, cpen = 5, owed = 5, by = 3, cut = true })
check(noticeHas('Checkpoint skipped: +5.0s penalty') ~= nil, 'a skip after it still is')
check(lastUpdate.myCpSkip and lastUpdate.myCpSkip.resetBy == 3 and lastUpdate.myCpSkip.resetOwed == 5,
  'the HUD readout gets the reset\'s window')
state({ pen = 10, rpen = 5, cpen = 5, owed = 5, by = 4, cut = true, paced = true })
check(lastUpdate.myCpSkip and lastUpdate.myCpSkip.resetBy == 3, 'after a pace lap, as the board counts')

-- Under caution, sent to the tail: the HUD line says where to go.
local hud = {}
ui_message = function (text, _, category) hud[#hud + 1] = { text = text, category = category } end
state({ pen = 0, caution = true, tail = true, behind = 'Cara' })
frames(0.5)
local line = nil
for _, m in ipairs(hud) do
  if type(m.text) == 'string' and m.text:find('OUT OF POSITION', 1, true) then line = m.text end
end
check(line and line:find('OUT OF POSITION: you reset, so drop back behind Cara', 1, true) ~= nil,
  'the HUD tells the driver to drop behind Cara (got ' .. tostring(line) .. ')')
ui_message = nil

-- THE SERVER HEARS OF A RESET WITH RESETS UNLIMITED, the shipped default: the
-- report used to go out only under a limit, and the rule never ran.
local function ownReset() sent = {}; RM.onVehicleResetted(VEH_ID); return countSent('RM_VehicleReset') end
state({ pen = 0 })
frames(2)
check(ownReset() == 1, 'unlimited resets, the rule on: the reset is reported')
frames(2)
-- One held Recover resets twice (v0.40) and is one reset.
sent = {}
RM.onStartRecovering(VEH_ID)
RM.onVehicleResetted(VEH_ID)
frames(0.3)
RM.onStopRecovering(VEH_ID)
RM.onVehicleResetted(VEH_ID)
check(countSent('RM_VehicleReset') == 1, 'one held Recover is reported once (got '
  .. countSent('RM_VehicleReset') .. ')')
frames(2)
-- With no seconds to serve the tail under caution still needs the report.
state({ pen = 0, mode = 'off' })
check(ownReset() == 1, 'the rule on with nothing to serve: still reported')
frames(2)
state({ pen = 0, ruleOff = true })
check(ownReset() == 0, 'the rule off and resets unlimited: nothing to report')
frames(2)
state({ pen = 0 })

-- The panel sends the rule.
sent = {}
RM.setResetPenalty(true, 7.5, 'optional', 2, false, 15)
p = lastSent('RM_SetResetPenalty')
check(p and p.enabled == true and p.seconds == 7.5 and p.serve == 'optional' and p.laps == 2
  and p.tail == false and p.before == 15, 'the rule goes to the server')
RM.setResetPenalty(nil, nil, 'bogus')
p = lastSent('RM_SetResetPenalty')
check(p and p.enabled == nil and p.serve == nil and p.tail == nil,
  'left out or unknown, the server keeps its own')

print(string.format('reset_penalty_test (client): %d checks, %d failures',
  checks - serverChecks, fails - serverFails))
print(string.format('reset_penalty_test: %d checks, %d failures', checks, fails))
os.exit(fails == 0 and 0 or 1)
