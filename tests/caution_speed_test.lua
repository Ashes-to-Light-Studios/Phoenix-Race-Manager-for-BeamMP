-- Headless test for THE CAUTION SPEED in server/RaceManager/main.lua: the
-- setting, who may change it, what the field is told, and the row a client
-- reads its lock off.
--
-- The warning itself is the client's (tests/caution_speed_client_test.lua).
-- What the server owes it: the number, the unit it was set in, whether to warn,
-- and cautionDown on a car's row from the moment its caution place locks.
--
-- Run from the repo root: lua5.3 tests/caution_speed_test.lua
local connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob', [3] = 'Cara' }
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
local function lap(pid) RM_onLap(pid, '{"lapTime":60.0}') end
local function report(pid, lapNum, cp, dist)
  RM_onProgress(pid, string.format('{"lap":%d,"cp":%d,"dist":%.1f}', lapNum, cp, dist))
end
local function speed() return lastState.cautionSpeed or {} end
local function read(path)
  local f = io.open(path, 'r')
  if not f then return nil end
  local s = f:read('*a')
  f:close()
  return s
end

onInit()
RM_onLogin(0, '{"password":"phoenix"}'); RM_onSetReadyCheck(0, '{"on":false}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetTotalLaps(0, '{"laps":20}')

-- ---------------------------------------------------------------------------
-- 1. THE SETTING: 50 MPH and warned, as the pace lap always said
-- ---------------------------------------------------------------------------
RM_onRequestState(0)
check(speed().v == 50 and speed().unit == 'mph', 'the caution speed starts at 50 MPH')
check(speed().warn == true, 'with the warning on')

RM_onSetCautionSpeed(3, '{"speed":30,"unit":"mph"}')
check(speed().v == 50, 'a driver cannot change it')
RM_onSetCautionSpeed(0, '{"speed":80,"unit":"kmh"}')
check(speed().v == 80 and speed().unit == 'kmh', 'an admin sets it in their own units')
RM_onSetCautionSpeed(0, '{"speed":60,"unit":"knots"}')
check(speed().v == 80 and speed().unit == 'kmh', 'a unit that is not one is ignored')
RM_onSetCautionSpeed(0, '{"speed":500,"unit":"mph"}')
check(speed().v == 200, 'too fast is held at 200')
RM_onSetCautionSpeed(0, '{"speed":3,"unit":"mph"}')
check(speed().v == 10, 'too slow is held at 10')
RM_onSetCautionSpeed(0, '{"speed":44.6,"unit":"mph"}')
check(speed().v == 45, 'whole numbers')
RM_onSetCautionSpeed(0, '{"warn":false}')
check(speed().warn == false and speed().v == 45, 'the warning is its own switch')
RM_onSetCautionSpeed(0, '{"warn":true}')
RM_onSetCautionSpeed(0, '{"speed":50,"unit":"mph"}')
check(speed().v == 50 and speed().unit == 'mph' and speed().warn == true, 'and back')

local rules = read(DATA .. '/rules.json') or ''
check(rules:find('cautionSpeedUnit', 1, true) ~= nil,
  'the caution speed is kept in Data/rules.json, so a restart keeps it')

-- ---------------------------------------------------------------------------
-- 2. RACE BACK TO THE LINE: the lock is on each row as its car crosses
-- ---------------------------------------------------------------------------
-- Alice leads Bob, then Cara, all on lap 3.
RM_onGenerateGrid(0)
RM_onStartCountdown(0)
RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
lap(1); lap(2); lap(3)
lap(1); lap(2); lap(3)
report(1, 3, 2, 100.0); report(2, 3, 2, 150.0); report(3, 3, 2, 200.0)
seconds(0.5)

chatClear()
RM_onCaution(0)
check(lastState.cautionPending == true, 'the caution is called, raced back to')
check(chatTo(-1, 'Caution speed 50 MPH (80 KM/H).') ~= nil,
  'the field is told the caution speed, in both units')
check(driver(1).cautionDown == nil and driver(2).cautionDown == nil,
  'nobody is locked while the field races back')

chatClear()
lap(1)
check(lastState.caution == true, 'the leader makes it official')
check(driver(1).cautionDown == 0, 'and is locked: the leader is held to the speed first')
check(driver(2).cautionDown == nil and driver(3).cautionDown == nil,
  'the cars behind are still racing back')
check(chatTo(-1, 'Caution speed 50 MPH (80 KM/H).') ~= nil, 'told again as it goes out')
lap(2)
check(driver(2).cautionDown == 0, 'the next car locks at its own crossing')
check(driver(3).cautionDown == nil, 'and the last is still on its way')

-- Not locked, a caution included: it scores nothing.
RM_onSetCautionSpeed(0, '{"speed":40,"unit":"mph"}')
check(speed().v == 40, 'the speed can be changed under a caution')
RM_onSetCautionSpeed(0, '{"speed":50,"unit":"mph"}')

lap(3)
RM_onRestart(0)
RM_onSetFlag(0, '{"flag":"green"}')
check(lastState.caution ~= true, 'the green ends it')
check(driver(1).cautionDown == nil and driver(3).cautionDown == nil,
  'and every lock goes with it')

-- ---------------------------------------------------------------------------
-- 3. FREEZE AT THE CALL: every car locked at once
-- ---------------------------------------------------------------------------
RM_onSetCautionMode(0, '{"mode":"call"}')
seconds(1)
chatClear()
RM_onCaution(0)
check(lastState.caution == true, 'frozen at the call, official at once')
check(driver(1).cautionDown ~= nil and driver(2).cautionDown ~= nil and driver(3).cautionDown ~= nil,
  'and every car on track is locked, so the whole field is held to the speed')
check(chatTo(-1, 'Caution speed 50 MPH (80 KM/H).') ~= nil, 'and told it')
RM_onRestart(0)
RM_onSetFlag(0, '{"flag":"green"}')

-- ---------------------------------------------------------------------------
-- 4. THE WARNING OFF: the speed is not said under a caution
-- ---------------------------------------------------------------------------
RM_onSetCautionSpeed(0, '{"warn":false}')
seconds(1)
chatClear()
RM_onCaution(0)
check(chatTo(-1, 'FROZEN AS OF NOW') ~= nil, 'the caution is still called')
check(chatTo(-1, 'Caution speed') == nil, 'without a speed nobody is warned about')

print(string.format('caution_speed_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
