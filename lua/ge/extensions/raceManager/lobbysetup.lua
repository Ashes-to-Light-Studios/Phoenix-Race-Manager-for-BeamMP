-- PhoenixRM: THE LOBBY'S RACE SETUP, for admins and moderators: the tracks and arenas to
-- load, the rulesets, and every race rule. The server sends the rules, their limits and
-- the console's words for them (rules.lua, RM_RuleSheet), and checks every change, so a
-- new rule turns up here by itself. This holds what the panel calls them, and which one
-- only means something with another on.

local S = {}

local host
local st = {}

local function fresh()
  st = {
    on = false,        -- the page is on Race setup
    defs = {},         -- every rule, in the console's order
    v = {},            -- what each is now
    sets = {},         -- { sets, active, atDefaults }: the rulesets
    tracks = {},       -- the last RM_Layouts, cut down to what a row says
    arenas = {},
    now = {},          -- what is loaded, and what stands in the way: S.now
    seen = nil,        -- `now` as last drawn
  }
end
fresh()

local function num(v) return tonumber(v) or 0 end
local function list(v) return type(v) == 'table' and v or {} end

-- ---------------------------------------------------------------------------
-- Words
-- ---------------------------------------------------------------------------
local GROUPS = {
  race = 'Race', start = 'Grid and start', quali = 'Qualifying', heats = 'Heats',
  resets = 'Resets', cuts = 'Cuts and limits', caution = 'Cautions', pits = 'Pits',
  tires = 'Tires', joker = 'Joker lap', hits = 'Hits and contacts',
}

