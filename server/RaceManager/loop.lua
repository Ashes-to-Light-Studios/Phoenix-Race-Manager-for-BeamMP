-- PhoenixRM: THE EVENT LOOP: a saved list of races and derbies the server runs in
-- order with no admin, scored as one cup. At the end it stops, starts over, or
-- goes on to another saved loop; either way the next one is a new cup.
--
-- IT WATCHES, IT IS NOT TOLD. Once a second it looks at what is on (host.where)
-- and goes on from there, so an admin may start, end or restart anything by hand
-- and it follows. It presses the panel's own buttons (host.act), so a step here is
-- checked, saved and announced as theirs is.
--
-- NOBODY IS IN A FIELD UNTIL THEY JOIN (race.setOptIn, main.lua), and whoever is
-- not ready when the grid's time runs out is put out again: one driver away from
-- the keyboard would hold every session for its whole wait.
--
-- EVERY STAGE ENDS BY ITSELF. Nobody is there to press End Session: qualifying
-- always has a clock, a race always a finish countdown (M.FINISH), a derby a time
-- limit, and a race where nobody moves is closed (M.STALL).
--
-- Kept in Data/loops.json with the event it is on, so a server that restarts goes
-- on from the start of that event.
--
-- NOTHING GLOBAL AT FILE SCOPE: RM_onLoop and RM_LoopTick come from init().

local M = {}
local host, race

M.MAX_LOOPS, M.MAX_EVENTS, M.MAX_NAME = 30, 30, 40
M.TICK_MS = 1000
M.SOON    = 30    -- seconds left to join once there are enough drivers
M.SETTLE  = 10    -- everyone ready: seconds before the lights, for the cars to land
M.GAP     = 15    -- between qualifying and the race grid
M.STALL   = 180   -- nobody on track has passed a checkpoint for this long: closed
M.FINISH  = 120   -- the finish countdown where the rules have none
M.broken  = nil   -- why Data/loops.json could not be read, or nil

local loops = {}      -- every map's: { name, map, minDrivers, gridTime, breakTime, after, next, events }
local run = nil       -- the loop running, or nil
local last = nil      -- { name, map, index } of the one stopped, for Resume
local putBack = nil   -- the server's own rules, waiting for a session to end
local wants = {}      -- [pid] = true: pressed Join while a session runs, not in it yet
local ticking, clock = false, nil

local function loopsFile() return host.DATA_DIR .. '/loops.json' end

local function say(text) print('[PhoenixRM] Event loop: ' .. text) end

local function notice(pid, text)
  MP.TriggerClientEvent(pid, 'RM_Notice', Util.JsonEncode({ kind = 'session', msg = 'Event loop', sub = text }))
end

-- 90 as 1:30.
local function clockText(s)
  s = math.max(math.floor((tonumber(s) or 0) + 0.5), 0)
  return string.format('%d:%02d', math.floor(s / 60), s % 60)
end

-- ---------------------------------------------------------------------------
-- What a loop may hold
-- ---------------------------------------------------------------------------
local function whole(v, lo, hi, default)
  v = tonumber(v)
  if not v or v ~= v then return default end
  return math.max(lo, math.min(hi, math.floor(v + 0.5)))
end

local function text(v, max)
  if type(v) ~= 'string' then return nil end
  v = v:gsub('%c', ''):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
  if v == '' or #v > max then return nil end
  return v
end

-- A loop's name is its cup's, so it takes what a cup name does.
function M.cleanName(v)
  v = text(v, M.MAX_NAME)
  return v and not v:find('[^%w %-_%.]') and v or nil
end

local function cleanEvent(e)
  if type(e) ~= 'table' then return nil end
  local place = text(e.track, 80)
  if not place then return nil end
  local out = { track = place, before = whole(e.before, 0, 3600, 300), rules = text(e.rules, 40) }
  if e.kind == 'derby' then
    out.kind  = 'derby'
    out.lives = whole(e.lives, 1, 9, 1)
    out.limit = whole(e.limit, 60, 3600, 600)
    return out
  end
  out.kind   = 'race'
  -- Qualifying has a clock or is not run: with neither it would never end.
  out.quali  = whole(e.quali, 0, 7200, 300)
  if out.quali > 0 and out.quali < 60 then out.quali = 60 end
  out.length = (e.length == 'laps' or e.length == 'time') and e.length or 'rules'
  out.laps   = whole(e.laps, 1, 500, 5)
  out.time   = whole(e.time, 60, 21600, 600)
  return out
