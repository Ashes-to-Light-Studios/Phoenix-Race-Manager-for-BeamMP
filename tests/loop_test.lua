-- Headless test for THE EVENT LOOP (server/RaceManager/loop.lua and its hooks in
-- main.lua), on a clock that runs the plugin's own timers.
--
--   * A loop of a race and a derby runs with no admin: practice, qualifying, grid,
--     race, derby, one cup, then the points are reset and it starts over, goes on
--     to another loop, or stops.
--   * Nobody is in it until they join; they may join and leave at any time, and
--     whoever is not ready in time is put out again.
--   * Nothing holds it up for ever: too few drivers, nobody ready, nobody moving, a
--     derby nobody wins, a track that was deleted.
--   * An event's rules are its own, and the server's come back after it.
--   * A restart goes on from the event it was on, and so does Resume. One whose
--     results are in is never run and scored again.
--
-- Run from the repo root: lua5.3 tests/loop_test.lua

local check, done = dofile('tests/lib/check.lua')('loop_test')
local S = dofile('tests/lib/server.lua')({ [0] = 'Admin' })
local json = dofile('tests/lib/json.lua')

-- The plugin hands its own handlers what it encodes, so this one is real JSON.
local function encode(v)
  if type(v) == 'table' then
    local out = {}
    if #v > 0 then
      for i, x in ipairs(v) do out[i] = encode(x) end
      return '[' .. table.concat(out, ',') .. ']'
    end
    for k, x in pairs(v) do
      out[#out + 1] = string.format('%q:', tostring(k)) .. encode(x)
    end
    return '{' .. table.concat(out, ',') .. '}'
  end
  if type(v) == 'string' then return '"' .. v:gsub('\\', '\\\\'):gsub('"', '\\"') .. '"' end
  return tostring(v)
end
Util.JsonEncode = encode

local timers, cars, notes = {}, {}, {}
MP.CreateEventTimer = function (name, ms) timers[name] = { ms = ms, at = 0 } end
MP.CancelEventTimer = function (name) timers[name] = nil end
MP.GetPlayerVehicles = function (pid)
  return cars[pid] and { [0] = '{"jbm":"etk800"}' } or nil
end
local state, own, badTarget = {}, {}, nil
MP.TriggerClientEvent = function (target, event, raw)
  if target < -1 then badTarget = target end
  if event == 'RM_Update' then
    local t = json(raw)
    if target == -1 then state = t else own[target] = t end
  elseif event == 'RM_Notice' then
    local t = json(raw)
    notes[#notes + 1] = { to = target, text = t.msg .. ' / ' .. tostring(t.sub) }
  end
end
MP.SendChatMessage = function (to, msg)
  if to < -1 then badTarget = to end
  S.chat[#S.chat + 1] = { to = to, msg = msg }
end

-- `n` seconds of the server's life. `each` runs once a second.
local function secs(n, each)
  for i = 1, n * 10 do
    local due = {}
    for name, t in pairs(timers) do
      t.at = t.at + 100
      if t.at >= t.ms then t.at = 0; due[#due + 1] = name end
    end
    table.sort(due)
    for _, name in ipairs(due) do
      if timers[name] and rawget(_G, name) then _G[name]() end
    end
    if each and i % 10 == 0 and each() then return true end
  end
end
local function until_(test, most) return secs(most or 600, test) == true end

local function now() return state.loop end
local function at(stage, what)
  return function () return now() and now().stage == stage and (what == nil or now().what == what) end
end
local function row(pid)
  for _, d in ipairs(state.drivers or {}) do if d.id == pid then return d end end
end
local function said(text, to)
  for i = #notes, 1, -1 do
    if notes[i].text:find(text, 1, true) and (to == nil or notes[i].to == to) then return true end
  end
  for i = #S.chat, 1, -1 do
    if S.chat[i].msg:find(text, 1, true) then return true end
  end
  return false
end
local function hush() notes, S.chat = {}, {} end

local function connect(pid, name, car)
  S.connected[pid], cars[pid] = name, car ~= false or nil
  RM_onPlayerJoin(pid)
  RM_Derby_onPlayerJoin(pid)
end
local function leaveServer(pid)
  RM_onPlayerDisconnect(pid)
  RM_Derby_onPlayerDisconnect(pid)
  S.connected[pid], cars[pid] = nil, nil
end
local function join(pid) RM_onSetSpectating(pid, '{"spectating":false}') end
local function leave(pid) RM_onSetSpectating(pid, '{"spectating":true}') end
local function ready(...) for _, pid in ipairs({ ... }) do RM_onSetReady(pid, '{"ready":true}') end end
local function op(t, pid) RM_onLoop(pid or 0, encode(t)) end
local lapAt = {}
local function lap(pid) RM_onLap(pid, '{"lapTime":60.0}') end
-- The newest results file, as text.
local function results()
  for i = #S.chat, 1, -1 do
    local path = S.chat[i].msg:match('(Resources/.-%.txt)')
    local f = path and io.open(path, 'r')
    if f then
      local text = f:read('*a')
      f:close()
      return text
    end
  end
  return ''
end

-- ---------------------------------------------------------------------------
-- The module alone defines nothing global
-- ---------------------------------------------------------------------------
do
  local before = {}
  for k in pairs(_G) do before[k] = true end
  dofile('server/RaceManager/loop.lua')
  local added = {}
  for k in pairs(_G) do if not before[k] then added[#added + 1] = k end end
  check(#added == 0, 'loop.lua alone defines no globals (got ' .. table.concat(added, ', ') .. ')')
end

S.boot()
RM_onPlayerJoin(0)
RM_onLogin(0, '{"password":"phoenix"}')
RM_onSetResultsSave(0, '{"server":true}')
cars[0] = nil

local GATES = '[{"x":0,"y":100,"z":0,"hx":0,"hy":1},{"x":0,"y":200,"z":0,"hx":0,"hy":1}]'
local function track(name, extra)
  RM_onSaveLayout(0, '{"name":"' .. name .. '","width":20,"checkpoints":' .. GATES .. (extra or '') .. '}')
end
track('GP')
track('Club')
track('Strip', ',"pointToPoint":true,"drag":true')
track('Stage', ',"pointToPoint":true')
RM_onDerbySetBoundaryMode(0, '{"mode":"polygon"}')
RM_onDerbySaveLayout(0, '{"name":"Bowl","oobLimit":5,"demoLimit":10,"boundary":[{"x":0,"y":0,"z":0},{"x":90,"y":0,"z":0},{"x":90,"y":90,"z":0}]}')

for pid, name in pairs({ [1] = 'Alice', [2] = 'Bob', [3] = 'Cara', [4] = 'Dan' }) do connect(pid, name) end
RM_onSetTotalLaps(0, '{"laps":7}')
check(state.totalLaps == 7 and state.readyCheck == true, 'the server has rules of its own')
check(state.loop == nil and state.entrants == 4, 'no loop: everyone in a car is in the field')

-- ---------------------------------------------------------------------------
-- 1. Saving a loop
-- ---------------------------------------------------------------------------
local NIGHT = { name = 'Friday Night', minDrivers = 2, gridTime = 60, breakTime = 20, after = 'again',
  events = {
    { kind = 'race', track = 'GP', before = 60, quali = 60, length = 'laps', laps = 4 },
    { kind = 'derby', track = 'Bowl', before = 40, lives = 1, limit = 120 },
  } }
op({ op = 'save', loop = NIGHT }, 1)
check(not S.data('loops.json'), 'a driver cannot save one')
op({ op = 'save', loop = { name = 'Empty', events = {} } })
op({ op = 'save', loop = { name = "Bob's", events = NIGHT.events } })
check(not S.data('loops.json'), 'nor one with no events, or a name a cup cannot have')
op({ op = 'save', loop = NIGHT })
local kept = S.data('loops.json')
check(kept and #kept.loops == 1 and kept.loops[1].map == 'gridmap_v2' and #kept.loops[1].events == 2,
  'an admin saves one, for this map')
check(own[0].loops and own[0].loops.list[1].name == 'Friday Night', 'and is sent it')
check(state.loops == nil and (own[1] or {}).loops == nil, 'the drivers are not')
op({ op = 'save', loop = { name = 'friday night', events = NIGHT.events } })
check(said('There is a loop called'), 'a new one cannot take a name in use')

-- ---------------------------------------------------------------------------
-- 2. Started: everyone is out, and it waits for drivers
-- ---------------------------------------------------------------------------
hush()
op({ op = 'start', name = 'Friday Night' }, 1)
check(now() == nil, 'a driver cannot start one')
op({ op = 'start', name = 'Friday Night' })
check(now() and now().n == 1 and now().of == 2 and now().stage == 'practice' and now().what == 'quali',
  'it starts with practice for its first event')
check(state.layoutName == 'GP' and state.phase == 'waiting', 'on that event\'s track')
check(state.entrants == 0 and row(1).spectating == true, 'and nobody is in it')
check(state.totalLaps == 4 and state.qualiTimeLimit == 60, 'under that event\'s length')
check(said('Press JOIN'), 'everyone is told how to get in')
check(own[1] and own[1].youSpectating == true, 'and each driver\'s own client that they are out')
local cup = S.data('cup.json')
check(cup.enabled == true and cup.name == 'Friday Night' and cup.round == 0, 'and a cup of its name is started')
secs(200)
check(now().stage == 'practice' and now().short == true and now().joined == 0, 'with nobody in, it waits')
join(1)
secs(60)
check(now().stage == 'practice' and now().joined == 1 and now().need == 2, 'and with too few')
join(2)
check(row(1).spectating ~= true and row(2).spectating ~= true and row(3).spectating == true,
  'the two who pressed Join are in, the others are not')
secs(5)
check(now().short ~= true and now().left <= 30 and now().left > 0, 'enough drivers: the last seconds run')

hush()
RM_onMapVoteStart(1, '{"map":"italy"}')
check(said('an event loop is running', 1), 'a driver cannot call a map vote over it')

-- ---------------------------------------------------------------------------
-- 3. Qualifying, joined while it runs
-- ---------------------------------------------------------------------------
check(until_(at('grid', 'quali'), 40), 'then the qualifying grid is called')
check(state.phase == 'grid' and row(1).status == 'called' and row(3).status == 'waiting', 'for those who joined')
join(3)
check(row(3).status == 'called', 'a driver who joins now is called too')
ready(1, 2, 3)
secs(5)
check(state.phase == 'grid', 'everyone is ready: the cars get a moment to land')
check(until_(function () return state.phase == 'qualifying' end, 20), 'then the lights, with no admin')
join(4)
check(row(4).status == 'qualifying' and row(4).joinOut == true, 'a driver who joins during qualifying is put in')
lap(1); lap(2); lap(3)
secs(30)
lap(2); lap(1)
check(until_(function () return now().what == 'quali' and now().stage == 'run' and state.finalLap end, 90),
  'qualifying ends on its clock')
for pid = 1, 4 do lap(pid) end
-- The late one was still on the way to the line: that was the start of their lap.
secs(5)
check(state.phase == 'qualifying', 'a driver who joined late gets the lap they started')
lap(4)
secs(8)
check(now().stage == 'break' and now().thenRace == true, 'its end leads to the race')

-- ---------------------------------------------------------------------------
-- 4. The race: not ready is out, a late join goes in, leaving is a retirement
-- ---------------------------------------------------------------------------
check(until_(at('grid', 'race'), 30) and row(4).status == 'called', 'the race grid is called')
ready(1, 2, 3)
hush()
check(until_(function () return state.phase == 'racing' end, 90), 'the race starts when the grid time runs out')
check(row(4).spectating == true and said('You were not ready', 4), 'the driver who was not ready is out, and told')
check(state.sessionKind == 'race' and state.totalLaps == 4, 'it is a race of the event\'s length')
secs(3)
hush()
MP.GetBotDriver = function () end
RM_onLobbyEntry(4, 'next')
check(own[4].youSpectating, 'queue does not enter an active race')
RM_onLobbyEntry(4, 'cancel')
RM_onLobbyEntry(4, 'now')
check(row(4).status == 'racing' and row(4).joinOut == true and said('You are in the race', 4),
  'joining early in a race puts the car in it')
secs(58)
lap(4)
for _ = 1, 2 do for pid = 1, 3 do lap(pid) end; secs(61) end
leave(3)
check(row(3).status == 'dnf' and row(3).spectating == true, 'leaving a race is a retirement, and out of the next')
leave(4)
hush()
join(4)
check(row(4).status == 'dnf' and said('You are in from the next session', 4), 'joining again does not undo it')
leave(4)
hush()
connect(5, 'Eve')
check(row(5).spectating == true and state.phase == 'racing', 'whoever connects is out of it as well')
RM_onLobbyEntry(5, 'now')
check(own[5].youSpectating, 'server rejects stale join after halfway')
RM_onLobbyEntry(5, 'next')
local function queued(pid)
  for _, d in ipairs(own[pid].drivers) do if d.id == pid then return d.queued end end
end
check(queued(5), 'late arrival queued')
RM_onLobbyEntry(5, 'cancel')
check(not queued(5), 'queue cancelled')
connect(6, 'Fan', false)
RM_onLobbyEntry(6, 'next')
check(not queued(6), 'no entry without a car')
cars[6] = true
RM_onLobbyEntry(6, 'next')
check(queued(6), 'new car can reserve a place')
join(5)
check(row(5).status == 'waiting' and row(5).spectating ~= true and said('You are in from the next session', 5),
  'joining past half way is for the next session')
check(row(5).bystander == true, 'and their car is still a ghost to this one')
for pid = 1, 2 do lap(pid) end
secs(61)
for pid = 1, 2 do lap(pid) end
check(until_(at('break'), 90) and state.phase == 'finished', 'the race ends and its results stand')
secs(1)
check(not row(6).spectating and not row(6).queued and not row(6).lobbyEntry, 'queue admitted and lobby buttons cleared')
leaveServer(6)
MP.GetBotDriver = nil
cup = S.data('cup.json')
check(cup.round == 1 and #cup.entries >= 3, 'scored as round 1 of the cup')
check(row(3).status == 'dnf', 'with the driver who left still in them')
check(results():find('QUALIFYING RESULTS', 1, true) and results():find('POLE POSITION', 1, true),
  'and its qualifying in the results file')

-- ---------------------------------------------------------------------------
-- 5. The derby
-- ---------------------------------------------------------------------------
check(until_(function () return now().n == 2 end, 40), 'then the next event')
check(now().kind == 'derby' and now().stage == 'practice' and state.phase == 'waiting', 'a derby, waited for')
check(state.layoutName == '', 'with the race track gone')
check(state.totalLaps == 7, 'and the race\'s length gone from the rules')
check(until_(at('grid', 'derby'), 60), 'it forms up')
RM_onDerbyReady(1, '{"ready":true}'); RM_onDerbyReady(2, '{"ready":true}')
check(until_(at('run', 'derby'), 90), 'and starts without whoever is not ready')
check(row(5).spectating == true, 'who is out')
hush()
leave(1)
check(row(1).spectating ~= true and said('once you are out of the derby', 1), 'nobody leaves a derby they are still in')
secs(5)
RM_onDerbyDemolished(2, '')
hush()
check(until_(at('break', 'derby'), 30), 'the last car standing ends it')
secs(1)
cup = S.data('cup.json')
check(cup.round == 2, 'scored in the same cup')
check(said('CUP WINNER') or said('wins it on'), 'and with the last event over, the cup has a winner')

-- ---------------------------------------------------------------------------
-- 6. Over again, with the points reset
-- ---------------------------------------------------------------------------
check(until_(function () return now().n == 1 end, 40), 'then it starts over')
cup = S.data('cup.json')
check(cup.enabled == true and cup.round == 0 and #cup.entries == 0, 'on a cup with no points')
check(state.layoutName == 'GP' and row(1).spectating ~= true and row(2).spectating ~= true, 'the drivers in it still are')
local names = {}
for line in io.popen(package.config:sub(1, 1) == '\\'
    and 'dir /b "Resources\\Server\\PhoenixRM Server\\Data\\cups"' or 'ls "' .. S.DATA .. '/cups"'):lines() do
  names[#names + 1] = line
end
check(#names == 1 and names[1]:find('Friday', 1, true) ~= nil, 'and the old standings are kept')

-- ---------------------------------------------------------------------------
-- 7. Skip, stop, resume; the server's rules come back
-- ---------------------------------------------------------------------------
op({ op = 'skip' })
check(now().stage == 'grid', 'Skip goes to the next step')
op({ op = 'skip' })
check(until_(function () return state.phase == 'qualifying' end, 30), 'and from the grid to the start, with everyone placed')
op({ op = 'skip' })
check(now().stage == 'break', 'and ends a session')
op({ op = 'stop' })
check(now() == nil and state.totalLaps == 7 and state.qualiTimeLimit == 0, 'stopped, the server\'s own rules are back')
check(row(3).spectating ~= true and row(5).spectating ~= true, 'and so is everyone it put out')
check(own[3].youSpectating == false, 'and their own client knows')
check(timers.RM_LoopTick == nil, 'and nothing ticks')
check(own[0].loops.last and own[0].loops.last.index == 1, 'it can be resumed')
op({ op = 'resume' })
check(now() and now().n == 1 and row(1).spectating == true, 'resumed, on the event it was on')

-- Stopped during a session: the rules wait for its end.
join(1); join(2)
op({ op = 'skip' }); ready(1, 2)
check(until_(function () return state.phase == 'qualifying' end, 60), 'qualifying again')
op({ op = 'stop' })
check(state.phase == 'qualifying' and state.qualiTimeLimit == 60, 'stopping leaves the session alone')
RM_onEndRace(0)
secs(2)
check(state.qualiTimeLimit == 0 and timers.RM_LoopTick == nil, 'and its rules, until it is over')

-- ---------------------------------------------------------------------------
-- 7b. An event whose results are in is not run again
-- ---------------------------------------------------------------------------
do
  local function rounds() return S.data('cup.json').round end
  local function resumeAt() return own[0].loops.last and own[0].loops.last.index end
  local function toRace()
    check(until_(at('grid', 'race'), 60), 'the grid of event ' .. tostring(now() and now().n))
    ready(1)
    check(until_(function () return state.phase == 'racing' end, 40), 'and its race')
    secs(61)
  end
  local function restart()
    timers = {}
    for _, name in ipairs({ 'loop', 'rules', 'practice', 'cup', 'derby' }) do package.loaded[name] = nil end
    S.boot()
    for pid in pairs(S.connected) do RM_onPlayerJoin(pid) end
    RM_onLogin(0, '{"password":"phoenix"}')
  end
  local pair = { name = 'Pair', minDrivers = 1, gridTime = 15, breakTime = 20, after = 'again',
    events = { { kind = 'race', track = 'GP', before = 0, quali = 0, length = 'laps', laps = 1 },
               { kind = 'race', track = 'Club', before = 0, quali = 0, length = 'laps', laps = 1 } } }
  op({ op = 'save', loop = pair })
  op({ op = 'start', name = 'Pair' })
  join(1)
  check(until_(at('grid', 'race'), 60), 'a loop of two races')
  hush()
  ready(1)
  check(said('Everyone is ready (1/1). The event loop starts it.') and not said('Start when you like'),
    'admins are not told to start what the loop starts')
  check(until_(function () return state.phase == 'racing' end, 40), 'which it does')
  secs(61); lap(1)
  check(until_(at('break'), 20) and rounds() == 1, 'the first is run and scored')
  check(results():find('RACE RESULTS', 1, true) and not results():find('QUALIFYING RESULTS', 1, true),
    'with no qualifying in its results file: there was none')

  op({ op = 'stop' })
  check(resumeAt() == 2, 'stopped before the next is up, Resume is at the next')
  op({ op = 'resume' })
  check(now().n == 2 and now().track == 'Club' and rounds() == 1, 'and goes on to it, on the same cup')

  -- Stopped part way, the race runs on and scores.
  join(1); toRace()
  op({ op = 'stop' })
  check(resumeAt() == 2, 'stopped in a race, it is at that race')
  lap(1); secs(10)
  check(rounds() == 2 and resumeAt() == nil, 'until its results are in: the last one, so nothing is left')

  -- A restart between two events, then after the last.
  op({ op = 'start', name = 'Pair' })
  join(1); toRace(); lap(1)
  check(until_(at('break'), 20) and rounds() == 1, 'from the top, the first is scored')
  restart()
  check(now() and now().n == 2 and rounds() == 1, 'a restart in the break goes on to the next')
  join(1); toRace(); lap(1)
  check(until_(at('break'), 20) and rounds() == 2, 'which is scored')
  restart()
  check(now() and now().n == 1 and rounds() == 0, 'and after the last it starts over, as a new cup')

  -- Not finished: the same event again.
  join(1); toRace()
  restart()
  check(now() and now().n == 1 and rounds() == 0, 'a race cut off by a restart is run again')
  op({ op = 'stop' })
  op({ op = 'delete', name = 'Pair' })
  secs(2)
end

-- ---------------------------------------------------------------------------
-- 8. A ruleset, no qualifying, and on to another loop
-- ---------------------------------------------------------------------------
RM_onSetTotalLaps(0, '{"laps":3}')
RM_onSetMaxResets(0, '{"maxResets":2}')
RM_onRules(0, '{"op":"save","name":"Short"}')
RM_onSetTotalLaps(0, '{"laps":9}')
RM_onSetMaxResets(0, '{"maxResets":-1}')
op({ op = 'save', loop = { name = 'One', minDrivers = 1, gridTime = 15, breakTime = 5, after = 'loop', next = 'Two',
  events = { { kind = 'race', track = 'Gone', before = 0, quali = 0 },
             { kind = 'race', track = 'Club', before = 0, quali = 0, length = 'rules', rules = 'Short' } } } })
op({ op = 'save', loop = { name = 'Two', minDrivers = 1, gridTime = 15, breakTime = 5, after = 'stop',
  events = { { kind = 'race', track = 'Strip', before = 0, quali = 0 },
             { kind = 'race', track = 'GP', before = 0, quali = 0, length = 'time', time = 120 } } } })
RM_onSetSpectating(4, '{"spectating":true}')
op({ op = 'start', name = 'One' })
check(now().n == 2 and now().track == 'Club' and now().what == 'race', 'a track that is not saved is skipped')
check(state.totalLaps == 3 and state.maxResets == 2 and state.gridMode == 'random',
  'the event runs on its ruleset, its grid drawn when there is no qualifying')
join(1)
check(until_(at('grid', 'race'), 60), 'with one driver, when one is enough')
ready(1)
check(until_(function () return state.phase == 'racing' end, 40), 'straight to the race')
-- Nobody moves.
check(until_(at('break', 'race'), 260), 'a race where nobody moves is closed')
check(until_(function () return now() and now().name == 'Two' end, 60), 'the next loop follows')
check(now().n == 2 and state.raceTimeLimit == 120 and state.raceMode == 'timed' and state.maxResets == -1,
  'past a drag strip, on the server\'s own rules and its event\'s clock')
check(S.data('cup.json').name == 'Two', 'as a new cup')

-- An admin's own change stays.
RM_onSetMaxResets(0, '{"maxResets":4}')
check(until_(at('grid'), 60), 'the grid')
-- Nobody ready.
hush()
check(until_(at('practice'), 40), 'nobody ready: the grid is stood down')
check(row(1).spectating == true and state.phase == 'waiting', 'and they are out')
join(1)
check(until_(at('grid'), 60), 'called again once somebody is in')
ready(1)
check(until_(function () return state.phase == 'racing' end, 40), 'and away')
RM_onEndRace(0)
secs(2)
check(now().stage == 'break', 'an admin may end it by hand')
secs(10)
check(now() == nil, 'and a loop set to stop does')
check(state.maxResets == 4 and state.raceMode == 'laps' and state.totalLaps == 9,
  'leaving the server its own rules, with what the admin changed')
check(S.data('cup.json').name == 'Two', 'and the cup its standings')
check(own[0].loops.last == nil, 'there is nothing to resume')
check(row(3).spectating ~= true and row(4).spectating == true,
  'whoever was spectating before it started still is, and nobody else')

-- ---------------------------------------------------------------------------
-- 9. A derby that never ends, and a sprint nobody can join part way
-- ---------------------------------------------------------------------------
op({ op = 'save', loop = { name = 'Long', minDrivers = 2, gridTime = 15, breakTime = 5, after = 'again',
  events = { { kind = 'derby', track = 'Bowl', before = 0, lives = 3, limit = 60 },
             { kind = 'race', track = 'Stage', before = 0, quali = 0 } } } })
op({ op = 'start', name = 'Long' })
join(1); join(2); join(3)
check(until_(at('grid', 'derby'), 60), 'a derby first')
hush()
for pid = 1, 3 do RM_onDerbyReady(pid, '{"ready":true}') end
check(said('Everyone is ready for the derby (3/3). The event loop starts it.'), 'admins are told the loop starts it')
check(until_(at('run', 'derby'), 40), 'runs')
hush()
join(5)
check(said('You are in from the next session', 5), 'a derby is not joined part way')
check(row(5).spectating ~= true and row(5).bystander == true, 'and their car is a ghost until it is over')
check(until_(at('break', 'derby'), 80), 'and its time limit ends it')
check(until_(at('grid', 'race'), 80) and row(5).status == 'called', 'the next grid has them')
ready(1, 2, 3, 5)
check(until_(function () return state.phase == 'racing' end, 40), 'a sprint')
hush()
join(4)
check(row(4).status == 'waiting' and said('You are in from the next session', 4), 'nor is a sprint')

RM_onEndRace(0)
op({ op = 'stop' })

-- Stopped under a derby: whoever is out of it stays a ghost, and is solid in the next.
secs(2)
op({ op = 'start', name = 'Long' })
join(1); join(2)
until_(at('grid', 'derby'), 60)
for pid = 1, 2 do RM_onDerbyReady(pid, '{"ready":true}') end
check(until_(at('run', 'derby'), 40) and row(3).bystander == true, 'a derby, with a driver out of the loop')
op({ op = 'stop' })
check(not now() and row(3).spectating ~= true and row(3).bystander == true,
  'stopping the loop does not make their car solid in the derby')
RM_onDerbyEnd(0)
secs(20)
RM_onDerbyEnd(0)
RM_onDerbyFormUp(0)
check(row(3).bystander == nil and row(3).spectating ~= true, 'and in the next derby they are solid')
RM_onDerbyEnd(0)
secs(2)
RM_onDerbyEnd(0)

-- ---------------------------------------------------------------------------
-- 9b. With the ready check off, everyone is placed and it goes
-- ---------------------------------------------------------------------------
secs(2)
RM_onSetReadyCheck(0, '{"on":false}')
check(state.readyCheck == false, 'the ready check is off')
op({ op = 'start', name = 'Long' })
join(1); join(2)
check(until_(at('run', 'derby'), 90), 'a derby starts by itself')
check(until_(at('grid', 'race'), 150) and row(1).status == 'gridded', 'and a grid is placed')
join(3)
check(row(3).status == 'gridded', 'with whoever joins it')
check(until_(function () return state.phase == 'racing' end, 60), 'and starts')
RM_onEndRace(0)
op({ op = 'stop' })
RM_onSetReadyCheck(0, '{"on":true}')

-- ---------------------------------------------------------------------------
-- 10. A driver who drops out of a race comes back into it
-- ---------------------------------------------------------------------------
op({ op = 'save', was = 'One', loop = { name = 'Uno', minDrivers = 2, gridTime = 15, breakTime = 5, after = 'again',
  events = { { kind = 'race', track = 'GP', before = 0, quali = 0, length = 'laps', laps = 10 } } } })
check(#S.data('loops.json').loops == 4 and own[0].loops.list[4].name == 'Uno', 'a loop is renamed as it is saved')
secs(2)
op({ op = 'start', name = 'Uno' })
join(1); join(2)
check(until_(at('grid', 'race'), 60), 'a longer race')
ready(1, 2)
check(until_(function () return state.phase == 'racing' end, 40), 'under way')
secs(61); lap(1); lap(2)
leaveServer(2)
check(row(2) and row(2).status == 'dnf', 'a driver drops out')
connect(7, 'Bob')
check(row(7) and row(7).status == 'racing' and row(7).joinOut == true and row(7).currentLap == 2,
  'and is back in it when they return, on the lap they were on')

-- Joined with no car: not a driver yet, so no grid is called for them.
do
  RM_onEndRace(0)
  op({ op = 'stop' })
  secs(2)
  op({ op = 'start', name = 'Uno' })
  cars[1] = nil
  RM_onVehicleDeleted(1, 0)
  join(1); join(7)
  secs(120)
  check(now().stage == 'practice' and now().short == true and now().joined == 1,
    'a driver with no car does not count')
  cars[1] = true
  RM_onVehicleSpawn(1, 0, 'Alice:1-0:{"jbm":"etk800"}')
  check(until_(at('grid', 'race'), 60), 'until they have one')
end

-- ---------------------------------------------------------------------------
-- 11. A restart goes on from the event; another map does not
-- ---------------------------------------------------------------------------
local before = S.data('loops.json')
check(before.running and before.running.name == 'Uno' and before.running.index == 1 and before.base.totalLaps == 9,
  'the file has the event it is on, and the server\'s own rules')
S.connected, cars, timers = { [0] = 'Admin' }, {}, {}
for _, name in ipairs({ 'loop', 'rules', 'practice', 'cup', 'derby' }) do package.loaded[name] = nil end
S.boot()
check(timers.RM_LoopTick ~= nil and state.loop and state.loop.name == 'Uno', 'after a restart it is running again')
check(state.layoutName == 'GP' and state.totalLaps == 10, 'on its track, under its rules')
connect(1, 'Alice')
check(row(1).spectating == true, 'with everybody out')
RM_onPlayerJoin(0)
RM_onLogin(0, '{"password":"phoenix"}')
MP.Get = function () return '/levels/italy/info.json' end
S.connected, timers = { [0] = 'Admin' }, {}
for _, name in ipairs({ 'loop', 'rules', 'practice', 'cup', 'derby' }) do package.loaded[name] = nil end
S.boot()
connect(1, 'Alice')
check(state.loop == nil and timers.RM_LoopTick == nil and state.totalLaps == 9, 'on another map it is not, and the rules are the server\'s')
check(row(1).spectating ~= true, 'and everyone is in, as ever')

-- ---------------------------------------------------------------------------
-- 12. Reset Session stops it; only a full admin deletes one or clears a cup
-- ---------------------------------------------------------------------------
MP.Get = function () return '/levels/gridmap_v2/info.json' end
S.connected, timers = { [0] = 'Admin', [6] = 'Mod' }, {}
for _, name in ipairs({ 'loop', 'rules', 'practice', 'cup', 'derby' }) do package.loaded[name] = nil end
S.boot()
RM_onPlayerJoin(0); RM_onPlayerJoin(6)
RM_onLogin(0, '{"password":"phoenix"}')
RM_onChangePassword(0, '{"password":"helper","role":"moderator"}')
RM_onLogin(6, '{"password":"helper"}')
op({ op = 'delete', name = 'Two' }, 6)
check(#S.data('loops.json').loops == 4, 'a moderator cannot delete one')
op({ op = 'delete', name = 'Two' })
check(#S.data('loops.json').loops == 3, 'an admin can')
op({ op = 'start', name = 'Uno' }, 6)
check(now() and now().name == 'Uno', 'a moderator may start one over a cup with no points')
RM_onResetLeaderboard(0)
check(now() == nil and row(0) and row(0).spectating ~= true, 'Reset Session stops it, and everyone is in again')
op({ op = 'start', name = 'Uno' })
RM_onClearEverything(0)
check(now() == nil, 'and so does Clear Everything')

-- ---------------------------------------------------------------------------
-- 13. A broken file: nothing runs, and it is left as it is
-- ---------------------------------------------------------------------------
S.write('loops.json', '{"loops": oops')
package.loaded.loop = nil
S.boot()
op({ op = 'save', loop = NIGHT })
check(S.read('loops.json') == '{"loops": oops', 'a broken Data/loops.json is never written over')

check(badTarget == nil, 'BeamMP is never handed the loop\'s own id (got ' .. tostring(badTarget) .. ')')
done()
