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

print(string.format('put_in_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
