-- PhoenixRM: LAP RECORDS, a persistent leaderboard per map and layout.
--
-- Each driver's best lap of every qualifying and race session goes on the board
-- for the saved layout that session ran on. One row per driver, fastest first.
--
-- NOTHING GLOBAL AT FILE SCOPE. "records" sorts after "main", so BeamMP runs
-- this file on its own after main.lua has loaded it, and a file-scope handler
-- would replace the initialised one. The RM_Records* globals come from init().
--
-- THE FILE IS THE TRUTH, not memory. Every read opens it, and every write reads
-- it first, so an admin's hand edit shows up the next time the board is opened
-- and is never written over with an older copy. A file that does not parse is
-- never written at all: the session's laps are dropped instead, and logged.
--
-- Scored ONCE per session, from finishSession. Nothing here runs while cars
-- are on track in a session.
--
-- PRACTICE TIMES are a second set of boards (`kind` 'practice', nil is the
-- sessions'), in Lap Records/Practice/<map>.json. Practice is timed on the
-- client, which sends each lap on a saved circuit as it is driven
-- (M.practiceLap); only a driver's personal best writes the file.

local M = {}
local host

-- Data/Lap Records/<map>.json, beside Race Layout and Derby Arena.
M.FOLDER = 'Lap Records'
M.PRACTICE_FOLDER = 'Practice'
M.KEEP = 100     -- rows kept per layout
M.SHOW = 50      -- rows sent to the panel
M.MAX_LAYOUT_NAME = 40
M.PRACTICE_MIN = 5    -- seconds: shorter is no lap of a saved circuit
M.PRACTICE_GAP = 3    -- seconds between two practice laps from one driver

local function dir(kind)
  local d = host.DATA_DIR .. '/' .. M.FOLDER
  if kind == 'practice' then d = d .. '/' .. M.PRACTICE_FOLDER end
  return d
end

-- Named the way Race Layout names its files, so a map's two files match.
function M.fileFor(map, kind)
  local safe = tostring(map or 'unknown'):gsub('[^%w%-_%.]', '_')
  if safe == '' then safe = 'unknown' end
  return dir(kind) .. '/' .. safe .. '.json'
end

-- The kind a message names: 'practice', or nil for the sessions' boards.
local function kindOf(data)
  return data.kind == 'practice' and 'practice' or nil
end

local function trim(s)
  return (tostring(s):gsub('^%s+', ''):gsub('%s+$', ''))
end

-- To the millisecond: the client reports more digits than anyone can drive to,
-- and a tie that differs in the ninth place is not a win.
local function ms(t) return math.floor(t * 1000 + 0.5) / 1000 end

-- One row from the file. Scalar fields nobody here knows about (a "note" an
-- admin typed in) are kept, so a rewrite does not strip them.
local function clean(e)
  if type(e) ~= 'table' then return nil end
  local t = tonumber(e.time)
  local driver = type(e.driver) == 'string' and trim(e.driver) or ''
  if not t or t ~= t or t <= 0 or t == math.huge or driver == '' then return nil end
  local row = {}
  for k, v in pairs(e) do
    local kind = type(v)
    if type(k) == 'string' and (kind == 'string' or kind == 'number' or kind == 'boolean') then
      row[k] = v
    end
  end
  row.driver, row.time = driver, ms(t)
  return row
end

local function find(board, driver)
  local key = driver:lower()
  for i, row in ipairs(board.laps) do
    if row.driver:lower() == key then return row, i end
  end
end

-- Faster replaces slower; a slower lap for a driver already on the board is
-- ignored. True when it went on, and the lap it replaced.
local function put(board, row)
  local have, i = find(board, row.driver)
  if have and have.time <= row.time then return false end
  if i then board.laps[i] = row else board.laps[#board.laps + 1] = row end
  return true, have
end

-- Fastest first. A tie goes to whoever set it first, as a record should.
local function settle(board)
  table.sort(board.laps, function (a, b)
    if a.time ~= b.time then return a.time < b.time end
    return tostring(a.date or '') < tostring(b.date or '')
  end)
  for i = #board.laps, M.KEEP + 1, -1 do board.laps[i] = nil end
end

-- { [lower layout name] = { name, laps } }, plus whether it is safe to write.
-- false only for a file that exists and does not parse.
function M.read(map, kind)
  local path = M.fileFor(map, kind)
  local f = io.open(path, 'r')
  if not f then return {}, true end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(host.jsonParse, text)
  if not ok or type(data) ~= 'table' then
    print('[PhoenixRM] Could not parse ' .. path .. ': lap records on this map are '
      .. 'not shown or saved until it is fixed. It is left exactly as it is.')
    return {}, false
  end
  local boards = {}
  for name, laps in pairs(type(data.layouts) == 'table' and data.layouts or {}) do
    if type(name) == 'string' and trim(name) ~= '' and type(laps) == 'table' then
      local key = trim(name):lower()
      boards[key] = boards[key] or { name = trim(name), laps = {} }
      for _, e in ipairs(laps) do
        local row = clean(e)
        if row then put(boards[key], row) end
      end
      settle(boards[key])
    end
  end
  return boards, true
end

-- A map with no records left loses its file, as a map with no layouts does.
function M.write(map, boards, kind)
  local layouts, any = {}, false
  for _, b in pairs(boards) do
    if #b.laps > 0 then layouts[b.name] = b.laps; any = true end
  end
  local path = M.fileFor(map, kind)
  if not any then
    host.removeFile(path)
    return true
  end
  host.makeDirectory(host.DATA_DIR)
  host.makeDirectory(dir())
  if kind then host.makeDirectory(dir(kind)) end
  local status, err = host.writeFile(path, host.jsonStringify({
    version = 1, map = map, layouts = layouts }))
  if not status then
    print('[PhoenixRM] Failed to write ' .. path .. ': ' .. tostring(err))
    return false
  end
  return true
end

-- ---------------------------------------------------------------------------
-- To the panel
-- ---------------------------------------------------------------------------
-- The board asked for, else the loaded layout's, else the first with records.
-- `exact` names the board even when it is empty: a board just cleared has to
-- reach the people looking at it as empty, not as some other layout.
local function payload(map, boards, want, ok, exact, kind)
  local list = {}
  for _, b in pairs(boards) do
    if #b.laps > 0 then
      list[#list + 1] = { name = b.name, count = #b.laps,
        time = b.laps[1].time, driver = b.laps[1].driver }
    end
  end
  table.sort(list, function (a, b) return a.name:lower() < b.name:lower() end)

  local loaded = type(host.race.layout) == 'table' and host.race.layout.name or nil
  local pickName = exact and want or nil
  for _, name in ipairs({ want or false, loaded or false }) do
    if name and not pickName and (boards[name:lower()] or (loaded and name:lower() == loaded:lower())) then
      pickName = name
    end
  end
  pickName = pickName or (list[1] and list[1].name)
  local board = pickName and boards[pickName:lower()]

  local rows = {}
  for i = 1, math.min(board and #board.laps or 0, M.SHOW) do
    local e = board.laps[i]
    rows[i] = { pos = i, driver = e.driver, time = e.time, car = e.car,
      date = e.date, session = e.session }
  end
  return {
    map = map, mapLabel = host.mapLabel(map), loaded = loaded,
    layouts = list,
    layout = board and board.name or pickName,
    laps = rows, total = board and #board.laps or 0,
    kind = kind or 'session',
    file = M.fileFor(map, kind):sub(#host.DATA_DIR + 2),
    error = not ok and 'The ' .. (kind and 'practice times' or 'lap records') .. ' file for this map '
      .. 'could not be read. Fix it or delete it on the server: nothing is written over it.' or nil,
  }
end

local function send(target, want, changed, kind)
  local map = host.getCurrentMap()
  local boards, ok = M.read(map, kind)
  local out = payload(map, boards, want, ok, changed, kind)
  out.changed = changed or nil
  MP.TriggerClientEvent(target, 'RM_Records', Util.JsonEncode(out))
end

local function decode(raw)
  local ok, data = pcall(Util.JsonDecode, raw or '')
  if ok and type(data) == 'table' then return data end
  return {}
end

local function layoutArg(data)
  local name = type(data.layout) == 'string' and trim(data.layout) or ''
  if name == '' or #name > M.MAX_LAYOUT_NAME then return nil end
  return name
end

-- Anyone: the board is public.
function M.request(pid, raw)
  local data = decode(raw)
  send(pid, layoutArg(data), nil, kindOf(data))
end

-- ---------------------------------------------------------------------------
-- Practice times
-- ---------------------------------------------------------------------------
local lastPractice = {}   -- [pid] = os.time() of the last lap taken

-- One practice lap, { layout, lapTime }, sent by the client at the line. Only
-- between sessions, only on a circuit saved on this map; the client sends
-- none for a track drifted from the saved copy or with its tires switched off.
function M.practiceLap(pid, raw)
  local rec = host.players[pid]
  if not rec or not host.idle() then return end
  local now = os.time()
  if lastPractice[pid] and now - lastPractice[pid] < M.PRACTICE_GAP then return end
  local data = decode(raw)
  local name, t = layoutArg(data), tonumber(data.lapTime)
  if not name or not t or t ~= t or t < M.PRACTICE_MIN or t == math.huge then return end
  local layout = host.findLayout(name)
  if not layout or layout.pointToPoint == true then return end
  lastPractice[pid] = now

  local map = host.getCurrentMap()
  local boards, ok = M.read(map, 'practice')
  if not ok then return end
  local key = layout.name:lower()
  local board = boards[key] or { name = layout.name, laps = {} }
  boards[key] = board
  local row = { driver = host.displayName(rec), time = ms(t), date = os.date('%Y-%m-%d'),
    session = 'practice', car = rec.carLabel }
  if not put(board, row) then return end
  settle(board)
  if not M.write(map, boards, 'practice') then return end
  local _, pos = find(board, row.driver)
  print(string.format('[PhoenixRM] Practice times, %s "%s": %s %s, P%s of %d',
    map, board.name, row.driver, host.fmtLap(row.time), tostring(pos or '-'), #board.laps))
  send(-1, board.name, true, 'practice')
end

-- ---------------------------------------------------------------------------
-- Scoring a session
-- ---------------------------------------------------------------------------
-- `kind` is 'quali' or 'race'. raceBest is the session's best TIMED lap in both:
-- a qualifying out lap and a race's standing first lap never set one. Returns
-- what M.rule needs to put it right after a late ruling, or nil.
function M.onSession(kind)
  local layout = host.race.layout
  if type(layout) ~= 'table' or type(layout.name) ~= 'string' then
    print('[PhoenixRM] Lap records: no saved layout is loaded, so this session sets none')
    return
  end
  -- A circuit run as a sprint times something else, so it cannot share a board.
  if (host.race.pointToPoint == true) ~= (layout.pointToPoint == true) then
    print('[PhoenixRM] Lap records: "' .. layout.name .. '" was run '
      .. (host.race.pointToPoint and 'point to point' or 'as a circuit')
      .. ', not as saved, so this session sets none')
    return
  end

  local date = os.date('%Y-%m-%d')
  local laps = {}
  for _, rec in pairs(host.players) do
    local t = tonumber(rec.raceBest)
    if t and t > 0 then
      -- Disqualified is out of the classification, and off the board with it.
      laps[#laps + 1] = { pid = rec.id, away = rec.away, counts = rec.status ~= 'dsq', row = {
        driver = host.displayName(rec), time = ms(t), date = date, session = kind,
        car = rec.bestCar or rec.carLabel,
      } }
    end
  end
  if #laps == 0 then return end

  local map = host.getCurrentMap()
  local boards, ok = M.read(map)
  if not ok then
    print('[PhoenixRM] Lap records from this session were NOT saved: '
      .. M.fileFor(map) .. ' does not parse')
    return
  end
  local key = layout.name:lower()
  local board = boards[key] or { name = layout.name, laps = {} }
  boards[key] = board
  local was = board.laps[1]
  local held = { map = map, name = layout.name, laps = laps }

  local improved = {}
  for _, l in ipairs(laps) do
    if l.counts then
      l.on, l.was = put(board, l.row)
      if l.on then improved[#improved + 1] = l end
    end
  end
  if #improved == 0 then return held end
  settle(board)
  if not M.write(map, boards) then return end

  local top = board.laps[1]
  local record = top and (not was or top.time < was.time)
  if record then
    local before = was and (' (was ' .. host.fmtLap(was.time) .. ', ' .. was.driver .. ')')
      or ' (the first on this track)'
    MP.SendChatMessage(-1, string.format('[PhoenixRM] NEW LAP RECORD on "%s": %s %s%s',
      board.name, top.driver, host.fmtLap(top.time), before))
  end
  for _, l in ipairs(improved) do
    local _, pos = find(board, l.row.driver)
    if pos and not l.away and not (record and pos == 1) then
      MP.SendChatMessage(l.pid, string.format(
        '[PhoenixRM] Your best on "%s": %s, P%d of %d on the lap records.',
        board.name, host.fmtLap(l.row.time), pos, #board.laps))
    end
  end
  print(string.format('[PhoenixRM] Lap records, %s "%s": %d improved, %d on the board',
    map, board.name, #improved, #board.laps))
  send(-1, board.name, true)
  return held
end

-- After a late ruling on the race `held` is from (review.lua): counts[pid] is
-- whether that driver's lap stands. A disqualified driver's comes off and the
-- lap it replaced goes back; a reinstated one's goes on. Only while the board
-- still shows that lap: a faster one may have been set since.
function M.rule(held, counts)
  local moved = {}
  for _, l in ipairs(held.laps) do
    if counts[l.pid] ~= nil and counts[l.pid] ~= l.counts then moved[#moved + 1] = l end
  end
  if #moved == 0 then return end
  local boards, ok = M.read(held.map)
  if not ok then return end
  local key = held.name:lower()
  local board = boards[key] or { name = held.name, laps = {} }
  boards[key] = board
  local was, changed = board.laps[1], false
  for _, l in ipairs(moved) do
    l.counts = counts[l.pid]
    if l.counts then
      l.on, l.was = put(board, l.row)
      changed = changed or l.on
    elseif l.on then
      local have, i = find(board, l.row.driver)
      if have and have.time == l.row.time and have.date == l.row.date then
        if l.was then board.laps[i] = l.was else table.remove(board.laps, i) end
        changed = true
      end
      l.on = false
    end
  end
  if not changed then return end
  settle(board)
  if not M.write(held.map, boards) then return end
  local top = board.laps[1]
  if (top and top.driver) ~= (was and was.driver) or (top and top.time) ~= (was and was.time) then
    MP.SendChatMessage(-1, top and string.format('[PhoenixRM] The lap record on "%s" is now %s %s.', board.name,
      top.driver, host.fmtLap(top.time)) or string.format('[PhoenixRM] "%s" has no lap record now.', board.name))
  end
  print(string.format('[PhoenixRM] Lap records, %s "%s": put right after a ruling', held.map, board.name))
  send(-1, board.name, true)
end

-- ---------------------------------------------------------------------------
-- Admin: clearing (full admin only, there is no undo)
-- ---------------------------------------------------------------------------
local function editable(pid, kind)
  local map = host.getCurrentMap()
  local boards, ok = M.read(map, kind)
  if not ok then
    MP.SendChatMessage(pid, '[PhoenixRM] ' .. M.fileFor(map, kind)
      .. ' does not parse, so it cannot be changed from here. Fix it on the server.')
    return nil
  end
  return map, boards
end

function M.clear(pid, raw)
  if not host.requireFull(pid) then return end
  local data = decode(raw)
  local name, kind = layoutArg(data), kindOf(data)
  if not name then return end
  local map, boards = editable(pid, kind)
  if not map then return end
  local board = boards[name:lower()]
  if not board then return send(pid, name, nil, kind) end
  boards[name:lower()] = nil
  if not M.write(map, boards, kind) then return send(pid, name, nil, kind) end
  local msg = string.format('[PhoenixRM] %s for "%s" cleared by %s (%d time%s)',
    kind and 'Practice times' or 'Lap records',
    board.name, MP.GetPlayerName(pid) or pid, #board.laps, #board.laps == 1 and '' or 's')
  MP.SendChatMessage(-1, msg)
  print(msg)
  send(-1, board.name, true, kind)
end

-- One row, for a lap that should not stand.
function M.remove(pid, raw)
  if not host.requireFull(pid) then return end
  local data = decode(raw)
  local name, kind = layoutArg(data), kindOf(data)
  local driver = type(data.driver) == 'string' and trim(data.driver) or ''
  if not name or driver == '' then return end
  local map, boards = editable(pid, kind)
  if not map then return end
  local board = boards[name:lower()]
  if not board then return send(pid, name, nil, kind) end
  -- Not `board and find(...)`: `and` keeps only the first return value.
  local row, i = find(board, driver)
  if not row then return send(pid, name, nil, kind) end
  table.remove(board.laps, i)
  if not M.write(map, boards, kind) then return send(pid, name, nil, kind) end
  local msg = string.format('[PhoenixRM] %s removed %s %s from the "%s" %s',
    MP.GetPlayerName(pid) or pid, row.driver, host.fmtLap(row.time), board.name,
    kind and 'practice times' or 'lap records')
  MP.SendChatMessage(-1, msg)
  print(msg)
  send(-1, board.name, true, kind)
end

function M.init(h)
  host = h
  M.host = h
  function RM_onRecordsRequest(pid, raw) M.request(pid, raw) end
  function RM_onRecordsClear(pid, raw) M.clear(pid, raw) end
  function RM_onRecordsRemove(pid, raw) M.remove(pid, raw) end
  function RM_onPracticeLap(pid, raw) M.practiceLap(pid, raw) end
end

return M
