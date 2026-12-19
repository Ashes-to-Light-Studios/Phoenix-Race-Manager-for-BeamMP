-- Headless test for TIRE WEAR, server side: the admin's switch, how fast and
-- how much grip a worn tire keeps, carried on every RM_Update. The wear itself
-- is each client's own car (tire_wear_test.lua).
--
-- Run from the repo root: lua5.3 tests/tire_wear_server_test.lua

local connected = { [1] = 'Alice', [2] = 'Bob' }
local lastState, registered = nil, {}
local chats = {}

MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (target, msg)
    chats[target] = chats[target] or {}
    table.insert(chats[target], msg)
  end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (_, event, payload)
    if event == 'RM_Update' then lastState = payload end
  end,
  RegisterEvent = function (event, fn) registered[event] = fn end,
  CreateEventTimer = function () end,
  CancelEventTimer = function () end,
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

local DATA = 'Resources/Server/PhoenixRM Server/Data/'
os.remove(DATA .. 'rules.json')
dofile('server/RaceManager/main.lua')

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end
local function chatTo(pid, text)
  for _, line in ipairs(chats[pid] or {}) do
    if line:find(text, 1, true) then return line end
  end
end

local ADMIN = 1
onInit()
RM_onLogin(ADMIN, '{"password":"phoenix"}')
RM_onSetReadyCheck(ADMIN, '{"on":false}')
for id in pairs(connected) do RM_onPlayerJoin(id) end
local CPS = '"checkpoints":[{"x":0,"y":100,"z":0,"hx":0,"hy":1},{"x":0,"y":200,"z":0,"hx":0,"hy":1}]'
local STARTS = '"startPositions":[{"x":0,"y":0,"z":0,"hx":0,"hy":1},{"x":0,"y":-8,"z":0,"hx":0,"hy":1}]'
RM_onSaveLayout(ADMIN, '{"name":"Wear","width":20,"height":8,"depth":2,"confirmDrop":true,'
  .. CPS .. ',' .. STARTS .. '}')
RM_onLoadLayout(ADMIN, '{"name":"Wear"}')

check(registered.RM_SetTireWear == 'RM_onSetTireWear', 'RM_SetTireWear is registered')

local w = lastState.tireWear
check(w and w.on == false and w.rate == 100 and w.grip == 85, 'off as shipped: 100% rate, 85% grip when worn')

RM_onSetTireWear(2, '{"on":true}')
check(lastState.tireWear.on == false, 'a driver cannot switch it on')

RM_onSetTireWear(ADMIN, '{"on":true,"rate":150,"grip":80}')
w = lastState.tireWear
check(w.on == true and w.rate == 150 and w.grip == 80, 'an admin switches it on, with a rate and a grip')
RM_onSetTireWear(ADMIN, '{"rate":5,"grip":10}')
w = lastState.tireWear
check(w.on == true and w.rate == 10 and w.grip == 50, 'at least 10% and 50%, and a value alone leaves it on')
RM_onSetTireWear(ADMIN, '{"rate":5000,"grip":100}')
w = lastState.tireWear
check(w.rate == 1000 and w.grip == 99, 'at most 1000% and 99%')
RM_onSetTireWear(ADMIN, '{"rate":149.6,"grip":84.5}')
w = lastState.tireWear
check(w.rate == 150 and w.grip == 85, 'whole percents')
RM_onSetTireWear(ADMIN, '{"on":false}')
w = lastState.tireWear
check(w.on == false and w.rate == 150, 'off keeps the numbers for next time')

-- Warm-up: its own switch beside wear.
check(w.warmup == false and w.warmRate == 100 and w.coldGrip == 90, 'warm-up off as shipped: 100% rate, 90% cold grip')
RM_onSetTireWear(2, '{"warmup":true}')
check(lastState.tireWear.warmup == false, 'a driver cannot switch warm-up on')
RM_onSetTireWear(ADMIN, '{"warmup":true,"warmRate":150,"coldGrip":80}')
w = lastState.tireWear
check(w.warmup == true and w.on == false and w.warmRate == 150 and w.coldGrip == 80,
  'an admin switches warm-up on without wear')
