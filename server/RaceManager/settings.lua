-- PhoenixRM: EVERY SETTING, ONCE: its key, what it may be, and what it ships as.
--
-- main.lua builds CFG from this and starts `race` on it; config.lua reads and
-- writes config.json with it. rules.lua keeps RULES over a restart and in rulesets. A new
-- setting is one line here; a race rule also goes in console.lua's SETTINGS
-- (tests/console_test.lua fails without it) and in docs/REFERENCE.md.
--
-- A plain table, and nothing global: "settings" sorts after "main", so BeamMP
-- runs this file on its own after main.lua has read it.
--
-- { key, kind, lo, hi, default = value }
--   kind    'bool', 'int' (whole), 'half' (half seconds), 'num' (as typed), a
--           table of the words it may be, or 'own': config.lua checks it itself
--   lo, hi  out of range in config.json is refused, not clamped. A name is a
--           key of FIXED
--   panel   set in the panel only: not read from config.json, nor written to it

local M = {}

-- Not in config.json: plugin behavior, and ceilings that keep a typo from
-- becoming a hang.
M.FIXED = {
  tickMs          = 100,     -- server clock resolution
  pushEveryTicks  = 3,       -- broadcasts are one in this many ticks
  maxTotalLaps    = 500,
  maxResetLimit   = 99,
  maxHeats        = 12,
  maxQualiLaps    = 99,
  maxQualiTime    = 7200,    -- seconds (2 h)
  maxRaceTime     = 21600,   -- seconds (6 h), so an endurance race is expressible
  unlimitedResets = -1,      -- the sentinel, not a preference: do not change
}

