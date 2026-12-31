-- PhoenixRM: THE PANEL'S COMMANDS, relayed to the server.
--
-- Each checks the shape of what it is given and sends it on: the rules, and who
-- may change them, are the server's. With no server a few set this PC's own
-- copy, so the editor works offline.

local D = {}

-- What the panel calls, by name: raceManager.lua copies it onto the extension.
local M = {}
D.panel = M

-- Assigned by init. The tables are the host's own; its ghostQuali is a local, so
-- keepGhostQuali sets it.
local session, track, ghost
local inMultiplayer, ownVehicle, pushNotice, pushRouteState, editorMsg
local draftSync, keepGhostQuali

function D.init(h)
  session, track, ghost = h.session, h.track, h.ghost
  inMultiplayer, ownVehicle = h.inMultiplayer, h.ownVehicle
  pushNotice, pushRouteState, editorMsg = h.pushNotice, h.pushRouteState, h.editorMsg
  draftSync, keepGhostQuali = h.draftSync, h.keepGhostQuali
end

-- ---------------------------------------------------------------------------
-- Admin authentication (called by the UI app)
-- ---------------------------------------------------------------------------
-- Submit the password; RM_LoginResult answers.
function M.login(password)
  if inMultiplayer() then
    TriggerServerEvent('RM_Login', jsonEncode({ password = tostring(password or '') }))
  else
    -- Offline: local admin outright, so the editor works single-player.
    session.isAdmin = true
    session.role = 'admin'
    guihooks.trigger('RaceManagerAuth', { success = true, role = 'admin', offline = true })
    pushRouteState()
  end
end

-- Log out.
function M.logout()
  -- The durable copy first, or the next route push hands admin back.
  session.isAdmin = false
  session.role = nil
  if inMultiplayer() then TriggerServerEvent('RM_Logout', '') end
  pushRouteState()
end

-- Rotate a master password: `role` 'moderator', else the admin's. An EMPTY
-- moderator password switches the tier off and is sent; an empty admin
-- password has no way back and is refused.
function M.changePassword(newPassword, role, dropListed)
  newPassword = tostring(newPassword or '')
  local moderator = role == 'moderator'
  if newPassword == '' and not moderator then
    editorMsg('Enter a new password first')
    return
  end
  if inMultiplayer() then
    TriggerServerEvent('RM_ChangePassword', jsonEncode({
      password = newPassword, role = moderator and 'moderator' or 'admin',
      -- Moderator login off: config.json's moderator names go too.
      dropListed = (moderator and newPassword == '' and dropListed == true) or nil,
    }))
  end
end

-- config.json's account lists: `list` 'admins' or 'moderators'. The server
-- checks the name and answers on RM_AliasResult.
function M.setAccount(name, list, remove)
  if not inMultiplayer() then return end
  TriggerServerEvent('RM_SetAccount', jsonEncode({
    name = tostring(name or ''),
    list = list == 'admins' and 'admins' or 'moderators',
    remove = remove == true or nil,
  }))
end

-- ---------------------------------------------------------------------------
-- Session commands (called by the UI app) -- all go to the server
-- ---------------------------------------------------------------------------
function M.startQualifying()
  if inMultiplayer() then TriggerServerEvent('RM_StartQualifying', '') end
end

function M.generateGrid()
  if inMultiplayer() then TriggerServerEvent('RM_GenerateGrid', '') end
end

-- An admin sets or clears a driver's display alias; the server owns it.
function M.setAlias(targetId, alias)
  -- BeamMP player ids are ZERO-BASED: only a negative id is invalid.
  targetId = tonumber(targetId)
  if not targetId then
    log('W', 'raceManager', 'setAlias: no target driver id')
    return
  end
  targetId = math.floor(targetId)
  if targetId < 0 then
    log('W', 'raceManager', 'setAlias: invalid target driver id ' .. tostring(targetId))
    return
  end
  if not inMultiplayer() then
    editorMsg('Display names need a BeamMP server')
    return
  end
  -- Logged on the way out: with no result notice after it, the server did not
  -- answer.
  log('I', 'raceManager', string.format('setAlias -> driver %d = "%s"', targetId, tostring(alias or '')))
  TriggerServerEvent('RM_SetAlias', jsonEncode({
    target = targetId,
    alias  = tostring(alias or ''),
  }))
end

-- Laps alone. The panel sends setRaceLimits now; kept as a console command and
-- the fallback if the combined limits ever go.
function M.setTotalLaps(n)
  n = math.floor(tonumber(n) or 0)
  if n < 1 then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetTotalLaps', jsonEncode({ laps = n }))
  end
end

