-- Headless test for A DRIVER WHO LEAVES AND WHOEVER GETS THEIR ID, run against
-- the real server plugin. Run from the repo root: lua5.3 tests/leaver_test.lua
--
-- BeamMP gives a free connection id to the next player to connect, while they
-- are still loading. So:
--
--   * WHAT A DRIVER DID STAYS THEIRS, whoever has the id now: the board, the
--     results file, the cup, the lap records, the League Manager, race control's
--     lists and a late ruling.
--   * WHOEVER GETS THE ID STARTS WITH NONE OF IT.
--   * A DRIVER BACK ON ANOTHER ID has what they left, as on the same one: a
--     dropout of the whole server brings everyone back in another order.
--   * A GUEST, whose name is new on every join, has it once race control gives
--     them the display name they had.

local checks, fails = 0, 0
local realPrint = print
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; realPrint('FAIL: ' .. msg) end
end

if package.config:sub(1, 1) == '\\' then os.execute('rmdir /s /q Resources 2>nul') else os.execute('rm -rf Resources') end

local realTime, now, clock = os.time, os.time(), 1000
os.time = function (t) return t and realTime(t) or now end

local connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob', [3] = 'Cara', [4] = 'Dan' }
local cars = { [1] = true, [2] = true, [3] = true, [4] = true }
-- Gil is the one who turns up.
local ACCOUNTS = { Alice = '9001', Bob = '9002', Cara = '9003', Dan = '9004', Gil = '9007',
  Hal = '9008', Ivy = '9009' }