RM_onSetTireWear(ADMIN, '{"warmRate":5,"coldGrip":10}')
w = lastState.tireWear
check(w.warmup == true and w.warmRate == 25 and w.coldGrip == 50, 'at least 25% and 50%')
RM_onSetTireWear(ADMIN, '{"warmRate":5000,"coldGrip":100}')
w = lastState.tireWear
check(w.warmRate == 400 and w.coldGrip == 99, 'at most 400% and 99%')
RM_onSetTireWear(ADMIN, '{"warmup":false}')
check(lastState.tireWear.warmup == false and lastState.tireWear.warmRate == 400, 'off keeps the numbers')

-- Flat when worn out: off as shipped, its own switch beside wear.
check(lastState.tireWear.flat == false, 'a worn-out tire does not go flat as shipped')
RM_onSetTireWear(2, '{"flat":true}')
check(lastState.tireWear.flat == false, 'a driver cannot switch flats on')
RM_onSetTireWear(ADMIN, '{"flat":true}')
check(lastState.tireWear.flat == true, 'an admin can')
RM_onSetTireWear(ADMIN, '{"rate":120}')
check(lastState.tireWear.flat == true, 'a message without it leaves it')
RM_onSetTireWear(ADMIN, '{"flat":false}')
check(lastState.tireWear.flat == false, 'and takes it off')

-- Drivers may switch both off for their own car between events: race control's leave.
check(lastState.tireWear.optOut == false, 'drivers may not switch tires off as shipped')
RM_onSetTireWear(2, '{"optOut":true}')
check(lastState.tireWear.optOut == false, 'a driver cannot give themselves leave')
RM_onSetTireWear(ADMIN, '{"optOut":true}')
check(lastState.tireWear.optOut == true and lastState.tireWear.on == false, 'an admin gives it, the rest left as it was')
RM_onSetTireWear(ADMIN, '{"on":false}')
check(lastState.tireWear.optOut == true, 'a message without it leaves it')
RM_onSetTireWear(ADMIN, '{"optOut":false}')
check(lastState.tireWear.optOut == false, 'and takes it back')

-- Each switch added beside them: { wire name, rule }. Off as shipped, the
-- admin's alone, and left as it was by a message without it.
local SWITCHES = { { 'resetFresh', 'tireResetFresh' }, { 'brakeHeat', 'tireBrakeHeat' },
  { 'heatWear', 'tireHeatWear' }, { 'overheat', 'tireOverheat' }, { 'brakeCooling', 'brakeCooling' } }
for _, s in ipairs(SWITCHES) do
  local key, rule = s[1], s[2]
  check(lastState.tireWear[key] == false, rule .. ': off as shipped')
  RM_onSetTireWear(2, '{"' .. key .. '":true}')
  check(lastState.tireWear[key] == false, rule .. ': a driver cannot switch it on')
  RM_onSetTireWear(ADMIN, '{"' .. key .. '":true}')
  check(lastState.tireWear[key] == true and lastState.tireWear.on == false and lastState.tireWear.warmup == false,
    rule .. ': an admin can, the rest left as it was')
  RM_onSetTireWear(ADMIN, '{"rate":120}')
  check(lastState.tireWear[key] == true, rule .. ': a message without it leaves it')
  RM_onSetTireWear(ADMIN, '{"' .. key .. '":false}')
  check(lastState.tireWear[key] == false, rule .. ': and takes it off')
