-- Headless test for the crash damage rule (main.lua, RM_SetCrashDamage): what a
-- PhoenixMP server is told, when, and that BeamMP is asked nothing.
-- Run from the repo root: lua5.3 tests/crash_damage_test.lua

local connected = { [0] = 'Guest_A', [1] = 'Guest_B' }
local sent, chat, told = {}, {}, {}
MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (_, text) chat[#chat + 1] = text end,
  GetPlayers = function () return { [0] = 'Guest_A', [1] = 'Guest_B' } end,
  TriggerClientEvent = function (target, event, payload)
    sent[#sent + 1] = { target = target, event = event, payload = payload }
  end,
  RegisterEvent = function () end, CreateEventTimer = function () end, CancelEventTimer = function () end,
  Settings = { Map = 0 }, Get = function () return '/levels/gridmap_v2/info.json' end,
}
Util = {
  JsonEncode = function (t) return t end,
  JsonDecode = function (s)
    return load('return ' .. s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}'))()
  end,
}
FS = { CreateDirectory = function () end, ListFiles = function () return {} end }
local realPrint = print
print = function () end

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; realPrint('FAIL: ' .. msg) end
end
local function state()
  RM_onRequestState(0)
  for i = #sent, 1, -1 do
    if sent[i].event == 'RM_Update' then return sent[i].payload end
  end
end

dofile('server/RaceManager/main.lua')
local race = require('discord').host.race
onInit()
RM_onLogin(0, '{"password":"phoenix"}')
RM_onSetReadyCheck(0, '{"on":false}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end

-- BeamMP has no such setting: no row in the panel, and nothing breaks.
check(state().crashDamage == nil, 'without MP.SetCarDamage the panel is not told of it')
RM_onSetCrashDamage(0, '{"mode":"matching"}')
check(race.crashDamage == 'matching' and race.crashTold == nil, 'and the rule is only kept')
RM_onSetCrashDamage(0, '{"mode":"auto"}')

function MP.SetCarDamage(mode) told[#told + 1] = mode return true end
check(state().crashDamage == 'auto', 'it ships as automatic')
check(#told == 1 and told[1] == 'smooth', 'which is smooth with no derby on')
RM_onSetTotalLaps(0, '{"laps":2}')
check(#told == 1, 'and is said once, not on every push')

RM_onSetCrashDamage(0, '{"mode":"matching"}')
check(told[#told] == 'matching' and state().crashDamage == 'matching', 'an admin picks matching wrecks')
RM_onSetCrashDamage(0, '{"mode":"soft"}')
RM_onSetCrashDamage(1, '{"mode":"smooth"}')
check(state().crashDamage == 'matching' and #told == 2, 'a word it does not know and a driver are refused')

-- Each event its own: it goes with the ruleset.
RM_onRules(0, '{"op":"save","name":"Bangers"}')
RM_onRules(0, '{"op":"defaults"}')
check(state().crashDamage == 'auto' and told[#told] == 'smooth', 'the default rules bring automatic back')
RM_onRules(0, '{"op":"load","name":"Bangers"}')
check(state().crashDamage == 'matching' and told[#told] == 'matching', 'and a saved ruleset its own')
RM_onRules(0, '{"op":"delete","name":"Bangers"}')
RM_onSetCrashDamage(0, '{"mode":"auto"}')

-- Automatic follows the derby.
local under = race.derbyUnderWay
race.derbyUnderWay = function () return true end
state()
check(told[#told] == 'matching', 'automatic is matching while a derby is on')
race.derbyUnderWay = under
state()
check(told[#told] == 'smooth', 'and smooth again after it')

RM_onSaveLayout(0, '{"name":"Club","width":20,"checkpoints":['
  .. '{"x":0,"y":0,"z":0,"hx":0,"hy":1},{"x":100,"y":0,"z":0,"hx":1,"hy":0}]}')
RM_onLoadLayout(0, '{"name":"Club"}')
RM_onGenerateGrid(0)
RM_onStartCountdown(0)
RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
chat = {}
RM_onSetCrashDamage(0, '{"mode":"matching"}')
check(race.crashDamage == 'auto' and table.concat(chat):find('Crash damage is locked', 1, true),
  'it is locked while a race runs, and the admin is told')

realPrint(string.format('crash_damage_test: %d checks, %d failures', checks, fails))
os.exit(fails == 0 and 0 or 1)