-- Resets per driver per session: negative is unlimited, 0 forbids them.
function M.setMaxResets(n)
  n = math.floor(tonumber(n) or -1)
  if n < 0 then n = -1 end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetMaxResets', jsonEncode({ maxResets = n }))
  else
    session.maxResets = n
    pushRouteState()
  end
end

-- What a legal reset does: repair in place, or respawn at the last checkpoint.
function M.setResetMode(mode)
  mode = (tostring(mode or 'inplace') == 'checkpoint') and 'checkpoint' or 'inplace'
  if inMultiplayer() then
    TriggerServerEvent('RM_SetResetMode', jsonEncode({ mode = mode }))
  else
    session.resetMode = mode
    pushRouteState()
  end
end

-- Whether a reset refuels the car (BeamNG's own reset does), or the fuel it
-- had goes back in.
function M.setResetRefuel(on)
  on = on == true
  if inMultiplayer() then
    TriggerServerEvent('RM_SetResetMode', jsonEncode({ refuel = on }))
  else
    session.resetRefuel = on
    pushRouteState()
  end
end

-- Checkpoint skips, every rule in one event: on/off, warnings before a
-- penalty, the penalty ('time' | 'lift' | 'liftAndTime'), its seconds, the
-- lift's length and the window to serve it in. The server clamps them all.
function M.setCheckpointSkip(enabled, warnings, ptype, penaltySec, liftSec, liftWindow,
                             pitServe, pitLaps, liftUnserved)
  local cs = session.cpSkip
  local payload = {
    enabled    = enabled == true,
    warnings   = math.floor(tonumber(warnings) or cs.warnings),
    type       = (ptype == 'lift' or ptype == 'liftAndTime') and ptype or 'time',
    penaltySec = tonumber(penaltySec) or cs.penaltySec,
    liftSec    = tonumber(liftSec) or cs.liftSec,
    liftWindow = math.floor(tonumber(liftWindow) or cs.liftWindow),
    -- Left out when the panel sends none: the server keeps its own.
    pitServe   = (pitServe == 'off' or pitServe == 'optional' or pitServe == 'required')
                 and pitServe or nil,
    pitLaps    = tonumber(pitLaps) and math.floor(tonumber(pitLaps)) or nil,
    liftUnserved = (liftUnserved == 'time' or liftUnserved == 'black') and liftUnserved or nil,
  }
  if inMultiplayer() then
    TriggerServerEvent('RM_SetCheckpointSkip', jsonEncode(payload))
  else
    cs.enabled, cs.warnings, cs.type = payload.enabled, payload.warnings, payload.type
    cs.penaltySec, cs.liftSec, cs.liftWindow = payload.penaltySec, payload.liftSec, payload.liftWindow
    cs.pitMode = payload.pitServe or cs.pitMode
    cs.pitLaps = payload.pitLaps or cs.pitLaps
    cs.liftUnserved = payload.liftUnserved or cs.liftUnserved
    pushRouteState()
  end
end

-- The pace lap: the race is started with Start Race, released under yellow.
function M.setPaceLap(enabled)
  enabled = enabled and true or false
  if inMultiplayer() then
    TriggerServerEvent('RM_SetPaceLap', jsonEncode({ enabled = enabled }))
  else
    session.paceLap = enabled
    pushRouteState()
  end
end

-- The joker lap requirement for the next race.
function M.setJokerEnabled(enabled)
  enabled = enabled and true or false
  if inMultiplayer() then
    TriggerServerEvent('RM_SetJokerEnabled', jsonEncode({ enabled = enabled }))
  else
    session.jokerEnabled = enabled
    pushRouteState()
  end
end

-- What a second joker run costs: 'time' (`seconds` each, 0 = none) or 'dsq'.
function M.setJokerExtra(mode, seconds)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetJokerExtra', jsonEncode({
      mode = (mode == 'time' or mode == 'dsq') and mode or nil, seconds = tonumber(seconds),
    }))
  end
end

-- The joker open on racing lap 1 too.
function M.setJokerLap1(enabled)
  enabled = enabled == true or enabled == 'true'
  if inMultiplayer() then
    TriggerServerEvent('RM_SetJokerLap1', jsonEncode({ enabled = enabled }))
  else
    session.jokerLap1 = enabled
    pushRouteState()
  end
end

-- A free start: no freeze through the countdown.
function M.setFreeStart(enabled)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetFreeStart', jsonEncode({ enabled = enabled == true or enabled == 'true' }))
  end
end

-- What a jump start costs: 'time' (`seconds`, 0 = none) or 'joker' (owed twice).
function M.setJumpStart(mode, seconds)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetJumpStart', jsonEncode({
      mode = (mode == 'time' or mode == 'joker') and mode or nil, seconds = tonumber(seconds),
    }))
  end
end

