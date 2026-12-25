-- PhoenixRM: AFTER THE RACE (docs/REFERENCE.md, "After the race"): results that
-- stay provisional for a while, race control's late rulings, and the reports
-- drivers send it.
--
-- AT THE FLAG M.open COPIES THE RACE: every record's fields, and what the
-- results file and the posts read off `race`. A late ruling is worked out on the
-- copy, never on the live race, which moves on: the next race's rules are set,
-- drivers leave, and a player who joins is given a leaver's id.
--
-- TWO IDS, NEVER MIXED: `d.id` is the driver's at the flag, which the copy, the
-- rulings and race control's strip go by. `d.rec.id` is where they are now, for
-- anything sent to them or by them. Another connection moves only the second.
--
-- THE RESULT IS THE COPY PLUS THE RULINGS, worked out again from the start each
-- time, so any ruling can be undone. M.with then stands the copy in for the live
-- race while main.lua's own builders run again, so a corrected result is made
-- exactly as the first one was.
--
-- OFF AS SHIPPED: reviewMinutes 0 is final at the flag, driverReports is off. A
-- late ruling needs neither, and is possible until the next grid, qualifying or
-- reset.
--
-- Loaded through race.optional and installed through M.init, like prlm.lua: the
-- RM_* globals are defined there, not at file scope.

local M = {}
local host, race, players

M.MORE        = 5    -- minutes that More time adds
M.LONGEST     = 120  -- and the most that can be left
M.LEAGUE_WAIT = 120  -- seconds from the last correction to the League Manager's copy of it
M.MAX_RULINGS = 100
M.GAP         = 10   -- seconds between two reports from one driver
M.EACH        = 5    -- reports from one driver in a race
M.MAX_REPORTS = 60   -- and from everyone
M.NOTE        = 80   -- characters of a report's text

M.KEYS = { 'reviewMinutes', 'driverReports' }

local S = nil        -- the finished race, until the next session
local R = nil        -- the reports on the race under way, or on that one

local ticking = false
local function timerOn()
  if ticking then return end
  ticking = true
  MP.CreateEventTimer('RM_ReviewTick', 1000)
end
-- Not only when `ticking`: a plugin reload leaves the old timer running.
local function timerOff()
  ticking = false
  MP.CancelEventTimer('RM_ReviewTick')
end

-- ---------------------------------------------------------------------------
-- The copy, and standing it in for the live race
-- ---------------------------------------------------------------------------
local function copy(t)
  local out = {}
  for k, v in pairs(t) do out[k] = v end
  return out
end

local function fill(t, from)
  for k in pairs(t) do t[k] = nil end
  for k, v in pairs(from) do t[k] = v end
end

-- A record's own buffers: no result reads them.
local NOT_KEPT = { wire = true, splits = true }

local function fieldsOf(rec)
  local f = {}
  for k, v in pairs(rec) do
    if not NOT_KEPT[k] then f[k] = v end
  end
  -- Scored in place by the next session.
  if type(rec.hit) == 'table' then f.hit = copy(rec.hit) end
  return f
end

-- `race` also holds functions and whole modules: plain values, and these.
local TABLES = { 'stewardLog', 'cautionPasses', 'cautionPits', 'lapCredits', 'cautionRulesUsed',
  'pitStopRun', 'layout' }

local function raceFields()
  local t = {}
  for k, v in pairs(race) do
    local kind = type(v)
    if kind == 'number' or kind == 'string' or kind == 'boolean' then t[k] = v end
  end
  for _, k in ipairs(TABLES) do t[k] = race[k] end
  return t
end

