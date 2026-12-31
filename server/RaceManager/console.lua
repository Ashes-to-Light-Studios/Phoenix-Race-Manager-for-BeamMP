-- PhoenixRM: THE SERVER CONSOLE: `prm help` and the rest, typed where the server
-- runs. THE SAME HANDLERS AS THE ADMIN PANEL, called as a full admin
-- (auth.CONSOLE), so a command is checked, saved and announced as its button is.
--
-- WHO CAN TYPE HERE. BeamMP raises onConsoleInput with the line and nothing else.
-- A player's client can fire any event a plugin registers, but always as (player
-- id, text): anything of that shape is refused.
--
-- THE ANSWER IS PRINTED, NOT RETURNED, below BeamMP 3.9.3: a string returned from a
-- Lua state that also runs a timer could crash the server (BeamMP-Server issue
-- 435). Returning nothing costs one "Unknown command" line after the answer.
--
-- NOTHING GLOBAL AT FILE SCOPE (docs/ARCHITECTURE.md): RM_onConsoleInput comes from
-- init().

local M = {}
local host

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------
-- { group, what it is }, then in each: { name to type, rule in settings.lua, what
-- it does, unit }. tests/console_test.lua fails a rule that is not in here.
M.GROUPS = {
  { 'race',     'length, flags, and what happens after it' },
  { 'start',    'grid, pace lap and jump starts' },
  { 'quali',    'qualifying' },
  { 'heats',    'heats and transfers' },
  { 'resets',   'vehicle resets and their penalty' },
  { 'cuts',     'checkpoint skips and track limits' },
  { 'caution',  'cautions and restarts' },
  { 'pits',     'pit lane, stops and services' },
  { 'tires',    'tire wear, tire heat and brake cooling' },
  { 'joker',    'rallycross joker lap' },
  { 'hits',     'hits and takedowns, and race control\'s contacts list' },
  { 'server',   'voting, results and names' },
}

