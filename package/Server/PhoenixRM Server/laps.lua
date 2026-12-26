-- PhoenixRM: LAP HISTORY (docs/REFERENCE.md, "Lap history"). Every lap of
-- qualifying and of each race, written down as its car crosses the line: the
-- time, the place, and what was on the lap.
--
-- IT ONLY WRITES DOWN. RM_onLap rules on the lap first and hands over what it
-- decided, so nothing here can change a time, a place or a result.
--
-- In memory: the last KEEP sessions, for the panel's Laps view. What lasts is
-- the results file, which gets every lap (M.results), and the League Manager's
-- copy (M.league).
--
-- Loaded through race.optional and installed through M.init, like prlm.lua:
-- the RM_* global is defined there, not at file scope.

local M = {}
local host, race

M.KEEP = 8        -- sessions kept for the panel
M.PAGE = 1000     -- laps in one answer to it: one event has to carry them
M.ASKS = 6        -- answers a second to one panel
M.PER_LINE = 10   -- laps to a line in the results file
M.PER_CHART = 25  -- and in its lap chart
M.SPREAD_FROM = 3 -- clean laps before a spread says anything

-- What was on a lap: one bit each (app.js reads the same bits) and the letter
-- it has in the results file.
M.MARKS = {
  { key = 'start', bit = 1,  letter = 's', says = 'first lap' },
  { key = 'cut',   bit = 2,  letter = 'x', says = 'checkpoint skipped' },
  { key = 'quick', bit = 4,  letter = '?', says = 'time not accepted' },
  { key = 'slow',  bit = 8,  letter = 'c', says = 'caution or flag' },
  { key = 'pit',   bit = 16, letter = 'p', says = 'pit lane' },
  { key = 'reset', bit = 32, letter = 'r', says = 'reset' },
  { key = 'given', bit = 64, letter = 'g', says = 'lap given, not driven' },
}

M.sessions = {}   -- newest first
M.rev = 0         -- counts every change, so a panel that has it all gets no answer
local S = nil     -- the session running, or the last one

local nextId = 0
local asked = {}  -- [pid] = { at = second, n = answers in it }

local OUT = { dnf = 'DNF', dsq = 'DSQ' }

local function ms(t) return math.floor((t or 0) * 1000 + 0.5) end

local function has(marks, m) return marks % (m.bit * 2) >= m.bit end

local function letters(marks)
  local out = ''
  for _, m in ipairs(M.MARKS) do
    if has(marks, m) then out = out .. m.letter end
  end
  return out
end

-- ---------------------------------------------------------------------------
-- A session
-- ---------------------------------------------------------------------------
-- By the record, not the id: race.moveRecord keeps a driver's record when they
-- come back on another id.
local function carOf(s, rec)
  local car = s.byRec[rec]
  if not car then
    -- laps[n] is the lap that stands as n, 1 to `done`.
    car = { k = #s.cars + 1, name = host.displayName(rec), grid = s.kind == 'race' and rec.gridPos or nil,
      laps = {}, done = 0, pits = 0, best = 0, clean = 0, avg = 0 }
    s.cars[car.k], s.byRec[rec] = car, car
  end
  return car
end

-- Their car in a session, or nil. A driver back since qualifying is on a new
-- record, which has the one they drove it on (race.giveBack).
local function carIn(s, rec)
  return s.byRec[s.kind == 'quali' and rec.qualiRec or rec]
end

local function nameOf()
  if (race.heatCount or 0) > 0 then
    return (race.heatCurrent or 0) > 0 and 'Heat ' .. race.heatCurrent or 'Feature'
  end
  return 'Race'
end