-- The reset penalty, any of: on, seconds, serve ('required' | 'optional' |
-- 'off'), laps to serve in, the tail under caution, seconds before a call.
-- nil leaves that one as it is.
function M.setResetPenalty(enabled, seconds, serve, laps, tail, before)
  if not inMultiplayer() then return end
  local function flag(v)
    if v == true or v == 'true' then return true end
    if v == false or v == 'false' then return false end
    return nil
  end
  TriggerServerEvent('RM_SetResetPenalty', jsonEncode({
    enabled = flag(enabled), seconds = tonumber(seconds),
    serve = (serve == 'required' or serve == 'optional' or serve == 'off') and serve or nil,
    laps = tonumber(laps), tail = flag(tail), before = tonumber(before),
  }))
end

-- Track limits, any of: on, warnings, the percent of the speed kept that makes
-- it count. The penalty is the checkpoint skips' own.
function M.setTrackLimits(enabled, warnings, keep)
  if not inMultiplayer() then return end
  local on
  if enabled == true or enabled == 'true' then on = true
  elseif enabled == false or enabled == 'false' then on = false end
  TriggerServerEvent('RM_SetTrackLimits', jsonEncode({
    enabled = on, warnings = tonumber(warnings), keep = tonumber(keep),
  }))
end

-- --- Settings relayed to the server ------------------------------------------
function M.setNametags(enabled)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetNametags',
      jsonEncode({ enabled = enabled and true or false }))
  end
end

-- Start from the pit stalls, for qualifying ('quali') or the race ('race').
-- The server's switch: it grids the field and decides whether the stalls can
-- take it (race.pitGridProblem).
-- `enabled` nil leaves the switch as it is; `order` is 'grid' (stall 1 is
-- pole) or 'assigned' (each car in its own stall), nil to leave it.
function M.setPitStart(kind, enabled, order)
  if kind ~= 'quali' and kind ~= 'race' then return end
  local payload = { session = kind }
  if enabled ~= nil then payload.enabled = enabled and true or false end
  if order == 'grid' or order == 'assigned' then payload.order = order end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetPitStart', jsonEncode(payload))
  end
end

-- Mandatory pit stops: how many a race requires (0 = off), and what a
-- finisher short of them gets, 'dsq' or 'time' (`seconds` per missing stop).
-- The server's rule: it counts the stops and rules at the flag. `wrongStall`:
-- seconds a stop in another driver's assigned stall adds (0 = off). `repair`,
-- `fuel`, `fuelTank`, `tires` (a tire), `tireSet` (a whole set): the pit
-- services' seconds. `allow`: { fuel, tires, repair } a driver may pit for;
-- `change`: 'set', 'pair' or 'single', how finely tires may be changed.
-- `fuelLimit`: the most fuel a stop fills a car to, in liters (0: full).
function M.setPitStopRule(required, missed, seconds, wrongStall, repair, fuel, fuelTank, tires, tireSet, allow,
    change, fuelLimit)
  local a = type(allow) == 'table' and allow or nil
  if inMultiplayer() then
    TriggerServerEvent('RM_SetPitStopRule', jsonEncode({
      required = tonumber(required), seconds = tonumber(seconds),
      missed = (missed == 'time' or missed == 'dsq') and missed or nil,
      wrongStall = tonumber(wrongStall),
      repair = tonumber(repair), fuel = tonumber(fuel), fuelTank = tonumber(fuelTank),
      fuelLimit = tonumber(fuelLimit),
      tires = tonumber(tires), tireSet = tonumber(tireSet),
      allowFuel = a and a.fuel == true, allowTires = a and a.tires == true, allowRepair = a and a.repair == true,
      tireChange = (change == 'set' or change == 'pair' or change == 'single') and change or nil,
      lockPlan = a and a.lock == true,
    }))
  end
end