M.SETTINGS = {
  hits = {
    { 'derby-hits',       'hitsDerby',       'score hits and takedowns in a derby' },
    { 'race-hits',        'hitsRace',        'score hits in a race' },
    { 'hit-light',        'hitLight',        'points for a light hit' },
    { 'hit-medium',       'hitMedium',       'points for a medium hit' },
    { 'hit-heavy',        'hitHeavy',        'points for a heavy hit' },
    { 'hit-mutual',       'hitMutual',       'percent of those each car gets for a mutual hit' },
    { 'hit-takedown',     'hitTakedown',     'points for a takedown' },
    { 'hit-out',          'hitOut',          'points for hitting a car already out' },
    { 'hit-repeat',       'hitRepeatSeconds', 'seconds before the same car scores on the same car again' },
    { 'takedown-time',    'hitTakedownSeconds', 'seconds before a car stopped that a hit still took it down' },
    { 'derby-on-points',  'hitDerbyWinner',  'the most points win a derby, not the last car standing' },
    { 'hits-in-cup',      'hitCup',          'race hit points count toward the cup' },
    { 'door-foul',        'hitDoorFoul',     'a hit on the driver\'s door scores nothing and is flagged' },
    { 'medium-from',      'hitMediumKph',    'closing speed, in km/h, that makes a contact medium' },
    { 'heavy-from',       'hitHeavyKph',     'closing speed, in km/h, that makes a contact heavy' },
    { 'contacts-list',    'incidentList',    'list each race\'s contacts for race control' },
    { 'incident-time',    'incidentSeconds', 'seconds after a contact that a spin makes it an incident' },
  },
  race = {
    { 'laps',             'totalLaps',       'laps in a race' },
    { 'race-time',        'raceTimeLimit',   'race clock, 0 for a race to laps', 'time' },
    { 'race-type',        'raceMode',        'race to laps, to a clock, or endurance' },
    { 'finish-after',     'finishAfter',     'cars home before the finish countdown starts' },
    { 'finish-timer',     'finishTimer',     'how long the rest then have, 0 waits for all', 'time' },
    { 'blue-flags',       'blueFlags',       'show blue flags' },
    { 'drafting',         'drafting',        'slipstream between cars' },
    { 'crash-damage',     'crashDamage',     'how alike a wreck looks on every PC, on a PhoenixMP server' },
    { 'black-flag-stop',  'blackFlagSeconds', 'how long a black flag holds a car', 'time' },
    { 'black-flag-laps',  'blackFlagLaps',   'laps to serve a black flag in' },
    { 'review-minutes',   'reviewMinutes',   'minutes results stay provisional, 0 for final at the flag' },
    { 'driver-reports',   'driverReports',   'drivers may report one another to race control' },
  },
  start = {
    { 'ready-check',      'readyCheck',      'drivers press Ready to be placed' },
    { 'grid-order',       'gridMode',        'how Generate Grid lines the cars up' },
    { 'pace-lap',         'paceLap',         'a pace lap before the green' },
    { 'free-start',       'freeStart',       'cars are not held through the countdown' },
    { 'jump-start',       'jumpStartPenalty', 'a jump start costs time, or a second joker' },
    { 'jump-start-time',  'jumpStartSeconds', 'the time a jump start costs', 'time' },
    { 'race-from-pits',   'raceFromPits',    'start the race from the pit stalls' },
    { 'race-pit-order',   'racePitOrder',    'stalls by grid order, or as assigned' },
  },
  quali = {
    { 'quali-laps',       'qualiLapLimit',   'timed laps each, 0 for no limit' },
    { 'quali-time',       'qualiTimeLimit',  'session clock, 0 for no limit', 'time' },
    { 'quali-ghosts',     'ghostQuali',      'cars pass through each other' },
    { 'quali-invisible',  'ghostQualiInvisible', 'and do not see each other' },
    { 'quali-from-pits',  'qualiFromPits',   'start from the pit stalls' },
    { 'quali-pit-order',  'qualiPitOrder',   'stalls by grid order, or as assigned' },
  },
  heats = {
    { 'heats',            'heatCount',       'number of heats, 0 for none' },
    { 'heat-transfer',    'heatTransfer',    'cars through from each heat' },
    { 'heat-laps',        'heatLaps',        'laps in a heat, 0 for the race distance' },
    { 'heat-draw',        'heatDraw',        'how drivers are put into heats' },
  },
  resets = {
    { 'resets',           'maxResets',       'resets each driver may use, -1 for unlimited' },
    { 'reset-place',      'resetMode',       'reset on the spot, or at the last checkpoint' },
    { 'reset-refuel',     'resetRefuel',     'a reset fills the tank' },
    { 'reset-penalty',    'resetPenalty',    'a reset in a race costs time' },
    { 'reset-penalty-time', 'resetPenaltySeconds', 'the time it costs', 'time' },
    { 'reset-penalty-serve', 'resetPenaltyServe', 'serve it in a pit stall' },
    { 'reset-penalty-laps', 'resetPenaltyLaps', 'laps to serve it in' },
    { 'reset-tail',       'resetPenaltyTail', 'under caution, the tail of the lap instead' },
    { 'reset-tail-before', 'resetTailBefore', 'and for resets this long before the caution', 'time' },
  },
  cuts = {
    { 'cut-rules',        'enableCheckpointSkipPenalty', 'penalties for skipping a checkpoint' },
    { 'cut-warnings',     'checkpointSkipWarningsAllowed', 'warnings before a penalty' },
    { 'cut-penalty',      'checkpointSkipPenaltyType', 'time, a lift off the throttle, or both' },
    { 'cut-time',         'checkpointSkipPenaltySeconds', 'the time a skip costs', 'time' },
    { 'cut-lift',         'checkpointSkipLiftSeconds', 'how long to lift for', 'time' },
    { 'cut-lift-window',  'checkpointSkipLiftWindow', 'green running to do it in', 'time' },
    { 'cut-lift-missed',  'checkpointSkipLiftUnserved', 'a lift not done costs time, or a black flag' },
    { 'cut-serve',        'checkpointSkipPitServe', 'serve the time in a pit stall' },
    { 'cut-serve-laps',   'checkpointSkipPitLaps', 'laps to serve it in' },
    { 'limits',           'trackLimits',     'penalties for leaving the paved track' },
    { 'limits-warnings',  'trackLimitWarnings', 'warnings before the same penalty as a cut' },
    { 'limits-speed',     'trackLimitKeep',  'percent of the speed kept that makes it count' },
  },
  caution = {
    { 'caution-order',    'cautionMode',     'freeze the order at the line, or at the call' },
    { 'caution-speed',    'cautionSpeed',    'speed under caution and on a pace lap' },
    { 'caution-unit',     'cautionSpeedUnit', 'its unit' },
    { 'caution-warning',  'cautionSpeedWarn', 'tell a car that is too fast' },
    { 'caution-limiter',  'cautionSpeedLimiter', 'hold cars to it' },
    { 'safety-car',       'cautionSpeedLeader', 'hold only the leader until the rest catch up' },
    { 'safety-car-gap',   'cautionCatchGap', 'metres to the car ahead that count as caught up' },
    { 'safety-car-only',  'cautionLeaderOnly', 'never hold anyone but the leader' },
    { 'lucky-dog',        'luckyDog',        'the first lapped car gets its lap back' },
    { 'laps-back',        'lapsBack',        'every lapped car gets its laps back' },
    { 'caution-last-laps', 'cautionLastLaps', 'last laps that do not count under caution, 0 for off' },
    { 'overtime',         'gwcAttempts',     'green-white-checkered tries, 0 for off' },
  },
  pits = {
    { 'pit-limiter',      'pitSpeedLimiter', 'hold cars to the pit lane speed' },
    { 'pit-speed',        'pitSpeed',        'pit lane speed' },
    { 'pit-unit',         'pitSpeedUnit',    'its unit' },
    { 'pit-radius',       'pitLaneRadius',   'metres from a stall, on a track with no pit entry and exit' },
    { 'pit-stops',        'pitStopsRequired', 'stops each driver must make, 0 for none' },
    { 'pit-missed',       'pitStopMissed',   'a missed stop costs time, or the result' },
    { 'pit-missed-time',  'pitStopPenaltySeconds', 'the time each one costs', 'time' },
    { 'pit-wrong-stall',  'pitWrongStallSeconds', 'held longer in another driver\'s stall', 'time' },
    { 'pit-repair',       'pitAllowRepair',  'stops may repair' },
    { 'pit-repair-time',  'pitRepairSeconds', 'how long a repair takes', 'time' },
    { 'pit-tires',        'pitAllowTires',   'stops may change tires' },
    { 'pit-tire-change',  'pitTireChange',   'a set at once, pairs too, or single tires too' },
    { 'pit-tire-time',    'pitTireSeconds',  'how long one tire takes', 'time' },
    { 'pit-set-time',     'pitTireSetSeconds', 'how long a set takes', 'time' },
    { 'pit-fuel',         'pitAllowFuel',    'stops may refuel' },
    { 'pit-fuel-time',    'pitFuelSeconds',  'to start refuelling', 'time' },
    { 'pit-tank-time',    'pitFuelTankSeconds', 'to fill a whole tank', 'time' },
    { 'pit-fuel-limit',   'pitFuelLimit',    'most liters a stop fills a car to, 0 for no limit' },
    { 'pit-lock',         'pitLockPlan',     'every stop does everything, drivers cannot choose' },
  },
  tires = {
    { 'tire-wear',        'tireWear',        'tires wear and lose grip' },
    { 'tire-wear-rate',   'tireWearRate',    'how fast, 100 is normal' },
    { 'tire-wear-grip',   'tireWearGrip',    'percent grip left on a worn tire' },
    { 'tire-wear-flat',   'tireWearFlat',    'a worn out tire goes flat' },
    { 'tire-warmup',      'tireWarmup',      'cold tires grip less' },
    { 'tire-warmup-rate', 'tireWarmupRate',  'how fast they warm, 100 is normal' },
    { 'tire-cold-grip',   'tireColdGrip',    'percent grip of a cold tire' },
    { 'tire-reset-fresh', 'tireResetFresh',  'a reset in a session fits fresh tires too' },
    { 'tire-brake-heat',  'tireBrakeHeat',   'hot brakes warm the tires, with warm-up on' },
    { 'tire-heat-wear',   'tireHeatWear',    'hot tires wear faster, with wear and warm-up on' },
    { 'tire-overheat',    'tireOverheat',    'overheated tires lose grip, with warm-up on' },
    { 'tire-hot-grip',    'tireHotGrip',     'percent grip of an overheated tire' },
    { 'brake-cooling',    'brakeCooling',    'drivers set their own brake cooling' },
    { 'tire-opt-out',     'tireOptOut',      'drivers may turn all of it off between sessions' },
  },
  joker = {
    { 'joker',            'jokerEnabled',    'one joker lap each, on a track with a joker route' },
    { 'joker-extra',      'jokerExtra',      'a second run costs time, or the result' },
    { 'joker-extra-time', 'jokerExtraSeconds', 'the time it costs', 'time' },
    { 'joker-lap-1',      'jokerLap1',       'the joker is open on lap 1' },
  },
  -- Not rules.lua's: each has a handler of its own. `read` and `send` below.
  server = {
    { 'map-voting',       'mapVoting',       'drivers may call a map vote' },
    { 'vote-percent',     'mapVotePercent',  'share of everyone connected who must vote yes' },
    { 'save-results',     'saveResultsOnServer', 'save results in the server\'s results folder' },
    { 'copy-results',     'copyResultsToAdmins', 'copy results to each admin\'s PC' },
    { 'results-laps',     'lapsInResults',   'list every lap in a race\'s results file' },
    { 'display-names',    'nametags',        'show the names admins gave on nametags' },
    { 'approved-cars',    'garageEnforce',   'only cars on the garage list may spawn' },
    { 'auto-practice',    'autoPractice',    'time everyone on the loaded track between sessions' },
    { 'online-features',  'onlineFeatures',  'the server may go online: update checks, Discord' },
  },
}