-- ---------------------------------------------------------------------------
-- The server's own settings: in config.json, and in no ruleset
-- ---------------------------------------------------------------------------
M.SERVER = {
  -- The admin password, persisted so a change survives a restart. The FULL
  -- tier: an upgraded server's adminPassword keeps every right it had.
  { 'adminPassword', 'own', default = 'phoenix' },
  -- The race director's password: everything except changing passwords,
  -- clearing results and deleting a layout (see requireAdmin). EMPTY MEANS OFF,
  -- as shipped, and an empty password never matches.
  { 'moderatorPassword', 'own', default = '' },
  -- Signed in on join with no password: BeamMP account names or account ids
  -- (auth.accountRole). Guests never match. Re-read from disk on every join.
  { 'admins', 'own', default = {} },
  { 'moderators', 'own', default = {} },

  -- Display names on BeamMP nametags too (RM_onSetNametags).
  { 'nametags', 'bool', default = false },
  { 'countdownFrom', 'num', 1, 60, default = 3 },   -- 3, 2, 1, GO!
  { 'endDelay', 'num', 0, 120, default = 5 },       -- seconds the results are held after the last car home
  -- A lap time this many seconds quicker than the server measured line to line
  -- sets nothing (race.lapTooQuick). 0 is off.
  { 'lapTimeSlack', 'num', 0, 60, default = 5 },

  -- THE GREEN after a pace lap. paceGreenAt is the fallback point (meters before
  -- the line, as the leader ARRIVES) on a track the server holds no route for.
  { 'paceGreenAt', 'num', 1, 100, default = 10.0 },
  -- With a route: GET READY within paceReadyAt of the line on the final sector,
  -- the green at a random point between paceGreenNear and paceGreenFar, drawn
  -- per pace lap and restart so the field cannot learn it.
  { 'paceReadyAt', 'num', 1, 2000, default = 50.0 },
  { 'paceGreenNear', 'num', 0.5, 1000, default = 5.0 },
  { 'paceGreenFar', 'num', 0.5, 1000, default = 15.0 },
  -- How far the leader must first get AWAY from the line: the field starts the
  -- pace lap standing on it.
  { 'paceArmAt', 'num', 20, 1000, default = 50.0 },

  -- Furthest ahead (gates) a crossing still counts as a checkpoint skip; further
  -- is ignored, as it always was.
  { 'checkpointSkipMaxGates', 'int', 1, 5, default = 2 },

  -- THE BLUE FLAG: shown within blueFlagWithin seconds, cleared past
  -- blueFlagClear. Two numbers, so a car hovering at one threshold does not make
  -- the flag strobe. blueFlagRearm: seconds a car's flag stays down once it
  -- cleared, so two cars side by side do not light it again with every swap of
  -- the order.
  { 'blueFlagWithin', 'num', 0.2, 60, default = 2.0 },
  { 'blueFlagClear', 'num', 0.2, 120, default = 4.0 },
  { 'blueFlagRearm', 'num', 0, 120, default = 8 },

  { 'finalLapGrace', 'num', 10, 3600, default = 180 }, -- seconds a final lap may take before it is closed

  -- Reset ghosting.
  { 'ghostOnReset', 'bool', default = true },
  { 'ghostMinSeconds', 'num', 0, 120, default = 5.0 },
  { 'ghostMaxSeconds', 'num', 0, 300, default = 15.0 },

  -- The standing-start hold.
  { 'holdTolerance', 'num', 0.1, 10, default = 0.5 },    -- meters a held car may drift off its slot
  { 'holdCorrectEvery', 'num', 0.05, 5, default = 0.5 }, -- seconds between corrections for one driver

  -- WHERE RESULTS GO as a race, derby or drag tournament closes: a file in the
  -- server's results folder, and a copy to the PC of every admin logged in. Both
  -- OFF as shipped, so an admin chooses (the Admin panel's Save results row).
  -- Discord is its own setting, in Data/discord.json.
  { 'saveResultsOnServer', 'bool', default = false },
  { 'copyResultsToAdmins', 'bool', default = false },
  -- Every lap and a lap chart, at the end of each race's results file (laps.lua).
  { 'lapsInResults', 'bool', default = true },

  -- Map switching and voting. See maps.lua.
  { 'mapRestart', { auto = true, watch = true, relaunch = true, exit = true, manual = true }, default = 'auto' },
  { 'mapRestartGrace', 'num', 10, 3600, default = 90 }, -- seconds to wait for an outside restart (watch)
  { 'mapVoting', 'bool', default = true },              -- drivers may call a map vote; admins always can
  { 'mapVotePercent', 'num', 1, 100, default = 60 },    -- share of everyone connected who must vote yes

  -- THE SERVER GOES ONLINE BY ITSELF only with this on: update checks, Update
  -- and restart, Discord posts. Off as shipped: a game host cut a server off the
  -- internet after its startup update check, BeamMP's player login included, and
  -- nothing tells such a host apart. The Admin panel's Online features row sets
  -- it too (admin tier, asks first, saved here): RM_onSetOnlineFeatures.
  { 'onlineFeatures', 'bool', default = false },
  -- Updates from GitHub. See update.lua. false never contacts GitHub at all.
  { 'updateCheck', 'bool', default = true },
  { 'updateRepo', 'own', default = 'Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP' },  -- owner/name
}

-- ---------------------------------------------------------------------------
-- The race rules: in config.json (what a server starts on), kept over a restart
-- in Data/rules.json, and held by every ruleset
-- ---------------------------------------------------------------------------
M.RULES = {
  -- 'laps' a fixed distance, 'timed' a clock plus one lap, 'endurance' whichever
  -- comes first.
  { 'raceMode', { laps = true, timed = true, endurance = true }, default = 'laps', panel = true },
  { 'totalLaps', 'int', 1, 'maxTotalLaps', default = 5 },
  { 'raceTimeLimit', 'int', 0, 'maxRaceTime', default = 0, panel = true },  -- seconds, 0 = run to a lap count
  -- THE FINISH COUNTDOWN: once finishAfter cars have completed the race, the
  -- race closes finishTimer seconds later. Lapped cars race on until then and
  -- are classified by laps completed. 0 seconds waits for every car.
  { 'finishAfter', 'int', 1, 99, default = 1 },
  { 'finishTimer', 'int', 0, 3600, default = 60 },

  -- Vehicle resets per driver per session: -1 unlimited, 0 none. resetMode is
  -- what a legal one does.
  { 'maxResets', 'int', -1, 'maxResetLimit', default = -1 },
  { 'resetMode', { inplace = true, checkpoint = true }, default = 'inplace' },
  -- A reset during a session puts the tanks back to the car's starting fuel
  -- (BeamNG's own reset does). false: each client puts back the fuel the car
  -- had, so only a pit stop refuels.
  { 'resetRefuel', 'bool', default = true },

  -- CHECKPOINT SKIPS (a track cut). Off as shipped, like every scoring rule: a
  -- cut then leaves the car armed on the gate it missed until it drives back.
  -- On, the car is moved on past the gate it crossed, and the skip costs a
  -- warning, then the penalty: 'time' (seconds on the race time), 'lift' (lift
  -- off the throttle for liftSeconds within liftWindow seconds of green
  -- running, or the time instead) or 'liftAndTime' (both).
  { 'enableCheckpointSkipPenalty', 'bool', default = false },
  { 'checkpointSkipWarningsAllowed', 'int', 0, 99, default = 1 },     -- warnings before penalties; 0 = none
  { 'checkpointSkipPenaltyType', { time = true, lift = true, liftAndTime = true }, default = 'time' },
  { 'checkpointSkipPenaltySeconds', 'half', 0.5, 300, default = 5 },  -- per penalised skip, and per unserved lift
  { 'checkpointSkipLiftSeconds', 'half', 0.5, 30, default = 3 },      -- seconds off the throttle per penalised skip
  { 'checkpointSkipLiftWindow', 'int', 5, 300, default = 30 },        -- seconds of green running to serve a lift
  -- Penalty seconds served in a pit stall: 'off' (they go on the race time),
  -- 'optional' (a stop may clear them) or 'required' (a stop within pitLaps
  -- laps, or disqualified at the flag).
  { 'checkpointSkipPitServe', { off = true, optional = true, required = true }, default = 'off' },
  { 'checkpointSkipPitLaps', 'int', 1, 20, default = 3 },
  -- What a lift not served in its window becomes: 'time' (the seconds above)
  -- or 'black' (a black flag; the seconds where the layout has no stalls).
  { 'checkpointSkipLiftUnserved', { time = true, black = true }, default = 'time' },

  -- TRACK LIMITS: every tire off the paved track with the speed kept. Its own
  -- warnings, then the checkpoint skips' penalty above, with that rule on or off.
  { 'trackLimits', 'bool', default = false },
  { 'trackLimitWarnings', 'int', 0, 99, default = 3 },
  { 'trackLimitKeep', 'int', 0, 100, default = 65 },    -- percent of the speed it left with; 0 = every one. A cut under braking keeps about 70

  -- BLACK FLAGS, raised by race control or an unserved lift: stop in a pit
  -- stall for blackFlagSeconds on top of the usual stop, within blackFlagLaps
  -- laps, or be disqualified. Needs stalls on the loaded layout.
  { 'blackFlagSeconds', 'int', 0, 120, default = 10 },
  { 'blackFlagLaps', 'int', 1, 20, default = 3 },

  -- MANDATORY PIT STOPS in a race: how many (0 = off), at most one per lap,
  -- and what a finisher short of them gets: 'dsq' (disqualified at the flag)
  -- or 'time' (pitStopPenaltySeconds per missing stop). Needs stalls.
  { 'pitStopsRequired', 'int', 0, 10, default = 0 },
  { 'pitStopMissed', { dsq = true, time = true }, default = 'dsq' },
  { 'pitStopPenaltySeconds', 'half', 1, 600, default = 30 },
  -- ASSIGNED PIT STALLS (Teams panel): a driver with a stall of their own who
  -- stops in another driver's is held this many seconds longer, in a race or
  -- qualifying. 0 turns it off. A stall nobody has is free for anyone.
  { 'pitWrongStallSeconds', 'half', 0, 60, default = 5 },

  -- PIT SERVICES: a stop holds for what the driver chose to have done (the
  -- racer app, or a key). Repair is BeamNG's reset, and so is the fix for a
  -- flat, so a stop also pays for what a reset fixes: the repair on a damaged
  -- car, a tire for each flat. pitTireSeconds is per tire changed,
  -- pitTireSetSeconds a whole set at once. Fuel fills every tank and battery:
  -- pitFuelSeconds once any goes in, plus pitFuelTankSeconds for a whole
  -- tank, prorated. 0 is free. pitFuelLimit: the most fuel, in liters, a stop
  -- fills a car to, every fuel tank together (not batteries); a car already
  -- holding more keeps it. 0 is no limit.
  { 'pitRepairSeconds', 'half', 0, 120, default = 5 },
  { 'pitTireSeconds', 'half', 0, 30, default = 1.5 },
  { 'pitFuelSeconds', 'half', 0, 60, default = 2 },
  { 'pitFuelTankSeconds', 'half', 0, 300, default = 15 },
  { 'pitFuelLimit', 'int', 0, 2000, default = 0 },
  { 'pitTireSetSeconds', 'half', 0, 60, default = 6 },
  -- What a driver may pit for. With repairs off nothing resets a car at a
  -- stop, so a flat stays flat. pitTireChange: how finely tires may be
  -- changed with tire wear on, 'set' (all of them), 'pair' (or fronts, rears,
  -- lefts, rights) or 'single' (or one tire).
  { 'pitAllowFuel', 'bool', default = true },
  { 'pitAllowTires', 'bool', default = true },
  { 'pitAllowRepair', 'bool', default = true },
  { 'pitTireChange', { set = true, pair = true, single = true }, default = 'single' },
  -- Race control's strategy: every stop gets every allowed service, all four
  -- tires, and drivers cannot change it.
  { 'pitLockPlan', 'bool', default = false },

  -- TIRE WEAR: every driver's own tires wear as they are worked and lose grip,
  -- in and out of sessions. tireWearRate is how fast (100 normal, 200 twice
  -- as fast), tireWearGrip the grip a worn-out tire keeps (%), tireWearFlat
  -- whether a tire worn to 0% goes flat. TIRE WARM-UP:
  -- tires grip less cold and warm as they are worked; tireWarmupRate how much
  -- heat sliding makes (100 normal), tireColdGrip the grip of a cold tire (%). Fresh tires are cold.
  { 'tireWear', 'bool', default = false },
  { 'tireWearRate', 'int', 10, 1000, default = 100 },
  { 'tireWearGrip', 'int', 50, 99, default = 85 },
  { 'tireWearFlat', 'bool', default = false },
  { 'tireWarmup', 'bool', default = false },
  { 'tireWarmupRate', 'int', 25, 400, default = 100 },
  { 'tireColdGrip', 'int', 50, 99, default = 90 },
  -- A reset during a session or practice fits fresh, cold tires too. Off, wear
  -- and heat stay through it. Outside them a reset always does.
  { 'tireResetFresh', 'bool', default = false },
  -- With warm-up on: hot brakes warm the tires.
  { 'tireBrakeHeat', 'bool', default = false },
  -- With wear and warm-up on: an overheated tire wears faster.
  { 'tireHeatWear', 'bool', default = false },
  -- With warm-up on: a tire above its working heat loses grip, down to
  -- tireHotGrip (%).
  { 'tireOverheat', 'bool', default = false },
  { 'tireHotGrip', 'int', 50, 99, default = 85 },
  -- Drivers may set their own car's front and rear brake cooling.
  { 'brakeCooling', 'bool', default = false },
  -- Drivers may switch every tire feature above off for their own car between
  -- events (no session, no started practice). Every event runs on the above.
  { 'tireOptOut', 'bool', default = false },

  -- THE PACE LAP: released under yellow, green as the leader returns to the line
  -- (paceLapArmed, RM_onStartRace).
  { 'paceLap', 'bool', default = false },
  -- THE FREE PASS ("lucky dog"): the highest-placed lapped car gets its lap back
  -- before the restart. Off by default, like every scoring rule.
  { 'luckyDog', 'bool', default = false },
  -- LAPS BACK: under a caution EVERY lapped car takes all its laps back and
  -- restarts at the tail of the lead lap. Covers the free pass. Off by default.
  { 'lapsBack', 'bool', default = false },
  { 'blueFlags', 'bool', default = true },
  -- HOW A CAUTION FREEZES THE ORDER. 'line': the field races back to the line
  -- and each car locks as it completes the leader's lap. 'call': frozen where
  -- the field is the moment Caution is pressed, for leagues that do not race
  -- back.
  { 'cautionMode', { line = true, call = true }, default = 'line' },
  -- THE CAUTION SPEED: what the pace lap and a caution hold the field to, in
  -- the unit it was set in ('mph' or 'kmh'). Each client shows it in its own
  -- driver's units. cautionSpeedWarn: tell a car over it to slow down.
  -- cautionSpeedLimiter: and hold it there with BeamNG's own speed limiter,
  -- which each client switches on in its own car (the server cannot touch a
  -- car). Only where the warning is on.
  { 'cautionSpeed', 'int', 10, 200, default = 50 },
  { 'cautionSpeedUnit', { mph = true, kmh = true }, default = 'mph' },
  { 'cautionSpeedWarn', 'bool', default = true },
  { 'cautionSpeedLimiter', 'bool', default = true },
  -- cautionSpeedLeader: a safety car. Only the leader is held at first; every
  -- other car once it has caught the car ahead, within cautionCatchGap metres
  -- along the route (caution.packWatch). Off: every car from its lock.
  -- Not cautionPackGap: that key shipped at 50, which a close field already
  -- is, and config.json keeps whatever it last wrote.
  { 'cautionSpeedLeader', 'bool', default = false },
  { 'cautionCatchGap', 'int', 10, 200, default = 20 },
  -- cautionLeaderOnly, with cautionSpeedLeader: only the front car is ever
  -- held. Every other car is left free to close up and is never held, as it
  -- catches up or after. No overtaking still stands.
  { 'cautionLeaderOnly', 'bool', default = false },
  -- THE PIT LANE SPEED: from the pit entry to the pit exit, held by the same
  -- limiter, in the unit it was set in. pitSpeedLimiter off (as shipped): the
  -- pit lane has no speed. Off by default because a layout without both a pit
  -- entry and a pit exit has its pit lane within pitLaneRadius metres of a
  -- stall instead, which reaches a track that runs closer past the stalls.
  { 'pitSpeed', 'int', 10, 200, default = 40 },
  { 'pitSpeedUnit', { mph = true, kmh = true }, default = 'mph' },
  { 'pitSpeedLimiter', 'bool', default = false },
  { 'pitLaneRadius', 'int', 5, 100, default = 15 },
  -- NO FINISH UNDER CAUTION: a lap the leader completes under caution within
  -- the last cautionLastLaps laps does not count, and the race goes a lap
  -- further for each, so it ends green. 0 is off, as shipped.
  { 'cautionLastLaps', 'int', 0, 50, default = 0 },
  -- GREEN-WHITE-CHECKERED: a caution that would end the race goes on until a
  -- restart leaves a green lap and a white flag lap, at most gwcAttempts times.
  -- After the last, the race can end under caution. 0 is off; while on it
  -- replaces cautionLastLaps.
  { 'gwcAttempts', 'int', 0, 10, default = 0 },

  -- THE RALLYCROSS JOKER, required exactly once per race.
  { 'jokerEnabled', 'bool', default = false, panel = true },
  -- A JOKER RUN AFTER THE FIRST in a race: 'time' (jokerExtraSeconds on the
  -- race time for each one, 0 = no penalty) or 'dsq' (disqualified at the flag).
  { 'jokerExtra', { time = true, dsq = true }, default = 'time' },
  { 'jokerExtraSeconds', 'half', 0, 300, default = 30 },
  -- The joker open on racing lap 1 as well. Off, lap 1 is closed to it.
  { 'jokerLap1', 'bool', default = false },
  -- A FREE START: the grid is not frozen through the countdown, so a driver
  -- holds the car on the brakes and launches on GO. Rolling off before GO is a
  -- jump start: 'time' (jumpStartSeconds on the race time) or 'joker' (the
  -- joker owed twice, time where the race cannot take both). Races only.
  { 'freeStart', 'bool', default = false },
  { 'jumpStartPenalty', { time = true, joker = true }, default = 'time' },
  { 'jumpStartSeconds', 'half', 0, 60, default = 5 },
  -- A RESET PENALTY in a race, off as shipped. A reset under green costs
  -- resetPenaltySeconds on the race time, served in a pit stall as
  -- resetPenaltyServe says: 'required' (within resetPenaltyLaps laps, or
  -- disqualified at the flag), 'optional' or 'off' (on the race time). Under a
  -- caution with resetPenaltyTail on, it costs the tail of the car's own lap
  -- instead, and so do resets in the resetTailBefore seconds before the call:
  -- the crash that brought the caution out.
  { 'resetPenalty', 'bool', default = false },
  { 'resetPenaltySeconds', 'half', 0, 60, default = 5 },
  { 'resetPenaltyServe', { required = true, optional = true, off = true }, default = 'required' },
  { 'resetPenaltyLaps', 'int', 1, 20, default = 1 },
  { 'resetPenaltyTail', 'bool', default = true },
  { 'resetTailBefore', 'int', 0, 60, default = 10 },

  -- Rivals are ghosts during qualifying, and switched off instead of see-through.
  { 'ghostQuali', 'bool', default = false, panel = true },
  { 'ghostQualiInvisible', 'bool', default = false, panel = true },
  -- BeamNG's drafting (core_interAero), which every client runs for its own
  -- car. Locked while a session is under way, as tire wear is.
  { 'drafting', 'bool', default = true, panel = true },
  -- How alike a wreck looks on every PC, on a PhoenixMP server only: 'smooth'
  -- (the same parts break), 'matching' (the body bends the same too, for more
  -- data) or 'auto' (matching in a derby, smooth otherwise).
  { 'crashDamage', { auto = true, smooth = true, matching = true }, default = 'auto', panel = true },

  -- START FROM THE PIT STALLS, per session kind: stall n is Pn. Only when the
  -- loaded layout has a stall for every driver and the pit start's first
  -- checkpoint runs between none of them (race.pitGridProblem); otherwise
  -- the track grid, and chat says why.
  { 'qualiFromPits', 'bool', default = false, panel = true },
  { 'raceFromPits', 'bool', default = false, panel = true },
  -- Which car starts in which stall: 'grid' (stall n is Pn) or 'assigned'
  -- (each car in its own, race.pitStartPlan). Per session kind.
  { 'qualiPitOrder', { grid = true, assigned = true }, default = 'grid', panel = true },
  { 'racePitOrder', { grid = true, assigned = true }, default = 'grid', panel = true },

  -- Qualifying: TIMED laps per driver (the out lap is extra) and seconds the
  -- session runs for. 0 is no limit.
  { 'qualiLapLimit', 'int', 0, 'maxQualiLaps', default = 0 },
  { 'qualiTimeLimit', 'int', 0, 'maxQualiTime', default = 0 },

  -- THE HEAT PROGRAM: several short heats, each an ordinary race run by a subset
  -- of the field, then a feature. heatCount 0 is no program and every rule
  -- inert; heatTransfer is how many go on from each heat, ahead of the rest;
  -- heatLaps 0 is the race's distance; heatDraw is what the serpentine draw is
  -- seeded on ('quali' spreads the quick drivers).
  { 'heatCount', 'int', 0, 'maxHeats', default = 0, panel = true },
  { 'heatTransfer', 'int', 0, 99, default = 0, panel = true },
  { 'heatLaps', 'int', 0, 'maxTotalLaps', default = 0 },
  { 'heatDraw', { quali = true, random = true, points = true }, default = 'quali', panel = true },
  -- How the grid is filled. 'custom' (RM_SetDriverGrid) is live only: its pins
  -- belong to the drivers connected now.
  { 'gridMode', { quali = true, reverse = true, random = true, heats = true,
    points = true, pointsrev = true }, default = 'quali', panel = true },
  -- Forming a grid, a derby form-up and a drag pass call the drivers, and each
  -- presses Ready to be placed. false places everyone at once (pre-0.17.2).
  { 'readyCheck', 'bool', default = true },

  -- Hits between cars, scored (hits.lua). A mutual hit gives each car
  -- hitMutual percent; the two windows are in seconds.
  { 'hitsDerby', 'bool', default = false },
  { 'hitsRace', 'bool', default = false },
  { 'hitLight', 'half', 0, 100, default = 1 },
  { 'hitMedium', 'half', 0, 100, default = 3 },
  { 'hitHeavy', 'half', 0, 100, default = 5 },
  { 'hitMutual', 'int', 0, 100, default = 50 },
  { 'hitTakedown', 'half', 0, 100, default = 10 },
  { 'hitOut', 'half', 0, 100, default = 0 },
  { 'hitRepeatSeconds', 'int', 0, 60, default = 5 },
  { 'hitTakedownSeconds', 'int', 1, 30, default = 5 },
  { 'hitDerbyWinner', 'bool', default = false },
  { 'hitCup', 'bool', default = false },
  { 'hitDoorFoul', 'bool', default = false },
  -- The closing speed, in km/h, that makes a contact medium and heavy: for the
  -- scores and for race control's list.
  { 'hitMediumKph', 'int', 1, 300, default = 20 },
  { 'hitHeavyKph', 'int', 1, 300, default = 45 },
  -- Race control's list of contacts, and how long after one a spin, a stop or a
  -- lost place makes it an incident (incidents.lua).
  { 'incidentList', 'bool', default = false },
  { 'incidentSeconds', 'int', 1, 15, default = 5 },
  -- After the race (review.lua): how many minutes its results stay provisional,
  -- 0 for final at the flag, and whether drivers may report one another.
  { 'reviewMinutes', 'int', 0, 120, default = 0 },
  { 'driverReports', 'bool', default = false },
}

-- What config.json holds, both lists.
M.CONFIG = {}
for _, list in ipairs({ M.SERVER, M.RULES }) do
  for _, s in ipairs(list) do
    if not s.panel then M.CONFIG[#M.CONFIG + 1] = s end
  end
end

-- A fresh CFG: FIXED, and everything config.json holds as it ships.
function M.defaults()
  local cfg = {}
  for k, v in pairs(M.FIXED) do cfg[k] = v end
  for _, s in ipairs(M.CONFIG) do
    cfg[s[1]] = type(s.default) == 'table' and {} or s.default
  end
  return cfg
end

return M
