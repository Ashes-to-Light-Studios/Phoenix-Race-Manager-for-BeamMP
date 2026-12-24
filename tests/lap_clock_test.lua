-- Headless test for lap times held to the server's clock (race.lapTooQuick in
-- server/RaceManager/main.lua).
--
-- A lap time is measured in the driver's game and sent. The server times the
-- same lap line to line, a little loosely: lag and a stutter both shorten an
-- honest lap against it.
--   * a time far quicker than the server measured sets nothing, the lap counts,
--     and the driver and race control are told
--   * a time inside the slack stands, and so does any slower one
--   * the clock runs from the line, or from the green for a one-lap race, and
--     starts again each session
--
-- Run from the repo root: lua tests/lap_clock_test.lua

local DATA = 'Resources/Server/PhoenixRM Server/Data'
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local connected = { [0] = 'Admin', [1] = 'Bob', [2] = 'Cara' }
local chat, state = {}, nil
MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (target, msg) chat[#chat + 1] = { target = target, msg = msg } end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (_, event, payload)
    if event == 'RM_Update' then state = payload end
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
    local f = load('return ' .. s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}'))
    if not f then error('json: parse failed', 0) end
    return f()
  end,
}

local function drive(seconds) for _ = 1, math.floor(seconds * 10 + 0.5) do RM_Tick() end end
local function lap(pid, t) RM_onLap(pid, '{"lapTime":' .. t .. '}') end
local function row(name)
  for _, d in pairs(state.drivers) do if d.name == name then return d end end
  return {}
end
local function told(needle, target)
  for _, c in ipairs(chat) do
    if c.target == target and c.msg:find(needle, 1, true) then return true end
  end
  return false
end
local function go()
  RM_onStartCountdown(0)
  for _ = 1, 3 do RM_CountdownTick() end
  chat = {}
end
local function quali()
  RM_onSetQualiLimits(0, '{"laps":0,"seconds":0}')
  RM_onStartQualifying(0)
  go()
end
local function race(laps)
  RM_onSetTotalLaps(0, '{"laps":' .. laps .. '}')
  RM_onGenerateGrid(0)
  go()
end
local function boot()
  dofile('server/RaceManager/main.lua')
  onInit()
  for pid in pairs(connected) do RM_onPlayerJoin(pid) end
  RM_onLogin(0, '{"password":"phoenix"}')
  RM_onSetReadyCheck(0, '{"on":false}')
end

boot()

-- ---------------------------------------------------------------------------
-- 1. Qualifying
-- ---------------------------------------------------------------------------
quali()
drive(30); lap(1, 30)              -- the out lap
drive(90); lap(1, 90)
check(row('Bob').qualiBest == 90, 'a lap the server agrees with counts')
drive(90); lap(1, 85.5)
check(row('Bob').qualiBest == 85.5, 'so does one inside the slack: lag and a stutter do that')
check(not told('Lap not timed', 1), 'and nobody is told anything')
drive(90); lap(1, 60)
check(row('Bob').qualiBest == 85.5, 'a minute for a lap of ninety seconds sets nothing')
check(row('Bob').qualiLaps == 3, 'and the lap counts')
check(told('Lap not timed', 1), 'the driver is told')
check(told('Race control: Bob sent a lap of 1:00.000', 0), 'and race control')
check(not told('Race control', 2), 'and no other driver')
drive(80); lap(1, 80)
check(row('Bob').qualiBest == 80, 'the lap after it is timed from the line as usual')
drive(60); lap(1, 88)
check(row('Bob').qualiBest == 80 and row('Bob').lastLap == 88,
  'a time slower than the server measured stands: its clock can run slow')
RM_onEndRace(0)

-- ---------------------------------------------------------------------------
-- 2. A race, and the clock starting again with it
-- ---------------------------------------------------------------------------
race(3)
drive(40); lap(1, 40)              -- the launch sets no time
check(row('Bob').raceBest == nil and not told('Lap not timed', 1), 'the launch is not judged')
drive(70); lap(1, 20)
check(row('Bob').raceBest == nil, 'an impossible race lap is no best lap')
check(row('Bob').currentLap == 3, 'and still counts toward the distance')
drive(70); lap(1, 70)
check(row('Bob').raceBest == 70, 'an honest one is')
RM_onEndRace(0)

-- One lap is timed from the green.
race(1)
drive(60); lap(1, 20)
check(told('Lap not timed', 1), 'a one-lap race is timed from the green')
lap(2, 60)
check(row('Cara').raceBest == 60, 'and an honest lap of it stands')
RM_onEndRace(0)

-- ---------------------------------------------------------------------------
-- 3. The setting
-- ---------------------------------------------------------------------------
local path = DATA .. '/config.json'
local f = assert(io.open(path, 'r')); local text = f:read('*a'); f:close()
local n
text, n = text:gsub('("lapTimeSlack":%s*)5', '%10')
check(n == 1, 'lapTimeSlack is in config.json, 5 as shipped')
f = assert(io.open(path, 'w')); f:write(text); f:close()
boot()
quali()
drive(30); lap(1, 30)
drive(90); lap(1, 60)
check(row('Bob').qualiBest == 60, '0 turns the check off')

if fails == 0 then
  print('lap_clock_test: ' .. checks .. ' checks, 0 failures')
else
  print('lap_clock_test: ' .. fails .. ' FAILURES of ' .. checks .. ' checks')
  os.exit(1)
end