end
check(lastState.tireWear.hotGrip == 85, 'an overheated tire keeps 85% as shipped')
RM_onSetTireWear(2, '{"hotGrip":70}')
check(lastState.tireWear.hotGrip == 85, 'a driver cannot change it')
RM_onSetTireWear(ADMIN, '{"hotGrip":70}')
check(lastState.tireWear.hotGrip == 70, 'an admin can')
RM_onSetTireWear(ADMIN, '{"hotGrip":10}')
check(lastState.tireWear.hotGrip == 50, 'at least 50%')
RM_onSetTireWear(ADMIN, '{"hotGrip":100}')
check(lastState.tireWear.hotGrip == 99, 'at most 99%')
RM_onSetTireWear(ADMIN, '{"hotGrip":79.6}')
check(lastState.tireWear.hotGrip == 80, 'whole percents')
RM_onSetTireWear(ADMIN, '{"rate":120}')
check(lastState.tireWear.hotGrip == 80, 'a message without it leaves it')

-- A ruleset brings them back.
local NEW_ON = '{"resetFresh":true,"brakeHeat":true,"heatWear":true,"overheat":true,"brakeCooling":true,"hotGrip":72}'
local NEW_OFF = '{"resetFresh":false,"brakeHeat":false,"heatWear":false,"overheat":false,"brakeCooling":false,"hotGrip":85}'
local function allNew(want, hot)
  local t = lastState.tireWear
  for _, s in ipairs(SWITCHES) do if t[s[1]] ~= want then return false end end
  return t.hotGrip == hot
end
RM_onSetTireWear(ADMIN, NEW_ON)
RM_onRules(ADMIN, '{"op":"save","name":"Hot"}')
RM_onSetTireWear(ADMIN, NEW_OFF)
check(allNew(false, 85), 'all off again')
RM_onRules(ADMIN, '{"op":"load","name":"Hot"}')
check(allNew(true, 72), 'a ruleset brings every one of them back')
RM_onSetTireWear(ADMIN, NEW_OFF)

-- What drivers may pit for, how finely tires change, a set's time.
local p = lastState.pitStopRule
check(p.allowFuel == true and p.allowTires == true and p.allowRepair == true and p.tireChange == 'single'
  and p.tireSet == 6, 'shipped: every service, single tires, 6 s a set')
RM_onSetPitStopRule(2, '{"allowRepair":false}')
check(lastState.pitStopRule.allowRepair == true, 'a driver cannot change them')
RM_onSetPitStopRule(ADMIN, '{"allowRepair":false,"allowFuel":false,"tireChange":"pair","tireSet":7.3}')
p = lastState.pitStopRule
check(p.allowRepair == false and p.allowFuel == false and p.allowTires == true, 'an admin turns services off')
check(p.tireChange == 'pair' and p.tireSet == 7.5, 'pairs only, the set time in half seconds')
RM_onSetPitStopRule(ADMIN, '{"tireChange":"quarter","tireSet":500}')
p = lastState.pitStopRule
check(p.tireChange == 'pair' and p.tireSet == 60, 'an unknown change is ignored, the set time at most 60 s')
RM_onSetPitStopRule(ADMIN, '{"allowFuel":false,"allowTires":false,"allowRepair":false}')
p = lastState.pitStopRule
check(p.allowFuel == false and p.allowTires == false and p.allowRepair == false, 'all off: a stop and go')
check(p.lockPlan == false, 'the strategy is the drivers\' own as shipped')
RM_onSetPitStopRule(2, '{"lockPlan":true}')
check(lastState.pitStopRule.lockPlan == false, 'a driver cannot lock it')
RM_onSetPitStopRule(ADMIN, '{"lockPlan":true}')
check(lastState.pitStopRule.lockPlan == true and lastState.pitStopRule.allowRepair == false,
  'an admin locks it, the rest left as it was')
RM_onSetPitStopRule(ADMIN, '{"lockPlan":"yes"}')
check(lastState.pitStopRule.lockPlan == true, 'only a true or false moves it')
RM_onSetPitStopRule(ADMIN, '{"allowFuel":true,"allowTires":true,"allowRepair":true,"tireChange":"single","tireSet":6,"lockPlan":false}')

-- Locked while a session runs: a race is driven on the wear it started with.
RM_onGenerateGrid(ADMIN)
RM_onStartCountdown(ADMIN)
for _ = 1, 80 do
  if lastState.phase == 'racing' then break end
  RM_CountdownTick()
