-- Headless test for LAP HISTORY (server/RaceManager/laps.lua): every lap of
-- qualifying and of each race, through the real server plugin.
--
--   * laps are numbered as the results count them: no out lap, no pace lap, a
--     lap given is listed as given, and one taken is driven again
--   * what was on a lap is written down: the launch, a caution however short,
--     the pits, a reset, a skipped checkpoint, a time that was not accepted
--   * the average and the spread are of clean laps only
--   * the results file has them, last, and a copy too big to send goes without
--   * the panel is sent what it lacks, in pages, and nothing twice
--   * a fault in here costs nobody a lap or their results
--
-- Run from the repo root: lua tests/laps_test.lua

local checks, fails = 0, 0
local realPrint = print
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; realPrint('FAIL: ' .. msg) end
end

local connected = { [0] = 'Admin', [1] = 'Bob', [2] = 'Cara', [3] = 'Dan' }
local state, sent, printed, copies = nil, {}, {}, {}
print = function (...)
  local parts = {}
  for i = 1, select('#', ...) do parts[i] = tostring(select(i, ...)) end
  printed[#printed + 1] = table.concat(parts, ' ')
end
MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  GetPlayerVehicles = function (pid) return connected[pid] and { [0] = '{"jbm":"etk800"}' } or nil end,
  SendChatMessage = function () end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (target, event, payload)
    if event == 'RM_Update' then state = payload end
    if event == 'RM_Laps' then sent[#sent + 1] = { to = target, d = payload } end
    if event == 'RM_ResultsFile' then copies[#copies + 1] = payload end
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
    local f = load('return ' .. s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}'))
    if not f then error('json: parse failed', 0) end
    return f()
  end,
}
if package.config:sub(1, 1) == '\\' then os.execute('rmdir /s /q Resources 2>nul') else os.execute('rm -rf Resources') end

dofile('server/RaceManager/main.lua')
local laps = require('laps')
onInit()
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onLogin(0, '{"password":"phoenix"}')
RM_onSetReadyCheck(0, '{"on":false}')
RM_onSetResultsSave(0, '{"server":true}')
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetQualiLimits(0, '{"laps":0,"seconds":0}')
RM_onSetFinishRule(0, '{"after":0,"seconds":0}')

local function drive(seconds) for _ = 1, math.floor(seconds * 10 + 0.5) do RM_Tick() end end
local function lap(pid, t, extra) RM_onLap(pid, '{"lapTime":' .. t .. (extra or '') .. '}') end
local function row(pid)
  for _, d in pairs(state.drivers) do if d.id == pid then return d end end
  return {}
end
local function go()
  RM_onStartCountdown(0)
  for _ = 1, 4 do RM_CountdownTick() end
end
local function race(n)
  RM_onSetTotalLaps(0, '{"laps":' .. n .. '}')
  RM_onGenerateGrid(0)
  go()
end
local function quali() RM_onStartQualifying(0); go() end
-- `n` laps of a minute by each of `pids`, and the hold at the flag.
local FIELD = { 1, 2, 7 }
local function run(n, pids)
  for _ = 1, n do drive(60); for _, pid in ipairs(pids or FIELD) do lap(pid, 60) end end
end
local function flag() drive(6) end

-- What the panel is sent: every lap of session `id` (0: the newest), by driver.
-- [name] = { car = row, [n] = { t, m, marks, place } }.
local function ask(pid, id, have, rev)
  local n = #sent
  RM_onLapsRequest(pid, string.format('{"id":%d,"have":%d,"rev":%d}', id or 0, have or 0, rev or 0))
  return sent[n + 1] and sent[n + 1].d, #sent - n
end
local rest = 0
local function view(id)
  local first = nil
  local out, have = { log = {} }, 0
  repeat
    -- Not one panel's worth of answers a second here.
    rest = rest + 1
    local d = ask(1000 + rest, first and first.id or id or 0, have)
    if not d then break end
    first = first or d
    for _, c in ipairs(d.cars) do out[c.name] = out[c.name] or { car = c }; out[c.k] = out[c.name] end
    for i = 1, #d.rows, 6 do
      local l = { t = d.rows[i + 2], m = d.rows[i + 3], marks = d.rows[i + 4], place = d.rows[i + 5] }
      out[d.rows[i]][d.rows[i + 1]] = l
      out.log[#out.log + 1] = l
    end
    have = have + #d.rows // 6
  until have >= first.total
  out.sessions, out.id = first and first.sessions or {}, first and first.id
  return out
end
local MARK = {}
for _, m in ipairs(laps.MARKS) do MARK[m.key] = m.bit end
local function resultsFile()
  for i = #printed, 1, -1 do
    local path = printed[i]:match('[Rr]esults written to (.+)$')
    if path then
      local f = io.open(path, 'r')
      local text = f and f:read('a') or ''
      if f then f:close() end
      return text, path
    end
  end
  return ''
end
local function at(text, needle) return text:find(needle, 1, true) end

-- ---------------------------------------------------------------------------
-- 1. Before anything has run
-- ---------------------------------------------------------------------------
do
  local d = ask(1)
  check(d and d.id == 0 and #d.sessions == 0 and #d.rows == 0, 'a server with no session yet says so')
  check(ask(1, 0, 0, d.rev) == nil, 'and does not repeat it')
end

-- ---------------------------------------------------------------------------
-- 2. Qualifying: the out lap is not a lap
-- ---------------------------------------------------------------------------
quali()
drive(30); for pid = 1, 3 do lap(pid, 30) end                 -- out laps
drive(62); lap(1, 62); lap(2, 61.5); drive(2); lap(3, 63.25)
drive(60); lap(1, 60.5); lap(2, 61)
do
  local v = view()
  check(v.sessions[1].kind == 'quali' and v.sessions[1].name == 'Qualifying' and v.sessions[1].live,
    'qualifying is a session, running')
  check(v.Bob[1].t == 62000 and v.Bob[2].t == 60500 and v.Bob[3] == nil, 'its laps are the timed ones')
  check(v.Bob[1].marks == 0 and v.Bob[1].place == 0, 'with nothing on them and no place')
  check(v.Bob.car.best == 60500 and v.Bob.car.laps == 2, 'and the best of them')
  check(v.Bob.car.avg == 61250 and v.Bob.car.clean == 2 and v.Bob.car.spread == nil,
    'an average of two laps, too few for a spread')
  check(v.Admin == nil, 'a spectator is not in it')
end
RM_onEndRace(0)
check(not view().sessions[1].live, 'and it is over when qualifying is')

-- ---------------------------------------------------------------------------
-- 3. A race, and what was on each lap
-- ---------------------------------------------------------------------------
RM_onSetMaxResets(0, '{"resets":5}')
RM_onSetCheckpointSkip(0, '{"enabled":true,"warnings":9,"type":"time","seconds":1}')
race(8)                                             -- Bob, Cara, Dan off qualifying
drive(50); lap(1, 49); drive(1); lap(2, 50); drive(1); lap(3, 51)
do
  local v = view()
  check(v.sessions[1].kind == 'race' and v.sessions[1].name == 'Race' and #v.sessions == 2, 'a race is the next one')
  check(v.Bob.car.grid == 1 and v.Dan.car.grid == 3, 'with the grid it started from')
  check(v.Bob[1].t == 0 and v.Bob[1].m == 50000 and v.Bob[1].marks == MARK.start,
    'the launch sets no time: it has the server\'s, from GO')
  check(v.Bob[1].place == 1 and v.Dan[1].place == 3, 'and the place at the line')
end
-- Lap 2: clean, and Cara takes Bob.
drive(59); lap(2, 60); drive(1); lap(1, 61); drive(1); lap(3, 60)
-- Lap 3: a yellow, gone again before anyone is at the line.
drive(20); RM_onSetFlag(0, '{"flag":"yellow"}'); drive(1); RM_onSetFlag(0, '{"flag":"green"}'); drive(38)
lap(2, 60); drive(1); lap(1, 61); drive(1); lap(3, 60)
-- Lap 4: Bob through the pits, Dan resets, Cara clean.
RM_onProgress(1, '{"lap":4,"cp":0,"dist":10,"pit":true}'); RM_onPitStop(1, '{"stall":1}')
RM_onProgress(1, '{"lap":4,"cp":0,"dist":10,"pit":false}')
RM_onVehicleReset(3)
drive(59); lap(2, 62); drive(10); lap(1, 70); drive(5); lap(3, 74)
-- Lap 5: a skipped checkpoint, and a time nobody drove.
drive(60); lap(2, 75, ',"cut":true'); lap(1, 20); lap(3, 61)
do
  local v = view()
  check(v.Cara[2].marks == 0 and v.Cara[2].place == 1 and v.Bob[2].place == 2, 'a pass shows in the places')
  check(v.Cara[3].marks == MARK.slow and v.Cara[3].t == 60000, 'a flag shown and gone marks the lap it was on')
  check(v.Cara[4].marks == 0, 'and not the next')
  check(v.Bob[4].marks == MARK.pit and v.Bob.car.pits == 1, 'a pit stop')
  check(v.Dan[4].marks == MARK.reset and v.Dan[5].marks == 0, 'a reset, on its own lap')
  check(v.Cara[5].marks == MARK.cut and v.Cara[5].t == 0 and v.Cara[5].m > 0, 'a skipped checkpoint sets no time')
  check(v.Bob[5].marks == MARK.quick and v.Bob[5].t == 0, 'nor does a time the server did not measure')
end
-- Lap 6: in the pit lane as Dan crosses the line, so on lap 7 too.
drive(50); RM_onProgress(3, '{"lap":6,"cp":0,"dist":10,"pit":true}')
drive(10); lap(2, 60); lap(1, 60); lap(3, 60)
RM_onProgress(3, '{"lap":7,"cp":0,"dist":10,"pit":false}')
drive(60); lap(2, 61); lap(1, 60); lap(3, 60)
do
  local v = view()
  check(v.Dan[6].marks == MARK.pit and v.Dan[7].marks == MARK.pit, 'a pit lane through the line is on both laps')
  -- Cara's clean laps: 2, 4, 6 and 7 (60, 62, 60 and 61).
  check(v.Cara.car.clean == 4 and v.Cara.car.avg == 60750, 'the average is of the clean laps')
  check(v.Cara.car.spread == 750, 'and the spread how far they were from it')
  check(v.Cara.car.best == 60000, 'the best lap can be any')
end

-- ---------------------------------------------------------------------------
-- 4. Laps given and taken, and a driver who comes back on another id
-- ---------------------------------------------------------------------------
RM_onSteward(0, '{"pid":3,"action":"lap","laps":-1,"reason":"test"}')
check(view().Dan.car.laps == 6, 'a lap taken is gone')
drive(60); lap(3, 60)
do
  local v = view()
  check(v.Dan.car.laps == 7 and v.Dan[7].marks == 0, 'and the one driven instead stands')
end
RM_onEndRace(0)

race(6)
drive(50); for pid = 1, 3 do lap(pid, 50) end
drive(60); lap(1, 60); lap(2, 60)
RM_onSteward(0, '{"pid":3,"action":"lap","laps":2,"reason":"test"}')
drive(30); lap(3, 90)
do
  local v = view()
  check(v.Dan[2].marks == MARK.given and v.Dan[3].marks == MARK.given and v.Dan[2].t == 0 and v.Dan[2].m == 0,
    'laps given are listed, and were not driven')
  check(v.Dan[4].t == 90000 and v.Dan[4].place == 1, 'the lap being driven counts after them')
  check(v.Dan.car.clean == 1, 'and only it is averaged')
end
RM_onPlayerDisconnect(3)
connected[3] = nil
connected[7] = 'Dan'
RM_onPlayerJoin(7)
RM_onSteward(0, '{"pid":7,"action":"putin"}')
drive(20); lap(7, 20)                               -- to the line: no lap
drive(60); lap(7, 60)
do
  local v, n = view(), 0
  for _, c in ipairs(laps.sessions[1].cars) do if c.name == 'Dan' then n = n + 1 end end
  check(n == 1, 'a driver back on another id is still one driver')
  check(v.Dan[5] and v.Dan[5].t == 60000 and v.Dan[5].marks == 0, 'and goes on from the lap they were on')
end
do
  local d = ask(7, 0, 0, 0)
  local you
  for _, c in ipairs(d.cars) do if c.you then you = c.name end end
  check(you == 'Dan', 'the panel is told which car is its own')
end
RM_onEndRace(0)

-- ---------------------------------------------------------------------------
-- 5. A pace lap is no lap, and the one after it is like any other
-- ---------------------------------------------------------------------------
RM_onSetPaceLap(0, '{"enabled":true}')
RM_onSetTotalLaps(0, '{"laps":3}')
RM_onGenerateGrid(0)
RM_onStartRace(0)
drive(90); RM_onSetFlag(0, '{"flag":"green"}'); drive(1)
for _, pid in ipairs({ 1, 2, 7 }) do lap(pid, 90) end
check(#view().log == 0, 'the pace lap is not listed')
drive(60); for _, pid in ipairs({ 1, 2, 7 }) do lap(pid, 60) end
do
  local v = view()
  check(v.Bob[1] and v.Bob[1].t == 60000 and v.Bob[1].marks == 0, 'lap 1 is the first one racing')
end
RM_onEndRace(0)
RM_onSetPaceLap(0, '{"enabled":false}')

-- ---------------------------------------------------------------------------
-- 6. The results file
-- ---------------------------------------------------------------------------
RM_onResetLeaderboard(0)
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetMaxResets(0, '{"resets":-1}')
quali()
drive(30); for _, pid in ipairs({ 1, 2, 7 }) do lap(pid, 30) end
drive(62); lap(7, 62); lap(2, 61.5); lap(1, 63); drive(64); lap(1, 64)
RM_onEndRace(0)
race(12)
for n = 1, 12 do
  drive(60 + n % 3); lap(1, 60 + n % 3); drive(1); lap(2, 60 + n % 3)
  if n == 3 then RM_onRetire(7) elseif n < 3 then lap(7, 61 + n % 3) end
end
flag()
do
  local text = resultsFile()
  local race0, q, t, c = at(text, '--- RACE RESULTS ---'), at(text, '--- QUALIFYING LAPS ---'),
    at(text, '--- LAP TIMES ---'), at(text, '--- LAP CHART ---')
  check(race0 and q and t and c and race0 < q and q < t and t < c, 'the laps come last, after everything the file had')
  check(text:find('Bob  +12 +11 +1:00%.000 +1:01%.000 +0%.727'), 'each driver has their laps, best, average and spread')
  check(at(text, ' Marks: s first lap.'), 'the marks on them are explained, and only those')
  check(at(text, '  1:   1:01.0 s  1:02.000  1:00.000'), 'the laps are in order, the launch to a tenth')
  check(at(text, '  11:  1:02.000'), 'ten to a line')
  check(text:find('Lap +Grid +1 +2 +3 +4'), 'the chart starts from the grid')
  check(text:find('Bob +P3 +1 +1 +1'), 'and has each place')
  -- Two laps, and then nothing.
  check(text:find('\nDan +P2 +%d +%d\n'), 'a retirement ends its line')
  local _, qualis = text:gsub('QUALIFYING LAPS', '')
  check(qualis == 1 and text:find('Cara\n  1:   1:01%.500\nDan\n  1:   1:02%.000\nBob'), 'qualifying is by best lap')
end
race(2); run(2); flag()
check(at(resultsFile(), '--- LAP TIMES ---') and not at(resultsFile(), 'QUALIFYING LAPS'),
  'a later race has its own laps, and not the same qualifying again')
race(1); run(1); flag()
check(at(resultsFile(), '--- RACE RESULTS ---') and not at(resultsFile(), 'LAP TIMES'),
  'a race of one lap has nothing to add')

-- A restart: both races in one file, each with its laps, and one marked stopped.
race(3); run(1); run(1, { 1 })
RM_onRestartFromGrid(0)
go(); run(3); flag()
do
  local text = resultsFile()
  local _, n = text:gsub('%-%-%- LAP TIMES %-%-%-', '')
  check(at(text, 'RESTART:') and n == 2, 'a restarted race and its rerun each have their laps')
  local v = view()
  check(v.sessions[2].stopped == true and not v.sessions[1].stopped, 'and the panel knows which was stopped')
end

-- An admin's copy that would be too big goes without them.
RM_onSetResultsSave(0, '{"server":true,"admins":true}')
do
  copies = {}
  race(2); run(2); flag()
  check(#copies == 1 and at(copies[1].text, '--- LAP TIMES ---'), 'an admin\'s copy has the laps')
  local real = laps.MARKS[1].says
  laps.MARKS[1].says = ('x'):rep(60000)
  copies = {}
  race(2); run(2); flag()
  check(#copies == 1 and #copies[1].text < 60000 and at(copies[1].text, '--- RACE RESULTS ---')
    and not at(copies[1].text, '--- LAP TIMES ---'), 'one too big to send goes without them')
  check(copies[1] and at(copies[1].text, 'The lap times are left out of this copy'), 'and says so')
  check(at(resultsFile(), '--- LAP TIMES ---'), 'the server keeps them')
  laps.MARKS[1].says = real
end

-- The switch.
RM_onSetResultsSave(0, '{"laps":false}')
RM_onRequestState(0)
check(state.resultsSave.laps == false, 'an admin can leave them out')
race(2); run(2); flag()
check(not at(resultsFile(), 'LAP TIMES') and view().Bob[2].t == 60000, 'the file has none and the panel still does')
local function config()
  local f = io.open('Resources/Server/PhoenixRM Server/Data/config.json', 'r')
  local text = f and f:read('a') or ''
  if f then f:close() end
  return text:match('"lapsInResults":%s*(%a+)')
end
check(config() == 'false', 'and it is kept over a restart, in config.json')
RM_onSetResultsSave(0, '{"laps":true,"admins":false}')
check(config() == 'true', 'both ways')

-- ---------------------------------------------------------------------------
-- 7. The panel gets what it lacks
-- ---------------------------------------------------------------------------
race(9); run(3)
do
  laps.PAGE = 4
  local d = ask(1)
  check(#d.rows == 4 * 6 and d.from == 0 and d.total == 9, 'a page at a time')
  local id = d.id
  d = ask(1, id, 4, d.rev)
  check(d and d.from == 4 and #d.rows == 4 * 6, 'the next from where the panel is')
  d = ask(1, id, 8, d.rev)
  check(d and #d.rows == 6, 'and the end of it')
  check(ask(1, id, 9, d.rev) == nil, 'nothing new: no answer')
  drive(60); lap(1, 60)
  d = ask(1, id, 9, d.rev)
  check(d and d.from == 9 and #d.rows == 6, 'one lap later, one lap')
  laps.PAGE = 1000
  local before = #sent
  for _ = 1, 40 do ask(2) end
  check(#sent - before <= laps.ASKS * 2, 'and no more answers a second than one panel needs')
  local old = view().sessions[2].id
  d = ask(5, old)
  check(d.id == old and not d.sessions[2].live, 'an earlier session can be asked for')
  check(ask(6, 99999).id == id, 'and one that is gone is answered with the newest')
  check(ask(6, id, 500).from == 0, 'as is a count that cannot be')
  RM_onLapsRequest(6, 'nonsense')
  RM_onLapsRequest(6, nil)
end
RM_onEndRace(0)
for _ = 1, 10 do race(1); drive(10); RM_onEndRace(0) end
check(#laps.sessions == laps.KEEP, 'the last few sessions are kept, and no more')

-- ---------------------------------------------------------------------------
-- 8. A heat night
-- ---------------------------------------------------------------------------
connected[4], connected[5] = 'Eve', 'Finn'
RM_onPlayerJoin(4); RM_onPlayerJoin(5)
RM_onSetHeats(0, '{"count":2,"transfer":1}')
RM_onDrawHeats(0)
RM_onSetHeatCurrent(0, '{"heat":1}')
race(2)
local first = {}
for _, d in ipairs(state.drivers) do if d.status == 'racing' then first[#first + 1] = d.id end end
run(2, first); flag()
RM_onSetHeatCurrent(0, '{"heat":2}')
race(2)
local second = {}
for _, d in ipairs(state.drivers) do if d.status == 'racing' then second[#second + 1] = d.id end end
run(2, second); flag()
do
  local v = view()
  check(v.sessions[1].name == 'Heat 2' and v.sessions[2].name == 'Heat 1', 'each heat is named')
  local places, cars = {}, 0
  for _, c in ipairs(laps.sessions[1].cars) do places[c.place], cars = true, cars + 1 end
  check(cars == #second and places[1] and places[cars], 'and its places are its own, from first')
end
RM_onSetHeats(0, '{"count":0,"transfer":0}')

-- ---------------------------------------------------------------------------
-- 9. A fault in here costs nobody anything
-- ---------------------------------------------------------------------------
do
  local marks = laps.MARKS
  laps.MARKS = nil
  race(2); run(2, { 1, 2, 7, 4, 5 }); flag()
  check(state.phase == 'finished', 'the race runs to its end')
  check(at(resultsFile(), '--- RACE RESULTS ---') and row(1).raceBest == 60, 'with its results and its lap times')
  local said = false
  for _, p in ipairs(printed) do if p:find('Lap history failed', 1, true) then said = true end end
  check(said, 'and the console says what failed')
  laps.MARKS = marks
end

-- The panel reads the marks as the same bits.
do
  local f = assert(io.open('ui/modules/apps/RaceManager/app.js', 'r'))
  local js = f:read('a')
  f:close()
  local list, bits = js:match('var LAP_MARKS = (%b[]);') or '', {}
  for bit in list:gmatch('%[(%d+), \'') do bits[#bits + 1] = tonumber(bit) end
  local same = #bits == #laps.MARKS
  for i, m in ipairs(laps.MARKS) do same = same and bits[i] == m.bit end
  check(same, 'app.js has every mark, with the server\'s bit')
  check(tonumber(js:match('LAP_SLOW = (%d+)')) == MARK.slow and tonumber(js:match('LAP_PIT = (%d+)')) == MARK.pit,
    'and the two the chart draws')
end

-- Run on its own, as BeamMP runs every file in the folder, it defines nothing.
do
  local env = setmetatable({}, { __index = _G })
  local chunk = assert(loadfile('server/RaceManager/laps.lua', 't', env))
  chunk()
  check(next(env) == nil, 'laps.lua defines no globals on its own')
end

print = realPrint
if fails == 0 then
  print('laps_test: ' .. checks .. ' checks, 0 failures')
else
  print('laps_test: ' .. fails .. ' FAILURES of ' .. checks .. ' checks')
  os.exit(1)
end