-- Tires and brake cooling, any of them: a key left out stays as it is. Wear: on,
-- rate (100 normal), grip (a worn tire's, %), flat (worn to 0% goes flat).
-- Warm-up: warmup, warmRate, coldGrip. resetFresh: a reset in a session fits
-- fresh tires. brakeHeat, heatWear, overheat with hotGrip: see the server's
-- CFG. brakeCooling: drivers set their own. optOut: drivers may switch all of
-- it off for their own car between events.
function M.setTireWear(t)
  if not inMultiplayer() or type(t) ~= 'table' then return end
  local out = {}
  for _, k in ipairs({ 'on', 'flat', 'warmup', 'resetFresh', 'brakeHeat', 'heatWear', 'overheat', 'brakeCooling',
      'optOut' }) do
    if t[k] ~= nil then out[k] = t[k] == true end
  end
  for _, k in ipairs({ 'rate', 'grip', 'warmRate', 'coldGrip', 'hotGrip' }) do out[k] = tonumber(t[k]) end
  TriggerServerEvent('RM_SetTireWear', jsonEncode(out))
end

-- `invisible` nil leaves that switch as it is.
function M.setGhostQuali(enabled, invisible)
  enabled = enabled and true or false
  if invisible ~= nil then invisible = invisible == true end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetGhostQuali', jsonEncode({ enabled = enabled, invisible = invisible }))
  else
    keepGhostQuali(enabled)
    if invisible ~= nil then ghost.rules.qualiInvisible = invisible end
    pushRouteState()
  end
end

-- How alike a wreck looks on every PC: 'auto', 'smooth' or 'matching' (server only).
function M.setCrashDamage(mode)
  if inMultiplayer() then TriggerServerEvent('RM_SetCrashDamage', jsonEncode({ mode = tostring(mode) })) end
end

-- BeamNG's drafting (core_interAero), on or off for every driver.
function M.setDrafting(enabled)
  enabled = enabled == true
  if inMultiplayer() then
    TriggerServerEvent('RM_SetDrafting', jsonEncode({ enabled = enabled }))
  else
    draftSync(enabled)
  end
end

-- Race length. `mode` is sent explicitly: endurance sets both numbers, so the
-- numbers alone cannot say which mode it is.
function M.setRaceLimits(laps, seconds, mode)
  laps    = math.max(math.floor(tonumber(laps) or 0), 0)
  seconds = math.max(math.floor(tonumber(seconds) or 0), 0)
  mode    = tostring(mode or '')
  if mode ~= 'laps' and mode ~= 'timed' and mode ~= 'endurance' then mode = 'laps' end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetRaceLimits',
      jsonEncode({ laps = laps, seconds = seconds, mode = mode }))
  end
end

-- The finish countdown: `after` cars home start it, `seconds` long (0 is off).
function M.setFinishRule(after, seconds)
  after   = math.max(math.floor(tonumber(after) or 1), 1)
  seconds = math.max(math.floor(tonumber(seconds) or 0), 0)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetFinishRule', jsonEncode({ after = after, seconds = seconds }))
  end
end

function M.setQualiLimits(laps, seconds)
  laps    = math.max(math.floor(tonumber(laps) or 0), 0)
  seconds = math.max(math.floor(tonumber(seconds) or 0), 0)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetQualiLimits', jsonEncode({ laps = laps, seconds = seconds }))
  end
end

-- Saved rulesets: op is save, load, delete or defaults. The server owns the
-- names and every refusal.
function M.rulesetAction(op, name)
  if inMultiplayer() then
    TriggerServerEvent('RM_Rules', jsonEncode({ op = tostring(op or ''), name = tostring(name or '') }))
  end
end

-- Event loops (server/RaceManager/loop.lua): { op, ... } as JSON from the panel.
-- The server checks every field.
function M.loopOp(json)
  if type(json) ~= 'string' or json == '' or #json > 20000 or not inMultiplayer() then return end
  TriggerServerEvent('RM_Loop', json)
end

-- --- Starting grid ---------------------------------------------------------
-- How the server fills the grid.
function M.setGridMode(mode)
  mode = tostring(mode or 'quali')
  -- Every mode the server accepts must be listed here, or it normalizes to quali.
  if mode ~= 'random' and mode ~= 'custom' and mode ~= 'reverse'
     and mode ~= 'heats' and mode ~= 'points' and mode ~= 'pointsrev' then
    mode = 'quali'
  end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetGridMode', jsonEncode({ mode = mode }))
  end
end

-- Custom grid: put one driver on one slot (the rest shuffle around them).
function M.setDriverGridSlot(pid, slot)
  -- Player ids are zero-based; slots are 1-based (1 is pole).
  pid  = tonumber(pid)
  slot = tonumber(slot)
  if not pid or not slot then
    log('W', 'raceManager', 'setDriverGridSlot: missing driver id or slot')
    return
  end
  pid, slot = math.floor(pid), math.floor(slot)
  if pid < 0 or slot < 1 then
    log('W', 'raceManager', string.format(
      'setDriverGridSlot: invalid driver id %d or slot %d', pid, slot))
    return
  end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetDriverGrid', jsonEncode({ pid = pid, slot = slot }))
  end
end

function M.startCountdown()
  if inMultiplayer() then TriggerServerEvent('RM_StartCountdown', '') end
end

-- Start behind the pace car (instead of a countdown); refused unless armed.
function M.startRace()
  if inMultiplayer() then TriggerServerEvent('RM_StartRace', '') end
end

-- Full-course yellow and restart; the server polices both.
function M.caution()
  if inMultiplayer() then TriggerServerEvent('RM_Caution', '') end
end

function M.restart()
  if inMultiplayer() then TriggerServerEvent('RM_Restart', '') end
end

