-- Headless test for LEADER ONLY in server/RaceManager/caution.lua
-- (caution.packWatch with cautionLeaderOnly): under a caution the front car is
-- the only one held to the caution speed, ever. Every other car is free to
-- close up, however close it gets. The verdict is `inPack` on each row, as for
-- the safety car (tests/safety_car_test.lua). On the pace lap Leader only holds
-- the pace leader alone the same way.
--
-- Run from the repo root: lua5.3 tests/leader_only_test.lua
local connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob', [3] = 'Cara', [4] = 'Dan' }
local lastState = nil
local chatLog   = {}
local notices   = {}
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
    if event == 'RM_Notice' then notices[#notices + 1] = payload end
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
check(lastState.cautionSpeed.only == nil, 'leader only is off as shipped')
RM_onSetCautionSpeed(3, '{"leader":true,"only":true}')
check(lastState.cautionSpeed.leader == false and lastState.cautionSpeed.only == nil,
  'a driver cannot switch it on')
RM_onSetCautionSpeed(0, '{"only":true}')
check(lastState.cautionSpeed.only == nil, 'without the safety car it is not on the wire: the whole field is held')
RM_onSetCautionSpeed(0, '{"leader":true,"only":true}')
check(lastState.cautionSpeed.leader == true and lastState.cautionSpeed.only == true, 'an admin can')
local rules = read(DATA .. '/rules.json') or ''
check(rules:find('cautionLeaderOnly', 1, true) ~= nil, 'kept in Data/rules.json, so a restart keeps it')

-- ---------------------------------------------------------------------------
-- 2. NO ROUTE TO MEASURE ALONG: the frozen leader, and nobody else
-- ---------------------------------------------------------------------------
race3()
report(1, 3, 2, 10.0); report(2, 3, 2, 300.0); report(3, 3, 1, 10.0); report(4, 3, 1, 900.0)
seconds(0.5)
chatClear()
RM_onCaution(0)
check(pack() == '1 . . .', 'with no saved route the frozen leader alone is held (got ' .. pack() .. ')')
check(chatTo(0, 'needs a saved layout') == nil, 'and needs no route to say so')
check(chatTo(-1, 'LEADER ONLY') ~= nil, 'the field is told only the leader is held')
RM_onSetFlag(0, '{"flag":"green"}')
seconds(0.5)
check(pack() == '. . . .', 'and the green ends it (got ' .. pack() .. ')')
RM_onResetLeaderboard(0)

RM_onSaveLayout(0, '{"name":"Square","width":20,"checkpoints":['
  .. '{"x":100,"y":0,"z":0,"hx":1,"hy":0},'
  .. '{"x":100,"y":100,"z":0,"hx":0,"hy":1},'
  .. '{"x":0,"y":100,"z":0,"hx":-1,"hy":0},'
  .. '{"x":0,"y":0,"z":0,"hx":0,"hy":-1}]}')
RM_onLoadLayout(0, '{"name":"Square"}')
RM_onSetSpectating(0, '{"spectating":true}')

-- ---------------------------------------------------------------------------
-- 3. A CLOSE FIELD: still only the leader, however close the rest are
-- ---------------------------------------------------------------------------
race3()
report(1, 3, 2, 50.0)   -- 1050
report(2, 3, 2, 55.0)   -- 1045: 5 m behind her
report(3, 3, 2, 60.0)   -- 1040
report(4, 3, 2, 65.0)   -- 1035
seconds(0.5)
RM_onCaution(0)
check(lastState.caution == true, 'frozen at the call')
check(pack() == '1 . . .', 'a field nose to tail: the leader alone is held (got ' .. pack() .. ')')
RM_onSetCautionSpeed(0, '{"gap":200}')
check(pack() == '1 . . .', 'the catch distance plays no part (got ' .. pack() .. ')')

-- ---------------------------------------------------------------------------
-- 4. THE LEADER PITS: the car that goes by is the one held
-- ---------------------------------------------------------------------------
report(1, 3, 3, 10.0)   -- 1190
report(2, 3, 3, 5.0)    -- 1195
seconds(0.5)
check(pack() == '. 2 . .', 'Bob, past her on the road, paces the field (got ' .. pack() .. ')')

-- ---------------------------------------------------------------------------
-- 5. BACK TO THE SAFETY CAR, AND THE GREEN
-- ---------------------------------------------------------------------------
RM_onSetCautionSpeed(0, '{"only":false}')
check(lastState.cautionSpeed.only == nil and lastState.cautionSpeed.leader == true,
  'off again: the safety car')
check(pack() == '1 2 3 4', 'whose pack takes every car caught up (got ' .. pack() .. ')')
RM_onSetCautionSpeed(0, '{"only":true}')
check(pack() == '. 2 . .', 'and on (got ' .. pack() .. ')')
RM_onSetFlag(0, '{"flag":"green"}')
seconds(0.5)
check(lastState.caution ~= true and pack() == '. . . .', 'the green ends it (got ' .. pack() .. ')')

-- ---------------------------------------------------------------------------
-- 6. THE PACE LAP: the pace leader alone is held, from the release
-- ---------------------------------------------------------------------------
local function notice(msg)
  for _, n in ipairs(notices) do
    if n.msg == msg then return n end
  end
end
RM_onResetLeaderboard(0)
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetPaceLap(0, '{"enabled":true}')
check(lastState.paceLap == true, 'the pace lap is armed')
RM_onGenerateGrid(0)
local pole = nil
for pid = 1, 4 do if driver(pid).gridPos == 1 then pole = pid end end
check(pole ~= nil, 'somebody is on pole')
local function only(pid)
  local t = {}
  for p = 1, 4 do t[p] = p == pid and tostring(p) or '.' end
  return table.concat(t, ' ')
end
notices = {}
RM_onStartRace(0)
check(lastState.pacing == true, 'released behind the pace car')
check(pack() == only(pole), 'the pole sitter alone is held, on the release push (got ' .. pack() .. ')')
local n = notice('PACE LAP')
check(n and n.sub:find('Only the leader is held to 50 MPH', 1, true) ~= nil
  and n.sub:find('free to close up', 1, true) ~= nil,
  'the field is told only the leader is held (got ' .. tostring(n and n.sub) .. ')')
-- The pole sitter retires: the leader on the road paces the field.
local others = {}
for pid = 1, 4 do if pid ~= pole then others[#others + 1] = pid end end
report(others[1], 1, 1, 80.0)
report(others[2], 1, 2, 90.0)
report(others[3], 1, 1, 40.0)
seconds(0.5)
check(pack() == only(pole), 'still the pole sitter while it is on the pace lap (got ' .. pack() .. ')')
RM_onRetire(pole)
seconds(0.5)
check(pack() == only(others[2]), 'P1 retired: the leader on the road is held (got ' .. pack() .. ')')
-- The safety car without Leader only holds the whole field (the client's own
-- rule), so nobody is singled out.
RM_onSetCautionSpeed(0, '{"only":false}')
check(pack() == '. . . .', 'the safety car alone singles nobody out on the pace lap (got ' .. pack() .. ')')
RM_onSetCautionSpeed(0, '{"only":true,"warn":false}')
check(pack() == '. . . .', 'nor does Leader only with the warning off (got ' .. pack() .. ')')
RM_onSetCautionSpeed(0, '{"warn":true}')
check(pack() == only(others[2]), 'warned again: the leader is held (got ' .. pack() .. ')')
RM_onSetFlag(0, '{"flag":"green"}')
seconds(0.5)
check(lastState.pacing ~= true and pack() == '. . . .', 'the green ends it (got ' .. pack() .. ')')

print(string.format('leader_only_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
