-- Headless test for RACE CONTROL'S CONTACTS LIST (server/RaceManager/incidents.lua):
-- which contacts are listed, what makes one an incident, the likely cause in
-- words, what is left out, and who is told, through the real server plugin.
-- What a game measures after a touch is tests/contact_lab_test.lua.
-- Run from the repo root: lua5.3 tests/incidents_test.lua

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
local contacts = require('contacts')
local incidents = require('incidents')
onInit()
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onLogin(0, '{"password":"phoenix"}')
RM_onChangePassword(0, '{"password":"tuesday","role":"moderator"}')
RM_onLogin(3, '{"password":"tuesday"}')
RM_onSetReadyCheck(0, '{"on":false}')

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
local function count(event, target)
  local n = 0
  for _, s in ipairs(sent) do if s.event == event and (target == nil or s.target == target) then n = n + 1 end end
  return n
end
local function rule(key, value, pid)
  RM_onSetHitRule(pid or 0, string.format('{"key":"%s","value":%s}', key, tostring(value)))
end

-- Time. The race ticks ten times a second, the contacts' own timer twice.
local function go(seconds)
  for i = 1, math.floor(seconds * 10 + 0.5) do
    clock = clock + 0.1
    RM_Tick()
    if i % 5 == 0 and timers.RM_ContactTick then RM_ContactTick() end
  end
end
-- Where each car is on the lap: meters to the next gate, so less is further on.
local at = {}
local function place(pid, dist, extra)
  at[pid] = dist
  RM_onProgress(pid, string.format('{"lap":1,"cp":0,"dist":%.1f%s}', dist, extra or ''))
end
local function after(pid, what) place(pid, at[pid], string.format(',"aft":{"car":"%d-0",%s}', pid, what)) end
local function startRace(laps)
  RM_onSetTotalLaps(0, '{"laps":' .. laps .. '}')
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  for _ = 1, 4 do RM_CountdownTick() end
  for pid = 0, 3 do place(pid, 100 + pid * 20) end
  go(2)
end
-- `a` into `b` at `kph`, `o.ago` seconds back: both games' reports, or `o.only`.
local function hit(a, b, kph, o)
  o = o or {}
  local v, ago = kph / 3.6, o.ago or 0.5
  local mine, theirs = v * (o.share or 1), v * (1 - (o.share or 1))
  local side, where = o.side or 'rear', o.where or ''
  local function report(pid, other, own, oth, zone, ozone, extra)
    RM_onContact(pid, string.format('{"car":"%d-0","other":"%d-0","ago":%.3f,"own":%.2f,"oth":%.2f,"zone":"%s","ozone":"%s","dmg":100%s%s}',
      pid, other, ago, own, oth, zone, ozone, where, extra or ''))
  end
  if o.only ~= b then report(a, b, mine, theirs, 'front', side) end
  if o.only ~= a then report(b, a, theirs, mine, side, 'front', o.still and ',"still":' .. o.still) end
end
local function list() return last('RM_Incidents', 0) end
local function top() return list().list[1] or {} end
local function said(row, text)
  for _, w in ipairs(row.why or {}) do if w == text then return true end end
  return false
end

-- ---------------------------------------------------------------------------
-- 1. Off as shipped, and it costs nothing
-- ---------------------------------------------------------------------------
do
  RM_onRequestState(0)
  local r = last('RM_Update', 0).hitRules
  check(r.incidentList == false and r.incidentSeconds == 5 and r.hitMediumKph == 20 and r.hitHeavyKph == 45,
    'off as shipped, with the starting values')
  startRace(3)
  check(count('RM_ContactLog', -1) == 0 and not timers.RM_ContactTick, 'with it off, a race asks no game for contacts')
  hit(0, 1, 60); after(1, '"spin":0.2'); go(6)
  check(list().on == false, 'and lists nothing')
  RM_onEndRace(0)
end

