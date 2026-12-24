-- Headless test for LAP RECORDS (server/RaceManager/records.lua), run against
-- the real server plugin in Lua 5.3, the same as BeamMP.
-- Run from the repo root: lua5.3 tests/records_test.lua
--
-- Sessions are driven through the real handlers, so what lands on the board is
-- what finishSession hands over: the out lap and a race's standing first lap
-- never set a time, and a disqualified driver sets none at all.

local connected = { [0] = 'Guest_A', [1] = 'Guest_B', [2] = 'Guest_C', [3] = 'Guest_D' }
local chat = {}          -- { target, msg }
local pushes = {}        -- RM_Records payloads, { target, payload }
local timers = {}

MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (target, msg) chat[#chat + 1] = { target = target, msg = msg } end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (target, event, payload)
    if event == 'RM_Records' then pushes[#pushes + 1] = { target = target, payload = payload } end
  end,
  RegisterEvent = function () end,
  CreateEventTimer = function (name) timers[name] = true end,
  CancelEventTimer = function (name) timers[name] = nil end,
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

dofile('server/RaceManager/main.lua')
local records = require('records')

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local FILE = 'Resources/Server/PhoenixRM Server/Data/Lap Records/gridmap_v2.json'

local function read(p)
  local f = io.open(p, 'r')
  if not f then return nil end
  local s = f:read('*a')
  f:close()
  return s
end
local function write(p, s)
  local f = assert(io.open(p, 'w'))
  f:write(s)
  f:close()
end

local function said(needle, target)
  for _, c in ipairs(chat) do
    if (target == nil or c.target == target) and c.msg:find(needle, 1, true) then return true end
  end
  return false
end
local function lastPush(target)
  for i = #pushes, 1, -1 do
    if target == nil or pushes[i].target == target then return pushes[i].payload end
  end
end
local function board(name)
  local boards = records.read('gridmap_v2')
  return boards[name:lower()]
end
local function row(b, driver)
  for i, r in ipairs(b and b.laps or {}) do
    if r.driver == driver then return r, i end
  end
end

local function lap(pid, t) RM_onLap(pid, '{"lapTime":' .. t .. '}') end

local function startQuali()
  RM_onEndRace(0)
  RM_onSetQualiLimits(0, '{"laps":0,"seconds":0}')
  RM_onStartQualifying(0)
  RM_onStartCountdown(0)
  RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
end

local function startRace()
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
end

-- Left over from other suites, which run sessions on gridmap_v2 too.
os.remove(FILE)

onInit()
RM_onLogin(0, '{"password":"phoenix"}'); RM_onSetReadyCheck(0, '{"on":false}')
RM_onChangePassword(0, '{"password":"tuesday","role":"moderator"}')
RM_onLogin(3, '{"password":"tuesday"}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onSetTotalLaps(0, '{"laps":10}')
RM_onVehicleConfig(0, '{"sig":"model=etk800|parts=a","partsSig":"model=etk800|parts=a",'
  .. '"model":"etk800","label":"ETK 800"}')

-- ---------------------------------------------------------------------------
-- 1. Nothing global at file scope
-- ---------------------------------------------------------------------------
do
  local env = setmetatable({}, { __index = _G })
  local chunk = assert(loadfile('server/RaceManager/records.lua', 't', env))
  chunk()
  local leaked = {}
  for k in pairs(env) do leaked[#leaked + 1] = k end
  check(#leaked == 0, 'records.lua defines no globals when BeamMP runs it on its own (found: '
    .. table.concat(leaked, ', ') .. ')')
  check(type(RM_onRecordsRequest) == 'function', 'and main.lua installed the handlers through init')
end

-- ---------------------------------------------------------------------------
-- 2. No saved layout, no records
-- ---------------------------------------------------------------------------
startQuali()
lap(1, 90); lap(1, 80)
RM_onEndRace(0)
check(read(FILE) == nil, 'a session on no saved layout writes no board')

-- ---------------------------------------------------------------------------
-- 3. Qualifying fills the board
-- ---------------------------------------------------------------------------
RM_onSaveLayout(0, '{"name":"Club","width":20,"checkpoints":['
  .. '{"x":0,"y":0,"z":0,"hx":0,"hy":1},{"x":100,"y":0,"z":0,"hx":1,"hy":0}]}')
RM_onLoadLayout(0, '{"name":"Club"}')

startQuali()
chat, pushes = {}, {}
lap(0, 70); lap(1, 70); lap(2, 70)            -- out laps: not timed
lap(0, 85.1234); lap(1, 84.5); lap(2, 86.0)
lap(0, 83.98765)
check(#pushes == 0, 'nothing is pushed while cars are on track')
RM_onEndRace(0)

local b = board('Club')
check(b and #b.laps == 3, 'three drivers with timed laps, three rows')
check(b and b.laps[1].driver == 'Guest_A' and b.laps[1].time == 83.988,
  'fastest first, to the millisecond')
check(b and b.laps[2].driver == 'Guest_B' and b.laps[3].driver == 'Guest_C', 'in order')
check(not row(b, 'Guest_D'), 'a driver with no timed lap is not on the board')
check(b and b.laps[1].car == 'ETK 800', 'the car the lap was set in')
check(b and b.laps[1].session == 'quali' and tostring(b.laps[1].date):match('^%d%d%d%d%-%d%d%-%d%d$'),
  'the session and the date')
check(not row(b, 'Guest_A') or row(b, 'Guest_A').time ~= 70, 'the out lap set nothing')
check(said('NEW LAP RECORD on "Club": Guest_A 1:23.988 (the first on this track)', -1),
  'the first record is announced')
check(said('P2 of 3', 1) and not said('P1 of 3', 0), 'the rest are told their place, privately')
local p = lastPush(-1)
check(p and p.changed and p.layout == 'Club' and #p.laps == 3, 'everyone gets the new board')

-- Laid out to be read and edited: one row per line.
local text = read(FILE) or ''
check(text:find('"Club": %[') ~= nil, 'the file is keyed by layout name')
check(text:find('\n%s+{"car": "ETK 800", "date": "[%d%-]+", "driver": "Guest_A", "session": "quali", '
  .. '"time": 83.988}') ~= nil, 'one row per line, keys in a stable order')

-- ---------------------------------------------------------------------------
-- 4. A race improves some times and not others
-- ---------------------------------------------------------------------------
startRace()
chat, pushes = {}, {}
lap(0, 60); lap(1, 60); lap(2, 60)            -- the standing first lap: no time
lap(0, 84.2); lap(1, 83.5); lap(2, 85.0)
check(#pushes == 0, 'nothing is pushed during the race either')
RM_onEndRace(0)

b = board('Club')
check(b.laps[1].driver == 'Guest_B' and b.laps[1].time == 83.5 and b.laps[1].session == 'race',
  'a faster lap takes the record')
check(row(b, 'Guest_A').time == 83.988 and row(b, 'Guest_A').session == 'quali',
  'a slower lap leaves a driver\'s best alone')
check(row(b, 'Guest_C').time == 85.0, 'a personal best replaces the old one')
check(said('NEW LAP RECORD on "Club": Guest_B 1:23.500 (was 1:23.988, Guest_A)', -1),
  'the new record names the old one')
check(said('P3 of 3', 2), 'the improver hears about it')
check(not said('Your best', 0), 'nobody is told about a lap that did not improve')

-- ---------------------------------------------------------------------------
-- 5. Disqualified, and a circuit run as a sprint
-- ---------------------------------------------------------------------------
local host = records.host
host.players[2].raceBest, host.players[2].status = 80.0, 'dsq'
records.onSession('race')
check(row(board('Club'), 'Guest_C').time == 85.0, 'a disqualified driver sets no record')
host.players[2].status = 'finished'
host.race.pointToPoint = true
records.onSession('race')
check(row(board('Club'), 'Guest_C').time == 85.0, 'nor does a circuit run point to point')
host.race.pointToPoint = false
records.onSession('race')
check(board('Club').laps[1].driver == 'Guest_C' and board('Club').laps[1].time == 80.0,
  'the same lap, classified and run as saved, counts')

-- Ruled on after the race (review.lua): `held` is what the session did.
do
  local function order() local out = {} for _, l in ipairs(board('Club').laps) do out[#out + 1] = l.driver end return table.concat(out, ' ') end
  local before = board('Club')
  host.players[0].raceBest, host.players[1].raceBest, host.players[2].raceBest = 79.0, 90.0, 78.0
  host.players[1].status = 'dsq'
  local held = records.onSession('race')
  check(order() == 'Guest_C Guest_A Guest_B', 'two bests are beaten, and a disqualified one is not on (got ' .. order() .. ')')
  chat, pushes = {}, {}
  records.rule(held, { [0] = true, [1] = false, [2] = true })
  check(#pushes == 0, 'a ruling that moves no lap changes nothing')
  records.rule(held, { [0] = true, [1] = false, [2] = false })
  check(row(board('Club'), 'Guest_C').time == 80.0 and board('Club').laps[1].driver == 'Guest_A',
    'a disqualified driver\'s lap comes off, and the one it beat goes back')
  check(said('The lap record on "Club" is now Guest_A 1:19.000', -1) and #pushes == 1, 'the new record holder is named')
  chat = {}
  records.rule(held, { [0] = true, [1] = true, [2] = true })
  check(board('Club').laps[1].driver == 'Guest_C' and board('Club').laps[1].time == 78.0, 'reinstated, it is on again')
  check(row(board('Club'), 'Guest_B').time == 83.5, 'one that was no best of theirs still is not')
  -- A faster one since is not this race's to take off.
  host.players[2].raceBest = 77.0
  records.onSession('race')
  records.rule(held, { [0] = true, [1] = true, [2] = false })
  check(row(board('Club'), 'Guest_C').time == 77.0, 'a faster lap set since stays')
  check(records.write('gridmap_v2', { club = before }), 'the board is put back for the checks below')
  host.players[0].raceBest, host.players[1].raceBest, host.players[2].raceBest = 84.2, 83.5, 80.0
  host.players[1].status = 'finished'
end

-- ---------------------------------------------------------------------------
-- 6. Anyone may look
-- ---------------------------------------------------------------------------
RM_onRecordsRequest(2, '{}')
p = lastPush(2)
check(p and p.layout == 'Club' and p.loaded == 'Club' and p.total == 3, 'a driver gets the loaded layout\'s board')
check(p and p.map == 'gridmap_v2' and p.mapLabel == 'Gridmap v2', 'with the map\'s display name')
check(p and p.file == 'Lap Records/gridmap_v2.json', 'and where it is kept')
RM_onRecordsRequest(2, '{"layout":"Nowhere"}')
check(lastPush(2).layout == 'Club', 'a board that does not exist falls back to the loaded one')

-- ---------------------------------------------------------------------------
-- 7. Hand edits
-- ---------------------------------------------------------------------------
text = read(FILE)
text = text:gsub('"Guest_B"', '"Bob"'):gsub('"driver": "Guest_A", ', '"driver": "Guest_A", "note": "kept", ')
text = text:gsub('"layouts": {', '"layouts": {\n    "Night": [{"driver": "Cara", "time": 99.5}],', 1)
write(FILE, text)
RM_onRecordsRequest(2, '{"layout":"night"}')
p = lastPush(2)
check(p and p.layout == 'Night' and p.laps[1].driver == 'Cara', 'a layout added by hand is shown')
check(#p.layouts == 2, 'and listed beside the others')
RM_onRecordsRequest(2, '{"layout":"Club"}')
check(row({ laps = lastPush(2).laps }, 'Bob'), 'a renamed row shows the next time it is opened')
host.players[0].raceBest = 83.0
records.onSession('race')
local guestA = row(board('Club'), 'Guest_A')
check(guestA and guestA.time == 83.0 and guestA.note == nil, 'an improved row is a new row')
check(row(board('Club'), 'Bob'), 'a write keeps the hand edits it did not touch')
check(board('Night') and board('Night').laps[1].driver == 'Cara', 'including other layouts')

-- A file mid-edit is never written over.
write(FILE, '{ "layouts": oops')
host.players[1].raceBest = 70.0
records.onSession('race')
check(read(FILE) == '{ "layouts": oops', 'a file that does not parse is left exactly as it is')
RM_onRecordsRequest(2, '{}')
check(lastPush(2).error ~= nil, 'and the panel says so')
RM_onRecordsClear(0, '{"layout":"Club"}')
check(read(FILE) == '{ "layouts": oops', 'clearing will not touch it either')
check(said('does not parse', 0), 'and the admin is told why')
write(FILE, text)

-- ---------------------------------------------------------------------------
-- 8. Clearing: the admin tier only
-- ---------------------------------------------------------------------------
RM_onRecordsRemove(2, '{"layout":"Club","driver":"Bob"}')
check(row(board('Club'), 'Bob'), 'a driver cannot remove a time')
RM_onRecordsClear(3, '{"layout":"Club"}')
check(board('Club') ~= nil, 'a moderator cannot clear a board')
RM_onRecordsRemove(0, '{"layout":"club","driver":"bob"}')
check(not row(board('Club'), 'Bob'), 'an admin removes one time, names matched in any case')
check(said('removed Bob 1:23.500 from the "Club" lap records', -1), 'in public')
RM_onRecordsClear(0, '{"layout":"CLUB"}')
check(board('Club') == nil and board('Night') ~= nil, 'Clear Board empties one layout\'s board')
check(lastPush(-1).layout == 'Club' and #lastPush(-1).laps == 0,
  'and the people reading it see it empty, not some other board')
RM_onRecordsClear(0, '{"layout":"Night"}')
check(read(FILE) == nil, 'a map with no records left loses its file')

-- ---------------------------------------------------------------------------
-- 9. Practice times: their own boards, lap by lap, between sessions
-- ---------------------------------------------------------------------------
local PFILE = 'Resources/Server/PhoenixRM Server/Data/Lap Records/Practice/gridmap_v2.json'
os.remove(PFILE)
local realTime, clock = os.time, 1000
os.time = function () return clock end
local function pboard(name) return records.read('gridmap_v2', 'practice')[name:lower()] end
local function plap(pid, layout, t)
  clock = clock + 10
  RM_onPracticeLap(pid, '{"layout":"' .. layout .. '","lapTime":' .. t .. '}')
end

check(type(RM_onPracticeLap) == 'function', 'the practice lap handler is installed through init')
host.race.phase = 'racing'
plap(1, 'Club', 81.5)
check(read(PFILE) == nil, 'no practice time while a session runs')
host.race.phase = 'waiting'
plap(1, 'Club', 4)
check(read(PFILE) == nil, 'nor for a lap too short to be one')
plap(1, 'Nowhere', 81.5)
check(read(PFILE) == nil, 'nor on a layout not saved on this map')
RM_onSaveLayout(0, '{"name":"Dash","width":20,"pointToPoint":true,"checkpoints":['
  .. '{"x":0,"y":0,"z":0,"hx":0,"hy":1},{"x":100,"y":0,"z":0,"hx":1,"hy":0}]}')
plap(1, 'Dash', 81.5)
check(read(PFILE) == nil, 'nor on a sprint, which has no lap')

pushes = {}
plap(1, 'club', 81.5)
local pb = pboard('Club')
check(pb and #pb.laps == 1 and pb.laps[1].driver == 'Guest_B' and pb.laps[1].time == 81.5,
  'a practice lap on a saved circuit goes on its practice board')
check(pb and pb.name == 'Club' and pb.laps[1].session == 'practice', 'under the saved name, marked practice')
check(read(FILE) == nil, 'and never on the sessions\' board')
p = lastPush(-1)
check(p and p.kind == 'practice' and p.changed and p.layout == 'Club' and #p.laps == 1,
  'everyone gets the practice board')
check(p and p.file == 'Lap Records/Practice/gridmap_v2.json', 'kept in its own folder')

clock = clock + 1
RM_onPracticeLap(1, '{"layout":"Club","lapTime":80}')
check(pboard('Club').laps[1].time == 81.5, 'a second lap within a moment of the last is dropped')
plap(1, 'Club', 80)
check(pboard('Club').laps[1].time == 80, 'a personal best replaces the old one')
pushes = {}
plap(1, 'Club', 90)
check(pboard('Club').laps[1].time == 80 and #pushes == 0, 'a slower lap writes and sends nothing')
plap(0, 'Club', 79.25)
pb = pboard('Club')
check(pb.laps[1].driver == 'Guest_A' and pb.laps[1].car == 'ETK 800' and pb.laps[2].driver == 'Guest_B',
  'fastest first, with the car')

RM_onRecordsRequest(2, '{"kind":"practice"}')
p = lastPush(2)
check(p and p.kind == 'practice' and p.layout == 'Club' and #p.laps == 2, 'anyone may look at it')
RM_onRecordsRequest(2, '{}')
check(lastPush(2).kind == 'session' and #lastPush(2).laps == 0, 'a request without a kind is the sessions\' board')

RM_onRecordsRemove(2, '{"layout":"Club","driver":"Guest_B","kind":"practice"}')
check(#pboard('Club').laps == 2, 'a driver cannot remove a practice time')
RM_onRecordsRemove(0, '{"layout":"Club","driver":"guest_b","kind":"practice"}')
check(#pboard('Club').laps == 1, 'an admin removes one')
check(said('removed Guest_B 1:20.000 from the "Club" practice times', -1), 'in public')
check(lastPush(-1).kind == 'practice', 'and the practice board goes out again')
write(PFILE, '{ "layouts": oops')
plap(0, 'Club', 70)
check(read(PFILE) == '{ "layouts": oops', 'a practice file that does not parse is left as it is')
os.remove(PFILE)
plap(0, 'Club', 79.25)
RM_onRecordsClear(0, '{"layout":"Club","kind":"practice"}')
check(read(PFILE) == nil and said('Practice times for "Club" cleared', -1), 'Clear Board empties a practice board')
os.time = realTime

os.remove(FILE)
print(string.format('records_test: %d checks, %d failures', checks, fails))
os.exit(fails == 0 and 0 or 1)
