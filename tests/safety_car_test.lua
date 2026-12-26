-- Headless test for THE SAFETY CAR in server/RaceManager/caution.lua
-- (caution.packWatch): under a caution only the leader is held to the caution
-- speed at first, and every other locked car once it has caught the car ahead
-- on the road. The verdict is `inPack` on each row; the client holds its own
-- car on it (tests/safety_car_client_test.lua).
--
-- Measured in metres along the route from the progress reports: whole laps,
-- the legs cleared, and the part of the next leg driven.
--
-- Run from the repo root: lua5.3 tests/safety_car_test.lua
local connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob', [3] = 'Cara', [4] = 'Dan' }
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
local function read(path)
  local f = io.open(path, 'r')
  if not f then return nil end
  local s = f:read('*a')
  f:close()
  return s
end
-- Who is in the pack, as a string the failures can print: '1 2 . .'.
local function pack()
  local t = {}
  for pid = 1, 4 do t[pid] = driver(pid).inPack == true and tostring(pid) or '.' end
  return table.concat(t, ' ')
end
local function race3()
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
  -- Everyone on lap 3: two laps done.
  for _ = 1, 2 do lap(1); lap(2); lap(3); lap(4) end
end

onInit()
RM_onLogin(0, '{"password":"phoenix"}'); RM_onSetReadyCheck(0, '{"on":false}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetTotalLaps(0, '{"laps":20}')
RM_onSetCautionMode(0, '{"mode":"call"}')

-- ---------------------------------------------------------------------------
-- 1. THE SETTING: off as shipped, an admin's, kept with the rules
-- ---------------------------------------------------------------------------
RM_onRequestState(0)
check(lastState.cautionSpeed.leader == false, 'the safety car is off as shipped')
check(lastState.cautionSpeed.gap == 20, 'caught up within 20 m as shipped')
RM_onSetCautionSpeed(3, '{"leader":true}')
check(lastState.cautionSpeed.leader == false, 'a driver cannot switch it on')
RM_onSetCautionSpeed(3, '{"gap":90}')
check(lastState.cautionSpeed.gap == 20, 'nor change the gap')
RM_onSetCautionSpeed(0, '{"leader":true}')
check(lastState.cautionSpeed.leader == true, 'an admin can')
check(lastState.cautionSpeed.v == 50 and lastState.cautionSpeed.warn == true,
  'and the speed and the warning are left as they were')
RM_onSetCautionSpeed(0, '{"gap":5}')
check(lastState.cautionSpeed.gap == 10, 'the gap is 10 m at least')
RM_onSetCautionSpeed(0, '{"gap":900}')
check(lastState.cautionSpeed.gap == 200, 'and 200 m at most')
RM_onSetCautionSpeed(0, '{"gap":20}')
local rules = read(DATA .. '/rules.json') or ''
check(rules:find('cautionSpeedLeader', 1, true) ~= nil and rules:find('cautionCatchGap', 1, true) ~= nil,
  'both kept in Data/rules.json, so a restart keeps them')

-- ---------------------------------------------------------------------------
-- 2. NO ROUTE TO MEASURE ALONG: the whole field, and race control is told
-- ---------------------------------------------------------------------------
race3()
report(1, 3, 2, 10.0); report(2, 3, 2, 300.0); report(3, 3, 1, 10.0); report(4, 3, 1, 900.0)
seconds(0.5)
chatClear()
RM_onCaution(0)
check(pack() == '1 2 3 4', 'with no saved route every locked car is held (got ' .. pack() .. ')')
check(chatTo(0, 'needs a saved layout') ~= nil, 'and race control is told why')
RM_onSetFlag(0, '{"flag":"green"}')
seconds(0.5)
check(pack() == '. . . .', 'and the green ends it (got ' .. pack() .. ')')
RM_onResetLeaderboard(0)

-- A square circuit, 100 m a side: the line at (0,0), then three gates. Every
-- leg is 100 m and a lap is 400.
RM_onSaveLayout(0, '{"name":"Square","width":20,"checkpoints":['
  .. '{"x":100,"y":0,"z":0,"hx":1,"hy":0},'
  .. '{"x":100,"y":100,"z":0,"hx":0,"hy":1},'
  .. '{"x":0,"y":100,"z":0,"hx":-1,"hy":0},'
  .. '{"x":0,"y":0,"z":0,"hx":0,"hy":-1}]}')
RM_onLoadLayout(0, '{"name":"Square"}')
RM_onSetSpectating(0, '{"spectating":true}')

-- ---------------------------------------------------------------------------
-- 3. A CLOSE FIELD AT THE CALL: only the car on the leader's tail is held
-- ---------------------------------------------------------------------------
-- Alice 1050 m in, Bob 15 m behind her, Cara 40 m behind Bob, Dan 5 m behind
-- Cara. The first safety car counted 50 m as caught up, which held all four
-- of them at once: the report that there was nothing to catch up.
race3()
report(1, 3, 2, 50.0)   -- 800 + 200 + 50
report(2, 3, 2, 65.0)   -- 1035
report(3, 3, 1, 5.0)    -- 995
report(4, 3, 1, 10.0)   -- 990
seconds(0.5)
chatClear()
RM_onCaution(0)
check(lastState.caution == true, 'frozen at the call')
check(chatTo(-1, 'SAFETY CAR') ~= nil, 'the field is told it is a safety car')
check(chatTo(0, 'needs a saved layout') == nil, 'with a layout, race control is not told it cannot')
check(pack() == '1 2 . .',
  'the leader is held, and the car 15 m behind her; 40 m back is not caught up (got ' .. pack() .. ')')

-- The gap is live.
RM_onSetCautionSpeed(0, '{"gap":45}')
check(pack() == '1 2 3 4', 'at 45 m Cara and Dan count as caught up (got ' .. pack() .. ')')
RM_onSetCautionSpeed(0, '{"gap":10}')
check(pack() == '1 2 . .', 'at 10 m Cara, 40 m back, is let go at 30 (got ' .. pack() .. ')')
RM_onSetCautionSpeed(0, '{"gap":20}')
check(pack() == '1 2 . .', 'and at 20 m she still has to close up (got ' .. pack() .. ')')

-- Cara closes to 10 m behind Bob: held. Dan is 35 m behind her now.
report(3, 3, 2, 75.0)   -- 1025
seconds(0.5)
check(pack() == '1 2 3 .', 'Cara has caught up and is held (got ' .. pack() .. ')')
report(4, 3, 2, 80.0)   -- 1020
seconds(0.5)
check(pack() == '1 2 3 4', 'and Dan, once he has caught her (got ' .. pack() .. ')')

-- ---------------------------------------------------------------------------
-- 4. FALLING BACK: three times the gap to leave, the gap to come back
-- ---------------------------------------------------------------------------
report(1, 3, 2, 20.0)   -- 1080: Bob 45 m back
seconds(0.5)
check(pack() == '1 2 3 4', 'a car that has dropped 45 m back is still held (got ' .. pack() .. ')')
report(1, 3, 3, 100.0)  -- 1100: Bob 65 m back
seconds(0.5)
check(pack() == '1 . . .',
  '65 m back he is free to close up, and the cars behind him follow him (got ' .. pack() .. ')')
report(2, 3, 2, 25.0)   -- 1075: 25 m back
seconds(0.5)
check(pack() == '1 . . .', 'not back in at 25 m: the gap is 20 (got ' .. pack() .. ')')
report(2, 3, 2, 15.0)   -- 1085: 15 m back
seconds(0.5)
check(pack() == '1 2 . .', 'held again at 15 m (got ' .. pack() .. ')')

-- ---------------------------------------------------------------------------
-- 5. THE LEADER PITS: the car that goes by paces it
-- ---------------------------------------------------------------------------
-- Alice stops 10 m short of the line; Bob, Cara and Dan go by on the track.
report(1, 3, 3, 10.0)   -- 1190
report(2, 3, 3, 5.0)    -- 1195: 5 m past her
report(3, 3, 3, 15.0)   -- 1185
report(4, 3, 3, 20.0)   -- 1180
seconds(0.5)
check(pack() == '1 2 3 4', 'Bob leads on the road, and everyone is close (got ' .. pack() .. ')')
lap(2); lap(3); lap(4)
report(2, 4, 1, 30.0)   -- 1200 + 100 + 70 = 1370
report(3, 4, 1, 40.0)   -- 1360
report(4, 4, 1, 45.0)   -- 1355: 165 m clear of Alice
seconds(0.5)
check(pack() == '. 2 3 4',
  'Bob paces the field and Alice, in the pits, has to catch it (got ' .. pack() .. ')')
check(lastState.caution == true, 'the caution is still out')

-- ---------------------------------------------------------------------------
-- 6. OFF, AND THE GREEN
-- ---------------------------------------------------------------------------
RM_onSetCautionSpeed(0, '{"leader":false}')
check(pack() == '. . . .', 'switched off, nobody is in a pack: every locked car is held '
  .. 'by its lock (got ' .. pack() .. ')')
RM_onSetCautionSpeed(0, '{"leader":true}')
check(pack() == '. 2 3 4', 'and back on (got ' .. pack() .. ')')
RM_onSetCautionSpeed(0, '{"warn":false}')
check(pack() == '. . . .', 'nor with the warning off, which holds nobody (got ' .. pack() .. ')')
RM_onSetCautionSpeed(0, '{"warn":true}')
RM_onSetFlag(0, '{"flag":"green"}')
seconds(0.5)
check(lastState.caution ~= true and pack() == '. . . .', 'the green ends it (got ' .. pack() .. ')')

-- ---------------------------------------------------------------------------
-- 7. RACE BACK TO THE LINE: each car measured as its own crossing locks it
-- ---------------------------------------------------------------------------
-- Bob leads Cara and Dan on lap 4; Alice is a lap down and stays out of it.
RM_onSetCautionMode(0, '{"mode":"line"}')
RM_onCaution(0)
seconds(0.5)
check(lastState.cautionPending == true and pack() == '. . . .',
  'racing back to the line, nobody is held (got ' .. pack() .. ')')
lap(2)                  -- Bob makes it official
report(2, 5, 0, 70.0)   -- 1600 + 30
seconds(0.5)
check(lastState.caution == true and pack() == '. 2 . .',
  'the leader is held from his crossing (got ' .. pack() .. ')')
lap(3)                  -- Cara locks at the line, 30 m behind him
seconds(0.5)
check(driver(3).cautionDown ~= nil and pack() == '. 2 . .',
  'Cara locks 30 m back and is free to close up (got ' .. pack() .. ')')
report(3, 5, 0, 85.0)   -- 1615
seconds(0.5)
check(pack() == '. 2 3 .', 'held once 15 m behind him (got ' .. pack() .. ')')
lap(4)                  -- Dan locks 15 m behind Cara
seconds(0.5)
check(pack() == '. 2 3 4', 'Dan locks already caught up, and is held at once (got ' .. pack() .. ')')
RM_onSetFlag(0, '{"flag":"green"}')

print(string.format('safety_car_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