-- Wave a called restart off; the race stays neutralised.
function M.cancelRestart()
  if inMultiplayer() then TriggerServerEvent('RM_CancelRestart', '') end
end

-- The free pass rule: whether the first car a lap down takes its lap back.
function M.setLuckyDog(enabled)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetLuckyDog', jsonEncode({ enabled = enabled == true }))
  end
end

-- Blue flags on or off, for the whole field.
function M.setBlueFlags(enabled)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetBlueFlags', jsonEncode({ enabled = enabled == true }))
  end
end

-- The laps back rule: whether every lapped car takes all its laps back under a
-- caution.
function M.setLapsBack(enabled)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetLapsBack', jsonEncode({ enabled = enabled == true }))
  end
end

-- How the next caution freezes the order: 'line' or 'call'.
function M.setCautionMode(mode)
  if mode ~= 'line' and mode ~= 'call' then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetCautionMode', jsonEncode({ mode = mode }))
  end
end

-- The caution speed, in the admin's own units ('mph' or 'kmh').
function M.setCautionSpeed(speed, unit)
  speed = tonumber(speed)
  if not speed or (unit ~= 'mph' and unit ~= 'kmh') then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetCautionSpeed', jsonEncode({ speed = speed, unit = unit }))
  end
end

-- Warn a car over the caution speed, or not.
function M.setCautionSpeedWarn(on)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetCautionSpeed', jsonEncode({ warn = on == true }))
  end
end

-- Hold a car at the caution speed with its speed limiter, or only warn it.
function M.setCautionSpeedLimiter(on)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetCautionSpeed', jsonEncode({ limiter = on == true }))
  end
end

-- The safety car: only the leader held at first, the rest once caught up.
function M.setCautionSpeedLeader(on)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetCautionSpeed', jsonEncode({ leader = on == true }))
  end
end

-- Who a caution holds to the speed: 'field' (every car once its place locks),
-- 'pack' (the safety car: the leader, then each car as it catches up) or
-- 'leader' (the leader alone: the rest close up freely).
function M.setCautionHold(mode)
  if mode ~= 'field' and mode ~= 'pack' and mode ~= 'leader' then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetCautionSpeed', jsonEncode({ leader = mode ~= 'field', only = mode == 'leader' }))
  end
end

-- The safety car's catch distance: metres behind the car ahead that count as
-- caught up.
function M.setCautionCatchGap(metres)
  metres = tonumber(metres)
  if not metres then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetCautionSpeed', jsonEncode({ gap = metres }))
  end
end

-- The pit lane speed, in the admin's own units ('mph' or 'kmh').
function M.setPitSpeed(speed, unit)
  speed = tonumber(speed)
  if not speed or (unit ~= 'mph' and unit ~= 'kmh') then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetPitSpeed', jsonEncode({ speed = speed, unit = unit }))
  end
end

-- The pit lane speed on (held by the limiter) or off (no pit lane speed).
function M.setPitSpeedLimiter(on)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetPitSpeed', jsonEncode({ limiter = on == true }))
  end
end

-- With no pit entry and exit: the pit lane is within `metres` of a stall.
function M.setPitLaneRadius(metres)
  metres = tonumber(metres)
  if not metres then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetPitSpeed', jsonEncode({ radius = metres }))
  end
end

-- No finish under caution: caution laps in the last `laps` do not count (0 off).
function M.setCautionLastLaps(laps)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetCautionLastLaps', jsonEncode({ laps = tonumber(laps) or 0 }))
  end
end

-- Green-white-checkered: restarts a race that would end under caution gets (0 off).
function M.setGwcAttempts(attempts)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetGwcAttempts', jsonEncode({ attempts = tonumber(attempts) or 0 }))
  end
end

-- Race control: add (+) or take off (-) laps from the race under way.
function M.adjustLaps(laps)
  if inMultiplayer() then
    TriggerServerEvent('RM_AdjustLaps', jsonEncode({ laps = tonumber(laps) or 0 }))
  end
end

-- The heat program: count, transfer, and the heat distance.
function M.setHeats(count, transfer, laps)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetHeats', jsonEncode({
      count    = math.max(0, math.floor(tonumber(count) or 0)),
      transfer = math.max(0, math.floor(tonumber(transfer) or 0)),
      -- 0 is the race distance; nil leaves the server's value alone.
      laps     = laps ~= nil and math.max(0, math.floor(tonumber(laps) or 0)) or nil,
    }))
  end
end

function M.drawHeats()
  if inMultiplayer() then TriggerServerEvent('RM_DrawHeats', '') end
end

-- What the next draw is seeded on: 'quali', 'random' or 'points'.
function M.setHeatDraw(mode)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetHeatDraw', jsonEncode({ mode = tostring(mode or '') }))
  end
end