local state, derby, cup, drag = nil, nil, nil, {}
local sent, chat, timers = {}, {}, {}
-- Whatever was sent to an id nobody has: BeamMP logs an error for each.
local lost = {}
local function toNobody(to, what)
  if to ~= -1 and not connected[to] then lost[#lost + 1] = what .. ' to ' .. tostring(to) end
end

MP = {
  CreateTimer = function () return { GetCurrent = function () return clock end } end,
  -- As BeamMP answers for an id nobody has.
  GetPlayerName = function (pid) return connected[pid] or '' end,
  GetPlayerIdentifiers = function (pid) return { beammp = ACCOUNTS[connected[pid]] } end,
  GetPlayerVehicles = function (pid) return cars[pid] and { [0] = '{"jbm":"etk800"}' } or {} end,
  SendChatMessage = function (to, msg)
    toNobody(to, msg)
    chat[#chat + 1] = { to = to, msg = msg }
  end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (to, event, payload)
    toNobody(to, event)
    if event == 'RM_Update' and to == -1 then state = payload end
    if event == 'RM_DerbyUpdate' and to == -1 then derby = payload end
    if event == 'RM_CupUpdate' then cup = payload end
    if event == 'RM_DragUpdate' then for k, v in pairs(payload) do drag[k] = v end end
    sent[#sent + 1] = { to = to, event = event, p = payload }
  end,
  RegisterEvent = function () end,
  CreateEventTimer = function (name) timers[name] = true end,
  CancelEventTimer = function (name) timers[name] = nil end,
  RemoveVehicle = function () end,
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
print = function () end

dofile('server/RaceManager/main.lua')
local race = require('discord').host.race

-- What the League Manager would be sent.
local league = {}
race.prlmSession = function (kind, d)
  local made = require('prlm').build[kind](d)
  league[#league + 1] = made and made[#made]
  return true
end

local function rows(name, list)
  local out = {}
  for _, d in ipairs(list or state.drivers) do if d.name == name then out[#out + 1] = d end end
  return out
end
local function row(name, list) return rows(name, list)[1] or {} end
local function driver(pid)
  for _, d in ipairs(state.drivers) do if d.id == pid then return d end end
  return {}
end
local function said(to, text)
  for _, m in ipairs(chat) do
    if (to == nil or m.to == to) and m.msg:find(text, 1, true) then return m.msg end
  end
end
local function last(event, to)
  for i = #sent, 1, -1 do
    if sent[i].event == event and (to == nil or sent[i].to == to) then return sent[i].p end
  end
end
local function clear() chat, sent = {}, {} end
local function cupRow(name)
  for _, r in ipairs(cup.standings) do if r.name == name then return r end end
  return {}
end
-- The rows of the last results table, as "P1 Bob".
local function order()
  local out, on = {}, false
  for l in ((last('RM_ResultsFile', 0) or {}).text or ''):gmatch('[^\n]*') do
    if l:find('--- RACE RESULTS', 1, true) or l:find('--- HEAT', 1, true) then on = true
    elseif on and l == '' then break
    elseif on then
      local pos, name = l:match('^(%u+%d*)%s+P?%d*%-*%s+(%a+)')
      if pos and pos ~= 'Pos' then out[#out + 1] = pos .. ' ' .. name end
    end
  end
  return table.concat(out, ', ')
end
local function resultsText() return (last('RM_ResultsFile', 0) or {}).text or '' end
-- The saved driver a connection is assigned to, as the admins' lists have it.
local function saved(name)
  for _, e in ipairs(cup.roster) do if e.name == name then return e end end
  return {}
end
local function assigned(pid)
  for _, c in ipairs(cup.connected) do
    for _, e in ipairs(cup.roster) do
      if c.pid == pid and e.id == c.entryId then return e.name end
    end
  end
  return nil
end
-- What the server keeps of a driver by name, off the board: how many times over.
local function kept(name)
  local n, i, up, ids = 0, 1, nil, nil
  repeat
    up, ids = debug.getupvalue(race.heatBack, i)
    if up == 'identities' then
      for id, o in pairs(ids) do
        if name and o.name == name and o.heat or not name and id > race.SPARE_IDS then n = n + 1 end
      end
    end
    i = i + 1
  until not up
  return n
end

-- Seconds: the race ticks ten times in one, the contacts' timer twice.
local function go(n)
  for i = 1, math.floor(n * 10 + 0.5) do
    clock = clock + 0.1
    if i % 10 == 0 then now = now + 1 end
    RM_Tick()
    if i % 5 == 0 and timers.RM_ContactTick then RM_ContactTick() end
  end
end

-- A free id is given out as they connect; the join event waits until they have
-- loaded, and their car comes after that.
local function connects(pid, name) connected[pid] = name end
local function joins(pid)
  RM_Derby_onPlayerJoin(pid)
  RM_onPlayerJoin(pid)
  cars[pid] = true
  RM_onVehicleSpawn(pid, 0, '{"jbm":"etk800"}')
end
local function arrives(pid, name) connects(pid, name) joins(pid) end
local function leaves(pid)
  RM_Derby_onPlayerDisconnect(pid)
  RM_Drag_onPlayerDisconnect(pid)
  RM_onPlayerDisconnect(pid)
  connected[pid], cars[pid] = nil, nil
end
-- Everyone home again on the ids they started with, between two sessions.
local function goHome()
  for pid = 1, 9 do if connected[pid] then leaves(pid) end end
  for pid, name in ipairs({ 'Alice', 'Bob', 'Cara', 'Dan' }) do arrives(pid, name) end
end

local function lap(pid, t) RM_onLap(pid, '{"lapTime":' .. (t or 60 + pid) .. '}') end
local function laps(n, ...)
  for _ = 1, n do
    for _, pid in ipairs({ ... }) do lap(pid) go(0.5) end
  end
end
local function putIn(pid) RM_onSteward(0, '{"pid":' .. pid .. ',"action":"putin"}') end
local function names(pid, name)
  RM_onSetAlias(0, '{"target":' .. pid .. ',"alias":"' .. name .. '"}')
  return last('RM_AliasResult', 0).success
end
local function declares(pid, car)
  RM_onVehicleConfig(pid, string.format('{"sig":"model=%s|parts=a|vars=","partsSig":"model=%s|parts=a",'
    .. '"model":"%s","label":"%s"}', car, car, car, car))
end
local function green()
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  for _ = 1, 4 do RM_CountdownTick() end
  check(state.phase == 'racing', 'the race is running (it is ' .. state.phase .. ')')
end
-- With every car home the race closes by itself, a few seconds on.
local function over()
  go(8)
  check(state.phase == 'finished', 'the race is over (it is ' .. state.phase .. ')')
end
local function idle()
  if state.phase ~= 'waiting' and state.phase ~= 'finished' then RM_onEndRace(0) go(8) end
  goHome()
  clear()
end
local function newRace() idle() green() end

onInit()
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onLogin(0, '{"password":"phoenix"}')
RM_onSetReadyCheck(0, '{"on":false}')
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetTotalLaps(0, '{"laps":3}')
RM_onSetPaceLap(0, '{"enabled":false}')
RM_onSetFinishRule(0, '{"after":0,"seconds":0}')
RM_onSetResultsSave(0, '{"admins":true}')
RM_onSaveLayout(0, '{"name":"Square","width":20,"checkpoints":['
  .. '{"x":100,"y":0,"z":0,"hx":1,"hy":0},{"x":100,"y":100,"z":0,"hx":0,"hy":1},'
  .. '{"x":0,"y":0,"z":0,"hx":0,"hy":-1}],"pits":[{"x":-50,"y":0,"z":0,"hx":0,"hy":1}]}')
RM_onLoadLayout(0, '{"name":"Square"}')
RM_onCupSetEnabled(0, '{"enabled":true}')
RM_onCupStart(0, '{"name":"Winter"}')
RM_onCupSetScoring(0, '{"race":[10,8,6,4,2],"derby":[10,8,6,4,2],"drag":[10,8,6,4,2]}')

-- ---------------------------------------------------------------------------
-- 1. Out of a race, and somebody else has the id before the flag
-- ---------------------------------------------------------------------------
do
  clear()
  green()
  laps(1, 1, 2, 3, 4)
  laps(1, 1, 2, 3)
  lap(4, 50) go(0.5)                      -- Dan: the fastest lap of the race
  leaves(4)
  check(row('Dan').status == 'dnf' and row('Dan').away and row('Dan').raceBest == 50, 'Dan is out, and gone')
  clear()
  putIn(4)
  check(said(0, 'Dan is not connected') and row('Dan').status == 'dnf', 'so they cannot be put in')
  connects(4, 'Gil')
  clear()
  putIn(4)
  check(said(0, 'Dan is not connected') and row('Dan').status == 'dnf', 'nor while Gil is loading on their id')
  joins(4)
  local dan, gil = row('Dan'), driver(4)
  check(gil.name == 'Gil' and gil.status == 'waiting' and gil.bystander, 'Gil has the id, and is not in the race')
  check((gil.currentLap or 0) == 0 and gil.raceBest == nil and gil.outReason == nil and gil.gridPos == nil,
    'with none of Dan\'s laps')
  check(#rows('Dan') == 1 and dan.status == 'dnf' and dan.away and dan.currentLap == 3 and dan.raceBest == 50,
    'Dan is still out of the race on his own row (' .. tostring(dan.status) .. ')')
  check(dan.outReason == 'DNF - Disconnected', 'for the reason he was')
  check(dan.id and dan.id > 0 and state.bestLapPid == dan.id, 'and the fastest lap is still theirs')
  check(not said(4, 'Race control can put you back') and not said(0, 'is back'), 'nobody takes Gil for a driver who is back')
  laps(1, 1, 2, 3)
  over()
  check(order() == 'P1 Alice, P2 Bob, P3 Cara, DNF Dan', 'the results have Dan (got ' .. order() .. ')')
  check(not resultsText():find('Gil', 1, true), 'and nothing of Gil')
  check(cupRow('Dan').raceRounds == 1 or cupRow('Dan').rounds == 1, 'the cup scored Dan')
  check(cupRow('Gil').name == nil, 'and not Gil')
  local r = league[#league]
  check(r and #r.rows == 4 and r.rows[4].driver.name == 'Dan' and r.rows[4].driver.beammp_id == ACCOUNTS.Dan
    and r.rows[4].status == 'dnf', 'the League Manager is sent Dan, on his own account')
  check(r and r.awards and r.awards.fastest_lap and r.awards.fastest_lap.driver.name == 'Dan', 'with the fastest lap')
  local text = require('discord').build.race({ reason = 'x' })
  check(text ~= nil, 'and Discord has something to post')
end

-- ---------------------------------------------------------------------------
-- 2. Back while the one who has the id is still loading: put back in
-- ---------------------------------------------------------------------------
newRace()
do
  laps(2, 1, 2, 3, 4)
  leaves(4)
  connects(4, 'Gil')
  clear()
  arrives(6, 'Dan')
  check(said(6, 'Race control can put you back in it') and said(0, 'Dan is back (out on lap 3)'),
    'Dan is back on another id, and known')
  check(#rows('Dan') == 1 and driver(6).status == 'dnf' and driver(6).currentLap == 3 and not driver(6).away,
    'on one row, with the laps they had')
  putIn(6)
  check(driver(6).status == 'racing' and driver(6).currentLap == 3, 'put in, they are on lap 3 (got '
    .. tostring(driver(6).status) .. ', lap ' .. tostring(driver(6).currentLap) .. ')')
  joins(4)
  check(driver(4).name == 'Gil' and driver(4).status == 'waiting', 'Gil is only now here')
  check(driver(6).status == 'racing' and driver(6).currentLap == 3 and #rows('Dan') == 1, 'and changes nothing for Dan')
  lap(6) go(0.5)                          -- the line: lap 3 starts
  laps(1, 1, 2, 3, 6)
  over()
  check(order() == 'P1 Alice, P2 Bob, P3 Cara, P4 Dan', 'all four finish (got ' .. order() .. ')')
end

-- ---------------------------------------------------------------------------
-- 3. The one who got the id put in: a new driver, from lap 1
-- ---------------------------------------------------------------------------
newRace()
do
  laps(2, 4, 1, 2, 3)                     -- Dan leads
  leaves(4)
  arrives(4, 'Gil')
  clear()
  putIn(4)
  check(driver(4).name == 'Gil' and driver(4).status == 'racing' and driver(4).currentLap == 1,
    'Gil starts on lap 1 (got lap ' .. tostring(driver(4).currentLap) .. ')')
  check(said(-1, 'Gil is joining the race on lap 1'), 'and joins it, not goes back in')
  check(row('Dan').status == 'dnf' and row('Dan').currentLap == 3, 'Dan is out where he was')
  lap(4) go(0.5)
  laps(1, 1, 2, 3)
  laps(3, 4)
  over()
  check(order() == 'P1 Alice, P2 Bob, P3 Cara, P4 Gil, DNF Dan', 'each has a result (got ' .. order() .. ')')
  check(resultsText():find('HALF-WAY LEADER: Dan', 1, true), 'and Dan led at half distance, not Gil')
end

-- ---------------------------------------------------------------------------
-- 4. A dropout: three leave, and are back in another order
-- ---------------------------------------------------------------------------
newRace()
do
  laps(1, 1, 2, 3, 4)
  lap(2, 71) lap(3, 72) go(0.5)           -- Bob and Cara two laps, Dan one
  leaves(2) leaves(3) leaves(4)
  arrives(2, 'Dan') arrives(3, 'Bob') arrives(4, 'Cara')
  local function has(pid, name, on, best)
    local d = driver(pid)
    check(d.name == name and d.status == 'dnf' and d.currentLap == on and d.raceBest == best,
      string.format('%s has %s\'s race: lap %d (got %s, %s, lap %s, best %s)', pid, name, on,
        tostring(d.name), tostring(d.status), tostring(d.currentLap), tostring(d.raceBest)))
    check(#rows(name) == 1, name .. ' is on the board once')
  end
  has(2, 'Dan', 2, nil) has(3, 'Bob', 3, 71) has(4, 'Cara', 3, 72)
  putIn(2) putIn(3) putIn(4)
  check(driver(2).currentLap == 2 and driver(3).currentLap == 3 and driver(4).currentLap == 3,
    'each goes on from their own lap')
  laps(1, 2, 3, 4)                        -- the line
  laps(2, 1, 3, 4, 2)
  over()
  check(order() == 'P1 Bob, P2 Cara, P3 Alice, P4 Dan', 'and gets their own result (got ' .. order() .. ')')
end

-- ---------------------------------------------------------------------------
-- 5. Back before BeamMP has dropped the old connection
-- ---------------------------------------------------------------------------
newRace()
do
  declares(4, 'Coupe')
  laps(2, 1, 2, 3, 4)
  arrives(6, 'Dan')
  declares(6, 'Wagon')
  check(driver(4).status == 'racing' and driver(6).status == 'waiting', 'Dan is on two connections for a moment')
  leaves(4)
  putIn(6)
  check(driver(6).status == 'racing' and driver(6).currentLap == 3 and #rows('Dan') == 1,
    'Put in still finds the record they left (got lap ' .. tostring(driver(6).currentLap) .. ')')
  lap(6) go(0.5)
  laps(1, 1, 2, 3, 6)
  over()
  check(order() == 'P1 Alice, P2 Bob, P3 Cara, P4 Dan', 'and they finish on it (got ' .. order() .. ')')
  check(league[#league].rows[4].car == 'Wagon', 'in the car they came back in (got '
    .. tostring(league[#league].rows[4].car) .. ')')
end
-- Disqualified on the old connection: still disqualified.
newRace()
do
  laps(1, 1, 2, 3, 4)
  RM_onSteward(0, '{"pid":4,"action":"dq","reason":"Contact"}')
  arrives(6, 'Dan')
  leaves(4)
  clear()
  putIn(6)
  go(0.5)
  check(driver(6).status == 'dsq' and #rows('Dan') == 1 and said(0, 'is disqualified'),
    'Dan cannot be put in as somebody new (' .. tostring(driver(6).status) .. ')')
end
-- Off BeamMP's list, and the plugin never told.
newRace()
do
  laps(2, 1, 2, 3, 4)
  connected[4], cars[4] = nil, nil
  arrives(6, 'Dan')
  check(driver(6).status == 'dnf' and driver(6).currentLap == 3 and #rows('Dan') == 1,
    'Dan is out as if it had been, and has their laps (' .. tostring(driver(6).status) .. ')')
  check(assigned(6) == 'Dan', 'and their own cup entry (got ' .. tostring(assigned(6)) .. ')')
  lost = {}                               -- told of their own leaving: not at issue here
end

-- ---------------------------------------------------------------------------
-- 6. A leaving BeamMP never told the plugin of
-- ---------------------------------------------------------------------------
newRace()
do
  laps(2, 1, 2, 3, 4)
  RM_onLogin(4, '{"password":"phoenix"}')
  connects(4, 'Gil')
  clear()
  joins(4)
  check(row('Dan').status == 'dnf' and row('Dan').away and row('Dan').currentLap == 3, 'Dan is out, as if it had')
  check(driver(4).name == 'Gil' and driver(4).status == 'waiting', 'and Gil is not in his race')
  RM_onSetTotalLaps(4, '{"laps":7}')
  RM_onSetPaceLap(4, '{"enabled":true}')
  check(state.totalLaps == 3 and state.paceLap ~= true, 'nor has Dan\'s admin rights')
  laps(1, 1, 2, 3)
  over()
  check(order() == 'P1 Alice, P2 Bob, P3 Cara, DNF Dan', 'and the race does not wait for them (got ' .. order() .. ')')
end

-- ---------------------------------------------------------------------------
-- 7. Disqualified, and back on another id: still disqualified
-- ---------------------------------------------------------------------------
newRace()
do
  laps(1, 1, 2, 3, 4)
  RM_onSteward(0, '{"pid":4,"action":"dq","reason":"Contact"}')
  leaves(4)
  arrives(4, 'Gil')
  arrives(6, 'Dan')
  clear()
  putIn(6)
  check(driver(6).status == 'dsq' and said(0, 'is disqualified'), 'Dan cannot come back as a new driver')
  check(driver(4).status == 'waiting', 'and Gil is not disqualified')
  -- Gone as the race is ended, which gives everyone their car back.
  leaves(1)
  RM_onEndRace(0)
end

-- ---------------------------------------------------------------------------
-- 8. The next grid, with somebody still loading on the id
-- ---------------------------------------------------------------------------
newRace()
do
  laps(3, 1, 2, 3, 4)
  over()
  leaves(4)
  connects(4, 'Gil')
  clear()
  RM_onGenerateGrid(0)
  check(#rows('Dan') == 0, 'the last race\'s Dan is off the board')
  local gridded = 0
  for _, d in ipairs(state.drivers) do if d.status == 'gridded' then gridded = gridded + 1 end end
  check(gridded == 3, 'three cars on the grid (got ' .. gridded .. ')')
  joins(4)
  check(driver(4).name == 'Gil' and driver(4).status == 'waiting', 'Gil is not one of them')
  RM_onEndRace(0)
  -- Between two sessions there is nothing of a driver to keep.
  connects(3, 'Hal')
  joins(3)
  check(driver(3).name == 'Hal' and #rows('Cara') == 0, 'Cara, never reported gone, is simply off the board')
end

-- ---------------------------------------------------------------------------
-- 9. Qualifying: the time stays with the driver
-- ---------------------------------------------------------------------------
idle()
do
  RM_onSetQualiLimits(0, '{"laps":0,"seconds":0}')
  RM_onSetGridMode(0, '{"mode":"quali"}')
  RM_onStartQualifying(0)
  RM_onStartCountdown(0)
  for _ = 1, 4 do RM_CountdownTick() end
  check(state.phase == 'qualifying', 'qualifying is running (it is ' .. state.phase .. ')')
  laps(1, 1, 2, 3, 4)                     -- the out lap, where there is one
  lap(1, 61) lap(2, 62) lap(3, 63) lap(4, 50) go(0.5)
  leaves(4)
  arrives(4, 'Gil')
  check(driver(4).qualiBest == nil and (driver(4).qualiLaps or 0) == 0, 'Gil has set no time (got '
    .. tostring(driver(4).qualiBest) .. ')')
  check(row('Dan').qualiBest == 50, 'Dan\'s stands')
  arrives(6, 'Dan')
  check(driver(6).qualiBest == 50 and #rows('Dan') == 1, 'and is theirs on the id they come back on')
  RM_onEndRace(0)
  go(8)
  RM_onGenerateGrid(0)
  check(driver(6).gridPos == 1, 'they start from pole (got ' .. tostring(driver(6).gridPos) .. ')')
  check(driver(4).gridPos == 5, 'and Gil from the back (got ' .. tostring(driver(4).gridPos) .. ')')
  RM_onEndRace(0)
end

-- ---------------------------------------------------------------------------
-- 10. Heats: the heat, and the transfer taken out of it
-- ---------------------------------------------------------------------------
idle()
do
  RM_onSetHeats(0, '{"count":2,"transfer":1}')
  RM_onSetHeatDraw(0, '{"mode":"quali"}')
  RM_onDrawHeats(0)
  check(driver(1).heat == 1 and driver(2).heat == 2 and driver(3).heat == 2 and driver(4).heat == 1,
    'Alice and Dan are in heat 1')
  leaves(4)
  arrives(5, 'Dan')
  check(driver(5).heat == 1, 'Dan, back on another id before it, is still in it')
  green()
  laps(1, 5, 1)
  leaves(5)
  arrives(6, 'Dan')
  putIn(6)
  lap(6) go(0.5)                          -- the line
  laps(2, 6, 1)
  over()
  check(driver(6).transferred == true and row('Alice').transferred ~= true, 'and wins it, on a third, and transfers')
  -- Heat 2's grid takes every absent driver off the board. Alice's id is given
  -- out before it, Dan's after it.
  leaves(1) leaves(6)
  arrives(1, 'Hal')
  check(driver(1).transferred == nil and driver(1).heat == nil and driver(1).heatPos == nil, 'Hal has none of Alice\'s heat')
  check(kept('Alice') == 1 and kept('Dan') == 1, 'and theirs are kept once each (' .. kept('Alice') .. ', '
    .. kept('Dan') .. ')')
  RM_onSetHeatCurrent(0, '{"heat":2}')
  green()
  check(driver(1).status == 'waiting' and #rows('Alice') == 0 and #rows('Dan') == 0, 'nor a place in heat 2')
  arrives(6, 'Gil')
  check(driver(6).transferred == nil and driver(6).heat == nil, 'Gil does not transfer')
  laps(3, 2, 3)
  over()
  arrives(7, 'Dan')
  arrives(8, 'Alice')
  check(driver(7).heat == 1 and driver(7).heatPos == 1 and driver(7).transferred == true,
    'Dan, back again, still transfers (heat ' .. tostring(driver(7).heat) .. ', P' .. tostring(driver(7).heatPos)
      .. ', ' .. tostring(driver(7).transferred) .. ')')
  check(driver(8).heat == 1 and driver(8).heatPos == 2 and not driver(8).transferred, 'and Alice still does not')
  RM_onSetHeatCurrent(0, '{"heat":0}')
  RM_onSetGridMode(0, '{"mode":"heats"}')
  RM_onGenerateGrid(0)
  check(driver(7).gridPos == 1 and driver(2).gridPos == 2, 'Dan has the front row of the feature with Bob (got P'
    .. tostring(driver(7).gridPos) .. ' and P' .. tostring(driver(2).gridPos) .. ')')
  RM_onEndRace(0)
  -- A new draw is a new start: nobody away still has a place in the old one.
  go(8)
  leaves(7)
  RM_onDrawHeats(0)
  arrives(9, 'Dan')
  check(driver(9).heat == nil and driver(9).transferred == nil, 'a redraw forgets the heats of drivers who are away')
  -- As does a reset, whoever has their id by then.
  RM_onDrawHeats(0)
  leaves(9)
  arrives(9, 'Ivy')
  RM_onResetLeaderboard(0)
  leaves(9)
  RM_onSetHeats(0, '{"count":2,"transfer":1}')
  arrives(9, 'Dan')
  check(driver(9).heat == nil, 'and so does a reset (got heat ' .. tostring(driver(9).heat) .. ')')
  -- And no heats at all.
  RM_onDrawHeats(0)
  check(driver(9).heat ~= nil, 'Dan is drawn again')
  leaves(9)
  RM_onSetHeats(0, '{"count":0,"transfer":0}')
  RM_onSetGridMode(0, '{"mode":"quali"}')
  arrives(4, 'Dan')
  check(driver(4).heat == nil, 'and in none once there are none (got heat ' .. tostring(driver(4).heat) .. ')')
end

-- ---------------------------------------------------------------------------
-- 11. After the flag: the board, a late ruling, a report
-- ---------------------------------------------------------------------------
newRace()
do
  RM_onSetReviewRule(0, '{"key":"reviewMinutes","value":10}')
  RM_onSetReviewRule(0, '{"key":"driverReports","value":true}')
  laps(3, 1, 2, 3, 4)
  over()
  leaves(4)
  connects(4, 'Gil')
  clear()
  RM_onReport(4, '{"pid":1}')
  check(not said(0, 'reports Alice'), 'nothing is reported in Dan\'s name once they have gone')
  joins(4)
  check(row('Dan').status == 'finished' and #rows('Dan') == 1, 'Dan\'s finish is still on the board')
  local function inField(name)
    for _, d in ipairs(state.review.field) do if d.name == name then return d.id end end
  end
  clear()
  RM_onReport(4, '{"pid":1}')
  check(last('RM_Notice', 4) and last('RM_Notice', 4).msg:find('NOT REPORTED', 1, true),
    'Gil was not in the race, so cannot report anyone in it')
  now = now + 60
  RM_onReport(1, '{"pid":' .. inField('Dan') .. ',"note":"cut me off"}')
  check(said(0, 'Alice reports Dan'), 'Alice reports Dan')
  local e, strip = last('RM_Review', 0).list[1], nil
  for _, d in ipairs(last('RM_Review', 0).drivers) do if d.name == 'Dan' then strip = d.pid end end
  check(e.name == 'Dan' and e.pid == strip, 'and Rule on picks out Dan')
  check(e.at == row('Dan').id, 'and Watch is not on Gil')
  clear()
  RM_onSteward(0, '{"pid":' .. e.pid .. ',"action":"dq","report":1}')
  check(said(-1, 'After the race: Dan disqualified'), 'they are disqualified')
  check(order() == 'P1 Alice, P2 Bob, P3 Cara, DSQ Dan', 'in the results (got ' .. order() .. ')')
  check(row('Dan').status == 'dsq', 'and on the board (' .. tostring(row('Dan').status) .. ')')
  check(driver(4).status == 'waiting' and not last('RM_Notice', 4) and not said(4, 'disqualified'),
    'Gil has no part in it')
  arrives(6, 'Dan')
  check(driver(6).status == 'dsq' and #rows('Dan') == 1, 'Dan is back, and still disqualified')
  check(last('RM_Review', 0).list[1].at == 6, 'and Watch is on the car they have now')
  RM_onReviewOp(0, '{"op":"undo","n":' .. last('RM_Review', 0).rulings[1].n .. '}')
  check(driver(6).status == 'finished', 'the ruling withdrawn, they have their finish back')
  check(inField('Dan') == 6, 'and are in the field under the id they have now')
  RM_onReport(6, '{"pid":3}')
  check(said(0, 'Dan reports Cara'), 'and can report a driver, having been in the race')
  -- Alice, who reported them, has gone when it is ruled on: nobody is told for them.
  now = now + 60
  RM_onReport(1, '{"pid":3}')
  leaves(1)
  local n = last('RM_Review', 0).list[1].n
  clear()
  RM_onSteward(0, '{"pid":3,"action":"time","seconds":5,"report":' .. n .. '}')
  check(said(-1, 'After the race'), 'Cara is given a penalty')
end

-- ---------------------------------------------------------------------------
-- 12. During the race: the contacts list, and a report made before they left
-- ---------------------------------------------------------------------------
idle()
do
  RM_onSetHitRule(0, '{"key":"incidentList","value":true}')
  RM_onSetReviewRule(0, '{"key":"driverReports","value":true}')
  green()
  local function contact(a, b)
    local function one(pid, other, own, oth, zone, ozone)
      RM_onContact(pid, string.format('{"car":"%d-0","other":"%d-0","ago":0.500,"own":%.2f,"oth":%.2f,'
        .. '"zone":"%s","ozone":"%s","dmg":100}', pid, other, own, oth, zone, ozone))
    end
    one(a, b, 16, 0, 'front', 'rear')
    one(b, a, 0, 16, 'rear', 'front')
    go(2)
  end
  for pid = 1, 4 do RM_onProgress(pid, '{"lap":1,"cp":0,"dist":' .. (100 + pid * 20) .. '.0}') end
  go(3)
  contact(4, 1)
  RM_onReport(1, '{"pid":4,"note":"hit me"}')
  check(#last('RM_Incidents', 0).list == 1 and last('RM_Review', 0).list[1].contact, 'a contact, and a report that has it')
  leaves(4)
  arrives(4, 'Gil')
  -- Unasked: race control's lists are not theirs to refresh.
  local dan, c, e = row('Dan'), last('RM_Incidents', 0).list[1], last('RM_Review', 0).list[1]
  check(c.nameA == 'Dan' and c.a == dan.id and c.by == dan.id and c.b == 1,
    'the contacts list still points at Dan (' .. tostring(c.a) .. ', they are ' .. tostring(dan.id) .. ')')
  check(e.name == 'Dan' and e.pid == dan.id, 'and so does the report')
  now = now + 60
  RM_onReport(1, '{"pid":' .. dan.id .. ',"note":"again"}')
  check(last('RM_Review', 0).list[1].contact, 'a report made now finds their contact')
  arrives(6, 'Dan')
  check(last('RM_Incidents', 0).list[1].a == 6 and last('RM_Review', 0).list[1].pid == 6, 'both follow them back')
  laps(3, 1, 2, 3)
  over()
  RM_onRequestState(0)
  local there = false
  for _, d in ipairs(last('RM_Review', 0).drivers) do
    there = there or (d.name == 'Dan' and d.pid == last('RM_Review', 0).list[1].pid)
  end
  check(there, 'and race control can rule on them from it after the race')
  -- Sent from a panel that has not heard they have gone.
  leaves(6)
  arrives(6, 'Hal')
  now = now + 60
  RM_onReport(1, '{"pid":6,"note":"that contact"}')
  check(last('RM_Review', 0).list[1].name == 'Dan' and last('RM_Review', 0).list[1].contact,
    'and a report after it, by the id they had, is on Dan and has the contact')
  idle()
  RM_onSetHitRule(0, '{"key":"incidentList","value":false}')
  RM_onSetReviewRule(0, '{"key":"reviewMinutes","value":0}')
  RM_onSetReviewRule(0, '{"key":"driverReports","value":false}')
end

-- ---------------------------------------------------------------------------
-- 13. A derby: the name and the points of the one who drove it
-- ---------------------------------------------------------------------------
idle()
do
  RM_onSetAlias(0, '{"target":4,"alias":"Dan Dare"}')
  local was = cupRow('Dan Dare').derbyRounds or 0
  RM_onDerbySaveLayout(0, '{"name":"Bowl"}')
  RM_onDerbyFormUp(0)
  RM_onDerbyStart(0)
  for _ = 1, 3 do RM_DerbyCountdownTick() end
  check(derby.derbyPhase == 'running', 'the derby is running (it is ' .. tostring(derby.derbyPhase) .. ')')
  go(2)
  RM_onDerbyDemolished(4)
  leaves(4)
  arrives(4, 'Gil')
  RM_onSetAlias(0, '{"target":4,"alias":"Gilly"}')
  RM_onDerbyDemolished(3)
  leaves(3)
  arrives(3, 'Hal')
  RM_onSetAlias(0, '{"target":3,"alias":"Halley"}')
  RM_onDerbyDemolished(2)
  for _ = 1, 20 do RM_DerbyTick() end
  if derby.derbyPhase == 'running' then RM_onDerbyEnd(0) end
  local dan = row('Dan', derby.players)
  check(dan.alias == 'Dan Dare', 'the derby\'s Dan keeps their own name (got ' .. tostring(dan.alias) .. ')')
  check((cupRow('Dan Dare').derbyRounds or 0) == was + 1, 'and their cup points')
  check((cupRow('Gilly').derbyRounds or 0) == 0, 'which are not Gil\'s')
  local r = league[#league]
  local named = r and r.rows[4] and r.rows[4].driver or {}
  check(named.name == 'Dan Dare' and named.beammp_id == ACCOUNTS.Dan, 'the League Manager is sent them too (got '
    .. tostring(named.name) .. ')')
  local text = resultsText()
  check(text:find('Cara', 1, true) and not text:find('Halley', 1, true),
    'and Cara, who had no display name, is not listed under Hal\'s')
end

-- ---------------------------------------------------------------------------
-- 14. A drag tournament: an entrant who has left still scores, and so does
--     everyone else
-- ---------------------------------------------------------------------------
idle()
do
  RM_onSaveLayout(0, '{"name":"Strip","width":20,"pointToPoint":true,"confirmDrop":true,'
    .. '"checkpoints":[{"x":400,"y":0,"z":0,"hx":0,"hy":1},{"x":800,"y":0,"z":0,"hx":0,"hy":1}],'
    .. '"startPositions":[{"x":0,"y":4,"z":0,"hx":0,"hy":1},{"x":0,"y":8,"z":0,"hx":0,"hy":1}]}')
  RM_onLoadLayout(0, '{"name":"Strip"}')
  RM_onDragSetConfig(0, '{"format":"single","lanes":2,"advance":1,"seed":"order","tree":"pro","holdResult":0,"timeout":30}')
  RM_onCupSetScoring(0, '{"bonus":{"dragWin":3,"dragLowET":2}}')
  RM_onDragBuild(0, '')
  local round, seeds = cup.round, {}
  for _, e in ipairs(drag.entrants) do
    for pid, name in pairs(connected) do if name == e.name then seeds[e.seed] = pid end end
  end
  -- The lower seed wins every pass.
  local function pass()
    RM_onDragStage(0)
    local lanes = {}
    for i, l in ipairs(drag.current.lanes) do lanes[i] = l.seed end
    RM_onDragRun(0)
    for _ = 1, 24 do if drag.dragPhase == 'tree' then RM_DragTick() end end
    for _, seed in ipairs(lanes) do
      if seeds[seed] and connected[seeds[seed]] then
        RM_onDragResult(seeds[seed], string.format('{"rt":0.1000,"et":%.4f,"speed":130.00}', 10 + seed / 10))
      end
    end
    for _ = 1, 200 do if drag.dragPhase == 'running' or drag.dragPhase == 'result' then RM_DragTick() end end
  end
  check(#drag.entrants == 4, 'four in the ladder (got ' .. #drag.entrants .. ')')
  pass() pass()
  leaves(4)                               -- out in the first round
  arrives(4, 'Gil')
  pass()
  check(drag.dragPhase == 'complete' and drag.champion == 'Alice', 'the final is run (' .. tostring(drag.dragPhase) .. ')')
  check(cup.round == round + 1, 'and the cup has the round (it is on ' .. cup.round .. ', was on ' .. round .. ')')
  check((cupRow('Dan Dare').dragRounds or 0) == 1, 'with Dan in it, who had left')
  check((cupRow('Alice').dragRounds or 0) == 1 and (cupRow('Alice').dragWins or 0) == 1, 'and Alice, who won')
  check((cupRow('Gil').dragRounds or 0) == 0 and (cupRow('Gilly').dragRounds or 0) == 0, 'and not Gil')
  check(cupRow('Alice').dragBonusPts == 5, 'the win and low ET are Alice\'s (got '
    .. tostring(cupRow('Alice').dragBonusPts) .. ')')

  -- The winner may be the one who leaves, before the last pass is over.
  RM_onDragClear(0)
  goHome()
  round = cup.round
  RM_onDragBuild(0, '')
  pass() pass()
  leaves(4)
  RM_onDragStage(0)
  RM_onDragRun(0)
  for _ = 1, 24 do if drag.dragPhase == 'tree' then RM_DragTick() end end
  RM_onDragResult(1, '{"rt":0.1000,"et":10.0000,"speed":130.00}')
  leaves(1)
  RM_onDragResult(2, '{"rt":0.1000,"et":11.0000,"speed":130.00}')
  for _ = 1, 200 do if drag.dragPhase == 'running' or drag.dragPhase == 'result' then RM_DragTick() end end
  check(drag.dragPhase == 'complete' and drag.champion == 'Alice', 'Alice wins, and has gone (' .. tostring(drag.champion) .. ')')
  check(cup.round == round + 1 and cupRow('Alice').dragWins == 2, 'the win is theirs all the same (they have '
    .. tostring(cupRow('Alice').dragWins) .. ')')
  check((cupRow('Dan Dare').dragWins or 0) == 0, 'and not Dan\'s, who has gone too')
  check(cupRow('Alice').dragBonusPts == 10, 'with both bonuses (got ' .. tostring(cupRow('Alice').dragBonusPts) .. ')')
  RM_onDragClear(0)
end

-- ---------------------------------------------------------------------------
-- 15. A caution: who passed whom, and who has the free pass
-- ---------------------------------------------------------------------------
idle()
do
  local function at(pid, on, cp, dist)
    RM_onProgress(pid, string.format('{"lap":%d,"cp":%d,"dist":%.1f}', on, cp, dist))
  end
  RM_onLoadLayout(0, '{"name":"Square"}')
  RM_onSetTotalLaps(0, '{"laps":20}')
  RM_onSetCautionMode(0, '{"mode":"call"}')
  green()
  at(1, 1, 2, 50) at(2, 1, 1, 50) at(3, 1, 1, 80) at(4, 1, 0, 50)
  go(0.5)
  RM_onCaution(0)
  at(3, 1, 2, 90)
  go(2)
  check(driver(3).ucPassed == 'Bob' and state.cautionPasses[1].passerId == 3 and state.cautionPasses[1].passedId == 2,
    'Cara passes Bob under the caution')
  leaves(2)
  arrives(2, 'Gil')
  check(state.cautionPasses[1].passedId == row('Bob').id and row('Bob').id ~= 2, 'and it stays Bob, whoever has their id')
  -- Gil in the race, on the same lap, and placed ahead of Cara. The first
  -- crossing starts their lap, the second takes their place on the board.
  putIn(2)
  lap(2) lap(1) lap(3) lap(4) lap(2)
  at(1, 2, 2, 50) at(3, 2, 1, 50)
  go(1)
  RM_onSteward(0, '{"pid":2,"action":"place","pos":2}')
  go(1)
  check(driver(2).position == 2 and driver(3).position == 3, 'Gil is placed ahead of Cara (P'
    .. tostring(driver(2).position) .. ', P' .. tostring(driver(3).position) .. ')')
  check(#state.cautionPasses == 2 and state.cautionPasses[2].passerId == 3 and state.cautionPasses[2].passedId == 2,
    'whose place Cara, ahead on the road, owes them as well as Bob\'s (' .. #state.cautionPasses .. ' listed)')
  leaves(3)
  arrives(3, 'Hal')
  check(state.cautionPasses[1].passerId == row('Cara').id and row('Cara').id ~= 3, 'nor is Hal the one who took it')
  RM_onSetFlag(0, '{"flag":"green"}')

  RM_onSetLuckyDog(0, '{"enabled":true}')
  laps(2, 1, 2)
  go(1)
  RM_onCaution(0)
  check(state.cautionLucky == 4, 'Dan, laps down, has the free pass (got ' .. tostring(state.cautionLucky) .. ')')
  leaves(4)
  arrives(4, 'Ivy')
  check(state.cautionLucky == row('Dan').id and row('Dan').id ~= 4, 'and Ivy has not')
  RM_onSetFlag(0, '{"flag":"green"}')
  RM_onSetLuckyDog(0, '{"enabled":false}')
  RM_onEndRace(0)
  go(8)
  RM_onSetTotalLaps(0, '{"laps":3}')
end

-- ---------------------------------------------------------------------------
-- 16. A guest, back under another name
-- ---------------------------------------------------------------------------
idle()
leaves(4)
arrives(4, 'guest111')
names(4, 'Speedy')
do
  green()
  laps(2, 1, 2, 3, 4)
  check(not names(3, 'Speedy') and driver(3).alias ~= 'Speedy', 'a name is one driver\'s while they are here')
  leaves(4)
  check(cup.connected[#cup.connected].pid == 4 and cup.connected[#cup.connected].away, 'the lists know they have left')
  check(assigned(4) == 'Speedy', 'and who they score for')
  leaves(3)
  check(cup.connected[#cup.connected - 1].away and assigned(3) == 'Cara', 'by their account, with no display name')
  arrives(3, 'Cara')
  putIn(3) lap(3) go(0.5)
  check(driver(3).status == 'racing' and assigned(3) == 'Cara', 'Cara is back in')
  arrives(4, 'guest222')
  check(driver(4).status == 'waiting' and row('guest111').status == 'dnf' and row('guest111').alias == 'Speedy',
    'nobody knows who this guest is')
  check(cupRow('Speedy').name == nil and assigned(4) == nil, 'nor which driver they are')
  clear()
  check(names(4, 'speedy'), 'race control can give them the name they had (' .. last('RM_AliasResult', 0).message .. ')')
  check(driver(4).name == 'guest222' and driver(4).status == 'dnf' and driver(4).currentLap == 3
    and not driver(4).away and driver(4).bystander, 'and with it their race: out, on lap 3')
  check(#rows('guest111') == 0, 'on one row')
  check(said(0, 'speedy is back (out on lap 3)'), 'which race control is told')
  check(assigned(4) == 'speedy', 'and they are the saved driver again')
  putIn(4)
  check(driver(4).status == 'racing' and driver(4).currentLap == 3, 'Put in goes on from there')

  -- Out again, and back on another id: assigned this time, not named.
  leaves(4)
  arrives(6, 'guest333')
  local list = {}
  for _, c in ipairs(cup.connected) do list[c.pid] = c end
  check(list[4].away and not list[6].away and saved('speedy').boundPid == nil, 'the lists know who has left')
  clear()
  RM_onCupBindDriver(0, '{"pid":6,"entryId":' .. saved('speedy').id .. '}')
  check(last('RM_AliasResult', 0).success and driver(6).status == 'dnf' and driver(6).currentLap == 3
    and #rows('guest222') == 0, 'assigning them their saved driver does the same')
  putIn(6)
  lap(6) go(0.5)
  laps(1, 1, 2, 3, 6)
  over()
  check(order() == 'P1 Alice, P2 Bob, P3 Cara, P4 speedy', 'so they finish the race they started (got ' .. order() .. ')')
  check(cupRow('speedy').raceRounds == 1, 'and score in it once')

  -- After the flag: the finish is theirs, and so is a ruling on it.
  leaves(6)
  arrives(6, 'guest444')
  RM_onSetSpectating(6, '{"spectating":true}')
  names(6, 'speedy')
  check(driver(6).status == 'finished' and #rows('guest333') == 0, 'named after the race, they have their finish')
  check(driver(6).spectating, 'and still sit the next one out, as they chose to')
  RM_onSteward(0, '{"pid":' .. 6 .. ',"action":"dq"}')
  check(driver(6).status == 'dsq' and order():find('DSQ speedy', 1, true), 'and a late ruling reaches them (got '
    .. order() .. ')')
  RM_onSetSpectating(6, '{"spectating":false}')
end

-- Put in as somebody new before they were named: they keep the race they are in.
newRace()
do
  leaves(4)
  arrives(4, 'guest555')
  RM_onEndRace(0) go(8)
  names(4, 'Rapid')
  green()
  laps(2, 1, 2, 3, 4)
  leaves(4)
  names(4, 'Rapid')                       -- again, on the row they left
  arrives(6, 'guest666')
  putIn(6)
  check(names(6, 'Rapid'), 'in the race already, they can still have the name')
  check(driver(6).status == 'racing' and driver(6).currentLap == 1 and row('guest555').alias == nil
    and row('guest555').status == 'dnf', 'and it is no longer on the one who left')
  lap(6) go(0.5)
  laps(1, 1, 2, 3)
  laps(3, 6)
  over()
  local pts = cupRow('Rapid')
  check(pts.raceRounds == 1 and cupRow('guest555').raceRounds == 1, 'each result scores for its own (Rapid has '
    .. tostring(pts.raceRounds) .. ')')

  -- Named only after they had gone, and then back: still assigned.
  newRace()
  leaves(4)
  RM_onEndRace(0) go(8)
  arrives(4, 'guest777')
  green()
  laps(2, 1, 2, 3, 4)
  leaves(4)
  names(4, 'Late')
  check(row('guest777').alias == 'Late' and assigned(4) == 'Late', 'a driver can be named after they have gone')
  arrives(6, 'guest888')
  RM_onCupBindDriver(0, '{"pid":6,"entryId":' .. saved('Late').id .. '}')
  check(last('RM_AliasResult', 0).success and driver(6).status == 'dnf' and driver(6).currentLap == 3,
    'and hold their saved driver against nobody (' .. last('RM_AliasResult', 0).message .. ')')
  -- And one who takes their id is not taken for them.
  leaves(6)
  names(6, 'Later')
  arrives(6, 'guest900')
  check(assigned(6) == nil and driver(6).alias == nil, 'whoever gets the id gets neither (' .. tostring(assigned(6)) .. ')')
end

-- A name that is also the BeamMP name of somebody here; and an admin's Add.
idle()
do
  leaves(4)
  arrives(5, 'guest910')
  names(5, 'Gil')
  green()
  laps(1, 1, 2, 3, 5)
  arrives(6, 'Gil')
  leaves(5)
  arrives(7, 'guest920')
  check(not names(7, 'Gil') and driver(7).status == 'waiting', 'Gil is here, so nobody else is named Gil')
  leaves(7)
  connects(7, 'guest930')
  RM_onPlayerJoin(7)                      -- no car
  RM_onSetAdminEntry(0, '{"pid":7,"on":true}')
  leaves(6)
  check(names(7, 'gil') and driver(7).status == 'dnf', 'gone, they can be')
  RM_onEndRace(0) go(8)
  RM_onGenerateGrid(0)
  check(driver(7).gridPos ~= nil, 'and the Add they were given since stands: on the grid without a car')
end

-- Somebody logged in gets theirs back by themselves: their name is not given out.
newRace()
do
  laps(1, 1, 2, 3, 4)
  leaves(4)
  arrives(4, 'guest999')
  check(not names(4, 'Dan Dare') and driver(4).alias == nil and driver(4).status == 'waiting',
    'a logged-in driver who has gone keeps their name')
  arrives(6, 'Dan')
  check(driver(6).alias == 'Dan Dare' and driver(6).status == 'dnf', 'and has it when they are back')
end

check(kept() == 0, 'with no heats, nothing is kept of drivers who have gone (' .. kept() .. ')')

-- Their heat too, which the next grid took off the board.
idle()
do
  leaves(4)
  arrives(4, 'guest121')
  names(4, 'Speedy')
  RM_onSetHeats(0, '{"count":2,"transfer":1}')
  RM_onDrawHeats(0)
  green()
  laps(3, 4, 1)
  over()
  check(driver(4).heatPos == 1 and driver(4).transferred, 'Speedy wins heat 1')
  leaves(4)
  RM_onSetHeatCurrent(0, '{"heat":2}')
  green()
  laps(3, 2, 3)
  over()
  arrives(4, 'guest232')
  check(driver(4).heat == nil, 'the guest who is back is in no heat')
  names(4, 'SPEEDY')
  check(driver(4).heat == 1 and driver(4).transferred == true, 'until named: heat 1, and through to the feature')
  RM_onSetHeats(0, '{"count":0,"transfer":0}')
end

-- ---------------------------------------------------------------------------
-- Throughout
-- ---------------------------------------------------------------------------
check(#lost == 0, 'nothing was sent to an id nobody has (' .. #lost .. ', the first: ' .. tostring(lost[1]) .. ')')

realPrint(string.format('leaver_test: %d checks, %d failures', checks, fails))
os.exit(fails == 0 and 0 or 1)