end

-- A loop checked field by field, or nil and why.
local function cleanLoop(raw, map)
  if type(raw) ~= 'table' then return nil, 'Nothing to save.' end
  local name = M.cleanName(raw.name)
  if not name then
    return nil, 'A loop name is 1 to ' .. M.MAX_NAME .. ' letters, digits, spaces and - _ . only.'
  end
  local events = {}
  for _, e in ipairs(type(raw.events) == 'table' and raw.events or {}) do
    if #events >= M.MAX_EVENTS then break end
    events[#events + 1] = cleanEvent(e)
  end
  if #events == 0 then return nil, 'Add at least one race or derby first.' end
  local after = (raw.after == 'stop' or raw.after == 'loop') and raw.after or 'again'
  local nxt = after == 'loop' and M.cleanName(raw.next) or nil
  return {
    name = name, map = map, events = events,
    minDrivers = whole(raw.minDrivers, 1, 50, 2),
    gridTime   = whole(raw.gridTime, 15, 600, 90),
    breakTime  = whole(raw.breakTime, 5, 3600, 60),
    after = (after == 'loop' and not nxt) and 'again' or after, next = nxt,
  }
end

-- By name, on the map the server is on.
local function saved(name, map)
  if type(name) ~= 'string' then return nil end
  map = map or host.currentMap()
  for i, l in ipairs(loops) do
    if l.map == map and l.name:lower() == name:lower() then return l, i end
  end
end

function M.list()
  local map, out = host.currentMap(), {}
  for _, l in ipairs(loops) do
    if l.map == map then out[#out + 1] = l end
  end
  table.sort(out, function (a, b) return a.name:lower() < b.name:lower() end)
  return out
end

local function save()
  if M.broken then return false end
  if host.ensureDir then host.ensureDir() end
  local ok, err = host.writeFile(loopsFile(), host.jsonStringify({
    version = 1, loops = loops, last = last, base = run and run.base or putBack,
    running = run and { name = run.name, map = run.map, index = run.index, done = run.done } or nil,
  }))
  if not ok then say('could not write ' .. loopsFile() .. ': ' .. tostring(err)) end
  return ok and true or false
end

-- ---------------------------------------------------------------------------
-- The timer
-- ---------------------------------------------------------------------------
-- Cancelled first: BeamMP does not de-duplicate them, and a hot reload keeps ours.
local function timer(on)
  if MP.CancelEventTimer then MP.CancelEventTimer('RM_LoopTick') end
  ticking = on
  if not on then return end
  clock = require('clock').new(M.TICK_MS)
  clock.start()
  MP.CreateEventTimer('RM_LoopTick', M.TICK_MS)
end

-- ---------------------------------------------------------------------------
-- Stages
-- ---------------------------------------------------------------------------
--   practice  the track (or the arena) is up, and the clock runs to the first grid
--   grid      `what` (quali, race or derby) is being called
--   run       it is on, countdown included
--   break     its results stand; or, with run.thenRace, qualifying is just over
local function go(stage, what, left)
  run.stage, run.what, run.left = stage, what, left
  run.age, run.still, run.sig, run.short = 0, 0, nil, false
  host.broadcast()
end

local function event()
  local l = saved(run.name)
  return l and l.events[run.index], l
end

-- The event `last` is at is over and scored: Resume is at the one after it. After
-- the final one there is nothing to resume.
local function passed()
  local l = saved(last.name, last.map)
  if not l or last.index >= #l.events then last = nil
  else last.index = last.index + 1 end
end

local function firstOf(ev)
  if ev.kind == 'derby' then return 'derby' end
  return ev.quali > 0 and 'quali' or 'race'
end

-- What an admin changed by hand while an event ran on the server's own rules is a
-- change to those: the next event must not undo it.
local function carry()
  if not run.applied or not run.onBase or not race.rules then return end
  for k, v in pairs(race.rules.snapshot()) do
    if v ~= run.applied[k] then run.base[k] = v end
  end
end

-- An event's rules: its ruleset, or the server's own, with its length on top.
local function rulesFor(ev)
  local t = ev.rules and race.rules.named(ev.rules)
  run.onBase = t == nil
  if ev.rules and not t then say('the ruleset "' .. ev.rules .. '" is gone, so the server\'s own rules are used') end
  if not t then
    t = {}
    for k, v in pairs(run.base) do t[k] = v end
  end
  -- Heats are drawn and started by hand.
  t.heatCount = 0
  if t.gridMode == 'heats' then t.gridMode = 'quali' end
  if ev.kind ~= 'race' then return t end
  t.qualiTimeLimit = ev.quali
  -- With no times to go by, the order would be who connected first, every time.
  if ev.quali == 0 and (t.gridMode == 'quali' or t.gridMode == 'reverse') then t.gridMode = 'random' end
  if ev.length == 'laps' then
    t.raceMode, t.totalLaps, t.raceTimeLimit = 'laps', ev.laps, 0
  elseif ev.length == 'time' then
    t.raceMode, t.raceTimeLimit = 'timed', ev.time
  end
  if t.finishTimer == 0 then t.finishTimer = M.FINISH end
  return t
end

-- Puts an event up: the last one off the board, its track or arena, its rules.
-- nil, or why it cannot be run.
local function putUp(ev)
  local layout
  if ev.kind == 'derby' then
    if not host.hasArena(ev.track) then return 'the arena "' .. ev.track .. '" is not saved any more' end
  else
    layout = host.findLayout(ev.track)
    if not layout then return 'the track "' .. ev.track .. '" is not saved any more' end
    if layout.drag then return '"' .. ev.track .. '" is a drag strip' end
  end
  carry()
  host.clear(ev.kind)
  if layout then
    host.loadPublic(layout)
  else
    host.act('RM_onDerbyLoadLayout', { name = ev.track })
    host.act('RM_onDerbySetConfig', { mode = ev.lives > 1 and 'dm' or 'lms', lives = ev.lives })
  end
  -- After the track, which switches off the rules it has no gates for.
  if race.rules and run.base then
    for _, note in ipairs(race.rules.use(rulesFor(ev))) do say(note) end
    run.applied = race.rules.snapshot()
  end
  return nil
end

-- The first event from `index` on that can run. False when none can.
local function setUp(index)
  local l = saved(run.name)
  for i = index, l and #l.events or 0 do
    local ev = l.events[i]
    local why = putUp(ev)
    if not why then
      run.index, run.thenRace, run.done = i, nil, nil
      save()
      go('practice', firstOf(ev), math.max(ev.before, M.SOON))
      say(string.format('"%s", event %d of %d: %s "%s"', l.name, i, #l.events, ev.kind, ev.track))
      local soon = clockText(run.left)
      host.notifyField('session', string.format('Event %d of %d: %s', i, #l.events, ev.track),
        (ev.kind == 'derby' and 'A demo derby in ' .. soon
          or string.format('Practice for %s, then %s', soon, ev.quali > 0 and 'qualifying and the race' or 'the race'))
        .. '. Press JOIN in the PhoenixRM App to take part.')
      return true
    end
    say('event ' .. i .. ' skipped: ' .. why)
  end
  return false
end

-- A loop from the top, as a new cup. The old standings are kept in Data/cups/.
local function begin(l)
  run.name, run.map = l.name, l.map
  -- First: the last race is final before its cup goes.
  carry()
  run.applied = nil
  host.close()
  host.act('RM_onCupStart', { name = l.name })
  return setUp(1)
end

local function champion()
  local s = host.standings()
  if not s[1] or (s[1].total or 0) <= 0 then return end
  local rest = {}
  for i = 2, math.min(#s, 3) do
    if (s[i].total or 0) <= 0 then break end
    rest[#rest + 1] = string.format('P%d %s, %d', i, s[i].name, s[i].total)
  end
  host.notifyField('session', 'CUP WINNER: ' .. tostring(s[1].name),
    s[1].total .. ' points' .. (#rest > 0 and ('. ' .. table.concat(rest, '. ')) or ''))
  MP.SendChatMessage(-1, string.format('[PhoenixRM] "%s" is over: %s wins it on %d points.%s',
    run.name, tostring(s[1].name), s[1].total, #rest > 0 and (' ' .. table.concat(rest, '. ') .. '.') or ''))
end

-- The last event's break is over.
local function finish()
  local l = saved(run.name)
  if not l then return M.stop('it was deleted') end
  if l.after == 'stop' then return M.stop('it is finished', true) end
  local nxt = l.after == 'loop' and saved(l.next) or l
  if not begin(nxt) then M.stop('none of the events in "' .. nxt.name .. '" can run') end
end

local function advance()
  local _, l = event()
  if not l then return M.stop('it was deleted') end
  if run.index >= #l.events or not setUp(run.index + 1) then finish() end
end

-- Calls a field. Back to waiting when nobody can be called.
local CALL = { quali = 'RM_onStartQualifying', race = 'RM_onGenerateGrid', derby = 'RM_onDerbyFormUp' }
local function call(what)
  local ev, l = event()
  -- An admin cleared the track or the arena since.
  if ev and not host.isUp(ev.kind) and putUp(ev) then return advance() end
  run.thenRace = nil
  host.act(CALL[what])
  local now, which = host.where()
  if now == 'grid' then return go('grid', which, l and l.gridTime or 90) end
  go('practice', what, M.SOON)
end

-- Off the grid and back to waiting, for the session it was.
local function standDown(what)
  host.act(what == 'derby' and 'RM_onDerbyEnd' or 'RM_onEndRace')
  go('practice', what, M.SOON)
end

local STEP = {}

-- `now` and `what` are what is on (host.where); a change of either was dealt with
-- in step(), so here the server is where the stage says, or idle, or over.
function STEP.practice(dt)
  local ev, l = event()
  -- Edited since, and this event is gone.
  if not ev then return finish() end
  run.left = run.left - dt
  local short = host.joined() < l.minDrivers
  -- Held here until there are enough, then this long for more to join.
  if short then run.left = math.max(run.left, M.SOON) end
  if short ~= run.short then
    run.short = short
    host.broadcast()
  end
  if run.left <= 0 then call(run.what) end
end

function STEP.grid(dt, now)
  if now ~= 'grid' then return go('practice', run.what, 2 * M.SOON) end
  local _, l = event()
  run.left, run.age = run.left - dt, run.age + dt
  local ready, total, away = host.ready(run.what)
  if total == 0 then return standDown(run.what) end
  if run.left > 0 and not (ready == total and run.age >= M.SETTLE) then return end
  local enough = ready >= (l and l.minDrivers or 1)
  -- A derby takes the car of whoever is not ready, so it starts without them first.
  if enough and run.what == 'derby' then host.act('RM_onDerbyStart') end
  for _, pid in ipairs(away) do
    host.sitOut(pid, 'You were not ready in time, so you are out. Press JOIN to take part again.')
  end
  if not enough then return standDown(run.what) end
  if run.what ~= 'derby' then host.act(host.paceLap() and 'RM_onStartRace' or 'RM_onStartCountdown') end
  if host.where() ~= 'run' then run.left = M.SOON end
end

-- Whoever pressed Join while it runs: in as soon as they have a car.
local function admit()
  for pid in pairs(wants) do
    local rec = race.optIn and host.driver(pid)
    local open = rec and host.openToJoin(rec)
    -- The countdown: nothing to be put in yet.
    if rec and open == nil then return end
    if not rec or rec.spectating or not open then
      wants[pid] = nil
      if rec and not rec.spectating then notice(pid, 'You are in from the next session.') end
    elseif race.hasCar(pid) then
      wants[pid] = nil
      if not host.putIn(rec) then notice(pid, 'You are in from the next session.') end
    end
  end
end

function STEP.run(dt, now)
  local ev, l = event()
  if now ~= 'run' then
    wants = {}
    -- Qualifying leaves nothing to stand on the board: straight on to the grid.
    if run.what == 'quali' then
      run.thenRace = true
      return go('break', 'quali', M.GAP)
    end
    -- Called off in the countdown.
    if now ~= 'over' and run.what == 'derby' then return go('practice', 'derby', M.SOON) end
    -- Saved, or a restart in the break would run it again and score it twice.
    run.done = true
    save()
    go('break', run.what, l and l.breakTime or 60)
    if l and run.index >= #l.events then champion() end
    return
  end
  if run.what == 'derby' then
    if not run.left then return end
    run.left = run.left - dt
    if run.left <= 0 then
      MP.SendChatMessage(-1, '[PhoenixRM] The derby\'s time limit is up.')
      run.left = nil
      host.act('RM_onDerbyEnd')
    end
    return
  end
  if next(wants) then admit() end
  if run.what ~= 'race' then return end
  local sig = host.progress()
  -- A red flag stops the field, and somebody showed it.
  if sig ~= run.sig or race.flag == 'red' then
    run.sig, run.still = sig, 0
    return
  end
  run.still = run.still + dt
  if run.still >= M.STALL then
    run.still = 0
    say('nobody has moved for ' .. M.STALL .. ' seconds, so the session is closed')
    host.act('RM_onEndRace')
  end
end

STEP['break'] = function (dt)
  run.left = run.left - dt
  if run.left > 0 then return end
  if run.thenRace then return call('race') end
  advance()
end

local function step(dt)
  local now, what = host.where()
  -- A drag pass is run by hand: the clock waits for it.
  if now == 'drag' then return end
  if (now == 'grid' or now == 'run') and (run.stage ~= now or run.what ~= what) then
    local ev, l = event()
    local left
    if now == 'grid' then left = l and l.gridTime or 90
    elseif what == 'derby' and ev and ev.kind == 'derby' then left = ev.limit end
    run.thenRace = nil
    return go(now, what, left)
  end
  STEP[run.stage](dt, now)
end

function M.tick()
  if not ticking then return end
  local dt = clock.step()
  if run then
    local ok, err = pcall(step, dt)
    if not ok then
      say('it failed: ' .. tostring(err))
      M.stop('it failed')
    end
    return
  end
  if putBack and host.underWay() then return end
  if putBack then
    race.rules.use(putBack)
    putBack = nil
    -- The race it was stopped in ran on, and has scored.
    if last and host.where() == 'over' then passed() end
    save()
    host.broadcast()
    host.pushAdmins()
  end
  timer(false)
end

-- ---------------------------------------------------------------------------
-- Start and stop
-- ---------------------------------------------------------------------------
local function open(l, index)
  if run then carry() end
  run = { name = l.name, map = l.map, index = index,
    base = run and run.base or putBack or (race.rules and race.rules.snapshot()) }
  putBack, last, wants = nil, nil, {}
  race.setOptIn(true)
  if not ticking then timer(true) end
end

-- What is on now that a loop cannot be started over, or nil.
local function inTheWay()
  local now = host.where()
  if now == 'idle' or now == 'over' then return nil end
  return 'A session is on. End it first.'
end

function M.start(l, by)
  open(l, 1)
  say('"' .. l.name .. '" started by ' .. by)
  if begin(l) then
    host.tellEach()
    return true
  end
  M.stop('none of its events can run')
  return false
end

function M.resume(by)
  local at = last
  local l = at and saved(at.name, at.map)
  if not l or at.map ~= host.currentMap() then return false end
  open(l, math.min(at.index, #l.events))
  host.act('RM_onCupSetEnabled', { enabled = true })
  say('"' .. l.name .. '" resumed by ' .. by)
  if at.done then
    advance()
    if run then host.tellEach() end
    return true
  end
  if setUp(run.index) then
    host.tellEach()
    return true
  end
  M.stop('none of the events left can run')
  return false
end

-- A session under way runs on without it. `done`: the end of the loop, so there is
-- nothing to resume.
function M.stop(why, done)
  if not run then return end
  carry()
  local name = run.name
  last = not done and { name = name, map = run.map, index = run.index } or nil
  -- Over within the last tick, too: `run.done` is up to a second behind.
  if last and (run.done or run.stage == 'run' and host.where() == 'over') then passed() end
  putBack, run, wants = run.base, nil, {}
  race.setOptIn(false)
  if putBack and not host.underWay() then
    race.rules.use(putBack)
    putBack = nil
  end
  save()
  if not putBack then timer(false) end
  say('"' .. name .. '" stopped: ' .. why)
  host.notifyField('session', 'The event loop has stopped', 'Everyone in a car is in the next session, as usual.')
  host.broadcast()
  host.tellEach()
end

-- Straight to the next step, whatever this one waits for.
function M.skip(by)
  say('skipped ahead by ' .. by)
  if run.stage == 'run' then
    host.act(run.what == 'derby' and 'RM_onDerbyEnd' or 'RM_onEndRace')
  elseif run.stage == 'practice' then
    call(run.what)
  elseif run.stage == 'grid' then
    host.act(run.what == 'derby' and 'RM_onDerbyReadyAll' or 'RM_onReadyAll')
    run.left = M.SETTLE
    return host.broadcast()
  else
    run.left = 0
  end
  if not run then return end
  local ok, err = pcall(step, 0)
  if not ok then say('it failed: ' .. tostring(err)); M.stop('it failed') end
end

-- ---------------------------------------------------------------------------
-- What main.lua asks
-- ---------------------------------------------------------------------------
function M.running() return run ~= nil end

-- A driver joined, or is back after dropping out. A grid took them already.
function M.joinedNow(rec)
  if not run then return end
  local now, what = host.where()
  if now ~= 'run' then return end
  -- Out of this one already: a retirement stands, a lost connection does not.
  local done = rec.status ~= 'waiting' and rec.outReason ~= 'DNF - Disconnected'
  if what == 'derby' or done then return notice(rec.id, 'You are in from the next session.') end
  wants[rec.id] = true
  admit()
end

-- For RM_Update: what every driver sees while a loop runs, and the saved loops on
-- admins' own sends.
function M.wire()
  if not run or not run.stage then return nil end
  local ev, l = event()
  if not ev then return nil end
  local after = l.events[run.index + 1]
  return {
    name = l.name, n = run.index, of = #l.events, stage = run.stage, what = run.what,
    kind = ev.kind, track = ev.track, quali = ev.kind == 'race' and ev.quali > 0 or nil,
    left = run.left and math.max(math.ceil(run.left), 0) or nil,
    short = run.short or nil, joined = host.joined(), need = l.minDrivers,
    thenRace = run.thenRace, up = after and after.track or nil, upKind = after and after.kind or nil,
    again = not after and l.after ~= 'stop' or nil,
  }
end

function M.adminWire()
  return { list = M.list(), last = last and last.map == host.currentMap() and last or nil, broken = M.broken }
end

-- ---------------------------------------------------------------------------
-- The panel's Event Loop tab, and `prm loop`
-- ---------------------------------------------------------------------------
local OPS = {}

function OPS.save(pid, d, by)
  local map = host.currentMap()
  local l, why = cleanLoop(d.loop, map)
  if not l then return notice(pid, why) end
  local was, at = saved(d.was)
  local other = saved(l.name)
  if other and other ~= was then return notice(pid, 'There is a loop called "' .. l.name .. '" already.') end
  if not was and #loops >= M.MAX_LOOPS then
    return notice(pid, 'There are ' .. M.MAX_LOOPS .. ' saved loops already: delete one first.')
  end
  loops[at or #loops + 1] = l
  if was and was.name ~= l.name then
    -- Whatever went on to it, or is running it, follows the new name.
    for _, o in ipairs(loops) do
      if o.map == map and o.next and o.next:lower() == was.name:lower() then o.next = l.name end
    end
    if run and run.name == was.name then run.name = l.name end
    if last and last.name == was.name then last.name = l.name end
  end
  if last and last.name == l.name then last.index = math.min(last.index, #l.events) end
  local kept = save()
  say('"' .. l.name .. '" saved by ' .. by .. ' (' .. #l.events .. ' events)')
  notice(pid, 'Saved "' .. l.name .. '".' .. (kept and ''
    or ' Data/loops.json could not be written, so it is gone after a restart.'))
  host.pushAdmins()
end

-- ADMIN ONLY, like a layout: nothing puts a deleted one back.
function OPS.delete(pid, d, by)
  if not host.requireFull(pid) then return end
  local l, at = saved(d.name)
  if not l then return end
  if run and run.name == l.name then return notice(pid, 'That loop is running. Stop it first.') end
  table.remove(loops, at)
  if last and last.name == l.name then last = nil end
  save()
  say('"' .. l.name .. '" deleted by ' .. by)
  notice(pid, 'Deleted "' .. l.name .. '".')
  host.pushAdmins()
end

-- Starting one clears the cup, which over points is a full admin's to do.
function OPS.start(pid, d, by)
  local l = saved(d.name)
  if not l then return notice(pid, 'No loop is saved under that name on this map.') end
  local why = inTheWay()
  if why then return notice(pid, why) end
  if host.cupHasPoints() and not host.requireFull(pid) then return end
  if M.start(l, by) then notice(pid, '"' .. l.name .. '" is running.')
  else notice(pid, 'None of the events in "' .. l.name .. '" can run: their tracks are not saved on this map.') end
  host.pushAdmins()
end

function OPS.resume(pid, _, by)
  if run then return end
  local why = inTheWay()
  if why then return notice(pid, why) end
  if not M.resume(by) then notice(pid, 'There is no loop to resume.') end
  host.pushAdmins()
end

function OPS.stop(_, _, by) M.stop('by ' .. by) end
function OPS.skip(_, _, by) if run then M.skip(by) end end

function M.handle(pid, raw)
  local d = host.adminPayload(pid, raw)
  local op = d and OPS[d.op]
  if not op then return end
  if M.broken then return notice(pid, M.broken) end
  op(pid, d, tostring(MP.GetPlayerName(pid) or pid))
end

-- ---------------------------------------------------------------------------
-- Boot
-- ---------------------------------------------------------------------------
-- After the layouts, the arenas, the cup and the rules are read. The loop that was
-- running goes on from the start of its event, on the same cup, or from the next
-- one if its results were in.
function M.warm()
  loops, run, last, putBack, wants, M.broken = {}, nil, nil, nil, {}, nil
  timer(false)
  race.setOptIn(false)
  local f = io.open(loopsFile(), 'r')
  if not f then return end
  local body = f:read('*a')
  f:close()
  local ok, data = pcall(host.jsonParse, body)
  if not ok or type(data) ~= 'table' then
    M.broken = 'Data/loops.json does not parse, so there are no event loops until it is fixed or '
      .. 'removed on the server.'
    return say(M.broken)
  end
  local seen = {}
  for _, raw in ipairs(type(data.loops) == 'table' and data.loops or {}) do
    local l = type(raw) == 'table' and type(raw.map) == 'string' and cleanLoop(raw, raw.map)
    local key = l and (l.map .. '/' .. l.name:lower())
    if l and not seen[key] then
      seen[key] = true
      loops[#loops + 1] = l
    end
  end
  local function mark(t)
    if type(t) ~= 'table' or type(t.map) ~= 'string' or not saved(t.name, t.map) then return nil end
    return { name = saved(t.name, t.map).name, map = t.map, index = whole(t.index, 1, M.MAX_EVENTS, 1),
      done = t.done == true or nil }
  end
  last = mark(data.last)
  local base = type(data.base) == 'table' and next(data.base) ~= nil and data.base or nil
  local was = mark(data.running)
  if was and was.map == host.currentMap() then
    putBack = base
    last = was
    if M.resume('the server, after a restart') then return end
  elseif was then
    say('"' .. was.name .. '" was running on another map, so it is not resumed')
  end
  if base and not run then
    if race.rules then race.rules.use(base) end
    putBack = nil
    save()
  end
end

function M.count() return #loops end

-- The globals, installed here and not at file scope.
function M.init(h)
  host, race = h, h.race
  loops, run, last, putBack, wants = {}, nil, nil, nil, {}
  function RM_onLoop(pid, raw) M.handle(pid, raw) end
  function RM_LoopTick() M.tick() end
end

return M