-- { read, handler, payload }. `true` for on/off; else { lowest, highest }.
local SERVER = {
  mapVoting = { function () return host.CFG.mapVoting == true end, true,
    'RM_onMapVoteConfig', function (v) return { enabled = v } end },
  mapVotePercent = { function () return host.CFG.mapVotePercent end, { 1, 100 },
    'RM_onMapVoteConfig', function (v) return { percent = v } end },
  saveResultsOnServer = { function () return host.CFG.saveResultsOnServer == true end, true,
    'RM_onSetResultsSave', function (v) return { server = v } end },
  copyResultsToAdmins = { function () return host.CFG.copyResultsToAdmins == true end, true,
    'RM_onSetResultsSave', function (v) return { admins = v } end },
  lapsInResults = { function () return host.CFG.lapsInResults == true end, true,
    'RM_onSetResultsSave', function (v) return { laps = v } end },
  nametags = { function () return host.race.nametags == true end, true,
    'RM_onSetNametags', function (v) return { enabled = v } end },
  garageEnforce = { function () return host.garage().enforce == true end, true,
    'RM_onSetGarageEnforce', function (v) return { enabled = v } end },
  autoPractice = { function () return host.race.practiceAutoOn ~= nil and host.race.practiceAutoOn() == true end,
    true, 'RM_onSetAutoPractice', function (v) return { on = v } end },
  onlineFeatures = { function () return host.CFG.onlineFeatures == true end, true,
    'RM_onSetOnlineFeatures', function (v) return { on = v } end },
}