-- Runs fn with the finished race in place of the live one, and always puts the
-- live one back. The SAME record tables, refilled: whatever is keyed by a record
-- still finds it. Nothing may be broadcast meanwhile (race.standIn, which
-- broadcastState checks).
function M.with(fn)
  local live, recs, firsts = copy(players), {}, copy(host.lapFirsts)
  for _, d in ipairs(S.drivers) do recs[d.rec] = copy(d.rec) end
  local fields = raceFields()
  local hits = race.hitsHold and race.hitsHold(S.hits)

  fill(players, {})
  for _, d in ipairs(S.drivers) do
    fill(d.rec, d.now)
    players[d.id] = d.rec
  end
  fill(host.lapFirsts, S.firsts)
  for k in pairs(fields) do race[k] = nil end
  for k, v in pairs(S.race) do race[k] = v end
  race.standIn = true

  local ok, out = pcall(fn)

  for k in pairs(raceFields()) do race[k] = nil end
  for k, v in pairs(fields) do race[k] = v end
  fill(host.lapFirsts, firsts)
  for rec, was in pairs(recs) do fill(rec, was) end
  fill(players, live)
  if race.hitsHold then race.hitsHold(hits) end
  if not ok then error(out, 0) end
  return out
end

-- The live record of a driver, while the board still has it.
local function liveOf(d)
  return players[d.rec.id] == d.rec and d.rec or nil
end

local function driverOf(rec)
  for _, d in ipairs(S and S.drivers or {}) do
    if d.rec == rec then return d end
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- The rulings
-- ---------------------------------------------------------------------------
local function lapsOf(f)
  return host.lapsDone(f)
end

-- Every ruling must do nothing, not fail, where the one before it was withdrawn.
local function apply(f, r)
  if r.kind == 'time' then
    if r.value > 0 then
      f.penaltySeconds = (f.penaltySeconds or 0) + r.value
      return
    end
    -- Off the penalty seconds first, then a missed stop's, never below none:
    -- as race.adjustPenalty takes it off during the race.
    local pen, pit = f.penaltySeconds or 0, f.pitStopPenalty or 0
    local fromPen = math.min(-r.value, pen)
    f.penaltySeconds = pen - fromPen
    f.pitStopPenalty = math.max(pit - (-r.value - fromPen), 0)
    if f.penaltySeconds < 0.05 then f.penaltySeconds = 0 end
    if f.pitStopPenalty < 0.05 then f.pitStopPenalty = 0 end
  elseif r.kind == 'lap' then
    local was = lapsOf(f)
    f.lapsDone = math.min(math.max(was + r.value, 0), S.most)
    -- The board counts on this one.
    f.currentLap = (f.currentLap or 0) + f.lapsDone - was
  elseif r.kind == 'dq' then
    f.status, f.outReason = 'dsq', 'Disqualified - ' .. (r.reason or 'Race Control')
  elseif r.kind == 'reinstate' and f.status == 'dsq' then
    -- A car that took the flag is a finisher again; one sent off the track by
    -- the disqualification did not finish.
    if f.finishTime then
      f.status, f.outReason = 'finished', nil
    else
      f.status, f.outReason = 'dnf', 'DNF - Reinstated'
    end
  end
end

