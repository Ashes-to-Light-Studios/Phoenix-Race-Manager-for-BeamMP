-- Headless test for THE PIT LANE SPEED and THE CAUTION SPEED LIMITER in
-- server/RaceManager/main.lua: the settings, who may change them, what every
-- client is told, and that they are kept.
--
-- The limiter itself is each client's (tests/speed_limiter_client_test.lua):
-- the server cannot touch a car. What it owes the clients: the pit lane speed,
-- the unit it was set in, whether the limiter holds it, the stall radius for a
-- layout with no pit entry and exit, and whether the caution speed is limited
-- as well as warned.
--
-- Run from the repo root: lua5.3 tests/pit_speed_test.lua
local connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob' }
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

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end
local function chatTo(pid, text)
  for _, m in ipairs(chatLog) do
    if (pid == nil or m.to == pid) and m.msg:find(text, 1, true) then return m.msg end
  end
  return nil
end
local function read(path)
  local f = io.open(path, 'r')
  if not f then return nil end
  local s = f:read('*a')
  f:close()
  return s
end
local function pit() return lastState.pitSpeed or {} end
local function caution() return lastState.cautionSpeed or {} end
local function boot()
  dofile('server/RaceManager/main.lua')
  onInit()
  for pid in pairs(connected) do RM_onPlayerJoin(pid) end
  RM_onLogin(0, '{"password":"phoenix"}')
  RM_onRequestState(0)
end

boot()
RM_onSetReadyCheck(0, '{"on":false}')
RM_onSetSpectating(0, '{"spectating":true}')

-- ---------------------------------------------------------------------------
-- 1. AS SHIPPED: 40 MPH in the pit lane, off; the caution speed held
-- ---------------------------------------------------------------------------
RM_onRequestState(0)
check(pit().v == 40 and pit().unit == 'mph', 'the pit lane speed starts at 40 MPH')
check(pit().limiter == false, 'and off: a layout with stalls and no gates would be held round them')
check(pit().radius == 15, 'and a 15 m stall radius for a layout with no pit entry and exit')
check(caution().limiter == true, 'the caution speed is held by the limiter too')
check(caution().warn == true and caution().v == 50, 'and is still the 50 MPH warning it was')

-- ---------------------------------------------------------------------------
-- 2. THE PIT LANE SPEED: an admin's, in their own units
-- ---------------------------------------------------------------------------
RM_onSetPitSpeed(1, '{"speed":20,"unit":"mph"}')
check(pit().v == 40, 'a driver cannot change it')
RM_onSetPitSpeed(1, '{"limiter":true}')
check(pit().limiter == false, 'nor switch it on')
RM_onSetPitSpeed(0, '{"speed":60,"unit":"kmh"}')
check(pit().v == 60 and pit().unit == 'kmh', 'an admin sets it in their own units')
RM_onSetPitSpeed(0, '{"speed":30,"unit":"knots"}')
check(pit().v == 60 and pit().unit == 'kmh', 'a unit that is not one is ignored')
RM_onSetPitSpeed(0, '{"speed":900,"unit":"mph"}')
check(pit().v == 200, 'too fast is held at 200')
RM_onSetPitSpeed(0, '{"speed":2,"unit":"mph"}')
check(pit().v == 10, 'too slow is held at 10')
RM_onSetPitSpeed(0, '{"speed":44.6,"unit":"mph"}')
check(pit().v == 45, 'whole numbers')
RM_onSetPitSpeed(0, '{"limiter":true}')
check(pit().limiter == true and pit().v == 45, 'the limiter is its own switch')
RM_onSetPitSpeed(0, '{"limiter":false}')
RM_onSetPitSpeed(0, '{"radius":25}')
check(pit().radius == 25 and pit().limiter == false, 'and so is the radius')
RM_onSetPitSpeed(0, '{"radius":500}')
check(pit().radius == 100, 'a radius is held at 100 m')
RM_onSetPitSpeed(0, '{"radius":1}')
check(pit().radius == 5, 'and at 5 m')
RM_onSetPitSpeed(0, '{"speed":35,"unit":"mph","limiter":true,"radius":20}')
check(pit().v == 35 and pit().limiter == true and pit().radius == 20, 'all at once')

