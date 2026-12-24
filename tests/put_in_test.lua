-- Headless test for PUT IN in server/RaceManager/main.lua (race.putIn, Race
-- control's 'putin'): an admin puts a connected driver into the session under
-- way. A driver who left it (a disconnect, a retirement) goes back in with the
-- laps they had, whether they came back on the same id or another; anyone else
-- starts on lap 1. Either way the race resumes at the start/finish line: until
-- they cross it (joinOut on their row) the car is ghosted and reports no
-- progress, and that crossing starts their lap instead of completing one.
--
-- Also: a driver who disconnects and comes back on the same id keeps the DNF
-- they left with, where they used to be wiped to waiting and dropped from the
-- results.
--
-- Run from the repo root: lua5.3 tests/put_in_test.lua
local connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob', [3] = 'Cara', [4] = 'Dan' }
local cars = { [1] = true, [2] = true, [3] = true, [4] = true }
local lastState = nil
local results = ''
local chatLog   = {}
MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (target, msg) chatLog[#chatLog + 1] = { to = target, msg = msg } end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  GetPlayerVehicles = function (pid)
    if cars[pid] then return { [0] = '{"jbm":"etk800"}' } end
    return nil
  end,
  TriggerClientEvent = function (target, event, payload)
    if event == 'RM_Update' then lastState = payload end
    if event == 'RM_ResultsFile' then results = payload.text or '' end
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

local DATA = 'Resources/Server/PhoenixRM Server/Data'
os.execute(package.config:sub(1, 1) == '\\'
  and ('rmdir /s /q "' .. DATA:gsub('/', '\\') .. '" 2>nul')
  or  ('rm -rf "' .. DATA .. '"'))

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
  for _ = 1, math.floor(n * 10) do RM_Tick() end
end
local function lap(pid, t) RM_onLap(pid, string.format('{"lapTime":%.1f}', t or 60.0)) end
local function putIn(pid) RM_onSteward(0, string.format('{"pid":%d,"action":"putin"}', pid)) end
local function ghosted(pid)
  for _, id in ipairs(lastState.ghostFinished or {}) do
    if id == pid then return true end
  end
  return false
end
local function disconnect(pid)
  connected[pid], cars[pid] = nil, nil
  RM_onPlayerDisconnect(pid)
end
local function connect(pid, name)
  connected[pid] = name
  RM_onPlayerJoin(pid)
end

onInit()
RM_onLogin(0, '{"password":"phoenix"}'); RM_onSetReadyCheck(0, '{"on":false}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetTotalLaps(0, '{"laps":10}')
RM_onSaveLayout(0, '{"name":"Square","width":20,"checkpoints":['
  .. '{"x":100,"y":0,"z":0,"hx":1,"hy":0},'
  .. '{"x":100,"y":100,"z":0,"hx":0,"hy":1},'
  .. '{"x":0,"y":100,"z":0,"hx":-1,"hy":0},'
  .. '{"x":0,"y":0,"z":0,"hx":0,"hy":-1}]}')
RM_onLoadLayout(0, '{"name":"Square"}')
RM_onSetSpectating(0, '{"spectating":true}')

RM_onGenerateGrid(0)
RM_onStartCountdown(0)
RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
check(lastState.phase == 'racing', 'the race is running')
-- Everyone on lap 3: two laps done.
for _ = 1, 2 do lap(1); lap(2); lap(3); lap(4) end
seconds(0.5)

-- ---------------------------------------------------------------------------
-- 1. A DISCONNECT: a DNF, away, and nobody to put in until they are back
-- ---------------------------------------------------------------------------
disconnect(2)
RM_onRequestState(0)
check(driver(2).status == 'dnf' and driver(2).outReason == 'DNF - Disconnected', 'Bob is out on a disconnect')
check(driver(2).away == true, 'and his row says he has gone')
chatClear()
putIn(2)
check(driver(2).status == 'dnf', 'he cannot be put in while he is gone')
check(chatTo(0, 'not connected') ~= nil, 'and race control is told why')

-- ---------------------------------------------------------------------------
-- 2. BACK ON THE SAME ID: still the DNF he left with, and race control told
-- ---------------------------------------------------------------------------
chatClear()
connect(2, 'Bob')
check(driver(2).status == 'dnf' and driver(2).currentLap == 3,
  'back on the same id he keeps his DNF and his laps (got ' .. tostring(driver(2).status) .. ')')
check(driver(2).away == nil and driver(2).bystander == true, 'here again, a ghosted bystander')
check(chatTo(0, 'Bob is back (out on lap 3)') ~= nil, 'race control is told he can be put back in')
check(chatTo(2, 'Race control can put you back in it') ~= nil, 'and so is he')
chatClear()
putIn(2)
check(driver(2).status == 'dnf' and chatTo(0, 'has no car spawned') ~= nil, 'not without a car')
cars[2] = true

-- ---------------------------------------------------------------------------
-- 3. PUT BACK IN: his laps, driving to the line, ghosted, no progress
-- ---------------------------------------------------------------------------
-- Dan retires meanwhile: classified behind every running car.
RM_onRetire(4)
local danWas = driver(4).dnfPos
chatClear()
putIn(2)
local b = driver(2)
check(b.status == 'racing' and b.currentLap == 3, 'Bob is racing again on lap 3 (got '
  .. tostring(b.status) .. ', lap ' .. tostring(b.currentLap) .. ')')
check(b.joinOut == true and b.bystander == nil and b.outReason == nil and b.dnfPos == nil,
  'driving to the line, in the race, no longer out')
check(ghosted(2), 'and ghosted for everyone else until he takes the line')
check(driver(4).dnfPos == danWas + 1, 'Dan, out after him, now classifies behind him too')
check(chatTo(-1, 'Bob is back in the race on lap 3') ~= nil, 'the field is told')
check(chatTo(2, 'lap 3 starts as you cross it') ~= nil, 'and Bob what to do')
RM_onProgress(2, '{"lap":3,"cp":2,"dist":10.0}')
seconds(0.5)
check((driver(2).cpCleared or 0) == 0, 'on the way to the line his progress counts for nothing')
putIn(2)
check(chatTo(0, 'already in the session') ~= nil, 'putting him in twice is refused')

-- The line: lap 3 starts, nothing completed.
chatClear()
lap(2)
b = driver(2)
check(b.joinOut == nil and b.currentLap == 3, 'his crossing starts lap 3 and completes nothing (lap '
  .. tostring(b.currentLap) .. ')')
check(not ghosted(2), 'solid from the line')
check(chatTo(2, 'You are racing: lap 3 starts now') ~= nil, 'and he is told')
lap(2, 61.5)
check(driver(2).currentLap == 4, 'his next crossing completes lap 3')
check(driver(2).raceBest == 61.5 or (driver(2).raceBest or 99) <= 61.5, 'and it is timed')

-- ---------------------------------------------------------------------------
-- 4. BACK ON ANOTHER ID: the record he left moves onto the new one
-- ---------------------------------------------------------------------------
disconnect(3)
connect(5, 'Cara')
cars[5] = true
RM_onRequestState(0)
check(driver(3) and driver(3).status == 'dnf' and driver(3).away == true, 'Cara\'s old record is out and away')
check(driver(5) and driver(5).status == 'waiting', 'her new connection is not in the race')
chatClear()
putIn(5)
check(driver(3) == nil, 'the old record is gone from the board')
local c = driver(5)
check(c and c.status == 'racing' and c.currentLap == 3 and c.joinOut == true,
  'and its laps are on her new id (lap ' .. tostring(c and c.currentLap) .. ')')
check(chatTo(-1, 'Cara is back in the race on lap 3') ~= nil, 'the field is told she is back')

-- ---------------------------------------------------------------------------
-- 5. A NEW DRIVER: lap 1, and the first full lap is timed
-- ---------------------------------------------------------------------------
connect(6, 'Eve')
cars[6] = true
check(driver(6).status == 'waiting', 'Eve arrived mid-race: not in it')
chatClear()
putIn(6)
local e = driver(6)
check(e.status == 'racing' and e.currentLap == 1 and e.joinOut == true, 'put in on lap 1')
check(chatTo(-1, 'Eve is joining the race on lap 1') ~= nil, 'the field is told she is joining')
lap(6)
check(driver(6).currentLap == 1 and driver(6).joinOut == nil, 'her crossing starts lap 1')
chatClear()
lap(6, 62.0)
check(driver(6).currentLap == 2 and driver(6).raceBest == 62.0,
  'her first lap from the line is a flying lap, timed (best ' .. tostring(driver(6).raceBest) .. ')')
check(chatTo(6, 'set no lap time') == nil, 'not called a standing start')

-- ---------------------------------------------------------------------------
-- 6. REFUSED: a car already racing, and a driver asking
-- ---------------------------------------------------------------------------
chatClear()
putIn(1)
check(chatTo(0, 'Alice is already in the session') ~= nil, 'a car racing is already in')
chatClear()
RM_onSteward(1, '{"pid":4,"action":"putin"}')
check(driver(4).status == 'dnf', 'a driver cannot put anyone in')

-- ---------------------------------------------------------------------------
-- 7. BEHIND A PACE LAP: laps are counted in crossings, and the field's first
--    ended the pace lap, which is no lap. A driver put in never drove it, and
--    has the race's distance to go, not one lap more.
-- ---------------------------------------------------------------------------
RM_onEndRace(0)
RM_onSetFinishRule(0, '{"after":0,"seconds":0}')
RM_onSetResultsSave(0, '{"admins":true}')
-- The field from here is Alice and Bob; Eve comes late.
local function away(...)
  for _, pid in ipairs({ ... }) do if connected[pid] then disconnect(pid) end end
end
local function late(pid, name)
  connect(pid, name)
  cars[pid] = true
end
-- A race of 3 laps behind the pace car, its pace lap under way.
local function behindPace()
  seconds(6)      -- the last race's hold at the flag
  away(4, 5, 6)
  RM_onSetPaceLap(0, '{"enabled":true}')
  RM_onSetTotalLaps(0, '{"laps":3}')
  RM_onGenerateGrid(0)
  RM_onStartRace(0)
  seconds(20)
  chatClear()
end
local function green() RM_onSetFlag(0, '{"flag":"green"}'); seconds(1) end
local function round(...)
  seconds(60)
  for _, pid in ipairs({ ... }) do lap(pid) end
end
local function home(pid) return driver(pid).status == 'finished' end

behindPace()
check(lastState.pacing == true, 'the pace lap is running')
green()
lap(1); lap(2)
round(1, 2)
late(6, 'Eve')
putIn(6)
check(chatTo(-1, 'Eve is joining the race on lap 1') ~= nil, 'put in after it, she joins on lap 1')
seconds(10)
chatClear()
lap(6)
check(driver(6).currentLap == 2, 'at the line she is where the field was at the green (crossing '
  .. tostring(driver(6).currentLap) .. ')')
check(chatTo(6, 'You are racing: lap 1 starts now') ~= nil, 'and told lap 1')
round(1, 2, 6)
check(driver(6).raceBest == 60, 'her first lap is timed (best ' .. tostring(driver(6).raceBest) .. ')')
round(1, 2, 6)
check(home(1) and home(2) and not home(6), 'the field has its 3 laps, and she has 2')
round(6)
check(home(6), 'three laps and she is home too')
check(driver(6).lapsLed == 0, 'she led none of them (got ' .. tostring(driver(6).lapsLed) .. ')')

-- Put in while the field is still pacing, and at the line with it at the green.
behindPace()
late(6, 'Eve')
putIn(6)
green()
lap(1); lap(2); lap(6)
check(driver(6).currentLap == driver(1).currentLap, 'put in on the pace lap, she starts lap 1 with the field')
for _ = 1, 3 do round(1, 2, 6) end
check(home(1) and home(6), 'and is home on the same lap')
check(driver(6).lapsLed == 0, 'with no lap led (got ' .. tostring(driver(6).lapsLed) .. ')')

-- At the line while it is still pacing: she drives the pace lap like the rest.
behindPace()
late(6, 'Eve')
putIn(6)
lap(6)
check(driver(6).currentLap == 1, 'the line under the pace lap puts her on the pace lap')
check(chatTo(6, 'You are on the pace lap') ~= nil and chatTo(6, 'You are racing') == nil, 'and she is told so')
seconds(60)
green()
lap(1); lap(2); lap(6, 61)
check(driver(6).currentLap == 2 and driver(6).lapsLed == 0 and driver(6).raceBest == nil,
  'which is not a lap led, nor timed (led ' .. tostring(driver(6).lapsLed) .. ', best '
  .. tostring(driver(6).raceBest) .. ')')
for _ = 1, 3 do round(1, 2, 6) end
check(home(1) and home(6), 'home on the same lap')

-- Out on the pace lap, and put back in once the race is on.
behindPace()
RM_onRetire(2)
green()
lap(1)
round(1)
chatClear()
putIn(2)
check(chatTo(2, 'lap 1 starts as you cross it') ~= nil, 'out on the pace lap, he comes back on lap 1')
lap(2)
check(driver(2).currentLap == 2, 'the pace lap he left is not driven again')
round(1, 2); round(1, 2)
check(home(1) and not home(2), 'two laps done')
round(2)
check(home(2), 'and three is the race')

-- Out with laps done: they stand, and every message has the lap the board does.
behindPace()
green()
lap(1); lap(2)
round(1, 2)
check(driver(2).currentLap == 3, 'Bob is on lap 2 of the race')
disconnect(2)
chatClear()
late(2, 'Bob')
check(chatTo(0, 'Bob is back (out on lap 2)') ~= nil, 'race control is told the lap he left on')
putIn(2)
check(chatTo(-1, 'Bob is back in the race on lap 2') ~= nil, 'the field too')
check(chatTo(2, 'lap 2 starts as you cross it') ~= nil, 'and Bob')
check(chatTo(0, 'Bob put in the race on lap 2') ~= nil, 'and race control again')
lap(2)
check(driver(2).currentLap == 3 and chatTo(2, 'You are racing: lap 2 starts now') ~= nil, 'his laps stand')
round(1, 2); round(1, 2)
check(home(1) and home(2), 'and he is home on the same lap')
seconds(6)
check(results:find('Lap 2: Bob put back in the race on lap 2', 1, true) ~= nil, 'and so is the results file')

-- ---------------------------------------------------------------------------
-- 8. QUALIFYING: the field's first crossing ended its out lap, and hers was the
--    drive to the line. The allowance is timed laps, the same for both.
-- ---------------------------------------------------------------------------
away(6)
RM_onSetQualiLimits(0, '{"laps":2,"seconds":0}')
RM_onStartQualifying(0)
RM_onStartCountdown(0)
RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
check(lastState.phase == 'qualifying', 'qualifying is running')
seconds(20)
lap(1); lap(2)
round(1, 2)
disconnect(2)
chatClear()
late(2, 'Bob')
late(6, 'Eve')
putIn(6); putIn(2)
check(chatTo(-1, 'Eve is joining the session on lap 1') ~= nil, 'Eve joins on lap 1')
check(chatTo(-1, 'Bob is back in the session on lap 2') ~= nil, 'Bob is back on his second timed lap')
lap(6); lap(2)
check(driver(6).currentLap == 2 and driver(2).currentLap == 3, 'an out lap is not owed, nor one done lost')
check(chatTo(6, 'You are on a timed lap') ~= nil, 'her first lap from the line is timed')
round(2, 6)
check(driver(2).status == 'finished' and driver(2).qualiLaps == 2, 'Bob has had his two')
check(driver(6).status == 'qualifying' and driver(6).qualiLaps == 1, 'and she has one left')
round(6)
check((driver(6) or {}).status ~= 'qualifying' and driver(6).qualiLaps == 2,
  'two timed laps and no third (got ' .. tostring(driver(6).qualiLaps) .. ')')

print(string.format('put_in_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