-- Where the console's name does not read well on its own ("pit-repair" does).
local LABELS = {
  raceTimeLimit = 'Race time', finishAfter = 'Finish countdown starts after',
  finishTimer = 'Finish countdown', blackFlagSeconds = 'Black flag stop',
  blackFlagLaps = 'Black flag: laps to serve it', reviewMinutes = 'Results provisional for',
  jumpStartPenalty = 'Jump start costs', jumpStartSeconds = 'Jump start time',
  raceFromPits = 'Start in the pits', racePitOrder = 'Pit stalls',
  qualiLapLimit = 'Timed laps', qualiTimeLimit = 'Session time', ghostQuali = 'Ghost cars',
  ghostQualiInvisible = 'Hide other cars', qualiFromPits = 'Start in the pits',
  qualiPitOrder = 'Pit stalls', heatTransfer = 'Cars through', heatLaps = 'Heat distance',
  maxResets = 'Resets each', resetMode = 'A reset puts the car', resetRefuel = 'A reset refuels',
  resetPenalty = 'Reset penalty', resetPenaltySeconds = 'Penalty time',
  resetPenaltyServe = 'Served in the pits', resetPenaltyLaps = 'Laps to serve it',
  resetPenaltyTail = 'Under caution: tail of the lap', resetTailBefore = 'And before the caution',
  enableCheckpointSkipPenalty = 'Checkpoint skips',
  checkpointSkipWarningsAllowed = 'Warnings first', checkpointSkipPenaltyType = 'Penalty',
  checkpointSkipPenaltySeconds = 'Penalty time', checkpointSkipLiftSeconds = 'Lift for',
  checkpointSkipLiftWindow = 'Time to do it in', checkpointSkipLiftUnserved = 'A lift not done costs',
  checkpointSkipPitServe = 'Served in the pits', checkpointSkipPitLaps = 'Laps to serve it',
  trackLimits = 'Track limits', trackLimitWarnings = 'Track limit warnings',
  trackLimitKeep = 'Speed kept',
  cautionMode = 'The order', cautionSpeedUnit = 'Speed unit', cautionSpeedWarn = 'Warn cars over it',
  cautionSpeedLimiter = 'Hold cars to it', cautionCatchGap = 'Caught up within',
  cautionLeaderOnly = 'Only ever the leader', luckyDog = 'Free pass',
  cautionLastLaps = 'No caution finish', gwcAttempts = 'Green-white-checkered',
  pitSpeedLimiter = 'Pit lane speed limit', pitSpeed = 'Pit lane speed', pitSpeedUnit = 'Speed unit',
  pitLaneRadius = 'Pit lane reach', pitStopsRequired = 'Stops to make',
  pitStopMissed = 'A missed stop costs', pitStopPenaltySeconds = 'Time for each one missed',
  pitWrongStallSeconds = 'Wrong stall', pitAllowRepair = 'Repairs', pitRepairSeconds = 'Repair time',
  pitAllowTires = 'Tire changes', pitTireChange = 'How many at once', pitTireSeconds = 'Time for one tire',
  pitTireSetSeconds = 'Time for a set', pitAllowFuel = 'Refuelling', pitFuelSeconds = 'Time to start fuelling',
  pitFuelTankSeconds = 'Time for a whole tank', pitFuelLimit = 'Fuel limit', pitLockPlan = 'Every stop does it all',
  tireWearRate = 'Wear rate', tireWearGrip = 'Worn grip', tireWearFlat = 'Worn out goes flat',
  tireWarmup = 'Tire warm-up', tireWarmupRate = 'Warm-up rate', tireColdGrip = 'Cold grip',
  tireResetFresh = 'A reset fits fresh tires', tireBrakeHeat = 'Brake heat', tireHeatWear = 'Hot tires wear faster',
  tireOverheat = 'Overheating', tireHotGrip = 'Hot grip', tireOptOut = 'Drivers may switch it off',
  jokerEnabled = 'Joker lap', jokerExtra = 'A second run costs', jokerExtraSeconds = 'Time for a second run',
  jokerLap1 = 'Open on lap 1',
  hitsDerby = 'Score hits in a derby', hitsRace = 'Score hits in a race', hitLight = 'Light hit',
  hitMedium = 'Medium hit', hitHeavy = 'Heavy hit', hitMutual = 'Mutual hit', hitTakedown = 'Takedown',
  hitOut = 'Hitting a car already out', hitRepeatSeconds = 'Same car again after',
  hitDerbyWinner = 'Most points win a derby', hitCup = 'Count in the cup', hitDoorFoul = 'Driver\'s door foul',
  hitMediumKph = 'Medium from', hitHeavyKph = 'Heavy from', incidentList = 'List contacts',
  incidentSeconds = 'Incident within',
}

-- The panel's words for a pick, in its order (panel/layouts.js), and what each does, which
-- the page shows for the one picked. One that is missing is shown as the server spells it.
local STALLS = { { 'grid', 'Grid order', 'Stall 1 is P1, stall 2 is P2, and so on' },
  { 'assigned', 'Assigned stalls', 'Each car in its own stall, from the Teams tab' } }