-- The whole result again, from the copy.
local function workOut()
  local log = copy(S.log)
  for _, d in ipairs(S.drivers) do d.now = copy(d.base) end
  for _, r in ipairs(S.rulings) do
    apply(S.byId[r.pid].now, r)
    log[#log + 1] = { after = true, name = r.name, what = r.what }
  end
  S.race.stewardLog = log
  M.with(function ()
    host.place()
    if (race.heatCount or 0) > 0 and (race.heatCurrent or 0) > 0 then race.heatResult() end
    for _, d in ipairs(S.drivers) do
      d.now, d.place, d.name = fieldsOf(d.rec), nil, host.displayName(d.rec)
    end
    for i, rec in ipairs(host.classification()) do S.byId[rec.id].place = i end
    if race.lapsPlaces then race.lapsPlaces() end
  end)
end

local function inHeat()
  return (S.race.heatCount or 0) > 0 and (S.race.heatCurrent or 0) > 0
end

-- The rulings changed by `change`, and the result worked out again. A fault
-- leaves them as they were. In a heat, says who that moves in or out of the
-- feature.
local function rework(change)
  local before, through = copy(S.rulings), {}
  for _, d in ipairs(S.drivers) do through[d] = d.now.transferred == true end
  change()
  local ok, err = pcall(workOut)
  if not ok then
    S.rulings = before
    workOut()
    error(err, 0)
  end
  local moved = {}
  for _, d in ipairs(S.drivers) do
    local now = d.now.transferred == true
    if inHeat() and now ~= through[d] then
      moved[#moved + 1] = d.name .. (now and ' now transfers' or ' no longer transfers')
    end
  end
  return #moved > 0 and string.format('[PhoenixRM] HEAT %d: %s.', S.race.heatCurrent, table.concat(moved, ', '))
    or nil
end

-- What a ruling may be on this driver: the value and how it is said, or nil and
-- why not.
local CHECK = {}

function CHECK.time(d, data, tail)
  local f = d.now
  if f.status == 'dsq' then return nil, d.name .. ' is disqualified' end
  if f.status ~= 'finished' then return nil, d.name .. ' did not finish, so has no race time to change' end
  local n = tonumber(data.seconds)
  if not n or n ~= n or math.abs(n) > 600 then return nil, 'add or remove 0.1 to 600 seconds' end
  n = (n < 0 and -1 or 1) * math.floor(math.abs(n) * 10 + 0.5) / 10
  if n == 0 then return nil, 'add or remove 0.1 to 600 seconds' end
  if n > 0 then return n, string.format('+%.1fs time penalty%s', n, tail) end
  local on = (f.penaltySeconds or 0) + (f.pitStopPenalty or 0)
  if on <= 0 then return nil, d.name .. ' has no time penalty to take off' end
  n = -math.min(-n, on)
  return n, string.format('-%.1fs time penalty removed%s', -n, tail)
end

function CHECK.lap(d, data, tail)
  local f = d.now
  if S.race.pointToPoint then return nil, 'a point-to-point stage has no laps to give' end
  if f.status == 'dsq' then return nil, d.name .. ' is disqualified' end
  if f.status ~= 'finished' then return nil, d.name .. ' did not finish' end
  local n = tonumber(data.laps)
  if not n or n ~= n or n == 0 or n ~= math.floor(n) or math.abs(n) > 10 then
    return nil, 'give or take 1 to 10 laps'
  end
  local laps = lapsOf(f) + n
  if laps > S.most then return nil, d.name .. ' cannot have more laps than the most anyone ran' end
  if laps < (S.race.racePaceLapRun and 1 or 0) then return nil, d.name .. ' has not that many laps to take' end
  return n, string.format('%s%d lap%s%s', n > 0 and '+' or '-', math.abs(n), math.abs(n) == 1 and '' or 's', tail)
end

function CHECK.dq(d, data, tail, reason)
  if d.now.status == 'dsq' then return nil, d.name .. ' is already disqualified' end
  return true, 'disqualified: ' .. (reason or 'Race Control')
end

function CHECK.reinstate(d, data, tail)
  if d.now.status ~= 'dsq' then return nil, d.name .. ' is not disqualified' end
  return true, 'reinstated' .. tail
end

-- ---------------------------------------------------------------------------
-- Everywhere the result goes
-- ---------------------------------------------------------------------------
-- What the panel and the drivers' own rows show. Only a record that still holds
-- this race's result: a driver may be spectating by now, or gone.
local OVER = { finished = true, dnf = true, dsq = true }
local SHOWN = { 'status', 'outReason', 'penaltySeconds', 'pitStopPenalty', 'lapsDone', 'currentLap',
  'heatPos', 'transferred' }

local function writeBack()
  local heat = inHeat()
  for _, d in ipairs(S.drivers) do
    local rec = liveOf(d)
    if rec and OVER[rec.status] then
      for _, k in ipairs(SHOWN) do rec[k] = d.now[k] end
      -- The feature's grid is drawn from these, for a driver who reconnects too.
      if heat then host.rememberIdentity(rec) end
    end
  end
end

local function afterLines()
  local out = {}
  for _, r in ipairs(S.rulings) do out[#out + 1] = r.name .. ' ' .. r.what end
  return out
end

-- To the League Manager, which files every send as a new entry for staff to
-- read: once when the results are final, and once more for a correction. Until
-- then its copy waits on the server (prlm.lua).
local function league(hold)
  if not race.prlmSession then return end
  local again = nil
  if S.sent and not hold then
    S.corrections = (S.corrections or 0) + 1
    again = S.corrections
  elseif S.sent then
    again = (S.corrections or 0) + 1
  end
  if not hold then S.sent, S.leagueAt = true, nil end
  race.prlmSession('race', { reason = S.reason, file = S.out and S.out.path, name = S.out and S.out.name,
    restart = S.out and S.out.appended, post = S.post, hold = hold, corrected = again })
end

-- The word for these results, or nil for a race nobody has ruled on where they
-- are final at the flag.
local function standing()
  if S.state == 'provisional' then return 'provisional' end
  return S.corrected and 'corrected' or S.minutes > 0 and 'final' or nil
end

-- The same results again: the cup, the server's file and the admins' copies,
-- Discord, the League Manager. `ruled`: a ruling moved them, not only the clock.
local function publish(ruled)
  M.with(function ()
    -- One failing must not cost the others.
    if ruled and S.cup then
      local ok, still = pcall(race.cupRescore, S.cup)
      if not ok then
        print('[PhoenixRM] After the race: the cup was not scored again: ' .. tostring(still))
      elseif not still then
        S.cup = nil
        race.tellRaceControl('[PhoenixRM] Race control: the cup has changed since this race, so its points '
          .. 'stay as they are.')
      end
    end
    local ok, out = pcall(host.again, S.out, S.cup)
    if ok then S.out = out
    else print('[PhoenixRM] After the race: the results file was not written again: ' .. tostring(out)) end
    if race.discordPost then
      race.discordPost('race', { reason = S.reason, file = S.out and S.out.path, post = S.post,
        results = S.out and { name = S.out.name, text = S.out.text }, standing = standing(), ends = S.ends,
        after = afterLines() })
    end
    league(S.state == 'provisional' or S.leagueAt ~= nil)
  end)
  -- With the live race back: the cup's own broadcast lists who is connected.
  if ruled and S.cup then race.cupSave() end
end

-- Whether a lap goes on the lap records: not a disqualified driver's.
local function records()
  if not (S.laps and race.recordsRule) then return end
  local counts = {}
  for _, d in ipairs(S.drivers) do counts[d.id] = d.now.status ~= 'dsq' end
  race.recordsRule(S.laps, counts)
end

local function changed()
  if S.state == 'final' then S.corrected = os.time() end
  if S.sent then
    S.leagueAt = os.time() + M.LEAGUE_WAIT
    timerOn()
  end
  writeBack()
  publish(true)
  records()
  host.broadcast()
  M.push()
end

local function placeText(d, was)
  if d.now.status ~= 'finished' then return '' end
  if d.place == was then return string.format(' Still P%d.', d.place) end
  return string.format(' Now P%d, was P%d.', d.place, was)
end

-- RM_Steward once the race is over. true and what was ruled, or nil and why not.
function M.steward(data, by)
  if not S then return nil, 'there is no finished race to rule on' end
  local d = S.byId[math.floor(tonumber(data.pid) or -1)]
  if not d or not d.place then return nil, 'that driver was not in the race' end
  local check = CHECK[data.action]
  if not check then
    return nil, data.action == 'black' and 'black flags are for a running race' or 'that is only for a race under way'
  end
  if #S.rulings >= M.MAX_RULINGS then return nil, 'there are ' .. M.MAX_RULINGS .. ' rulings on this race already' end
  local reason = race.stewardReason(data.reason)
  local value, what = check(d, data, reason and (' (' .. reason .. ')') or '', reason)
  if not value then return nil, what end

  local was = d.place
  local heat = rework(function ()
    S.seq = S.seq + 1
    S.rulings[#S.rulings + 1] = { n = S.seq, pid = d.id, name = d.name, kind = data.action, value = value,
      reason = reason, what = what, by = by }
  end)
  MP.SendChatMessage(-1, string.format('[PhoenixRM] After the race: %s %s.%s', d.name, what, placeText(d, was)))
  if heat then MP.SendChatMessage(-1, heat) end
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s %s after the race%s', d.name, what,
    by and (', by ' .. by) or ''))
  if liveOf(d) and not d.rec.away then
    race.tellDriver(d.rec, 'AFTER THE RACE: ' .. what .. '.' .. placeText(d, was))
  end
  changed()
  return true, what, S.seq
end

-- Takes a ruling back, as if it had never been made.
local function undo(n, by)
  for i, r in ipairs(S and S.rulings or {}) do
    if r.n == n then
      local d = S.byId[r.pid]
      local was = d.place
      local heat = rework(function () table.remove(S.rulings, i) end)
      MP.SendChatMessage(-1, string.format('[PhoenixRM] After the race: ruling withdrawn for %s (%s).%s',
        r.name, r.what, placeText(d, was)))
      if heat then MP.SendChatMessage(-1, heat) end
      race.tellRaceControl(string.format('[PhoenixRM] Race control: %s, %s, withdrawn%s', r.name, r.what,
        by and (' by ' .. by) or ''))
      for _, e in ipairs(R and R.list or {}) do
        if e.ruling == n then e.state, e.outcome, e.ruling = 'open', nil, nil end
      end
      changed()
      return true
    end
  end
  return nil, 'that ruling is no longer there'
end

-- ---------------------------------------------------------------------------
-- Provisional, then final
-- ---------------------------------------------------------------------------
local function clock(t) return os.date('%H:%M', t) end

-- The line in the results file, or nil for a race that needs none.
function M.line()
  if not S then return nil end
  if S.state == 'provisional' then
    return 'PROVISIONAL until ' .. clock(S.ends) .. ': race control may still change these results'
  end
  if S.corrected then return 'CORRECTED at ' .. clock(S.corrected) .. ', after the race' end
  return S.minutes > 0 and 'FINAL' or nil
end

local function podium()
  local top = {}
  for _, d in ipairs(S.drivers) do
    if d.place and d.place <= 3 and d.now.status == 'finished' then top[d.place] = 'P' .. d.place .. ' ' .. d.name end
  end
  return table.concat(top, ', ')
end

function M.final(by)
  if not S or S.state ~= 'provisional' then return nil, 'these results are final already' end
  S.state, S.ends = 'final', nil
  local top = podium()
  MP.SendChatMessage(-1, '[PhoenixRM] The results are FINAL.' .. (top ~= '' and (' ' .. top .. '.') or ''))
  print('[PhoenixRM] Results final: ' .. (by or 'the review time ran out'))
  publish(false)
  host.broadcast()
  M.push()
  return true
end

local function more(by)
  if not S or S.state ~= 'provisional' then return nil, 'these results are final already' end
  local now = os.time()
  S.ends = math.min(S.ends + M.MORE * 60, now + M.LONGEST * 60)
  MP.SendChatMessage(-1, string.format('[PhoenixRM] The results stay provisional until %s.', clock(S.ends)))
  print('[PhoenixRM] Review time extended to ' .. clock(S.ends) .. ' by ' .. tostring(by))
  publish(false)
  host.broadcast()
  M.push()
  return true
end

-- Once a second while results are provisional or a correction waits to go.
function M.tick()
  if not S then return timerOff() end
  local now = os.time()
  if S.state == 'provisional' then
    if now >= S.ends then M.final() end
  elseif S.leagueAt then
    if now >= S.leagueAt then M.with(function () league(false) end) end
  else
    timerOff()
  end
end

-- ---------------------------------------------------------------------------
-- A race
-- ---------------------------------------------------------------------------
local function takeCopy(reason)
  -- noReview: Reset ends a race and clears it in one go.
  local minutes, now = race.noReview and 0 or race.reviewMinutes or 0, race.closedAt or os.time()
  S = { state = minutes > 0 and 'provisional' or 'final', minutes = minutes, reason = reason,
    ends = minutes > 0 and now + minutes * 60 or nil, drivers = {}, byId = {}, rulings = {}, seq = 0,
    race = raceFields(), firsts = copy(host.lapFirsts), hits = race.hitsLast and race.hitsLast() or nil,
    log = race.stewardLog or {}, most = 0, post = {}, sent = minutes == 0 }
  S.race.closedHow, S.race.closedAt, S.race.atMap = reason, now, host.getCurrentMap()
  for id, rec in pairs(players) do
    local f = fieldsOf(rec)
    -- Found through the connection, which may be gone by the time it is asked for.
    f.account = host.accountOf(rec)
    local d = { id = id, rec = rec, base = f, now = f, name = host.displayName(rec) }
    S.drivers[#S.drivers + 1], S.byId[id] = d, d
    if f.status == 'finished' then S.most = math.max(S.most, lapsOf(f)) end
  end
  workOut()
  return { post = S.post, standing = standing(), ends = S.ends, hold = S.state == 'provisional' }
end

-- As the race closes, once its own rulings are made and before anything is
-- banked. Returns what the first results need to know, or nil with no result.
function M.open(reason)
  S = nil
  if #host.classification() == 0 then return nil end
  local ok, out = pcall(takeCopy, reason)
  if ok then return out end
  S = nil
  error(out, 0)
end

-- And when all of it is banked: what the cup and the lap records took from it,
-- and the results as they were written.
function M.filed(cup, laps, out)
  if not S then return end
  S.cup, S.laps, S.out = cup, laps, out
  if S.state == 'provisional' then
    MP.SendChatMessage(-1, string.format('[PhoenixRM] These results are PROVISIONAL for %d minute%s: race '
      .. 'control may still change them.%s', S.minutes, S.minutes == 1 and '' or 's',
      race.driverReports and ' To report an incident, use Report in the PhoenixRM App.' or ''))
    timerOn()
  end
  host.broadcast()
  M.push()
end

-- The next session, or the server going down: what stands is final, and what
-- waited to be sent goes now.
function M.close(why)
  local ok, err = pcall(function ()
    if S and S.state == 'provisional' then M.final(why) end
    if S and S.leagueAt then M.with(function () league(false) end) end
  end)
  if not ok then print('[PhoenixRM] After the race: not everything was sent: ' .. tostring(err)) end
  local had = S ~= nil or R ~= nil
  S, R = nil, nil
  timerOff()
  if had then M.push() end
end

-- ---------------------------------------------------------------------------
-- Reports from drivers
-- ---------------------------------------------------------------------------
-- One line: the panel's strip leaves out a notice's `sub`.
local function notice(pid, msg, more)
  MP.TriggerClientEvent(pid, 'RM_Notice', Util.JsonEncode({ kind = 'session', msg = msg .. ': ' .. more }))
end

-- During a race, and after it while the results can still change: once they are
-- final under a review time, the time to report is over.
local function taking()
  if race.driverReports ~= true then return false end
  if race.phase == 'racing' then return race.sessionKind == 'race' end
  return S ~= nil and race.phase == 'finished' and (S.state == 'provisional' or S.minutes == 0)
end

local function racer(rec, d)
  if S then return d and d.place and { rec = d.rec, name = d.name } or nil end
  return rec and host.tookPart(rec) and { rec = rec, name = host.displayName(rec) } or nil
end

-- Who sends a report: the driver whose record is on this connection, never one
-- who left it there.
local function sender(pid)
  local rec = players[pid]
  return rec and not rec.away and racer(rec, driverOf(rec)) or nil
end

-- Who it is about. After the race by the id their record has now, else by the
-- one at the flag: a panel can be a moment behind.
local function accused(id)
  local d = S and S.byId[id]
  for _, o in ipairs(S and S.drivers or {}) do
    if o.rec.id == id then d = o end
  end
  return racer(players[id], d)
end

-- One line of any language, without the ^ that colors chat.
local function noteOf(raw)
  if type(raw) ~= 'string' then return nil end
  local s = raw:gsub('[%c%^]', ' '):gsub('%s+', ' '):gsub('^ ', '')
  if not utf8.len(s) then s = s:gsub('[\128-\255]', '') end
  if utf8.len(s) > M.NOTE then s = s:sub(1, utf8.offset(s, M.NOTE + 1) - 1) end
  s = s:gsub(' $', '')
  return s ~= '' and s or nil
end

local function decode(raw)
  if type(raw) ~= 'string' or #raw > 1000 then return nil end
  local ok, data = pcall(Util.JsonDecode, raw)
  return ok and type(data) == 'table' and data or nil
end

-- RM_Report { pid, note, lap }: the lap is the server's while the race runs, and
-- the driver's to give after it.
function M.report(pid, raw)
  local data = decode(raw)
  if not data then return end
  local function no(why) notice(pid, 'NOT REPORTED', why) end
  if not taking() then
    return no(race.driverReports and 'Reports are for a race, until its results are final.'
      or 'Reports are off on this server.')
  end
  local by, about = sender(pid), accused(math.floor(tonumber(data.pid) or -1))
  if not by then return no('Only a driver in the race can report.') end
  if not about then return no('Pick a driver who was in the race.') end
  if by.rec == about.rec then return no('That is you.') end
  R = R or { list = {}, seq = 0, from = {} }
  local now = os.time()
  local mine = R.from[by.rec] or { n = 0 }
  if mine.n >= M.EACH then return no('You have sent ' .. M.EACH .. ' reports on this race already.') end
  if mine.at and now - mine.at < M.GAP then return no('Wait a few seconds between reports.') end
  if #R.list >= M.MAX_REPORTS then return no('Race control has as many reports as it can hold.') end
  mine.n, mine.at = mine.n + 1, now
  R.from[by.rec] = mine

  local lap
  if S then
    lap = tonumber(data.lap)
    lap = lap and lap >= 1 and lap <= 9999 and math.floor(lap) or nil
  else
    lap = (by.rec.currentLap or 0) - (race.racePaceLapRun and 1 or 0)
    if lap < 1 then lap = nil end
  end
  R.seq = R.seq + 1
  local e = { n = R.seq, by = by.rec, byName = by.name, about = about.rec, aboutName = about.name,
    lap = lap, after = S ~= nil or nil, note = noteOf(data.note), state = 'open' }
  -- What race control's contacts list has on the two of them, when it is on.
  e.contact = race.incidentsBetween and race.incidentsBetween(by.rec.id, about.rec.id, S and lap or nil) or nil
  table.insert(R.list, 1, e)
  local onLap = lap and (', lap ' .. lap) or ''
  race.tellRaceControl(string.format('[PhoenixRM] REPORT %d: %s reports %s%s%s%s', e.n, e.byName, e.aboutName,
    onLap, e.after and ', after the race' or '', e.note and (': ' .. e.note) or ''))
  notice(pid, 'REPORTED TO RACE CONTROL', e.aboutName .. onLap)
  M.push()
end

local function tellReporter(e, text)
  local rec = e.by
  if players[rec.id] == rec and not rec.away then notice(rec.id, 'YOUR REPORT ON ' .. e.aboutName, text) end
end

-- A ruling was made off report `n` (RM_onSteward): that settles it.
function M.settled(n, what, ruling)
  for _, e in ipairs(R and R.list or {}) do
    if e.n == n and e.state == 'open' then
      e.state, e.outcome, e.ruling = 'ruled', what, ruling
      tellReporter(e, 'race control ruled ' .. what .. '.')
      M.push()
      return
    end
  end
end

local function dismiss(n, by)
  for _, e in ipairs(R and R.list or {}) do
    if e.n == n and e.state == 'open' then
      e.state, e.outcome = 'closed', 'no action'
      tellReporter(e, 'race control looked at it, no action.')
      race.tellRaceControl(string.format('[PhoenixRM] Report %d (%s on %s): no action, by %s', e.n, e.byName,
        e.aboutName, tostring(by)))
      M.push()
      return true
    end
  end
  return nil, 'that report is settled already'
end

-- ---------------------------------------------------------------------------
-- The panel
-- ---------------------------------------------------------------------------
-- On every RM_Update: nil on a server that uses none of it. `state`: provisional,
-- corrected, final, or nil for results that were final at the flag. `field`: who
-- may be reported once the race is over, a driver who has left included.
function M.wire()
  local minutes, reports, state = race.reviewMinutes or 0, race.driverReports == true, S and standing() or nil
  if minutes == 0 and not reports and not state then return nil end
  local out = { state = state, left = S and S.ends and math.max(S.ends - os.time(), 0) or nil,
    minutes = minutes, reports = reports, take = taking() or nil }
  if S and out.take then
    out.field = {}
    for _, d in ipairs(S.drivers) do
      if d.place then out.field[#out.field + 1] = { id = d.rec.id, name = d.name, place = d.place } end
    end
    table.sort(out.field, function (a, b) return a.place < b.place end)
  end
  return out
end

-- Race control's own view: admins of both tiers, and nobody else.
local function view()
  local out = { minutes = race.reviewMinutes or 0, reports = race.driverReports == true }
  if S then
    out.state, out.left = S.state, S.ends and math.max(S.ends - os.time(), 0) or nil
    local pace = S.race.racePaceLapRun and 1 or 0
    -- `most`: the laps nobody can be given more than; none on a stage.
    out.most = not S.race.pointToPoint and math.max(S.most - pace, 0) or nil
    out.drivers, out.rulings = {}, {}
    for _, d in ipairs(S.drivers) do
      if d.place then
        local f = d.now
        out.drivers[#out.drivers + 1] = { pid = d.id, name = d.name, place = d.place, status = f.status,
          pen = (f.penaltySeconds or 0) + (f.pitStopPenalty or 0), laps = math.max(lapsOf(f) - pace, 0),
          reason = f.status ~= 'finished' and f.outReason or nil }
      end
    end
    table.sort(out.drivers, function (a, b) return a.place < b.place end)
    for i = #S.rulings, 1, -1 do
      local r = S.rulings[i]
      out.rulings[#out.rulings + 1] = { n = r.n, name = r.name, what = r.what, by = r.by }
    end
  end
  if R then
    out.list = {}
    for i, e in ipairs(R.list) do
      local rec, d = e.about, driverOf(e.about)
      -- `pid`: what the strip in hand picks them by, the board's id until the race
      -- is over. `at`: the id their car goes by now, for a camera.
      out.list[i] = { n = e.n, by = e.byName, pid = d and d.id or rec.id, name = e.aboutName, lap = e.lap,
        at = players[rec.id] == rec and rec.id or nil, after = e.after, note = e.note, state = e.state,
        outcome = e.outcome, contact = e.contact }
    end
  end
  return out
end
M.view = view

function M.send(pid)
  MP.TriggerClientEvent(pid, 'RM_Review', Util.JsonEncode(view()))
end

function M.push()
  local payload
  for pid in pairs(host.admins()) do
    payload = payload or Util.JsonEncode(view())
    MP.TriggerClientEvent(pid, 'RM_Review', payload)
  end
end

local OPS = {
  final   = function (_, by) return M.final('made final by ' .. by) end,
  more    = function (_, by) return more(by) end,
  undo    = function (n, by) return undo(n, by) end,
  dismiss = function (n, by) return dismiss(n, by) end,
}

-- RM_ReviewOp { op, n }, from either admin tier.
function M.op(pid, raw)
  if not host.requireAuth(pid) then return end
  local data = decode(raw)
  local op = data and OPS[data.op]
  if not op then return end
  local ok, why = op(math.floor(tonumber(data.n) or -1), tostring(MP.GetPlayerName(pid) or pid))
  if not ok then
    MP.SendChatMessage(pid, '[PhoenixRM] Not done: ' .. tostring(why) .. '.')
    M.send(pid)
  end
end

-- RM_SetReviewRule { key, value }, from either admin tier, as every race rule is.
function M.setRule(pid, raw)
  if not host.requireAuth(pid) then return end
  local data = decode(raw)
  if not data or not race.rules then return end
  local known = false
  for _, key in ipairs(M.KEYS) do known = known or key == data.key end
  local v = data.value
  if type(v) == 'boolean' then v = v and 'on' or 'off' end
  if not known or (type(v) ~= 'string' and type(v) ~= 'number') then return end
  local done, why = race.rules.setOne(data.key, v)
  if done then
    print(string.format('[PhoenixRM] %s set to %s by %s', data.key, tostring(race[data.key]),
      tostring(MP.GetPlayerName(pid) or pid)))
    M.push()
    return
  end
  notice(pid, 'After the race', why)
end

function M.init(h)
  host, race, players = h, h.race, h.players
  M.host = h
  S, R, ticking = nil, nil, false
  function RM_onReport(pid, raw) M.report(pid, raw) end
  function RM_onReviewOp(pid, raw) M.op(pid, raw) end
  function RM_onSetReviewRule(pid, raw) M.setRule(pid, raw) end
  function RM_ReviewTick() M.tick() end
end

return M