function M.setHeatCurrent(heat)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetHeatCurrent',
      jsonEncode({ heat = math.max(0, math.floor(tonumber(heat) or 0)) }))
  end
end

function M.endRace()
  if inMultiplayer() then TriggerServerEvent('RM_EndRace', '') end
end

function M.resetLeaderboard()
  if inMultiplayer() then TriggerServerEvent('RM_ResetLeaderboard', '') end
end

-- Stop the race and run it again from the same grid, qualifying kept.
function M.restartFromGrid()
  if inMultiplayer() then TriggerServerEvent('RM_RestartFromGrid', '') end
end

-- Delete the server's saved result files.
function M.clearResults()
  if inMultiplayer() then TriggerServerEvent('RM_ClearResults', '') end
end

-- Save results: where a closing session's results go, 'server' (the server's
-- results folder) or 'admins' (a copy on each logged-in admin's PC), and 'laps',
-- whether a race's have every lap. The server checks the tier; its answer comes
-- back as resultsSave on RM_Update.
function M.setResultsSave(which, on)
  if (which ~= 'server' and which ~= 'admins' and which ~= 'laps') or type(on) ~= 'boolean' then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetResultsSave', jsonEncode({ [which] = on }))
  end
end

-- Online features: whether the server goes online by itself (update checks,
-- Update and restart, Discord posts). The server checks the tier, saves it to
-- config.json and answers with onlineFeatures on RM_Update.
function M.setOnlineFeatures(on)
  if type(on) ~= 'boolean' then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_SetOnlineFeatures', jsonEncode({ on = on }))
  end
end

-- ---------------------------------------------------------------------------
-- Cup / series points (called by the UI app) -- all go to the server
-- ---------------------------------------------------------------------------
-- Thin relays: the cup lives on the server.
function M.cupRequestState()
  if inMultiplayer() then TriggerServerEvent('RM_CupRequestState', '') end
end

function M.cupSetEnabled(enabled)
  if inMultiplayer() then
    TriggerServerEvent('RM_CupSetEnabled',
      jsonEncode({ enabled = enabled and true or false }))
  end
end

function M.cupStart(name)
  if not inMultiplayer() then
    editorMsg('Cup points need a BeamMP server')
    return
  end
  TriggerServerEvent('RM_CupStart', jsonEncode({ name = tostring(name or '') }))
end

function M.cupReset()
  if inMultiplayer() then TriggerServerEvent('RM_CupReset', '') end
end

-- `target`: 'race' (default) or 'derby' table.
function M.cupSetPreset(preset, target)
  if inMultiplayer() then
    TriggerServerEvent('RM_CupSetPreset', jsonEncode({
      preset = tostring(preset or ''),
      target = (tostring(target or 'race') == 'derby') and 'derby' or 'race',
    }))
  end
end

-- Named scoring systems, kept in cup.json; End Cup does not clear them.
function M.cupSavePreset(name)
  if inMultiplayer() then
    TriggerServerEvent('RM_CupSavePreset', jsonEncode({ name = tostring(name or '') }))
  end
end

function M.cupDeletePreset(key)
  if inMultiplayer() then
    TriggerServerEvent('RM_CupDeletePreset', jsonEncode({ preset = tostring(key or '') }))
  end
end

-- "30,27,25,..." from the app to an array. Shape only: the server clamps.
local function cupParsePoints(csv)
  local out = {}
  for field in tostring(csv or ''):gmatch('[^,]+') do
    local n = tonumber(field)
    out[#out + 1] = n and math.floor(n) or 0
  end
  return out
end

-- Each sends ONE part of the rules; the server replaces only that part.
function M.cupSetRacePoints(csv)
  if inMultiplayer() then
    TriggerServerEvent('RM_CupSetScoring', jsonEncode({ race = cupParsePoints(csv) }))
  end
end

-- Empty switches derby scoring off, as for qualifying.
function M.cupSetDerbyPoints(csv)
  if inMultiplayer() then
    TriggerServerEvent('RM_CupSetScoring', jsonEncode({ derby = cupParsePoints(csv) }))
  end
end

-- Empty switches drag scoring off completely, bonuses included.
function M.cupSetDragPoints(csv)
  if inMultiplayer() then
    TriggerServerEvent('RM_CupSetScoring', jsonEncode({ drag = cupParsePoints(csv) }))
  end
end

-- Empty switches qualifying points off: an empty table is "does not score".
function M.cupSetQualiPoints(csv)
  if inMultiplayer() then
    TriggerServerEvent('RM_CupSetScoring', jsonEncode({ quali = cupParsePoints(csv) }))
  end
end

function M.cupSetBonus(key, value)
  key = tostring(key or '')
  if key == '' then return end
  local n = math.floor(tonumber(value) or 0)
  if n < 0 then n = 0 end
  if inMultiplayer() then
    TriggerServerEvent('RM_CupSetScoring', jsonEncode({ bonus = { [key] = n } }))
  end
end

-- What a DNF is worth: 'none', 'classified' (final order) or 'held' (the place
-- it was running when it stopped).
function M.cupSetDnfScoring(mode)
  mode = tostring(mode or 'none')
  if mode ~= 'none' and mode ~= 'classified' and mode ~= 'held' then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_CupSetScoring', jsonEncode({ dnfScoring = mode }))
  end
end

function M.cupSetFastestLapRule(required)
  if inMultiplayer() then
    TriggerServerEvent('RM_CupSetScoring',
      jsonEncode({ fastestLapRequiresFinish = required and true or false }))
  end
end

-- --- Driver identity (admin-controlled) ------------------------------------
-- Add a not-yet-connected driver to the roster.
function M.rosterAdd(name)
  name = tostring(name or '')
  if name == '' then return end
  if not inMultiplayer() then
    editorMsg('The roster needs a BeamMP server')
    return
  end
  TriggerServerEvent('RM_RosterAdd', jsonEncode({ name = name }))
end

function M.cupBindDriver(targetPid, entryId)
  targetPid = tonumber(targetPid)
  if not targetPid or targetPid < 0 then return end
  if not inMultiplayer() then
    editorMsg('Driver assignment needs a BeamMP server')
    return
  end
  TriggerServerEvent('RM_CupBindDriver', jsonEncode({
    pid     = math.floor(targetPid),
    entryId = math.floor(tonumber(entryId) or 0),
  }))
end

function M.cupForgetDriver(entryId)
  entryId = tonumber(entryId)
  if not entryId then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_CupForgetDriver', jsonEncode({ entryId = math.floor(entryId) }))
  end
end

-- --- Manual adjustments ----------------------------------------------------
-- Correcting a cup by hand, keyed on the CUP ENTRY so it lands on the driver,
-- not on whoever holds that connection now.
function M.cupAdjust(entryId, delta, reason)
  entryId = tonumber(entryId)
  delta   = tonumber(delta)
  if not entryId or not delta or delta == 0 then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_CupAdjust', jsonEncode({
      entryId = math.floor(entryId),
      delta   = math.floor(delta),
      reason  = tostring(reason or ''),
    }))
  end