-- ---------------------------------------------------------------------------
-- 2. Listed, and what makes an incident
-- ---------------------------------------------------------------------------
rule('incidentList', true, 1)
RM_onRequestState(0)
check(last('RM_Update', 0).hitRules.incidentList == false, 'a driver cannot turn it on')
rule('incidentList', true, 3)
sent = {}
startRace(3)
check(last('RM_ContactLog', -1) == 'on' and timers.RM_ContactTick, 'turned on by a moderator, the games are asked')
check(list().on == true and #list().list == 0 and last('RM_Incidents', 3).on == true, 'and both admins get an empty list')
check(last('RM_Update', -1).hitsOn == nil, 'no hit is scored for it')
hit(0, 1, 12, { where = ',"lap":1,"cp":3,"dist":120.4' }); go(1)
do
  local r = top()
  check(r.nameA == 'Alice' and r.nameB == 'Bob' and r.lapA == 1 and r.lapB == 1 and r.where == '120 m before checkpoint 4',
    'a contact has its lap, place and drivers (' .. tostring(r.where) .. ')')
  check(r.sev == 'light' and r.ok and not r.inc and list().count == 1 and list().incidents == 0, 'a light one is no incident')
  check(r.by == 0 and r.cause == 'closing 12 km/h faster, front into rear', 'its cause is in words: ' .. tostring(r.cause))
  check(#r.why == 0, 'and nothing came of it')
end
go(8)
check(not top().inc, 'nor does it become one later')
hit(0, 1, 25); go(1)
check(top().sev == 'medium' and top().inc and list().incidents == 1, 'a medium one is at once')
hit(0, 1, 60, { share = 0.8, side = 'left' }); go(1)
check(top().sev == 'heavy' and top().inc and top().cause == '80% of the 60 km/h they closed at, front into left side',
  'so is a heavy one: ' .. tostring(top().cause))
hit(2, 3, 50, { share = 0.5, side = 'front' }); go(1)
check(top().by == nil and top().cause == 'both cars, closing at 50 km/h, front into front', 'a mutual one names nobody')
hit(2, 3, 30, { still = 4 }); go(1)
check(top().cause == 'hit a standing car at 30 km/h, front into rear', 'a parked car is said to be one')

-- What a car does next raises a light one, from either car, inside the time.
go(10)
for _, w in ipairs({ { 'spin', 'spun' }, { 'off', 'left the track' }, { 'stop', 'stopped' }, { 'reset', 'reset' } }) do
  hit(0, 1, 10, { ago = 0.5 }); go(2)
  check(not top().inc, 'a light contact, before a car ' .. w[2])
  after(1, '"' .. w[1] .. '":0.3'); go(1)
  check(top().inc and said(top(), 'Bob ' .. w[2]), 'a car that ' .. w[2] .. ' makes it an incident')
  go(12)
end
hit(0, 1, 10); go(1); after(0, '"spin":0.2'); go(1)
check(top().inc and said(top(), 'Alice spun'), 'whichever of the two it was')
after(0, '"spin":0.1'); go(1)
check(#top().why == 1, 'and each thing is said once')
go(12)
hit(0, 1, 10); go(7); after(1, '"stop":0.2'); go(1)
check(not top().inc, 'one seven seconds later has nothing to do with it')
go(10)
after(1, '"spin":0.5'); hit(0, 1, 10, { ago = 0.0 }); go(1)
check(not top().inc, 'nor has a spin from before the touch')
go(10)
hit(0, 1, 10); go(1); after(2, '"spin":0.2'); go(1)
check(not top().inc, 'nor somebody else\'s')
RM_onProgress(2, '{"lap":1,"cp":0,"dist":140,"aft":{"car":"1-0","spin":0.2}}'); go(1)
check(not top().inc, 'and nobody can say it of another driver\'s car')
go(10)

-- A lost place.
hit(3, 0, 10); go(1)
check(not top().inc, 'a touch and no more')
place(0, 170); go(2)
check(top().inc and said(top(), 'Alice lost a place'), 'a place lost right after it is an incident')
place(0, 100); go(3)
check(said(top(), 'Alice lost a place') and #top().why == 1, 'and stays said when it is won back')
go(10)
hit(3, 0, 10); go(8); place(0, 170); go(2)
check(not top().inc, 'one lost later is racing')
place(0, 100); go(10)
place(0, 170); go(2); hit(3, 0, 10); go(6)
check(not top().inc, 'and so is one lost before it')
place(0, 100); go(10)
hit(3, 0, 10); go(1); place(0, 170, ',"pit":true'); go(2)
check(not top().inc, 'and one lost in the pits')
place(0, 100, ',"pit":true'); go(10)
hit(3, 0, 10); go(1); place(0, 100, ',"pit":true,"aft":{"car":"0-0","stop":0.2}'); go(1)
check(not top().inc, 'a stop in the pits is a pit stop')
place(0, 100, ',"pit":false'); go(10)

-- ---------------------------------------------------------------------------
-- 3. One game alone: listed as that, never held against anyone
-- ---------------------------------------------------------------------------
hit(0, 1, 60, { only = 0 }); go(5)
check(top().ok == false and top().sev == 'heavy' and not top().inc, 'a heavy contact one game saw is listed, and is no incident')
check(top().by == nil and top().cause == nil, 'with no cause and nobody named')
after(1, '"spin":0.2'); go(1)
check(not top().inc and #top().why == 0, 'whatever became of the cars')

-- ---------------------------------------------------------------------------
-- 4. Left out: cautions, red flags, ghosts
-- ---------------------------------------------------------------------------
local n = list().count
RM_onSetCautionMode(0, '{"mode":"call"}')
hit(2, 0, 60, { ago = 1 })
RM_onCaution(0)
go(2)
check(list().count == n + 1 and top().sev == 'heavy', 'the crash that brings out the caution is listed')
hit(1, 0, 60); go(2)
RM_onSetFlag(0, '{"flag":"green"}'); go(1)
check(list().count == n + 1, 'one under it is not')
hit(1, 3, 60); go(1)
check(list().count == n + 2, 'and one after the restart is again')
n = n + 1
RM_onSetFlag(0, '{"flag":"red"}'); go(1)
hit(1, 0, 60); go(1)
RM_onSetFlag(0, '{"flag":"green"}'); go(1)
check(list().count == n + 1, 'nor one under a red flag')
check(last('RM_Update', -1).flag == 'green', 'the race is green again')
RM_onGhostStart(1, '{"duration":10}'); go(2)
hit(1, 0, 60); go(1)
check(list().count == n + 1, 'nor one with a ghost')
-- A ghost that cannot end because a car is in its space: a line in the log.
printed = {}
RM_onGhostBlocked(1, '{"seconds":12.5}')
check(#printed == 1 and printed[1]:find('Bob is still ghosted', 1, true) and printed[1]:find('12.5s', 1, true),
  'a blocked ghost is logged with how long')
hit(1, 0, 60); go(1)
check(list().count == n + 1, 'and is left a ghost: forcing it solid would weld the cars')
RM_onGhostEnd(1, '')
printed = {}
RM_onGhostBlocked(1, '{"seconds":1}')
check(#printed == 0, 'one who is no ghost is not')

-- ---------------------------------------------------------------------------
-- 5. It only lists
-- ---------------------------------------------------------------------------
do
  local clean = true
  for _, d in ipairs(last('RM_Update', -1).drivers) do
    if d.blackFlag or (d.timePenalty or 0) ~= 0 or d.status ~= 'racing' or d.hit then clean = false end
  end
  check(clean, 'nobody has a penalty, a flag or a score from any of it')
  check(count('RM_Incidents', -1) == 0 and count('RM_Incidents', 1) == 0 and count('RM_Incidents', 2) == 0,
    'and no driver was sent any of it')
  local quiet = true
  for _, line in ipairs(chat) do if line:find('ncident') or line:find('ontact') then quiet = false end end
  check(quiet, 'or told of it in chat')
end

-- ---------------------------------------------------------------------------
-- 6. The last corner, and after the flag
-- ---------------------------------------------------------------------------
go(12)
n = list().count
hit(0, 1, 60, { only = 0 })
RM_onEndRace(0)
go(0.5)
hit(0, 1, 60, { only = 1, ago = 1.0 })
go(1)
check(list().count == n + 1 and top().ok and top().inc, 'a contact at the very end still gets its second report')
hit(2, 3, 60); go(1)
check(list().count == n + 1, 'one after the race does not')
go(6)
check(not contacts.scoring and not timers.RM_ContactTick and last('RM_ContactLog', -1) == 'off', 'then the games are told to stop')
check(list().on and list().count == n + 1, 'and the list is kept to look at')
RM_onRequestState(3)
check(last('RM_Incidents', 3).count == n + 1, 'by a moderator whose panel loads again too')
RM_onLogin(1, '{"password":"tuesday"}')
check(last('RM_Incidents', 1).count == n + 1, 'and one who signs in later')
RM_onLogout(1)

-- What a driver's report on another is shown with (review.lua).
do
  local between = require('incidents').between
  check(between(0, 1):find('^#%d+ in the contacts list: heavy, lap 1') and between(1, 0) == between(0, 1),
    'the last contact between two drivers is found, whichever way round (got ' .. tostring(between(0, 1)) .. ')')
  check(between(0, 1, 1) ~= nil and between(0, 1, 2) == nil, 'on the lap asked for, or none')
  check(between(0, 9) == nil, 'and nothing for two who never touched')
  -- Behind a pace lap a game counts one more than the board shows.
  RM_onSetPaceLap(0, '{"enabled":true}')
  RM_onSetTotalLaps(0, '{"laps":5}')
  RM_onGenerateGrid(0)
  RM_onStartRace(0)
  go(20)
  RM_onSetFlag(0, '{"flag":"green"}')
  go(1)
  for pid = 0, 3 do RM_onLap(pid, '{"lapTime":60}') end
  go(2)
  hit(0, 1, 60, { where = ',"lap":2,"cp":0,"dist":100.0' }); go(1)
  local on = tostring(between(0, 1, 1))
  check(on:find('heavy, lap 1', 1, true) and between(0, 1, 2) == nil,
    'after a pace lap, by the lap the board showed (got ' .. on .. ')')
  RM_onEndRace(0); go(6)
  RM_onSetPaceLap(0, '{"enabled":false}')
end

-- ---------------------------------------------------------------------------
-- 7. The rules, and beside hit scoring
-- ---------------------------------------------------------------------------
rule('hitMediumKph', 40); rule('hitHeavyKph', 80); rule('incidentSeconds', 2)
rule('hitsRace', true)
startRace(3)
check(list().count == 0, 'the next green starts an empty list')
hit(0, 1, 30); go(1)
check(top().sev == 'light' and not top().inc, 'the grades are the admin\'s')
go(2); after(1, '"spin":0.1'); go(1)
check(not top().inc, 'and so is the time')
go(10)
hit(0, 1, 50); go(1)
check(top().sev == 'medium' and top().inc, 'medium from 40 now')
do
  local d
  for _, r in ipairs(last('RM_Update', -1).drivers) do if r.id == 0 then d = r end end
  check(d and d.hit and d.hit.p == 4, 'scoring hits runs beside it, on the same grades (' .. tostring(d and d.hit and d.hit.p) .. ')')
end
RM_onEndRace(0); go(0.5)
check(contacts.scoring, 'the scores end with the race, the list a little later')
go(6)
check(not contacts.scoring, 'and then neither runs')
rule('hitsRace', false); rule('incidentList', false)
startRace(3)
check(list().on == false and not contacts.scoring, 'turned off, the old list goes at the next green')
RM_onEndRace(0)

-- A race cut short by a new one, a car that leaves, and junk.
rule('incidentList', true)
startRace(3)
hit(0, 1, 60); go(1)
RM_onEndRace(0)
startRace(3)
check(list().on and list().count == 0 and contacts.scoring, 'a race started at once has a list of its own')
hit(0, 1, 10); go(1)
for _, junk in ipairs({ '"aft":1', '"aft":{}', '"aft":{"car":"0-0","spin":"x"}', '"aft":{"car":7,"off":1}',
  '"aft":{"car":"0-0","stop":-4}', '"aft":{"car":"0-0","stop":1e9}' }) do
  RM_onProgress(0, '{"lap":1,"cp":0,"dist":100,' .. junk .. '}')
end
go(1)
check(not top().inc, 'junk about a car changes nothing')
RM_onContact(0, '{"car":"0-0","other":"2-0","ago":0.5,"own":9,"oth":0,"zone":"front","ozone":"rear","dmg":1,"lap":-3,"cp":1e9,"dist":"x"}')
RM_onContact(2, '{"car":"2-0","other":"0-0","ago":0.5,"own":0,"oth":9,"zone":"rear","ozone":"front","dmg":1}')
go(1)
check(top().where == nil and top().lapA == 1 and top().ok, 'a place that is none is left out, not the contact')
for i = 1, 60 do hit(i % 4, (i + 1) % 4, 60); go(1.5) end
check(#list().list == incidents.SHOW and list().count > 60, 'the panel gets the newest of a long list')
connected[2] = nil; RM_onPlayerDisconnect(2); go(1)
check(list().on, 'a driver leaving breaks nothing')
RM_onEndRace(0); go(6)

-- Behind a pace lap a game counts crossings: the list has the board's lap.
do
  RM_onEndRace(0); RM_onEndRace(0); go(8)
  rule('incidentList', true)
  RM_onSetPaceLap(0, '{"enabled":true}')
  RM_onSetTotalLaps(0, '{"laps":5}')
  RM_onGenerateGrid(0)
  RM_onStartRace(0)
  go(20)
  RM_onSetFlag(0, '{"flag":"green"}')
  go(1)
  for pid = 0, 3 do RM_onLap(pid, '{"lapTime":60}') end
  go(2)
  hit(0, 1, 25, { where = ',"lap":2,"cp":0,"dist":100.0' }); go(1)
  check(top().lapA == 1 and top().lapB == 1, 'after a pace lap, the lap the board shows (got '
    .. tostring(top().lapA) .. ')')
  RM_onEndRace(0)
  RM_onSetPaceLap(0, '{"enabled":false}')
end

realPrint(string.format('incidents_test: %d checks, %d failed', checks, fails))
os.exit(fails == 0 and 0 or 1)
