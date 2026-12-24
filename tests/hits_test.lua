-- Headless test for HITS AND TAKEDOWNS (server/RaceManager/hits.lua): what a
-- confirmed hit scores in a derby and in a banger race, who a takedown belongs
-- to and when, the awards, a derby won on points, the cup, the results file and
-- the League Manager, through the real server plugin. Pairing two reports is
-- tests/contacts_test.lua; what a game sends is tests/contact_lab_test.lua.
-- Run from the repo root: lua5.3 tests/hits_test.lua

local connected = { [0] = 'Alice', [1] = 'Bob', [2] = 'Cara', [3] = 'Dan' }
local clock = 1000
local sent, chat, timers, printed = {}, {}, {}, {}

MP = {
  CreateTimer = function () return { GetCurrent = function () return clock end } end,
  GetPlayerVehicles = function (pid) return connected[pid] and { [0] = '{"jbm":"etk800"}' } or {} end,
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (_, msg) chat[#chat + 1] = msg end,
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
    return assert(load('return ' .. body))()
  end,
}
local realPrint = print
print = function (...)
  local parts = {}
  for i = 1, select('#', ...) do parts[i] = tostring(select(i, ...)) end
  printed[#printed + 1] = table.concat(parts, ' ')
end
if package.config:sub(1, 1) == '\\' then os.execute('rmdir /s /q Resources 2>nul') else os.execute('rm -rf Resources') end

dofile('server/RaceManager/main.lua')
local hits, contacts = require('hits'), require('contacts')
onInit()
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onLogin(0, '{"password":"phoenix"}')
RM_onChangePassword(0, '{"password":"tuesday","role":"moderator"}')
RM_onLogin(3, '{"password":"tuesday"}')
RM_onSetReadyCheck(0, '{"on":false}')
RM_onSetResultsSave(0, '{"server":true}')

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; realPrint('FAIL: ' .. msg) end
end
local function last(event, target)
  for i = #sent, 1, -1 do
    if sent[i].event == event and (target == nil or sent[i].target == target) then return sent[i].payload end
  end
end
local function count(event, target, payload)
  local n = 0
  for _, s in ipairs(sent) do
    if s.event == event and s.target == target and (payload == nil or s.payload == payload) then n = n + 1 end
  end
  return n
end
local function said(text)
  for i = #chat, 1, -1 do if chat[i]:find(text, 1, true) then return chat[i] end end
end
local function rule(key, value, pid)
  RM_onSetHitRule(pid or 0, string.format('{"key":"%s","value":%s}', key, tostring(value)))
end
local function rules() RM_onRequestState(0); return last('RM_Update', 0).hitRules end

-- Time, with the timers that run in it.
local DERBY = 1
local function go(seconds)
  for i = 1, math.floor(seconds * 2 + 0.5) do
    clock = clock + 0.5
    if timers.RM_ContactTick then RM_ContactTick() end
    if timers.RM_DerbyTick and i % (2 * DERBY) == 0 then RM_DerbyTick() end
  end
end
-- `a` runs into `b` at `kph`, `o.ago` seconds back: both games' reports. `still`:
-- how long b had stood. `only`: just that one's report arrives.
local function report(pid, other, own, oth, zone, ozone, ago, extra)
  RM_onContact(pid, string.format('{"car":"%d-0","other":"%d-0","ago":%.3f,"own":%.2f,"oth":%.2f,"zone":"%s","ozone":"%s","dmg":100%s}',
    pid, other, ago, own, oth, zone, ozone, extra or ''))
end
local function hit(a, b, kph, o)
  o = o or {}
  local v, ago = kph / 3.6, o.ago or 0.5
  local mine, theirs = v, 0
  if o.mutual then mine, theirs = v / 2, v / 2 end
  local extra = (o.still and ',"still":' .. o.still or '') .. (o.door and ',"door":true' or '')
  if o.only ~= b then report(a, b, mine, theirs, 'front', o.side or 'rear', ago) end
  if o.late then go(o.late) end
  if o.only ~= a then report(b, a, theirs, mine, o.side or 'rear', 'front', ago, extra) end
end
local function row(pid)
  for _, p in ipairs(last('RM_DerbyUpdate', -1).players) do if p.id == pid then return p end end
end
local function score(pid) RM_onDerbyRequestState(1); local r = row(pid); return r and r.hit or {} end
local function startDerby()
  if last('RM_DerbyUpdate') and last('RM_DerbyUpdate').derbyPhase == 'finished' then RM_onDerbyEnd(0) end
  chat = {}
  RM_onDerbyFormUp(0)
  RM_onDerbyStart(0)
  for _ = 1, 3 do RM_DerbyCountdownTick() end
  go(1)
end
local function stopped(pid, ago) RM_onDerbyDemolished(pid, string.format('{"ago":%.2f}', ago)) end
local function outside(pid, ago) RM_onDerbyDisqualified(pid, string.format('{"ago":%.2f}', ago)) end
local function resultsFile()
  local path
  for i = #printed, 1, -1 do path = printed[i]:match('[Rr]esults written to (.+)$'); if path then break end end
  local f = path and io.open(path, 'r')
  local text = f and f:read('a') or ''
  if f then f:close() end
  return text
end

-- ---------------------------------------------------------------------------
-- 1. Off as shipped, and it costs nothing
-- ---------------------------------------------------------------------------
do
  local r = rules()
  check(r and r.hitsDerby == false and r.hitsRace == false and r.hitDerbyWinner == false and r.hitCup == false
    and r.hitDoorFoul == false, 'every switch is off as shipped')
  check(r.hitLight == 1 and r.hitMedium == 3 and r.hitHeavy == 5 and r.hitMutual == 50 and r.hitTakedown == 10
    and r.hitOut == 0 and r.hitRepeatSeconds == 5 and r.hitTakedownSeconds == 5, 'and the points are the starting ones')
  startDerby()
  check(count('RM_ContactLog', -1) == 0 and not timers.RM_ContactTick, 'with it off, a derby asks no game for contacts')
  hit(0, 1, 60)
  go(5)
  check(score(0).p == nil and last('RM_DerbyUpdate').hitsOn == nil, 'and keeps no score')
  RM_onDerbyEnd(0)
  check(not resultsFile():find('TAKEDOWNS', 1, true), 'nor puts one in the results')
end

-- ---------------------------------------------------------------------------
-- 2. The rules, from the panel
-- ---------------------------------------------------------------------------
do
  rule('hitsDerby', true, 1)
  check(rules().hitsDerby == false, 'a driver cannot turn it on')
  rule('hitsDerby', true, 3)
  check(rules().hitsDerby == true, 'a moderator can, as with any race rule')
  check(last('RM_Update', -1).hitRules and last('RM_Update', -1).hitRules.hitsDerby, 'the change goes out once')
  RM_onSetDrafting(0, '{"enabled":true}')
  check(last('RM_Update', -1).hitRules == nil, 'and not in every push after it')
  RM_onRequestState(1)
  check(last('RM_Update', 1).hitRules == nil, 'a driver who asks is not sent the settings')
  rule('hitLight', 2.5)
  check(rules().hitLight == 2.5, 'half points are allowed')
  rule('hitLight', 1)
  for _, bad in ipairs({ { 'hitLight', -1 }, { 'hitLight', 1000 }, { 'hitLight', '"lots"' }, { 'hitLight', '{}' }, { 'hitsDerby', 7 } }) do
    rule(bad[1], bad[2])
  end
  check(rules().hitLight == 1 and rules().hitsDerby == true, 'a value out of range is refused')
  rule('totalLaps', 99)
  check(last('RM_Update', 0).totalLaps ~= 99, 'and no other rule can be set through it')
  local f = io.open('Resources/Server/PhoenixRM Server/Data/rules.json', 'r')
  check(f and f:read('a'):find('hitsDerby', 1, true), 'the rules are kept over a restart, with the others')
  if f then f:close() end
  for _, junk in ipairs({ '', '{', '[]', '7', string.rep('x', 500) }) do RM_onSetHitRule(0, junk) end
  RM_onSetHitRule(0, nil)
  check(true, 'junk does nothing')
end

-- ---------------------------------------------------------------------------
-- 3. What a hit scores
-- ---------------------------------------------------------------------------
startDerby()
check(timers.RM_ContactTick and count('RM_ContactLog', -1, 'on') == 1, 'the green turns detection on for everyone')
check(last('RM_DerbyUpdate').hitsOn == true, 'and the board has the columns')
rule('hitHeavy', 50)
check(rules().hitHeavy == 5, 'no rule moves during a derby')
RM_onPlayerJoin(2); RM_onRequestState(2)
check(last('RM_ContactLog', 2) == 'on', 'a game that asks is told to watch')
hit(0, 1, 10); go(1)
check(score(0).p == 1 and score(0).n == 1 and score(0).l == 1, 'a light hit is 1, to the attacker')
check(score(1).p == nil, 'and nothing to the car hit')
hit(0, 1, 60); go(1)
check(score(0).p == 1 and score(0).n == 1, 'the same car again within 5 s is nothing')
hit(0, 2, 30); go(1)
check(score(0).p == 4 and score(0).m == 1, 'another car in that time counts: medium, 3')
go(4)
hit(0, 1, 60); go(1)
check(score(0).p == 9 and score(0).h == 1 and score(0).n == 3, 'and the first one again after it: heavy, 5')
hit(2, 3, 60, { mutual = true }); go(1)
check(score(2).p == 2.5 and score(3).p == 2.5 and score(2).n == 1, 'a mutual hit is half each')
go(6)
hit(1, 2, 60, { only = 1 })
go(5)
check(score(1).p == nil, 'one game\'s word alone scores nothing')
hit(1, 2, 60, { only = 2 })
go(5)
check(score(1).p == nil, 'whichever game it is')
hit(1, 2, 60, { late = 0.5 }); go(1)
check(score(1).p == 5, 'half a second of lag on one side still pairs')
hit(1, 3, 60, { late = 2 }); go(5)
check(score(1).p == 5, 'two seconds does not')
-- A figure nobody could send honestly.
report(1, 3, 1e9, 0, 'front', 'rear', 0.5); report(3, 1, 0, 1e9, 'rear', 'front', 0.5)
report(1, 3, 20, 0, 'front', 'rear', 0.5, ',"still":-4'); report(3, 1, 0, 20, 'rear', 'front', 0.5, ',"still":"long"')
report(1, 9, 20, 0, 'front', 'rear', 0.5); RM_onContact(1, '{"car":"0-0","other":"3-0"}'); RM_onContact(1, 'x')
go(5)
check(score(1).p == 5 and contacts.stats.rejected == 7, 'refused reports score nothing (' .. contacts.stats.rejected .. ' refused)')

-- A car already out, and one that is out itself.
RM_onDerbyDisqualified(3)
go(1)
hit(0, 3, 60); go(1)
check(score(0).p == 9, 'hitting a car already out is 0')
hit(3, 2, 60); go(1)
check(score(3).p == 2.5, 'and a car already out scores nothing')

-- ---------------------------------------------------------------------------
-- 4. Who a takedown belongs to: the rule on its own
-- ---------------------------------------------------------------------------
do
  -- { seconds before the stop, by, still }
  local function credit(list, window)
    local t = {}
    for i, h in ipairs(list) do t[i] = { at = 100 - h[1], by = h[2], still = h[3] or 0, foul = h.foul } end
    return hits.creditFor(t, 100, window or 5)
  end
  check(credit({ { 3, 7 } }) == 7, 'the car that hit it 3 s before it stopped')
  check(credit({ { 6, 7 } }) == nil, 'not one from 6 s before')
  check(credit({ { 6, 7 } }, 8) == 7, 'unless the window says so')
  check(credit({ { 4, 7 }, { 1, 8 } }) == 8, 'the last of two')
  check(credit({ { 4, 7 }, { 1, nil } }) == 7, 'its own hit on somebody is not one on it')
  check(credit({ { 0, 7 } }) == 7, 'the hit that stopped it dead')
  check(credit({ { -0.2, 7 } }) == 7, 'a stop reported a moment before the hit')
  check(credit({ { 2, 7 }, { -3, 8, 3 } }) == 7, 'a hit after it stopped takes no credit')
  check(credit({ { -3, 8, 3 } }) == nil, 'and earns none on its own')
  -- Stopped at 90, shoved at 99 and rolled until 100: it stopped at 90.
  check(credit({ { 12, 7 }, { 1, 8, 9 } }) == 7, 'a shove on a dead car puts the stop back to where it was')
  check(credit({ { 12, 7 }, { 2, 8, 8 }, { 1, 9 } }) == 7, 'and a second shove, while it still rolls, takes no credit')
  check(credit({ { 12, 7 }, { 9, 8, 1 }, { 1, 9, 7 } }) == 7, 'nor does a chain of them')
  check(credit({ { 5, 8, 2 }, { 1, 9 } }) == 9, 'a car that drove on afterwards was not dead')
  check(credit({ { 1, 8, 0.4 } }) == 8, 'a car that had only paused to turn is still in the fight')
  check(credit({ { 3, 7 }, { 1, 8, foul = true } }) == nil, 'a foul takes nobody out, for anybody')
end

-- ---------------------------------------------------------------------------
-- 5. Takedowns in a derby
-- ---------------------------------------------------------------------------
RM_onDerbyEnd(0)
startDerby()
go(10)
hit(0, 1, 30, { ago = 0.5 })          -- Bob is hit, and stops 1 s later
go(8)
hit(2, 1, 60, { still = 7, ago = 0.5 })   -- hit again where he stands
go(14)
check(score(2).p == 5 and row(1).status == 'alive', 'hitting the standing car scores as a hit')
stopped(1, 20.9)                      -- his timer runs from the stop
check(row(1).status == 'eliminated' and row(1).takenBy == 'Alice', 'the takedown is the car that stopped him')
check(score(0).t == 1 and score(0).p == 13 and score(2).t == nil, 'worth 10, and the later hit has no part of it')
check(said('TAKEDOWN: Alice took out Bob.'), 'everyone is told')

-- The shove restarts the stopped timer: the stop given is then the shove's.
go(1)
hit(0, 2, 30); go(8)                  -- Cara stops within a second of this
hit(3, 2, 60, { still = 6.5 }); go(20)
stopped(2, 19.5)
check(row(2).takenBy == 'Alice' and score(0).t == 2 and score(3).t == nil,
  'a shove that restarts the timer does not steal it (' .. tostring(row(2).takenBy) .. ')')
outside(3, 5)
check(row(3).takenBy == nil, 'driving out untouched is nobody\'s takedown')
check(last('RM_DerbyUpdate').derbyOver == true and row(0).status == 'winner', 'and the derby is decided')
go(6)
local text = resultsFile()
check(last('RM_DerbyUpdate').derbyPhase == 'finished' and text:find('HITS AND TAKEDOWNS', 1, true), 'the results have the table')
check(text:find('MOST LETHAL: Alice  (2 takedowns, 26 points)', 1, true), 'and Most Lethal')
check(text:find('Alice took out Bob (demolished)', 1, true) and text:find('Alice took out Cara (demolished)', 1, true),
  'and who took out whom')
check(text:find('LAST MAN STANDING', 1, true) and text:find('4 contacts, 4 seen by both games (100%)', 1, true),
  'and how many both games saw')
check(last('RM_DerbyUpdate').lethal.name == 'Alice' and last('RM_DerbyUpdate').hitsOn, 'the board keeps the score, and the award')
check(not timers.RM_ContactTick and last('RM_ContactLog', -1) == 'off', 'and no game is watching any more')
do
  local d = require('prlm').build.derby({ list = last('RM_DerbyUpdate').players, duration = 50 })[1]
  check(d.rows[1].takedowns == 2 and d.rows[1].hit_points == 26 and d.rows[2].takedowns == 0, 'the League Manager gets each driver\'s takedowns')
  check(#d.takedowns == 2 and d.takedowns[1].driver.name == 'Alice' and d.takedowns[1].victim.name == 'Bob'
    and d.takedowns[1].how == 'demolished', 'and who wrecked whom')
  check(d.awards.most_lethal.driver.name == 'Alice' and d.decided_on == nil, 'and the award')
end

-- Out of the arena: measured from when it left. That can be before the reports
-- of the hit are in, so it waits for them.
startDerby()
go(10)
RM_onContact(1, '{"car":"1-0","other":"0-0","ago":0.6,"own":16,"oth":0,"zone":"front","ozone":"left","dmg":50}')
go(1)
outside(0, 5)
check(score(1).t == nil, 'nothing is given before both games have had their say')
go(6)
check(score(1).t == nil, 'and nothing for a hit only one saw')
hit(1, 2, 60); go(5)
outside(2, 5)
go(1)
check(row(2).takenBy == 'Bob' and score(1).t == 1 and row(2).reason == 'Disqualified', 'knocked out of the arena is a takedown too')
hit(3, 1, 60, { ago = 0 })
go(5)
-- A time that is not one: the timer it ran out stands in.
RM_onDerbyDemolished(1, '{"ago":"soon"}')
go(5)
check(row(1).status == 'eliminated' and row(1).takenBy == nil, 'a stop that far back was before the hit')
RM_onDerbyEnd(0)

-- Lag: the attacker's report comes late, after the car it hit is already out.
startDerby()
go(10)
report(1, 0, 0, 16, 'rear', 'front', 0.2)
RM_onDerbySetConfig(0, '{"oobLimit":1}')
outside(1, 5)
check(row(1).status == 'eliminated' and score(0).t == nil, 'out, with the hit still unconfirmed')
RM_onDerbyEnd(0)

-- Deathmatch: every life lost counts, and no hit twice.
RM_onDerbySetConfig(0, '{"mode":"dm","lives":3}')
startDerby()
go(8)
hit(0, 1, 30); go(21)
stopped(1, 20.5)
check(score(0).t == 1 and row(1).lives == 2 and row(1).status == 'alive', 'a life lost is a takedown')
go(21)
stopped(1, 20.5)
check(score(0).t == 1 and row(1).lives == 1, 'the next life is not lost to the same hit')
hit(2, 1, 30); go(21)
stopped(1, 20.5)
check(score(2).t == 1 and row(1).status == 'eliminated' and row(1).takenBy == 'Cara', 'and the last one is the car that took it')
RM_onDerbyEnd(0)
RM_onDerbySetConfig(0, '{"mode":"lms"}')

-- ---------------------------------------------------------------------------
-- 6. The driver's door
-- ---------------------------------------------------------------------------
startDerby()
go(8)
hit(0, 1, 60, { side = 'left', door = true }); go(1)
check(score(0).p == 5 and score(0).f == nil, 'the door is a hit like any other while the foul is off')
RM_onDerbyEnd(0)
rule('hitDoorFoul', true)
startDerby()
go(8)
hit(0, 1, 60, { side = 'left', door = true }); go(1)
check(score(0).p == 0 and score(0).f == 1 and score(0).n == 0, 'as a foul it is 0, and flagged')
check(last('RM_Notice', 0).msg == 'Door foul' and last('RM_Notice', 0).sub:find('Alice hit Bob', 1, true), 'to the admins')
hit(2, 1, 60, { side = 'left' }); go(1)
check(score(2).p == 5, 'the other side of the car is not one')
go(20)
stopped(1, 21)
check(score(0).t == nil, 'a foul is no takedown')
RM_onDerbyEnd(0)
check(resultsFile():find('Door fouls', 1, true), 'and the results count them')
rule('hitDoorFoul', false)

-- ---------------------------------------------------------------------------
-- 7. The most points win
-- ---------------------------------------------------------------------------
RM_onCupStart(0, '{"name":"Bangers"}')
for pid, name in pairs(connected) do RM_onSetAlias(0, string.format('{"target":%d,"alias":"%s"}', pid, name)) end
RM_onCupSetScoring(0, '{"derby":[10,6,4,2],"bonus":{"derbyWin":3}}')
rule('hitDerbyWinner', true)
startDerby()
check(last('RM_DerbyUpdate').byPoints == true, 'the board says points decide it')
go(8)
hit(0, 1, 60); hit(0, 2, 60); go(1)
hit(3, 0, 30); go(21)
stopped(0, 20.5)
stopped(1, 20.5)
check(last('RM_DerbyUpdate').winner == nil, 'nobody has won yet')
check(last('RM_DerbyUpdate').players[1].id == 0, 'and the board is in points order')
outside(2, 5)
check(last('RM_DerbyUpdate').derbyOver == true and row(3).status == 'alive', 'one car left still ends it')
stopped(3, 20.5)
check(row(3).status == 'alive', 'and it cannot be counted out in the cool-down')
go(7)
local d = last('RM_DerbyUpdate')
check(d.derbyPhase == 'finished' and d.winner == 'Alice' and row(0).status == 'winner', 'the most points win, though the car was out')
check(row(0).elimTime ~= nil and row(3).status == 'alive', 'and the last one standing is second to it')
text = resultsFile()
check(text:find('WINNER ON POINTS', 1, true) and text:find('Last standing', 1, true)
  and text:find('Winner: the most hit points', 1, true), 'the results say both')
do
  local list = {}
  for _, s in ipairs(last('RM_CupUpdate').standings) do list[s.name] = s end
  check(list.Alice.derbyPts == 10 and list.Alice.derbyWins == 1, 'the cup pays the winner first place')
  check(list.Alice.derbyBonusPts == 0 and list.Dan.derbyBonusPts == 3, 'and Last Man Standing is still the survivor\'s')
  local out = require('prlm').build.derby({ list = d.players, duration = 50, byPoints = true })[1]
  check(out.decided_on == 'points' and out.rows[1].result == 'winner' and out.rows[1].out_at_ms
    and out.rows[2].result == 'survived', 'the League Manager is told how it was decided')
end
-- With no points at all, it is the last car standing after all.
startDerby()
go(8)
RM_onDerbyDisqualified(0); RM_onDerbyDisqualified(1); RM_onDerbyDisqualified(2)
go(7)
check(last('RM_DerbyUpdate').winner == 'Dan', 'with no points scored the last car standing wins')
rule('hitDerbyWinner', false)

-- ---------------------------------------------------------------------------
-- 8. A banger race
-- ---------------------------------------------------------------------------
local function raceRow(pid)
  RM_onRequestState(1)
  for _, r in ipairs(last('RM_Update', 1).drivers) do if r.id == pid then return r end end
end
local function startRace(laps)
  RM_onSetTotalLaps(0, '{"laps":' .. laps .. '}')
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  for _ = 1, 4 do RM_CountdownTick() end
end
local function lap(order)
  for _, pid in ipairs(order) do RM_Tick(); RM_onLap(pid, '{"lapTime":60}') end
end
local function settle() for _ = 1, 70 do RM_Tick() end end

local on = count('RM_ContactLog', -1, 'on')
startRace(2)
check(count('RM_ContactLog', -1, 'on') == on, 'the derby\'s switch does not score a race')
RM_onEndRace(0)
rule('hitsRace', true)
startRace(2)
check(count('RM_ContactLog', -1, 'on') == on + 1 and last('RM_Update', -1).hitsOn == true, 'the race\'s own does')
go(1)
hit(3, 0, 60); hit(3, 1, 30); go(1)
check(raceRow(3).hit.p == 8 and raceRow(3).hit.n == 2 and raceRow(0).hit == nil, 'hits score on the live board')
RM_onSetCautionMode(0, '{"mode":"call"}')
hit(2, 0, 60, { ago = 1 })            -- the crash that brings out the caution
RM_onCaution(0)
go(2)
hit(1, 0, 60, { ago = 0.5 }); go(2)
RM_onCaution(0)
check(raceRow(2).hit and raceRow(2).hit.p == 5, 'the hit that brought the caution out counts')
check(raceRow(1).hit == nil, 'one under it does not')
go(1)
RM_onSetFlag(0, '{"flag":"red"}')
go(1)
hit(1, 0, 60); go(1)
RM_onSetFlag(0, '{"flag":"green"}')
check(raceRow(1).hit == nil, 'nor one under a red flag')
RM_onEndRace(0)
check(resultsFile():find('BEST WRECKER: Dan  (8 points, 2 hits)', 1, true), 'the results name the Best Wrecker')
check(said('BEST WRECKER: Dan (8 points)'), 'and so does the chat')

-- The finishing order is the finishing order; the cup counts hits on its own switch.
local function cupRow(name)
  for _, s in ipairs(last('RM_CupUpdate').standings) do if s.name == name then return s end end
end
RM_onCupReset(0)
RM_onCupStart(0, '{"name":"Bangers"}')
startRace(1)
check(raceRow(3).hit == nil, 'a new race starts from nothing')
go(1)
hit(3, 0, 60); hit(3, 1, 60, { mutual = true }); go(1)
lap({ 0, 1, 2, 3 })
hit(3, 0, 60); go(1)
settle()
check(raceRow(0).position == 1 and raceRow(3).position == 4, 'hits move nobody in the finishing order')
check(cupRow('Dan').raceTotal == cupRow('Dan').racePts and cupRow('Dan').raceHitPts == 0, 'nor pay in the cup while that is off')
check(resultsFile():find('7.5 points', 1, true), 'and hits after the flag do not count')
rule('hitCup', true)
startRace(1)
go(1)
hit(3, 0, 60); hit(3, 1, 60, { mutual = true }); go(1)
lap({ 0, 1, 2, 3 })
settle()
check(cupRow('Dan').raceHitPts == 8 and cupRow('Dan').raceTotal == cupRow('Dan').racePts + 8, 'switched on, they do, a half rounded up')
check(cupRow('Bob').raceHitPts == 3, 'for everyone (' .. tostring(cupRow('Bob').raceHitPts) .. ')')
do
  local f = io.open('Resources/Server/PhoenixRM Server/Data/cup.json', 'r')
  local saved = f and f:read('a') or ''
  if f then f:close() end
  check(saved:find('"hitPts"%s*:%s*8'), 'and they are saved with the round')
end
text = resultsFile()
check(text:find('Bonus  Hits   Round', 1, true), 'the cup table shows them')
do
  local s = require('prlm').build.race({ reason = 'x' })
  local r = s[#s]
  check(r.awards.best_wrecker.driver.name == 'Dan' and r.awards.best_wrecker.hit_points == 7.5
    and r.rows[4].hit_points == 7.5 and r.rows[4].takedowns == nil, 'the League Manager gets the hits of a race')
end
rule('hitCup', false)

-- The pace lap is not the race; a race run again starts from nothing.
RM_onSetPaceLap(0, '{"enabled":true}')
RM_onSetTotalLaps(0, '{"laps":2}')
RM_onGenerateGrid(0)
RM_onStartRace(0)
go(1)
hit(3, 0, 60); go(1)
check(raceRow(3).hit == nil, 'nothing scores on the pace lap')
RM_onSetFlag(0, '{"flag":"green"}')
go(1)
hit(3, 0, 60); go(1)
check(raceRow(3).hit and raceRow(3).hit.p == 5, 'and the green starts it')
RM_onRestartFromGrid(0)
check(raceRow(3).hit == nil, 'a restart from the grid clears the score')
RM_onEndRace(0)
RM_onSetPaceLap(0, '{"enabled":false}')
-- Qualifying never scores.
on = count('RM_ContactLog', -1, 'on')
RM_onStartQualifying(0); RM_onStartCountdown(0)
for _ = 1, 4 do RM_CountdownTick() end
check(count('RM_ContactLog', -1, 'on') == on, 'qualifying scores nothing')
RM_onEndRace(0)

-- ---------------------------------------------------------------------------
-- 9. How often the two games agreed, and the log beside it
-- ---------------------------------------------------------------------------
startDerby()
go(8)
hit(0, 1, 60); go(1)
RM_onContactLog(0, 'on')
local file = contacts.file
hit(0, 2, 60); go(1)
check(score(0).p == 10, 'the log can start during a scored derby')
hit(1, 2, 60, { only = 1 })
RM_onContactLog(0, 'off')
check(timers.RM_ContactTick and last('RM_ContactLog', -1) == 'on', 'and stopping it leaves the scoring running')
go(5)
hit(2, 3, 60, { only = 2 })
go(5)
RM_onDerbyEnd(0)
text = resultsFile()
check(text:find('4 contacts, 2 seen by both games (50%)', 1, true), 'the results say how many both games saw')
check(last('RM_Notice', 0).sub:find('Under 80%', 1, true), 'and under 80% the admins are told')
os.remove(file)
-- And a session after the log stopped writes nothing to that log's file.
startDerby()
hit(0, 1, 60)
go(5)
RM_onDerbyEnd(0)
local left = io.open(file, 'r')
check(not left, 'hits scored after the log stopped are not written to its file')
if left then left:close() end
os.remove(file)

-- The lab is not a derby: it closes before one is scored.
RM_onDerbyEnd(0)
RM_onContactLog(0, 'lab')
check(contacts.on == 'lab', 'the lab opens between derbies')
startDerby()
check(contacts.on == nil and last('RM_ContactLog', 0) ~= nil and contacts.scoring, 'and closes for one')
RM_onDerbyEnd(0)
check(not timers.RM_ContactTick and not contacts.scoring, 'which leaves nothing running')

realPrint(string.format('hits_test: %d checks, %d failed', checks, fails))
os.exit(fails == 0 and 0 or 1)