end

function M.cupRemoveAdjust(entryId, index)
  entryId = tonumber(entryId)
  index   = tonumber(index)
  if not entryId or not index then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_CupRemoveAdjust', jsonEncode({
      entryId = math.floor(entryId), index = math.floor(index),
    }))
  end
end

-- Drop a whole round from a driver (the server's honest fix for a mis-scored
-- race). No panel control calls this yet: console only.
function M.cupDropRound(entryId, round)
  entryId = tonumber(entryId)
  round   = tonumber(round)
  if not entryId or not round then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_CupDropRound', jsonEncode({
      entryId = math.floor(entryId), round = math.floor(round),
    }))
  end
end

function M.requestState()
  pushRouteState()
  if inMultiplayer() then
    -- haveTrack: the server keeps the track to itself, or a UI reload would swap
    -- a practice or private editor track for the public one.
    TriggerServerEvent('RM_RequestState',
      #track.route > 0 and jsonEncode({ haveTrack = true }) or '')
    TriggerServerEvent('RM_RequestLayouts', '')
    TriggerServerEvent('RM_CupRequestState', '')
  else
    -- Offline: push a state so the UI renders, and grant local admin so the
    -- editor works. The flag itself, or the next route push takes it away.
    session.isAdmin = true
    guihooks.trigger('RaceManagerUpdate', { phase = 'waiting', raceTime = 0, totalLaps = session.totalLaps, drivers = {} })
    guihooks.trigger('RaceManagerAuth', { success = true, offline = true })
    log('W', 'raceManager', 'Racing is multiplayer-only; the checkpoint editor works offline')
  end
end

-- ---------------------------------------------------------------------------
-- The drivers (called by the UI app)
-- ---------------------------------------------------------------------------
-- Retire: a classified DNF, not a disappearance.
function M.retire()
  if inMultiplayer() then TriggerServerEvent('RM_Retire', '') end
end

function M.setSpectating(on)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetSpectating', jsonEncode({ spectating = on == true }))
  end
end

-- Ready for the grid. Refused with no car to place.
function M.setReady(on)
  if not inMultiplayer() then return end
  if on ~= false and not ownVehicle() then
    pushNotice('grid', 'Get in a car first', { sub = 'Then press Ready' })
    return
  end
  TriggerServerEvent('RM_SetReady', jsonEncode({ ready = on ~= false }))
end

-- Admin: ready somebody else (their panel is closed or broken), or everyone.
function M.readyDriver(pid)
  pid = tonumber(pid)
  if pid and inMultiplayer() then
    TriggerServerEvent('RM_SetReady', jsonEncode({ ready = true, pid = pid }))
  end
end

function M.readyAll()
  if inMultiplayer() then TriggerServerEvent('RM_ReadyAll', '') end
end

-- Race control on one driver: 'black' (seconds, or nil for the rule's),
-- 'clear', 'dq', 'putin' (into the session under way) or 'reinstate' (after the
-- race), with an optional reason and the driver's report it settles. The server
-- checks it all.
function M.steward(pid, action, seconds, reason, report)
  pid = tonumber(pid)
  if not pid or not inMultiplayer() then return end
  if action ~= 'black' and action ~= 'clear' and action ~= 'dq' and action ~= 'putin'
    and action ~= 'reinstate' then return end
  TriggerServerEvent('RM_Steward', jsonEncode({
    pid = pid, action = action, seconds = tonumber(seconds),
    reason = type(reason) == 'string' and reason:sub(1, 60) or nil, report = tonumber(report),
  }))
end

-- Race control's lap on one driver: +n gives laps (a lap back), -n takes them.
-- The server rules on it and answers a refusal in chat.
function M.stewardLap(pid, laps, reason, report)
  pid, laps = tonumber(pid), tonumber(laps)
  if not pid or not laps or laps ~= laps or laps == 0 or not inMultiplayer() then return end
  TriggerServerEvent('RM_Steward', jsonEncode({
    pid = pid, action = 'lap', laps = math.floor(laps + 0.5),
    reason = type(reason) == 'string' and reason:sub(1, 60) or nil, report = tonumber(report),
  }))
end

-- Race control's time penalty on one driver: +s adds seconds to their race
-- time, -s takes them off (never below none).
function M.stewardTime(pid, seconds, reason, report)
  pid, seconds = tonumber(pid), tonumber(seconds)
  if not pid or not seconds or seconds ~= seconds or seconds == 0 or not inMultiplayer() then return end
  TriggerServerEvent('RM_Steward', jsonEncode({
    pid = pid, action = 'time', seconds = seconds,
    reason = type(reason) == 'string' and reason:sub(1, 60) or nil, report = tonumber(report),
  }))
end

-- Race control places one driver at P`pos` of the frozen order, under a
-- caution, within their own lap.
function M.stewardPlace(pid, pos, reason)
  pid, pos = tonumber(pid), tonumber(pos)
  if not pid or not pos or pos ~= pos or pos < 1 or not inMultiplayer() then return end
  TriggerServerEvent('RM_Steward', jsonEncode({
    pid = pid, action = 'place', pos = math.floor(pos + 0.5),
    reason = type(reason) == 'string' and reason:sub(1, 60) or nil,
  }))
end

-- The black flag rule: the stop's seconds and the laps to serve it in.
function M.setBlackFlag(seconds, laps)
  local bf = session.bf
  local payload = {
    seconds = math.floor(tonumber(seconds) or bf.seconds),
    laps    = math.floor(tonumber(laps) or bf.laps),
  }
  if inMultiplayer() then
    TriggerServerEvent('RM_SetBlackFlag', jsonEncode(payload))
  else
    bf.seconds = math.min(math.max(payload.seconds, 0), 120)
    bf.laps    = math.min(math.max(payload.laps, 1), 20)
    pushRouteState()
  end
end

-- Join: the grid formed without us (no car then), and we are in one now. The
-- back of the grid, placed at once. Refused here with no car, as Ready is.
function M.joinField()
  if not inMultiplayer() then return end
  if not ownVehicle() then
    pushNotice('grid', 'Get in a car first', { sub = 'Then press Join' })
    return
  end
  TriggerServerEvent('RM_JoinField', '')
end

-- Admin: place a driver the grid left off (they have a car now).
function M.placeDriver(pid)
  pid = tonumber(pid)
  if pid and inMultiplayer() then
    TriggerServerEvent('RM_JoinField', jsonEncode({ pid = pid }))
  end
end

-- Admin: put a driver in the field with or without a car (until they leave),
-- or take that back.
function M.addDriver(pid, on)
  pid = tonumber(pid)
  if pid and inMultiplayer() then
    TriggerServerEvent('RM_SetAdminEntry', jsonEncode({ pid = pid, on = on ~= false }))
  end
end

function M.setReadyCheck(on)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetReadyCheck', jsonEncode({ on = on == true }))
  end
end

function M.setFlag(f)
  f = tostring(f or '')
  if f ~= 'green' and f ~= 'yellow' and f ~= 'red' then return end
  if inMultiplayer() then TriggerServerEvent('RM_SetFlag', jsonEncode({ flag = f })) end
end

return D