local SERVE_LAPS = 'Served in a pit stop within the laps set, or disqualified'
local SERVE_ANY  = 'A pit stop clears it, or it goes on the race time'
local UNITS  = { { 'mph', 'mph' }, { 'kmh', 'km/h' } }
local PICKS = {
  raceMode = { { 'laps', 'Laps', 'A set number of laps' }, { 'timed', 'Timed', 'Runs to a clock, then a final lap' },
    { 'endurance', 'Endurance', 'The laps or the clock, whichever comes first' } },
  gridMode = { { 'quali', 'Quali order', 'Fastest qualifier on pole' },
    { 'reverse', 'Reverse quali', 'Slowest qualifier on pole, no time at the back' },
    { 'random', 'Random', 'A random draw' }, { 'points', 'Points', 'The points leader on pole' },
    { 'pointsrev', 'Reverse points', 'The points leader last of those who have scored' },
    { 'heats', 'From the heats', 'Heat winners on the front row, then the seconds' } },
  heatDraw = { { 'quali', 'Quali', 'Spread by qualifying times' }, { 'random', 'Random', 'A shuffle' },
    { 'points', 'Points', 'Spread by championship standings' } },
  resetMode = { { 'inplace', 'In place', 'Repaired where the car stands' },
    { 'checkpoint', 'Last checkpoint', 'Put back at the last checkpoint crossed' } },
  crashDamage = { { 'auto', 'Automatic', 'Matching wrecks in a derby, smooth racing elsewhere' },
    { 'smooth', 'Smooth racing', 'The same parts break on every PC, bends may differ' },
    { 'matching', 'Matching wrecks', 'Bodies bend the same on every PC, for a little more data' } },
  cautionMode = { { 'line', 'Race back to the line', 'Each place locks as the car reaches the line' },
    { 'call', 'Freeze at the call', 'Places freeze the moment Caution is pressed' } },
  checkpointSkipPenaltyType = { { 'time', 'Time', 'Seconds on the race time' },
    { 'lift', 'Lift', 'Off the throttle for a few seconds' },
    { 'liftAndTime', 'Lift + time', 'The seconds, and a lift as well' } },
  checkpointSkipLiftUnserved = { { 'time', 'Time', 'Seconds on the race time' },
    { 'black', 'Black flag', 'A stop in a pit stall, or disqualified' } },
  jumpStartPenalty = { { 'time', 'Time', 'Seconds on the race time' }, { 'joker', 'Double joker', 'The joker lap owed twice' } },
  pitStopMissed = { { 'dsq', 'Disqualify', 'Disqualified at the flag' }, { 'time', 'Time', 'Seconds for each stop missed' } },
  pitTireChange = { { 'set', 'Whole set', 'All four only' }, { 'pair', 'Pairs', 'All four, or two at a time' },
    { 'single', 'Single tires', 'All four, two, or just one' } },
  jokerExtra = { { 'time', 'Time', 'Seconds for each run after the first' }, { 'dsq', 'Disqualify', 'Disqualified at the flag' } },
  resetPenaltyServe = { { 'off', 'Off', 'It goes on the race time' }, { 'optional', 'Optional', SERVE_ANY },
    { 'required', 'Required', SERVE_LAPS } },
  checkpointSkipPitServe = { { 'off', 'Off', 'It goes on the race time' }, { 'optional', 'Optional', SERVE_ANY },
    { 'required', 'Required', SERVE_LAPS } },
  racePitOrder = STALLS, qualiPitOrder = STALLS, cautionSpeedUnit = UNITS, pitSpeedUnit = UNITS,
}

-- What the number at the bottom of its range means.
local LOWEST = {
  finishTimer = 'Waits for every car', reviewMinutes = 'Final at the flag', qualiLapLimit = 'No limit',
  qualiTimeLimit = 'No limit', heatCount = 'No heats', heatLaps = 'The race distance', maxResets = 'Unlimited',
  cautionLastLaps = 'Off', gwcAttempts = 'Off', pitStopsRequired = 'None', pitFuelLimit = 'No limit',
}
local UNIT = {
  totalLaps = 'laps', reviewMinutes = 'min', trackLimitKeep = '%', cautionCatchGap = 'm', pitLaneRadius = 'm',
  pitFuelLimit = 'L', tireWearRate = '%', tireWearGrip = '%', tireWarmupRate = '%', tireColdGrip = '%',
  tireHotGrip = '%', hitMutual = '%', hitMediumKph = 'km/h', hitHeavyKph = 'km/h',
}
-- Seconds on the server, minutes here.
local MINUTES = { raceTimeLimit = true, qualiTimeLimit = true }
-- A race to the clock with no time set yet starts from this, or the server refuses it.
local FIRST_TIME = 1200