-- At GO, from releaseField. `kind` is 'quali' or 'race'.
function M.start(kind)
  M.finish()
  nextId, asked = nextId + 1, {}
  S = { id = nextId, kind = kind, name = kind == 'quali' and 'Qualifying' or nameOf(),
    track = type(race.layout) == 'table' and race.layout.name or nil,
    at = os.time(), live = true, cars = {}, byRec = {}, from = {}, log = {} }
  table.insert(M.sessions, 1, S)
  M.sessions[M.KEEP + 1] = nil
  -- A record holds a driver's splits: kept only for the session running, and
  -- for the qualifying whose laps the next results file prints.
  local quali = kind == 'quali'
  for i = 2, #M.sessions do
    local s = M.sessions[i]
    if s.kind == 'quali' and not quali then quali = true else s.byRec = {} end
  end
  local field = {}
  for _, rec in pairs(host.players) do
    rec.pitSeen = nil
    if host.onTrack(rec) then field[#field + 1] = rec end
  end
  table.sort(field, function (a, b)
    local ga, gb = a.gridPos or math.huge, b.gridPos or math.huge
    if ga ~= gb then return ga < gb end
    return a.id < b.id
  end)
  for _, rec in ipairs(field) do carOf(S, rec) end
  M.rev = M.rev + 1
end

-- From every broadcast: when a flag was last out. A short one is gone again
-- before the lap it was on is done.
function M.sync()
  if not (S and S.live) then return end
  if not host.running() then return M.finish() end
  if race.flag ~= 'green' then S.slowAt = race.time end
end

-- At every line crossing, one that scores nothing too: what was on the lap just
-- driven. The next lap starts from here.
function M.line(rec, measured)
  if not (S and S.live) then return end
  local from = S.from[rec] or { stops = 0, resets = 0 }
  local stops, resets = rec.pitStops or 0, rec.resets or 0
  local note = {
    -- The hundredth: a flag that went as the lap began, and rounding.
    slow = race.flag ~= 'green' or (S.slowAt ~= nil and S.slowAt > race.time - measured + 0.01),
    pit = stops > from.stops or rec.pitSeen == true or rec.pitLane == true,
    reset = resets > from.resets,
  }
  S.from[rec] = { stops = stops, resets = resets }
  -- A pit lane can run through the line: still in it, on the next lap too.
  rec.pitSeen = rec.pitLane == true or nil
  return note
end

-- What a driver's laps come to. A CLEAN lap has a time and no mark; the average
-- is of those alone, and the spread is how far one was from it on average.
local function sum(car)
  local clean, total, off = {}, 0, 0
  for n = 1, car.done do
    local l = car.laps[n]
    if l and l.t > 0 and l.marks == 0 then clean[#clean + 1], total = l.t, total + l.t end
  end
  local avg = #clean > 0 and total / #clean or 0
  for _, t in ipairs(clean) do off = off + math.abs(t - avg) end
  car.clean, car.avg = #clean, math.floor(avg + 0.5)
  car.spread = #clean >= M.SPREAD_FROM and math.floor(off / #clean + 0.5) or nil
end

local function keepLap(car, l)
  if S.kind == 'race' then
    -- The place over the line on this lap: everyone who has done it is ahead.
    l.place = 1
    for _, other in ipairs(S.cars) do
      if other ~= car and other.done >= l.n then l.place = l.place + 1 end
    end
  end
  l.k, car.laps[l.n], car.done = car.k, l, l.n
  if l.t > 0 and (car.best == 0 or l.t < car.best) then car.best = l.t end
  S.log[#S.log + 1] = l
  sum(car)
  M.rev = M.rev + 1
end

-- One lap done. `time` is the driver's game's, nil when it sets none; `measured`
-- the server's, line to line; `note` what M.line gave, with what RM_onLap ruled.
function M.lap(rec, time, measured, note)
  if not (S and S.live) then return end
  local quali = S.kind == 'quali'
  -- Behind a pace car the first crossing ends the pace lap, which is no lap.
  local n = quali and (rec.qualiLaps or 0) + 1 or (rec.currentLap or 0) - (race.racePaceLapRun and 1 or 0)
  if n < 1 then return end
  -- From a standing start. Off a pace lap, or put in part way, it is a lap like
  -- any other; qualifying's out lap never gets here.
  if n == 1 and not quali and not (race.racePaceLapRun or rec.midEntry) then note.start = true end
  local car, marks = carOf(S, rec), 0
  for _, m in ipairs(M.MARKS) do
    if note[m.key] then marks = marks + m.bit end
  end
  car.name, car.pits = host.displayName(rec), rec.pitStops or 0
  keepLap(car, { n = n, t = time and time > 0 and time < math.huge and ms(time) or 0, m = ms(measured),
    marks = marks })
end

-- Laps given (a free pass, laps back, race control) or taken. One given was
-- never driven and says so; one taken is driven again.
function M.moved(rec, laps)
  if not (S and S.live and S.kind == 'race') then return end
  local car = carOf(S, rec)
  for _ = 1, laps do keepLap(car, { n = car.done + 1, t = 0, m = 0, marks = 64 }) end
  if laps < 0 then
    for _ = 1, math.min(-laps, car.done) do
      car.laps[car.done] = nil
      car.done = car.done - 1
    end
    sum(car)
    M.rev = M.rev + 1
  end
end

-- The order a race is classified in now: at its end, and after each late ruling
-- (review.lua).
function M.places()
  if not (S and S.kind == 'race') then return end
  -- Counted here: a heat's classification has the other heats' cars in it too.
  local place = 0
  for _, rec in ipairs(host.raceClassification()) do
    local car = S.byRec[rec]
    if car then
      place = place + 1
      car.place, car.out = place, OUT[rec.status]
    end
  end
  M.rev = M.rev + 1
end

-- As the session closes, after its rulings.
function M.finish()
  if not (S and S.live) then return end
  S.live, S.from, S.stopped = false, {}, race.voided and true or nil
  M.places()
  for rec, car in pairs(S.byRec) do
    car.name, car.pits = host.displayName(rec), rec.pitStops or 0
    car.out = S.kind == 'race' and OUT[rec.status] or nil
    rec.pitSeen = nil
  end
  M.rev = M.rev + 1
end

-- ---------------------------------------------------------------------------
-- The results file
-- ---------------------------------------------------------------------------
local function clock(t) return (t or 0) > 0 and host.fmtLap(t / 1000) or '-' end

-- A lap as the file has it. One that set no time has the server's, to a tenth.
local function cell(l)
  if not l then return '-' end
  local text = l.t > 0 and clock(l.t) or clock(l.m):gsub('(%.%d)%d%d$', '%1')
  return l.marks > 0 and text .. ' ' .. letters(l.marks) or text
end

local function section(put, order, title)
  put('--- %s ---', title)
  put(' Average and spread are of clean laps: timed, and with none of the marks below.')
  put(' The spread is how far a clean lap was from the average, on average.')
  put('%-22s %-5s %-6s %-10s %-10s %s', 'Driver', 'Laps', 'Clean', 'Best', 'Average', 'Spread')
  local width, seen, untimed = 0, {}, false
  for _, car in ipairs(order) do
    put('%-22s %-5d %-6d %-10s %-10s %s', car.name, car.done, car.clean, clock(car.best), clock(car.avg),
      car.spread and string.format('%.3f', car.spread / 1000) or '-')
    for n = 1, car.done do
      local l = car.laps[n]
      width = math.max(width, #cell(l))
      if l then
        untimed = untimed or (l.t == 0 and l.m > 0)
        for i, m in ipairs(M.MARKS) do seen[i] = seen[i] or has(l.marks, m) end
      end
    end
  end
  put('')
  local key = {}
  for i, m in ipairs(M.MARKS) do
    if seen[i] then key[#key + 1] = m.letter .. ' ' .. m.says end
  end
  if #key > 0 then put(' Marks: %s.', table.concat(key, ', ')) end
  if untimed then put(' A time to a tenth is from the server\'s clock: that lap set no lap time.') end
  for _, car in ipairs(order) do
    if car.done > 0 then put('%s', car.name) end
    for from = 1, car.done, M.PER_LINE do
      local row = {}
      for n = from, math.min(from + M.PER_LINE - 1, car.done) do
        row[#row + 1] = string.format('%-' .. width .. 's', cell(car.laps[n]))
      end
      put('  %-5s%s', from .. ':', (table.concat(row, '  '):gsub('%s+$', '')))
    end
  end
  put('')
end

local function chart(put, order, last)
  put('--- LAP CHART ---')
  put(' Each driver\'s place over the line at the end of each lap.')
  for from = 1, last, M.PER_CHART do
    local to = math.min(from + M.PER_CHART - 1, last)
    local head = string.format('%-22s %-5s', 'Lap', from == 1 and 'Grid' or '')
    for n = from, to do head = head .. string.format('%4d', n) end
    put('%s', head)
    for _, car in ipairs(order) do
      if car.done >= from or from == 1 then
        local row = string.format('%-22s %-5s', car.name, from == 1 and car.grid and 'P' .. car.grid or '')
        for n = from, math.min(to, car.done) do
          row = row .. string.format('%4s', car.laps[n] and car.laps[n].place or '')
        end
        put('%s', (row:gsub('%s+$', '')))
      end
    end
    put('')
  end
end

-- `list`'s cars in its order, then any other with a lap in the session. And how
-- many `list` named.
local function ordered(s, list)
  local out, seen = {}, {}
  for _, rec in ipairs(list) do
    local car = carIn(s, rec)
    if car and not seen[car] then
      seen[car] = true
      out[#out + 1] = car
    end
  end
  local known = #out
  for _, car in ipairs(s.cars) do
    if not seen[car] and car.done > 0 then out[#out + 1] = car end
  end
  return out, known
end

local function latest(kind)
  for _, s in ipairs(M.sessions) do
    if s.kind == kind then return s end
  end
end

local function longest(s)
  local n = 0
  for _, car in ipairs(s.cars) do n = math.max(n, car.done) end
  return n
end

-- The lines for the race just closed, and for the qualifying before it in the
-- first file after it, a corrected copy of that one too (review.lua): every
-- heat's would repeat it otherwise. `quali` and `final` are the two
-- classifications. Nothing for a session of one lap, which has it in the tables
-- already.
function M.results(quali, final)
  local lines = {}
  local function put(...) lines[#lines + 1] = string.format(...) end
  local q = latest('quali')
  if q and not q.live and (not q.filed or q.filed == S) and longest(q) > 1 then
    local order, known = ordered(q, quali)
    -- None of them known: that qualifying went with a Reset.
    if known > 0 then
      -- By best lap: the classification handed over is the grid's order.
      table.sort(order, function (a, b)
        if (a.best > 0) ~= (b.best > 0) then return a.best > 0 end
        if a.best ~= b.best then return a.best < b.best end
        return a.k < b.k
      end)
      section(put, order, 'QUALIFYING LAPS')
      q.filed = S or true
    end
  end
  if S and S.kind == 'race' and longest(S) > 1 then
    local order = ordered(S, final)
    section(put, order, 'LAP TIMES')
    chart(put, order, longest(S))
  end
  return lines
end

-- One driver's laps for the League Manager (prm-results/1): [n] is lap n. nil
-- without any. `kind` is 'quali' or 'race'. A lap that set no time has the
-- server's; 0 is one given, not driven.
function M.league(rec, kind)
  local s = latest(kind)
  local car = s and carIn(s, rec)
  if not car or car.done == 0 then return nil end
  local times, marks, places = {}, {}, {}
  for n = 1, car.done do
    local l = car.laps[n] or { t = 0, m = 0, marks = 0 }
    times[n], marks[n], places[n] = l.t > 0 and l.t or l.m, letters(l.marks), l.place or 0
  end
  return {
    lap_times_ms = times, lap_marks = marks, lap_places = kind == 'race' and places or nil,
    clean_laps = car.clean, avg_lap_ms = car.clean > 0 and car.avg or nil, spread_ms = car.spread,
  }
end

-- ---------------------------------------------------------------------------
-- The panel
-- ---------------------------------------------------------------------------
-- RM_LapsRequest, from anyone: { id, have, rev }. `id` is the session the panel
-- shows (0: the newest), `have` how many of its laps it holds, `rev` the count
-- it was last given. Answered with the laps it lacks, a page at a time, and not
-- at all when it has everything.
function M.request(pid, raw)
  local ok, d = pcall(Util.JsonDecode, raw or '')
  if not ok or type(d) ~= 'table' then d = {} end
  local id, have = tonumber(d.id) or 0, math.floor(tonumber(d.have) or 0)
  local s
  for _, x in ipairs(M.sessions) do
    if x.id == id then s = x end
  end
  -- The newest, for one that is gone.
  if not s then s, have = M.sessions[1], 0 end
  if s and (have < 0 or have > #s.log) then have = 0 end
  if tonumber(d.rev) == M.rev and (not s or (s.id == id and have == #s.log)) then return end

  local now, a = os.time(), asked[pid]
  if not a or a.at ~= now then
    a = { at = now, n = 0 }
    asked[pid] = a
  end
  a.n = a.n + 1
  if a.n > M.ASKS then return end

  local list, cars, rows, recs = {}, {}, {}, {}
  for i, x in ipairs(M.sessions) do
    list[i] = { id = x.id, kind = x.kind, name = x.name, track = x.track, at = x.at,
      live = x.live or nil, stopped = x.stopped }
  end
  if s and s.live then
    for rec, car in pairs(s.byRec) do recs[car] = rec end
  end
  local me = host.players[pid] and host.displayName(host.players[pid]) or nil
  for i, car in ipairs(s and s.cars or {}) do
    local rec = recs[car]
    if rec then car.name = host.displayName(rec) end
    cars[i] = { k = car.k, name = car.name, you = car.name == me or nil, grid = car.grid,
      laps = car.done, best = car.best, clean = car.clean, avg = car.avg, spread = car.spread,
      pits = rec and rec.pitStops or car.pits,
      place = s.kind == 'race' and (rec and rec.position or car.place) or nil,
      out = s.kind == 'race' and (rec and OUT[rec.status] or car.out) or nil }
  end
  for i = have + 1, s and math.min(have + M.PAGE, #s.log) or 0 do
    local l, r = s.log[i], #rows
    rows[r + 1], rows[r + 2], rows[r + 3] = l.k, l.n, l.t
    rows[r + 4], rows[r + 5], rows[r + 6] = l.m, l.marks, l.place or 0
  end
  MP.TriggerClientEvent(pid, 'RM_Laps', Util.JsonEncode({
    rev = M.rev, sessions = list, id = s and s.id or 0, from = have, total = s and #s.log or 0,
    cars = cars, rows = rows,
  }))
end

function M.init(h)
  host, race = h, h.race
  S, M.sessions, asked = nil, {}, {}
  M.rev = M.rev + 1
  function RM_onLapsRequest(pid, raw) M.request(pid, raw) end
end

return M