-- ---------------------------------------------------------------------------
-- 3. THE CAUTION LIMITER: its own switch beside the warning
-- ---------------------------------------------------------------------------
RM_onSetCautionSpeed(2, '{"limiter":false}')
check(caution().limiter == true, 'a driver cannot switch it off')
RM_onSetCautionSpeed(0, '{"limiter":false}')
check(caution().limiter == false and caution().warn == true, 'an admin can, and the warning stays')
RM_onSetCautionSpeed(0, '{"speed":45,"unit":"mph"}')
check(caution().limiter == false and caution().v == 45, 'setting the speed leaves the limiter alone')
RM_onSetCautionSpeed(0, '{"limiter":true}')
check(caution().limiter == true, 'and back on')

-- The caution chat says the limiters hold it, only while they do.
RM_onGenerateGrid(0)
RM_onStartCountdown(0)
RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
RM_onLap(1, '{"lapTime":60.0}'); RM_onLap(2, '{"lapTime":61.0}')
chatLog = {}
RM_onCaution(0)
check(chatTo(-1, 'Caution speed 45 MPH (72 KM/H). Speed limiters hold it.') ~= nil,
  'the caution call says the speed and that the limiters hold it')
-- Not locked, a caution included: neither scores anything.
RM_onSetPitSpeed(0, '{"speed":30,"unit":"mph"}')
check(pit().v == 30, 'the pit lane speed can be changed under a caution')
RM_onSetCautionSpeed(0, '{"limiter":false}')
check(caution().limiter == false, 'and so can the caution limiter')
RM_onRestart(0)
RM_onSetFlag(0, '{"flag":"green"}')
for _ = 1, 20 do RM_Tick() end
chatLog = {}
RM_onCaution(0)
check(chatTo(-1, 'Caution speed 45 MPH (72 KM/H).') ~= nil
  and chatTo(-1, 'Speed limiters') == nil, 'with the limiter off, the speed alone')
RM_onRestart(0)
RM_onSetFlag(0, '{"flag":"green"}')

-- ---------------------------------------------------------------------------
-- 4. KEPT: Data/rules.json across a restart, and in a ruleset
-- ---------------------------------------------------------------------------
RM_onEndRace(0)
for _ = 1, 20 do RM_Tick() end
RM_onSetPitSpeed(0, '{"speed":50,"unit":"kmh","limiter":true,"radius":30}')
RM_onSetCautionSpeed(0, '{"limiter":false}')
local rules = read(DATA .. '/rules.json') or ''
check(rules:find('pitSpeedUnit', 1, true) ~= nil and rules:find('pitLaneRadius', 1, true) ~= nil,
  'the pit lane speed is kept in Data/rules.json')
check(rules:find('cautionSpeedLimiter', 1, true) ~= nil, 'and the caution limiter')

boot()
check(pit().v == 50 and pit().unit == 'kmh' and pit().limiter == true and pit().radius == 30,
  'a restart keeps the pit lane speed, its unit, its limiter and its radius')
check(caution().limiter == false, 'and the caution limiter switched off')

RM_onRules(0, '{"op":"save","name":"Short pits"}')
RM_onSetPitSpeed(0, '{"speed":80,"unit":"mph","limiter":false,"radius":10}')
RM_onSetCautionSpeed(0, '{"limiter":true}')
RM_onRules(0, '{"op":"load","name":"Short pits"}')
check(pit().v == 50 and pit().unit == 'kmh' and pit().limiter == true and pit().radius == 30,
  'a ruleset carries the pit lane speed')
check(caution().limiter == false, 'and the caution limiter')

print(string.format('pit_speed_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