-- ---------------------------------------------------------------------------
-- Which rules mean something now: the rest are off the page
-- ---------------------------------------------------------------------------
local function on(key) return function (v) return v[key] == true end end
local function some(key) return function (v) return num(v[key]) > 0 end end
local function hits(v) return v.hitsDerby == true or v.hitsRace == true end
local function cuts(v) return v.enableCheckpointSkipPenalty == true or v.trackLimits == true end
local function lifts(v) return cuts(v) and v.checkpointSkipPenaltyType ~= 'time' end
local WHEN = {
  totalLaps = function (v) return v.raceMode ~= 'timed' end,
  raceTimeLimit = function (v) return v.raceMode ~= 'laps' end,
  finishAfter = some('finishTimer'),
  jumpStartPenalty = on('freeStart'), jumpStartSeconds = on('freeStart'),
  racePitOrder = on('raceFromPits'), qualiPitOrder = on('qualiFromPits'),
  ghostQualiInvisible = on('ghostQuali'),
  heatTransfer = some('heatCount'), heatLaps = some('heatCount'), heatDraw = some('heatCount'),
  resetPenaltySeconds = on('resetPenalty'), resetPenaltyServe = on('resetPenalty'),
  resetPenaltyLaps = function (v) return v.resetPenalty == true and v.resetPenaltyServe == 'required' end,
  resetPenaltyTail = on('resetPenalty'),
  resetTailBefore = function (v) return v.resetPenalty == true and v.resetPenaltyTail == true end,
  checkpointSkipWarningsAllowed = on('enableCheckpointSkipPenalty'),
  -- Leaving the track earns the same penalty.
  checkpointSkipPenaltyType = cuts, checkpointSkipPenaltySeconds = cuts, checkpointSkipPitServe = cuts,
  checkpointSkipLiftSeconds = lifts, checkpointSkipLiftWindow = lifts, checkpointSkipLiftUnserved = lifts,
  checkpointSkipPitLaps = function (v) return cuts(v) and v.checkpointSkipPitServe == 'required' end,
  trackLimitWarnings = on('trackLimits'), trackLimitKeep = on('trackLimits'),
  cautionSpeedLimiter = on('cautionSpeedWarn'), cautionSpeedLeader = on('cautionSpeedWarn'),
  cautionCatchGap = function (v) return v.cautionSpeedLeader == true and v.cautionLeaderOnly ~= true end,
  cautionLeaderOnly = on('cautionSpeedLeader'),
  luckyDog = function (v) return v.lapsBack ~= true end,
  cautionLastLaps = function (v) return num(v.gwcAttempts) == 0 end,
  pitSpeed = on('pitSpeedLimiter'), pitSpeedUnit = on('pitSpeedLimiter'), pitLaneRadius = on('pitSpeedLimiter'),
  pitStopMissed = some('pitStopsRequired'),
  pitStopPenaltySeconds = function (v) return num(v.pitStopsRequired) > 0 and v.pitStopMissed == 'time' end,
  pitRepairSeconds = on('pitAllowRepair'), pitTireChange = on('pitAllowTires'),
  pitTireSeconds = on('pitAllowTires'), pitTireSetSeconds = on('pitAllowTires'),
  pitFuelSeconds = on('pitAllowFuel'), pitFuelTankSeconds = on('pitAllowFuel'), pitFuelLimit = on('pitAllowFuel'),
  tireWearRate = on('tireWear'), tireWearGrip = on('tireWear'), tireWearFlat = on('tireWear'),
  tireWarmupRate = on('tireWarmup'), tireColdGrip = on('tireWarmup'), tireBrakeHeat = on('tireWarmup'),
  tireOverheat = on('tireWarmup'),
  tireHeatWear = function (v) return v.tireWear == true and v.tireWarmup == true end,
  tireHotGrip = function (v) return v.tireWarmup == true and v.tireOverheat == true end,
  jokerExtra = on('jokerEnabled'), jokerLap1 = on('jokerEnabled'),
  jokerExtraSeconds = function (v) return v.jokerEnabled == true and v.jokerExtra == 'time' end,
  hitLight = hits, hitMedium = hits, hitHeavy = hits, hitMutual = hits, hitTakedown = hits, hitOut = hits,
  hitRepeatSeconds = hits, hitTakedownSeconds = hits, hitDoorFoul = hits,
  hitDerbyWinner = on('hitsDerby'), hitCup = on('hitsRace'), incidentSeconds = on('incidentList'),
  hitMediumKph = function (v) return hits(v) or v.incidentList == true end,
  hitHeavyKph = function (v) return hits(v) or v.incidentList == true end,
}
-- For the test: a rule renamed on the server leaves one of these behind.
S.TABLES = { LABELS, PICKS, LOWEST, UNIT, MINUTES, WHEN }

