-- Headless test for CONTACTS on the server (server/RaceManager/contacts.lua):
-- pairing two games' reports, who did it, how hard, repeat hits, refused
-- messages, the log's CSV and the Contact Lab's scoreboard, against the real
-- server plugin. The game's side is tests/contact_lab_test.lua. Run from the
-- repo root: lua5.3 tests/contacts_test.lua

local connected = { [0] = 'Guest_A', [1] = 'Guest_B', [2] = 'Guest_C', [3] = 'Guest_D' }
local sent = {}
-- Seconds, in fractions: what MP.CreateTimer gives.
local clock = 100
local cars = { [0] = { [0] = '{"jbm":"etk800"}', [1] = '{"jbm":"covet"}', [2] = '{"jbm":"pickup"}' },
  [1] = { [0] = '{"jbm":"etk800"}' }, [2] = { [0] = '{"jbm":"etk800"}', [1] = '{"jbm":"covet"}' },
  [3] = { [0] = '{"jbm":"etk800"}' } }
local timers = {}

MP = {
  CreateTimer = function () return { GetCurrent = function () return clock end } end,
  GetPlayerVehicles = function (pid) return cars[pid] or {} end,
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function () end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (target, event, payload)
    sent[#sent + 1] = { target = target, event = event, payload = payload }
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

local realPrint = print
local printed = {}
print = function (...)
  local parts = {}
  for i = 1, select('#', ...) do parts[#parts + 1] = tostring(select(i, ...)) end
  printed[#printed + 1] = table.concat(parts, ' ')
end

dofile('server/RaceManager/main.lua')
local contacts = require('contacts')

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; realPrint('FAIL: ' .. msg) end
end
local function read(p)
  local f = io.open(p, 'rb')
  if not f then return nil end
  local s = f:read('a')
  f:close()
  return s
end
local function lastState(target)
  for i = #sent, 1, -1 do
    local s = sent[i]
    if s.event == 'RM_Update' and s.target == target then return s.payload end
  end
end
local function lastTo(target, event)
  for i = #sent, 1, -1 do
    local s = sent[i]
    if s.event == event and s.target == target then return s.payload end
  end
end

onInit()
RM_onLogin(0, '{"password":"phoenix"}')
RM_onChangePassword(0, '{"password":"tuesday","role":"moderator"}')
RM_onLogin(3, '{"password":"tuesday"}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end

-- A report as a game sends it, with one or two fields changed.
local function report(pid, o)
  local d = { car = pid .. '-0', other = '2-0', ago = 0.5, own = 10, oth = 0, zone = 'front', ozone = 'rear', dmg = 100 }
  for k, v in pairs(o or {}) do d[k] = v end
  local out = {}
  for k, v in pairs(d) do
    if v ~= 'nil' then
      out[#out + 1] = string.format('"%s":%s', k, type(v) == 'string' and '"' .. v .. '"' or tostring(v))
    end
  end
  RM_onContact(pid, '{' .. table.concat(out, ',') .. '}')
end
local function tick(seconds)
  for _ = 1, math.floor((seconds or 0.5) * 2) do clock = clock + 0.5; RM_ContactTick() end
end
local function row(pid) RM_onRequestState(pid); return lastState(pid).prmContacts end

-- ---------------------------------------------------------------------------
-- Off until a full admin starts it, and nobody else sees the row
-- ---------------------------------------------------------------------------
check(row(0) and row(0).on == false, 'a full admin has the row, off')
check(row(3) == nil, 'a moderator has no row')
check(row(1) == nil, 'a driver has no row')
report(1)
check(contacts.stats == nil and not timers.RM_ContactTick, 'reports are ignored and no timer runs while it is off')

RM_onContactLog(3, 'on')
check(contacts.on == nil, 'a moderator cannot start it')
RM_onContactLog(0, 'on')
check(contacts.on == 'log' and contacts.file ~= nil and timers.RM_ContactTick, 'a full admin starts a run')
check(lastTo(-1, 'RM_ContactLog') == 'on', 'every game is told to log')
RM_onRequestState(2)
check(lastTo(2, 'RM_ContactLog') == 'on', 'a game that joins later is told too')

-- ---------------------------------------------------------------------------
-- Pairing: by car, on a clock with fractions
-- ---------------------------------------------------------------------------
-- 1-0 ran into the back of 2-0, which was driving away at 5 m/s.
report(1, { own = 15, oth = -5, dmg = 120, ago = 0.5 })
check(#contacts.pending == 1, 'one side waits for the other')
clock = clock + 0.2
report(2, { car = '2-0', other = '1-0', own = -6, oth = 16, zone = 'rear', ozone = 'front', dmg = 80, ago = 0.7 })
check(contacts.stats.confirmed == 1 and #contacts.pending == 0, 'the other side confirms it')

-- The same two players, but another car: not the other half of that contact.
clock = clock + 5
report(1, { other = '2-1' })
report(2, { car = '2-0', other = '1-0' })
check(#contacts.pending == 2 and contacts.stats.confirmed == 1, 'another car of the same player is another contact')
tick(4)
check(contacts.stats.unconfirmed == 2 and #contacts.pending == 0, 'unmatched, each is unconfirmed')

-- 0.9 s apart is one contact, 1.2 s apart is two: whole seconds could not say.
report(1)
clock = clock + 0.9
report(2, { car = '2-0', other = '1-0' })
check(contacts.stats.confirmed == 2, 'reports 0.9 s apart are one contact')
clock = clock + 5
report(1)
clock = clock + 1.2
report(2, { car = '2-0', other = '1-0' })
check(contacts.stats.confirmed == 2 and #contacts.pending == 2, 'reports 1.2 s apart are not')
-- The nearest in time is the one it belongs to.
report(1, { ago = 0.5 })
local first = contacts.pending[1]
check(contacts.stats.confirmed == 3 and #contacts.pending == 1 and first.car == '1-0', 'a report pairs with the nearest in time')
tick(4)

-- One game saw the same rub twice; the other once. That is one contact.
local before = contacts.stats.unconfirmed
report(1, { ago = 0.5 })
report(2, { car = '2-0', other = '1-0', ago = 0.5 })
clock = clock + 0.8
report(1, { ago = 0.5 })
tick(4)
check(contacts.stats.folded == 1 and #contacts.pending == 0 and contacts.stats.unconfirmed == before, 'a second report of a confirmed contact is folded into it')

-- ---------------------------------------------------------------------------
-- Who did it, and how hard
-- ---------------------------------------------------------------------------
local function side(car, other, own, oth, zone, ozone, dmg)
  return { car = car, other = other, own = own, oth = oth, zone = zone, ozone = ozone, dmg = dmg or 0, at = clock }
end
local function hit(aOwn, bOwn, dmgA, dmgB)
  return contacts.judge(side('1-0', '2-0', aOwn, bOwn, 'front', 'rear', dmgA),
    side('2-0', '1-0', bOwn, aOwn, 'rear', 'front', dmgB))
end
check(hit(14, -5).by == '1-0', 'into the back of a slower car: the car behind')
check(hit(12, 0).by == '1-0', 'into a parked car: the moving one')
check(hit(0, 12).by == '2-0', 'and the other way about')
check(hit(9, 9).by == nil, 'head-on at the same speed: mutual')
check(hit(6, 5).by == nil, 'a little more from one is still mutual')
check(hit(8, 4).by == '1-0', 'two thirds of it is not')
check(hit(0.2, 0.1).by == nil, 'leaning on each other is nobody\'s hit')
local c = hit(14, -5, 100, 900)
check(c.kph == 32.4 and c.zoneA == 'front' and c.zoneB == 'rear' and c.dmgA == 100 and c.dmgB == 900,
  'closing speed, and each car\'s zone and damage from its own game')
-- The two games never measure quite the same: the mean of both.
c = contacts.judge(side('1-0', '2-0', 10, 0, 'front', 'rear'), side('2-0', '1-0', 1, 12, 'left', 'front'))
check(c.kph == 41.4 and c.zoneB == 'left', 'two readings are averaged, and a car\'s own game says where it was hit')

local G = contacts.GRADES
check(hit(G.mediumKph / 3.6 - 0.1, 0).severity == 'light', 'under the medium speed is light')
check(hit(G.mediumKph / 3.6 + 0.1, 0).severity == 'medium', 'over it is medium')
check(hit(G.heavyKph / 3.6 + 0.1, 0).severity == 'heavy', 'over the heavy speed is heavy')
check(hit(2, 0, 0, G.mediumDamage).severity == 'medium', 'damage lifts a grade')
check(hit(2, 0, G.heavyDamage, 0).severity == 'medium', 'by one step, not two')
check(hit(8, 0, 0, G.heavyDamage).severity == 'heavy', 'and to heavy from medium')

-- ---------------------------------------------------------------------------
-- Refused messages: nothing half right gets in
-- ---------------------------------------------------------------------------
clock = clock + 10
tick(1)
local reports = contacts.stats.reports
local function refused(what, pid, o)
  clock = clock + 1.1
  local was = contacts.stats.rejected
  report(pid, o)
  check(contacts.stats.reports == reports and contacts.stats.rejected == was + 1, 'refused: ' .. what)
  check(type(contacts.stats.refusedWhy) == 'string', 'and it says why')
end
refused('somebody else\'s car', 1, { car = '2-0' })
refused('no car', 1, { car = 'nil' })
refused('its own car', 1, { other = '1-0' })
refused('another car of the same player', 0, { car = '0-0', other = '0-1' })
refused('a player who is not here', 1, { other = '9-0' })
refused('a car that is not spawned', 1, { other = '2-7' })
refused('a car of ours that is not spawned', 1, { car = '1-3' })
refused('a path', 1, { other = '../x' })
refused('no zone', 1, { zone = 'nil' })
refused('a zone there is no such thing as', 1, { ozone = 'roof' })
refused('a speed that is not a number', 1, { own = 'fast' })
refused('a speed no car reaches', 1, { own = 4000 })
check(contacts.snapshot(0).refusedWhy == 'a speed no car reaches', 'the admin is told the last reason: '
  .. tostring(contacts.snapshot(0).refusedWhy))
refused('infinite damage', 1, { dmg = 'math.huge' })
refused('damage below nothing', 1, { dmg = -5 })
refused('a touch in the future', 1, { ago = -1 })
refused('a touch long ago', 1, { ago = 60 })
clock = clock + 1.1
RM_onContact(1, 'not json at all (')
RM_onContact(1, '"a string"')
RM_onContact(1, string.rep('x', 5000))
RM_onContact(1, nil)
RM_onContact('nobody', '{}')
check(contacts.stats.reports == reports, 'junk, too long and nothing at all are not reports')

-- A flood is capped, junk included, and the allowance comes back.
clock = clock + 2
local dropped = contacts.stats.dropped
for _ = 1, contacts.PER_SECOND + 5 do report(0, { car = '0-0', other = '2-1' }) end
check(contacts.stats.dropped == dropped + 5, 'more than PER_SECOND reports a second are dropped')
clock = clock + 1.1
report(0, { car = '0-0', other = '2-1' })
check(contacts.stats.dropped == dropped + 5, 'and a second later they are read again')
tick(5)

-- A car that was already a ghost touched nobody; one ghosted by the reset it
-- took AFTER the hit did.
local host = contacts.host
local real = host.ghosted
local ghostFor = 1.0   -- seconds car 2 has been a ghost
host.ghosted = function (pid, ago) return pid == 2 and ago < ghostFor end
reports = contacts.stats.reports
report(1, { ago = 0.4 })
check(contacts.stats.ghosted == 1 and contacts.stats.reports == reports, 'a touch with a ghost is ignored')
report(1, { ago = 1.4 })
check(contacts.stats.reports == reports + 1, 'a hit from before it was one is not')
host.ghosted = real
tick(5)

-- A game that cannot tell says so.
RM_onContact(3, '{"unsupported":"this game build lists no collisions on its map data"}')
check(row(0).unsupported and row(0).unsupported:find('Guest_D', 1, true), 'a game that cannot tell is named')
check(row(0).lab == nil and row(0).labBy == nil, 'the log has no scoreboard')

-- ---------------------------------------------------------------------------
-- Stop: the CSV holds every contact, nothing else changed
-- ---------------------------------------------------------------------------
RM_onContactLog(0, 'lab')
check(contacts.on == 'log', 'the lab does not open over a running log')
RM_onContactLog(0, 'off')
check(contacts.on == nil and not timers.RM_ContactTick, 'Stop ends the run and its timer')
check(lastTo(-1, 'RM_ContactLog') == 'off', 'and tells every game')
local csv = read(contacts.file) or ''
local columns
for l in csv:gmatch('[^\n]+') do
  local n = select(2, l:gsub(',', ','))
  columns = columns or n
  if n ~= columns then check(false, 'a row has another number of columns: ' .. l) break end
end
check(csv:find('time_utc,lap,car_a,driver_a,car_b,driver_b,seen_by,attacker', 1, true), 'the CSV has its header')
check(csv:find(',1-0,Guest_B,2-0,Guest_C,both,Guest_B,front,rear,36.0,1.0,120,80,medium,', 1, true),
  'a contact both saw, in full')
check(csv:find(',1-0,Guest_B,2-1,Guest_C,one,Guest_B,front,rear,36.0,1.0,100,,medium,', 1, true), 'one only one game saw')
check(csv:find('unsupported', 1, true), 'and the game that could not tell')
local summary = false
for _, p in ipairs(printed) do
  if p:find('Contacts log (test): stopped', 1, true) and p:find('seen by both', 1, true) then summary = true end
end
check(summary, 'Stop prints how often both games agreed')
before = contacts.stats.reports
report(1)
check(contacts.stats.reports == before, 'reports after Stop are ignored')
os.remove(contacts.file)

-- ---------------------------------------------------------------------------
-- The Contact Lab: one full admin's own cars, on their own
-- ---------------------------------------------------------------------------
RM_onContactLog(3, 'lab')
check(contacts.on == nil, 'a moderator cannot open the lab')
sent = {}
RM_onContactLog(0, 'lab')
check(contacts.on == 'lab' and contacts.file == nil, 'a full admin opens the lab, which writes no file')
check(lastTo(0, 'RM_ContactLog') == 'lab' and lastTo(-1, 'RM_ContactLog') == nil, 'only their own game is told')
RM_onRequestState(1)
check(lastTo(1, 'RM_ContactLog') == nil, 'a driver who joins is not')
RM_onContactLog(0, 'on')
check(contacts.on == 'lab', 'the log does not start over an open lab')

-- 0-0 hits 0-1, both reports from the one game.
local function crash(o)
  o = o or {}
  local a, b = o.a or '0-0', o.b or '0-1'
  local z = o.zones or { 'front', 'rear' }
  report(0, { car = a, other = b, own = o.own or 14, oth = o.oth or -5, zone = z[1], ozone = z[2], dmg = 500 })
  if not o.alone then
    report(0, { car = b, other = a, own = o.oth or -5, oth = o.own or 14, zone = z[2], ozone = z[1], dmg = 900 })
  end
end
local function points(car) return contacts.lab.score[car] and contacts.lab.score[car].points or 0 end
crash()
check(contacts.stats.confirmed == 1 and points('0-0') == 3 and points('0-1') == 0, 'the attacker scores a medium hit')
clock = clock + 3
crash()
check(points('0-0') == 3 and contacts.lab.score['0-0'].hits == 2, 'the same car again within 5 s is a hit worth nothing')
clock = clock + 2.5
crash()
check(points('0-0') == 6, 'and scores again 5 s after the last that did')
clock = clock + 1.1
crash({ b = '0-2', own = 14, oth = 0 })
check(points('0-0') == 11, 'another car is another victim, and a heavy hit is 5')
crash({ a = '0-1', b = '0-0', own = 3, oth = 0 })
check(points('0-1') == 1, 'the victim hitting back scores its own light hit')
clock = clock + 6
crash({ own = 9, oth = 9, zones = { 'front', 'front' } })
check(points('0-0') == 13.5 and points('0-1') == 3.5, 'a mutual hit is half each')
clock = clock + 6
local was = points('0-0')
crash({ alone = true })
tick(5)
check(contacts.stats.unconfirmed == 1 and points('0-0') == was, 'an unconfirmed contact never scores')
reports = contacts.stats.reports
clock = clock + 2
report(1)
report(0, { car = '0-0', other = '1-0' })
check(contacts.stats.reports == reports, 'the lab takes no other player\'s report, nor one about them')

local r = row(0)
check(r.lab and #r.lab.score == 2 and r.lab.score[1].car == '0-0', 'the scoreboard is in the row, best first')
check(#r.lab.recent == 7 and r.lab.recent[1].ok == false and r.lab.recent[2].by == nil and r.lab.recent[2].ok,
  'the contacts are too, newest first')
check(r.lab.recent[1].da == 500 and r.lab.recent[1].db == nil, 'an unconfirmed one has one car\'s damage')
check(r.labBy == 'Guest_A' and #r.lab.scenarios == 7, 'with the scenarios')

-- Another full admin sees that it is open, not the board, and may close it.
RM_onLogin(2, '{"password":"phoenix"}')
check(row(2).labBy == 'Guest_A' and row(2).lab == nil, 'another full admin is told whose it is')
RM_onContactLab(2, '{"what":"clear"}')
check(next(contacts.lab.score) ~= nil, 'and cannot touch it')
RM_onContactLab(0, '{"what":"clear"}')
check(next(contacts.lab.score) == nil and #row(0).lab.recent == 0, 'its own admin clears it')

-- ---------------------------------------------------------------------------
-- Scenarios: what each should give, against what it got
-- ---------------------------------------------------------------------------
local id = 0
local function begin(which, list, lag)
  id = id + 1
  RM_onContactLab(0, string.format('{"what":"run","scenario":"%s","run":%d,"cars":[%s],"lag":"%s"}',
    which, id, list or '"0-0","0-1"', lag or '0/0/0'))
  clock = clock + 1.5
end
local function over()
  RM_onContactLab(0, string.format('{"what":"done","run":%d}', id))
  tick(5)
  return contacts.lab.last
end
begin('rearend')
crash()
local v = over()
check(v.pass and v.run == id, 'a rear-end read right passes: ' .. tostring(v.text))
begin('rearend')
check(over().text:find('never touched', 1, true), 'nothing touched: fails, and says so')
begin('rearend')
crash({ own = 5, oth = 5, zones = { 'front', 'left' } })
v = over()
check(not v.pass and v.text:find('mutual', 1, true) and v.text:find('front into left', 1, true), 'the wrong attacker and zone: ' .. v.text)
begin('rearend')
crash({ alone = true })
v = over()
check(not v.pass and v.text:find('not confirmed', 1, true), 'one game\'s word is not enough: ' .. v.text)
begin('rearend')
crash()
clock = clock + 1.5
crash()
check(over().text:find('2 contacts, not 1', 1, true), 'one rub counted twice fails')
begin('headon', nil, '150/50/0')
crash({ own = 9, oth = 9, zones = { 'front', 'front' } })
v = over()
check(v.pass and v.text:find('150/50/0', 1, true), 'a verdict says the lag it was run under')
begin('pileup', '"0-0","0-1","0-2"')
crash({ own = 14, oth = 0 })
crash({ a = '0-1', b = '0-2', own = 8, oth = 0 })
check(over().pass, 'a pile-up is its two contacts')
-- The run's cars are numbered as they were given, not by their ids.
begin('rearend', '"0-1","0-0"')
crash({ a = '0-1', b = '0-0' })
check(over().pass, 'car 1 is the first one given')
begin('rearend')
crash({ a = '0-0', b = '0-2' })
check(over().text:find('0 contacts, not 1', 1, true), 'a car that is not in the run is not counted')
begin('rearend')
RM_onContactLab(0, '{"what":"cancel","run":' .. id .. '}')
v = contacts.lab.last
tick(5)
check(contacts.lab.run == nil and contacts.lab.last == v, 'a run given up has no verdict')
for _, bad in ipairs({ '{"what":"run","scenario":"nope","run":1,"cars":["0-0","0-1"]}',
  '{"what":"run","scenario":"headon","run":1,"cars":["0-0","0-0"]}', '{"what":"run","scenario":"headon","run":1,"cars":["0-0","1-0"]}',
  '{"what":"run","scenario":"pileup","run":1,"cars":["0-0","0-1"]}', '{"what":"run","scenario":"headon","run":1,"cars":["0-0","0-9"]}',
  '{"what":"run","scenario":"headon","run":1}', 'junk (' }) do
  RM_onContactLab(0, bad)
  check(contacts.lab.run == nil, 'no run from ' .. bad)
end

-- ---------------------------------------------------------------------------
-- It gets out of the way, and leaves nothing behind
-- ---------------------------------------------------------------------------
host.idle = function () return false end
RM_ContactTick()
check(contacts.on == nil and not timers.RM_ContactTick and lastTo(0, 'RM_ContactLog') == 'off', 'a session starting closes the lab')
RM_onContactLog(0, 'lab')
check(contacts.on == nil, 'and it does not open during one')
host.idle = function () return true end
RM_onContactLog(0, 'lab')
check(contacts.on == 'lab', 'it opens again after')
RM_onContactLog(2, 'off')
check(contacts.on == nil and lastTo(0, 'RM_ContactLog') == 'off', 'another full admin can close it')
RM_onContactLog(0, 'lab')
RM_onLogout(0)
RM_ContactTick()
check(contacts.on == nil, 'its admin logging out closes it')

print = realPrint
print(string.format('contacts_test: %d checks, %d failed', checks, fails))
if fails > 0 then os.exit(1) end