end
check(lastState.phase == 'racing', 'a race is running')
RM_onSetTireWear(ADMIN, '{"on":true}')
check(lastState.tireWear.on == false and chatTo(ADMIN, 'locked') ~= nil, 'locked while a session runs')
RM_onSetTireWear(ADMIN, NEW_ON)
check(allNew(false, 85), 'and so is every newer tire setting')

-- A ruleset carries it.
do
  local fh = io.open('server/RaceManager/rules.lua', 'r')
  local text = fh and fh:read('*a') or ''
  if fh then fh:close() end
  check(text:find("{ 'tireWear', 'bool' }", 1, true) ~= nil
    and text:find("{ 'tireWearRate', 'int', 10, 1000 }", 1, true) ~= nil
    and text:find("{ 'tireWearGrip', 'int', 50, 99 }", 1, true) ~= nil, 'rulesets keep the three settings')
  check(text:find("{ 'tireWarmup', 'bool' }", 1, true) ~= nil
    and text:find("{ 'tireWarmupRate', 'int', 25, 400 }", 1, true) ~= nil
    and text:find("{ 'tireColdGrip', 'int', 50, 99 }", 1, true) ~= nil, 'and the warm-up')
  check(text:find("{ 'tireOptOut', 'bool' }", 1, true) ~= nil, 'and whether drivers may switch them off')
  check(text:find("{ 'tireWearFlat', 'bool' }", 1, true) ~= nil, 'and whether worn-out tires go flat')
  check(text:find("{ 'pitTireSetSeconds', 'half', 0, 60 }", 1, true) ~= nil
    and text:find("{ 'pitAllowFuel', 'bool' }", 1, true) ~= nil
    and text:find("{ 'pitAllowTires', 'bool' }", 1, true) ~= nil
    and text:find("{ 'pitAllowRepair', 'bool' }", 1, true) ~= nil
    and text:find("{ 'pitTireChange',", 1, true) ~= nil, 'and the pit services allowed')
  check(text:find("{ 'pitLockPlan', 'bool' }", 1, true) ~= nil, 'and the strategy lock')
end

-- config.json: every setting written, read back, held to its range, and a file
-- from before they existed still loads.
do
  local function config(text)
    local fh = assert(io.open(DATA .. 'config.json', text and 'w' or 'r'))
    local out = nil
    if text then fh:write(text) else out = fh:read('*a') end
    fh:close()
    return out
  end
  local function boot()
    os.remove(DATA .. 'rules.json')
    dofile('server/RaceManager/main.lua')
    onInit()
    RM_onRequestState(ADMIN, '')
  end
  local shipped = config()
  for _, s in ipairs(SWITCHES) do
    check(shipped:find('"' .. s[2] .. '"%s*:%s*false') ~= nil, 'config.json carries ' .. s[2] .. ', off')
  end
  check(shipped:find('"tireHotGrip"%s*:%s*85') ~= nil, 'and tireHotGrip at 85')

  local edited = shipped:gsub('"tireHotGrip"%s*:%s*85', '"tireHotGrip": 64')
  for _, s in ipairs(SWITCHES) do edited = edited:gsub('("' .. s[2] .. '"%s*:%s*)false', '%1true') end
  config(edited)
  boot()
  check(allNew(true, 64), 'edited in config.json they apply')
  config((edited:gsub('"tireHotGrip"%s*:%s*64', '"tireHotGrip": 20')))
  boot()
  check(allNew(true, 85), 'a grip out of its range is refused for the shipped one')

  config('{"tireWear": true, "tireWearRate": 140, "tireWarmup": true, "tireOptOut": true}')
  boot()
  local t = lastState.tireWear
  check(t.on == true and t.rate == 140 and t.warmup == true and t.optOut == true, 'an older config.json still loads')
  check(allNew(false, 85), 'with every newer setting off')
  config(shipped)
end

print(string.format('tire_wear_server_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