-- ---------------------------------------------------------------------------
-- The page
-- ---------------------------------------------------------------------------
local function sentence(s)
  s = tostring(s or '')
  return s:sub(1, 1):upper() .. s:sub(2)
end

local function options(d)
  local out, has = {}, {}
  for _, k in ipairs(d.of) do has[k] = true end
  for _, p in ipairs(PICKS[d.key] or {}) do
    if has[p[1]] then out[#out + 1] = { v = p[1], label = p[2], hint = p[3] }; has[p[1]] = nil end
  end
  for _, k in ipairs(d.of) do
    if has[k] then out[#out + 1] = { v = k, label = sentence(k) } end
  end
  return out
end

local function rowOf(d, locked)
  local v = st.v[d.key]
  local row = {
    key = d.key, label = LABELS[d.key] or sentence(d.name:gsub('%-', ' ')), hint = sentence(d.what),
    v = v, off = locked and not d.anytime or nil,
  }
  if type(d.of) == 'table' then
    row.kind, row.options = 'pick', options(d)
    -- Set by hand in the Start column, which only the panel has. First in the list, so
    -- it shows, until another is picked.
    if d.key == 'gridMode' and v == 'custom' then
      table.insert(row.options, 1, { v = v, label = 'Custom', hint = 'Set by hand in the panel' })
    end
  elseif d.lo == nil then
    row.kind = 'switch'
  else
    local per = MINUTES[d.key] and 60 or 1
    row.kind, row.v, row.lo, row.hi, row.step = 'number', num(v) / per, num(d.lo) / per, num(d.hi) / per, num(d.step)
    -- 0 would make it a race to laps again.
    if d.key == 'raceTimeLimit' then row.lo = 1 end
    row.unit = per == 60 and 'min' or UNIT[d.key] or d.unit == 'time' and 's' or nil
    row.low = LOWEST[d.key]   -- the page has the number as it is typed, so it decides
  end
  return row
end

function S.doc()
  local now, groups, by = st.now, {}, {}
  for _, d in ipairs(st.defs) do
    if not WHEN[d.key] or WHEN[d.key](st.v) then
      local g = by[d.group]
      if not g then
        g = { id = d.group, title = GROUPS[d.group] or sentence(d.group), rows = {} }
        by[d.group], groups[#groups + 1] = g, g
      end
      g.rows[#g.rows + 1] = rowOf(d, now.running)
    end
  end
  local function marked(from, loaded)
    local out = {}
    for i, t in ipairs(from) do
      out[i] = { name = t.name, detail = t.detail, on = t.name == loaded or nil }
    end
    return out
  end
  return {
    ready = #st.defs > 0 or nil, groups = groups,
    sets = list(st.sets.sets), active = st.sets.active, defaults = st.sets.atDefaults or nil,
    tracks = marked(st.tracks, now.track), arenas = marked(st.arenas, now.arena),
    -- Why no track can be loaded, and why most rules cannot change.
    busy = now.busy and 'Tracks and arenas can be loaded once this event is over.' or nil,
    running = now.running and 'Rulesets and most rules can only change once the session is over.' or nil,
    loop = now.loop and 'The event loop "' .. now.loop .. '" sets its own track and rules as it goes.' or nil,
  }
end

local function push()
  if st.on then guihooks.trigger('RaceManagerLobbySetup', S.doc()) end
end

-- What is loaded and what is on, from lobby.lua on every update: drawn when it moves.
function S.now(track, arena, busy, running, loop)
  st.now = { track = track, arena = arena, busy = busy, running = running, loop = loop }
  local seen = table.concat({ tostring(track), tostring(arena), tostring(busy), tostring(running), tostring(loop) }, '\n')
  if seen ~= st.seen then
    st.seen = seen
    push()
  end
end

-- ---------------------------------------------------------------------------
-- From the server
-- ---------------------------------------------------------------------------
function S.sheet(data)
  if type(data.defs) == 'table' then st.defs, st.v = data.defs, {} end
  for k, v in pairs(list(data.v)) do st.v[k] = v end
  if type(data.sets) == 'table' then st.sets = data.sets end
  if type(data.msg) == 'string' then guihooks.trigger('RaceManagerLobbyNote', { msg = data.msg }) end
  push()
end

local function count(l, word)
  l = list(l)
  return #l > 0 and #l .. ' ' .. word .. (#l == 1 and '' or 's') or nil
end

-- The whole layouts come, gates and all, so only the words are kept.
function S.layouts(data)
  st.tracks = {}
  for i, l in ipairs(list(data.layouts)) do
    local parts = { l.drag and 'Drag strip' or l.pointToPoint and 'Sprint stage' or 'Circuit' }
    for _, p in ipairs({ count(l.checkpoints, 'gate') or false, count(l.startPositions, 'grid slot') or false,
      count(l.pits, 'pit stall') or false, #list(l.joker) > 0 and 'joker lap' or false }) do
      if p then parts[#parts + 1] = p end
    end
    st.tracks[i] = { name = tostring(l.name), detail = table.concat(parts, ', ') }
  end
  push()
end

function S.derbies(data)
  st.arenas = {}
  for i, l in ipairs(list(data.layouts)) do
    st.arenas[i] = { name = tostring(l.name), detail = count(l.startPositions, 'start slot') or 'No start slots' }
  end
  push()
end

-- ---------------------------------------------------------------------------
-- From the page
-- ---------------------------------------------------------------------------
function S.open()
  if not host.isAdmin() then return end
  st.on = true
  push()
  host.send('RM_Rules', { op = 'sheet' })
  host.send('RM_RequestLayouts', '')
  host.send('RM_DerbyRequestLayouts', '')
end

function S.close()
  if not st.on then return end
  st.on = false
  -- Logged out meanwhile, the server has dropped it already.
  if host.isAdmin() then host.send('RM_Rules', { op = 'close' }) end
end

function S.rule(key, value)
  local def
  for _, d in ipairs(st.defs) do if d.key == key then def = d end end
  if not def then return end
  local set = {}
  if MINUTES[key] then
    value = math.floor(num(value) * 60 + 0.5)
  elseif key == 'raceMode' and value ~= 'laps' and num(st.v.raceTimeLimit) == 0 then
    set[1] = { 'raceTimeLimit', FIRST_TIME }
  end
  set[#set + 1] = { key, value }
  host.send('RM_Rules', { op = 'set', set = set })
end

function S.saved(op, name)
  if op == 'load' or op == 'save' or op == 'defaults' then
    host.send('RM_Rules', { op = op, name = tostring(name or '') })
  end
end

-- Only one that is on the list, which is what the server has for this map.
local function load(from, name, how)
  if st.now.busy then return end
  for _, t in ipairs(from) do if t.name == name then return how(name) end end
end
function S.track(name) load(st.tracks, name, host.loadTrack) end
function S.arena(name) load(st.arenas, name, host.loadArena) end

function S.reset() fresh() end
function S.init(h) host = h end

return S