-- ---------------------------------------------------------------------------
-- Talking
-- ---------------------------------------------------------------------------
local function say(text) print('[PhoenixRM] ' .. text) end
local function row(text) print('    ' .. text) end

local function column(s, n)
  s = tostring(s)
  return s .. (' '):rep(math.max(1, n - #s))
end

-- BeamMP 3.9.3 and up take an answer back safely: see the top.
local function canAnswer()
  local ok, major, minor, patch = pcall(MP.GetServerVersion)
  major, minor, patch = tonumber(major), tonumber(minor), tonumber(patch) or 0
  if not (ok and major and minor) then return false end
  if major ~= 3 then return major > 3 end
  return minor > 9 or (minor == 9 and patch >= 3)
end

-- Runs a panel handler as the console. What it would have told the admin who
-- pressed the button (a notice, a refusal, a chat line) is printed instead;
-- true when there was anything.
local function run(name, data)
  if type(rawget(_G, name)) ~= 'function' then
    say('That is not part of this install.')
    return true
  end
  local told = false
  local err = host.auth.runAs(host.auth.CONSOLE, 'the server console', name, data, function (text)
    told = true
    say(text)
  end)
  if err then
    told = true
    say('That failed: ' .. err)
  end
  return told
end
M.run = run

-- ---------------------------------------------------------------------------
-- Values
-- ---------------------------------------------------------------------------
-- 90, 90s, 20m, 1h or 1:30:00 as seconds, or nil.
function M.seconds(text)
  local n, unit = text:match('^(%d+%.?%d*)([smh]?)$')
  if n then return tonumber(n) * (unit == 'h' and 3600 or unit == 'm' and 60 or 1) end
  local h, m, s = text:match('^(%d+):(%d%d):(%d%d)$')
  if h then return h * 3600 + m * 60 + s end
  m, s = text:match('^(%d+):(%d%d)$')
  if m then return m * 60 + s end
  return nil
end

local function show(v, unit)
  if type(v) == 'boolean' then return v and 'on' or 'off' end
  if unit == 'time' and type(v) == 'number' then
    if v >= 60 and v % 60 == 0 then
      return (v >= 3600 and v % 3600 == 0) and string.format('%gh', v / 3600)
        or string.format('%gm', v / 60)
    end
    return string.format('%gs', v)
  end
  if type(v) == 'number' then return string.format('%g', v) end
  return tostring(v)
end

local function serverTakes(spec)
  if spec[2] == true then return 'on or off' end
  return spec[2][1] .. ' to ' .. spec[2][2]
end

-- Whether this install has the setting, its value, and what it takes.
local function look(group, e)
  if group == 'server' then
    local spec = SERVER[e[2]]
    if not rawget(_G, spec[3]) or (e[2] == 'onlineFeatures' and host.race.hosted) then return nil end
    return spec[1](), serverTakes(spec)
  end
  local rules = host.race.rules
  if not rules then return nil end
  local takes = rules.takes(e[2])
  if e[4] == 'time' then
    local lo, hi = takes:match('^(%S+) to (%S+)$')
    takes = show(tonumber(lo), 'time') .. ' to ' .. show(tonumber(hi), 'time')
  end
  return rules.read(e[2]), takes
end

local function findSetting(name)
  local low = name:lower()
  for _, g in ipairs(M.GROUPS) do
    for _, e in ipairs(M.SETTINGS[g[1]]) do
      if e[1] == low or e[2]:lower() == low then return g[1], e end
    end
  end
end

-- ---------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------
local CMD = {}

M.HELP = {
  { 'status',             'what the server is running now' },
  { 'settings',           'the groups of settings' },
  { 'settings pits',      'one group: each value, and what it takes' },
  { 'set laps 25',        'change a setting' },
  { 'admins',             'who may run races' },
  { 'admin add NAME',     'let a BeamMP account in as an admin (or: remove)' },
  { 'moderator add NAME', 'the same, as a moderator' },
  { 'password NEW',       'change the admin password' },
  { 'tracks',             'the tracks saved for this map' },
  { 'track NAME',         'load one for everyone' },
  { 'maps',               'the maps this server has' },
  { 'map NAME',           'switch to one' },
  { 'quali',              'form the qualifying grid' },
  { 'grid',               'form the race grid' },
  { 'start',              'start the countdown' },
  { 'end',                'end the session' },
  { 'loops',              'the event loops saved for this map' },
  { 'loop NAME',          'start one (or: stop, skip, resume)' },
  { 'ai 6',               'six AI drivers (a PhoenixMP server only; or: ai off)' },
  { 'ai 6 60 90',         'the same, with skill from 60 to 90 percent' },
  { 'update',             'how to update PRM' },
}

function CMD.help()
  say('Phoenix Race Manager ' .. host.RM_BUILD .. '. Type prm, then:')
  for _, h in ipairs(M.HELP) do row(column(h[1], 21) .. h[2]) end
end

local PHASE = { waiting = 'none', grid = 'on the grid', countdown = 'countdown',
  qualifying = 'qualifying', racing = 'racing', finished = 'finished' }

function CMD.status()
  local race = host.race
  local l = race.layout
  local session = PHASE[race.phase] or tostring(race.phase)
  if race.derbyUnderWay and race.derbyUnderWay() then session = 'a derby' end
  if race.dragUnderWay and race.dragUnderWay() then session = 'a drag pass' end
  local n = 0
  for _ in pairs(host.onlinePlayers()) do n = n + 1 end
  local map = host.getCurrentMap()
  say('Phoenix Race Manager ' .. host.RM_BUILD .. (race.hosted and ' (hosted version)' or ''))
  row(column('Map', 12) .. tostring(race.mapLabel and race.mapLabel(map) or map))
  row(column('Track', 12) .. (type(l) == 'table' and l.name or 'none loaded (prm tracks)'))
  row(column('Session', 12) .. session)
  row(column('Race', 12) .. host.raceLength())
  local loop = race.loop and race.loop.wire()
  if loop then
    row(column('Event loop', 12) .. string.format('%s, event %d of %d: %s, %d driver(s) in it',
      loop.name, loop.n, loop.of, loop.track, loop.joined))
  end
  row(column('Players', 12) .. n .. ' connected, ' .. host.signedIn() .. ' signed in to run races')
end

function CMD.ai(rest)
  local race = host.race
  local s = race.botsNow and race.botsNow()
  if not s or not s.can then return say('AI drivers need a PhoenixMP server.') end
  local n, low, high = rest:match('^(%d+)%s*(%d*)%s*(%d*)$')
  if rest:lower() == 'off' then n = '0' end
  if n then
    race.botsApply(nil, { count = tonumber(n), low = tonumber(low), high = tonumber(high) or tonumber(low) })
    s = race.botsNow()
  end
  say(string.format('%d AI driver(s) wanted, %d here, skill %d to %d percent.', s.count, #s.drivers, s.low, s.high))
  if s.problem then row(s.problem) end
  if s.auto then
    row('Automatic AI distribution')
    for _, h in ipairs(s.hosts) do
      row(string.format('%s: %d AI, %d active, %d FPS, %.1f%% sim, p99 %d ms, ping %d ms',
        h.name, h.bots, h.active, h.fps, h.pace / 10, h.p99, h.ping))
    end
  end
  for _, d in ipairs(s.drivers) do row(column(d.name, 24) .. d.skill .. '%, run by ' .. tostring(d.by)) end
end

function CMD.settings(rest)
  local want = rest:lower()
  if want == '' then
    say('Settings are in groups. Type prm settings, then one of these:')
    for _, g in ipairs(M.GROUPS) do row(column(g[1], 12) .. g[2]) end
    return
  end
  local list = M.SETTINGS[want]
  if not list then
    -- One setting by its own name.
    local group, e = findSetting(want)
    if not e then return say('There is no group or setting called "' .. rest .. '". Type prm settings.') end
    want, list = group, { e }
  end
  say('Change one with prm set NAME VALUE.')
  for _, e in ipairs(list) do
    local v, takes = look(want, e)
    if takes then
      row(column(e[1], 21) .. column(show(v, e[4]), 13) .. e[3] .. ' (' .. takes .. ')')
    end
  end
end

function CMD.set(rest)
  local name, value = rest:match('^(%S+)%s*=?%s*(.-)$')
  if not name then return say('Type prm set NAME VALUE, such as prm set laps 25. prm settings lists them.') end
  local group, e = findSetting(name)
  if not e then return say('There is no setting called "' .. name .. '". Type prm settings.') end
  local was, takes = look(group, e)
  if not takes then return say(e[1] .. ' is not part of this install.') end
  if value == '' then
    return say(e[1] .. ' is ' .. show(was, e[4]) .. '. ' .. e[3] .. ' (' .. takes .. ').')
  end
  local low = value:lower()
  if e[4] == 'time' then
    local secs = M.seconds(low)
    if not secs then return say(e[1] .. ' takes ' .. takes .. ', such as 90s, 20m or 1h.') end
    low = string.format('%g', secs)
  end
  if e[2] == 'maxResets' and low == 'unlimited' then low = '-1' end

  if group ~= 'server' then
    local ok, note = host.race.rules.setOne(e[2], low)
    if not ok then return say(e[1] .. ' is still ' .. show(was, e[4]) .. '. ' .. note) end
    local now = look(group, e)
    print('[PhoenixRM] ' .. e[1] .. ' set to ' .. show(now, e[4]) .. ' by the server console')
    return say(e[1] .. ' is now ' .. show(now, e[4]) .. '.' .. (note ~= '' and (' ' .. note) or ''))
  end

  local spec, v = SERVER[e[2]], nil
  if spec[2] == true then
    if low == 'on' or low == 'yes' or low == 'true' then v = true end
    if low == 'off' or low == 'no' or low == 'false' then v = false end
  else
    v = tonumber(low)
    if v and (v < spec[2][1] or v > spec[2][2]) then v = nil end
  end
  if v == nil then return say(e[1] .. ' takes ' .. takes .. '.') end
  run(spec[3], spec[4](v))
  local now = look(group, e)
  say(e[1] .. (now == v and ' is now ' or ' is still ') .. show(now) .. '.')
end

function CMD.admins()
  local function names(list) return #list > 0 and table.concat(list, ', ') or 'none' end
  host.config.reloadLists()
  say('Signed in by their BeamMP account as they join:')
  row(column('Admins', 12) .. names(host.CFG.admins))
  row(column('Moderators', 12) .. names(host.CFG.moderators))
  row('Anyone with the password can sign in too: the Admin tab in game.')
end

local function editAccounts(list, word, rest)
  local op, name = rest:match('^(%S+)%s+(.+)$')
  op = op and op:lower()
  if op ~= 'add' and op ~= 'remove' then
    return say('Type prm ' .. word .. ' add NAME, or prm ' .. word .. ' remove NAME, with a BeamMP account name.')
  end
  run('RM_onSetAccount', { list = list, name = name, remove = op == 'remove' and 'true' or 'false' })
end
function CMD.admin(rest) editAccounts('admins', 'admin', rest) end
function CMD.moderator(rest) editAccounts('moderators', 'moderator', rest) end

-- The line typed stays in the console's own log: said, because it is easily
-- missed, and prm admin add needs no password at all.
function CMD.password(rest)
  if rest == '' then return say('Type prm password NEW. Or let an account in without one: prm admin add NAME.') end
  run('RM_onChangePassword', { password = rest })
  if host.auth.adminPw == rest then
    say('The admin password is changed. This console keeps what you typed: anyone who can read it has the password.')
  end
end

function CMD.tracks()
  local list, map = host.layouts()
  if #list == 0 then return say('No tracks are saved for ' .. tostring(map) .. ' yet.') end
  local now = type(host.race.layout) == 'table' and host.race.layout.name
  say('Tracks saved for ' .. tostring(map) .. '. Load one with prm track NAME.')
  for _, l in ipairs(list) do row(l.name .. (l.name == now and '  (loaded)' or '')) end
end

-- The one item `text` names: the whole name, else the only one holding it.
local function choose(list, text, nameOf)
  local low, part = text:lower(), {}
  for _, e in ipairs(list) do
    for _, n in ipairs(nameOf(e)) do
      if n:lower() == low then return e end
    end
    for _, n in ipairs(nameOf(e)) do
      if n:lower():find(low, 1, true) then part[#part + 1] = e; break end
    end
  end
  if #part == 1 then return part[1] end
  return nil, part
end

function CMD.track(rest)
  if rest == '' then return CMD.tracks() end
  if host.sessionUnderWay() then return say('Not while a session is running: type prm end first.') end
  local list = host.layouts()
  local l, near = choose(list, rest, function (e) return { e.name } end)
  if not l then
    return say(#near > 1 and ('More than one track has "' .. rest .. '" in its name. Type more of it.')
      or ('No track called "' .. rest .. '" on this map. Type prm tracks.'))
  end
  run('RM_onLoadLayout', { name = l.name })
  local now = host.race.layout
  if type(now) == 'table' and now.name == l.name then
    say('"' .. l.name .. '" is loaded for everyone.')
  end
end

function CMD.maps()
  local maps = host.race.maps
  if not maps then return say('Map switching is not part of this install.') end
  local list, served = maps.catalog(), maps.served()
  say('Maps. Switch with prm map NAME.')
  for _, e in ipairs(list) do
    local note = e.current and 'the map now' or (maps.isInstant(e, served) and ''
      or (maps.restarts and 'restarts the server' or 'not loaded yet'))
    row(column(e.label, 30) .. (e.label ~= e.name and column(e.name, 26) or column('', 26)) .. note)
  end
end

function CMD.map(rest)
  local maps = host.race.maps
  if not maps then return say('Map switching is not part of this install.') end
  if rest == '' then return CMD.maps() end
  local list = maps.catalog()
  local e, near = choose(list, rest, function (m) return { m.name, m.label } end)
  if not e then
    return say(#near > 1 and ('More than one map has "' .. rest .. '" in its name. Type more of it.')
      or ('No map called "' .. rest .. '" on this server. Type prm maps.'))
  end
  if run('RM_onMapSwitch', { map = e.name }) then return end
  if maps.state.phase ~= 'idle' then
    local how = maps.state.method == 'instant' and 'disconnected and can rejoin.'
      or maps.state.method == 'manual' and 'disconnected. Restart the server by hand to finish.'
      or 'disconnected and the server restarts.'
    say('Switching to ' .. e.label .. ' in ' .. tostring(maps.state.left) .. ' seconds. Everyone is '
      .. how .. ' prm map stop calls it off.')
  end
end

local function session(handler, done, phase)
  local told = run(handler)
  if host.race.phase == phase then return say(done) end
  if not told then say('Nothing changed. Type prm status.') end
end

function CMD.quali()
  if host.sessionUnderWay() then return say('A session is running: type prm end first.') end
  session('RM_onStartQualifying', 'The qualifying grid is formed. Type prm start when they are ready.', 'grid')
end
function CMD.grid()
  session('RM_onGenerateGrid', 'The race grid is formed. Type prm start when they are ready.', 'grid')
end
function CMD.start()
  if host.race.phase ~= 'grid' then return say('Form a grid first: prm quali or prm grid.') end
  -- A pace lap has a start of its own, as the panel's Start Race button.
  if host.paceLap() then return session('RM_onStartRace', 'The pace lap is under way.', 'racing') end
  session('RM_onStartCountdown', 'The countdown is running.', 'countdown')
end
CMD['end'] = function ()
  if host.race.phase ~= 'grid' and not host.sessionUnderWay() then
    return say('No session is running.')
  end
  run('RM_onEndRace')
  say('The session is ended.')
end
CMD.stop = CMD['end']

-- Event loops (loop.lua). They are made on the panel's Loop tab.
function CMD.loops()
  local mod = host.race.loop
  if not mod then return say('Event loops are not part of this install.') end
  if mod.broken then return say(mod.broken) end
  local list, now = mod.list(), mod.wire()
  if #list == 0 then return say('No event loops are saved for this map. Make one on the Loop tab in game.') end
  say('Event loops. Start one with prm loop NAME.')
  for _, l in ipairs(list) do
    row(column(l.name, 30) .. #l.events .. ' event' .. (#l.events == 1 and '' or 's')
      .. (now and now.name == l.name and '  (running)' or ''))
  end
end

function CMD.loop(rest)
  local mod = host.race.loop
  if not mod or mod.broken or rest == '' then return CMD.loops() end
  local op = rest:lower()
  if op == 'stop' or op == 'skip' then
    if not mod.running() then return say('No event loop is running.') end
    run('RM_onLoop', { op = op })
    if op == 'skip' then return say('Skipped ahead. Type prm status.') end
    return say('The event loop is stopped. ' .. (mod.adminWire().last and 'prm loop resume goes on with it.'
      or 'Its last event was over, so there is nothing to resume.'))
  end
  if op == 'resume' then
    if mod.running() then return say('An event loop is running already.') end
    if not run('RM_onLoop', { op = op }) and mod.running() then say('The event loop goes on.') end
    return
  end
  local l, near = choose(mod.list(), rest, function (e) return { e.name } end)
  if not l then
    return say(#near > 1 and ('More than one event loop has "' .. rest .. '" in its name. Type more of it.')
      or ('No event loop called "' .. rest .. '" on this map. Type prm loops.'))
  end
  run('RM_onLoop', { op = 'start', name = l.name })
end

function CMD.update(rest)
  local u = host.race.updateSnapshot and host.race.updateSnapshot(host.auth.CONSOLE) or {}
  local page = u.releases or 'the releases page on GitHub'
  local op = rest:lower()
  if not host.race.hosted and op == 'check' then
    if not run('RM_onUpdateCheck') then say('Asking GitHub. Type prm update in a few seconds.') end
    return
  end
  if not host.race.hosted and op == 'install' then
    if not u.available then return say('No newer version is known. Type prm update check first.') end
    if not run('RM_onUpdateStart', { version = u.latest }) then
      say('Installing ' .. tostring(u.latest) .. '. The server restarts when it is done.')
    end
    return
  end
  say('This server has version ' .. host.RM_BUILD .. (host.race.hosted and ' (hosted version).' or '.')
    .. (u.available and (' Version ' .. tostring(u.latest) .. ' is out.') or ''))
  if u.available and u.online then row('Type prm update install to install it and restart.') end
  if u.checkError then row('The last check failed: ' .. tostring(u.checkError)) end
  if u.online and not u.available then row('Type prm update check to look for a newer one.') end
  row('By hand:')
  row('1. Download ' .. (host.race.hosted and 'the zip ending in -hosted.zip' or 'the PhoenixRM zip')
    .. ' from ' .. page)
  row('2. Stop the server.')
  row('3. Extract the zip into the Resources folder, replacing the old files.')
  row('4. Start the server. Tracks, results and settings are kept.')
end
CMD.version = CMD.update

-- ---------------------------------------------------------------------------
-- The line
-- ---------------------------------------------------------------------------
function M.line(text)
  local first, rest = text:match('^%s*(%S+)%s*(.-)%s*$')
  if not first or first:lower() ~= 'prm' then return false end
  local word, args = rest:match('^(%S+)%s*(.-)$')
  word = word and word:lower() or 'help'
  args = args or ''
  if word == 'map' and (args:lower() == 'stop' or args:lower() == 'cancel') then
    if host.race.maps and host.race.maps.state.phase == 'countdown' then
      run('RM_onMapCancel')
      say('The map switch is called off.')
    else
      say('No map switch is counting down.')
    end
    return true
  end
  local fn = CMD[word]
  if not fn then
    say('There is no "prm ' .. word .. '". Type prm help.')
    return true
  end
  local ok, err = pcall(fn, args)
  if not ok then say('That failed: ' .. tostring(err)) end
  return true
end

function M.init(h)
  host = h
  -- The line and nothing else, or it came from a player: see the top.
  function RM_onConsoleInput(text, more)
    if type(text) ~= 'string' or more ~= nil then return end
    if M.line(text) and canAnswer() then return '' end
  end
end

return M
