-- PhoenixRM - BeamMP server plugin (Lua 5.3)
--
-- Authoritative session state machine:
--
--   waiting -> qualifying -> grid -> countdown -> racing -> finished
--
-- Clients time their own laps (the server has no physics) and report each one;
-- everything that must be fair across drivers (finish order, laps led) is
-- decided by arrival order and the server clock.
-- Author: Phoenix

-- ---------------------------------------------------------------------------
-- SERVER CONFIGURATION
-- ---------------------------------------------------------------------------
-- Every number an admin might change, seeded here and overridden from
-- config.json beside layouts.json at boot (written out on first run). SEEDED,
-- NOT LIVE: the panel changes race.totalLaps, never this, and rules.lua keeps
-- the live rules in Data/rules.json. saveConfigToDisk is declared here because
-- the password handlers sit far above the writer.
--
-- Make this plugin's folder importable: BeamMP does it, the test harness (which
-- dofile()s this from the repo root) does not. Derived from this file's path.
do
  -- Long-bracket string so the Windows separator needs no escaping.
  local src = debug.getinfo(1, 'S').source:sub(2):gsub([[\]], '/')
  package.path = (src:match('^(.*)/[^/]+$') or '.') .. '/?.lua;' .. package.path
end

local saveConfigToDisk

local CFG = {
  -- The admin password, persisted so a change survives a restart. The FULL
  -- tier: an upgraded server's adminPassword keeps every right it had.
  adminPassword = 'phoenix',

  -- The race director's password: everything except changing passwords,
  -- clearing results and deleting a layout (see requireAdmin). EMPTY MEANS OFF,
  -- as shipped, and an empty password never matches.
  moderatorPassword = '',

  -- Signed in on join with no password: BeamMP account names or account ids
  -- (auth.accountRole). Guests never match. Re-read from disk on every join.
  admins     = {},
  moderators = {},

  -- What a race starts as.
  totalLaps     = 5,
  raceTimeLimit = 0,         -- seconds, 0 = run to a lap count instead
  maxResets     = -1,        -- -1 unlimited, 0 none, N per driver per session
  resetMode     = 'inplace', -- 'inplace' | 'checkpoint'
  -- A reset during a session puts the tanks back to the car's starting fuel
  -- (BeamNG's own reset does). false: each client puts back the fuel the car
  -- had, so only a pit stop refuels.
  resetRefuel   = true,
  nametags      = false,
  countdownFrom = 3,         -- 3, 2, 1, GO!
  endDelay      = 5,         -- seconds the results are held after the last car home
  -- A lap time this many seconds quicker than the server measured line to line
  -- sets nothing (race.lapTooQuick). 0 is off.
  lapTimeSlack  = 5,
  -- THE FINISH COUNTDOWN: once finishAfter cars have completed the race, the
  -- race closes finishTimer seconds later. Lapped cars race on until then and
  -- are classified by laps completed. 0 seconds waits for every car.
  finishAfter   = 1,
  finishTimer   = 60,

  -- THE PACE LAP: released under yellow, green as the leader returns to the line
  -- (paceLapArmed, RM_onStartRace).
  paceLap       = false,
  -- The fallback green point (meters before the line, as the leader ARRIVES) on
  -- a track the server holds no route for.
  paceGreenAt   = 10.0,
  -- With a route: GET READY within paceReadyAt of the line on the final sector,
  -- the green at a random point between paceGreenNear and paceGreenFar, drawn
  -- per pace lap and restart so the field cannot learn it.
  paceReadyAt   = 50.0,
  paceGreenNear = 5.0,
  paceGreenFar  = 15.0,
  -- How far the leader must first get AWAY from the line: the field starts the
  -- pace lap standing on it.
  paceArmAt     = 50.0,

  -- THE FREE PASS ("lucky dog"): the highest-placed lapped car gets its lap back
  -- before the restart. Off by default, like every scoring rule.
  luckyDog      = false,
  -- LAPS BACK: under a caution EVERY lapped car takes all its laps back and
  -- restarts at the tail of the lead lap. Covers the free pass. Off by default.
  lapsBack      = false,
  -- HOW A CAUTION FREEZES THE ORDER. 'line': the field races back to the line
  -- and each car locks as it completes the leader's lap. 'call': frozen where
  -- the field is the moment Caution is pressed, for leagues that do not race
  -- back.
  cautionMode   = 'line',
  -- THE CAUTION SPEED: what the pace lap and a caution hold the field to, in
  -- the unit it was set in ('mph' or 'kmh'). Each client shows it in its own
  -- driver's units. cautionSpeedWarn: tell a car over it to slow down.
  -- cautionSpeedLimiter: and hold it there with BeamNG's own speed limiter,
  -- which each client switches on in its own car (the server cannot touch a
  -- car). Only where the warning is on.
  cautionSpeed     = 50,
  cautionSpeedUnit = 'mph',
  cautionSpeedWarn = true,
  cautionSpeedLimiter = true,
  -- cautionSpeedLeader: a safety car. Only the leader is held at first; every
  -- other car once it has caught the car ahead, within cautionCatchGap metres
  -- along the route (race.packWatch). Off: every car from its lock.
  -- Not cautionPackGap: that key shipped at 50, which a close field already
  -- is, and config.json keeps whatever it last wrote.
  cautionSpeedLeader = false,
  cautionCatchGap    = 20,
  -- cautionLeaderOnly, with cautionSpeedLeader: only the front car is ever
  -- held. Every other car is left free to close up and is never held, as it
  -- catches up or after. No overtaking still stands.
  cautionLeaderOnly  = false,
  -- THE PIT LANE SPEED: from the pit entry to the pit exit, held by the same
  -- limiter, in the unit it was set in. pitSpeedLimiter off (as shipped): the
  -- pit lane has no speed. Off by default because a layout without both a pit
  -- entry and a pit exit has its pit lane within pitLaneRadius metres of a
  -- stall instead, which reaches a track that runs closer past the stalls.
  pitSpeed        = 40,
  pitSpeedUnit    = 'mph',
  pitSpeedLimiter = false,
  pitLaneRadius   = 15,
  -- NO FINISH UNDER CAUTION: a lap the leader completes under caution within
  -- the last cautionLastLaps laps does not count, and the race goes a lap
  -- further for each, so it ends green. 0 is off, as shipped.
  cautionLastLaps  = 0,
  -- GREEN-WHITE-CHECKERED: a caution that would end the race goes on until a
  -- restart leaves a green lap and a white flag lap, at most gwcAttempts times.
  -- After the last, the race can end under caution. 0 is off; while on it
  -- replaces cautionLastLaps.
  gwcAttempts      = 0,
  -- Laps a heat runs; 0 is the race's distance.
  heatLaps      = 0,

  -- CHECKPOINT SKIPS (a track cut). Off as shipped, like every scoring rule: a
  -- cut then leaves the car armed on the gate it missed until it drives back.
  -- On, the car is moved on past the gate it crossed, and the skip costs a
  -- warning, then the penalty: 'time' (seconds on the race time), 'lift' (lift
  -- off the throttle for liftSeconds within liftWindow seconds of green
  -- running, or the time instead) or 'liftAndTime' (both).
  enableCheckpointSkipPenalty   = false,
  checkpointSkipWarningsAllowed = 1,      -- warnings before penalties; 0 = none
  checkpointSkipPenaltyType     = 'time', -- 'time' | 'lift' | 'liftAndTime'
  checkpointSkipPenaltySeconds  = 5,      -- per penalised skip, and per unserved lift
  checkpointSkipLiftSeconds     = 3,      -- seconds off the throttle per penalised skip
  checkpointSkipLiftWindow      = 30,     -- seconds of green running to serve a lift
  -- Penalty seconds served in a pit stall: 'off' (they go on the race time),
  -- 'optional' (a stop may clear them) or 'required' (a stop within pitLaps
  -- laps, or disqualified at the flag).
  checkpointSkipPitServe        = 'off',
  checkpointSkipPitLaps         = 3,
  -- What a lift not served in its window becomes: 'time' (the seconds above)
  -- or 'black' (a black flag; the seconds where the layout has no stalls).
  checkpointSkipLiftUnserved    = 'time',
  -- MANDATORY PIT STOPS in a race: how many (0 = off), at most one per lap,
  -- and what a finisher short of them gets: 'dsq' (disqualified at the flag)
  -- or 'time' (pitStopPenaltySeconds per missing stop). Needs stalls.
  pitStopsRequired      = 0,
  pitStopMissed         = 'dsq',
  pitStopPenaltySeconds = 30,
  -- A JOKER RUN AFTER THE FIRST in a race: 'time' (jokerExtraSeconds on the
  -- race time for each one, 0 = no penalty) or 'dsq' (disqualified at the flag).
  jokerExtra            = 'time',
  jokerExtraSeconds     = 30,
  -- The joker open on racing lap 1 as well. Off, lap 1 is closed to it.
  jokerLap1             = false,
  -- A FREE START: the grid is not frozen through the countdown, so a driver
  -- holds the car on the brakes and launches on GO. Rolling off before GO is a
  -- jump start: 'time' (jumpStartSeconds on the race time) or 'joker' (the
  -- joker owed twice, time where the race cannot take both). Races only.
  freeStart             = false,
  jumpStartPenalty      = 'time',
  jumpStartSeconds      = 5,
  -- A RESET PENALTY in a race, off as shipped. A reset under green costs
  -- resetPenaltySeconds on the race time, served in a pit stall as
  -- resetPenaltyServe says: 'required' (within resetPenaltyLaps laps, or
  -- disqualified at the flag), 'optional' or 'off' (on the race time). Under a
  -- caution with resetPenaltyTail on, it costs the tail of the car's own lap
  -- instead, and so do resets in the resetTailBefore seconds before the call:
  -- the crash that brought the caution out.
  resetPenalty          = false,
  resetPenaltySeconds   = 5,
  resetPenaltyServe     = 'required',
  resetPenaltyLaps      = 1,
  resetPenaltyTail      = true,
  resetTailBefore       = 10,
  -- ASSIGNED PIT STALLS (Teams panel): a driver with a stall of their own who
  -- stops in another driver's is held this many seconds longer, in a race or
  -- qualifying. 0 turns it off. A stall nobody has is free for anyone.
  pitWrongStallSeconds  = 5,
  -- PIT SERVICES: a stop holds for what the driver chose to have done (the
  -- racer app, or a key). Repair is BeamNG's reset, and so is the fix for a
  -- flat, so a stop also pays for what a reset fixes: the repair on a damaged
  -- car, a tire for each flat. pitTireSeconds is per tire changed,
  -- pitTireSetSeconds a whole set at once. Fuel fills every tank and battery:
  -- pitFuelSeconds once any goes in, plus pitFuelTankSeconds for a whole
  -- tank, prorated. 0 is free. pitFuelLimit: the most fuel, in liters, a stop
  -- fills a car to, every fuel tank together (not batteries); a car already
  -- holding more keeps it. 0 is no limit.
  pitRepairSeconds      = 5,
  pitTireSeconds        = 1.5,
  pitTireSetSeconds     = 6,
  pitFuelSeconds        = 2,
  pitFuelTankSeconds    = 15,
  pitFuelLimit          = 0,
  -- What a driver may pit for. With repairs off nothing resets a car at a
  -- stop, so a flat stays flat. pitTireChange: how finely tires may be
  -- changed with tire wear on, 'set' (all of them), 'pair' (or fronts, rears,
  -- lefts, rights) or 'single' (or one tire).
  pitAllowFuel          = true,
  pitAllowTires         = true,
  pitAllowRepair        = true,
  pitTireChange         = 'single',
  -- Race control's strategy: every stop gets every allowed service, all four
  -- tires, and drivers cannot change it.
  pitLockPlan           = false,
  -- TIRE WEAR: every driver's own tires wear as they are worked and lose grip,
  -- in and out of sessions. tireWearRate is how fast (100 normal, 200 twice
  -- as fast), tireWearGrip the grip a worn-out tire keeps (%), tireWearFlat
  -- whether a tire worn to 0% goes flat. TIRE WARM-UP:
  -- tires grip less cold and warm as they are worked; tireWarmupRate how much
  -- heat sliding makes (100 normal), tireColdGrip the grip of a cold tire (%). Fresh tires are cold.
  tireWear              = false,
  tireWearRate          = 100,
  tireWearGrip          = 85,
  tireWearFlat          = false,
  tireWarmup            = false,
  tireWarmupRate        = 100,
  tireColdGrip          = 90,
  -- A reset during a session or practice fits fresh, cold tires too. Off, wear
  -- and heat stay through it. Outside them a reset always does.
  tireResetFresh        = false,
  -- With warm-up on: hot brakes warm the tires.
  tireBrakeHeat         = false,
  -- With wear and warm-up on: an overheated tire wears faster.
  tireHeatWear          = false,
  -- With warm-up on: a tire above its working heat loses grip, down to
  -- tireHotGrip (%).
  tireOverheat          = false,
  tireHotGrip           = 85,
  -- Drivers may set their own car's front and rear brake cooling.
  brakeCooling          = false,
  -- Drivers may switch every tire feature above off for their own car between
  -- events (no session, no started practice). Every event runs on the above.
  tireOptOut            = false,
  -- Furthest ahead (gates) a crossing still counts as a skip; further is
  -- ignored, as it always was. config.json only, never the panel.
  checkpointSkipMaxGates        = 2,

  -- BLACK FLAGS, raised by race control or an unserved lift: stop in a pit
  -- stall for blackFlagSeconds on top of the usual stop, within blackFlagLaps
  -- laps, or be disqualified. Needs stalls on the loaded layout.
  blackFlagSeconds = 10,
  blackFlagLaps    = 3,

  -- THE BLUE FLAG: shown within blueFlagWithin seconds, cleared past
  -- blueFlagClear. Two numbers, so a car hovering at one threshold does not make
  -- the flag strobe. blueFlags is the admin's switch (Race settings).
  -- blueFlagRearm: seconds a car's flag stays down once it cleared, so two cars
  -- side by side do not light it again with every swap of the order.
  blueFlags      = true,
  blueFlagWithin = 2.0,
  blueFlagClear  = 4.0,
  blueFlagRearm  = 8,

  -- Qualifying, as a session starts.
  qualiLapLimit  = 0,        -- timed laps per driver, 0 = unlimited
  qualiTimeLimit = 0,        -- seconds, 0 = no limit
  finalLapGrace  = 180,      -- seconds a final lap may take before it is closed

  -- Reset ghosting.
  ghostOnReset     = true,
  ghostMinSeconds  = 5.0,
  ghostMaxSeconds  = 15.0,

  -- The standing-start hold.
  holdTolerance    = 0.5,    -- meters a held car may drift off its slot
  holdCorrectEvery = 0.5,    -- seconds between corrections for one driver

  -- ADVANCED: plugin behaviour, with limits that keep a typo from becoming a hang.
  tickMs          = 100,     -- server clock resolution
  pushEveryTicks  = 3,       -- broadcasts are one in this many ticks
  maxTotalLaps    = 500,
  maxResetLimit   = 99,
  maxHeats        = 12,      -- ceiling on the heat count, so a typo is not a hang
  maxQualiLaps    = 99,
  maxQualiTime    = 7200,    -- seconds (2 h)
  maxRaceTime     = 21600,   -- seconds (6 h), so an endurance race is expressible
  unlimitedResets = -1,      -- the sentinel, not a preference: do not change

  -- Forming a grid, a derby form-up and a drag pass call the drivers, and each
  -- presses Ready to be placed. false places everyone at once (pre-0.17.2).
  readyCheck      = true,

  -- WHERE RESULTS GO as a race, derby or drag tournament closes: a file in the
  -- server's results folder, and a copy to the PC of every admin logged in. Both
  -- OFF as shipped, so an admin chooses (the Admin panel's Save results row).
  -- Discord is its own setting, in Data/discord.json.
  saveResultsOnServer = false,
  copyResultsToAdmins = false,
  -- Every lap and a lap chart, at the end of each race's results file (laps.lua).
  lapsInResults       = true,

  -- Map switching and voting. See maps.lua.
  mapRestart      = 'auto',  -- auto | watch | relaunch | exit | manual
  mapRestartGrace = 90,      -- seconds to wait for an outside restart (watch)
  mapVoting       = true,    -- drivers may call a map vote; admins always can
  mapVotePercent  = 60,      -- share of everyone connected who must vote yes

  -- THE SERVER GOES ONLINE BY ITSELF only with this on: update checks, Update
  -- and restart, Discord posts. Off as shipped: a game host cut a server off the
  -- internet after its startup update check, BeamMP's player login included, and
  -- nothing tells such a host apart. The Admin panel's Online features row sets
  -- it too (admin tier, asks first, saved here): RM_onSetOnlineFeatures.
  onlineFeatures  = false,
  -- Updates from GitHub. See update.lua. false never contacts GitHub at all.
  updateCheck     = true,
  updateRepo      = 'Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP',  -- owner/name
}
-- Forward declarations: the layout store's validators are needed by the grid
-- hold code above them.
local sanitizeCheckpoints
local sanitizeBranches

-- ---------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------
local race = {
  phase        = 'waiting',  -- waiting | grid | countdown | qualifying | racing | finished
  -- Which session the ONE lifecycle is running: only the lap target and how a
  -- lap is scored differ.
  sessionKind  = 'race',     -- race | quali
  -- Display names on BeamMP nametags too. Off by default (RM_onSetNametags).
  nametags     = false,
  time         = 0.0,        -- seconds since GO (advanced by RM_Tick while a session runs)
  totalLaps    = CFG.totalLaps,
  maxResets    = CFG.unlimitedResets,  -- vehicle resets allowed per driver per session
  resetMode    = 'inplace',  -- what a legal reset does: 'inplace' | 'checkpoint'
  resetRefuel  = true,       -- a reset refuels (BeamNG's own), or keeps the fuel
  jokerEnabled = false,      -- rallycross joker lap required exactly once per race
  jokerExtra        = CFG.jokerExtra,         -- a second run: 'time' | 'dsq'
  jokerExtraSeconds = CFG.jokerExtraSeconds,  -- per extra run under 'time'
  jokerLap1         = CFG.jokerLap1,          -- the joker open on racing lap 1
  freeStart         = CFG.freeStart,          -- no freeze through the countdown
  jumpStartPenalty  = CFG.jumpStartPenalty,   -- 'time' | 'joker'
  jumpStartSeconds  = CFG.jumpStartSeconds,
  -- The reset penalty (race.resetPenaltyFor): see CFG.resetPenalty.
  resetPenalty        = CFG.resetPenalty,
  resetPenaltySeconds = CFG.resetPenaltySeconds,
  resetPenaltyServe   = CFG.resetPenaltyServe,   -- 'required' | 'optional' | 'off'
  resetPenaltyLaps    = CFG.resetPenaltyLaps,
  resetPenaltyTail    = CFG.resetPenaltyTail,    -- under caution: the tail instead
  resetTailBefore     = CFG.resetTailBefore,     -- seconds before a call that count
  -- ---------------------------------------------------------------------
  -- THE PACE LAP
  -- ---------------------------------------------------------------------
  -- `paceLap` is the RULE (locked once the field is released); `pacing` is the
  -- CONDITION, a field over an ordinary 'racing' phase, read in the four places
  -- that care. Mechanically a pace lap is an OUT LAP (outLapOwed): per driver,
  -- so the green falls once for everyone and each driver's own crossing starts
  -- their race.
  paceLap      = CFG.paceLap,
  pacing       = false,
  -- Has the leader got away from the line yet (CFG.paceArmAt)?
  paceArmed    = false,
  -- Meters before the line the green falls at, drawn per pace lap and restart
  -- (race.drawGreenZone). Never broadcast: a readable spot is a learnable one.
  greenZone    = nil,
  -- GET READY has been called for this pace lap or restart.
  greenReady   = false,
  -- ---------------------------------------------------------------------
  -- THE CAUTION
  -- ---------------------------------------------------------------------
  -- A full-course yellow that FREEZES THE RUNNING ORDER: the one half of a real
  -- caution a server without physics can enforce (a scoring rule, not a movement
  -- one). IT IS RACED BACK TO: calling it sets `cautionPending`; when the LEADER
  -- takes the line it goes official on `cautionLap`, and every driver locks their
  -- place as they complete that lap. A snapshot at the button would hand a place
  -- to whoever was mid-overtake.
  caution      = false,
  -- Called, and waiting on the leader; the board is still live.
  cautionPending = false,
  -- The leader's lap at the yellow, and laps run under it (caution laps COUNT).
  cautionLap   = nil,
  cautionLaps  = 0,
  -- Cautions this race has seen, for the results file.
  cautionCount = 0,
  -- Order cars have taken the line since the caution went official: the frozen
  -- order within a lap.
  cautionSeq   = 0,
  -- The free pass: the admin's switch, and the driver awarded it this caution
  -- (ONE per caution).
  luckyDog     = CFG.luckyDog,
  cautionLucky = nil,
  -- Laps back: the admin's switch. Every lapped car, every caution.
  lapsBack     = CFG.lapsBack,
  -- Blue flags: the admin's switch. Off, nobody is shown one.
  blueFlags    = CFG.blueFlags,
  -- 'line' or 'call' (CFG.cautionMode). Fixed for a caution once it is out.
  cautionMode  = CFG.cautionMode,
  -- The caution speed and its warning (CFG.cautionSpeed). Never locked: it
  -- scores nothing.
  cautionSpeed     = CFG.cautionSpeed,
  cautionSpeedUnit = CFG.cautionSpeedUnit,
  cautionSpeedWarn = CFG.cautionSpeedWarn,
  cautionSpeedLimiter = CFG.cautionSpeedLimiter,
  cautionSpeedLeader  = CFG.cautionSpeedLeader,
  cautionCatchGap     = CFG.cautionCatchGap,
  cautionLeaderOnly   = CFG.cautionLeaderOnly,
  -- The pit lane speed and its limiter (CFG.pitSpeed). Never locked either.
  pitSpeed        = CFG.pitSpeed,
  pitSpeedUnit    = CFG.pitSpeedUnit,
  pitSpeedLimiter = CFG.pitSpeedLimiter,
  pitLaneRadius   = CFG.pitLaneRadius,
  -- Laps run under every caution this race, for the results file (cautionLaps
  -- is the current caution's alone, which the panel shows).
  cautionLapsTotal = 0,
  -- The rule (CFG.cautionLastLaps), and the laps this race has had added to
  -- its distance: extraCaution by it, the rest (extraLaps - extraCaution) by
  -- race control's +1 / -1. Both cleared as a session starts.
  cautionLastLaps  = CFG.cautionLastLaps,
  extraLaps        = 0,
  extraCaution     = 0,
  -- Green-white-checkered (CFG.gwcAttempts): restarts it may take, restarts
  -- taken this race, and the laps it added (inside extraLaps).
  gwcAttempts      = CFG.gwcAttempts,
  gwcTried         = 0,
  extraGwc         = 0,
  -- The leader's lap when the caution was called: green until the call, so its
  -- crossing never counts as a lap under it.
  cautionCalledOn  = nil,
  -- The lap restartWatch dropped the green on, short of the line, until the
  -- leader completes it: a lap under caution, as at the line.
  restartLap       = nil,
  -- ---------------------------------------------------------------------
  -- CHECKPOINT SKIPS: the live rules (CFG holds the boot defaults). Locked
  -- while a session is under way (RM_onSetCheckpointSkip). The look-ahead
  -- window stays CFG.checkpointSkipMaxGates: config.json only.
  -- ---------------------------------------------------------------------
  enableCheckpointSkipPenalty   = CFG.enableCheckpointSkipPenalty,
  checkpointSkipWarningsAllowed = CFG.checkpointSkipWarningsAllowed,
  checkpointSkipPenaltyType     = CFG.checkpointSkipPenaltyType,
  checkpointSkipPenaltySeconds  = CFG.checkpointSkipPenaltySeconds,
  checkpointSkipLiftSeconds     = CFG.checkpointSkipLiftSeconds,
  checkpointSkipLiftWindow      = CFG.checkpointSkipLiftWindow,
  checkpointSkipPitServe        = CFG.checkpointSkipPitServe,
  checkpointSkipPitLaps         = CFG.checkpointSkipPitLaps,
  checkpointSkipLiftUnserved    = CFG.checkpointSkipLiftUnserved,
  blackFlagSeconds              = CFG.blackFlagSeconds,
  blackFlagLaps                 = CFG.blackFlagLaps,
  -- Black flags and disqualifications this session, for the results file:
  -- { lap, name, what }. Cleared with the grid.
  stewardLog = {},
  pitStopsRequired      = CFG.pitStopsRequired,
  pitStopMissed         = CFG.pitStopMissed,
  pitStopPenaltySeconds = CFG.pitStopPenaltySeconds,
  pitWrongStallSeconds  = CFG.pitWrongStallSeconds,
  pitRepairSeconds      = CFG.pitRepairSeconds,
  pitTireSeconds        = CFG.pitTireSeconds,
  pitFuelSeconds        = CFG.pitFuelSeconds,
  pitFuelTankSeconds    = CFG.pitFuelTankSeconds,
  pitFuelLimit          = CFG.pitFuelLimit,
  pitTireSetSeconds     = CFG.pitTireSetSeconds,
  pitAllowFuel          = CFG.pitAllowFuel,
  pitAllowTires         = CFG.pitAllowTires,
  pitAllowRepair        = CFG.pitAllowRepair,
  pitTireChange         = CFG.pitTireChange,
  pitLockPlan           = CFG.pitLockPlan,
  tireWear              = CFG.tireWear,
  tireWearRate          = CFG.tireWearRate,
  tireWearGrip          = CFG.tireWearGrip,
  tireWearFlat          = CFG.tireWearFlat,
  tireWarmup            = CFG.tireWarmup,
  tireWarmupRate        = CFG.tireWarmupRate,
  tireColdGrip          = CFG.tireColdGrip,
  tireResetFresh        = CFG.tireResetFresh,
  tireBrakeHeat         = CFG.tireBrakeHeat,
  tireHeatWear          = CFG.tireHeatWear,
  tireOverheat          = CFG.tireOverheat,
  tireHotGrip           = CFG.tireHotGrip,
  brakeCooling          = CFG.brakeCooling,
  tireOptOut            = CFG.tireOptOut,
  -- The mandatory pit stop rule as the race started under it (set at GO):
  -- { required, missed, seconds }. required 0 is no rule. Counting, the
  -- ruling at the flag and the results file read this, not the settings.
  pitStopRun = { required = 0, missed = 'dsq', seconds = 30 },
  -- The rules this race's cautions ran under ({ line = true, call = true }),
  -- for the results file: the setting may have changed between them.
  cautionRulesUsed = {},
  -- Every pass made under a caution this race, given back or not:
  -- { lap, at, passer, passerId, passed, passedId, restored }. On the board
  -- for race control, and in the results file.
  cautionPasses = {},
  -- Laps handed back under a caution this race, free pass and laps back alike:
  -- { caution, rule = 'free pass' | 'laps back', cars = { { name, laps, forfeit } } },
  -- forfeit when the car was not at the tail by the green (race.checkTail).
  -- For the results file: a car that finished on the lead lap may not have
  -- driven every lap of it.
  lapCredits = {},
  -- Cars that pitted under a caution this race, and where they rejoined:
  -- { caution, lap, name, behind } (race.pitUnderCaution). For the results file.
  cautionPits = {},
  -- A restart called and not yet taken: the LEADER decides when, as they come
  -- back to the line. Cancellable until the green falls.
  restartPending = false,
  -- ---------------------------------------------------------------------
  -- THE HEAT PROGRAM
  -- ---------------------------------------------------------------------
  -- Several short heats then a feature; a heat IS an ordinary race run by a
  -- subset of the field.
  --   heatCount     heats in the night; 0 = no program and every rule inert
  --   heatTransfer  drivers who transfer from each heat, ahead of the rest
  --   heatCurrent   heat being set up or run; 0 = the feature (or a race)
  --   heatsDrawn    whether the field has been split
  --   heatLaps      laps a heat runs; 0 = the race's distance
  --   heatDraw      what the serpentine draw is seeded on: 'quali' (default,
  --                 spreads the quick drivers), 'random', or 'points'
  heatCount    = 0,
  heatTransfer = 0,
  heatCurrent  = 0,
  heatsDrawn   = false,
  heatLaps     = CFG.heatLaps,
  heatDraw     = 'quali',
  -- race.time at the green. The session clock is never wound back (ghost end
  -- times are on it); the pace lap is subtracted where it must not count.
  greenAt      = 0.0,
  -- Joker gates the loaded track has: the rule cannot be armed without them.
  jokerGates   = 0,
  -- THE FLAG: green, yellow or red. A CONDITION, NOT A PHASE: red means stop and
  -- the session goes yellow and back to green with nothing ended. Advisory: it
  -- is shown, announced and recorded, and polices nothing.
  flag         = 'green',
  -- Race entry: 'all' (default) grids everyone connected, 'join' only those who
  -- pressed Join Race. 'all' fails safe: a wrong 'join' grids nobody, a wrong
  -- 'all' is undone with Leave.
  -- How the grid is filled: quali, reverse, random, custom (RM_SetDriverGrid),
  -- heats, points, pointsrev.
  gridMode     = 'quali',
  startSlots   = 0,          -- start positions the loaded track layout has
  -- Ready check: forming the grid gives each driver a slot, placed when they
  -- press Ready. gridSize is the last slot handed out (a late arrival goes last).
  readyCheck   = CFG.readyCheck,
  gridSize     = 0,
  -- A point-to-point sprint stage: driven once, the last gate a finish.
  pointToPoint = false,
  -- A point-to-point layout filed as a drag strip. Only the Layouts menu reads
  -- it: any P2P with lanes still runs a ladder. Never true on a circuit.
  dragStrip    = false,
  -- BRANCH GATES: another way through an existing slot, so cpCleared means the
  -- same whichever gates were taken. Held only to validate, persist and send:
  --   { { slot = 1, x, y, z, hx, hy, width?, height?, oneWay? }, ... }
  branches     = {},
  -- The loaded layout itself, so a late joiner is sent it too: a track is
  -- state, not an announcement.
  layout       = nil,
  -- Slots in a lap (0 with no layout), to clamp reported progress.
  slotCount    = 0,
  -- Does this track grid away from the S/F line? Then the run to the first
  -- crossing is an untimed part lap (outLapOwed).
  gridOffLine  = false,
  -- THE HOLD AT THE FLAG: `endsAt` is the race.time the session closes at (nil
  -- until armed), so ghosts and finished cars do not all lift on the tick the
  -- last car crosses. On the table for the locals ceiling. endDelay 0 closes at
  -- once.
  endsAt       = nil,
  endReason    = nil,
  endDelay     = 5,
  -- THE FINISH COUNTDOWN (CFG.finishAfter / finishTimer): `closeAt` is the
  -- race.time the race closes at, nil until enough cars are home. Races only.
  finishAfter  = CFG.finishAfter,
  finishTimer  = CFG.finishTimer,
  closeAt      = nil,
  -- A car has taken the checkered flag at the line: a timed race's clock is
  -- moot from here, and End Race classifies the cars still out.
  flagOut      = false,
  -- Counts every classification, so finishes on one tick keep arrival order.
  finishSeq    = 0,
  -- RESTART FROM THE GRID (RM_onRestartFromGrid). `voided` says why the race
  -- being closed does not count (no cup round); `lastResults` is what the last
  -- session's results became ({ name, text, path }: resultsOut.save); `appendTo` is
  -- the stopped race the rerun's results go under, so the stopped race and its
  -- rerun are one file wherever they are kept. `regrid` lines the grid up as the
  -- stopped race did. `closedHow` is the results header's Ended line.
  voided       = nil,
  lastResults  = nil,
  appendTo     = nil,
  regrid       = false,
  closedHow    = nil,
  -- Where the start positions are, { x, y, z, hx, hy } per slot: reported by a
  -- client or set from a loaded layout. Policing the hold needs coordinates.
  startPositions = {},
  -- START FROM THE PIT STALLS, per session kind: stall n is Pn. Only when the
  -- loaded layout has a stall for every driver and the pit start's first
  -- checkpoint runs between none of them (race.pitGridProblem); otherwise
  -- the track grid, and chat says why. Not saved: off after a restart, as the
  -- other session switches are.
  qualiFromPits  = false,
  raceFromPits   = false,
  -- Which car starts in which stall: 'grid' (stall n is Pn) or 'assigned'
  -- (each car in its own, race.pitStartPlan). Per session kind.
  qualiPitOrder  = 'grid',
  racePitOrder   = 'grid',
  -- Which grid the field was formed on: 'grid' (the start positions) or
  -- 'pits' (the stalls). Decided by formGrid, read by the hold and late calls.
  gridKind       = 'grid',
  -- Qualifying session rules.
  ghostQuali     = false,    -- rivals are ghosts during qualifying
  ghostQualiInvisible = false, -- ...switched off instead of see-through
  -- BeamNG's drafting (core_interAero), which every client runs for its own
  -- car. Locked while a session is under way, as tire wear is.
  drafting       = true,
  -- qualiLapLimit counts TIMED laps: the out lap is extra.
  qualiLapLimit  = 0,        -- timed laps allowed per driver (0 = unlimited)
  qualiTimeLimit = 0,        -- seconds the session runs for (0 = unlimited)
  qualiTime      = 0.0,      -- seconds elapsed in the current quali session
  -- Did the qualifying behind the board give an out lap away? A RECORD for the
  -- results file, written after the live rule has moved on.
  qualiOutLapRun = false,
  -- The same record for a race (see race.gridOffLine).
  raceOutLapRun  = false,
  -- ...and whether it was a PACE LAP: a head-on out lap comes OUT of the
  -- distance, a formation lap goes ON TOP, and the Laps column must say which.
  racePaceLapRun = false,
  -- TIMED session expiry: the clock ends for everybody at once while they are
  -- spread round the circuit, so it changes what a crossing MEANS instead of
  -- ending the session: the next S/F crossing is terminal (finalLap), reusing
  -- the lap-limited path's removal.
  -- Fastest lap so far and its holder, kept incrementally (laps are rare,
  -- broadcasts three a second).
  bestLapTime    = nil,
  bestLapPid     = nil,
  finalLap       = false,
  finalLapLeft   = 0,        -- grace left before stragglers are taken where they stand

  -- ---------------------------------------------------------------------
  -- TIMED RACES: "10 minutes + 1 lap"
  -- ---------------------------------------------------------------------
  -- The clock does not end the race: it ends one lap after the LEADER next
  -- takes the line.
  --   raceExpired  the clock is out; the leader has to reach the line first
  --   lastLapNum   the leader crossed; completing THIS lap ends a driver's race,
  --                so a car just behind still gets a full lap
  --   finalLap     the NEXT crossing is terminal for all: qualifying's expired
  --                clock, and a timed race whose leader never came back. A race
  --                won normally never sets it (the finish countdown ends those)
  -- raceMode names which limits are live (endurance has both):
  --   'laps'       a fixed distance; raceTimeLimit is 0
  --   'timed'      a clock plus one lap; totalLaps is inert
  --   'endurance'  whichever comes first
  raceMode       = 'laps',
  raceTimeLimit  = CFG.raceTimeLimit,
  raceExpired    = false,    -- clock out, waiting on the leader
  raceExpiredAt  = nil,      -- race.time it expired, for the stuck-field valve
  lastLapNum     = nil,      -- the lap number that is the final one
}
local players = {}          -- [playerID] = per-player record

-- Release a frozen caution order. Declared beside `players`: finishSession,
-- far above the caution code, calls it, and a later local would be a nil global.
local function thawOrder()
  for _, rec in pairs(players) do
    rec.cautionPos, rec.cautionDown = nil, nil
    -- Laps credited under this caution, and laps awarded and not yet taken
    -- (race.checkTail): the caution's, like its order. Still owed here (the
    -- session ended under the caution), they were never credited, and the
    -- results file says so; the green settles them before it thaws.
    rec.cautionCredited = nil
    if rec.lapsOwedNote then rec.lapsOwedNote.forfeit = true end
    rec.lapsOwed, rec.lapsOwedWhy, rec.lapsOwedNote = nil, nil, nil
    rec.tailSeen, rec.tailBehind = nil, nil
    -- A reset's trip to the tail (race.resetToTail), placed or still due.
    rec.resetTail, rec.resetTailDue, rec.cautionTail = nil, nil, nil
    -- And a stop under it not rejoined yet (race.pitUnderCaution).
    rec.pitRejoin, rec.pitFrom, rec.pitNote = nil, nil, nil
    -- The pass watch belongs to the caution too (race.checkCautionPasses).
    rec.ucSeen, rec.ucPass, rec.ucPassed = nil, nil, nil
    -- And the safety car's pack (race.packWatch).
    rec.inPack = nil
  end
end
-- Authoritative reset ghosts, [playerID] = { startedAt, duration } on
-- race.time, so a driver joining mid-ghost is told. Per player: independent.
local ghosts = {}
local tickCounter = 0
local countdownValue = nil  -- current countdown number while phase == 'countdown'
local lapFirsts = {}        -- [lapNumber] = pid of the first driver to complete that lap

-- Empty a table WITHOUT replacing it, so a reference a module took at init
-- stays the live table.
local function wipe(t)
  for k in pairs(t) do t[k] = nil end
  return t
end
-- Is this session driven behind a pace car? Qualifying has no field to form up
-- and a sprint stage no lap to form up on. Asked, not stored, so it stays true
-- of the session in front of it.
local function paceLapArmed()
  if race.pointToPoint then return false end
  return race.paceLap == true and race.sessionKind == 'race'
end

-- Laps this race runs, before the pace lap: a heat's own distance when one is
-- set (heatLaps 0 is the race's), else race.totalLaps.
-- Plus the laps added to the race under way (race.extraLaps).
local function raceDistance()
  local extra = race.sessionKind == 'race' and (race.extraLaps or 0) or 0
  if race.heatCount > 0 and race.heatCurrent > 0 and race.heatLaps > 0
      and race.sessionKind == 'race' then
    return race.heatLaps + extra
  end
  return race.totalLaps + extra
end

-- How long the RACE has run, which a timed race is measured on: zero during
-- the pace lap, then from the green. race.time itself is never wound back.
local function raceElapsed()
  if race.pacing then return 0.0 end
  return race.time - race.greenAt
end

-- Does this session open with an OUT LAP (untimed, unscored, outside the
-- allowance)? Qualifying from a standing grid, a race gridded away from the
-- line (race.gridOffLine, from the layout), a field started in the pit
-- stalls (a grid away from the line by definition), and a pace lap. Never a
-- sprint.
local function outLapOwed()
  if race.pointToPoint then return false end
  -- A pace lap IS an out lap: driven, not scored, ending at the line per driver.
  return race.sessionKind == 'quali' or race.gridOffLine == true
    or race.gridKind == 'pits' or paceLapArmed()
end



-- ---------------------------------------------------------------------------
-- Admin authentication
-- ---------------------------------------------------------------------------
-- Guest ids rotate, so admin rights are a shared password. TWO TIERS:
--   admin      everything, including the three with no undo (changing either
--              password, clearing results, deleting a layout)
--   moderator  everything else: sessions, grids, flags, settings, the editor,
--              the cup, the derby, the drag ladder
-- authenticatedPlayers holds the ROLE. One `auth` table for the locals ceiling.
local auth = {
  ADMIN = 'admin',
  MOD   = 'moderator',
  -- As shipped, and in the README: what a server still on it is told about.
  -- Read here, before config.json is loaded over it.
  DEFAULT = CFG.adminPassword,
  -- Re-seeded from config.json by applyConfigToRace.
  adminPw = CFG.adminPassword,
  modPw   = CFG.moderatorPassword,
}
local authenticatedPlayers = {}   -- [playerID] = 'admin' | 'moderator'

-- THE SERVER CONSOLE (console.lua) runs these same handlers as a full admin,
-- under an id no player has and only while one of its commands runs. A lookup
-- answers for it; pairs() and next() never see it.
auth.CONSOLE = -2
setmetatable(authenticatedPlayers, { __index = function (_, pid)
  if pid == auth.CONSOLE and auth.consoleNow then return auth.ADMIN end
end })

-- Either tier: what the admin handlers ask. (A role string is truthy, not true.)
local function isAuthenticated(pid)
  return authenticatedPlayers[pid] ~= nil
end

-- The full tier, for the three commands with no undo.
function auth.isFull(pid)
  return authenticatedPlayers[pid] == auth.ADMIN
end

-- Which tier a password is worth, or nil. Admin is tested first (equal strings
-- grant the higher tier); an empty moderator password never matches.
function auth.roleOf(pass)
  if type(pass) ~= 'string' or pass == '' then return nil end
  if pass == auth.adminPw then return auth.ADMIN end
  if auth.modPw ~= '' and pass == auth.modPw then return auth.MOD end
  return nil
end

-- WRONG PASSWORDS. MAX_MISSES of them lock the login box for that player:
-- LOCK_FIRST seconds, doubled each time up to LOCK_MAX. Counted per account,
-- or per address for a guest, never per session id: reconnecting would start
-- it again. Not the address of somebody with an account: behind a tunnel every
-- player can share one, and a guest could keep the admins out.
-- In memory only: an address is never printed, stored or sent.
auth.MAX_MISSES, auth.LOCK_FIRST, auth.LOCK_MAX = 5, 60, 900
auth.FORGET = 1800     -- seconds without a miss before the count starts over
auth.misses = {}       -- [key] = { n, locks, till, at }, times in os.time()

function auth.missKey(pid)
  local account = auth.accountOf(pid)
  if account then return 'account:' .. account end
  if type(MP.GetPlayerIdentifiers) == 'function' then
    local ok, ids = pcall(MP.GetPlayerIdentifiers, pid)
    local ip = ok and type(ids) == 'table' and ids.ip or nil
    if ip ~= nil and tostring(ip) ~= '' then return 'address:' .. tostring(ip) end
  end
  return 'id:' .. tostring(pid)
end

-- Seconds this player's login stays locked, or nil.
function auth.lockedFor(pid)
  local m = auth.misses[auth.missKey(pid)]
  local left = m and m.till and m.till - os.time() or 0
  return left > 0 and left or nil
end

-- One wrong password. The seconds the login is locked for, if this one locks it.
function auth.miss(pid)
  local now = os.time()
  for key, m in pairs(auth.misses) do
    if now - math.max(m.at, m.till or 0) > auth.FORGET then auth.misses[key] = nil end
  end
  local key = auth.missKey(pid)
  local m = auth.misses[key] or { n = 0, locks = 0 }
  auth.misses[key] = m
  m.n, m.at = m.n + 1, now
  if m.n < auth.MAX_MISSES then return nil end
  local wait = math.min(auth.LOCK_FIRST * 2 ^ m.locks, auth.LOCK_MAX)
  wait = math.floor(wait)
  m.n, m.locks, m.till = 0, m.locks + 1, now + wait
  return wait
end

-- ACCOUNT SIGN-IN: config.json's `admins` and `moderators`, BeamMP account
-- names or ids. Only a connection BeamMP auth vouched for can match: a guest
-- has no account id, and a guest's name is never compared.
-- Connections that pressed Log out: not signed in again until they reconnect.
auth.declined = {}

-- The BeamMP account id of a connection, or nil for a guest. Both calls are
-- guarded: a server build without them behaves as if everyone were a guest.
function auth.accountOf(pid)
  if type(MP.IsPlayerGuest) == 'function' then
    local ok, guest = pcall(MP.IsPlayerGuest, pid)
    if ok and guest == true then return nil end
  end
  if type(MP.GetPlayerIdentifiers) ~= 'function' then return nil end
  local ok, ids = pcall(MP.GetPlayerIdentifiers, pid)
  if not ok or type(ids) ~= 'table' or ids.beammp == nil then return nil end
  local id = tostring(ids.beammp)
  return id ~= '' and id or nil
end

-- A config.json list as kept: trimmed strings, whole numbers as digits. Nil
-- for anything that is not a list, which keeps the one in force.
function auth.cleanList(v, key)
  if type(v) ~= 'table' then
    if v ~= nil then
      print('[PhoenixRM] config.json: ' .. key .. ' must be a list of BeamMP names or ids, ignored')
    end
    return nil
  end
  local out = {}
  for _, e in ipairs(v) do
    if type(e) == 'number' and e == math.floor(e) then e = string.format('%.0f', e) end
    if type(e) == 'string' then e = e:match('^%s*(.-)%s*$') end
    if type(e) == 'string' and e ~= '' then
      out[#out + 1] = e
    else
      print('[PhoenixRM] config.json: ' .. key .. ' has an entry that is not a name or id, skipped')
    end
  end
  return out
end

function auth.listed(list, account, lname)
  for _, e in ipairs(list) do
    if e == account or e:lower() == lname then return true end
  end
  return false
end

-- The tier this connection's account is listed at, or nil. Admin wins.
function auth.accountRole(pid)
  local account = auth.accountOf(pid)
  if not account then return nil end
  local lname = tostring(MP.GetPlayerName(pid) or ''):lower()
  if lname == '' then lname = nil end
  if auth.listed(CFG.admins, account, lname) then return auth.ADMIN end
  if auth.listed(CFG.moderators, account, lname) then return auth.MOD end
  return nil
end

-- Sign a listed account in, or up from moderator to admin. Never after Log out
-- on this connection. The role granted, or nil for no change.
function auth.grantAccount(pid)
  local have = authenticatedPlayers[pid]
  if have == auth.ADMIN or auth.declined[pid] then return nil end
  local role = auth.accountRole(pid)
  if not role or role == have then return nil end
  authenticatedPlayers[pid] = role
  print('[PhoenixRM] ' .. role .. ' signed in by BeamMP account: '
    .. tostring(MP.GetPlayerName(pid) or pid) .. ' (' .. tostring(auth.accountOf(pid)) .. ')')
  return role
end

-- Guard on every admin handler. The refusal is ANSWERED (RM_LoginResult
-- lapsed): session ids are reused, so a reconnect drops auth here while the
-- client's cached flag shows dead admin controls.
local function requireAuth(pid)
  if authenticatedPlayers[pid] then return true end
  print('[PhoenixRM] Ignored admin command from unauthenticated player ' .. tostring(pid))
  MP.TriggerClientEvent(pid, 'RM_LoginResult', Util.JsonEncode({
    success = false, lapsed = true,
  }))
  return false
end

-- The full-tier guard. Answered on RM_Denied, NOT RM_LoginResult, which would
-- log a moderator out of a session they are legitimately in.
function auth.requireFull(pid)
  if not requireAuth(pid) then return false end
  if auth.isFull(pid) then return true end
  print('[PhoenixRM] Refused an admin-only command from moderator '
    .. (MP.GetPlayerName(pid) or tostring(pid)))
  MP.TriggerClientEvent(pid, 'RM_Denied', Util.JsonEncode({
    reason = 'That needs the admin password: a moderator cannot change '
      .. 'passwords, choose where results are saved, turn online features on '
      .. 'or off, clear the results or lap records, end a cup, or delete a layout.',
  }))
  return false
end

local function newRecord(pid)
  return {
    id         = pid,
    name       = MP.GetPlayerName(pid) or ('Player ' .. pid),
    -- Admin-assigned display name; nil shows the real one.
    alias      = nil,
    -- waiting | qualifying | gridded | racing | finished | dsq | dnf
    status     = 'waiting',
    -- Self-declared spectator: the only way out of the field. Mirrored into the
    -- identity registry, so it survives the online purge.
    spectating = false,
    gridPos    = nil,        -- locked-in starting position (Generate Grid)
    customGrid = nil,        -- slot the admin pinned this driver to (custom mode)
    qualiBest  = nil,        -- best qualifying lap (seconds)
    qualiLaps  = 0,          -- timed qualifying laps completed this session
    -- Still owes the out lap: the next crossing starts timing. Per driver: the
    -- field is spread round the circuit.
    outLap     = false,
    raceBest   = nil,        -- best race lap (seconds)
    -- The broadcast feed (client feed.lua): the last lap's time (nil when it set
    -- none: the standing start, a cut lap) and the crossing it was completed on,
    -- which tells a new lap from the same time twice.
    lastLap    = nil,
    lastLapOn  = nil,
    currentLap = 0,          -- lap the driver is currently on (1-based once racing)
    lapsLed    = 0,          -- laps this driver crossed the line first on
    finishTime = nil,        -- server race clock at final-lap completion
    -- Laps completed when classified, and whether that was at the line (false:
    -- taken where it stood when the race closed). Set by retireDriver.
    lapsDone   = nil,
    atLine     = nil,
    -- Laps behind the leader and behind the car ahead, by track position.
    down       = nil,
    idown      = nil,
    resets     = 0,          -- vehicle resets consumed this session
    resetsBlocked = 0,       -- resets refused after the allowance ran out
    ghosts     = 0,          -- reset ghosts armed this session (audit trail)
    pitStops   = 0,          -- pit stalls used this session
    -- Mandatory pit stops: stops counted (one per lap), the lap of the last
    -- counted one, seconds added at the flag for missing ones (the 'time'
    -- rule), and short of them at the flag (the 'dsq' rule).
    pitCounted = 0,
    pitLastLap = nil,
    pitStopPenalty = 0,
    pitStopsShort = nil,
    holdCorrections = 0,     -- times this car was pulled back onto its grid slot
    holdCorrectedAt = nil,   -- race.time of the last correction (rate limiting)
    jokerTaken = 0,          -- completed runs of the joker route this race
    jokerLap   = nil,        -- lap the joker route was taken on
    jokerDue   = nil,        -- runs owed when not 1: 2 after a jump start ruled so
    jumped     = nil,        -- free start: true (seen, ruled at GO) | 'ruled'
    -- CHECKPOINT SKIPS this session (race.resetSkips). Zero goes out as nil.
    checkpointWarningsUsed = 0,  -- warnings spent of checkpointSkipWarningsAllowed
    penaltySeconds = 0,      -- added to finishTime in the classification
    liftOwed   = 0,          -- lift-off units still to serve (liftSeconds each)
    checkpointSkips = 0,     -- checkpoints skipped, warned or penalised (results)
    -- Seconds the skip rule itself put on the time (a skip, a lift turned into
    -- time); only grows. The client announces a skip off this, never off
    -- penaltySeconds, which race control, a jump start, a joker, a black flag
    -- and a reset add to as well.
    cutPen     = 0,
    liftDeadline = nil,      -- race.time an owed lift converts to time; not sent
    liftWindowLeft = nil,    -- seconds of it left, for the board (RM_Tick)
    liftFrom   = nil,        -- race.time the lift being served became due; not sent
    liftsServed = 0,         -- results file
    liftsConverted = 0,      -- results file
    -- Penalty seconds served in a pit stall (checkpointSkipPitServe).
    penaltyServed = 0,       -- seconds taken off penaltySeconds by stops
    pitServeBy = nil,        -- 'required': the last lap a stop may be made on
    pitMissed  = nil,        -- 'required': true once that lap passed unserved
    pitStopAt  = nil,        -- race.time the current stop began; not sent
    pitServing = nil,        -- penalty seconds owed when it began; not sent
    -- THE RESET PENALTY (race.resetPenaltyFor). Zero goes out as nil.
    resetPen   = 0,          -- reset penalty seconds on the time, this race
    resetOwed  = 0,          -- of those, still to serve under the reset rule
    resetServeBy = nil,      -- 'required': the last lap a stop may be made on
    resetRecent = nil,       -- penalties a caution call may take back; not sent
    resetTail  = nil,        -- under caution: placed at the tail, not there yet
    cautionTail = nil,       -- sent to the tail this caution, there or not; not sent
    resetTailDue = nil,      -- to the tail once its caution place is set; not sent
    -- A BLACK FLAG out (race.raiseBlack). nil when there is none; blackFlag 0
    -- is a flag too (the usual stop and nothing more).
    blackFlag  = nil,        -- seconds a stop holds on top of the usual one
    blackBy    = nil,        -- the last lap a stop counts on
    blackWhy   = nil,        -- why, for the driver and the board
    blackStopAt = nil,       -- race.time the stop serving it began; not sent
    blackServing = nil,      -- its seconds when that stop began; not sent
    blackStopCount = nil,    -- blackFlags raised when that stop began; not sent
    cutLaps    = 0,          -- race laps with a skip on them (no time, results)
    qualiCutLaps = 0,        -- the same in qualifying, kept with qualiBest
    cutOnLap   = nil,        -- lap a skip was reported on (RM_onLap's cross-check)
    skipSeen   = nil,        -- { ['lap:to'] = true }: one report per crossing
    -- Where this driver locked under the caution, stamped at their own crossing:
    --   cautionDown  laps down on the leader (0 = lead lap), compared FIRST
    --   cautionPos   order back to the line within that
    -- nil while racing back, or for a later joiner (sorted live behind).
    cautionPos = nil,
    cautionDown = nil,
    -- The blue flag, recomputed per broadcast (nil for all under a caution):
    --   blue     a car a lap or more up is close behind: let them by
    --   lapping  the car close ahead is a lap or more down
    blue       = nil,
    lapping    = nil,
    -- Last broadcast's `blue`, for the hysteresis, and race.time it last went
    -- down, for the rearm. Not sent.
    blueWas    = nil,
    blueDownAt = nil,
    -- The heat program per driver, mirrored into the identity registry so a
    -- dropout between heats keeps a transfer earned.
    heat        = nil,       -- which heat this driver was drawn into
    heatPos     = nil,       -- where they finished it
    transferred = nil,       -- true once they took a transfer spot out of it
    -- Joined mid-session: not a participant, ghosted until the next grid.
    bystander  = nil,
    outReason  = nil,        -- why this driver is dnf/dsq (results + UI text)
    -- Where a retirement classifies, and where it was running when it stopped
    -- (the live order drops a stopped car to the bottom at once).
    dnfPos     = nil,      -- where a retirement CLASSIFIES: behind the field
    heldPos    = nil,      -- the place it was running in when it stopped
    -- Live position tracking (see the "Running order" section below).
    position   = nil,        -- current place in the running order (1 = leader)
    cpCleared  = 0,          -- checkpoints passed on the current lap
    distNext   = nil,        -- meters from the car to the next checkpoint center
    -- Split timing: [lap][checkpoint] = race.time reached, and the last stamp.
    splits     = nil,        -- built lazily by progress.record
    lineAt     = nil,        -- race.time of the last line crossing; not sent
    splitLap   = nil,
    splitCp    = nil,
    -- Gap to the leader and interval to the car ahead, at THIS driver's last
    -- checkpoint (assignPositions). nil when there is nothing honest to say.
    gap        = nil,
    intv       = nil,
    -- Module 4: the last declared configuration and the ruling, recorded even
    -- when not enforcing. carOk is THREE-VALUED: true approved, false not on
    -- the list, nil nothing to say (never an offender).
    carOk       = nil,
    carSig      = nil,   -- model + parts + tuning
    carPartsSig = nil,   -- model + parts, the half 'parts' mode matches on
    carLabel    = nil,   -- what to call it in the audit
    carGame     = nil,   -- BeamNG build, for the version-skew message
    -- Class, from the Garage List entry the car matches; nil is unclassified.
    class       = nil,
    -- Place within the class, nil when no class is in use.
    classPos    = nil,
  }
end

-- ---------------------------------------------------------------------------
-- Live progress: the checkpoint telemetry, and the splits built out of it
-- ---------------------------------------------------------------------------
-- One table for both, for the locals ceiling.
local progress = {}

-- Wipe a driver's telemetry when their lap state restarts. NOT the splits: this
-- runs every lap, and the splits belong to the session (cleared at grid and GO).
-- `crossing`: only the lap turned over. A pit lane can run through the line, so
-- a car in it is still in it.
function progress.clear(rec, crossing)
  rec.cpCleared = 0
  rec.distNext  = nil
  if not crossing then rec.pitLane, rec.pitStopped = nil, nil end
end

-- Laps completed. A running car's currentLap is the lap it is ON; a classified
-- car carries the count it was classified on.
function progress.lapsDone(rec)
  if rec.lapsDone then return rec.lapsDone end
  local n = rec.currentLap or 0
  if rec.finishTime then return n end
  return n > 0 and n - 1 or 0
end

-- Is `a` further round its lap than `b` is round its own? A car that took the
-- flag is AT the line, the least way round. No distance reported sorts behind.
function progress.furtherRound(a, b)
  local ca = a.atLine and 0 or (a.cpCleared or 0)
  local cb = b.atLine and 0 or (b.cpCleared or 0)
  if ca ~= cb then return ca > cb end
  local da = (not a.atLine and a.distNext) or math.huge
  local db = (not b.atLine and b.distNext) or math.huge
  return da < db
end

-- Whole laps `rec` is behind `ahead` on the road. One more lap on the counter
-- is not a lap down: the leader crossing the line puts nobody a lap down until
-- it is strictly past them.
function progress.lapsBehind(ahead, rec)
  if not ahead or ahead == rec then return 0 end
  local d = progress.lapsDone(ahead) - progress.lapsDone(rec)
  if d <= 0 then return 0 end
  -- Two cars home are level round the lap, and classified on their laps.
  if ahead.atLine and rec.atLine then return d end
  if not progress.furtherRound(ahead, rec) then d = d - 1 end
  return d
end

-- ---------------------------------------------------------------------------
-- Split timing: when each driver reached each checkpoint
-- ---------------------------------------------------------------------------
-- A gap to the leader is a subtraction of race.time stamps at the same
-- checkpoint: one server clock, nothing estimated, and immune to branch gates.
-- Nested per lap (slotCount can be 0 for an unsaved route). BACKFILLED ON A
-- JUMP: the leader's stamp at the follower's checkpoint is looked up, so one
-- hole blanks the whole gap column; a driver reporting CP 4 after CP 2 passed 3
-- no later than now.
function progress.record(rec, lap, cp)
  if not rec.splits then rec.splits = {} end
  local onLap = rec.splits[lap]
  if not onLap then onLap = {}; rec.splits[lap] = onLap end
  onLap[cp] = race.time
  -- Kept explicitly: a finisher's currentLap stays put while their last split
  -- is the flag.
  rec.splitLap, rec.splitCp = lap, cp
  -- Back to the start of this lap only.
  for k = cp - 1, 0, -1 do
    if onLap[k] then break end
    onLap[k] = race.time
  end
end

-- The time a FINISHER is classified on: the flag, plus any checkpoint-skip
-- penalty. Finishers only (raceOrderLess, the results file, Discord); never
-- the on-road order, the gaps or the blue flag.
function progress.flagTime(rec)
  return rec.finishTime + (rec.penaltySeconds or 0) + (rec.pitStopPenalty or 0)
end

-- A new session's checkpoint-skip tallies: Generate Grid (both kinds of
-- driver) and GO. `quali` also clears qualifying's cut laps, which belong to
-- qualiBest and so are cleared where it is.
function race.resetSkips(rec, quali)
  rec.checkpointWarningsUsed = 0
  rec.penaltySeconds = 0
  rec.liftOwed = 0
  rec.checkpointSkips = 0
  rec.cutPen = 0
  rec.liftDeadline, rec.liftWindowLeft, rec.liftFrom = nil, nil, nil
  rec.liftsServed, rec.liftsConverted, rec.liftsToBlack = 0, 0, 0
  rec.blackFlags, rec.blackServed, rec.blackConverted = 0, 0, 0
  rec.penaltyServed, rec.pitServeBy, rec.pitMissed = 0, nil, nil
  rec.pitStopAt, rec.pitServing = nil, nil
  rec.resetPen, rec.resetOwed, rec.resetServeBy, rec.resetRecent = 0, 0, nil, nil
  rec.cutLaps = 0
  rec.cutOnLap, rec.skipSeen = nil, nil
  race.dropBlack(rec)
  if quali then rec.qualiCutLaps = 0 end
end

-- Take a black flag down without a ruling: a new session, a retirement.
function race.dropBlack(rec)
  rec.blackFlag, rec.blackBy, rec.blackWhy = nil, nil, nil
  rec.blackStopAt, rec.blackServing, rec.blackStopCount = nil, nil, nil
end

-- ---------------------------------------------------------------------------
-- Display aliases (presentation only -- NEVER a key)
-- ---------------------------------------------------------------------------
-- No stable identity exists (session ids are recycled, guest names regenerate),
-- so an alias lives ON THE PLAYER RECORD, never in a side table keyed by id.
-- Never a lookup key: only displayName reads it.
local MIN_ALIAS_LEN = 3
local MAX_ALIAS_LEN = 20    -- results file pads the Driver column to 22
-- Names nobody may take (posing as staff). Case-insensitive.
local RESERVED_ALIASES = {
  ['admin'] = true, ['server'] = true, ['host'] = true, ['console'] = true,
  ['system'] = true, ['racemanager'] = true, ['race manager'] = true,
  ['phoenixrm'] = true, ['phoenix race manager'] = true, ['prm'] = true,
}

-- Alias for any record with a player id. The derby's own records resolve
-- through the racing record, so a mid-derby rename shows at once.
local function aliasOf(rec)
  if not rec then return nil end
  if rec.alias then return rec.alias end
  local owner = rec.id and players[rec.id]
  -- Only the same driver's: the id may have been given out again.
  return owner and owner.name == rec.name and owner.alias or nil
end

-- Alias if set, else the real name; never nil or empty.
local function displayName(rec)
  if not rec then return '?' end
  return aliasOf(rec) or rec.name
end

-- Cleaned alias, or nil and a reason. ASCII only: the results file pads columns
-- with %-22s, which counts bytes, so a multi-byte character misaligns rows.
local function sanitizeAlias(raw)
  if type(raw) ~= 'string' then return nil, 'not a string' end
  local s = raw:gsub('%s+', ' '):gsub('^%s', ''):gsub('%s$', '')
  if s == '' then return nil, 'empty' end
  if s:find('[^%w %-%_%.]') then
    return nil, 'letters, digits, spaces and - _ . only'
  end
  if #s < MIN_ALIAS_LEN then return nil, 'at least ' .. MIN_ALIAS_LEN .. ' characters' end
  if #s > MAX_ALIAS_LEN then return nil, 'at most ' .. MAX_ALIAS_LEN .. ' characters' end
  local lower = s:lower()
  if RESERVED_ALIASES[lower] then return nil, '"' .. s .. '" is reserved' end
  if lower:find('^guest') then return nil, 'cannot start with "guest"' end
  return s
end

-- Taken as somebody's alias OR real name? exceptAccount skips that BeamMP
-- account's own records: one left offline by a reconnect still holds the name.
-- And whose it is: somebody connected before somebody who has gone.
local function aliasInUse(candidate, exceptPid, exceptAccount)
  local lower, by = candidate:lower(), nil
  for pid, rec in pairs(players) do
    if pid ~= exceptPid and not (exceptAccount and rec.account == exceptAccount)
        and ((rec.alias and rec.alias:lower() == lower) or (rec.name and rec.name:lower() == lower)) then
      by = rec
      if race.isHere(rec) then break end
    end
  end
  return by ~= nil, by
end

-- ---------------------------------------------------------------------------
-- Player identity registry
-- ---------------------------------------------------------------------------
-- `players` is rebuilt per session; the display name, the sit-out decision,
-- heat and class live here so they survive it. Keyed by player id, handed back
-- only when the guest NAME still matches (ids are recycled), so a stranger
-- inheriting the id starts clean.
local identities = {}   -- [pid] = { name = <guest name>, alias = ..., spectating = bool }

-- Every player id goes through here: MP.GetPlayers() keys may not compare equal
-- to ours, which once purged a whole opted-in grid as "not online".
local function pidKey(id)
  local n = tonumber(id)
  if not n then return nil end
  return math.floor(n)
end

-- Connected players, keyed exactly the way every record in `players` is.
local function onlinePlayers()
  local out = {}
  local raw = MP.GetPlayers()
  if type(raw) ~= 'table' then return out end
  for id, name in pairs(raw) do
    local key = pidKey(id)
    if key then
      out[key] = name or MP.GetPlayerName(key) or ('Player ' .. key)
    end
  end
  return out
end

-- Is this record's driver connected? By name too: an id is given out again as
-- soon as somebody starts to connect, long before their join event.
function race.isHere(rec, online)
  local name = (online or onlinePlayers())[rec.id]
  return name ~= nil and (type(name) ~= 'string' or name == rec.name)
end

-- An id for a driver who has gone, once theirs is given out again. Far above
-- any connection's, and never below 0: -1 is everybody to BeamMP.
race.SPARE_IDS = 100000
race.spareIds = race.SPARE_IDS
function race.spareId()
  race.spareIds = race.spareIds + 1
  return race.spareIds
end

-- ---------------------------------------------------------------------------
-- NO CAR, NO GRID
-- ---------------------------------------------------------------------------
-- A player with no car spawned is left out of every field that forms (grid,
-- qualifying, derby, drag, heat draw) unless an admin added them. Three flags
-- on the record, none of which makes isEntrant ask BeamMP (it runs per
-- broadcast):
--   noCar       no car right now: set on a new record, refreshed by every
--               selection (race.refreshCars), kept current by the spawn and
--               delete events
--   adminEntry  an admin's Add: in the field with or without a car, until they
--               leave (in the identity registry, so a wipe keeps it)
--   leftOff     the grid or session in hand formed without them. A car
--               spawned later does NOT put them in: they press Join, or an
--               admin places them. Until then they are on no board
-- A slot already handed out is never taken back over a car: deleting and
-- respawning on the grid keeps it. On `race`: the locals ceiling.

-- Does this connection have a car spawned? BeamMP's own list, so it needs
-- nothing from the client. A unicycle (BeamMP's walking mode) is not a car.
-- FAILS OPEN: a server build without the call, or one that errors, counts
-- everyone as in a car, as before the rule existed. `ignoreVid`: a car being
-- deleted, which the list may still hold.
race.hasCar = function (pid, ignoreVid)
  if type(MP.GetPlayerVehicles) ~= 'function' then return true end
  local ok, cars = pcall(MP.GetPlayerVehicles, pid)
  if not ok then return true end
  if type(cars) ~= 'table' then return false end
  local skip = tonumber(ignoreVid)
  for vid, data in pairs(cars) do
    if skip == nil or tonumber(vid) ~= skip then
      local model = type(data) == 'string' and data:match('"jbm"%s*:%s*"([^"]*)"') or nil
      if model ~= 'unicycle' then return true end
    end
  end
  return false
end

-- Out of the field for want of a car: none, and no admin put them in.
race.carOut = function (rec)
  return rec ~= nil and rec.noCar == true and not rec.adminEntry
end

-- On no board: not in this field and never joined it (left off for want of a
-- car, or car-less). A spectator keeps its own label. The row still goes out,
-- after the board and with no place: each client reads its own.
race.unlisted = function (rec)
  return rec.status == 'waiting' and not rec.spectating
    and (rec.leftOff == true or race.carOut(rec))
end

-- The car of every record, from BeamMP, before a field is picked.
race.refreshCars = function ()
  for id, rec in pairs(players) do
    rec.noCar = (not race.hasCar(id)) or nil
  end
end

-- The stored identity for this connection, cleared when the name no longer
-- matches (somebody else holds the id).
local function identityFor(pid, name)
  local ident = identities[pid]
  if not ident then return nil end
  if name and ident.name and ident.name ~= name then
    if ident.alias then
      print(string.format('[PhoenixRM] Session id %d reused (%s -> %s): display name "%s" dropped',
        pid, tostring(ident.name), tostring(name), ident.alias))
    end
    identities[pid] = nil
    -- Their heat and their time are still theirs when they are back (race.giveBack).
    if ident.heat or ident.qualiRec then identities[race.spareId()] = ident end
    return nil
  end
  return ident
end

-- Write the durable half of a record back, from everywhere it can change.
local function rememberIdentity(rec)
  if not rec or not rec.id then return end
  -- On an id of their own (race.spareId) only a heat or a time is kept: nothing
  -- else is looked for by name, and the ids are never given out again.
  if rec.id > race.SPARE_IDS and not rec.heat and not rec.qualiRec then return end
  identities[rec.id] = {
    name   = rec.name,
    alias  = rec.alias,
    spectating = rec.spectating == true,
    -- Heat and class ride here too: Generate Grid purges offline records, and a
    -- driver reconnecting between sessions must keep their heat, transfer and
    -- class.
    heat        = rec.heat,
    heatPos     = rec.heatPos,
    class       = rec.class,
    transferred = rec.transferred,
    -- The record their qualifying is on, once it is over (finishSession): a
    -- driver waiting for the grid has none kept for them.
    qualiRec    = rec.qualiRec,
    -- The car's name, for lap records: a client only declares it on a change.
    car         = rec.carLabel,
    -- BeamMP account (nil for a guest), read once at join.
    account     = rec.account,
    -- An admin's Add (race.carOut): kept across a wipe of `players`, dropped
    -- when they disconnect (RM_onPlayerDisconnect).
    adminEntry  = rec.adminEntry,
  }
end

-- A driver back, or a guest named as they were: their heat, their transfer and
-- their qualifying come with them, off whatever id. MOVED, not copied: a copy left
-- behind would be out of date by the next heat. Not while the record they left is
-- still in the session, or both would be listed.
function race.giveBack(rec)
  local alias, given = rec.alias and rec.alias:lower(), false
  for id, o in pairs(identities) do
    if not players[id] and (o.name == rec.name or (alias and o.alias and o.alias:lower() == alias)) then
      if o.heat and rec.heat == nil then
        rec.heat, rec.heatPos, rec.transferred = o.heat, o.heatPos, o.transferred
        o.heat, o.heatPos, o.transferred = nil, nil, nil
        given = true
      end
      if o.qualiRec and not rec.qualiRec then
        local q = o.qualiRec
        rec.qualiBest, rec.qualiLaps, rec.qualiCutLaps = q.qualiBest, q.qualiLaps, q.qualiCutLaps
        rec.qualiRec, o.qualiRec = q, nil
        given = true
      end
      if id > race.SPARE_IDS then identities[id] = nil end
    end
  end
  if given then rememberIdentity(rec) end
end

-- A new draw, or no heats: what a driver who has gone was drawn in is no more.
function race.forgetHeats()
  for id, o in pairs(identities) do
    o.heat, o.heatPos, o.transferred = nil, nil, nil
    if id > race.SPARE_IDS and not o.qualiRec then identities[id] = nil end
  end
end

-- Nobody's qualifying any more: a new one, a Reset, another map. An old time must
-- not seed a grid. `gone`: those here keep theirs.
function race.forgetQuali(gone)
  for id, o in pairs(identities) do
    o.qualiRec = nil
    if id > race.SPARE_IDS and not o.heat then identities[id] = nil end
  end
  for _, rec in pairs(players) do
    if not gone or rec.away then
      rec.qualiBest, rec.qualiLaps, rec.qualiCutLaps, rec.qualiRec = nil, 0, 0, nil
    end
  end
end

-- Seconds after qualifying that a driver who has left can come back to their
-- time: an evening. A server nobody restarts has another one tomorrow.
race.QUALI_KEPT = 6 * 3600

-- Put the whole field back in (Reset Session): clears every sit-out, on both the
-- record and the registry. Display names stay.
local function clearEntries()
  for _, ident in pairs(identities) do
    ident.spectating = false
  end
  for _, rec in pairs(players) do
    rec.spectating = false
  end
end

local function ensurePlayer(pid)
  pid = pidKey(pid)
  if not pid then return nil end
  if not players[pid] then
    local rec = newRecord(pid)
    -- A known connection inherits its identity: the record is disposable.
    local ident = identityFor(pid, rec.name)
    if ident then
      rec.alias  = ident.alias
      rec.spectating = ident.spectating == true
      rec.heat        = ident.heat
      rec.heatPos     = ident.heatPos
      rec.class       = ident.class
      rec.transferred = ident.transferred
      rec.carLabel    = ident.car
      rec.account     = ident.account
      rec.adminEntry  = ident.adminEntry
    end
    race.giveBack(rec)
    -- Whether they have a car, from BeamMP: a fresh joiner has none.
    rec.noCar = (not race.hasCar(pid)) or nil
    players[pid] = rec
    rememberIdentity(rec)
  end
  return players[pid]
end

-- Forward declaration: entry changes refresh the derby panel's field size.
local derbyEntryListChanged
-- "Is a derby running?", for the racing side, without reaching into derby
-- state. On `race`, like the hooks below (the locals ceiling).
race.derbyUnderWay = function () return false end
-- The drag ladder's hooks on `race`, all inert by default, so a drag.lua that
-- fails to load costs the drag tab only:
--   dragUnderWay     a pass is on the strip (no racing grid onto it)
--   dragEntryChanged the entry list moved
--   dragWarm         boot-time load of a half-run ladder
race.dragUnderWay    = function () return false end
-- A derby being called takes a late entrant (an admin's Add). Inert until the
-- derby installs its own.
race.derbyLateEntry  = function () return false end
race.dragEntryChanged = function () end
race.dragWarm        = function () end
race.dragSetCupHooks = function () end
-- Reads the joining connection's BeamMP account and reattaches its roster entry.
-- Inert until the roster installs, on `race` for the locals ceiling.
race.rosterOnJoin    = function () end

-- Forward declarations for the roster and cup at the bottom of the file (they
-- need the JSON codec and layout directory defined below):
--   rosterRemember / rosterUnbind / rosterEntryFor   bind, unbind, look up
-- Guest names prove nothing, so a guest is bound by an admin only. A BeamMP
-- account an admin has bound once is recognized on join (race.rosterOnJoin).
--   cupOnSessionComplete / cupOnDragComplete / cupOnDerbyComplete   score a
--     finished session; each hands over a classification, never module state
--   cupResultsLines   the banked round as results-file lines (nil with no cup)
local rosterRemember, rosterUnbind, rosterEntryFor
local rosterBindTo, rosterList, rosterForget
--   cupSeasonPoints(rec)  championship total, for the heat draw
local cupOnSessionComplete, cupOnDerbyComplete, cupResultsLines, cupSeasonPoints
local cupOnDragComplete
-- Boot-time cache warm. Both modules live in do-blocks, so only these names
-- cross out.
local rosterWarm, cupWarm

-- ---------------------------------------------------------------------------
-- Race entry list
-- ---------------------------------------------------------------------------
-- EVERYONE IN A CAR RACES UNLESS THEY SPECTATE. No car spawned is out too,
-- unless an admin added them (race.carOut). A heat is an ordinary race run by a
-- subset of the field, and this is the whole of what makes that true: during a
-- heat (heatCount > 0, heatCurrent > 0) only that heat's drivers are entrants.
-- QUALIFYING IS NEVER SPLIT: the draw is made from its times.
local function isEntrant(rec)
  if not rec then return false end
  if rec.spectating then return false end
  if race.carOut(rec) then return false end
  if race.heatCount > 0 and race.heatCurrent > 0 and race.sessionKind == 'race' then
    return rec.heat == race.heatCurrent
  end
  return true
end

local function entrantCount()
  local n = 0
  for _, rec in pairs(players) do
    if isEntrant(rec) then n = n + 1 end
  end
  return n
end

-- In the field now, for the derby and drag: a connection with no record yet
-- (their join handlers run before ours) is in if it has a car.
race.inField = function (id)
  local rec = players[id]
  if rec then return isEntrant(rec) end
  return race.hasCar(id)
end

local function decodeNumber(rawData, field)
  if type(rawData) ~= 'string' or rawData == '' then return nil end
  local ok, data = pcall(Util.JsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return nil end
  local n = tonumber(data[field])
  return n
end

local function decodeString(rawData, field)
  if type(rawData) ~= 'string' or rawData == '' then return nil end
  local ok, data = pcall(Util.JsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return nil end
  local v = data[field]
  if v == nil then return nil end
  return tostring(v)
end

-- ---------------------------------------------------------------------------
-- Running order (live positions)
-- ---------------------------------------------------------------------------
-- Classification bucket for the live table and results: finishers, running,
-- excluded (joker), DNF.
local function classRank(rec)
  if rec.status == 'dnf' then return 3 end
  if rec.status == 'dsq' then return 2 end
  if rec.finishTime then return 0 end
  return 1
end

-- The live running order between two circulating drivers:
--   1. Laps completed (the SERVER's counter, so no client can invent a lap)
--   2. Checkpoints cleared on the current lap
--   3. Distance to the next checkpoint (client-measured), shorter ahead
-- Laps down on the caution lap, or nil before the caution is official: the stamp
-- once locked, else the same arithmetic live (they agree, so the board does not
-- jump as cars lock). Clamped at zero.
local function cautionDownOf(rec)
  if rec.cautionDown then return rec.cautionDown end
  if not race.cautionLap then return nil end
  local d = race.cautionLap - (rec.currentLap or 0)
  if d < 0 then d = 0 end
  return d
end

local function raceOrderLess(a, b)
  local ra, rb = classRank(a), classRank(b)
  -- LAPS FIRST ONCE A CAR IS HOME. A lapped car crossing the line after the
  -- winner, or one classified where it stood, must never outrank a car that
  -- completed more laps; the order it was flagged in comes second. Not under a
  -- caution: the frozen order can disagree with the lap counts, and mixing the
  -- two rules makes the sort inconsistent (finishers then simply lead).
  if not race.caution and ra <= 1 and rb <= 1 and (ra == 0 or rb == 0) then
    local la, lb = progress.lapsDone(a), progress.lapsDone(b)
    if la ~= lb then return la > lb end
    if (a.atLine == true) ~= (b.atLine == true) then return a.atLine == true end
    if a.atLine then
      -- On the flag PLUS any checkpoint-skip penalty (both home on the same
      -- laps here, so a penalty never drops a car behind one with fewer).
      local ta, tb = progress.flagTime(a), progress.flagTime(b)
      if ta ~= tb then return ta < tb end
      -- Home on the same tick: the order the crossings reached the server.
      return (a.finishSeq or 0) < (b.finishSeq or 0)
    end
    if ra ~= rb then return ra < rb end
    -- Neither took the flag: where each stood.
    if progress.furtherRound(a, b) then return true end
    if progress.furtherRound(b, a) then return false end
    return (a.gridPos or math.huge) < (b.gridPos or math.huge)
  end
  if ra ~= rb then return ra < rb end
  -- Drivers excluded after finishing are ordered by the flag.
  if ra == 2 and a.finishTime and b.finishTime
      and progress.flagTime(a) ~= progress.flagTime(b) then
    return progress.flagTime(a) < progress.flagTime(b)
  end
  -- THE CAUTION ORDER, first for cars still circulating, so closing up under
  -- yellow (as told) gains no places:
  --   1. LAPS DOWN at the caution lap: lapped cars behind the whole lead lap.
  --   2. Order back to the line within that; a car not back yet sorts behind,
  --      ranked live against the others still racing back.
  -- After the finisher rules: a driver home before the yellow is classified by
  -- their finish.
  if race.caution then
    local da, db = cautionDownOf(a), cautionDownOf(b)
    if da and db and da ~= db then return da < db end
    local pa, pb = a.cautionPos, b.cautionPos
    if pa and pb then
      if pa ~= pb then return pa < pb end
    elseif pa ~= pb then
      return pa ~= nil
    end
  end
  -- 1. Laps completed.
  if a.currentLap ~= b.currentLap then return a.currentLap > b.currentLap end
  -- 2. Checkpoints cleared on the current lap.
  local ca, cb = a.cpCleared or 0, b.cpCleared or 0
  if ca ~= cb then return ca > cb end
  -- 3. Distance to the next checkpoint (none reported sorts behind).
  local da, db = a.distNext or math.huge, b.distNext or math.huge
  if da ~= db then return da < db end
  -- Stable fallbacks: laps led, then the starting grid.
  if a.lapsLed ~= b.lapsLed then return a.lapsLed > b.lapsLed end
  return (a.gridPos or math.huge) < (b.gridPos or math.huge)
end

-- GAP (behind the leader) and INTERVAL (behind the car ahead), each measured at
-- THIS driver's last checkpoint: a subtraction off one clock, computed in the
-- position walk at no extra cost. Not in qualifying, where the order is the best
-- lap and the panel computes the gap from those.
function progress.delta(other, lap, cp, mine)
  if not other or other.splits == nil then return nil end
  local theirs = other.splits[lap]
  theirs = theirs and theirs[cp]
  if not theirs then return nil end
  local d = mine - theirs
  -- Negative is clamped to 0: the order changed since that checkpoint, and a
  -- minus sign under "behind" reads as a bug.
  if d < 0 then d = 0 end
  -- Three decimals: the stamp already carries the reporting client's ping.
  return math.floor(d * 1000 + 0.5) / 1000
end

-- Who is about to be lapped, and by whom. NOT read off the classification: a
-- lapped car sorts below the whole lead lap, while the car about to pass it is
-- near the top. Sorted by how far round the lap (checkpoints, then distance) is
-- TRACK order; where the car behind is on a higher lap, it is lapping. The gap
-- compares each driver's stamp on their OWN lap at the same checkpoint.
local function markBlueFlags(list)
  local track = {}
  for _, rec in ipairs(list) do
    -- Circulating cars that have reported a position.
    if (rec.status == 'racing') and rec.splitLap and rec.cpCleared then
      track[#track + 1] = rec
    end
  end
  table.sort(track, function (a, b)
    local ca, cb = a.cpCleared or 0, b.cpCleared or 0
    if ca ~= cb then return ca > cb end
    local da, db = a.distNext or math.huge, b.distNext or math.huge
    if da ~= db then return da < db end
    return (a.id or 0) < (b.id or 0)
  end)

  for i = 1, #track - 1 do
    local ahead, behind = track[i], track[i + 1]
    -- The car BEHIND on a higher lap: lapping, not racing.
    if (behind.currentLap or 0) > (ahead.currentLap or 0) then
      local cp    = behind.splitCp
      local onLap = behind.splits and behind.splits[behind.splitLap]
      local mine  = onLap and onLap[cp]
      -- The backmarker's stamp at that point on THEIR lap.
      local theirs = ahead.splits and ahead.splits[ahead.currentLap]
      theirs = theirs and theirs[cp]
      -- Subtracted here, not through progress.delta: negative means the lapping
      -- car is not behind at all, and clamping it to 0 would flag a pair drawing
      -- apart.
      local gap = (mine and theirs) and (mine - theirs) or nil
      -- Down a moment ago (the lapping car went by, or drew level and the
      -- order swapped): not lit again until blueFlagRearm has passed.
      local since = ahead.blueDownAt and (race.time - ahead.blueDownAt) or nil
      local resting = not ahead.blueWas and since ~= nil and since >= 0 and since < CFG.blueFlagRearm
      if gap and gap >= 0 and not resting then
        -- Wider to stay lit than to light. Off `blueWas`: assignPositions has
        -- already cleared `blue` for this pass.
        local band = ahead.blueWas and CFG.blueFlagClear or CFG.blueFlagWithin
        if gap <= band then
          ahead.blue    = true
          behind.lapping = true
        end
      end
    end
  end
end

local function assignPositions(list)
  local leader = list[1]
  local quali  = race.sessionKind == 'quali'
  -- Per-class positions: one walk of the already-sorted list, counting per
  -- class. Only when a class is in use.
  local seen = nil
  for _, rec in ipairs(list) do
    if rec.class then seen = {}; break end
  end
  for i, rec in ipairs(list) do
    rec.position = i
    if race.incidentsPlace and not race.standIn then race.incidentsPlace(rec) end
    rec.classPos = nil
    if seen and rec.class then
      -- DNFs and DSQs keep a class place, like an overall one.
      seen[rec.class] = (seen[rec.class] or 0) + 1
      rec.classPos = seen[rec.class]
    end
    rec.gap, rec.intv = nil, nil
    rec.down, rec.idown = nil, nil
    if not quali and i > 1 and rec.status ~= 'dnf' and rec.status ~= 'dsq' then
      rec.down  = progress.lapsBehind(leader, rec)
      rec.idown = progress.lapsBehind(list[i - 1], rec)
    end
    -- Cleared every pass so a flag never outlives what earned it; the old value
    -- is kept for the hysteresis.
    rec.blueWas = rec.blue
    rec.blue, rec.lapping = nil, nil
    -- A DNF or DSQ has no meaningful distance to anybody.
    if not quali and rec.status ~= 'dnf' and rec.status ~= 'dsq' and rec.splitLap then
      local lap, cp = rec.splitLap, rec.splitCp
      local onLap = rec.splits and rec.splits[lap]
      local mine  = onLap and onLap[cp]
      if mine then
        rec.gap  = progress.delta(leader, lap, cp, mine)
        rec.intv = progress.delta(list[i - 1], lap, cp, mine)
      end
    end
  end
  -- No blue flags in qualifying (no lapping), while neutralised, or with the
  -- switch off.
  local live = race.blueFlags and not quali and not race.caution and not race.cautionPending and not race.pacing
  if live then markBlueFlags(list) end
  -- When each flag went down, for the rearm: only one the racing put down. A
  -- caution or the switch clears them all, and the green is a fresh start.
  for _, rec in ipairs(list) do
    if not live then
      rec.blueDownAt = nil
    elseif rec.blueWas and not rec.blue then
      rec.blueDownAt = race.time
    end
  end
  return list
end

-- The driver fields that go over the wire (a fifth off the busiest message).
-- ANY field the UI reads off a driver row must be listed here, or it is nil in
-- the app; tests/ui_bindings_test.lua checks the template against this list.
local DRIVER_WIRE_FIELDS = {
  'id', 'name', 'alias', 'status', 'spectating',
  'gridPos', 'customGrid', 'position',
  'qualiBest', 'qualiLaps', 'outLap', 'raceBest', 'currentLap', 'lapsLed', 'cpCleared',
  'finishTime', 'resets', 'resetsBlocked',
  'jokerTaken', 'jokerLap', 'outReason', 'dnfPos', 'heldPos', 'bystander',
  -- Joker runs owed, nil unless a jump start made it 2 (each client reads its own).
  'jokerDue',
  -- Put in mid-session and still driving to the line (race.putIn); and a
  -- record whose driver has disconnected. nil otherwise.
  'joinOut', 'away',
  -- Laps down at the caution, and the cars this one passed under it and has
  -- not given back (names, or nil). inPack: held behind the safety car, or as
  -- Leader only's leader, the pace lap's too (race.packWatch); nil otherwise.
  'cautionDown', 'ucPassed', 'inPack',
  -- Laps back under the caution: owed until the car is at the tail, the car it
  -- must drop behind until then (OUT OF POSITION), and laps credited once there.
  -- pitRejoin: pitted under the caution and not back in the order yet.
  'lapsOwed', 'tailBehind', 'cautionCredited', 'pitRejoin',
  -- The blue flag, from both ends; each client reads its own row.
  'blue', 'lapping',
  -- The heat program per driver.
  'heat', 'heatPos', 'transferred',
  -- Class and class place, nil unless a class is in use.
  'class', 'classPos',
  -- Gap and interval, and laps down to the leader and to the car ahead.
  'gap', 'intv', 'down', 'idown',
  -- Garage List verdict, three-valued (see newRecord).
  'carOk',
  -- Checkpoint skips: warnings spent, penalty seconds, lift units owed and the
  -- seconds left to serve them. Zero goes out as nil (driverForWire).
  'checkpointWarningsUsed', 'penaltySeconds', 'liftOwed', 'liftWindowLeft',
  -- Of those seconds, the ones the skip rule added (newRecord): what the
  -- client's skip notice counts.
  'cutPen',
  -- Serving penalty seconds in the pits: served so far, the last lap a stop
  -- counts on, and a window missed. All nil until there is something to say.
  'penaltyServed', 'pitServeBy', 'pitMissed',
  -- The reset penalty: its seconds on the time, those still to serve and the
  -- last lap to serve them on, and a car dropping to the tail under caution.
  'resetPen', 'resetOwed', 'resetServeBy', 'resetTail',
  -- A black flag out: the stop's seconds, the last lap it counts on, and why.
  -- All nil while there is none (0 seconds is still a flag).
  'blackFlag', 'blackBy', 'blackWhy',
  -- The hit score (hits.lua), nil until this driver has one.
  'hit',
  -- The broadcast feed (client feed.lua): the last lap, the crossing it was
  -- completed on, and pit stops. Zero stops go out as nil (driverForWire).
  'lastLap', 'lastLapOn', 'pitStops',
  -- Mandatory pit stops: counted so far, and seconds added at the flag.
  'pitCounted', 'pitStopPenalty',
  -- Teams and car numbers (teams.lua): resolved per record in driverForWire,
  -- nil when unset, so a league without them sends nothing extra. pitStall is
  -- the driver's assigned stall (their own, else their team's); color the
  -- driver's own (clients fall back to the team's).
  'team', 'number', 'pitStall', 'color',
  -- No car, no grid (race.carOut): no car right now, and an admin's Add.
  -- `unlisted` (on no board: left off, or car-less, and never joined) and
  -- `joinable` (has a car now and can press Join) are worked out in
  -- driverForWire. The row still goes out: each client reads its own.
  'noCar', 'adminEntry', 'unlisted', 'joinable',
}

-- The projection buffer lives ON the record and is reused: no allocation per
-- broadcast.
local function driverForWire(rec)
  local wire = rec.wire
  if not wire then
    wire = {}
    rec.wire = wire
  end
  -- The team and number for this driver's name (memoized on the record).
  local teamOf = race.teamOf
  if teamOf then teamOf(rec) end
  for i = 1, #DRIVER_WIRE_FIELDS do
    local key = DRIVER_WIRE_FIELDS[i]
    wire[key] = rec[key]
  end
  -- The skip tallies are zero on nearly every row of nearly every race: nil
  -- leaves them out of the JSON (the app reads nil as 0), as ucPassed does.
  if wire.checkpointWarningsUsed == 0 then wire.checkpointWarningsUsed = nil end
  if wire.penaltySeconds == 0 then wire.penaltySeconds = nil end
  if wire.liftOwed == 0 then wire.liftOwed = nil end
  if wire.cutPen == 0 then wire.cutPen = nil end
  if wire.penaltyServed == 0 then wire.penaltyServed = nil end
  if wire.resetPen == 0 then wire.resetPen = nil end
  if wire.resetOwed == 0 then wire.resetOwed = nil end
  if wire.pitStops == 0 then wire.pitStops = nil end
  if wire.pitCounted == 0 then wire.pitCounted = nil end
  if wire.pitStopPenalty == 0 then wire.pitStopPenalty = nil end
  -- Driving to the line only while still in the session (a race closed on
  -- them leaves the flag on the record).
  if wire.joinOut and rec.status ~= 'racing' and rec.status ~= 'qualifying' then wire.joinOut = nil end
  -- Never on a board until they are in, and Join while a grid is called.
  local unlisted = race.unlisted(rec)
  wire.unlisted = unlisted or nil
  wire.joinable = (unlisted and rec.leftOff and not rec.noCar
    and race.phase == 'grid') or nil
  return wire
end

local function buildDrivers()
  local list, hidden = {}, nil
  for _, rec in pairs(players) do
    -- On no board (race.unlisted): no place, so the DNFs' numbers stay right.
    if race.unlisted(rec) then
      hidden = hidden or {}
      hidden[#hidden + 1] = rec
    else
      list[#list + 1] = rec
    end
  end
  if race.phase == 'qualifying' or race.phase == 'waiting' then
    -- Provisional grid order: fastest quali Best Lap first, no-time last.
    table.sort(list, function (a, b)
      local ta, tb = a.qualiBest, b.qualiBest
      if ta and tb then
        if ta ~= tb then return ta < tb end
      elseif ta ~= tb then
        return ta ~= nil  -- drivers with a time ahead of drivers without
      end
      return a.id < b.id
    end)
  else
    -- Race order (raceOrderLess).
    table.sort(list, raceOrderLess)
  end
  -- Positions are stamped on the REAL records, which the rest of the file reads.
  assignPositions(list)
  local wire = {}
  for i = 1, #list do wire[i] = driverForWire(list[i]) end
  -- After the board, placeless: sent because each client reads its own row
  -- (bystander ghosting, the Join banner).
  if hidden then
    table.sort(hidden, function (a, b) return a.id < b.id end)
    for _, rec in ipairs(hidden) do
      rec.position, rec.classPos = nil, nil
      rec.gap, rec.intv, rec.down, rec.idown = nil, nil, nil, nil
      rec.blue, rec.lapping, rec.blueWas, rec.blueDownAt = nil, nil, nil, nil
      wire[#wire + 1] = driverForWire(rec)
    end
  end
  return wire
end

-- Forward declarations for code defined far below its callers (a later local
-- would be a nil global here): the garage snapshot, audit, rejudge and removal.
local garageSnapshot
local garageAudit
local garageRejudge
local rejectVehicle

-- Results folder resolver, used by broadcastState (tests/scope_test.lua).
local resultsFolderPath

-- Assigned with the cup module far below; declared here because display-name
-- changes up here must refresh the roster view (a later local was a silent nil).
local broadcastCupState

-- Stamped into every state broadcast; clients drop unstamped ones (an outdated
-- copy of this plugin installed alongside).
local RM_PROTOCOL = 2

-- Build stamp, so the separately deployed halves can be compared at a glance (a
-- stale app.js silently ignores a missing scope function). It IS the released
-- package version. Bump it in ALL EIGHT places on every change that needs
-- redeploying:
--
--   server/RaceManager/main.lua          RM_BUILD   (here)
--   lua/ge/extensions/raceManager.lua    RM_BUILD
--   ui/modules/apps/RaceManager/app.js   APP_BUILD
--   ui/modules/apps/RaceManager/app.json version
--   ui/modules/apps/RaceManagerLights/app.json version
--   ui/modules/apps/RaceManagerRadar/app.json version
--   ui/modules/apps/RaceManagerMap/app.json version
--   tools/deploy.py                      RELEASE_NAME
--
-- tests/wiring_test.lua fails if they disagree.
local RM_BUILD = '0.38.1'

-- The ghost roster on the wire: absolute END times on race.time, so a late
-- client works out a shorter remainder, never a longer one.
local function ghostRoster()
  local list = {}
  for pid, g in pairs(ghosts) do
    list[#list + 1] = { pid = pid, endsAt = g.startedAt + g.duration }
  end
  return list
end

-- WHO IS OUT OF THIS RACE BUT STILL ON THE MAP: player ids every client ghosts.
-- A finisher keeps their car, collision off. AUTHORITATIVE: a pid absent has no
-- finished ghost, so missed packets, late joins and disconnects self-correct.
-- Includes DNF and DSQ, and, while a session runs, every driver with status
-- 'waiting' (another heat's driver, a sit-out, a mid-session arrival), who are
-- as dangerous to it as a finisher. Qualifying counts too. Empty once the
-- session is over, which is the un-ghost at the flag.
-- (`bystander` alone only ghosts the field on that driver's own client; naming
-- them here makes it mutual.) 'grid' counts: a hold can stand for minutes.
local function finishedRoster()
  local list = {}
  if race.phase ~= 'racing' and race.phase ~= 'countdown'
     and race.phase ~= 'qualifying' and race.phase ~= 'grid' then return list end
  for _, rec in pairs(players) do
    local st = rec.status
    -- And a car put in mid-session until it takes the line (race.putIn).
    if st == 'finished' or st == 'dnf' or st == 'dsq' or st == 'waiting' or st == 'called'
        or (rec.joinOut and (st == 'racing' or st == 'qualifying')) then
      list[#list + 1] = rec.id
    end
  end
  return list
end

-- Drivers practising ghosted: rec.practicing (set on an approved practice load,
-- cleared by RM_PracticeEnd, a disconnect or a grid forming) and their own
-- rec.practiceGhost choice. Empty outside 'waiting', so a stale flag never
-- ghosts a session car. On `race`: no locals to spare.
race.practiceRoster = function ()
  local list = {}
  if race.phase ~= 'waiting' or race.derbyUnderWay() then return list end
  for _, rec in pairs(players) do
    if rec.practicing and rec.practiceGhost then list[#list + 1] = rec.id end
  end
  return list
end

-- The client ghosts itself the instant the reset fires and tells the server
-- after: this is the record and the relay to every OTHER client, plus one clock
-- and one copy for late joiners. Never permission.
local function broadcastGhost(pid, g)
  MP.TriggerClientEvent(-1, 'RM_Ghost', Util.JsonEncode({
    pid       = pid,
    active    = g ~= nil,
    startedAt = g and g.startedAt or nil,
    duration  = g and g.duration or nil,
  }))
end

-- Drop one player's ghost and tell everyone; safe when there is none.
local function clearGhost(pid, reason)
  if not ghosts[pid] then return false end
  local held = race.time - ghosts[pid].startedAt
  ghosts[pid] = nil
  broadcastGhost(pid, nil)
  local rec = players[pid]
  print(string.format('[PhoenixRM] %s: ghost ended after %.1fs (%s)',
    rec and rec.name or ('pid ' .. tostring(pid)), held, reason or 'clear'))
  return true
end

-- Every ghost dropped at once: nothing stays ghosted across a session boundary.
local function clearAllGhosts(reason)
  local any = false
  for pid in pairs(ghosts) do
    ghosts[pid] = nil
    broadcastGhost(pid, nil)
    any = true
  end
  if any then
    print('[PhoenixRM] All reset ghosts cleared (' .. tostring(reason or 'session change') .. ')')
  end
  return any
end

local function broadcastState(targetPid)
  -- What `players` and `race` hold is the finished race, stood in (review.lua).
  if race.standIn then return end
  -- Every rule setter ends here, so a changed rule is written to
  -- Data/rules.json here (rules.lua).
  if race.rulesSync then race.rulesSync() end
  -- The safety car's pack, on the reports this push carries. Here, not on the
  -- tick: the leader's lock pushes at once and must hold it at once.
  if race.packWatch then race.packWatch() end
  -- Who is in, and whether contacts count right now (hits.lua, incidents.lua).
  if race.hitsSync then race.hitsSync() end
  if race.incidentsSync then race.incidentsSync() end
  if race.lapsSync then race.lapsSync() end
  -- The Garage List goes out on RM_Garage when it changes. KEPT, OFF:
  -- race.garageOnUpdate = true puts it on every push for a pre-RM_Garage client.
  local garageInfo = race.garageOnUpdate and garageSnapshot and garageSnapshot() or {}
  -- Per-player admin status, on TARGETED sends only (RM_RequestState answers
  -- "am I still logged in").
  local selfAdmin = nil
  local selfRole = nil
  local selfSpectating = nil
  if targetPid then
    selfAdmin = isAuthenticated(targetPid)
    selfRole  = authenticatedPlayers[targetPid]
    local selfRec = players[pidKey(targetPid)]
    -- Not `x and y == true or nil`: that idiom can never yield false, so
    -- "spectating off" dropped out of the JSON and the panel kept the old value.
    if selfRec then selfSpectating = selfRec.spectating == true end
  end
  local payload = Util.JsonEncode({
    rmProtocol   = RM_PROTOCOL,
    serverBuild  = RM_BUILD,
    phase        = race.phase,
    -- Which session the shared lifecycle is running.
    sessionKind  = race.sessionKind,
    sessionLaps  = (race.sessionKind == 'quali')
      and (race.qualiLapLimit > 0 and race.qualiLapLimit or 0) or raceDistance(),
    raceTime     = race.time,
    totalLaps    = race.totalLaps,
    -- Regulations: clients enforce locally, the server is authoritative.
    maxResets    = race.maxResets,
    resetMode    = race.resetMode,
    resetRefuel  = race.resetRefuel,
    jokerEnabled = race.jokerEnabled,
    jokerExtra        = race.jokerExtra,
    jokerExtraSeconds = race.jokerExtraSeconds,
    jokerLap1         = race.jokerLap1,
    -- The start: frozen through the countdown, or free with a jump start rule.
    freeStart         = race.freeStart,
    jumpStartPenalty  = race.jumpStartPenalty,
    jumpStartSeconds  = race.jumpStartSeconds,
    -- The reset penalty: the rule as set, and how a stop serves it in force
    -- (required falls back to optional without stalls).
    resetRule = {
      enabled = race.resetPenalty, seconds = race.resetPenaltySeconds,
      serve = race.resetPenaltyServe, mode = race.resetServeMode(),
      laps = race.resetPenaltyLaps, tail = race.resetPenaltyTail,
      before = race.resetTailBefore,
    },
    -- Race entry and the grid. youSpectating: targeted sends only.
    youSpectating = selfSpectating,
    entrants     = entrantCount(),
    gridMode     = race.gridMode,
    startSlots   = race.startSlots,
    readyCheck   = race.readyCheck,
    pointToPoint = race.pointToPoint,
    dragStrip    = race.dragStrip,
    -- The publicly loaded layout, '' for none: the Layouts menu's LOADED tag.
    -- A private (forEditing) load never moves it.
    layoutName   = type(race.layout) == 'table' and race.layout.name or '',
    -- Whether this track has branch gates (the gates ride RM_ApplyLayout).
    hasBranches  = #race.branches > 0,
    gridOffLine  = race.gridOffLine,
    -- So the panel can grey the joker toggle and say why.
    jokerGates   = race.jokerGates,
    flag         = race.flag,
    -- The pace lap: the rule (the client's lap target is one crossing further
    -- out, see effectiveLapTarget) and the condition (yellow alone cannot say
    -- "form up" rather than "incident").
    paceLap      = race.paceLap,
    pacing       = race.pacing,
    -- The caution: a neutralised race, so the panel says POSITIONS FROZEN.
    caution      = race.caution,
    cautionLaps  = race.caution and race.cautionLaps or nil,
    -- Called and not yet official: the board is still live.
    cautionPending = race.cautionPending,
    -- A restart is called; the panel offers Cancel.
    restartPending = race.restartPending,
    -- The free pass rule, and who has it this caution.
    luckyDog     = race.luckyDog,
    lapsBack     = race.lapsBack,
    cautionMode  = race.cautionMode,
    blueFlags    = race.blueFlags,
    -- No finish under caution (0 off), and laps added to this race's distance.
    cautionLastLaps = race.cautionLastLaps,
    extraLaps    = race.extraLaps ~= 0 and race.extraLaps or nil,
    -- Green-white-checkered: restarts allowed (0 off), and taken this race.
    gwcAttempts  = race.gwcAttempts,
    gwcTried     = race.gwcTried > 0 and race.gwcTried or nil,
    -- No white or checkered: the leader's next crossing cannot finish the race.
    flagsHeld    = race.flagsHeld() or nil,
    -- The caution speed as set; each client converts it to its driver's units.
    -- `leader`: the safety car, each car held once its row is inPack; `gap`
    -- the metres to the car ahead that count as caught up. `only`: with
    -- `leader`, the front car alone is ever inPack.
    cautionSpeed = { v = race.cautionSpeed, unit = race.cautionSpeedUnit,
      warn = race.cautionSpeedWarn, limiter = race.cautionSpeedLimiter,
      leader = race.cautionSpeedLeader, gap = race.cautionCatchGap,
      only = race.cautionSpeedLeader and race.cautionLeaderOnly or nil },
    -- The pit lane speed the same way, with the stall radius a layout with no
    -- pit entry and exit falls back to.
    pitSpeed = { v = race.pitSpeed, unit = race.pitSpeedUnit,
      limiter = race.pitSpeedLimiter, radius = race.pitLaneRadius },
    -- Passes under caution this race, for race control. nil while there are
    -- none, so a clean race sends nothing.
    cautionPasses = #race.cautionPasses > 0 and race.cautionPasses or nil,
    cautionLucky = race.cautionLucky,
    -- Checkpoint skips: the rules the panel shows and the client detects with
    -- (maxGates is its look-ahead window). One small table, every push.
    cpSkip       = {
      enabled    = race.enableCheckpointSkipPenalty,
      warnings   = race.checkpointSkipWarningsAllowed,
      type       = race.checkpointSkipPenaltyType,
      penaltySec = race.checkpointSkipPenaltySeconds,
      liftSec    = race.checkpointSkipLiftSeconds,
      liftWindow = race.checkpointSkipLiftWindow,
      maxGates   = CFG.checkpointSkipMaxGates,
      -- Serving in the pits: the rule as set, the rule in force (required
      -- falls back without stalls) and the loaded layout's stall count.
      pitServe   = race.checkpointSkipPitServe,
      pitMode    = race.pitServeMode(),
      pitLaps    = race.checkpointSkipPitLaps,
      pitStalls  = race.pitStalls(),
      -- An unserved lift: 'time' or 'black' as set; liftBlack is whether it
      -- can be a black flag on this layout (it needs stalls).
      liftUnserved = race.checkpointSkipLiftUnserved,
      liftBlack  = race.liftBlackInForce(),
    },
    -- Black flags: the stop's seconds, the laps to serve it in, and whether
    -- the loaded layout has a stall to serve it in.
    bf           = {
      seconds    = race.blackFlagSeconds,
      laps       = race.blackFlagLaps,
      stalls     = race.pitStalls(),
    },
    -- The heat program; heatLaps because the flags are waved client-side and
    -- must reach the same distance as sessionLapTarget.
    heatCount    = race.heatCount,
    heatTransfer = race.heatTransfer,
    heatCurrent  = race.heatCurrent,
    heatsDrawn   = race.heatsDrawn,
    heatLaps     = race.heatLaps,
    heatDraw     = race.heatDraw,
    -- Fastest lap of the session, painted gold.
    bestLapPid   = race.bestLapPid,
    bestLapTime  = race.bestLapTime,
    -- Ghost rules every client runs, and the authoritative rosters (a client
    -- that joined mid-ghost needs them).
    ghostOnReset = CFG.ghostOnReset,
    ghostMinSec  = CFG.ghostMinSeconds,
    ghostMaxSec  = CFG.ghostMaxSeconds,
    ghosts       = ghostRoster(),
    ghostFinished = finishedRoster(),
    ghostPractice = race.practiceRoster(),
    -- The Auto practice switch (practice.lua); nil without the module.
    autoPractice  = race.practiceAutoOn and race.practiceAutoOn(),
    -- ...and whether it may run now: the client times whatever circuit it holds.
    autoPracticeNow = race.practiceAutoNow and race.practiceAutoNow(),
    -- Qualifying rules and clock.
    ghostQuali     = race.ghostQuali,
    ghostQualiInvisible = race.ghostQualiInvisible,
    drafting       = race.drafting,
    -- Start from the pit stalls: the two switches, and the grid in force.
    qualiFromPits  = race.qualiFromPits,
    raceFromPits   = race.raceFromPits,
    qualiPitOrder  = race.qualiPitOrder,
    racePitOrder   = race.racePitOrder,
    gridKind       = race.gridKind,
    -- Mandatory pit stops: the settings, and `active`, the number in force
    -- (the race's own once it is under way, 0 with no stalls or no race).
    pitStopRule    = {
      required = race.pitStopsRequired,
      missed   = race.pitStopMissed,
      seconds  = race.pitStopPenaltySeconds,
      active   = race.pitStopsActive(),
      -- Assigned stalls: seconds added to a stop in another driver's.
      wrongStall = race.pitWrongStallSeconds,
      -- Pit services: the repair's seconds, a tire's, fuel's once any goes
      -- in, and a whole tank's (prorated). The client times its own stop.
      repair     = race.pitRepairSeconds,
      tires      = race.pitTireSeconds,
      tireSet    = race.pitTireSetSeconds,
      fuel       = race.pitFuelSeconds,
      fuelTank   = race.pitFuelTankSeconds,
      -- The most fuel a stop fills a car to, liters; 0 fills every tank.
      fuelLimit  = race.pitFuelLimit,
      -- What a driver may pit for, and how finely tires may be changed.
      allowFuel   = race.pitAllowFuel,
      allowTires  = race.pitAllowTires,
      allowRepair = race.pitAllowRepair,
      tireChange  = race.pitTireChange,
      -- Locked: every stop is every allowed service; drivers cannot pick.
      lockPlan    = race.pitLockPlan,
    },
    -- Tire wear and warm-up, on every driver's own car whenever on.
    tireWear       = { on = race.tireWear, rate = race.tireWearRate, grip = race.tireWearGrip,
      flat = race.tireWearFlat, warmup = race.tireWarmup, warmRate = race.tireWarmupRate, coldGrip = race.tireColdGrip,
      resetFresh = race.tireResetFresh, brakeHeat = race.tireBrakeHeat, heatWear = race.tireHeatWear,
      overheat = race.tireOverheat, hotGrip = race.tireHotGrip, brakeCooling = race.brakeCooling,
      optOut = race.tireOptOut },
    -- Does this session open with an out lap (outLapOwed, races included; the
    -- name is historical). Per-driver owing rides on the rows (`outLap`).
    qualiOutLap    = outLapOwed(),
    qualiLapLimit  = race.qualiLapLimit,
    qualiTimeLimit = race.qualiTimeLimit,
    qualiTime      = race.qualiTime,
    qualiLeft      = race.qualiTimeLimit > 0
      and math.max(race.qualiTimeLimit - race.qualiTime, 0) or nil,
    -- Final lap, on the broadcast so a reconnecting client learns it too.
    finalLap       = race.finalLap,
    finalLapLeft   = race.finalLap and math.max(race.finalLapLeft, 0) or nil,
    -- Timed races: raceLeft counts down, raceExpired waits on the leader,
    -- lastLapNum is the lap everyone finishes on.
    raceMode       = race.raceMode,
    raceTimeLimit  = race.raceTimeLimit,
    -- From the GREEN, as RM_Tick enforces it.
    raceLeft       = race.raceTimeLimit > 0
      and math.max(race.raceTimeLimit - raceElapsed(), 0) or nil,
    -- The race clock counting UP from the green (raceTime is the session clock
    -- ghost timers anchor to).
    raceClock      = raceElapsed(),
    -- GET READY is out.
    greenReady     = (race.pacing or race.restartPending) and race.greenReady or nil,
    -- Inline phase test: sessionRunning is declared further down.
    clockStopped   = race.flag == 'red'
      and (race.phase == 'racing' or race.phase == 'qualifying') or nil,
    raceExpired    = race.raceExpired,
    lastLapNum     = race.lastLapNum,
    -- The finish countdown: the rule, whether a car is home, and the seconds
    -- left once it runs.
    finishAfter    = race.finishAfter,
    finishTimer    = race.finishTimer,
    flagOut        = race.flagOut or nil,
    closeLeft      = race.closeAt and math.max(race.closeAt - race.time, 0) or nil,
    -- Approved vehicle list (Module 4), mode ('parts' | 'strict') and set names.
    garage        = garageInfo.list,
    garageEnforce = garageInfo.enforce,
    garageMode    = garageInfo.mode,
    garageSets    = garageInfo.sets,
    -- Nametag aliases: the server only holds the switch.
    nametags      = race.nametags,
    -- Someone is logged in to run the night.
    adminPresent = next(authenticatedPlayers) ~= nil,
    -- Targeted sends only: either tier (youRole narrows it). A client that
    -- never sees youRole (old server, offline) is a full admin.
    youAreAdmin  = selfAdmin,
    youRole      = selfRole,
    -- The results folder, for admin sends only; nil if unresolved.
    resultsPath  = selfAdmin and resultsFolderPath() or nil,
    -- Full admins' sends only: config.json's moderator names, which turning
    -- the moderator login off asks about.
    modAccounts  = selfRole == auth.ADMIN and auth.moderatorNames() or nil,
    -- And the admins, for the panel's account lists.
    adminAccounts = selfRole == auth.ADMIN and auth.adminNames() or nil,
    -- And whether the admin password is still the shipped one. A table: `x and
    -- false or nil` never reaches the panel as false.
    defaultPassword = selfRole == auth.ADMIN and { on = auth.adminPw == auth.DEFAULT } or nil,
    -- Admin sends only: where a closing session's results go (Save results).
    resultsSave  = selfAdmin and { server = CFG.saveResultsOnServer == true,
      admins = CFG.copyResultsToAdmins == true, laps = CFG.lapsInResults == true } or nil,
    -- Admin sends only: does the server go online by itself (Online features).
    -- Not on the hosted version, which has nothing to go online with.
    onlineFeatures = selfAdmin and not race.hosted and { on = CFG.onlineFeatures == true } or nil,
    -- Admin sends only: is a newer release out, and an update under way.
    prmUpdate    = selfAdmin and race.updateSnapshot and race.updateSnapshot(targetPid) or nil,
    -- Admin sends only: the Discord add-on, never its webhook URL.
    prmDiscord   = selfAdmin and race.discordSnapshot and race.discordSnapshot(targetPid) or nil,
    -- Admin sends only, and only on a server linked to a league: the League
    -- Manager link (prlm.lua), never its key.
    prmLeague    = selfAdmin and race.prlmSnapshot and race.prlmSnapshot(targetPid) or nil,
    prmContacts  = selfAdmin and race.contactsSnapshot and race.contactsSnapshot(targetPid) or nil,
    -- Hit scoring (hits.lua): its rules, on admins' targeted sends and the one
    -- broadcast after a change; and whether the board has a score to show.
    hitRules     = race.hitsWire and race.hitsWire(targetPid, selfAdmin) or nil,
    -- Provisional or final, and whether drivers may report (review.lua). nil on
    -- a server that uses neither and has no finished race.
    review       = race.reviewWire and race.reviewWire() or nil,
    hitsOn       = race.hitsBoard and race.hitsBoard('race', race.phase == 'finished') or nil,
    -- The league's teams (teams.lua): on targeted sends and the one broadcast
    -- after a change, never the 3 Hz ticks. Admins also get every entry.
    teams        = race.teamsWire and race.teamsWire(targetPid) or nil,
    teamEntries  = selfAdmin and race.teamsEntries and race.teamsEntries() or nil,
    -- Saved rulesets and the one in force: admins' targeted sends and the
    -- broadcast after a change (rules.lua).
    rulesets     = race.rulesWire and race.rulesWire(targetPid, selfAdmin) or nil,
    -- A map recorded for the loaded track: the one broadcast after.
    trackOutline = race.outlineWire and race.outlineWire(targetPid) or nil,
    drivers      = buildDrivers(),
  })
  MP.TriggerClientEvent(targetPid or -1, 'RM_Update', payload)
  -- Inert: autoPracticeNow above replaced the targeted messages (practice.lua).
  if race.practiceSync then race.practiceSync() end
end

-- Out of the session (finished, DNF, derby eliminated). `source` scopes the lock
-- so race and derby never release each other's spectators.
local function forceSpectate(pid, reason, source, place, provisional, out)
  MP.TriggerClientEvent(pid, 'RM_ForceSpectate', Util.JsonEncode({
    reason = reason or 'You are out of this session',
    source = source or 'race',
    -- Their finishing place, locked at the crossing (drivers already home).
    place  = place,
    -- A penalty on their time: a car still out can finish inside it, so the
    -- place is told as provisional. nil otherwise.
    provisional = provisional or nil,
    -- 'dsq': ruled out by race control, so no checkered flag. nil otherwise.
    out    = out,
  }))
end

-- `count`: how many cars are about to land, so a client with no slot of its
-- own (a spectator) holds its placement ghost until the last one has.
local function releaseSpectators(source, targetPid, count)
  MP.TriggerClientEvent(targetPid or -1, 'RM_ReleaseSpectate',
    Util.JsonEncode({ source = source or 'race', count = count }))
end

-- The server picks the slot; the client places the car (nil clears).
-- `order`/`count` stagger the field's placement.
-- `grid = 'pits'` says the slot is a pit stall (race.gridKind), not a start
-- position; absent, it is the track grid as it always was. In the stalls the
-- slot is the car's own stall (rec.startStall, race.pitStartPlan), which is
-- its grid position only in grid order.
local function assignGridSlot(pid, slot, order, count)
  if slot ~= nil and race.gridKind == 'pits' then
    local rec = players[pidKey(pid)]
    slot = rec and rec.startStall or slot
  end
  MP.TriggerClientEvent(pid, 'RM_GridAssign', Util.JsonEncode({
    slot = slot, order = order, count = count,
    grid = (slot ~= nil and race.gridKind == 'pits') and 'pits' or nil,
  }))
end

-- ---------------------------------------------------------------------------
-- Ready check
-- ---------------------------------------------------------------------------
-- With race.readyCheck, forming the grid CALLS each driver: a slot, status
-- 'called', and a ghost (bystander, finishedRoster) until they press Ready.
-- Anyone still called at the lights sits out. On `race` for the ceiling.
race.callToGrid = function (rec, gridPos)
  rec.gridPos   = gridPos
  rec.status    = 'called'
  rec.bystander = true
  assignGridSlot(rec.id, nil)
end

-- Onto the slot and held. A lone ready-up lands at once (order 1 of 1).
race.readyUp = function (rec, order, count)
  rec.status    = 'gridded'
  rec.bystander = nil
  assignGridSlot(rec.id, rec.gridPos, order or 1, count or 1)
end

-- A late arrival (or a rejoin from Spectate) goes to the back of the grid, not
-- past the last placed start position. Never a driver left off for want of a
-- car: a car spawned later is Join's to use (race.joinLate), not this.
race.callLate = function (rec)
  if race.phase ~= 'grid' or not race.readyCheck or not isEntrant(rec) then return false end
  if rec.leftOff then return false end
  if rec.status == 'called' or rec.status == 'gridded' then return false end
  local nextPos = (race.gridSize or 0) + 1
  -- A field in the pits is limited by its stalls, not the start positions.
  local slots = race.gridKind == 'pits' and race.pitStalls() or race.startSlots
  -- With assigned stalls: its own if free, else the first free one.
  local stall = race.lateStall(rec)
  if (slots > 0 and nextPos > slots)
      or (race.gridKind == 'pits' and race.pitOrderNow() == 'assigned' and not stall) then
    MP.SendChatMessage(rec.id, '[PhoenixRM] The grid is full: every start position '
      .. 'is taken. You are in the next one.')
    return false
  end
  race.gridSize = nextPos
  rec.startStall = stall
  race.callToGrid(rec, nextPos)
  return true
end

-- THE ONE LATE ENTRY onto a grid already formed: a left-off driver's Join, an
-- admin's Place or Add. Never automatic. The back of the grid, as a fresh
-- session; `placeNow` lands them on the slot (they are in a car and asked),
-- otherwise they are called and placed on Ready (dropUnready sits them out at
-- the start if they never are).
race.joinLate = function (rec, placeNow)
  if race.phase ~= 'grid' or not rec then return false end
  if rec.status == 'called' or rec.status == 'gridded' then return false end
  local nextPos = (race.gridSize or 0) + 1
  -- In the pits, as callLate: the stalls are the slots, and with assigned
  -- stalls the car's own if free.
  local slots = race.gridKind == 'pits' and race.pitStalls() or race.startSlots
  local stall = race.lateStall(rec)
  if (slots > 0 and nextPos > slots)
      or (race.gridKind == 'pits' and race.pitOrderNow() == 'assigned' and not stall) then
    MP.SendChatMessage(rec.id, '[PhoenixRM] The grid is full: every start position '
      .. 'is taken. You are in the next one.')
    return false
  end
  race.gridSize = nextPos
  race.freshSession(rec)
  rec.leftOff = nil
  rec.gridPos = nextPos
  rec.startStall = stall
  if placeNow then
    race.readyUp(rec)
  else
    race.callToGrid(rec, nextPos)
  end
  race.announceIfAllReady()
  return true
end

-- How many are on their slots, and how many have been called in all.
race.readyCounts = function ()
  local ready, called = 0, 0
  for _, rec in pairs(players) do
    if rec.status == 'gridded' then ready = ready + 1
    elseif rec.status == 'called' then called = called + 1 end
  end
  return ready, ready + called
end

-- Chat to the logged-in admins (the derby and drag modules use it too).
race.tellAdmins = function (msg)
  for adminPid in pairs(authenticatedPlayers) do
    MP.SendChatMessage(adminPid, '[PhoenixRM] ' .. msg)
  end
end

-- Told once, when the last driver readies.
race.announceIfAllReady = function ()
  local ready, total = race.readyCounts()
  if total == 0 or ready < total then return end
  race.tellAdmins(string.format('Everyone is ready (%d/%d). Start when you like.', ready, total))
end

-- At the start: anyone still 'called' sits out, ghosted. Returns false (and
-- changes nothing) when drivers were called and nobody is ready.
race.dropUnready = function ()
  local ready, out = 0, {}
  for _, rec in pairs(players) do
    if rec.status == 'gridded' then ready = ready + 1
    elseif rec.status == 'called' then out[#out + 1] = rec end
  end
  if ready == 0 and #out > 0 then return false end
  local names = {}
  for _, rec in ipairs(out) do
    rec.status, rec.gridPos, rec.bystander = 'waiting', nil, true
    names[#names + 1] = rec.name
    MP.TriggerClientEvent(rec.id, 'RM_Notice', Util.JsonEncode({
      kind = 'session', msg = 'The session started without you',
      sub = 'You were not ready. You can watch, and you are in the next one.',
    }))
  end
  if #names > 0 then
    table.sort(names)
    MP.SendChatMessage(-1, '[PhoenixRM] Starting without ' .. table.concat(names, ', ')
      .. ' (not ready).')
    print('[PhoenixRM] Not ready at the start, sitting out: ' .. table.concat(names, ', '))
  end
  return true
end

-- Tell the FIELD something, in BeamNG's own HUD: a regular client has no chat
-- app, so SendChatMessage(-1) reaches only admins. Chat stays for a reply to
-- the admin who pressed something and for records (the results path). `color`
-- picks the flash for a flag notice.
local function notifyField(kind, msg, sub, color)
  MP.TriggerClientEvent(-1, 'RM_Notice', Util.JsonEncode({
    kind = tostring(kind or 'session'), msg = tostring(msg or ''), sub = sub,
    color = color,
  }))
end

-- `free`: a free start, so each gridded client lets go of its car and watches
-- it for a jump until GO.
local function broadcastCountdown(count)
  MP.TriggerClientEvent(-1, 'RM_Countdown', Util.JsonEncode({
    count = count, free = (count > 0 and race.freeStartNow()) or nil,
  }))
end

-- ---------------------------------------------------------------------------
-- Admin authentication events
-- ---------------------------------------------------------------------------
-- Signed in, by password or account: what a fresh login is told and sent.
function auth.welcome(pid, role)
  MP.TriggerClientEvent(pid, 'RM_LoginResult', Util.JsonEncode({
    success = true, role = role,
  }))
  if race.incidentsSend then race.incidentsSend(pid) end
  if race.reviewSend then race.reviewSend(pid) end
  -- An older install found beside this one at boot: until a restart, two
  -- copies are running, and the admin is the one who can restart.
  if race.oldInstallNote then MP.SendChatMessage(pid, race.oldInstallNote) end
  if role == auth.ADMIN and auth.adminPw == auth.DEFAULT then
    MP.SendChatMessage(pid, '[PhoenixRM] This server still has the default admin password, '
      .. 'which anyone can look up. Set your own on the Admin tab, under Access.')
  end
  -- The layout list is privilege-dependent (drivers see only practice-approved
  -- ones), so a login resends it: nothing else would.
  -- Through the global handler: sendLayoutList is declared far below and would
  -- be a nil global here (scope_test).
  RM_onRequestLayouts(pid)
  -- Every client's adminPresent...
  broadcastState()
  -- ...and this client personally: youAreAdmin, youSpectating and the results
  -- path only ride a targeted send, and the app's own request came before the
  -- login.
  broadcastState(pid)
  -- A server up for days looks for a newer release again.
  if race.updateOnLogin then race.updateOnLogin() end
end

-- An account on config.json's lists: signed in, and told so if it changed.
-- The file is read only for a connection that could gain something.
function auth.signInAccount(pid)
  if authenticatedPlayers[pid] == auth.ADMIN or auth.declined[pid] then return nil end
  if not auth.accountOf(pid) then return nil end
  auth.reloadLists()
  local role = auth.grantAccount(pid)
  if role then auth.welcome(pid, role) end
  return role
end

-- A password login puts the account on its tier's list, so it is signed in on
-- join from then on. Never a guest (no account). Already on admins: no change,
-- admin wins. The name, not the id: the list is edited by hand.
function auth.rememberAccount(pid, role)
  local account = auth.accountOf(pid)
  if not account then return end
  local name = tostring(MP.GetPlayerName(pid) or ''):match('^%s*(.-)%s*$')
  local lname = name ~= '' and name:lower() or nil
  -- From disk first, or a hand edit since the last join is written over.
  auth.reloadLists()
  if auth.listed(CFG.admins, account, lname) then return end
  local key = role == auth.ADMIN and 'admins' or 'moderators'
  if auth.listed(CFG[key], account, lname) then return end
  table.insert(CFG[key], name ~= '' and name or account)
  if saveConfigToDisk(true) then
    print('[PhoenixRM] ' .. name .. ' (' .. account .. ') added to '
      .. key .. ' in config.json')
    MP.SendChatMessage(pid, '[PhoenixRM] Your BeamMP account is now on the ' .. key
      .. ' list: you are signed in on join from now on.')
  end
end

-- A login: ONE FIELD, EITHER TIER (admin tried first). A miss clears any prior
-- flag for the session. While locked nothing typed is looked at, the right
-- password included: answering it would be a free guess.
function RM_onLogin(pid, rawData)
  local wait = auth.lockedFor(pid)
  if wait then
    authenticatedPlayers[pid] = nil
    MP.TriggerClientEvent(pid, 'RM_LoginResult', Util.JsonEncode({
      success = false, wait = wait }))
    return
  end
  local pass = decodeString(rawData, 'password')
  local role = auth.roleOf(pass)
  if role then
    auth.misses[auth.missKey(pid)] = nil
    authenticatedPlayers[pid] = role
    auth.declined[pid] = nil
    auth.welcome(pid, role)
    print('[PhoenixRM] ' .. role .. ' login OK: ' .. (MP.GetPlayerName(pid) or pid))
    auth.rememberAccount(pid, role)
  else
    authenticatedPlayers[pid] = nil
    -- An empty box is Enter pressed by accident, not a guess.
    if type(pass) == 'string' and pass ~= '' then wait = auth.miss(pid) end
    MP.TriggerClientEvent(pid, 'RM_LoginResult', Util.JsonEncode({
      success = false, wait = wait }))
    print('[PhoenixRM] Admin login FAILED: ' .. (MP.GetPlayerName(pid) or pid))
    if wait then
      race.tellRaceControl(string.format('[PhoenixRM] Admin login locked for %s: %d wrong '
        .. 'passwords. They can try again in %d seconds.',
        tostring(MP.GetPlayerName(pid) or pid), auth.MAX_MISSES, wait))
    end
  end
end

-- An admin logs out; the broadcast keeps adminPresent accurate.
function RM_onLogout(pid)
  if authenticatedPlayers[pid] == nil then return end
  authenticatedPlayers[pid] = nil
  -- A listed account stays out until it reconnects.
  auth.declined[pid] = true
  broadcastState()
  print('[PhoenixRM] Admin logged out: ' .. (MP.GetPlayerName(pid) or pid))
end

-- Rotate a master password: future logins only; sessions stay at their tier.
-- Never broadcast, only who changed it. ADMIN ONLY for both (a moderator could
-- otherwise promote themselves). `role` defaults to admin for old clients.
function RM_onChangePassword(pid, rawData)
  if not auth.requireFull(pid) then return end
  local newPass = decodeString(rawData, 'password')
  if not newPass then return end
  local which = decodeString(rawData, 'role') == auth.MOD and auth.MOD or auth.ADMIN
  -- Empty only for the moderator (it turns the tier off); an empty admin
  -- password would lock the owner out.
  if newPass == '' and which ~= auth.MOD then return end
  if which == auth.MOD then
    auth.modPw, CFG.moderatorPassword = newPass, newPass
  else
    auth.adminPw, CFG.adminPassword = newPass, newPass
  end
  local off = which == auth.MOD and newPass == ''
  -- Turning the tier off can also delete config.json's moderators: the admin
  -- was asked. Read from disk first, or a hand edit since the last join stays.
  local deleted = nil
  if off and decodeString(rawData, 'dropListed') == 'true' then
    auth.reloadLists()
    deleted = CFG.moderators
    CFG.moderators = {}
  end
  -- Persisted, so a restart does not revert it.
  local label = which == auth.MOD
    and (newPass == '' and 'Moderator login turned off' or 'Moderator password changed')
    or 'Admin password changed'
  if deleted and #deleted > 0 then
    label = label .. ', ' .. table.concat(deleted, ', ') .. ' deleted from the moderators list'
  end
  if saveConfigToDisk(deleted ~= nil) then
    print('[PhoenixRM] ' .. label .. ' and saved to config.json')
  else
    print('[PhoenixRM] ' .. label .. ', but config.json could not be '
      .. 'written: it will revert on restart')
  end
  MP.TriggerClientEvent(-1, 'RM_PasswordChanged', Util.JsonEncode({
    changedBy = MP.GetPlayerName(pid) or ('Player ' .. pid),
    role      = which,
    cleared   = newPass == '',
  }))
  print('[PhoenixRM] ' .. label .. ' by ' .. (MP.GetPlayerName(pid) or pid))
  -- Turning the tier OFF signs out every moderator, listed ones too (a
  -- rotation never does): they are told their login lapsed, which brings the
  -- login box back. A name kept on the list is out until it reconnects.
  if off then
    local dropped = 0
    for other, role in pairs(authenticatedPlayers) do
      if role == auth.MOD then
        authenticatedPlayers[other] = nil
        if auth.accountRole(other) then auth.declined[other] = true end
        dropped = dropped + 1
        MP.TriggerClientEvent(other, 'RM_LoginResult', Util.JsonEncode({
          success = false, lapsed = true,
        }))
      end
    end
    if dropped > 0 then
      print('[PhoenixRM] Moderator login turned off: ' .. dropped
        .. ' session(s) signed out')
      broadcastState()
    end
  end
  -- The admin's panel gets the list as it now stands.
  if deleted then broadcastState(pid) end
  -- Every full admin's panel, not only this one's, warns about the default
  -- password: the change may be another admin's, or the console's.
  if which == auth.ADMIN then
    for other, role in pairs(authenticatedPlayers) do
      if role == auth.ADMIN then broadcastState(other) end
    end
  end
end

-- The Admin panel's account lists: add a name or id to `admins` or
-- `moderators` (moving it off the other one), or remove it. ADMIN ONLY: a
-- moderator could otherwise promote themselves. Takes effect at once for
-- whoever is connected on that account, except the admin who pressed it.
function RM_onSetAccount(pid, rawData)
  if not auth.requireFull(pid) then return end
  local key = decodeString(rawData, 'list')
  if key ~= 'admins' and key ~= 'moderators' then return end
  local name = tostring(decodeString(rawData, 'name') or ''):match('^%s*(.-)%s*$')
  local remove = decodeString(rawData, 'remove') == 'true'
  local function answer(ok, msg)
    -- The alias channel: a result line in the actor's panel.
    MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({ success = ok, message = msg }))
  end
  if name == '' or #name > 40 or not name:match('^[%w_%.%- ]+$') then
    return answer(false, 'A BeamMP account name or id: letters, digits, spaces and - _ . only.')
  end
  local lname = name:lower()
  local other = key == 'admins' and 'moderators' or 'admins'
  local function drop(list)
    local n = 0
    for i = #CFG[list], 1, -1 do
      if CFG[list][i]:lower() == lname then table.remove(CFG[list], i); n = n + 1 end
    end
    return n
  end
  -- From disk first, or a hand edit since the last join is written over.
  auth.reloadLists()
  local msg
  if remove then
    if drop(key) == 0 then return answer(false, name .. ' is not on the ' .. key .. ' list.') end
    msg = name .. ' removed from ' .. key
  else
    if auth.listed(CFG[key], name, lname) then return answer(false, name .. ' is already on the ' .. key .. ' list.') end
    drop(other)
    table.insert(CFG[key], name)
    msg = name .. ' added to ' .. key
  end
  if not saveConfigToDisk(true) then
    return answer(false, 'config.json could not be written: nothing changed after a restart.')
  end
  print('[PhoenixRM] ' .. msg .. ' in config.json by ' .. tostring(MP.GetPlayerName(pid) or pid))
  answer(true, msg .. '.')
  -- Connected on that account: moved to the tier the lists now give, up (not
  -- after Log out) or down. A password login is not told apart, so a removed
  -- name that knows the password logs in again with it.
  local function rank(r) return r == auth.ADMIN and 2 or (r == auth.MOD and 1 or 0) end
  for p in pairs(MP.GetPlayers() or {}) do
    local account = p ~= pid and auth.accountOf(p) or nil
    if account and (account == name or tostring(MP.GetPlayerName(p) or ''):lower() == lname) then
      local have, want = authenticatedPlayers[p], auth.accountRole(p)
      local up = rank(want) > rank(have) and not auth.declined[p]
      if up or rank(want) < rank(have) then
        authenticatedPlayers[p] = want
        if want then
          auth.welcome(p, want)
        else
          MP.TriggerClientEvent(p, 'RM_LoginResult', Util.JsonEncode({ success = false, lapsed = true }))
          broadcastState()
        end
      end
    end
  end
  -- Every full admin's panel shows the lists as they now stand.
  for apid, role in pairs(authenticatedPlayers) do
    if role == auth.ADMIN then broadcastState(apid) end
  end
end

-- ---------------------------------------------------------------------------
-- Optional modules
-- ---------------------------------------------------------------------------
-- A module, or nil and one line saying what is off without it. Not require's
-- own error: for a missing file it lists every folder Lua searched.
function race.optional(name, off)
  local ok, mod = pcall(require, name)
  if ok and type(mod) == 'table' then return mod end
  local why = tostring(mod)
  if why:find("module '" .. name .. "' not found", 1, true) then why = 'the file is not installed' end
  print('[PhoenixRM] ' .. name .. '.lua did not load, so ' .. off .. ': ' .. why)
  return nil
end

-- THE HOSTED VERSION has no hosttools.lua: the server half starts no other
-- program, which some game hosts insist on. update.lua and discord.lua need
-- one, so here they are never loaded, even when an older install left them.
do
  local ok, mod = pcall(require, 'hosttools')
  if ok and type(mod) == 'table' then
    race.hostTools = mod
  elseif tostring(mod):find("module 'hosttools' not found", 1, true) then
    race.hosted = true
  else
    print('[PhoenixRM] hosttools.lua did not load, so the server cannot restart itself: '
      .. tostring(mod))
  end
end

-- ---------------------------------------------------------------------------
-- Filesystem helpers
-- ---------------------------------------------------------------------------
-- BeamMP's FS API is not in every build (nor the tests): hosttools.lua has a
-- fallback for each.
local function makeDirectory(dir)
  if FS and FS.CreateDirectory then
    FS.CreateDirectory(dir)
  elseif race.hostTools then
    race.hostTools.mkdir(dir)
  end
end

-- File names (not paths) directly inside dir; empty when it does not exist.
local function listDirectory(dir)
  local names = {}
  if FS and FS.ListFiles then
    for _, entry in pairs(FS.ListFiles(dir) or {}) do
      local name = tostring(entry):match('[^/\\]+$')
      if name then names[#names + 1] = name end
    end
    return names
  end
  return race.hostTools and race.hostTools.list(dir) or names
end

local function removeFile(path)
  if FS and FS.Remove then return FS.Remove(path) ~= false end
  return os.remove(path) ~= nil
end

-- ---------------------------------------------------------------------------
-- Results logging
-- ---------------------------------------------------------------------------
-- Results: one .txt per session, built when it ends and sent where the Admin
-- panel's Save results row says (CFG.saveResultsOnServer, copyResultsToAdmins):
-- the server's results folder, each logged-in admin's PC, both or neither.
-- Both are off as shipped. The text is built either way, for Discord.
-- CODE AND DATA IN TWO FOLDERS: the .lua files in SERVER_DIR are replaced by
-- every deploy; everything the server owns (tracks, cup, roster, garage,
-- settings, results) lives under DATA_DIR and is never written by a release.
-- "PhoenixRM Server" since 0.24.0, beside "PhoenixRM Client.zip", so an owner
-- can see what is installed; it was RaceManager (race.adoptOldInstall).
local SERVER_DIR  = 'Resources/Server/PhoenixRM Server'
local DATA_DIR    = SERVER_DIR .. '/Data'
local RESULTS_DIR = DATA_DIR .. '/results'

local function fmtLap(t)
  if not t then return 'no time' end
  local m = math.floor(t / 60)
  return string.format('%d:%06.3f', m, t - m * 60)
end

local function ensureResultsDir()
  makeDirectory(RESULTS_DIR)
end

-- The results folder as an absolute path, resolved ONCE (on Windows it shells
-- out, and is asked on every admin broadcast). nil rather than a guess.
local resultsAbsPath = nil
local resultsAbsAsked = false
resultsFolderPath = function ()
  if resultsAbsAsked then return resultsAbsPath end
  resultsAbsAsked = true
  local cwd
  if package.config:sub(1, 1) == '\\' then
    cwd = race.hostTools and race.hostTools.cwd() or nil
  else
    -- No pwd: a game host sees no process. The shell that started BeamMP left
    -- PWD, trusted only with ServerConfig.toml in it (BeamMP can change folder).
    local pwd = os.getenv('PWD')
    local f = type(pwd) == 'string' and pwd ~= '' and io.open(pwd .. '/ServerConfig.toml', 'r')
    if f then f:close(); cwd = pwd end
  end
  if type(cwd) == 'string' and cwd ~= '' then
    cwd = cwd:gsub('%s+$', '')
    -- Forward slashes; the backslash as a char code (one escape from a
    -- string that does not compile).
    resultsAbsPath = cwd:gsub(string.char(92), '/'):gsub('/$', '')
      .. '/' .. RESULTS_DIR
  end
  print('[PhoenixRM] Results folder: ' .. tostring(resultsAbsPath or RESULTS_DIR))
  return resultsAbsPath
end

-- A timestamped path that never overwrites (_2, _3 within one second).
local function uniqueResultsPath(prefix)
  local base = RESULTS_DIR .. '/' .. os.date(prefix .. '_%Y-%m-%d_%H-%M-%S')
  local path = base .. '.txt'
  local n = 1
  while true do
    local f = io.open(path, 'r')
    if not f then return path end
    f:close()
    n = n + 1
    path = base .. '_' .. n .. '.txt'
  end
end

-- Where a session's results go (resultsOut.save and its helpers, below). One
-- table for the locals ceiling. derby.lua and drag.lua are handed save as
-- saveResults.
local resultsOut = {}

-- The name a session's results go under: the server file's own when one was
-- written, else a dated one of the same shape (an admin's copy keeps only
-- names of that shape: see raceManager.onResultsFile).
function resultsOut.fileName(prefix, path)
  if path then
    -- Basename only; the separator built from a char code.
    local base = path:gsub(string.char(92), '/'):match('([^/]+)$')
    if base then return base end
  end
  return os.date(prefix .. '_%Y-%m-%d_%H-%M-%S') .. '.txt'
end

local function listResultFiles()
  local names = {}
  for _, name in ipairs(listDirectory(RESULTS_DIR)) do
    if name:match('%.txt$') then names[#names + 1] = name end
  end
  return names
end

local function clearResultsCache()
  local removed = 0
  for _, name in ipairs(listResultFiles()) do
    if removeFile(RESULTS_DIR .. '/' .. name) then removed = removed + 1 end
  end
  return removed
end

-- Results are a SNAPSHOT under the name raced, so an alias also carries the
-- real BeamMP name: the only thread back to the session. Not when they are the
-- same name (a logged-in player named for their account).
local function aliasNote(rec)
  local alias = aliasOf(rec)
  if not alias or alias:lower() == tostring(rec.name):lower() then return '' end
  return '  [' .. rec.name .. ']'
end

-- Qualifying classification: the locked grid if any, else best lap. Kept
-- independent of the race, so pole and winner stay distinct.
local function qualiClassification()
  local list = {}
  for _, rec in pairs(players) do
    -- On no board (race.unlisted), so not here either, unless they set a time.
    if rec.gridPos or rec.qualiBest or not race.unlisted(rec) then
      list[#list + 1] = rec
    end
  end
  table.sort(list, function (a, b)
    if a.gridPos and b.gridPos then return a.gridPos < b.gridPos end
    if (a.gridPos ~= nil) ~= (b.gridPos ~= nil) then return a.gridPos ~= nil end
    local ta, tb = a.qualiBest, b.qualiBest
    if ta and tb then
      if ta ~= tb then return ta < tb end
    elseif ta ~= tb then
      return ta ~= nil
    end
    return a.id < b.id
  end)
  return list
end

-- Did this driver take part? `players` is everyone CONNECTED (a heat leaves
-- most of the server out). A grid slot is the rule; the other tests guard it,
-- because dropping a driver who raced is worse than listing one who did not.
local function tookPart(rec)
  if rec == nil then return false end
  return rec.gridPos ~= nil
    or rec.finishTime ~= nil
    or (rec.currentLap or 0) > 0
    or rec.status == 'dnf' or rec.status == 'dsq'
end

-- Race classification (raceOrderLess), PARTICIPANTS ONLY: the results file,
-- awards, cup round and heat transfer all read this, and a driver waiting for
-- their heat was being banked cup points. The live board (buildDrivers) still
-- shows everybody.
local function raceClassification()
  local list = {}
  for _, rec in pairs(players) do
    if tookPart(rec) then list[#list + 1] = rec end
  end
  table.sort(list, raceOrderLess)
  return list
end

-- Fastest lap, half-distance leader, and the hard charger, for the results file
-- and the cup's bonuses alike (one rule). Pure; `final` saves a second sort.
local function sessionAwards(final)
  final = final or raceClassification()
  local awards = {
    -- Tracked incrementally (RM_onLap).
    fastestLapPid = race.bestLapPid,
    fastestLapTime = race.bestLapTime,
  }

  -- Half-distance leader: first to complete lap ceil(n/2) (lapFirsts). None in
  -- a one-lap race.
  awards.halfWayLap = math.ceil(race.totalLaps / 2)
  -- lapFirsts is keyed by crossing: behind the pace car the formation lap is the
  -- first, so racing lap n is crossing n + 1.
  local pace = race.racePaceLapRun and 1 or 0
  awards.halfWayPid = (race.totalLaps >= 2) and lapFirsts[awards.halfWayLap + pace] or nil

  -- Hard charger: most places gained from grid to finish, classified finishers
  -- only, gain above zero; ties to the higher finisher.
  for i, rec in ipairs(final) do
    local classified = rec.finishTime ~= nil and rec.status ~= 'dsq'
    local start = rec.gridPos
    if classified and start then
      local gain = start - i
      if gain > 0 and (awards.hardChargerGain == nil or gain > awards.hardChargerGain) then
        awards.hardChargerPid  = rec.id
        awards.hardChargerGain = gain
        awards.hardChargerFrom = start
        awards.hardChargerTo   = i
      end
    end
  end
  return awards
end

-- How long this race is, in words, from one place.
local function raceLengthLabel(laps)
  laps = laps or race.totalLaps
  if race.pointToPoint then return 'point to point, driven once' end
  if race.raceMode == 'timed' then
    return math.floor(race.raceTimeLimit / 60) .. ' min + 1 lap'
  end
  if race.raceMode == 'endurance' then
    return laps .. ' laps or ' .. math.floor(race.raceTimeLimit / 60)
      .. ' min + 1 lap, whichever comes first'
  end
  return laps .. (laps == 1 and ' lap' or ' laps')
end

-- The text, and the same without its laps when it has them (laps.lua).
local function buildResultsText(cupRound, banked)
  local quali = qualiClassification()
  local final = raceClassification()
  local lines = {}
  local function add(s) lines[#lines + 1] = s end

  -- Laps run per driver: laps completed, less the pace lap (a crossing, not a
  -- lap). A car classified where it stood ran the laps it had completed.
  local pace = race.racePaceLapRun and 1 or 0
  local function lapsRun(rec)
    local n = progress.lapsDone(rec) - pace
    return n > 0 and n or 0
  end
  local leaderLaps = 0
  for _, rec in ipairs(final) do
    local n = lapsRun(rec)
    if n > leaderLaps then leaderLaps = n end
  end
  -- A classified car's Race Time cell: its time, or the laps it was down on
  -- the winner (a car home a lap down did not race the winner's distance).
  -- Every time penalty is IN the time shown, and said beside it as one total.
  local function finishCell(rec)
    local note = race.penaltyNote(rec)
    note = note ~= '' and (' ' .. note) or ''
    local down = leaderLaps - lapsRun(rec)
    if down > 0 then return '+' .. down .. (down == 1 and ' lap' or ' laps') .. note end
    return fmtLap(progress.flagTime(rec)) .. note
  end
  -- Checkpoint skips, in a column of their own while the rule was on: skips,
  -- warnings, penalty seconds, lifts served and converted, and cut laps. And
  -- the Race Time column widened when any time carries a penalty note.
  local skipsOn = race.enableCheckpointSkipPenalty == true
  local timeW = 10
  for _, rec in ipairs(final) do
    if (rec.penaltySeconds or 0) > 0 or (rec.pitStopPenalty or 0) > 0 then timeW = 24 break end
  end
  for _, rec in ipairs(final) do
    if (rec.penaltySeconds or 0) > 0 and (rec.pitStopPenalty or 0) > 0 then timeW = 38 break end
  end
  local function skipCell(rec)
    local parts = {}
    if (rec.checkpointSkips or 0) > 0 then
      parts[#parts + 1] = rec.checkpointSkips .. ' skip' .. (rec.checkpointSkips == 1 and '' or 's')
    end
    if race.checkpointSkipWarningsAllowed > 0 and (rec.checkpointWarningsUsed or 0) > 0 then
      parts[#parts + 1] = string.format('W %d/%d', rec.checkpointWarningsUsed,
        race.checkpointSkipWarningsAllowed)
    end
    if (rec.penaltySeconds or 0) > 0 then
      parts[#parts + 1] = string.format('+%.1fs', rec.penaltySeconds)
    end
    if (rec.penaltyServed or 0) > 0 then
      parts[#parts + 1] = string.format('%.1fs served in pit', rec.penaltyServed)
    end
    if rec.pitMissed then parts[#parts + 1] = 'pit stop not served' end
    if (rec.liftsServed or 0) > 0 then parts[#parts + 1] = rec.liftsServed .. ' lift served' end
    if (rec.liftsConverted or 0) > 0 then
      parts[#parts + 1] = rec.liftsConverted .. ' lift converted'
    end
    if (rec.liftsToBlack or 0) > 0 then
      parts[#parts + 1] = rec.liftsToBlack .. ' lift to black flag'
    end
    if (rec.liftOwed or 0) > 0 then parts[#parts + 1] = rec.liftOwed .. ' lift owed' end
    if (rec.cutLaps or 0) > 0 then
      parts[#parts + 1] = rec.cutLaps .. ' cut lap' .. (rec.cutLaps == 1 and '' or 's')
    end
    return #parts > 0 and table.concat(parts, ', ') or '-'
  end
  local distance = raceDistance()
  -- A timed race's distance is the laps it ran; a lap race says so if cut short.
  local ran = not race.pointToPoint and (race.raceMode ~= 'laps' or leaderLaps < distance)

  add('==================================================')
  add(' RACE MANAGER - SESSION RESULTS')
  -- When the race closed: a corrected copy keeps its date (review.lua).
  add(' ' .. os.date('%Y-%m-%d %H:%M:%S', race.closedAt))
  local standing = race.reviewLine and race.reviewLine()
  if standing then add(' ' .. standing) end
  add(string.format(' Race distance: %s%s%s | Drivers: %d',
    raceLengthLabel(distance),
    race.racePaceLapRun and ' + pace lap (not counted in Laps)' or '',
    ran and string.format(', %d lap%s run', leaderLaps, leaderLaps == 1 and '' or 's') or '',
    #final))
  if race.drafting == false then add(' Drafting: off') end
  -- A distance that moved during the race, and why.
  if (race.extraLaps or 0) ~= 0 then
    local byControl = race.extraLaps - race.extraCaution - race.extraGwc
    local why = {}
    if race.extraCaution > 0 then
      why[#why + 1] = string.format('+%d for caution laps in the last %d', race.extraCaution, race.cautionLastLaps)
    end
    if race.extraGwc > 0 then
      why[#why + 1] = string.format('+%d for green-white-checkered (%d restart%s)', race.extraGwc,
        race.gwcTried, race.gwcTried == 1 and '' or 's')
    end
    if byControl ~= 0 then why[#why + 1] = string.format('%+d by race control', byControl) end
    add(' Distance changed during the race: ' .. table.concat(why, ', '))
  end
  -- Cautions, which explain a finishing order that looks wrong.
  if race.cautionCount > 0 then
    local used = race.cautionRulesUsed
    add(string.format(' Cautions: %d, over %d lap%s (%s)',
      race.cautionCount, race.cautionLapsTotal, race.cautionLapsTotal == 1 and '' or 's',
      (used.call and used.line) and 'frozen at the call, and raced back to the line'
        or used.call and 'frozen at the call' or 'raced back to the line'))
    -- What a steward needs: who passed whom under yellow, and whether the
    -- place went back before the green.
    for _, p in ipairs(race.cautionPasses) do
      add(string.format('   Passed under caution: %s on %s, lap %d%s (%s)',
        p.passer, p.passed, p.lap, p.underRed and ', under the red flag' or '',
        p.pitted and 'not owed: pitted' or p.resetTail and 'not owed: reset to the tail'
          or p.ruled and 'not owed: race control placed them'
          or p.restored and 'given back' or 'NOT given back'))
    end
    -- Stops under caution, and where each car rejoined.
    for _, c in ipairs(race.cautionPits) do
      add(string.format('   %s under caution %d: %s, lap %d, rejoined %s',
        c.drove and 'Drove through the pits' or 'Pitted', c.caution, c.name,
        c.lap, c.behind and ('behind ' .. c.behind)
          or c.behind == false and 'at the head of their lap' or 'not at all (session ended)'))
    end
    -- Laps handed back, so a lead-lap finish that was not all driven says so.
    for _, c in ipairs(race.lapCredits) do
      local cars = {}
      for _, car in ipairs(c.cars) do
        cars[#cars + 1] = string.format('%s +%d lap%s%s', car.name, car.laps,
          car.laps == 1 and '' or 's',
          car.forfeit and ' (NOT credited: not at the tail)' or '')
      end
      add(string.format('   %s, caution %d: %s',
        c.rule == 'laps back' and 'Laps back'
          or c.rule == 'race control' and 'Race control' or 'Free pass', c.caution,
        table.concat(cars, ', ')))
    end
  end
  add(string.format(' Regulations: resets %s | joker lap %s',
    race.maxResets < 0 and 'unlimited'
      or (race.maxResets == 0 and 'not allowed' or tostring(race.maxResets) .. ' per driver'),
    race.jokerEnabled and ('required exactly once' .. (race.jokerLap1 and ', lap 1 open' or '')
      .. ', a second run ' .. race.jokerExtraText()) or 'disabled'))
  -- A free start, as the race ran it (race.freeStartRun, set at GO).
  if race.freeStartRun then add(' Start: free, a jump start ' .. race.jumpStartText()) end
  if race.resetPenalty then add(' Reset penalty: ' .. race.resetPenaltyText()) end
  -- Mandatory pit stops, as the race ran them (race.pitStopRun, set at GO).
  local pitRule = race.pitStopRun
  if (pitRule.required or 0) > 0 then
    add(string.format(' Mandatory pit stops: %d, one per lap; missed: %s', pitRule.required,
      pitRule.missed == 'time' and string.format('+%.1fs per stop', pitRule.seconds)
        or 'disqualified'))
  end
  -- The checkpoint skip rule, when it was on (a plain race exports as always).
  if skipsOn then
    local w = race.checkpointSkipWarningsAllowed
    add(string.format(' Checkpoint skips: %s, then %s per skipped checkpoint%s',
      w == 0 and 'no warnings' or (w .. ' warning' .. (w == 1 and '' or 's')),
      race.skipCostText(1),
      race.checkpointSkipPenaltyType ~= 'time' and (race.liftBlackInForce()
        and string.format(' (lift within %ds or a black flag)', race.checkpointSkipLiftWindow)
        or string.format(' (lift within %ds or +%.1fs)', race.checkpointSkipLiftWindow,
          race.checkpointSkipPenaltySeconds)) or ''))
    local pm = race.pitServeMode()
    if pm == 'required' then
      add(string.format(' Penalty seconds: served in the pits within %d lap%s, or disqualified',
        race.checkpointSkipPitLaps, race.checkpointSkipPitLaps == 1 and '' or 's'))
    elseif pm == 'optional' then
      add(' Penalty seconds: could be served in the pits')
    end
  end
  -- Race control's rulings: black flags and disqualifications, in order.
  if #race.stewardLog > 0 then
    add(string.format(' Race control (black flags: stop %ds, within %d lap%s):', race.blackFlagSeconds,
      race.blackFlagLaps, race.blackFlagLaps == 1 and '' or 's'))
    for _, e in ipairs(race.stewardLog) do
      add(string.format('   %s: %s %s', e.after and 'After the race' or 'Lap ' .. e.lap, e.name, e.what))
    end
  end
  if race.closedHow then add(' Ended: ' .. race.closedHow) end
  add('==================================================')
  add('')
  add('--- QUALIFYING RESULTS ---')
  -- The lap limit counts TIMED laps; the out lap is said separately.
  add(string.format(' Format: %s%s%s%s',
    race.ghostQuali and (race.ghostQualiInvisible and 'ghost mode, rivals invisible' or 'ghost mode')
      or 'standard',
    race.qualiOutLapRun and ', out lap not timed' or '',
    race.qualiLapLimit > 0 and (', ' .. race.qualiLapLimit .. ' timed lap limit') or '',
    race.qualiTimeLimit > 0 and (', ' .. race.qualiTimeLimit .. 's limit') or ''))
  add(string.format('%-5s %-22s %-10s %s', 'Pos', 'Driver', 'Best Lap', 'Laps'))
  for i, rec in ipairs(quali) do
    local tag = (i == 1 and rec.qualiBest) and '  << POLE POSITION' or ''
    -- Laps with a checkpoint skipped on them were run but not timed.
    local cut = (rec.qualiCutLaps or 0) > 0
      and string.format(' (%d cut, not timed)', rec.qualiCutLaps) or ''
    add(string.format('P%-4d %-22s %-10s %-5d%s%s%s',
      i, displayName(rec), fmtLap(rec.qualiBest), rec.qualiLaps or 0, cut, aliasNote(rec), tag))
  end
  if #quali == 0 then add('(no drivers)') end
  add('')
  add('--- RACE RESULTS ---')
  -- Regulation columns only when armed, so a plain race exports as always.
  -- "lap 4", or "lap 4 x2" for a car that took it twice: as wide as the widest.
  local function jokerCell(rec)
    local n = rec.jokerTaken or 0
    if n == 0 then return 'missed' end
    return 'lap ' .. tostring(rec.jokerLap or '?') .. (n > 1 and (' x' .. n) or '')
  end
  local jokerW = 7
  for _, rec in ipairs(final) do jokerW = math.max(jokerW, #jokerCell(rec)) end
  local jokerCol  = race.jokerEnabled and string.format(' %-' .. jokerW .. 's', 'Joker') or ''
  local resetCol  = race.maxResets >= 0 and string.format(' %-6s', 'Resets') or ''
  -- The class column, only when one was run, read off the classification (what
  -- was RUN; a retag after the flag must not rewrite it).
  local classed = false
  for _, rec in ipairs(final) do
    if rec.class then classed = true break end
  end
  local classCol = classed and string.format(' %-12s', 'Class') or ''
  -- Last: its cells are as long as there is to say.
  local skipCol = skipsOn and ' Track cuts' or ''
  -- Counted mandatory stops, while the rule ran: "1/2".
  local pitsOn  = (pitRule.required or 0) > 0
  local pitsCol = pitsOn and string.format(' %-6s', 'Pits') or ''
  -- 'Race Time' is padded only when a column follows it.
  local tail = classCol .. jokerCol .. resetCol .. pitsCol .. skipCol
  add(string.format('%-5s %-6s %-22s %-10s %-9s %-5s %s%s',
    'Pos', 'Start', 'Driver', 'Best Lap', 'Laps Led', 'Laps',
    tail ~= '' and string.format('%-' .. timeW .. 's', 'Race Time') or 'Race Time', tail))
  local awards = sessionAwards(final)
  for i, rec in ipairs(final) do
    local excluded   = rec.status == 'dsq'
    local classified = rec.finishTime ~= nil and not excluded
    local pos, finish
    if excluded then
      pos, finish = 'DSQ', rec.outReason or 'Disqualified'
    elseif classified then
      pos, finish = 'P' .. i, finishCell(rec)
    else
      -- A DNF keeps the place it was running in, in the reason text (the Pos
      -- column is fixed width). Finishers stay above every retirement.
      pos = 'DNF'
      finish = (rec.outReason or 'DNF')
        .. (rec.heldPos and (' (was P' .. rec.heldPos .. ')') or '')
    end
    local tag = (i == 1 and classified) and '  << RACE WINNER' or ''
    local jokerVal = race.jokerEnabled and string.format(' %-' .. jokerW .. 's', jokerCell(rec)) or ''
    -- Blocked attempts appended ("3/3+2").
    local resetVal = race.maxResets >= 0
      and string.format(' %-6s', string.format('%d/%d%s', rec.resets or 0, race.maxResets,
        (rec.resetsBlocked or 0) > 0 and ('+' .. rec.resetsBlocked) or '')) or ''
    -- "GT3 P2" in one cell; an unclassified driver in a classed race gets "-".
    local classVal = classed and string.format(' %-12s',
      rec.class and (rec.class .. (rec.classPos and (' P' .. rec.classPos) or ''))
        or '-') or ''
    local skipVal = skipsOn and (' ' .. skipCell(rec)) or ''
    local pitsVal = pitsOn and string.format(' %-6s',
      string.format('%d/%d', rec.pitCounted or 0, pitRule.required)) or ''
    add(string.format('%-5s %-6s %-22s %-10s %-9d %-5d %-' .. timeW .. 's%s%s%s%s%s%s%s',
      pos, rec.gridPos and ('P' .. rec.gridPos) or '-',
      displayName(rec), fmtLap(rec.raceBest), rec.lapsLed or 0, lapsRun(rec), finish,
      classVal, jokerVal, resetVal, pitsVal, skipVal, aliasNote(rec), tag))
  end
  if #final == 0 then add('(no drivers)') end
  -- PER-CLASS RESULTS: a league running two classes publishes two results. The
  -- overall order above stays the truth on the road. Same classification, walked
  -- once per class.
  if classed then
    local order, seen = {}, {}
    for _, rec in ipairs(final) do
      if rec.class and not seen[rec.class] then
        seen[rec.class] = true
        order[#order + 1] = rec.class
      end
    end
    -- Classes in the order their leading car finished.
    for _, cls in ipairs(order) do
      add('')
      add('--- CLASS: ' .. cls .. ' ---')
      add(string.format('%-5s %-6s %-22s %-10s %-5s %s',
        'Pos', 'Start', 'Driver', 'Best Lap', 'Laps', 'Race Time'))
      local n = 0
      for _, rec in ipairs(final) do
        if rec.class == cls then
          n = n + 1
          local finish
          if rec.status == 'dsq' then
            finish = rec.outReason or 'Disqualified'
          elseif rec.finishTime then
            finish = finishCell(rec)
          else
            finish = (rec.outReason or 'DNF')
              .. (rec.classPos and (' (was P' .. rec.classPos .. ' in class)') or '')
          end
          local cpos = (rec.status == 'dsq') and 'DSQ'
            or (rec.finishTime and ('P' .. (rec.classPos or n)) or 'DNF')
          add(string.format('%-5s %-6s %-22s %-10s %-5d %s%s',
            cpos, rec.gridPos and ('P' .. rec.gridPos) or '-',
            displayName(rec), fmtLap(rec.raceBest), lapsRun(rec), finish,
            (n == 1 and rec.finishTime) and '  << CLASS WINNER' or ''))
        end
      end
    end
    add('')
  end
  -- The award lines, omitted when there is no answer.
  local halfRec = awards.halfWayPid and players[awards.halfWayPid] or nil
  local hcRec   = awards.hardChargerPid and players[awards.hardChargerPid] or nil
  if halfRec or hcRec then add('') end
  if halfRec then
    add(string.format(' HALF-WAY LEADER: %s  (led at lap %d of %d)',
      displayName(halfRec), awards.halfWayLap, race.totalLaps))
  end
  if hcRec then
    add(string.format(' HARD CHARGER: %s  (P%d -> P%d, %+d place%s)',
      displayName(hcRec), awards.hardChargerFrom, awards.hardChargerTo,
      awards.hardChargerGain, awards.hardChargerGain == 1 and '' or 's'))
  end
  -- Hits between cars, in a race that scored them (hits.lua).
  for _, l in ipairs(race.hitsResults and race.hitsResults('race', final) or {}) do add(l) end
  -- The championship round, from the cup module (one copy of its arithmetic).
  local cupLines = cupResultsLines and cupResultsLines(cupRound, banked) or nil
  for _, l in ipairs(cupLines or {}) do add(l) end
  add('')
  local text = table.concat(lines, '\n') .. '\n'
  -- Last, so whatever reads the tables above finds them where they were.
  local laps = CFG.lapsInResults and race.lapsResults and race.lapsResults(quali, final) or {}
  if #laps == 0 then return text end
  return text .. table.concat(laps, '\n') .. '\n',
    text .. ' The lap times are left out of this copy: it was too large to send with them.\n\n'
end

-- A copy to every logged-in admin, written into their own BeamNG folder (race
-- admins often have no access to the box). Capped: one BeamMP event must carry
-- it; over the cap `brief` goes instead, and without one they are told so.
-- Returns how many it went to.
local MAX_RESULTS_PUSH = 60000

local function sendResultsToAdmins(name, text, brief)
  if type(text) ~= 'string' or text == '' then return 0 end
  if #text > MAX_RESULTS_PUSH and brief then text = brief end
  local n = 0
  for pid in pairs(authenticatedPlayers) do n = n + 1 end
  if n == 0 then return 0 end
  if #text > MAX_RESULTS_PUSH then
    for pid in pairs(authenticatedPlayers) do
      MP.SendChatMessage(pid, '[PhoenixRM] Results were too large to send to your PC ('
        .. #text .. ' bytes)'
        .. (CFG.saveResultsOnServer and '; the server copy is complete.' or '.'))
    end
    print('[PhoenixRM] Results not sent to admins: ' .. #text .. ' bytes over the '
      .. MAX_RESULTS_PUSH .. ' limit')
    return 0
  end
  for pid in pairs(authenticatedPlayers) do
    MP.TriggerClientEvent(pid, 'RM_ResultsFile', Util.JsonEncode({
      name = name, text = text }))
  end
  print(string.format('[PhoenixRM] Results "%s" sent to %d admin(s), %d bytes',
    name, n, #text))
  return n
end

-- Write `text` into the results folder: `appendText` added to `appendPath`
-- while that file is still there, else `text` as a new dated file. The path,
-- or nil and why.
function resultsOut.writeFile(prefix, text, appendPath, appendText)
  ensureResultsDir()
  local path, mode, body = appendPath, 'a', appendText
  if path then
    local probe = io.open(path, 'r')
    if probe then probe:close() else path = nil end
  end
  if not path then path, mode, body = uniqueResultsPath(prefix), 'w', text end
  local f, err = io.open(path, mode)
  if not f then return nil, tostring(err) end
  f:write(body)
  f:close()
  return path
end

-- One session's results to wherever the Admin panel sends them. `prefix` names
-- the file (results, derby_results, drag_results). Returns what became of
-- them, for the chat line and for Discord, which attaches `text`:
-- { name, text, path = the server's file or nil, sent = admin copies, err }.
-- `rerun` is the stopped race a restart's results go under; `brief` the text for
-- an admin's copy that cannot be sent whole.
function resultsOut.save(prefix, text, rerun, brief)
  local out = { text = text, sent = 0 }
  if CFG.saveResultsOnServer then
    out.path, out.err = resultsOut.writeFile(prefix, text, rerun and rerun.path,
      rerun and rerun.appendText)
  end
  -- The server file's name; else a rerun keeps the stopped race's, so an
  -- admin's copy of that race is replaced by the one holding both.
  out.name = out.path and resultsOut.fileName(prefix, out.path)
    or (rerun and rerun.name) or resultsOut.fileName(prefix)
  if CFG.copyResultsToAdmins then out.sent = sendResultsToAdmins(out.name, text, brief) end
  return out
end

-- Said to the admins logged in when a session's results were kept nowhere:
-- not on the server, on no PC, not posted to Discord. A night's results are
-- gone once the next session starts, so this is never left unsaid.
function resultsOut.noteUnsaved(out, posted)
  if posted or (out and (out.path or (out.sent or 0) > 0)) then return end
  local msg = '[PhoenixRM] These results were not saved anywhere. To keep them, turn on '
    .. 'Save results on the Admin panel (on the server, on admins\' PCs)'
    .. (CFG.onlineFeatures and ' or post them to Discord.' or '.')
  for pid in pairs(authenticatedPlayers) do MP.SendChatMessage(pid, msg) end
  print('[PhoenixRM] Results not saved: Save results is off and nothing was posted to Discord')
end

resultsOut.RESTART_BANNER = '\n##################################################\n'
  .. ' RESTART: the race above was stopped and run again. This is the rerun.\n'
  .. '##################################################\n\n'

-- A race's results again, once race control has ruled on it or they became
-- final (review.lua): over the ones in `out`, on the server and on the admins'
-- PCs. The server's file only while it still holds what was written there, so a
-- hand edit is never lost: the new text then gets a file of its own. `banked` is
-- the race's cup round (cupScoreRace), or nil.
function resultsOut.again(out, banked)
  out = out or {}
  local new = { above = out.above, aboveBrief = out.aboveBrief, appended = out.appended, path = out.path,
    name = out.name, sent = 0 }
  local own, brief = buildResultsText(banked and banked.round, banked)
  new.text = (out.above or '') .. own
  if brief or out.aboveBrief then new.brief = (out.aboveBrief or out.above or '') .. (brief or own) end
  if new.path or CFG.saveResultsOnServer then
    local f = new.path and io.open(new.path, 'r')
    local there = f and f:read('a')
    if f then f:close() end
    if not new.path or (there and there ~= out.text) then
      ensureResultsDir()
      new.path = uniqueResultsPath('results')
      new.name = resultsOut.fileName('results', new.path)
    end
    local w, err = io.open(new.path, 'w')
    if w then
      w:write(new.text)
      w:close()
    else
      new.err = tostring(err)
      print('[PhoenixRM] Failed to write results: ' .. new.err)
    end
  end
  new.name = new.name or resultsOut.fileName('results')
  if CFG.copyResultsToAdmins then new.sent = sendResultsToAdmins(new.name, new.text, new.brief) end
  return new
end

local function writeResults(cupRound)
  local own, brief = buildResultsText(cupRound)
  -- A RERUN GOES UNDER THE RACE IT REPLACES, so a restart can never leave one
  -- of the two unaccounted for. The stopped race's results ride in memory
  -- (race.appendTo), so every copy holds both: the server's file has the rerun
  -- added to it, or both written to a new one if that file has gone.
  local prior = race.appendTo
  race.appendTo = nil
  local banner = resultsOut.RESTART_BANNER
  local text = prior and (prior.text .. banner .. own) or own
  if prior and (prior.brief or brief) then
    brief = (prior.brief or prior.text) .. banner .. (brief or own)
  end
  local out = resultsOut.save('results', text, prior and {
    path = prior.path, name = prior.name, appendText = banner .. own }, brief)
  out.appended, out.brief = prior ~= nil, brief
  out.above = prior and prior.text .. banner or nil
  out.aboveBrief = prior and prior.brief and prior.brief .. banner or nil
  race.lastResults = out
  return out
end

-- ---------------------------------------------------------------------------
-- Joker lap ruling (Module 2)
-- ---------------------------------------------------------------------------
-- Clients police the joker live (lap 1 per jokerLap1) and report each
-- completion. At the flag a finisher short of the runs owed (one, or two after a
-- jump start) is disqualified, and so is one over them under jokerExtra 'dsq';
-- under 'time' the extra runs were timed already.
local function applyJokerRuling()
  if not race.jokerEnabled then return 0 end
  -- Never on a track with no joker gates (it would disqualify every finisher);
  -- arming is refused up front too, but this is the line that matters.
  if race.jokerGates == 0 then
    print('[PhoenixRM] Joker ruling skipped: the track has no joker gates')
    return 0
  end
  local excluded = 0
  for _, rec in pairs(players) do
    local taken, due = rec.jokerTaken or 0, rec.jokerDue or 1
    if rec.status == 'finished' and (taken < due or (taken > due and race.jokerExtra == 'dsq')) then
      rec.status = 'dsq'
      rec.outReason = taken < due
        and 'Disqualified - Missed Joker'
        or  'Disqualified - Extra Joker'
      excluded = excluded + 1
      print(string.format('[PhoenixRM] Joker ruling: %s %s (took it %d time(s))',
        rec.name, rec.outReason, rec.jokerTaken or 0))
    end
  end
  return excluded
end

-- ---------------------------------------------------------------------------
-- Session lifecycle (shared by racing and qualifying)
-- ---------------------------------------------------------------------------
-- One lifecycle, two sets of rules: ask the session, not the phase name.

local function isQualiSession()
  return race.sessionKind == 'quali'
end

-- The crossing count the current session runs to, or nil (no lap target).
local function sessionLapTarget()
  -- A sprint is one traversal; race.totalLaps is left alone for the next circuit.
  if race.pointToPoint then return 1 end
  if isQualiSession() then
    if race.qualiLapLimit <= 0 then return nil end
    -- Crossings, not timed laps: the out lap goes on top of the allowance.
    return race.qualiLapLimit + (outLapOwed() and 1 or 0)
  end
  -- A race's first lap counts (it just sets no lap TIME), so a head-on out lap
  -- comes out of the distance. A timed race has no lap target; endurance keeps
  -- one.
  if race.raceMode == 'timed' then return nil end
  -- A PACE LAP is not a racing lap, so it goes on top.
  return raceDistance() + (paceLapArmed() and 1 or 0)
end

-- The status while circulating; presentation only (checks use onTrack).
local function runningStatus()
  return isQualiSession() and 'qualifying' or 'racing'
end

local function onTrack(rec)
  return rec ~= nil and (rec.status == 'racing' or rec.status == 'qualifying')
end

-- Lights out, cars circulating: laps, telemetry and the clock count.
local function sessionRunning()
  return race.phase == 'racing' or race.phase == 'qualifying'
end

-- Under way (countdown included): no rule may move under the drivers.
local function sessionUnderWay()
  return race.phase == 'countdown' or race.phase == 'racing' or race.phase == 'qualifying'
end

-- ONE SESSION AT A TIME: a race grid is not formed over a derby or a drag pass.
-- They take the same field, and a derby left formed up behind a race once
-- replaced every guest's race table with its own empty board. True when it
-- refused (and told the admin why). On `race`, not a local: main.lua is at
-- Lua's 200-locals ceiling.
function race.otherSessionRefuses(pid, action)
  local busy = (race.derbyUnderWay() and 'A derby is formed up or running: press End Derby')
    or (race.dragUnderWay() and 'A drag pass is on the strip: let it finish')
  if not busy then return false end
  MP.SendChatMessage(pid, '[PhoenixRM] ' .. busy .. ' first, then ' .. action .. '.')
  print('[PhoenixRM] ' .. action .. ' refused: ' .. busy:match('^[^:]+'):lower())
  return true
end

-- The opening of an admin command with a payload: authenticate, optionally
-- refuse mid-session (`idle`), decode. One function so no handler forgets a
-- guard; nil means return.
local function adminPayload(pid, rawData, idle)
  if not requireAuth(pid) then return nil end
  if idle and sessionUnderWay() then return nil end
  if type(rawData) ~= 'string' or rawData == '' then return nil end
  local ok, data = pcall(Util.JsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return nil end
  return data
end

-- How many drivers are still circulating.
local function driversOnTrack()
  local n = 0
  for _, rec in pairs(players) do
    if onTrack(rec) then n = n + 1 end
  end
  return n
end

-- Take one driver off the track as finished: THE single path (lap target,
-- expired-clock final lap, grace timeout, the finish countdown). `atLine` false
-- is a car taken where it stood: classified on the laps it had completed.
local function retireDriver(rec, reason, atLine)
  if not onTrack(rec) then return false end
  rec.status = 'finished'
  -- RACE time, from the green: the pace lap is nobody's race.
  rec.finishTime = race.time - race.greenAt
  -- A crossing does not advance currentLap, so at the line it IS the count.
  local n = rec.currentLap or 0
  rec.atLine   = atLine == true
  rec.lapsDone = rec.atLine and n or math.max(n - 1, 0)
  race.finishSeq = race.finishSeq + 1
  rec.finishSeq  = race.finishSeq
  -- The RESET ghost ends here. The finished ghost is derived from status by
  -- finishedRoster, not an event.
  clearGhost(rec.id, 'driver finished')
  -- A lift still owed at the flag can no longer be served: it becomes time
  -- NOW, before the place below is worked out, so it counts.
  if race.sessionKind == 'race' then race.convertLift(rec, 'at the flag') end
  -- So does a black flag still inside its window: the stop it did not make.
  if race.sessionKind == 'race' then race.convertBlack(rec) end
  -- Mandatory pit stops short: time on now, for the same reason; or marked
  -- for the disqualification finishSession rules.
  if race.sessionKind == 'race' then race.pitStopsAtFlag(rec) end
  -- Their place: in a race, where the classification puts them (laps first,
  -- so not simply how many are home); in qualifying, the count home.
  local place = 0
  if race.sessionKind == 'race' then
    for i, r in ipairs(raceClassification()) do
      if r == rec then place = i break end
    end
  else
    for _, r in pairs(players) do
      if r.status == 'finished' then place = place + 1 end
    end
  end
  -- With a penalty on this car's time, a car still out can finish inside it.
  forceSpectate(rec.id, reason, 'race', place,
    race.sessionKind == 'race'
      and ((rec.penaltySeconds or 0) > 0 or (rec.pitStopPenalty or 0) > 0))
  return true
end

-- A race car home at the line. The first puts the checkered flag out; the
-- finishAfter-th starts the finish countdown. Nobody else is flagged off by
-- it: lapped cars race on until they finish or the countdown runs out.
race.noteFinisher = function (rec)
  if not race.flagOut then
    race.flagOut = true
    MP.SendChatMessage(-1, '[PhoenixRM] CHECKERED FLAG: ' .. displayName(rec) .. ' wins.')
  end
  if race.closeAt or race.finishTimer <= 0 or driversOnTrack() == 0 then return end
  local home = 0
  for _, r in pairs(players) do
    if r.status == 'finished' and r.atLine then home = home + 1 end
  end
  if home < race.finishAfter then return end
  race.closeAt = race.time + race.finishTimer
  notifyField('flag', 'RACE ENDS IN ' .. race.finishTimer .. 's',
    'Complete the distance to finish. Then laps completed decide the order.', 'checkered')
  MP.SendChatMessage(-1, string.format('[PhoenixRM] %d car%s home: the race closes in %d seconds.',
    home, home == 1 and '' or 's', race.finishTimer))
  print(string.format('[PhoenixRM] Finish countdown: %ds after %d car(s) home, %d still out',
    race.finishTimer, home, driversOnTrack()))
end

-- Retire without a finish: THE one way a record becomes a DNF. Classified
-- BEHIND THE LAST CAR THAT CAN STILL FINISH (finishers and running cars ahead),
-- so two retirements never share a place.
local function retireAsDnf(rec, reason)
  if not rec then return false end
  rec.status = 'dnf'
  rec.outReason = rec.outReason or reason
  -- A lift owed is discarded: there is no race time for it to go on. Warnings
  -- and penalty seconds stay, for the results.
  rec.liftOwed, rec.liftDeadline, rec.liftWindowLeft = 0, nil, nil
  race.dropBlack(rec)
  -- Where they were running, kept apart from where they classify.
  if rec.heldPos == nil then
    rec.heldPos = rec.position or rec.gridPos
  end
  if rec.dnfPos == nil then
    local ahead = 0
    for _, other in pairs(players) do
      if other ~= rec and (onTrack(other) or other.finishTime ~= nil) then
        ahead = ahead + 1
      end
    end
    rec.dnfPos = ahead + 1
  end
  return true
end

-- Forward declaration: one grid-forming function for both entry points.
local formGrid

-- Give a field their cars back: THE mass-respawn path. Takes SNAPSHOT arrays
-- (building a list mid-release once reached only the last name), which also
-- lets the derby share it. Each participant is told its place for the stagger;
-- bystanders only get the lock lifted.
local function respawnField(source, participants, bystanders)
  source = source or 'race'
  for i, rec in ipairs(participants) do
    MP.TriggerClientEvent(rec.id, 'RM_ReleaseSpectate', Util.JsonEncode({
      source = source, order = i, count = #participants,
    }))
  end
  for _, rec in ipairs(bystanders or {}) do
    MP.TriggerClientEvent(rec.id, 'RM_ReleaseSpectate', Util.JsonEncode({ source = source }))
  end
  print(string.format('[PhoenixRM] Respawning %d %s participant(s) (%d bystander(s))',
    #participants, source, bystanders and #bystanders or 0))
end

-- The racing field, in grid order, handed to respawnField above.
local function respawnAll(source)
  local field = {}
  for _, rec in pairs(players) do
    -- Not to a driver who has gone: BeamMP logs an error for each.
    if not rec.away then field[#field + 1] = rec end
  end
  table.sort(field, function (a, b)
    return (a.gridPos or math.huge) < (b.gridPos or math.huge)
      or ((a.gridPos or math.huge) == (b.gridPos or math.huge) and a.id < b.id)
  end)

  local participants, bystanders = {}, {}
  for _, rec in ipairs(field) do
    -- A driver left off for want of a car never took part: a bystander.
    if rec.gridPos or (isEntrant(rec) and not rec.leftOff) then
      participants[#participants + 1] = rec
    else
      bystanders[#bystanders + 1] = rec
    end
  end
  respawnField(source or 'race', participants, bystanders)
end

-- THE HEAT RESULT, onto the records: each driver's place within this heat, and
-- whether it transfers. The heat's drivers in order, and how many do. Worked
-- out again for a late ruling (review.lua), so it touches nothing else.
race.heatResult = function ()
  local list, through = {}, 0
  for _, rec in ipairs(raceClassification()) do
    -- Only the drivers in THIS heat, and counted within it, not from the list
    -- index: by heat 2 earlier heats' drivers sort above, and the index
    -- transferred nobody.
    if rec.heat == race.heatCurrent then
      list[#list + 1] = rec
      rec.heatPos = #list
      -- A disqualification never transfers.
      rec.transferred = (rec.status ~= 'dsq') and (#list <= race.heatTransfer) or false
      if rec.transferred then through = through + 1 end
    end
  end
  return list, through
end

-- The single exit for every way a session ends: stop the clock, put every car
-- back, then that session's own rules.
local function finishSession(reason)
  MP.CancelEventTimer('RM_CountdownTick')
  -- A session ended during its pace lap must not leave `pacing` set.
  race.pacing    = false
  race.paceArmed = false
  -- The caution goes with the session; cautionCount stays for the results file.
  race.caution   = false
  -- ...and neither pending call outlives it.
  race.cautionPending = false
  race.restartPending = false
  race.restartLap     = nil
  race.cautionLucky   = nil
  thawOrder()
  race.finalLap     = false
  race.finalLapLeft = 0
  race.raceExpired  = false
  race.raceExpiredAt = nil
  race.lastLapNum   = nil
  race.closeAt, race.flagOut = nil, false
  -- No reset ghost outlives the session; the respawn has its own placement ghost.
  clearAllGhosts('session ended: ' .. tostring(reason))
  if isQualiSession() then
    if race.lapsFinish then race.lapsFinish() end
    -- Qualifying drops back to waiting: Generate Grid comes next, ordered by these
    -- times.
    race.phase = 'waiting'
    race.qualiOver = os.time()
    local field = {}
    for _, rec in pairs(players) do
      if onTrack(rec) then rec.status = 'waiting' end
      -- Kept from here for a driver who leaves. No sooner: one on two
      -- connections would have their time on both.
      if (rec.qualiLaps or 0) > 0 then rec.qualiRec = rec end
      rememberIdentity(rec)
      field[#field + 1] = rec
    end
    -- Back before their old connection was gone, and no laps since: the record
    -- they left is theirs.
    for _, rec in ipairs(field) do
      local left = not rec.qualiRec and race.isHere(rec) and race.leftBy(rec)
      if left then race.moveRecord(left, rec) end
    end
    -- Qualifying points are held for the race's round (no-op without a cup).
    if cupOnSessionComplete then
      local done, err = pcall(cupOnSessionComplete, 'quali')
      if not done then print('[PhoenixRM] Cup scoring failed: ' .. tostring(err)) end
    end
    if race.recordsSession then race.recordsSession('quali') end
    respawnAll('race')
    broadcastState()
    MP.SendChatMessage(-1, '[PhoenixRM] Qualifying is over: ' .. reason .. '.')
    print('[PhoenixRM] Qualifying closed: ' .. reason)
    if race.discordPost then race.discordPost('quali', { reason = reason }) end
    return
  end

  local excluded = applyJokerRuling()
  -- And a required pit stop not served in its window, ruled the same way.
  local unserved = race.pitRuling()
  -- And mandatory pit stops not made, under the disqualify rule.
  race.pitStopRuling()
  race.phase = 'finished'
  race.closedAt = os.time()
  if race.lapsFinish then race.lapsFinish() end
  -- Before the cup, which may count the hit points.
  if race.hitsFinish then race.hitsFinish() end
  -- The heat result, recorded once final (after the joker ruling, so an excluded
  -- driver never transfers), onto the record and the identity registry.
  if race.heatCount > 0 and race.heatCurrent > 0 then
    local order, transferred = race.heatResult()
    for _, rec in ipairs(order) do rememberIdentity(rec) end
    print(string.format('[PhoenixRM] Heat %d classified: %d transfer to the feature',
      race.heatCurrent, transferred))
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] HEAT %d COMPLETE: %d driver%s transferred to the feature.',
      race.heatCurrent, transferred, transferred == 1 and '' or 's'))
  end
  -- The race as it closed, for race control to rule on after it (review.lua).
  -- Not one stopped to be run again.
  local review = race.reviewOpen and not race.voided and race.reviewOpen(reason) or nil
  -- The cup is scored AFTER the joker ruling, and the round it banks is carried
  -- to the results file (a cup at its cap scores nothing, and "the current
  -- round" would then print the previous race's points).
  -- PROTECTED, and skipped for a race stopped to be restarted: the cup must
  -- never cost the results file, and a race run again is not a round.
  local cupRound, cupRows = nil, nil
  if cupOnSessionComplete and not race.voided then
    local done, round, rows = pcall(cupOnSessionComplete, 'race')
    if done then cupRound, cupRows = round, rows
    else print('[PhoenixRM] Cup scoring failed: ' .. tostring(round)) end
  end
  -- After the joker ruling too: a disqualified lap sets no record.
  local laps = race.recordsSession and race.recordsSession('race') or nil
  respawnAll('race')
  broadcastState()
  if excluded > 0 then
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] Joker lap ruling: %d driver%s disqualified for not taking the Joker Route '
        .. (race.jokerExtra == 'dsq' and 'exactly as owed.' or 'as owed.'),
      excluded, excluded == 1 and '' or 's'))
  end
  if unserved > 0 then
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] Pit ruling: %d driver%s disqualified for a penalty not served in the pits.',
      unserved, unserved == 1 and '' or 's'))
  end
  print('[PhoenixRM] Race over: ' .. reason)
  if race.hitsAnnounce then race.hitsAnnounce('race', raceClassification()) end
  race.closedHow = race.voided
    and (race.voided .. '. Not scored in the cup; the rerun is added below.') or reason
  race.lastResults = nil
  local ok, out = pcall(writeResults, cupRound)
  race.closedHow = nil
  if not ok then
    print('[PhoenixRM] Failed to build the results: ' .. tostring(out))
    out = nil
  elseif out.err then
    print('[PhoenixRM] Failed to write results: ' .. out.err)
  end
  if out and out.path then
    MP.SendChatMessage(-1, '[PhoenixRM] Session complete! Results saved on the server: ' .. out.path
      .. (out.appended and ' (added below the race it restarted)' or ''))
    print('[PhoenixRM] Results written to ' .. out.path)
  else
    MP.SendChatMessage(-1, '[PhoenixRM] Session complete!')
  end
  -- Not a race stopped to be run again: the rerun posts, with both in its file.
  local posted = false
  if race.discordPost and not race.voided then
    posted = race.discordPost('race', { reason = reason, file = out and out.path,
      results = out and { name = out.name, text = out.text },
      post = review and review.post, standing = review and review.standing,
      ends = review and review.ends })
  end
  -- The League Manager link, when this server has one (prlm.lua).
  if race.prlmSession and not race.voided then
    posted = race.prlmSession('race', { reason = reason, file = out and out.path,
      name = out and out.name, restart = out and out.appended,
      post = review and review.post, hold = review and review.hold }) or posted
  end
  -- A stopped race is kept for its rerun, which is the one that says so.
  if not race.voided then resultsOut.noteUnsaved(out, posted) end
  race.closedAt = nil
  if review then race.reviewFiled(cupRows, laps, out) end
end

-- Close a race with a car home: everyone still out is classified where they
-- stand, on laps completed. The countdown's end, and End Race after the flag.
-- Retired in running order, so each is told the place it keeps.
race.closeField = function (reason)
  race.closeAt = nil
  local out = {}
  for _, rec in pairs(players) do
    if onTrack(rec) then out[#out + 1] = rec end
  end
  table.sort(out, raceOrderLess)
  for _, rec in ipairs(out) do
    retireDriver(rec, 'Race over: classified on the laps you completed', false)
  end
  if #out > 0 then
    MP.SendChatMessage(-1, string.format('[PhoenixRM] Race closed (%s): %d car%s classified '
      .. 'on laps completed.', reason, #out, #out == 1 and '' or 's'))
  end
  finishSession(reason)
end

-- ---------------------------------------------------------------------------
-- Session state machine (UI commands relayed by the client bridge)
-- ---------------------------------------------------------------------------

-- Start Qualifying: wipe the previous session's times and form the qualifying
-- grid through the SAME path as Generate Grid, so three laps mean three laps
-- from a standing start. Names and entry decisions survive (identity registry).
function RM_onStartQualifying(pid)
  if not requireAuth(pid) then return end
  if sessionUnderWay() then return end
  -- Before anything is wiped: a refused Start Quali changes nothing.
  if race.otherSessionRefuses(pid, 'Start Qualifying') then return end
  race.appendTo = nil
  MP.CancelEventTimer('RM_CountdownTick')
  wipe(players)
  race.forgetQuali()
  wipe(lapFirsts)
  race.bestLapTime, race.bestLapPid = nil, nil
  race.time = 0.0
  race.endsAt, race.endReason = nil, nil
  race.qualiTime = 0.0
  if not formGrid('quali', MP.GetPlayerName(pid) or pid) then return end
  print(string.format('[PhoenixRM] Qualifying grid formed by %s (%d entrant(s), entry: %s%s%s)',
    MP.GetPlayerName(pid) or pid, entrantCount(), 'everyone races',
    race.qualiLapLimit > 0 and (', ' .. race.qualiLapLimit .. ' timed lap limit') or '',
    race.qualiTimeLimit > 0 and (', ' .. race.qualiTimeLimit .. 's limit') or ''))
  MP.SendChatMessage(-1, string.format(
    '[PhoenixRM] Qualifying grid formed (%s%s). Start Countdown to begin the session.',
    race.qualiLapLimit > 0
      and (race.qualiLapLimit .. ' timed lap' .. (race.qualiLapLimit == 1 and '' or 's'))
      or 'unlimited laps',
    outLapOwed() and ' + an out lap that is not timed' or ''))
end


-- A driver retires from a running session: their own call, no admin needed. A
-- CLASSIFIED retirement (results, cup), then spectating like a finisher.
function RM_onRetire(pid)
  local rec = players[pidKey(pid)]
  if not rec then return end
  if not sessionUnderWay() then
    MP.SendChatMessage(pid, '[PhoenixRM] Nothing to retire from.')
    return
  end
  if not onTrack(rec) then return end
  retireAsDnf(rec, 'Retired')
  clearGhost(rec.id, 'driver retired')
  forceSpectate(rec.id, 'You retired from the session', 'race')
  MP.SendChatMessage(-1, string.format('[PhoenixRM] %s RETIRED (classified P%d).',
    rec.name, rec.dnfPos or 0))
  print(string.format('[PhoenixRM] %s retired, classified P%s',
    rec.name, tostring(rec.dnfPos)))
  -- The last car out: the session is over, as when it disconnects. It stayed
  -- RUNNING with nobody left to end it.
  if sessionRunning() and driversOnTrack() == 0 then
    finishSession('every driver is home or out')
    return
  end
  broadcastState()
end

function RM_onSetSpectating(pid, rawData)
  local rec = ensurePlayer(pid)
  if not rec then return end
  local want = true
  if type(rawData) == 'string' and rawData ~= '' then
    local ok, data = pcall(Util.JsonDecode, rawData)
    if ok and type(data) == 'table' and data.spectating ~= nil then
      want = data.spectating == true or data.spectating == 1
    end
  end
  -- Already in that state: answer anyway, so every press resyncs a panel that
  -- has drifted.
  if rec.spectating == want then
    broadcastState(pid)
    return
  end
  -- Neither direction mid-session: the field is decided at the grid, and leaving
  -- a running race is Retire.
  if sessionUnderWay() then
    MP.SendChatMessage(pid, want
      and '[PhoenixRM] A session is running. Use Retire to pull out of it; you '
        .. 'can sit the next one out once this ends.'
      or  '[PhoenixRM] A session is running: you can rejoin the field when it ends.')
    return
  end
  rec.spectating = want
  -- Into the registry, or the next online purge silently undoes it.
  rememberIdentity(rec)
  if want then
    -- The car stays where it is, as a ghost (a BeamMP delete is for everyone).
    rec.bystander = true
    -- Hand the slot back, or their client stays parked on the grid all race.
    rec.gridPos = nil
    rec.status  = 'waiting'
    assignGridSlot(rec.id, nil)
    MP.SendChatMessage(-1, '[PhoenixRM] ' .. rec.name .. ' is spectating.')
    -- The last unready driver may have been this one.
    if race.phase == 'grid' then race.announceIfAllReady() end
  else
    rec.bystander = nil
    MP.SendChatMessage(-1, '[PhoenixRM] ' .. rec.name .. ' rejoined the field'
      .. (race.carOut(rec) and ' (no car spawned yet: spawn one to take a slot).' or '.'))
    -- While the grid is being called, rejoining means the back of it.
    race.callLate(rec)
  end
  print(string.format('[PhoenixRM] %s set spectating=%s', rec.name, tostring(want)))
  -- The derby and drag panels derive their fields from this list.
  if derbyEntryListChanged then derbyEntryListChanged() end
  race.dragEntryChanged()
  -- Twice: everyone gets the entrant count, and this player gets youSpectating
  -- (targeted sends only).
  broadcastState()
  broadcastState(pid)
end


-- ---------------------------------------------------------------------------
-- Qualifying session rules
-- ---------------------------------------------------------------------------
-- Nametag aliases: the server holds the SWITCH only (it cannot rename anyone).
-- Clients add a suffix through setPlayerNickSuffix (see nametag.apply).
function RM_onSetNametags(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  race.nametags = data.enabled == true or data.enabled == 1
  broadcastState()
  print('[PhoenixRM] Display names on nametags '
    .. (race.nametags and 'ENABLED' or 'disabled')
    .. ' by ' .. (MP.GetPlayerName(pid) or pid))
end

-- Start from the pit stalls, for qualifying or the race (`session`): the
-- switch (`enabled`) and which car goes in which stall (`order`, 'grid' or
-- 'assigned'), either or both. Takes effect at the next grid; locked while a
-- session is under way. Whether the stalls are actually used is decided as
-- the grid forms (race.pitGridProblem).
function RM_onSetPitStart(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  if data.session ~= 'quali' and data.session ~= 'race' then return end
  local quali = data.session == 'quali'
  local what = {}
  if data.enabled ~= nil then
    local on = data.enabled == true or data.enabled == 1
    if quali then race.qualiFromPits = on else race.raceFromPits = on end
    what[#what + 1] = on and 'ENABLED' or 'disabled'
  end
  if data.order == 'grid' or data.order == 'assigned' then
    if quali then race.qualiPitOrder = data.order else race.racePitOrder = data.order end
    what[#what + 1] = data.order == 'assigned' and 'assigned stalls' or 'grid order'
  end
  if #what == 0 then return end
  broadcastState()
  print(string.format('[PhoenixRM] %s from the pit stalls: %s by %s',
    quali and 'Qualifying' or 'Race', table.concat(what, ', '), MP.GetPlayerName(pid) or pid))
end

-- Mandatory pit stops: { required, missed = 'dsq'|'time', seconds }. Locked
-- while a session is under way, like the checkpoint skip rules.
function RM_onSetPitStopRule(pid, rawData)
  if not requireAuth(pid) then return end
  if sessionUnderWay() then
    MP.SendChatMessage(pid, '[PhoenixRM] Mandatory pit stops are locked while a session '
      .. 'is running. Change them before the next one.')
    broadcastState(pid)
    return
  end
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  local n = tonumber(data.required)
  if n and n == n then race.pitStopsRequired = math.min(math.max(math.floor(n), 0), 10) end
  if data.missed == 'dsq' or data.missed == 'time' then race.pitStopMissed = data.missed end
  n = tonumber(data.seconds)
  if n and n == n then race.pitStopPenaltySeconds = race.halfStep(n, 1, 600) end
  n = tonumber(data.wrongStall)
  if n and n == n then race.pitWrongStallSeconds = race.halfStep(n, 0, 60) end
  n = tonumber(data.repair)
  if n and n == n then race.pitRepairSeconds = race.halfStep(n, 0, 120) end
  n = tonumber(data.tires)
  if n and n == n then race.pitTireSeconds = race.halfStep(n, 0, 30) end
  n = tonumber(data.fuel)
  if n and n == n then race.pitFuelSeconds = race.halfStep(n, 0, 60) end
  n = tonumber(data.fuelTank)
  if n and n == n then race.pitFuelTankSeconds = race.halfStep(n, 0, 300) end
  n = tonumber(data.fuelLimit)
  if n and n == n then race.pitFuelLimit = math.min(math.max(math.floor(n + 0.5), 0), 2000) end
  n = tonumber(data.tireSet)
  if n and n == n then race.pitTireSetSeconds = race.halfStep(n, 0, 60) end
  if type(data.allowFuel) == 'boolean' then race.pitAllowFuel = data.allowFuel end
  if type(data.allowTires) == 'boolean' then race.pitAllowTires = data.allowTires end
  if type(data.allowRepair) == 'boolean' then race.pitAllowRepair = data.allowRepair end
  if data.tireChange == 'set' or data.tireChange == 'pair' or data.tireChange == 'single' then
    race.pitTireChange = data.tireChange
  end
  if type(data.lockPlan) == 'boolean' then race.pitLockPlan = data.lockPlan end
  broadcastState()
  local allowed = {}
  if race.pitAllowFuel then allowed[#allowed + 1] = 'fuel' end
  if race.pitAllowTires then allowed[#allowed + 1] = 'tires' end
  if race.pitAllowRepair then allowed[#allowed + 1] = 'repair' end
  print(string.format('[PhoenixRM] Mandatory pit stops set by %s: %d, missed: %s; '
      .. 'wrong stall: %s; repair %gs, tires %gs each or %gs a set, fuel %gs + %gs a tank, %s; allowed: %s; '
      .. 'tires by the %s; strategy %s', MP.GetPlayerName(pid) or pid,
    race.pitStopsRequired,
    race.pitStopMissed == 'time' and string.format('+%.1fs per stop', race.pitStopPenaltySeconds)
      or 'disqualified',
    race.pitWrongStallSeconds > 0 and string.format('+%.1fs', race.pitWrongStallSeconds) or 'off',
    race.pitRepairSeconds, race.pitTireSeconds, race.pitTireSetSeconds, race.pitFuelSeconds,
    race.pitFuelTankSeconds,
    race.pitFuelLimit > 0 and string.format('up to %dL', race.pitFuelLimit) or 'full',
    #allowed > 0 and table.concat(allowed, ', ') or 'nothing',
    race.pitTireChange == 'set' and 'set' or race.pitTireChange == 'pair' and 'pair' or 'tire',
    race.pitLockPlan and 'locked to every allowed service' or 'the drivers\' own'))
end

-- Tires: { on, rate, grip, flat } wear, { warmup, warmRate, coldGrip } heat,
-- { resetFresh, brakeHeat, heatWear, overheat, hotGrip, brakeCooling, optOut }.
-- A key left out is left as it is. Locked while a session is under way, like
-- the pit stop rules: a race is driven on the tires it started with.
function RM_onSetTireWear(pid, rawData)
  if not requireAuth(pid) then return end
  if sessionUnderWay() then
    MP.SendChatMessage(pid, '[PhoenixRM] Tire wear is locked while a session is running. '
      .. 'Change it before the next one.')
    broadcastState(pid)
    return
  end
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  if data.on ~= nil then race.tireWear = data.on == true end
  local n = tonumber(data.rate)
  if n and n == n then race.tireWearRate = math.min(math.max(math.floor(n + 0.5), 10), 1000) end
  n = tonumber(data.grip)
  if n and n == n then race.tireWearGrip = math.min(math.max(math.floor(n + 0.5), 50), 99) end
  if data.flat ~= nil then race.tireWearFlat = data.flat == true end
  if data.warmup ~= nil then race.tireWarmup = data.warmup == true end
  n = tonumber(data.warmRate)
  if n and n == n then race.tireWarmupRate = math.min(math.max(math.floor(n + 0.5), 25), 400) end
  n = tonumber(data.coldGrip)
  if n and n == n then race.tireColdGrip = math.min(math.max(math.floor(n + 0.5), 50), 99) end
  if data.resetFresh ~= nil then race.tireResetFresh = data.resetFresh == true end
  if data.brakeHeat ~= nil then race.tireBrakeHeat = data.brakeHeat == true end
  if data.heatWear ~= nil then race.tireHeatWear = data.heatWear == true end
  if data.overheat ~= nil then race.tireOverheat = data.overheat == true end
  n = tonumber(data.hotGrip)
  if n and n == n then race.tireHotGrip = math.min(math.max(math.floor(n + 0.5), 50), 99) end
  if data.brakeCooling ~= nil then race.brakeCooling = data.brakeCooling == true end
  if data.optOut ~= nil then race.tireOptOut = data.optOut == true end
  broadcastState()
  print(string.format('[PhoenixRM] Tires set by %s: wear %s; warm-up %s', MP.GetPlayerName(pid) or pid,
    race.tireWear and string.format('on, %d%% rate, %d%% grip when worn%s', race.tireWearRate,
      race.tireWearGrip, race.tireWearFlat and ', flat at 0%' or '')
      or 'off',
    race.tireWarmup and string.format('on, %d%% rate, %d%% grip cold', race.tireWarmupRate, race.tireColdGrip)
      or 'off')
    .. (race.tireWarmup and race.tireBrakeHeat and '; brake heat' or '')
    .. (race.tireWear and race.tireWarmup and race.tireHeatWear and '; heat changes wear' or '')
    .. (race.tireWarmup and race.tireOverheat and string.format('; overheating, %d%% grip hot', race.tireHotGrip) or '')
    .. (race.tireResetFresh and '; fresh on every reset' or '')
    .. (race.brakeCooling and '; drivers set brake cooling' or '')
    .. (race.tireOptOut and '; drivers may switch them off between events' or ''))
end

-- Ghost qualifying: enforced client-side; the server holds the switch.
-- { enabled, invisible }: invisible missing leaves it as it is.
function RM_onSetGhostQuali(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  race.ghostQuali = data.enabled == true or data.enabled == 1
  if data.invisible ~= nil then
    race.ghostQualiInvisible = data.invisible == true or data.invisible == 1
  end
  broadcastState()
  print('[PhoenixRM] Ghost qualifying ' .. (race.ghostQuali and 'ENABLED' or 'disabled')
    .. (race.ghostQualiInvisible and ' (rivals invisible)' or '')
    .. ' by ' .. (MP.GetPlayerName(pid) or pid))
end

-- Drafting: { enabled }. Enforced client-side. Locked while a session is
-- under way: a race is driven on the air it started with.
function RM_onSetDrafting(pid, rawData)
  if not requireAuth(pid) then return end
  if sessionUnderWay() then
    MP.SendChatMessage(pid, '[PhoenixRM] Drafting is locked while a session is running. '
      .. 'Change it before the next one.')
    broadcastState(pid)
    return
  end
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  race.drafting = data.enabled == true or data.enabled == 1
  broadcastState()
  print('[PhoenixRM] Drafting ' .. (race.drafting and 'on' or 'OFF')
    .. ' by ' .. (MP.GetPlayerName(pid) or pid))
end

-- Qualifying length: a lap allowance, a time limit, or neither (0). Locked
-- while a session runs.
function RM_onSetQualiLimits(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  local laps = tonumber(data.laps)
  local secs = tonumber(data.seconds)
  if laps then
    laps = math.floor(laps)
    if laps < 0 then laps = 0 elseif laps > CFG.maxQualiLaps then laps = CFG.maxQualiLaps end
    race.qualiLapLimit = laps
  end
  if secs then
    secs = math.floor(secs)
    if secs < 0 then secs = 0 elseif secs > CFG.maxQualiTime then secs = CFG.maxQualiTime end
    race.qualiTimeLimit = secs
  end
  broadcastState()
  print(string.format('[PhoenixRM] Qualifying limits set by %s: %s laps, %s',
    MP.GetPlayerName(pid) or pid,
    race.qualiLapLimit == 0 and 'unlimited' or tostring(race.qualiLapLimit),
    race.qualiTimeLimit == 0 and 'no time limit' or (race.qualiTimeLimit .. 's')))
end

-- Close qualifying (finishSession does the work).
local function endQualifying(reason)
  if race.phase ~= 'qualifying' or not isQualiSession() then return end
  finishSession(reason)
end

-- The qualifying clock ran out. This does NOT end the session: it arms the final
-- lap, and each driver's next S/F crossing ends their session (the same removal
-- and respawn as a lap limit). Ending it outright left cars loose on a dead
-- circuit, never told.
local function beginFinalLap()
  if race.finalLap then return end
  -- Nobody out there: close cleanly instead of arming a state nothing leaves.
  if driversOnTrack() == 0 then
    endQualifying('the time limit expired')
    return
  end
  race.finalLap     = true
  race.finalLapLeft = CFG.finalLapGrace
  broadcastState()
  notifyField('session', 'TIME EXPIRED', 'The lap you are on is your '
    .. 'FINAL LAP. Your session ends as you cross the line.')
  print(string.format('[PhoenixRM] Qualifying time expired: final lap armed for %d driver(s)',
    driversOnTrack()))
end

-- TIMED RACE: the leader took the line after the clock expired, so `fromLap` is
-- the last lap. Everyone finishes by COMPLETING it, not at their next crossing
-- (that would end a car just behind the leader a lap early). The checkered flag
-- (race.finalLap) comes later, when the first car completes it.
local function armRaceFinalLap(fromLap, why)
  if race.lastLapNum then return end
  if driversOnTrack() == 0 then
    finishSession(why or 'the time limit expired')
    return
  end
  race.lastLapNum = fromLap
  broadcastState()
  local shown = race.boardLap(nil, fromLap)
  notifyField('flag', 'FINAL LAP', 'The leader has taken the line. '
    .. 'Everyone still running finishes at the end of lap ' .. shown .. '.', 'white')
  print(string.format('[PhoenixRM] Timed race: final lap is lap %d (%s), %d driver(s) out',
    shown, why or 'leader crossed after the clock expired', driversOnTrack()))
end

-- Shuffle for the random grid draw, seeded from os.time once.
local randomSeeded = false
local function shuffle(list)
  if not randomSeeded then
    math.randomseed(os.time() + os.clock() * 1000)
    randomSeeded = true
  end
  for i = #list, 2, -1 do
    local j = math.random(i)
    list[i], list[j] = list[j], list[i]
  end
  return list
end

-- Fill the grid in race.gridMode's order:
--   quali     fastest best lap first, no time last
--   reverse   slowest first; no time still last (see below)
--   random    a draw
--   custom    pinned slots first, the rest by quali time
--   points    championship order; pointsrev reversed
local function orderForGrid(ordered)
  if race.gridMode == 'random' then
    return shuffle(ordered)
  end
  -- Championship order. A driver with NO cup entry goes to the back in both, or
  -- scoring nothing would be a route to pole; zero points still beats absent.
  if race.gridMode == 'points' or race.gridMode == 'pointsrev' then
    local rev = race.gridMode == 'pointsrev'
    local pts = {}
    for _, rec in ipairs(ordered) do
      pts[rec.id] = cupSeasonPoints and cupSeasonPoints(rec) or nil
    end
    table.sort(ordered, function (a, b)
      local pa, pb = pts[a.id], pts[b.id]
      if pa and pb then
        if pa ~= pb then
          if rev then return pa < pb end
          return pa > pb
        end
      elseif pa ~= pb then
        return pa ~= nil
      end
      return a.id < b.id
    end)
    return ordered
  end
  -- Reverse inverts the TIMES only. No time still goes to the back, or sitting
  -- in the pits would be the fastest way to pole.
  local reverse = race.gridMode == 'reverse'
  local function byQuali(a, b)
    local ta, tb = a.qualiBest, b.qualiBest
    if ta and tb then
      if ta ~= tb then
        if reverse then return ta > tb end
        return ta < tb
      end
    elseif ta ~= tb then
      return ta ~= nil
    end
    return a.id < b.id
  end
  -- THE FEATURE GRID FROM THE HEATS, in transfer order: all heat winners (by
  -- heat number), then all seconds, and so on. Non-transferring drivers still
  -- race, behind (Sit Out makes it strict); no heat at all falls back to quali.
  if race.gridMode == 'heats' then
    table.sort(ordered, function (a, b)
      local ta, tb = a.transferred == true, b.transferred == true
      if ta ~= tb then return ta end
      local pa, pb = a.heatPos, b.heatPos
      if pa and pb then
        if pa ~= pb then return pa < pb end
        return (a.heat or math.huge) < (b.heat or math.huge)
      elseif pa ~= pb then
        return pa ~= nil
      end
      return byQuali(a, b)
    end)
    return ordered
  end
  if race.gridMode == 'custom' then
    table.sort(ordered, function (a, b)
      local ca, cb = a.customGrid, b.customGrid
      if ca and cb then
        if ca ~= cb then return ca < cb end
      elseif ca ~= cb then
        return ca ~= nil        -- pinned drivers ahead of unpinned ones
      end
      return byQuali(a, b)
    end)
    return ordered
  end
  table.sort(ordered, byQuali)
  return ordered
end

-- A driver taking a slot in a new session: everything off the last one goes.
-- formGrid's field, and a late Join (race.joinLate), alike.
race.freshSession = function (rec)
  rec.raceBest   = nil
  rec.lastLap, rec.lastLapOn = nil, nil
  rec.currentLap = 0
  rec.lapsLed    = 0
  rec.hit        = nil
  rec.finishTime = nil
  rec.lapsDone, rec.atLine = nil, nil
  -- A new session: allowances and joker credit start over.
  rec.resets     = 0
  rec.resetsBlocked = 0
  rec.jokerTaken = 0
  rec.jokerLap   = nil
  rec.jokerDue, rec.jumped = nil, nil
  rec.outReason  = nil
  rec.dnfPos     = nil
  rec.heldPos    = nil
  -- The clock goes back to zero, so every stamp off the old one goes too: a
  -- stale holdCorrectedAt reads as "just corrected" and suppressed the grid
  -- hold for a minute; old splits would read minutes behind.
  rec.holdCorrectedAt = nil
  rec.holdCorrections = 0
  rec.splits   = nil
  rec.lineAt   = nil
  rec.splitLap = nil
  rec.splitCp  = nil
  rec.gap, rec.intv = nil, nil
  -- "This session" counters.
  rec.pitStops   = 0
  rec.pitCounted, rec.pitLastLap, rec.pitStopPenalty, rec.pitStopsShort = 0, nil, 0, nil
  rec.ghosts     = 0
  -- Checkpoint skips start over: warnings, penalties, lifts, cut laps.
  race.resetSkips(rec, isQualiSession())
  -- A qualifying grid clears the times it replaces.
  if isQualiSession() then
    rec.qualiBest = nil
    rec.qualiLaps = 0
  end
  -- Set here as well as at GO, so the board says so during the hold.
  rec.outLap = outLapOwed()
  -- In the field: not left off, and no longer a bystander.
  rec.leftOff   = nil
  rec.bystander = nil
  -- Put in mid-session (race.putIn): a fresh session starts on the grid.
  rec.joinOut, rec.midEntry = nil, nil
  progress.clear(rec)
end

-- Form the grid for a session: THE one path, for Generate Grid and Start
-- Qualifying alike. Returns true when a grid was formed.
formGrid = function (kind, byName)
  -- Re-forming a called grid keeps whoever already pressed Ready.
  local reform = race.phase == 'grid'
  race.sessionKind = (kind == 'quali') and 'quali' or 'race'
  race.time = 0.0
  race.endsAt, race.endReason = nil, nil
  race.finalLap     = false
  race.finalLapLeft = 0
  race.raceExpired  = false
  race.raceExpiredAt = nil
  race.lastLapNum   = nil
  race.closeAt, race.flagOut = nil, false
  wipe(lapFirsts)
  race.bestLapTime, race.bestLapPid = nil, nil

  -- Purge records no longer connected (kept for the last results file), or one
  -- would be gridded, never report a lap, and block the auto-finish. Through
  -- onlinePlayers(): mismatched keys once purged a whole grid.
  local online = onlinePlayers()
  for id, rec in pairs(players) do
    if not race.isHere(rec, online) then
      players[id] = nil
      -- Or the next connection given this id inherits the driver.
      if rosterUnbind then rosterUnbind(id) end
    end
  end
  -- Every connected player gets a record, identity restored by ensurePlayer, and
  -- what the records just purged held of theirs.
  for id in pairs(online) do race.giveBack(ensurePlayer(id)) end
  -- Who has a car NOW: no car, no slot (race.carOut).
  race.refreshCars()

  local ordered, skipped, carless = {}, {}, {}
  for _, rec in pairs(players) do
    if isEntrant(rec) then
      ordered[#ordered + 1] = rec
    else
      -- Not entered: off the grid, no stale slot...
      skipped[#skipped + 1] = rec.name
      rec.leftOff = nil
      if race.carOut(rec) and not rec.spectating then carless[#carless + 1] = rec end
      rec.gridPos = nil
      rec.status  = 'waiting'
      -- ...and no result from the last race. A finish time kept a driver who
      -- sat this one out (another heat's, or a spectator) ranked P1 on the
      -- live board, the leader every gap was measured from, and in this
      -- race's classification and cup round. Results are already written.
      rec.finishTime, rec.lapsDone, rec.atLine = nil, nil, nil
      rec.currentLap, rec.lapsLed, rec.hit = 0, 0, nil
      rec.dnfPos, rec.heldPos, rec.outReason = nil, nil, nil
      rec.lastLap, rec.lastLapOn, rec.pitStops = nil, nil, 0
      rec.pitCounted, rec.pitLastLap, rec.pitStopPenalty, rec.pitStopsShort = 0, nil, 0, nil
      rec.splits, rec.splitLap, rec.splitCp = nil, nil, nil
      rec.lineAt = nil
      -- ...and no penalty or lift from it on the board. (Qualifying's cut
      -- laps stay, with the qualiBest they belong to.)
      race.resetSkips(rec, false)
      progress.clear(rec)
      -- ...and a ghost both ways (finishedRoster covers the other way). A heat
      -- draw puts drivers here without anybody pressing anything.
      rec.bystander = true
      assignGridSlot(rec.id, nil)
    end
  end

  if #ordered == 0 then
    -- Never a bare "nobody joined": log who was considered and why.
    local connected = 0
    for _ in pairs(online) do connected = connected + 1 end
    print(string.format(
      '[PhoenixRM] Grid not formed: no entrants (%d connected, %d record(s): %s)',
      connected, #skipped,
      #skipped > 0 and table.concat(skipped, ', ') or 'none'))
    -- Empty means nobody is here, nobody is in a car, or everybody pressed
    -- Spectate.
    if #carless > 0 then
      MP.SendChatMessage(-1, string.format('[PhoenixRM] Nobody in the field has a car '
        .. 'spawned (%d connected). Spawn a vehicle, or an admin can Add a driver.', connected))
    else
      MP.SendChatMessage(-1, connected > 0
        and string.format('[PhoenixRM] Everyone on the server is spectating '
          .. '(%d connected). Press Race in the PhoenixRM App to take part.', connected)
        or '[PhoenixRM] Nobody is on the server to grid.')
    end
    return false
  end
  -- This grid will form: the last race's results are final from here.
  if race.reviewClose then race.reviewClose('the next grid was called') end
  -- The grid forms without the car-less: left off, on no board, and a car
  -- spawned later does not put them in. Join does, or an admin.
  local carlessNames = {}
  for _, rec in ipairs(carless) do
    rec.leftOff = true
    carlessNames[#carlessNames + 1] = rec.name
    MP.SendChatMessage(rec.id, '[PhoenixRM] No car spawned, so you are not on this grid. '
      .. 'Spawn one and press Join in the PhoenixRM App to start from the back.')
  end

  if race.regrid then
    -- A restart lines up as the stopped race did: its slots, then anyone new.
    table.sort(ordered, function (a, b)
      local ga, gb = a.gridPos or math.huge, b.gridPos or math.huge
      if ga ~= gb then return ga < gb end
      return a.id < b.id
    end)
  else
    orderForGrid(ordered)
    -- Any other grid is a new race, not the rerun.
    race.appendTo = nil
  end
  -- THE PIT STALLS OR THE TRACK GRID. Decided before the slots go out and
  -- before outLapOwed is read for each driver below: a start from the pits
  -- owes an out lap.
  race.gridKind = 'grid'
  -- Each car's stall, when the field lines up in them (race.pitStartPlan).
  for _, rec in pairs(players) do rec.startStall = nil end
  -- An if, not `a and b or c`: a quali switch that is OFF must not fall
  -- through to the race's.
  local wantPits
  if race.sessionKind == 'quali' then wantPits = race.qualiFromPits
  else wantPits = race.raceFromPits end
  if wantPits then
    local plan = race.pitStartPlan(ordered)
    local problem = race.pitGridProblem(#ordered, plan)
    if problem then
      MP.SendChatMessage(-1, string.format('[PhoenixRM] %s from the track grid: %s.',
        race.sessionKind == 'quali' and 'Qualifying' or 'Race', problem))
      print('[PhoenixRM] Pit start not used: ' .. problem)
    else
      race.gridKind = 'pits'
      for i, rec in ipairs(ordered) do rec.startStall = plan[i] end
    end
  end
  -- Locks come off BEFORE the slots go out (a client with no car would drop
  -- the slot); the client coalesces the two into one ghosted operation. The
  -- count is for spectators: the field is solid on their screens now, so the
  -- placement ghost is all that covers the whole field landing.
  releaseSpectators('race', nil, #ordered)
  race.gridSize = #ordered
  for gridPos, rec in ipairs(ordered) do
    local wasReady = reform and rec.status == 'gridded'
    rec.gridPos    = gridPos
    rec.status     = 'gridded'
    race.freshSession(rec)
    if race.readyCheck and not wasReady then
      -- Called: placed when they press Ready.
      race.callToGrid(rec, gridPos)
    else
      -- Placed and held until GO, staggered by order.
      assignGridSlot(rec.id, gridPos, gridPos, #ordered)
    end
  end

  race.phase = 'grid'
  -- Every client gets the track again (idempotent), late joiners included.
  race.sendLayoutTo(-1)
  -- No ghost carries onto a new grid.
  clearAllGhosts('grid formed')
  -- Practice ends here too (each client stops its own off the phase change).
  for _, rec in pairs(players) do rec.practicing, rec.practiceGhost = nil, nil end
  broadcastState()
  if race.gridKind ~= 'pits' and race.startSlots > 0 and #ordered > race.startSlots then
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] Warning: %d drivers but only %d start positions placed: '
        .. 'the back of the grid has nowhere to line up.', #ordered, race.startSlots))
  end
  print(string.format('[PhoenixRM] %s grid formed by %s (%d drivers, %s order, pole: %s)%s',
    isQualiSession() and 'Qualifying' or 'Race', tostring(byName), #ordered, race.gridMode,
    ordered[1] and ordered[1].name or 'n/a',
    race.gridKind == 'pits' and ', from the pit stalls' or ''))
  if #carlessNames > 0 then
    table.sort(carlessNames)
    local list = table.concat(carlessNames, ', ')
    print('[PhoenixRM] Left off the grid with no car: ' .. list)
    race.tellAdmins('Left off the grid with no car: ' .. list .. '. They can press Join '
      .. 'once they spawn one; Place or Add under Not in the field puts one in.')
  end
  if race.readyCheck then
    local ready, total = race.readyCounts()
    MP.SendChatMessage(-1, string.format('[PhoenixRM] Grid called: press Ready in '
      .. 'the PhoenixRM App to take your slot (%d/%d ready).', ready, total))
    race.announceIfAllReady()
  end
  return true
end

-- Generate Grid ALWAYS forms the race grid. A running QUALIFYING session is
-- ended (times scored and kept) and superseded, so "run quali, press Generate
-- Grid" works. A running RACE is refused, OUT LOUD: superseding it would throw
-- away a live result on one misclick.
function RM_onGenerateGrid(pid)
  if not requireAuth(pid) then return end
  local who = MP.GetPlayerName(pid) or pid
  if race.phase == 'racing' or race.phase == 'countdown' then
    MP.SendChatMessage(pid, '[PhoenixRM] A race is under way: press End Session '
      .. 'first, then Generate Grid.')
    print('[PhoenixRM] Generate Grid refused: a race is already running')
    return
  end
  if race.otherSessionRefuses(pid, 'Generate Grid') then return end
  if race.phase == 'qualifying' then
    -- Ended as End Session does, so the times are kept.
    MP.CancelEventTimer('RM_CountdownTick')
    broadcastCountdown(-1)
    finishSession('qualifying closed by ' .. who .. ' to form the race grid')
    print('[PhoenixRM] Qualifying superseded by Generate Grid (' .. who .. ')')
  end
  formGrid('race', who)
end

-- Ready, or not: the driver's own call; an admin may make it for someone (`pid`).
-- Not ready takes the car off the slot and ghosts it.
function RM_onSetReady(pid, rawData)
  local data = {}
  if type(rawData) == 'string' and rawData ~= '' then
    local ok, d = pcall(Util.JsonDecode, rawData)
    if ok and type(d) == 'table' then data = d end
  end
  local want = data.ready ~= false
  local target = pidKey(pid)
  if data.pid ~= nil and pidKey(data.pid) ~= target then
    if not requireAuth(pid) then return end
    target = pidKey(data.pid)
  end
  local rec = target and players[target]
  if not rec or race.phase ~= 'grid' then
    broadcastState(pid)
    return
  end
  local by = target == pidKey(pid) and '' or (' (by ' .. (MP.GetPlayerName(pid) or pid) .. ')')
  if want and rec.status == 'called' then
    race.readyUp(rec)
    local ready, total = race.readyCounts()
    print(string.format('[PhoenixRM] %s is ready%s: %d/%d', rec.name, by, ready, total))
    race.announceIfAllReady()
  elseif not want and rec.status == 'gridded' and race.readyCheck then
    race.callToGrid(rec, rec.gridPos)
    print(string.format('[PhoenixRM] %s is not ready any more%s', rec.name, by))
  end
  broadcastState()
end

-- Ready All: everyone called is placed now, staggered.
function RM_onReadyAll(pid)
  if not requireAuth(pid) then return end
  if race.phase ~= 'grid' then return end
  local called = {}
  for _, rec in pairs(players) do
    if rec.status == 'called' then called[#called + 1] = rec end
  end
  table.sort(called, function (a, b) return (a.gridPos or 0) < (b.gridPos or 0) end)
  for i, rec in ipairs(called) do race.readyUp(rec, i, #called) end
  print(string.format('[PhoenixRM] Ready All by %s: %d placed',
    MP.GetPlayerName(pid) or pid, #called))
  broadcastState()
end

-- JOIN: a driver the grid formed without (no car then) takes the back of it now
-- they have one, placed at once. An admin's Place does it for them (`pid` in
-- the payload). The grid only: a running session is never joined.
function RM_onJoinField(pid, rawData)
  local data = {}
  if type(rawData) == 'string' and rawData ~= '' then
    local ok, d = pcall(Util.JsonDecode, rawData)
    if ok and type(d) == 'table' then data = d end
  end
  local target, byAdmin = pidKey(pid), false
  if data.pid ~= nil and pidKey(data.pid) ~= target then
    if not requireAuth(pid) then return end
    target, byAdmin = pidKey(data.pid), true
  end
  local rec = target and players[target]
  if not rec or rec.status == 'called' or rec.status == 'gridded' then
    broadcastState(pid)
    return
  end
  if race.phase ~= 'grid' then
    MP.SendChatMessage(pid, '[PhoenixRM] There is no grid to join: you are in the next one '
      .. 'if you are in a car when it forms.')
    broadcastState(pid)
    return
  end
  if rec.spectating then
    MP.SendChatMessage(pid, byAdmin
      and ('[PhoenixRM] ' .. rec.name .. ' is spectating: only they can rejoin the field.')
      or '[PhoenixRM] You are spectating: press Race first.')
    return
  end
  -- A driver's own Join is for the one the grid left off; anyone else waiting
  -- (another heat's driver) is not theirs to take a slot for.
  if not byAdmin and not rec.leftOff then
    broadcastState(pid)
    return
  end
  if not race.hasCar(rec.id) then
    rec.noCar = true
    MP.SendChatMessage(pid, byAdmin
      and ('[PhoenixRM] ' .. rec.name .. ' has no car spawned: Add puts them in without one.')
      or '[PhoenixRM] Spawn a car first, then press Join.')
    broadcastState()
    return
  end
  rec.noCar = nil
  if not race.joinLate(rec, true) then
    broadcastState()
    return
  end
  local by = byAdmin and (' (placed by ' .. tostring(MP.GetPlayerName(pid) or pid) .. ')') or ''
  MP.SendChatMessage(-1, string.format('[PhoenixRM] %s joined the grid at P%d%s.',
    rec.name, rec.gridPos, by))
  print(string.format('[PhoenixRM] %s joined the grid late at P%d%s', rec.name, rec.gridPos, by))
  broadcastState()
end

-- ADD: an admin puts a driver in the field with or without a car, until they
-- leave the server; Remove takes it back. Allowed any time, being a flag: a
-- grid being formed takes them now (called, and placed on Ready in a car),
-- anything else at the next field.
function RM_onSetAdminEntry(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  local target = pidKey(data.pid)
  local rec = target and players[target]
  if not rec then return end
  local on = data.on ~= false
  if (rec.adminEntry == true) == on then
    broadcastState(pid)
    return
  end
  rec.adminEntry = on or nil
  -- Into the registry, or Start Qualifying's wipe would drop it.
  rememberIdentity(rec)
  local who = tostring(MP.GetPlayerName(pid) or pid)
  if on then
    local called = false
    if rec.leftOff and not rec.spectating then called = race.joinLate(rec, false) end
    -- A derby being called takes them too.
    race.derbyLateEntry(rec.id)
    MP.SendChatMessage(rec.id, called
      and string.format('[PhoenixRM] An admin added you to the grid at P%d: press Ready '
        .. 'once you are in a car.', rec.gridPos)
      or '[PhoenixRM] An admin added you to the field: you are in, with or without a car, '
        .. 'until you leave the server.')
  elseif race.carOut(rec) and rec.status == 'called' then
    -- Still no car and never placed: stood down, and left off again.
    rec.gridPos, rec.status, rec.bystander = nil, 'waiting', true
    rec.leftOff = true
    assignGridSlot(rec.id, nil)
    race.announceIfAllReady()
  end
  print(string.format('[PhoenixRM] %s %s the field by %s', rec.name,
    on and 'added to' or 'no longer added to', who))
  if derbyEntryListChanged then derbyEntryListChanged() end
  race.dragEntryChanged()
  broadcastState()
end

-- Calling the grid vs placing it, from the next grid on.
function RM_onSetReadyCheck(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data or type(data.on) ~= 'boolean' then return end
  race.readyCheck = data.on
  print(string.format('[PhoenixRM] Ready check %s by %s',
    data.on and 'on' or 'off', MP.GetPlayerName(pid) or pid))
  broadcastState()
end

-- How the grid is filled; locked once a session is under way.
function RM_onSetGridMode(pid, rawData)
  if not requireAuth(pid) then return end
  if sessionUnderWay() then return end
  local mode = decodeString(rawData, 'mode')
  if mode ~= 'quali' and mode ~= 'reverse' and mode ~= 'random'
     and mode ~= 'custom' and mode ~= 'heats'
     and mode ~= 'points' and mode ~= 'pointsrev' then
    return
  end
  -- Heats order needs a heat program, or it silently falls back to quali.
  if mode == 'heats' and race.heatCount == 0 then
    MP.SendChatMessage(pid, '[PhoenixRM] Heats order needs a heat program: set the '
      .. 'number of heats and draw the field first.')
    broadcastState()
    return
  end
  race.gridMode = mode
  broadcastState()
  print('[PhoenixRM] Grid mode set to "' .. mode .. '" by ' .. (MP.GetPlayerName(pid) or pid))
end

-- Custom grid: pin one driver to one slot, unpinning whoever held it.
function RM_onSetDriverGrid(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  local target = tonumber(data.pid)
  local slot   = tonumber(data.slot)
  if not target or not slot then return end
  target, slot = math.floor(target), math.floor(slot)
  local rec = players[target]
  if not rec or slot < 1 then return end
  for _, other in pairs(players) do
    if other.customGrid == slot and other.id ~= target then other.customGrid = nil end
  end
  rec.customGrid = slot
  race.gridMode = 'custom'
  broadcastState()
  print(string.format('[PhoenixRM] %s pinned to grid slot %d by %s',
    rec.name, slot, MP.GetPlayerName(pid) or pid))
end

-- A client reports the loaded track's start positions (count, for the field-size
-- warning; coordinates, to police the hold). Coordinates only while nothing is
-- under way: a client must not move the slots the hold is judged against.
function RM_onStartPositionCount(pid, rawData)
  local n = decodeNumber(rawData, 'count')
  if not n then return end
  n = math.floor(n)
  if n < 0 then n = 0 end

  if not sessionUnderWay() and race.phase ~= 'grid'
     and type(rawData) == 'string' and rawData ~= '' then
    local ok, data = pcall(Util.JsonDecode, rawData)
    if ok and type(data) == 'table' then
      if type(data.positions) == 'table' then
        race.startPositions = sanitizeCheckpoints(data.positions) or {}
        -- gridOffLine and the joker gate count ride along, but ONLY when no
        -- layout came through this server: every client sends this, and a
        -- loaded layout is the authority on its own grid and joker route.
        -- (A spectator's empty editor once zeroed the joker count.)
        if race.layout == nil then
          race.gridOffLine = data.gridOffLine == true
        end
        local jg = race.layout == nil and tonumber(data.jokerGates) or nil
        if jg then
          race.jokerGates = math.max(math.floor(jg), 0)
          if race.jokerGates == 0 and race.jokerEnabled then
            race.jokerEnabled = false
            MP.SendChatMessage(-1, '[PhoenixRM] Joker lap switched off: '
              .. 'the Joker Route was cleared.')
            print('[PhoenixRM] Joker lap auto-disabled: the joker route was cleared')
            -- Broadcast here: the tail below returns early when the slot count
            -- did not change.
            broadcastState()
          end
        end
      elseif n ~= #race.startPositions then
        -- A count that no longer matches the coordinates we hold, with none
        -- sent (an older client): drop them rather than police a moved grid.
        race.startPositions = {}
      end
    end
  end

  if n == race.startSlots then return end
  race.startSlots = n
  broadcastState()
end

-- A driver pitted. The stop is the client's; this is the record, for the
-- results. A stall is a repair, not a regulation.
function RM_onPitStop(pid, rawData)
  pid = pidKey(pid)
  if not pid then return end
  local rec = players[pid]
  if not rec then return end
  if not sessionRunning() then return end
  if not onTrack(rec) then return end
  local stall, wrong, services = 0, 0, {}
  if type(rawData) == 'string' and rawData ~= '' then
    local ok, data = pcall(Util.JsonDecode, rawData)
    if ok and type(data) == 'table' then
      stall = tonumber(data.stall) or 0
      -- Seconds the client added for another driver's stall (pitWrongStallSeconds).
      wrong = tonumber(data.wrong) or 0
      -- What the driver had done. For the log only: the client times the stop.
      if data.repair == true then services[#services + 1] = 'repair' end
      local tires = tonumber(data.tires)
      if tires and tires > 0 then
        services[#services + 1] = string.format('tires (%d)', math.floor(tires))
      elseif data.tires == true then
        services[#services + 1] = 'tires'
      end
      if data.fuel == true then services[#services + 1] = 'fuel' end
    end
  end
  rec.pitStops = (rec.pitStops or 0) + 1
  race.pitStopBegan(rec)
  race.countRequiredStop(rec)
  -- Stopped on this visit: a caution called after it is no drive through.
  rec.pitStopped = true
  -- Under a caution the stop gives the car's frozen place up.
  race.pitUnderCaution(rec)
  if rec.pitNote then rec.pitNote.drove = nil end
  print(string.format('[PhoenixRM] %s pitted (stall %s) on lap %s at race time %.1fs: stop #%d (%s)%s%s',
    rec.name, tostring(stall), tostring(race.boardLap(rec)), race.time, rec.pitStops,
    #services > 0 and table.concat(services, ', ') or 'no service',
    rec.pitServing and string.format(', serving %.1fs', rec.pitServing) or '',
    wrong > 0 and string.format(', not their stall (PIT %s): +%gs', tostring(race.stallOf(rec) or '?'),
      wrong) or ''))
  broadcastState()
end

-- Circuit or point-to-point sprint; locked once a session is under way.
function RM_onSetPointToPoint(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  race.pointToPoint = data.enabled == true or data.enabled == 1
  race.dragStrip    = race.pointToPoint and data.drag == true
  -- A sprint turns the pace lap off, and says so (it would otherwise read
  -- ENABLED while doing nothing).
  if race.pointToPoint and race.paceLap then
    race.paceLap = false
    MP.SendChatMessage(-1, '[PhoenixRM] Pace lap switched off: a sprint stage '
      .. 'is driven once and has no lap to form up on.')
    print('[PhoenixRM] Pace lap auto-disabled: the track is point-to-point')
  end
  broadcastState()
  print('[PhoenixRM] Track mode: '
    .. (race.dragStrip and 'DRAG STRIP' or race.pointToPoint and 'POINT TO POINT' or 'circuit')
    .. ' (by ' .. (MP.GetPlayerName(pid) or pid) .. ')')
end

-- ---------------------------------------------------------------------------
-- Grid hold enforcement
-- ---------------------------------------------------------------------------
-- The server owns the hold but cannot apply one: clients freeze their own cars,
-- and every held car reports where it is so one off its slot is pulled back,
-- even when the client guard does not run.
-- Where a slot IS, or nil when the grid's coordinates were never reported (the
-- client guard then enforces alone: police nothing rather than the wrong grid).
local function slotPosition(rec)
  if not rec or not rec.gridPos then return nil end
  -- In the pits: the loaded layout's own stall, which is the authority.
  if race.gridKind == 'pits' then
    local pits = race.layout and race.layout.pits
    return type(pits) == 'table' and pits[rec.startStall or rec.gridPos] or nil
  end
  local list = race.startPositions
  if type(list) ~= 'table' then return nil end
  -- Only against the grid the field was gridded on (counts must match).
  if #list ~= race.startSlots then return nil end
  return list[rec.gridPos]
end

-- Is this a moment when cars are meant to be standing still on the grid?
local function holdInForce()
  return race.phase == 'grid' or race.phase == 'countdown'
end

-- A held client reported its position: pull it back if off the slot.
function RM_onHoldPos(pid, rawData)
  pid = pidKey(pid)
  if not pid then return end
  if not holdInForce() then return end
  local rec = players[pid]
  if not rec or rec.status ~= 'gridded' then return end
  if type(rawData) ~= 'string' or rawData == '' then return end
  local ok, data = pcall(Util.JsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local x, y, z = tonumber(data.x), tonumber(data.y), tonumber(data.z)
  if not (x and y and z) then return end

  local slot = slotPosition(rec)
  if not slot then return end

  -- HORIZONTAL distance: the slot height is the drop point, and a 3D test pinned
  -- a settling car in the air being reset.
  local dx, dy = x - slot.x, y - slot.y
  local drift = math.sqrt(dx * dx + dy * dy)
  if drift <= CFG.holdTolerance then
    rec.holdWarned = nil
    return
  end

  -- Rate-limited per driver on the server clock too (a car being shoved).
  local now = race.time
  if rec.holdCorrectedAt and (now - rec.holdCorrectedAt) < CFG.holdCorrectEvery then
    return
  end
  rec.holdCorrectedAt = now
  rec.holdCorrections = (rec.holdCorrections or 0) + 1

  MP.TriggerClientEvent(pid, 'RM_HoldCorrect', Util.JsonEncode({
    x = slot.x, y = slot.y, z = slot.z, hx = slot.hx, hy = slot.hy,
    reason = string.format('%.2fm off slot %d', drift, rec.gridPos),
  }))
  print(string.format(
    '[PhoenixRM] HOLD violation: %s was %.2fm off grid slot %d during %s '
    .. '(tolerance %.2fm): pulled back, correction #%d',
    rec.name, drift, rec.gridPos, race.phase, CFG.holdTolerance, rec.holdCorrections))
end

-- Display aliases: admin-only (nothing could stop a self-service name being
-- reset). Only rec.alias is written, never used as a key, and EVERY exit
-- path reports back.
local function aliasResult(pid, ok, msg)
  MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
    success = ok and true or false,
    message = msg,
  }))
  print('[PhoenixRM] Alias: ' .. msg)
end

-- Apply or clear (blank) a display name: THE single place, so the cup roster
-- is always told. Returns ok, message.
local function applyAlias(rec, raw)
  raw = tostring(raw or '')
  if raw:gsub('%s', '') == '' then
    if not rec.alias then
      return true, rec.name .. ' has no display name to clear.'
    end
    local was = rec.alias
    rec.alias = nil
    rememberIdentity(rec)
    -- The roster entry is not deleted: its points wait to be bound again. Its
    -- account link goes, or the next join would put the name straight back.
    if rosterUnbind then rosterUnbind(rec.id, true) end
    return true, 'Display name cleared for ' .. rec.name .. ' (was "' .. was .. '").'
  end

  local clean, why = sanitizeAlias(raw)
  if not clean then return false, 'Name rejected: ' .. why .. '.' end
  rec = race.giveName(rec, clean, rec.account)
  if not rec then
    return false, 'Name rejected: "' .. clean .. '" is already in use.'
  end
  -- Into the registry: the record is rebuilt next session.
  rememberIdentity(rec)
  -- And the roster, which outlives the process and rebinds a returning driver's
  -- points by name.
  if rosterRemember then rosterRemember(rec) end
  return true, 'Display name "' .. clean .. '" set for ' .. rec.name .. '.'
end

function RM_onSetAlias(pid, rawData)
  -- Not silently: the client may believe it is admin after a server restart.
  if not isAuthenticated(pid) then
    print('[PhoenixRM] Ignored alias command from unauthenticated player ' .. tostring(pid))
    MP.TriggerClientEvent(pid, 'RM_LoginResult', Util.JsonEncode({ success = false }))
    aliasResult(pid, false, 'Not logged in as an admin on this server: log in again.')
    return
  end

  local target = decodeNumber(rawData, 'target')
  if not target then
    aliasResult(pid, false, 'Malformed request (no target driver).')
    return
  end
  local rec = players[math.floor(target)]
  if not rec then
    aliasResult(pid, false, 'That driver is no longer on the server.')
    return
  end

  local ok, msg = applyAlias(rec, decodeString(rawData, 'alias') or '')
  if ok then
    broadcastState()
    -- And the roster view, which only the cup broadcast carries.
    if broadcastCupState then broadcastCupState() end
  end
  aliasResult(pid, ok, msg)
end

-- Race length: laps, a clock, or both (endurance); 0 seconds puts a race on
-- laps. Refused mid-session: that would be changing a result.
function RM_onSetRaceLimits(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  local laps = tonumber(data.laps)
  local secs = tonumber(data.seconds)
  local mode = tostring(data.mode or '')
  if mode == 'laps' or mode == 'timed' or mode == 'endurance' then
    race.raceMode = mode
  elseif secs then
    -- No mode: a pre-endurance client, read by its numbers.
    race.raceMode = (tonumber(secs) or 0) > 0 and 'timed' or 'laps'
  end
  if laps then
    laps = math.floor(laps)
    if laps < 1 then laps = 1 elseif laps > CFG.maxTotalLaps then laps = CFG.maxTotalLaps end
    race.totalLaps = laps
  end
  if secs then
    secs = math.floor(secs)
    if secs < 0 then secs = 0 elseif secs > CFG.maxRaceTime then secs = CFG.maxRaceTime end
    race.raceTimeLimit = secs
  end
  -- The invariant, enforced here: a lap race carries no clock.
  if race.raceMode == 'laps' then
    race.raceTimeLimit = 0
  elseif race.raceTimeLimit <= 0 then
    -- A clock mode with no clock is a lap race.
    race.raceMode = 'laps'
  end
  broadcastState()
  print(string.format('[PhoenixRM] Race length set by %s: %s',
    MP.GetPlayerName(pid) or pid, raceLengthLabel()))
end

-- The finish countdown: how many cars home start it, and how long it runs (0
-- waits for every car). Refused mid-session, like the race length.
function RM_onSetFinishRule(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  local after = tonumber(data.after)
  local secs  = tonumber(data.seconds)
  if after then race.finishAfter = math.min(math.max(math.floor(after), 1), 99) end
  if secs then race.finishTimer = math.min(math.max(math.floor(secs), 0), 3600) end
  broadcastState()
  print(string.format('[PhoenixRM] Finish countdown set by %s: %s',
    MP.GetPlayerName(pid) or pid, race.finishTimer > 0
      and string.format('%ds after %d car(s) home', race.finishTimer, race.finishAfter)
      or 'off, waits for every car'))
end

function RM_onSetTotalLaps(pid, rawData)
  if not requireAuth(pid) then return end
  if sessionUnderWay() then return end
  local n = decodeNumber(rawData, 'laps')
  if not n then return end
  n = math.floor(n)
  if n < 1 then n = 1 elseif n > CFG.maxTotalLaps then n = CFG.maxTotalLaps end
  race.totalLaps = n
  broadcastState()
  print('[PhoenixRM] Total laps set to ' .. n .. ' by ' .. (MP.GetPlayerName(pid) or pid))
end

-- ---------------------------------------------------------------------------
-- Module 1: vehicle reset ruleset
-- ---------------------------------------------------------------------------
-- Resets per driver per session: negative unlimited, 0 none, N allowed.
-- Locked once under way.
function RM_onSetMaxResets(pid, rawData)
  if not requireAuth(pid) then return end
  if sessionUnderWay() then return end
  local n = decodeNumber(rawData, 'maxResets')
  if not n then return end
  n = math.floor(n)
  if n < 0 then n = CFG.unlimitedResets elseif n > CFG.maxResetLimit then n = CFG.maxResetLimit end
  race.maxResets = n
  broadcastState()
  print('[PhoenixRM] Max vehicle resets set to '
    .. (n < 0 and 'unlimited' or tostring(n)) .. ' by ' .. (MP.GetPlayerName(pid) or pid))
end

-- What a legal reset does: repair in place, or respawn at the last checkpoint
-- (client-side; the server holds the switch). { mode } and/or { refuel }: a
-- reset refuels, or each client puts back the fuel the car had.
function RM_onSetResetMode(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  local what = {}
  if data.mode == 'inplace' or data.mode == 'checkpoint' then
    race.resetMode = data.mode
    what[#what + 1] = 'mode "' .. data.mode .. '"'
  end
  if type(data.refuel) == 'boolean' then
    race.resetRefuel = data.refuel
    what[#what + 1] = data.refuel and 'refuel on reset' or 'no refuel on reset'
  end
  if #what == 0 then return end
  broadcastState()
  print('[PhoenixRM] Resets: ' .. table.concat(what, ', ') .. ' set by ' .. (MP.GetPlayerName(pid) or pid))
end

-- A client spent a reset; the server keeps the tally for the table and results.
function RM_onVehicleReset(pid)
  local rec = players[pid]
  if not rec then return end
  if not sessionUnderWay() then return end
  -- Only drivers still in the session spend allowance.
  if not onTrack(rec) and rec.status ~= 'gridded' then return end
  -- Never past the limit: an over-allowance report counts as blocked.
  if race.maxResets >= 0 and (rec.resets or 0) >= race.maxResets then
    RM_onResetDenied(pid)
    return
  end
  rec.resets = (rec.resets or 0) + 1
  print(string.format('[PhoenixRM] %s used reset %d/%s',
    rec.name, rec.resets, race.maxResets < 0 and '∞' or tostring(race.maxResets)))
  -- What it costs, under the reset penalty.
  race.resetPenaltyFor(rec)
  broadcastState()
end

-- A refused reset: the client blocked it; this only counts the attempt.
function RM_onResetDenied(pid)
  local rec = players[pid]
  if not rec then return end
  if not sessionUnderWay() then return end
  if not onTrack(rec) and rec.status ~= 'gridded' then return end
  rec.resetsBlocked = (rec.resetsBlocked or 0) + 1
  print(string.format('[PhoenixRM] %s: reset BLOCKED (%d blocked, allowance %s spent)',
    rec.name, rec.resetsBlocked,
    race.maxResets < 0 and 'unlimited' or tostring(race.maxResets)))
  broadcastState()
end

-- ---------------------------------------------------------------------------
-- Reset ghosting
-- ---------------------------------------------------------------------------
-- A client ghosted itself after a reset. The duration is CLAMPED, never trusted.
function RM_onGhostStart(pid, rawData)
  pid = pidKey(pid)
  if not pid then return end
  if not CFG.ghostOnReset then return end
  local rec = players[pid]
  if not rec then return end
  if not sessionUnderWay() then return end
  if not onTrack(rec) and rec.status ~= 'gridded' then return end

  local requested = CFG.ghostMinSeconds
  if type(rawData) == 'string' and rawData ~= '' then
    local ok, data = pcall(Util.JsonDecode, rawData)
    if ok and type(data) == 'table' and tonumber(data.duration) then
      requested = tonumber(data.duration)
    end
  end
  if requested < CFG.ghostMinSeconds then requested = CFG.ghostMinSeconds end
  if requested > CFG.ghostMaxSeconds then requested = CFG.ghostMaxSeconds end

  -- A repeat reset restarts the timer rather than stacking a second ghost.
  local repeated = ghosts[pid] ~= nil
  ghosts[pid] = { startedAt = race.time, duration = requested }
  broadcastGhost(pid, ghosts[pid])
  rec.ghosts = (rec.ghosts or 0) + 1
  -- The audit line: position, lap and distance at the moment it went intangible,
  -- from telemetry already reported.
  print(string.format(
    '[PhoenixRM] %s GHOSTED %.1fs at race time %.1fs: P%s, lap %s, %s to next gate%s (ghost #%d this session)',
    rec.name, requested, race.time,
    tostring(rec.position or '?'), tostring(onTrack(rec) and race.boardLap(rec) or rec.currentLap or '?'),
    rec.distNext and string.format('%.0fm', rec.distNext) or 'distance unknown',
    repeated and ', TIMER RESTARTED' or '', rec.ghosts))
  broadcastState()
end

-- The owning client reports its space clear: only it can know, so it is relayed.
function RM_onGhostEnd(pid)
  pid = pidKey(pid)
  if not pid then return end
  if clearGhost(pid, 'client reported clear') then broadcastState() end
end

-- A ghost blocked by an occupied space for a long time. A WARNING ONLY: forcing
-- it off is what welds two cars.
function RM_onGhostBlocked(pid, rawData)
  pid = pidKey(pid)
  if not pid then return end
  local rec = players[pid]
  if not rec or not ghosts[pid] then return end
  local seconds = 0
  if type(rawData) == 'string' and rawData ~= '' then
    local ok, data = pcall(Util.JsonDecode, rawData)
    if ok and type(data) == 'table' then seconds = tonumber(data.seconds) or 0 end
  end
  print(string.format(
    '[PhoenixRM] %s is still ghosted: another car has been occupying its space '
    .. 'for %.1fs (race time %.1fs). Not forced: restoring collision on '
    .. 'overlapping cars would weld them together.', rec.name, seconds, race.time))
end

-- ---------------------------------------------------------------------------
-- Module 2: rallycross joker lap
-- ---------------------------------------------------------------------------
-- Arm the joker requirement (the route ships with the layout). Locked mid-race.
function RM_onSetJokerEnabled(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  local want = data.enabled == true or data.enabled == 1
  -- A joker lap with no joker route disqualifies the whole field at the flag:
  -- refused out loud.
  if want and race.jokerGates == 0 then
    MP.SendChatMessage(pid, '[PhoenixRM] This track has no Joker Route. '
      .. 'Place joker gates in the editor first: arming the joker lap without '
      .. 'them would disqualify everyone who finishes.')
    print('[PhoenixRM] Joker lap refused: the loaded track has no joker gates')
    broadcastState()
    return
  end
  race.jokerEnabled = want
  broadcastState()
  print('[PhoenixRM] Joker lap ' .. (race.jokerEnabled and 'ENABLED' or 'disabled')
    .. ' by ' .. (MP.GetPlayerName(pid) or pid))
end

-- What a second joker run costs: { mode = 'time'|'dsq', seconds }. Locked mid-race.
function RM_onSetJokerExtra(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  if data.mode == 'time' or data.mode == 'dsq' then race.jokerExtra = data.mode end
  local n = tonumber(data.seconds)
  if n and n == n then race.jokerExtraSeconds = race.halfStep(n, 0, 300) end
  broadcastState()
  print('[PhoenixRM] Extra joker set by ' .. tostring(MP.GetPlayerName(pid) or pid) .. ': '
    .. race.jokerExtraText())
end

-- "disqualified", "+30.0s each", "no penalty": the results header and the log.
function race.jokerExtraText()
  if race.jokerExtra == 'dsq' then return 'disqualified' end
  if (race.jokerExtraSeconds or 0) <= 0 then return 'no penalty' end
  return string.format('+%.1fs each', race.jokerExtraSeconds)
end

-- The joker open on racing lap 1 too. Locked mid-race.
function RM_onSetJokerLap1(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  race.jokerLap1 = data.enabled == true or data.enabled == 1
  broadcastState()
  print('[PhoenixRM] Joker on lap 1 ' .. (race.jokerLap1 and 'allowed' or 'closed')
    .. ' by ' .. tostring(MP.GetPlayerName(pid) or pid))
end

-- ---------------------------------------------------------------------------
-- THE FREE START and the jump start
-- ---------------------------------------------------------------------------
-- A free start lets go of the grid at the first countdown number instead of at
-- GO, so launches differ. Each client watches its own car and reports one that
-- rolls off before GO (RM_JumpStart); the penalty is ruled at GO, where the new
-- session's tallies are set. Races only, and never with a pace lap, which
-- starts without the lights.

-- Seconds after GO a report still counts: the GO broadcast can cross it.
race.JUMP_LATE = 2.0

function race.freeStartNow()
  return race.freeStart == true and not isQualiSession()
end

-- Both joker runs need the laps: a lap race too short for two (lap 1 closed)
-- takes the seconds instead.
function race.jumpJokerPossible()
  if not race.jokerEnabled or (race.jokerGates or 0) == 0 or race.pointToPoint then return false end
  if not sessionLapTarget() then return true end
  return raceDistance() - (race.jokerLap1 and 0 or 1) >= 2
end

-- "owes the joker twice", "+5.0s", "no penalty": the results header and the log.
function race.jumpStartText()
  if race.jumpStartPenalty == 'joker' and race.jumpJokerPossible() then return 'owes the joker twice' end
  if (race.jumpStartSeconds or 0) <= 0 then return 'no penalty' end
  return string.format('+%.1fs', race.jumpStartSeconds)
end

function race.tellDriver(rec, msg)
  MP.TriggerClientEvent(rec.id, 'RM_Notice', Util.JsonEncode({ kind = 'penalty', msg = msg }))
end

function race.jumpPenalty(rec)
  rec.jumped = 'ruled'
  if race.jumpStartPenalty == 'joker' and race.jumpJokerPossible() then
    rec.jokerDue = 2
    race.tellDriver(rec, 'JUMP START: take the joker twice')
    race.tellRaceControl(string.format('[PhoenixRM] Race control: %s jump start: owes the joker twice',
      displayName(rec)))
    race.stewardNote(rec, 'jump start: owes the joker twice')
    return
  end
  local add = race.jumpStartSeconds or 0
  if add <= 0 then
    print(string.format('[PhoenixRM] %s: jump start, no penalty set', rec.name))
    race.stewardNote(rec, 'jump start: no penalty')
    return
  end
  rec.penaltySeconds = (rec.penaltySeconds or 0) + add
  race.owePitTime(rec)
  race.tellDriver(rec, string.format('JUMP START: +%.1fs penalty%s', add, race.pitServeHint()))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s jump start: +%.1fs',
    displayName(rec), add))
  race.stewardNote(rec, string.format('jump start: +%.1fs', add))
end

-- A client saw its car roll off before GO.
function RM_onJumpStart(pid)
  local rec = players[pidKey(pid) or -1]
  if not rec or rec.jumped then return end
  if race.phase == 'countdown' then
    if rec.status ~= 'gridded' or not race.freeStartNow() then return end
    rec.jumped = true
    print(string.format('[PhoenixRM] %s jumped the start (ruled at GO)', rec.name))
    return
  end
  -- Crossed the GO broadcast: ruled at once.
  if race.phase == 'racing' and race.freeStartRun and race.time <= race.JUMP_LATE
     and rec.status == 'racing' then
    race.jumpPenalty(rec)
    broadcastState()
  end
end

function RM_onSetFreeStart(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  race.freeStart = data.enabled == true or data.enabled == 1
  broadcastState()
  print('[PhoenixRM] Free start ' .. (race.freeStart and 'ENABLED' or 'disabled')
    .. ' by ' .. tostring(MP.GetPlayerName(pid) or pid))
end

-- What a jump start costs: { mode = 'time'|'joker', seconds }. Locked mid-race.
function RM_onSetJumpStart(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  if data.mode == 'time' or data.mode == 'joker' then race.jumpStartPenalty = data.mode end
  local n = tonumber(data.seconds)
  if n and n == n then race.jumpStartSeconds = race.halfStep(n, 0, 60) end
  broadcastState()
  print('[PhoenixRM] Jump start set by ' .. tostring(MP.GetPlayerName(pid) or pid) .. ': '
    .. race.jumpStartText())
end

-- The reset penalty: { enabled, seconds, serve, laps, tail, before }, any of
-- them. Locked once a session is under way, like every rule.
function RM_onSetResetPenalty(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  if type(data.enabled) == 'boolean' then race.resetPenalty = data.enabled end
  local n = tonumber(data.seconds)
  if n and n == n then race.resetPenaltySeconds = race.halfStep(n, 0, 60) end
  if data.serve == 'required' or data.serve == 'optional' or data.serve == 'off' then
    race.resetPenaltyServe = data.serve
  end
  n = tonumber(data.laps)
  if n and n == n then race.resetPenaltyLaps = math.min(math.max(math.floor(n), 1), 20) end
  if type(data.tail) == 'boolean' then race.resetPenaltyTail = data.tail end
  n = tonumber(data.before)
  if n and n == n then race.resetTailBefore = math.min(math.max(math.floor(n), 0), 60) end
  broadcastState()
  print('[PhoenixRM] Reset penalty set by ' .. tostring(MP.GetPlayerName(pid) or pid) .. ': '
    .. (race.resetPenalty and race.resetPenaltyText() or 'off'))
end

-- The pace lap for the next race. Idle-locked (it changes sessionLapTarget).
-- Refused out loud on a sprint stage, where there is no lap to form up on.
function RM_onSetPaceLap(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  local want = data.enabled == true or data.enabled == 1
  if want and race.pointToPoint then
    MP.SendChatMessage(pid, '[PhoenixRM] This track is a sprint stage, which is '
      .. 'driven once from the first gate to the last. There is no lap to form '
      .. 'up on, so a pace lap cannot be run on it.')
    print('[PhoenixRM] Pace lap refused: the loaded track is point-to-point')
    broadcastState()
    return
  end
  race.paceLap = want
  broadcastState()
  print('[PhoenixRM] Pace lap ' .. (race.paceLap and 'ENABLED' or 'disabled')
    .. ' by ' .. (MP.GetPlayerName(pid) or pid))
end

-- The free pass rule. NOT idle-locked: it changes nothing until a yellow, and a
-- marshal deciding mid-race is exactly what the switch is for.
function RM_onSetLuckyDog(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  race.luckyDog = data.enabled == true or data.enabled == 1
  broadcastState()
  print('[PhoenixRM] Lucky dog ' .. (race.luckyDog and 'ENABLED' or 'disabled')
    .. ' by ' .. (MP.GetPlayerName(pid) or pid))
end

-- Blue flags on or off. NOT idle-locked: it scores nothing, and a field that
-- finds them in the way mid-race is exactly when an admin reaches for it.
function RM_onSetBlueFlags(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  race.blueFlags = data.enabled == true or data.enabled == 1
  broadcastState()
  print('[PhoenixRM] Blue flags ' .. (race.blueFlags and 'on' or 'OFF')
    .. ' (set by ' .. tostring(MP.GetPlayerName(pid) or pid) .. ')')
end

-- No finish under caution: caution laps in the last N do not count. NOT
-- idle-locked: it changes nothing until the leader completes a lap under
-- caution, and deciding that mid-race is a marshal's call.
function RM_onSetCautionLastLaps(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  local n = tonumber(data.laps)
  if not n or n ~= n then return end
  race.cautionLastLaps = math.min(math.max(math.floor(n), 0), 50)
  broadcastState()
  print('[PhoenixRM] No finish under caution: ' .. (race.cautionLastLaps > 0
    and ('caution laps in the last ' .. race.cautionLastLaps .. ' do not count') or 'off')
    .. ' (set by ' .. tostring(MP.GetPlayerName(pid) or pid) .. ')')
end

-- Green-white-checkered: the restarts a race that would end under caution gets,
-- 0 off. Not idle-locked either: a marshal may decide mid-race.
function RM_onSetGwcAttempts(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  local n = tonumber(data.attempts)
  if not n or n ~= n then return end
  race.gwcAttempts = math.min(math.max(math.floor(n), 0), 10)
  broadcastState()
  print('[PhoenixRM] Green-white-checkered: ' .. (race.gwcAttempts > 0
    and (race.gwcAttempts .. ' attempt' .. (race.gwcAttempts == 1 and '' or 's')) or 'off')
    .. ' (set by ' .. tostring(MP.GetPlayerName(pid) or pid) .. ')')
end

-- The race's lap target in crossings (the pace lap on top): nil for
-- qualifying, a timed race or a sprint.
function race.liveLapTarget()
  if race.sessionKind ~= 'race' or race.pointToPoint then return nil end
  return sessionLapTarget()
end

-- The leader completed lap `completed` under caution. Inside the last
-- cautionLastLaps laps it does not count: the race goes a lap further, so the
-- leader never takes the flag under yellow.
function race.cautionLapNotCounted(completed)
  -- Green-white-checkered replaces this rule while it is on.
  if (race.gwcAttempts or 0) > 0 then return end
  local n = race.cautionLastLaps or 0
  local target = race.liveLapTarget()
  if n <= 0 or not target or completed <= target - n then return end
  if raceDistance() >= CFG.maxTotalLaps then return end
  race.extraLaps = race.extraLaps + 1
  race.extraCaution = race.extraCaution + 1
  local distance = raceDistance()
  MP.SendChatMessage(-1, string.format('[PhoenixRM] Caution lap not counted (last %d laps): '
    .. 'the race is now %d laps.', n, distance))
  print(string.format('[PhoenixRM] Caution lap on lap %d not counted: distance now %d laps',
    race.boardLap(nil, completed), distance))
end

-- Green-white-checkered is on with a restart left.
function race.gwcLive()
  return race.gwcAttempts > 0 and race.gwcTried < race.gwcAttempts
end

-- GREEN-WHITE-CHECKERED. Under caution the distance stays two laps past `lap`,
-- the lap the leader is running, so a green at the end of it leaves a green lap
-- and a white flag lap. A caution called on the last lap still ends the race.
function race.gwcStretch(lap)
  if race.gwcAttempts <= 0 or not race.caution or race.flagOut then return end
  local target = race.liveLapTarget()
  if not target or (race.cautionCalledOn or lap) >= target or lap + 2 <= target then return end
  if not race.gwcLive() then
    if not race.gwcSaidOut then
      race.gwcSaidOut = true
      MP.SendChatMessage(-1, string.format('[PhoenixRM] Green-white-checkered: all %d attempt%s '
        .. 'used, so the race is not extended. It can end under this caution.',
        race.gwcAttempts, race.gwcAttempts == 1 and '' or 's'))
    end
    return
  end
  local add = math.min(lap + 2 - target, CFG.maxTotalLaps - raceDistance())
  if add <= 0 then return end
  race.extraLaps = race.extraLaps + add
  race.extraGwc  = race.extraGwc + add
  local distance = raceDistance()
  MP.SendChatMessage(-1, string.format('[PhoenixRM] GREEN-WHITE-CHECKERED: the race is now %d laps. '
    .. 'After the restart: a green lap, the white flag, the checkered (attempt %d of %d).',
    distance, race.gwcTried + 1, race.gwcAttempts))
  print(string.format('[PhoenixRM] Green-white-checkered: leader on lap %d under caution, distance now %d laps',
    race.boardLap(nil, lap), distance))
end

-- A green that leaves only a green lap and the white flag lap, in a race the
-- rule has stretched, uses an attempt. The chat sentence, or ''.
function race.gwcAttempt(lap)
  if not lap or not race.gwcLive() or race.extraGwc <= 0 then return '' end
  local target = race.liveLapTarget()
  if not target or target - lap > 2 then return '' end
  race.gwcTried = race.gwcTried + 1
  print(string.format('[PhoenixRM] Green-white-checkered attempt %d of %d', race.gwcTried, race.gwcAttempts))
  return string.format(' GREEN-WHITE-CHECKERED, attempt %d of %d: the white flag is next time by.%s',
    race.gwcTried, race.gwcAttempts, race.gwcTried >= race.gwcAttempts
      and ' Last attempt: a caution now can end the race under yellow.' or '')
end

-- TRUE WHILE THE LEADER'S NEXT CROSSING CANNOT FINISH THE RACE: a finish rule
-- turns a lap under caution into one more. Clients wave no white or checkered.
-- restartLap: the green can fall short of the line on a lap still under caution.
function race.flagsHeld()
  if race.flagOut or not (race.caution or race.cautionPending or race.restartLap) then return false end
  local target = race.liveLapTarget()
  if not target or (race.cautionCalledOn or 0) >= target then return false end
  if race.gwcAttempts > 0 then return race.gwcLive() end
  return race.cautionLastLaps > 0
end

-- Race control's +1 / -1 lap, while a lap race runs. Never to a lap the leader
-- has already started, and never once the flag is out.
function RM_onAdjustLaps(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  local delta = math.floor(tonumber(data.laps) or 0)
  if delta == 0 then return end
  local target = sessionRunning() and race.liveLapTarget() or nil
  if not target then
    MP.SendChatMessage(pid, '[PhoenixRM] Laps can be added or taken off only while a lap race runs. '
      .. 'Between sessions, set the race length.')
    return
  end
  if race.flagOut then
    MP.SendChatMessage(pid, '[PhoenixRM] The checkered flag is out: the distance is final.')
    return
  end
  -- The lap the leader is on: the target may come down to it, no further.
  local leaderLap = 0
  for _, rec in pairs(players) do
    if onTrack(rec) and (rec.currentLap or 0) > leaderLap then leaderLap = rec.currentLap end
  end
  local want = target + delta
  local floor = math.max(leaderLap, target - raceDistance() + 1)
  if want < floor then
    MP.SendChatMessage(pid, string.format('[PhoenixRM] The leader is already on lap %d: '
      .. 'the race cannot be shorter than that.', math.max(leaderLap - (target - raceDistance()), 1)))
    return
  end
  if raceDistance() + delta > CFG.maxTotalLaps then
    MP.SendChatMessage(pid, string.format('[PhoenixRM] %d laps is the most a race may run.', CFG.maxTotalLaps))
    return
  end
  race.extraLaps = race.extraLaps + delta
  broadcastState()
  local distance = raceDistance()
  MP.SendChatMessage(-1, string.format('[PhoenixRM] Race control %s: the race is now %d laps.',
    delta > 0 and string.format('added %d lap%s', delta, delta == 1 and '' or 's')
      or string.format('took %d lap%s off', -delta, delta == -1 and '' or 's'), distance))
  print(string.format('[PhoenixRM] Distance %+d by %s: now %d laps', delta,
    tostring(MP.GetPlayerName(pid) or pid), distance))
end

-- The laps back rule. NOT idle-locked, like the free pass it covers: nothing
-- changes until a caution's field is locked, and a marshal may decide mid-race.
-- Set during a caution, it applies to that caution's field from the next lock,
-- or at the latest at the restart.
function RM_onSetLapsBack(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  race.lapsBack = data.enabled == true or data.enabled == 1
  broadcastState()
  print('[PhoenixRM] Laps back ' .. (race.lapsBack and 'ENABLED' or 'disabled')
    .. ' by ' .. (MP.GetPlayerName(pid) or pid))
end

-- How the next caution freezes the order: 'line' (race back to it) or 'call'
-- (where the field is when it is called). Not idle-locked, like the free pass,
-- but REFUSED while a caution is out: the rule it was called under stands until
-- the green, or half a field would be locked one way and half the other.
function RM_onSetCautionMode(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  local want = (data.mode == 'call' or data.mode == 'line') and data.mode or nil
  if not want or want == race.cautionMode then return end
  if race.caution or race.cautionPending then
    MP.SendChatMessage(pid, '[PhoenixRM] Not while a caution is out: it runs under '
      .. 'the rule it was called under until the restart.')
    return
  end
  race.cautionMode = want
  broadcastState()
  print('[PhoenixRM] Caution rule: ' .. (want == 'call' and 'freeze at the call'
    or 'race back to the line') .. ' (set by ' .. tostring(MP.GetPlayerName(pid) or pid) .. ')')
end

-- A speed in the unit it was set in first: '50 MPH (80 KM/H)'. Server text
-- goes to every driver, so it carries both units.
function race.speedText(v, unit)
  if unit == 'kmh' then
    return string.format('%d KM/H (%d MPH)', v, math.floor(v / 1.609344 + 0.5))
  end
  return string.format('%d MPH (%d KM/H)', v, math.floor(v * 1.609344 + 0.5))
end

function race.cautionSpeedText()
  return race.speedText(race.cautionSpeed, race.cautionSpeedUnit)
end

-- The caution chat's speed sentence, or '' with the warning off.
function race.cautionSpeedLine()
  if not race.cautionSpeedWarn then return '' end
  return ' Caution speed ' .. race.cautionSpeedText()
    .. (race.cautionSpeedLeader and race.cautionLeaderOnly
      and ': LEADER ONLY, the leader is held to it and every other car is free to close up. No overtaking.'
      or race.cautionSpeedLeader
      and ': SAFETY CAR, the leader is held to it, and every other car once it has caught the car ahead.'
      or '.')
    .. (race.cautionSpeedLimiter and ' Speed limiters hold it.' or '')
end

-- The caution speed and its warning. { speed, unit } sets the number in the
-- admin's own units; { warn } the warning; { limiter } the limiter; { leader }
-- the safety car; { only } with it, the leader alone held; { gap } its catch
-- distance in metres. Never locked, a caution included: it scores nothing.
function RM_onSetCautionSpeed(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  if type(data.warn) == 'boolean' then race.cautionSpeedWarn = data.warn end
  if type(data.limiter) == 'boolean' then race.cautionSpeedLimiter = data.limiter end
  if type(data.leader) == 'boolean' then race.cautionSpeedLeader = data.leader end
  if type(data.only) == 'boolean' then race.cautionLeaderOnly = data.only end
  local g = tonumber(data.gap)
  if g and g == g then
    race.cautionCatchGap = math.min(math.max(math.floor(g + 0.5), 10), 200)
  end
  local v = tonumber(data.speed)
  if v and v == v and (data.unit == 'mph' or data.unit == 'kmh') then
    race.cautionSpeed     = math.min(math.max(math.floor(v + 0.5), 10), 200)
    race.cautionSpeedUnit = data.unit
  end
  broadcastState()
  print('[PhoenixRM] Caution speed ' .. race.cautionSpeedText() .. ', warning '
    .. (race.cautionSpeedWarn and 'on' or 'off') .. ', limiter '
    .. (race.cautionSpeedLimiter and 'on' or 'off') .. ', safety car '
    .. (race.cautionSpeedLeader and (race.cautionLeaderOnly and 'on, the leader only'
      or ('on, caught up within ' .. race.cautionCatchGap .. ' m')) or 'off')
    .. ' (set by '
    .. tostring(MP.GetPlayerName(pid) or pid) .. ')')
end

-- The pit lane speed: { speed, unit } in the admin's own units, { limiter }
-- on or off, { radius } the metres round a stall a layout with no pit entry
-- and exit uses. Never locked: it scores nothing.
function RM_onSetPitSpeed(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  if type(data.limiter) == 'boolean' then race.pitSpeedLimiter = data.limiter end
  local v = tonumber(data.speed)
  if v and v == v and (data.unit == 'mph' or data.unit == 'kmh') then
    race.pitSpeed     = math.min(math.max(math.floor(v + 0.5), 10), 200)
    race.pitSpeedUnit = data.unit
  end
  local r = tonumber(data.radius)
  if r and r == r then
    race.pitLaneRadius = math.min(math.max(math.floor(r + 0.5), 5), 100)
  end
  broadcastState()
  print('[PhoenixRM] Pit lane speed ' .. race.speedText(race.pitSpeed, race.pitSpeedUnit)
    .. ', limiter ' .. (race.pitSpeedLimiter and 'on' or 'off')
    .. ', stall radius ' .. race.pitLaneRadius .. ' m (set by '
    .. tostring(MP.GetPlayerName(pid) or pid) .. ')')
end

-- A joker run past the ones owed. Time goes on at once, as a checkpoint
-- penalty's does; a disqualification waits for the flag (applyJokerRuling).
function race.jokerExtraRun(rec)
  local what = rec.jokerTaken == 2 and 'joker taken twice'
    or string.format('joker taken %d times', rec.jokerTaken)
  if race.jokerExtra == 'dsq' then
    MP.SendChatMessage(rec.id, '[PhoenixRM] Joker already taken: disqualified at the flag')
    race.tellRaceControl(string.format('[PhoenixRM] Race control: %s %s: disqualified at the flag',
      displayName(rec), what))
    race.stewardNote(rec, what .. ': disqualified at the flag')
    return
  end
  local add = race.jokerExtraSeconds or 0
  if add <= 0 then
    print(string.format('[PhoenixRM] %s: %s, no penalty set', rec.name, what))
    return
  end
  rec.penaltySeconds = (rec.penaltySeconds or 0) + add
  race.owePitTime(rec)
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Joker already taken: +%.1fs penalty%s',
    add, race.pitServeHint()))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s %s: +%.1fs',
    displayName(rec), what, add))
  race.stewardNote(rec, string.format('%s: +%.1fs', what, add))
end

-- A client completed the joker route (it enforced lap 1); the server records
-- each run and rules on the extras.
function RM_onJokerLap(pid, rawData)
  -- Race only: no joker in qualifying.
  if race.phase ~= 'racing' or isQualiSession() then return end
  local rec = players[pidKey(pid) or -1]
  if not rec or rec.status ~= 'racing' then return end
  rec.jokerTaken = (rec.jokerTaken or 0) + 1
  if rec.jokerTaken > (rec.jokerDue or 1) then race.jokerExtraRun(rec) end
  local lap = decodeNumber(rawData, 'lap')
  -- The fallback must agree with the client, which reports the RACING lap
  -- (currentLap counts crossings, one more behind the pace car).
  if rec.jokerLap == nil then
    rec.jokerLap = lap and math.floor(lap)
      or math.max(1, (rec.currentLap or 1) - (paceLapArmed() and 1 or 0))
  end
  print(string.format('[PhoenixRM] %s took the joker route on lap %s (total %d)',
    rec.name, tostring(rec.jokerLap), rec.jokerTaken))
  broadcastState()
end

-- Grid audit (Module 4): REPORTS ONLY. The live check already removed illegal
-- cars from non-admins; deleting a car seconds before GO does more harm than
-- one wrong setup. Shared by both start procedures.
local function reportGridAudit(pid)
  local bad = garageAudit and garageAudit() or {}
  if #bad == 0 then return end
  local names = {}
  for i, b in ipairs(bad) do
    names[i] = b.name .. (b.admin and ' (admin)' or '') .. ' [' .. b.label .. ']'
  end
  local line = 'Starting with ' .. #bad .. ' car(s) not on the Garage List: '
    .. table.concat(names, ', ')
  print('[PhoenixRM] ' .. line)
  MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
    added = false, message = line,
  }))
end

function RM_onStartCountdown(pid)
  if not requireAuth(pid) then return end
  if race.phase ~= 'grid' then return end
  if not race.dropUnready() then
    MP.SendChatMessage(pid, '[PhoenixRM] Nobody is ready yet. Wait for Ready, '
      .. 'or press Ready All to place everyone.')
    return
  end
  reportGridAudit(pid)
  -- A jump in a countdown that was called off does not carry into this one.
  for _, rec in pairs(players) do rec.jumped = nil end
  race.phase = 'countdown'
  countdownValue = CFG.countdownFrom
  broadcastState()
  broadcastCountdown(countdownValue)
  MP.CreateEventTimer('RM_CountdownTick', 1000)
  print('[PhoenixRM] Countdown started by ' .. (MP.GetPlayerName(pid) or pid))
end

-- GO: THE ONE PLACE THE FIELD IS RELEASED, for the lights (RM_CountdownTick) and
-- the pace car (RM_onStartRace) alike, so no second path forgets a reset.
-- `pacing` changes only the flag and whether the green has fallen; the pace lap
-- is an out lap (outLapOwed).
local function releaseField(pacing)
  race.phase = runningStatus()   -- 'qualifying' or 'racing'
  -- A pace lap runs under yellow; every other session starts green.
  race.pacing = pacing == true
  race.flag   = race.pacing and 'yellow' or 'green'
  -- The paceArmAt latch starts closed: the field is at the line.
  race.paceArmed = false
  race.greenZone = nil
  if race.pacing then race.drawGreenZone() end
  -- Nothing carries a caution into a new session.
  race.caution      = false
  race.cautionPending = false
  race.restartPending = false
  race.cautionLucky = nil
  race.cautionLap   = nil
  race.cautionLaps  = 0
  race.cautionSeq   = 0
  race.cautionCount = 0
  race.cautionLapsTotal = 0
  race.extraLaps, race.extraCaution = 0, 0
  race.extraGwc, race.gwcTried, race.gwcSaidOut = 0, 0, nil
  race.restartLap, race.cautionCalledOn = nil, nil
  race.cautionRulesUsed = {}
  race.cautionPasses    = {}
  race.cautionPits      = {}
  race.stewardLog       = {}
  race.lapCredits       = {}
  thawOrder()
  race.time = 0.0
  -- The green is now, or stamped when it falls after a pace lap.
  race.greenAt = 0.0
  -- Whether this start was a free one: what jump reports are ruled against.
  race.freeStartRun = race.freeStartNow() and not race.pacing
  race.endsAt, race.endReason = nil, nil
  race.qualiTime = 0.0
  race.finalLap     = false
  race.finalLapLeft = 0
  race.raceExpired  = false
  race.raceExpiredAt = nil
  race.lastLapNum   = nil
  race.closeAt, race.flagOut = nil, false
  wipe(lapFirsts)
  race.bestLapTime, race.bestLapPid = nil, nil
  for _, rec in pairs(players) do
    if rec.status == 'gridded' then
      rec.status     = runningStatus()
      rec.currentLap = 1
      rec.raceBest   = nil
      rec.lastLap, rec.lastLapOn = nil, nil
      rec.pitStops   = 0
      rec.pitCounted, rec.pitLastLap, rec.pitStopPenalty, rec.pitStopsShort = 0, nil, 0, nil
      rec.lapsLed    = 0
      rec.finishTime = nil
      rec.lapsDone, rec.atLine = nil, nil
      rec.resets     = 0
      rec.jokerTaken = 0
      rec.jokerLap   = nil
      rec.jokerDue   = nil
      rec.outReason  = nil
      rec.dnfPos     = nil
      rec.heldPos    = nil
      race.resetSkips(rec, isQualiSession())
      -- A jump seen in the countdown, ruled now the penalty can stand. Never
      -- off a pace lap start, which has no countdown of its own.
      if rec.jumped == true and race.freeStartRun then
        race.jumpPenalty(rec)
      else
        rec.jumped = nil
      end
      if isQualiSession() then
        rec.qualiBest = nil
        rec.qualiLaps = 0
      end
      rec.outLap     = outLapOwed()
      rec.splits   = nil
      rec.lineAt   = nil
      rec.splitLap = nil
      rec.splitCp  = nil
      rec.gap, rec.intv = nil, nil
      progress.clear(rec)
    end
  end
  -- Recorded for the results file, written after the rule has moved on.
  if isQualiSession() then race.qualiOutLapRun = outLapOwed() end
  if not isQualiSession() then
    race.raceOutLapRun  = outLapOwed()
    race.racePaceLapRun = race.pacing
  end
  -- The mandatory pit stop rule this race runs under, fixed from here.
  race.pitStopRun = {
    required = isQualiSession() and 0 or race.pitStopsRequiredNow(),
    missed   = race.pitStopMissed,
    seconds  = race.pitStopPenaltySeconds,
  }
  if race.hitsStart and not isQualiSession() then race.hitsStart('race') end
  if race.incidentsStart and not isQualiSession() then race.incidentsStart() end
  if race.lapsStart then race.lapsStart(isQualiSession() and 'quali' or 'race') end
  broadcastState()
  if race.pitStopRun.required > 0 then
    MP.SendChatMessage(-1, '[PhoenixRM] ' .. race.pitStopRuleText() .. '.')
  end
  -- Each driver with a stall of their own is told which, and what another
  -- driver's costs.
  for _, rec in pairs(players) do
    local stall = onTrack(rec) and race.stallOf(rec)
    if stall then
      MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Your pit stall: PIT %d%s', stall,
        race.pitWrongStallSeconds > 0 and string.format(
          ' (a stop in another driver\'s stall takes %gs longer)', race.pitWrongStallSeconds) or ''))
    end
  end
  -- The pace lap gets the first word: it is an instruction (both speed units:
  -- drivers on both sides of the Atlantic).
  if race.pacing then
    local only = race.cautionSpeedWarn and race.cautionSpeedLeader and race.cautionLeaderOnly
    notifyField('flag', 'PACE LAP', (only
      and ('Only the leader is held to ' .. race.cautionSpeedText() .. ': every other car '
        .. 'is free to close up. ')
      or ('Maintain position and limit your speed to ' .. race.cautionSpeedText() .. '. '))
      .. 'No overtaking. The GREEN FLAG can fall anywhere on the run to the '
      .. 'start/finish line: be ready.', 'yellow')
  elseif outLapOwed() and isQualiSession() then
    notifyField('flag', 'GO! Your first lap is an OUT LAP', 'It is '
      .. 'not timed and does not count. Timing starts as you cross the line.', 'green')
  elseif outLapOwed() then
    -- No field notice for a race's out lap (it describes the results table, not
    -- when to go). Restore this notifyField and the client's matching arm
    -- together to bring it back. Logged, so an owed lap can be traced.
    print('[PhoenixRM] Out lap owed: sessionKind=' .. tostring(race.sessionKind)
      .. ', gridOffLine=' .. tostring(race.gridOffLine))
  end
  local target = sessionLapTarget()
  -- The target counts crossings, so qualifying logs its two halves.
  local lapNote
  if isQualiSession() then
    lapNote = (race.qualiLapLimit > 0 and (race.qualiLapLimit .. ' timed lap'
      .. (race.qualiLapLimit == 1 and '' or 's')) or 'unlimited timed laps')
      .. (outLapOwed() and ' + out lap' or '')
  else
    lapNote = (target and (target .. ' laps') or 'unlimited laps')
      .. (outLapOwed() and ' (incl. out lap)' or '')
  end
  print('[PhoenixRM] ' .. (race.pacing and 'PACE LAP!' or 'GO!')
    .. ' (' .. (isQualiSession() and 'qualifying' or 'race') .. ', '
    .. lapNote .. ')'
    .. (race.jokerEnabled and not isQualiSession() and ': JOKER LAP REQUIRED' or '')
    .. (race.maxResets >= 0 and (': resets limited to ' .. race.maxResets) or ''))
end

-- THE GREEN FLAG ending a pace lap, one path for the manual green (RM_onSetFlag)
-- and the automatic one. It starts the RACE clock a timed race runs to.
local function dropGreenFlag(why)
  if not race.pacing then return false end
  race.pacing  = false
  race.flag    = 'green'
  race.greenAt = race.time
  notifyField('flag', 'GREEN FLAG - GO!', 'The pace lap is over '
    .. 'and the race is on.', 'green')
  print(string.format('[PhoenixRM] GREEN FLAG at %.1fs: %s', race.time,
    why or 'pace lap complete'))
  broadcastState()
  return true
end

-- The final sector's straight-line length (last checkpoint, or its nearest
-- branch gate, to the line). nil when the server holds no route.
function race.finalSectorLength()
  local cps = type(race.layout) == 'table' and race.layout.checkpoints
  if type(cps) ~= 'table' or #cps < 2 then return nil end
  local n, sf = #cps, cps[#cps]
  local function dist(g)
    local dx, dy, dz = (g.x or 0) - sf.x, (g.y or 0) - sf.y, (g.z or 0) - sf.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
  end
  local best = dist(cps[n - 1])
  for _, b in ipairs(race.branches or {}) do
    if tonumber(b.slot) == n - 1 and dist(b) < best then best = dist(b) end
  end
  return best
end

-- Where the green falls: a fresh random distance before the line per pace lap
-- and restart, so it cannot be learned. Capped inside the final sector.
function race.drawGreenZone()
  race.greenReady = false
  local lo, hi = CFG.paceGreenNear, CFG.paceGreenFar
  local sector = race.slotCount >= 2 and race.finalSectorLength() or nil
  if sector then hi = math.min(hi, sector * 0.9) end
  if not sector or hi <= lo then
    race.greenZone = lo
  else
      -- Seeded: Lua 5.3 starts every boot on the same sequence.
    if not randomSeeded then
      math.randomseed(os.time() + os.clock() * 1000)
      randomSeeded = true
    end
    race.greenZone = lo + math.random() * (hi - lo)
  end
  print(string.format('[PhoenixRM] Green zone: %.0fm before the line (range %.0f-%.0fm)',
    race.greenZone, lo, math.max(lo, hi)))
  return race.greenZone
end

-- The run to the green (pace lap and restart), the leader already on the final
-- sector: GET READY once within paceReadyAt, true at the drawn green point. On a
-- short final sector the call comes at its start (a back straight can pass near
-- the line mid-lap).
function race.greenApproach(leader)
  if not race.greenReady and leader.distNext <= CFG.paceReadyAt then
    race.greenReady = true
    print(string.format('[PhoenixRM] GET READY: %s is %.0fm from the line',
      leader.name, leader.distNext))
    broadcastState()
  end
  return leader.distNext <= (race.greenZone or CFG.paceGreenNear)
end

-- Who leads the pace lap: raceOrderLess over the drivers still ON it (owing
-- the crossing that starts lap 1). THE CAR THAT STARTED P1 runs the start
-- while it is on the pace lap. nil when nobody is left on it.
local function paceLeader()
  local best, pole = nil, nil
  for _, rec in pairs(players) do
    -- Not gated on a reported distance: before the first telemetry nobody has
    -- one, and "nobody found" would drop an immediate green.
    if onTrack(rec) and rec.outLap then
      if rec.gridPos == 1 then pole = rec end
      if not best or raceOrderLess(rec, best) then best = rec end
    end
  end
  return pole or best
end

-- The pace lap, one tick at a time. The field STARTS at the line, so the green
-- needs a latch: armed once the leader is genuinely away, then fired on the way
-- back. leader.distNext is METERS TO THE LINE on an out lap only (see
-- reportProgress on the client before changing either side).
local function paceLapWatch()
  -- A red flag holds everything; the admin's manual green ends the pace lap.
  if race.flag == 'red' then return end
  local leader = paceLeader()
  if not leader then
    -- Nobody on the pace lap: nothing can hold the green up any more.
    dropGreenFlag('no driver left on the pace lap')
    return
  end
  -- No telemetry yet: wait.
  if not leader.distNext then return end
  if race.slotCount >= 2 then
    -- The final sector opens the run in, as for a restart.
    if (leader.cpCleared or 0) < race.slotCount - 1 then return end
    if not race.paceArmed then
      race.paceArmed = true
      print(string.format('[PhoenixRM] Pace lap on its final sector: %s leads, %.0fm from the line',
        leader.name, leader.distNext))
    end
    if race.greenApproach(leader) then
      dropGreenFlag(string.format('%s is %.1fm from the line', leader.name, leader.distNext))
    end
    return
  else
    -- No route on the server: the distance latch and the fixed green point.
    if not race.paceArmed then
      if leader.distNext > CFG.paceArmAt then
        race.paceArmed = true
        print(string.format('[PhoenixRM] Pace lap under way: %s leads, %.0fm from the line',
          leader.name, leader.distNext))
      end
      return
    end
  end
  if leader.distNext <= CFG.paceGreenAt then
    dropGreenFlag(string.format('%s is %.1fm from the line', leader.name, leader.distNext))
  end
end

function RM_CountdownTick()
  if race.phase ~= 'countdown' then
    MP.CancelEventTimer('RM_CountdownTick')
    return
  end
  countdownValue = countdownValue - 1
  if countdownValue > 0 then
    broadcastCountdown(countdownValue)
    return
  end
  -- GO: one release for both kinds of session.
  MP.CancelEventTimer('RM_CountdownTick')
  broadcastCountdown(0)
  releaseField(false)
end

-- ---------------------------------------------------------------------------
-- Module 6: heats and transfers
-- ---------------------------------------------------------------------------
-- Heat count and transfers; idle-locked. 0 ends the program and forgets the
-- draw (the way out of a half-configured night).
function RM_onSetHeats(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  local count    = math.floor(tonumber(data.count) or 0)
  local transfer = math.floor(tonumber(data.transfer) or 0)
  -- Absent, not zero, from an older client.
  local laps     = data.laps ~= nil and math.floor(tonumber(data.laps) or 0) or race.heatLaps
  if count < 0 then count = 0 elseif count > CFG.maxHeats then count = CFG.maxHeats end
  if transfer < 0 then transfer = 0 end
  -- 0 means the race's distance, so it is not clamped away.
  if laps < 0 then laps = 0 elseif laps > CFG.maxTotalLaps then laps = CFG.maxTotalLaps end
  race.heatLaps = laps
  -- Not clamped to the heat size: the field is unknown until the draw.
  race.heatCount    = count
  race.heatTransfer = transfer
  if count == 0 then
    -- Off: a stale heatCurrent would grid nobody.
    race.heatCurrent = 0
    race.heatsDrawn  = false
    race.heatLaps    = 0
    race.forgetHeats()
    for _, rec in pairs(players) do
      rec.heat, rec.heatPos, rec.transferred = nil, nil, nil
      rememberIdentity(rec)
    end
    if race.gridMode == 'heats' then race.gridMode = 'quali' end
  end
  broadcastState()
  print(string.format('[PhoenixRM] Heat program: %s (by %s)',
    count == 0 and 'off' or (count .. ' heats, top ' .. transfer .. ' transfer, '
      .. (laps > 0 and (laps .. ' laps each') or 'race distance')),
    MP.GetPlayerName(pid) or pid))
end

-- Split the field into heats by SERPENTINE (1..N, then back N..1), so every heat
-- gets a quick driver and a slow one and the transfers are comparable. Unseeded
-- drivers go last, in join order.
function RM_onDrawHeats(pid)
  if not requireAuth(pid) then return end
  if sessionUnderWay() then
    MP.SendChatMessage(pid, '[PhoenixRM] Cannot redraw the heats while a session is under way.')
    return
  end
  if race.heatCount < 2 then
    MP.SendChatMessage(pid, '[PhoenixRM] Set the number of heats to 2 or more first.')
    return
  end
  -- The whole field: the draw creates the heats (isEntrant would filter). No
  -- car is no place in a heat either, unless an admin added them.
  race.refreshCars()
  local field = {}
  for _, rec in pairs(players) do
    if not rec.spectating and not race.carOut(rec) then field[#field + 1] = rec end
  end
  if #field == 0 then
    MP.SendChatMessage(pid, '[PhoenixRM] Nobody to draw: every connected driver is '
      .. 'sitting out or has no car spawned.')
    return
  end
  -- What the draw is seeded on; the serpentine is the same either way.
  local mode = race.heatDraw or 'quali'
  local seeded = 0          -- how many drivers the seed actually knows about
  if mode == 'random' then
    shuffle(field)
    seeded = #field
  elseif mode == 'points' then
    -- Championship order, leader first, read without enrolling anybody.
    local pts = {}
    for _, rec in ipairs(field) do
      local p = cupSeasonPoints and cupSeasonPoints(rec) or nil
      pts[rec.id] = p
      if p then seeded = seeded + 1 end
    end
    if seeded == 0 then
      -- Refused: with no points it would quietly become join order.
      MP.SendChatMessage(pid, '[PhoenixRM] Nobody in the field has any '
        .. 'championship points, so there is no order to seed from. Run a cup '
        .. 'round first, or draw on qualifying times or at random.')
      return
    end
    table.sort(field, function (a, b)
      local pa, pb = pts[a.id], pts[b.id]
      if pa and pb then
        if pa ~= pb then return pa > pb end
      elseif pa ~= pb then
        return pa ~= nil
      end
      return a.id < b.id
    end)
  else
    for _, rec in ipairs(field) do if rec.qualiBest then seeded = seeded + 1 end end
    table.sort(field, function (a, b)
      local ta, tb = a.qualiBest, b.qualiBest
      if ta and tb then
        if ta ~= tb then return ta < tb end
      elseif ta ~= tb then
        return ta ~= nil
      end
      return a.id < b.id
    end)
    -- Said out loud when no qualifying times exist: the draw is join order.
    if seeded == 0 then
      MP.SendChatMessage(pid, '[PhoenixRM] Nobody set a qualifying time, so '
        .. 'this draw is in join order. Draw at random or on championship '
        .. 'points if you want a real seeding.')
    end
  end
  local n = race.heatCount
  race.forgetHeats()
  for i, rec in ipairs(field) do
    -- The serpentine as arithmetic over each pass of 2n drivers.
    local k = (i - 1) % (2 * n)
    rec.heat = (k < n) and (k + 1) or (2 * n - k)
    rec.heatPos     = nil
    rec.transferred = nil
    rememberIdentity(rec)
  end
  race.heatsDrawn  = true
  race.heatCurrent = 1
  -- Say what was drawn, per heat.
  local sizes = {}
  for h = 1, n do
    local c = 0
    for _, rec in ipairs(field) do if rec.heat == h then c = c + 1 end end
    sizes[#sizes + 1] = 'H' .. h .. ':' .. c
  end
  local SEED_WORDS = {
    quali  = 'seeded on qualifying times',
    random = 'drawn at random',
    points = 'seeded on championship points',
  }
  MP.SendChatMessage(-1, string.format(
    '[PhoenixRM] HEATS DRAWN: %d drivers into %d heats (%s), %s. Top %d from '
    .. 'each transfer to the feature.', #field, n, table.concat(sizes, ' '),
    SEED_WORDS[mode] or SEED_WORDS.quali, race.heatTransfer))
  print(string.format('[PhoenixRM] Heats drawn by %s: %d drivers, %d heats (%s)',
    MP.GetPlayerName(pid) or pid, #field, n, table.concat(sizes, ' ')))
  broadcastState()
end

-- What the heat draw is seeded on; idle-locked. Changing it does not redraw.
function RM_onSetHeatDraw(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  local mode = tostring(data.mode or '')
  if mode ~= 'quali' and mode ~= 'random' and mode ~= 'points' then return end
  race.heatDraw = mode
  broadcastState()
  print(string.format('[PhoenixRM] Heat draw seeded on %s (by %s)',
    mode, MP.GetPlayerName(pid) or pid))
end

-- Which heat is set up next (0: the feature): what isEntrant grids.
function RM_onSetHeatCurrent(pid, rawData)
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  local heat = math.floor(tonumber(data.heat) or 0)
  if heat < 0 or heat > race.heatCount then return end
  race.heatCurrent = heat
  broadcastState()
  print(string.format('[PhoenixRM] Next session: %s (by %s)',
    heat == 0 and 'the FEATURE' or ('heat ' .. heat), MP.GetPlayerName(pid) or pid))
end

-- ---------------------------------------------------------------------------
-- The caution and the restart
-- ---------------------------------------------------------------------------
-- Who leads under caution: the top of the FROZEN board among cars still
-- circulating, the car the restart waits on.
local function cautionLeader()
  local best = nil
  for _, rec in pairs(players) do
    if onTrack(rec) then
      if not best or raceOrderLess(rec, best) then best = rec end
    end
  end
  return best
end

-- AWARD `laps` to one locked car: the TAIL of its new lap group on the board at
-- once (cautionSeq only grows, so the last stamp is the back), and the laps
-- OWED until it is there on the road (race.checkTail). NOT credited here: a
-- lapped car is wherever it was on the road, often right behind the leader or
-- just ahead of it, and laps it never drove put it THERE by race distance. The
-- board held the frozen order over that until the green, then thawed to the
-- road and the car jumped up the order, to the lead once. Owed, its lap counter
-- stays its own until it has dropped back to where it restarts. `note` is its
-- entry in the results file's record of the caution.
function race.awardCautionLaps(rec, laps, reason, note)
  race.cautionSeq  = race.cautionSeq + 1
  rec.cautionPos   = race.cautionSeq
  rec.cautionDown  = rec.cautionDown - laps
  rec.lapsOwed     = (rec.lapsOwed or 0) + laps
  rec.lapsOwedWhy  = reason
  rec.lapsOwedNote = note
  rec.tailSeen, rec.tailBehind = nil, nil
  -- Dropping to the tail after a reset too: the owed laps' watch covers it.
  rec.resetTail = nil
end

-- CREDIT `laps` to one car, once it is at the tail: its lap counter. The client
-- is told the lap it now owns (RM_LapCredit): RM_onProgress drops telemetry
-- whose lap disagrees with the server's. Its checkpoint telemetry is KEPT: the
-- car has not moved, and with the laps added it is the race distance of the
-- place it took. Cleared, it read as a car at the line, and the next owed car
-- behind it was out of position until its next report.
--
-- A car credited INSIDE ITS OWN CROSSING is still inside RM_onLap. That
-- crossing advances its lap from the credited one and tells the client then
-- (race.crossing): told here, the client would own a lap one short of the
-- server's, and every report after it would be dropped. Credits run off the
-- push now, not the crossing, so this is a guard rather than the common path.
function race.creditCautionLaps(rec, laps, reason)
  if race.lapsMoved then race.lapsMoved(rec, laps) end
  rec.currentLap      = (rec.currentLap or 0) + laps
  rec.cautionCredited = (rec.cautionCredited or 0) + laps
  local crossing = race.crossing
  if crossing and crossing.rec == rec then
    crossing.laps, crossing.reason = crossing.laps + laps, reason
    return
  end
  MP.TriggerClientEvent(rec.id, 'RM_LapCredit', Util.JsonEncode({
    lap = rec.currentLap, laps = laps, reason = reason,
  }))
end

-- The results file's record of one caution's credits.
function race.noteLapCredits(rule, cars)
  race.lapCredits[#race.lapCredits + 1] = {
    caution = race.cautionCount, rule = rule, cars = cars,
  }
end

-- THE FREE PASS: the highest-placed car a lap or more down (not the furthest
-- back, which would always be the same slowest car) is awarded one lap and the
-- TAIL of the lead lap. The lap is owed until the car is there (race.checkTail).
local function awardLuckyDog(why)
  if not race.luckyDog or race.cautionLucky or not race.caution then return nil end
  local order = raceClassification()
  for _, rec in ipairs(order) do
    if onTrack(rec) and (rec.cautionDown or 0) >= 1 then
      local car = { name = displayName(rec), laps = 1 }
      race.awardCautionLaps(rec, 1, 'luckydog', car)
      race.cautionLucky = rec.id
      race.noteLapCredits('free pass', { car })
      MP.SendChatMessage(-1, string.format(
        '[PhoenixRM] FREE PASS: %s gets their lap back and restarts at the tail '
        .. 'of the lead lap. It counts once they are there: behind every lead-lap car.',
        displayName(rec)))
      print(string.format('[PhoenixRM] Lucky dog: %s awarded a lap, owed until at the tail (%s)',
        rec.name, why or 'field locked'))
      return rec
    end
  end
  return nil
end

-- LAPS BACK: EVERY car a lap or more down is awarded ALL its laps back and
-- restarts at the tail of the lead lap. The lapped cars keep the order they
-- locked in among themselves (one down ahead of two down, then first back
-- first). The laps are owed until each car is there (race.checkTail).
--
-- No once-per-caution latch, unlike the free pass: an awarded car is on the
-- lead lap on the board (cautionDown 0), so running this again only picks up a
-- car that locked since, which is every lapped car, as the rule says.
function race.awardLapsBack(why)
  if not race.lapsBack or not race.caution then return nil end
  local given = {}
  for _, rec in ipairs(raceClassification()) do
    if onTrack(rec) and (rec.cautionDown or 0) >= 1 then
      given[#given + 1] = rec
    end
  end
  if #given == 0 then return nil end
  local cars, said = {}, {}
  for _, rec in ipairs(given) do
    local laps = rec.cautionDown
    local car = { name = displayName(rec), laps = laps }
    race.awardCautionLaps(rec, laps, 'lapsback', car)
    cars[#cars + 1] = car
    said[#said + 1] = string.format('%s (+%d)', displayName(rec), laps)
    print(string.format('[PhoenixRM] Laps back: %s awarded +%d lap%s, owed until at the tail (%s)',
      rec.name, laps, laps == 1 and '' or 's', why or 'field locked'))
  end
  race.noteLapCredits('laps back', cars)
  MP.SendChatMessage(-1, string.format(
    '[PhoenixRM] LAPS BACK: every lapped car gets its laps back and restarts at '
    .. 'the tail of the lead lap: %s. They count once each car is there: behind '
    .. 'every lead-lap car.', table.concat(said, ', ')))
  return given
end

-- WHERE OWED LAPS ARE TAKEN: behind every car ahead of it on the frozen board,
-- on the road, counting the laps owed. Held there a second, CONFIRM (reports
-- are a third of a second apart, and two cars side by side swap places in them)
-- and the laps are credited: its race distance is then the place the board
-- gives it, so the green changes nothing. Until then `tailBehind` names the car
-- it must drop behind, the lowest on the board of those it is still not behind,
-- for its own HUD and the board's OUT OF POSITION.
--
-- Cars owing laps themselves are not counted: their road place is not their
-- board place yet. Lapped cars left a lap down (the free pass) are behind on
-- the board, so not counted either: a lead-lap car is ahead of them anyway.
--
-- `final` is the green, with no more waiting: behind them now, the laps are
-- credited, with no margin; still not, they are NOT. The car is then scored
-- where its own laps put it, the only place the board can be right about it.
function race.checkTail(final)
  if not race.caution then return end
  local MARGIN, CONFIRM = final and 0 or 2.0, 1.0
  for _, rec in pairs(players) do
    if (rec.lapsOwed or rec.resetTail) and onTrack(rec) then
      local block = nil
      for _, other in pairs(players) do
        -- Nor a car in the pits: its place is the road's once it rejoins.
        -- Nor one dropping back after a reset: it is no guide either.
        if other ~= rec and onTrack(other) and other.cautionPos and not other.lapsOwed
            and not other.resetTail and not other.pitRejoin and raceOrderLess(other, rec) then
          local ahead = race.aheadOnRoad(other, rec, MARGIN, rec.lapsOwed)
          -- Unknown (a distance not reported yet) holds the watch where it
          -- was; at the green, a car already seen in place keeps it.
          if ahead == false or (ahead == nil and not (final and rec.tailSeen)) then
            if not block or raceOrderLess(block, other) then block = other end
          end
        end
      end
      if block then
        rec.tailSeen   = nil
        rec.tailBehind = displayName(block)
      else
        rec.tailBehind = nil
        rec.tailSeen = rec.tailSeen or race.time
        if final or race.time - rec.tailSeen >= CONFIRM then
          if rec.lapsOwed then race.takeOwedLaps(rec) else race.resetAtTail(rec) end
        end
      end
      if final and rec.lapsOwed then race.forfeitOwedLaps(rec) end
      if final and rec.resetTail then race.resetTailMissed(rec) end
    end
  end
end

-- PITTED UNDER CAUTION: being in the pits while the order is frozen gives the
-- car's place up, and it RESTARTS WHERE IT REJOINS THE FIELD: behind every car
-- of its lap that went by while it was in there, ahead of those that had not
-- reached it, as a car coming out of the pits does under any caution. Without
-- this the frozen board kept the car in its place, every car that drove by it
-- in the pits was reported as passing under caution and told to give the place
-- back, and it rejoined where it had stopped.
--
-- IN THE PITS is from the pit entry gate to the pit exit gate, a drive through
-- included: rec.pitLane, off the car's own progress reports, true or false on a
-- layout with both gates (race.checkPitLane). With no such gates, or a client
-- too old to say, it is nil: from a stop in a stall to the next gate cleared.
--
-- Until it rejoins it is out of the pass watch, both ways: a car
-- going by a car in the pits passes nobody. Passes on it still owed are not
-- owed any more; its own are moot. It REJOINS as it leaves the pits, or a gate
-- later when who went by cannot be told yet (race.pitPlaceKnown), or at the
-- green if that comes first. A car
-- still racing back to the line (its place not locked) has nothing to give up:
-- its place locks where it crosses.
function race.pitUnderCaution(rec)
  if not race.caution or not rec.cautionPos or race.sessionKind ~= 'race' then return end
  -- Two stalls on one visit is one stop.
  if rec.pitRejoin then return end
  rec.pitRejoin = true
  -- Sent to the tail after a reset: a stop does not undo that. Placed where it
  -- rejoined, a car out of the pits ahead of the field would be ahead of it.
  if rec.cautionTail then rec.resetTail, rec.resetTailDue = nil, true end
  rec.pitFrom   = { laps = progress.lapsDone(rec), cp = rec.cpCleared or 0, lane = rec.pitLane == true }
  -- `drove`: no stop in a stall on this visit yet. RM_onPitStop takes it off.
  rec.pitNote   = { caution = race.cautionCount, lap = race.boardLap(rec), name = displayName(rec),
    drove = (rec.pitLane == true and not rec.pitStopped) or nil }
  if #race.cautionPits < 200 then race.cautionPits[#race.cautionPits + 1] = rec.pitNote end
  rec.ucSeen, rec.ucPass, rec.ucPassed = nil, nil, nil
  for _, other in pairs(players) do
    if other.ucSeen then other.ucSeen[rec.id] = nil end
  end
  for _, p in ipairs(race.cautionPasses) do
    if not p.restored and (p.passedId == rec.id or p.passerId == rec.id) then
      p.restored, p.pitted = true, true
      local passer = players[p.passerId]
      if passer and passer.ucPass then passer.ucPass[p.passedId] = nil end
      if p.passedId == rec.id and passer then
        MP.SendChatMessage(passer.id, string.format('[PhoenixRM] No need to give the place '
          .. 'back to %s: they pitted.', displayName(rec)))
      end
    end
  end
  MP.SendChatMessage(rec.id, rec.resetTailDue
    and '[PhoenixRM] PITTED UNDER CAUTION: you reset, so you still restart at the tail of your lap.'
    or  '[PhoenixRM] PITTED UNDER CAUTION: you restart where you rejoin the field, behind '
      .. 'every car that goes by while you are in the pits.')
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s pitted under caution: %s.',
    displayName(rec), rec.resetTailDue and 'still to the tail of their lap' or 'restarts where they rejoin'))
  print(string.format('[PhoenixRM] %s pitted under caution #%d', rec.name, race.cautionCount))
end

-- Cars in the pit lane under a caution, stopped or not, and one that was in
-- there as its place locked.
function race.checkPitLane()
  for _, rec in pairs(players) do
    if rec.pitLane == true and onTrack(rec) then race.pitUnderCaution(rec) end
  end
end

-- Laps done and laps owed: race distance as it is once the laps are credited.
function progress.lapsWith(rec)
  return progress.lapsDone(rec) + (rec.lapsOwed or 0)
end

-- Is `a` further round than `b` by the GATES cleared, and through the last one
-- first where both have cleared the same? The second value: they have, so both
-- are on the one leg. Never by the distance to the next gate: that is a
-- straight line, and on a bend the car behind reads closer.
function race.gateFirst(a, b)
  local la, lb = progress.lapsWith(a), progress.lapsWith(b)
  if la ~= lb then return la > lb, false end
  local ca, cb = a.cpCleared or 0, b.cpCleared or 0
  if ca ~= cb then return ca > cb, false end
  return progress.gateStamp(a) < progress.gateStamp(b), true
end

-- Is `other`'s place on the road its place on the board, as a guide to where
-- `rec` rejoins? Not one dropping to the tail for a reset, nor one owed laps,
-- unless `rec` is owed laps too.
function race.pitGuide(other, rec)
  return not other.resetTail and (not other.lapsOwed or rec.lapsOwed ~= nil)
end

-- OUT OF THE PIT LANE: can its place be told? Not while a car behind it on the
-- board shares its leg and came onto it later: that car may have gone by while
-- it was in there, or be behind it still, and the next gate is what says.
-- `low`, by id: the cars a gate or more behind it as it came out. They did not
-- go by in the pits, so one that gets by before the place is set has passed it.
function race.pitPlaceKnown(rec, from)
  local laps, cp = progress.lapsWith(rec), rec.cpCleared or 0
  local fresh = from.low == nil
  if fresh then from.low, from.laps, from.cp = {}, laps, cp end
  local known = true
  for _, other in pairs(players) do
    if other ~= rec and onTrack(other) and other.cautionPos and race.pitGuide(other, rec)
        and (other.cautionDown or 0) == (rec.cautionDown or 0) then
      local ahead, leg = race.gateFirst(other, rec)
      if fresh and not ahead and not leg then from.low[other.id] = true end
      -- Out of the lane too, and waiting on the same gate: the first through
      -- it is placed first. One still in the lane is not compared.
      local waiting = other.pitRejoin and other.pitLane == false and other.pitFrom and other.pitFrom.lane
      if leg and not from.low[other.id] and (waiting
          or (not other.pitRejoin and not ahead and other.cautionPos > rec.cautionPos)) then
        known = false
      end
    end
  end
  return known or laps > from.laps or (laps == from.laps and cp > from.cp)
end

-- Back out of the pits: through the pit exit where the car says it is in the
-- pit lane, else a gate cleared since the stop. `final` is the green: every
-- car still in the pits takes its place from the road now. The car furthest
-- round goes first, so two coming out together are placed in that order.
function race.checkPitRejoin(final)
  if not race.caution then return end
  local back = nil
  for _, rec in pairs(players) do
    if rec.pitRejoin and onTrack(rec) then
      back = back or {}
      back[#back + 1] = { rec = rec, laps = progress.lapsWith(rec), cp = rec.cpCleared or 0,
        at = progress.gateStamp(rec) }
    end
  end
  if not back then return end
  table.sort(back, function (a, b)
    if a.laps ~= b.laps then return a.laps > b.laps end
    if a.cp ~= b.cp then return a.cp > b.cp end
    if a.at ~= b.at then return a.at < b.at end
    return a.rec.id < b.rec.id
  end)
  for _, c in ipairs(back) do
    local rec = c.rec
    local from = rec.pitFrom or { laps = 0, cp = 0 }
    local laps, cp = progress.lapsDone(rec), rec.cpCleared or 0
    local out
    if rec.pitLane == true then
      -- A pit lane may have checkpoints in it, or the line: not out yet.
      from.lane, from.low, out = true, nil, false
    elseif from.lane then
      out = final or race.pitPlaceKnown(rec, from)
    else
      out = laps > from.laps or (laps == from.laps and cp > from.cp)
    end
    if final or out then race.pitRejoinSlot(rec, final) end
  end
end

-- ITS PLACE: directly behind the lowest car on the board, of its own lap, that
-- is ahead of it on the road, or was ahead of it on the board and is not in the
-- pits itself: a pit lane shorter than the track must not gain a place. At the
-- head of its lap if there is none. Cars a lap
-- apart are never compared (the board orders laps first), and cars still in the
-- pits are no guide: their road place is not their board place. Every caution
-- place is numbered again in the new order.
--
-- `final` is the green: from the road alone, distances and all. The board goes
-- back to the road next, so a place kept from before the stop would only be a
-- pass its driver has no time left to give back. A car owed laps keeps its
-- board place even so: race.checkTail settles it.
function race.pitRejoinSlot(rec, final)
  local low = rec.pitFrom and rec.pitFrom.low or {}
  rec.pitRejoin, rec.pitFrom = nil, nil
  local down = rec.cautionDown or 0
  local anchor, first = nil, nil
  local locked = {}
  for _, other in pairs(players) do
    if other ~= rec and other.cautionPos then
      locked[#locked + 1] = other
      if onTrack(other) and (other.cautionDown or 0) == down and not other.pitRejoin then
        if not first or other.cautionPos < first.cautionPos then first = other end
        local before = other.cautionPos < rec.cautionPos
        local guide = race.pitGuide(other, rec)
        local ahead
        if final and not rec.lapsOwed then
          ahead = guide and race.aheadOnRoad(other, rec, 0)
          -- A distance not reported yet: the board has to do.
          if ahead == nil then ahead = before end
        else
          ahead = before or (guide and not low[other.id] and (race.gateFirst(other, rec)))
        end
        if ahead and (not anchor or other.cautionPos > anchor.cautionPos) then anchor = other end
      end
    end
  end
  table.sort(locked, function (a, b) return a.cautionPos < b.cautionPos end)
  local seq, placed = 0, false
  for _, other in ipairs(locked) do
    if not placed and not anchor and other == first then
      seq = seq + 1; rec.cautionPos = seq; placed = true
    end
    seq = seq + 1; other.cautionPos = seq
    if not placed and other == anchor then
      seq = seq + 1; rec.cautionPos = seq; placed = true
    end
  end
  -- Nobody of its lap to rejoin among: its own place stands, last of the rest.
  if not placed then seq = seq + 1; rec.cautionPos = seq end
  race.cautionSeq = math.max(race.cautionSeq, seq)
  -- Watched afresh from its new place.
  rec.ucSeen, rec.ucPass, rec.ucPassed = nil, nil, nil
  for _, other in pairs(players) do
    if other.ucSeen then other.ucSeen[rec.id] = nil end
  end
  local behind = anchor and displayName(anchor) or nil
  if rec.pitNote then rec.pitNote.behind = behind or false end
  rec.pitNote = nil
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s rejoined %s after pitting '
    .. 'under caution.', displayName(rec), behind and ('behind ' .. behind) or 'at the head of their lap'))
  -- Reset before the stop or during it: the tail of its lap, from here, and
  -- not told to hold the place it rejoined in.
  if rec.resetTailDue then race.sendToTail(rec) return end
  MP.SendChatMessage(rec.id, behind
    and string.format('[PhoenixRM] REJOINED behind %s: that is your place for the restart. '
      .. 'Hold it until the green.', behind)
    or  '[PhoenixRM] REJOINED at the head of your lap: that is your place for the restart. '
      .. 'Hold it until the green.')
end

-- At the tail: the owed laps are credited.
function race.takeOwedLaps(rec)
  local laps = rec.lapsOwed
  rec.lapsOwed, rec.tailSeen, rec.tailBehind = nil, nil, nil
  race.creditCautionLaps(rec, laps, rec.lapsOwedWhy)
  rec.lapsOwedWhy, rec.lapsOwedNote = nil, nil
  MP.SendChatMessage(rec.id, string.format(
    '[PhoenixRM] IN POSITION: %d lap%s back. You restart P%d at the tail of the '
    .. 'lead lap. Hold it until the green.', laps, laps == 1 and '' or 's', rec.position or 0))
  race.tellRaceControl(string.format(
    '[PhoenixRM] Race control: %s is at the tail, +%d lap%s credited.',
    displayName(rec), laps, laps == 1 and '' or 's'))
end

-- Not at the tail when the green fell: the laps are not credited. On the
-- results file's line too, so a steward reading it sees why (as is a session
-- ended under the caution with laps still owed: thawOrder).
function race.forfeitOwedLaps(rec)
  local laps = rec.lapsOwed
  if rec.lapsOwedNote then rec.lapsOwedNote.forfeit = true end
  rec.lapsOwed, rec.lapsOwedWhy, rec.lapsOwedNote = nil, nil, nil
  rec.tailSeen, rec.tailBehind = nil, nil
  MP.SendChatMessage(rec.id, string.format(
    '[PhoenixRM] GREEN FLAG: you were not at the tail of the lead lap, so your '
    .. '%d lap%s back did not count. You race on from your own laps.',
    laps, laps == 1 and '' or 's'))
  race.tellRaceControl(string.format(
    '[PhoenixRM] Race control: %s was not at the tail at the green: +%d lap%s NOT credited.',
    displayName(rec), laps, laps == 1 and '' or 's'))
end

-- The caution's lap credits, whichever rule is on. Laps back covers the free
-- pass (the first car a lap down is one of every lapped car), so with both on
-- only laps back runs.
local function awardLapCredits(why)
  if race.lapsBack then return race.awardLapsBack(why) end
  return awardLuckyDog(why)
end

-- Lock one driver's caution place at their own crossing, ONCE (the field keeps
-- crossing under yellow). `completed` is the lap just finished. The free pass, or
-- laps back, is awarded when the last car locks, so the board shows it before
-- the green.
local function lockCaution(rec, completed)
  if not race.caution or rec.cautionPos then return end
  local down = (race.cautionLap or completed) - completed
  if down < 0 then down = 0 end
  race.cautionSeq = race.cautionSeq + 1
  rec.cautionPos  = race.cautionSeq
  rec.cautionDown = down
  -- Reset racing back to the line: its place is the tail of its lap. Any
  -- other car locking now goes ahead of the cars already sent there.
  if rec.resetTailDue then race.sendToTail(rec) else race.keepTailBehind() end
  for _, other in pairs(players) do
    if onTrack(other) and not other.cautionPos then return end
  end
  awardLapCredits('field locked')
end

-- FROZEN AT THE CALL (cautionMode 'call'): the board as it stands this instant
-- is the order, with no race back. Every car on track locks now, in the live
-- order, and its laps down are counted on the road against the leader
-- (progress.lapsBehind: one more lap on the counter is not a lap down until the
-- leader is past). Only as exact as the last position reports, about a third
-- of a second old, so two cars side by side are ordered as they last reported.
function race.freezeAtCall(who, underRed)
  race.cautionPending = false
  race.caution        = true
  local leader = nil
  for _, rec in ipairs(raceClassification()) do
    if onTrack(rec) then
      leader = leader or rec
      race.cautionSeq = race.cautionSeq + 1
      rec.cautionPos  = race.cautionSeq
      rec.cautionDown = progress.lapsBehind(leader, rec)
    end
  end
  -- What a car that joins the track later is measured against (lockCaution).
  race.cautionLap = leader and progress.lapsDone(leader) or nil
  -- Under a red the field is stopped where it stands, which is the order taken.
  MP.SendChatMessage(-1, underRed
    and string.format('[PhoenixRM] CAUTION CALLED UNDER THE RED FLAG: positions '
      .. 'are frozen where you stand. Stay stopped; when the red is lifted, hold your '
      .. 'place under caution. By %s.', tostring(who))
    or  string.format('[PhoenixRM] CAUTION - FULL COURSE YELLOW: POSITIONS ARE '
      .. 'FROZEN AS OF NOW. Slow down and hold your place: a pass under yellow does '
      .. 'not count, and race control is told.%s By %s.', race.cautionSpeedLine(), tostring(who)))
  print(string.format('[PhoenixRM] CAUTION #%d called by %s at %.1fs: frozen at the call',
    race.cautionCount, tostring(who), race.time))
  if leader then race.gwcStretch(leader.currentLap or 0) end
  -- The whole field is locked, so the free pass (or laps back) is decided now.
  awardLapCredits('field frozen at the call')
  broadcastState()
end

-- Messages for race control: every logged-in admin or moderator, wherever they
-- are, and the console.
function race.tellRaceControl(msg)
  for pid in pairs(MP.GetPlayers() or {}) do
    if isAuthenticated(pid) then MP.SendChatMessage(pid, msg) end
  end
  print(msg)
end

-- Is `a` ahead of `b` in the race on the road: laps, then checkpoints, then
-- distance to the next one, by `margin` meters at least. nil when it cannot be
-- told (a distance not reported yet), which leaves the watch where it was.
-- `bLaps`: laps added to b's (the laps it is owed, race.checkTail).
function race.aheadOnRoad(a, b, margin, bLaps)
  local la, lb = progress.lapsDone(a), progress.lapsDone(b) + (bLaps or 0)
  if la ~= lb then return la > lb end
  local ca, cb = a.cpCleared or 0, b.cpCleared or 0
  if ca ~= cb then return ca > cb end
  local da, db = a.distNext, b.distNext
  if not (da and db) then return nil end
  return da + margin < db
end

-- The loaded route as legs, for the pack: each leg's length, gate centre to
-- gate centre in a straight line, and the metres to the start of each. Leg 1
-- starts at the line (the last gate) on a circuit, at the first grid slot on a
-- sprint. Built once per loaded layout; nil with none to measure.
function race.routeGeometry()
  local l = race.layout
  if type(l) ~= 'table' or type(l.checkpoints) ~= 'table' then return nil end
  local geo = race.routeGeo
  if geo and geo.layout == l then return geo end
  local cps, n = l.checkpoints, #l.checkpoints
  if n < 2 then return nil end
  local function xyzOf(p)
    if type(p) ~= 'table' then return nil end
    local x, y = tonumber(p.x), tonumber(p.y)
    if not (x and y) then return nil end
    return x, y, tonumber(p.z) or 0
  end
  local seg, cum = {}, { [0] = 0 }
  for i = 1, n do
    local from = cps[i - 1]
    if i == 1 then
      from = race.pointToPoint and (type(l.startPositions) == 'table' and l.startPositions[1]) or cps[n]
    end
    local ax, ay, az = xyzOf(from)
    local bx, by, bz = xyzOf(cps[i])
    local d = 0
    if ax and bx then
      d = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2 + (bz - az) ^ 2)
    end
    seg[i], cum[i] = d, cum[i - 1] + d
  end
  if cum[n] <= 0 then return nil end
  geo = { layout = l, n = n, seg = seg, cum = cum, total = cum[n], circuit = not race.pointToPoint }
  race.routeGeo = geo
  return geo
end

-- Metres `rec` has come along the route: whole laps, the legs cleared on this
-- one, and the part of the next driven (its length less the distance left to
-- the gate it reported). A curved leg reads short, the same for every car on
-- it, so two cars close together are measured close to right.
function race.routeAt(rec, geo)
  local c = math.floor(tonumber(rec.cpCleared) or 0)
  if c < 0 then c = 0 elseif c > geo.n - 1 then c = geo.n - 1 end
  local leg = geo.seg[c + 1]
  local into = leg - (tonumber(rec.distNext) or leg)
  if into < 0 then into = 0 elseif into > leg then into = leg end
  return progress.lapsDone(rec) * geo.total + geo.cum[c] + into
end

-- THE SAFETY CAR (cautionSpeedLeader). Only the leader is held to the caution
-- speed at first; every other locked car is held once it has caught the pack,
-- so the field closes up behind the leader. rec.inPack goes out on the row and
-- each client holds its own car on it.
--   * THE FRONT CAR PACES: the locked lead-lap car furthest round. That is the
--     frozen leader until it pits or spins and is driven past; then it is the
--     car that went by, so a stop under yellow never lets the field run free.
--   * ROUND THE ROAD from there: a car within cautionCatchGap metres of the
--     pack car ahead of it joins, and leaves at three times that (a pit stop,
--     a spin), so it can drive up again. The first car that has not caught up
--     ends the pack: the cars behind it follow it up the road, not held short
--     of it while it closes.
-- Judged on the last progress reports, a third of a second old: a car arriving
-- fast is held a few metres late, and the limiter only cuts the throttle.
-- With no route to measure (an unsaved one) every locked car is held, as with
-- the switch off.
-- LEADER ONLY (cautionLeaderOnly): the front car, picked the same way, is the
-- only car ever held; there is no pack to join. Needs no route: without one
-- the front car is the frozen leader.
-- ON THE PACE LAP, Leader only holds the pace leader (paceLeader) alone. The
-- safety car without it holds the whole field there, as the switch off does:
-- the field starts nose to tail, so there is nothing to catch up.
function race.packWatch()
  if race.pacing then
    race.packNoRoute = nil
    local lead = race.cautionSpeedLeader and race.cautionLeaderOnly
      and race.cautionSpeedWarn and paceLeader()
    for _, rec in pairs(players) do rec.inPack = rec == lead or nil end
    return
  end
  local on = race.caution and race.cautionSpeedLeader and race.cautionSpeedWarn
  if not on then race.packNoRoute = nil end
  local field = {}
  for _, rec in pairs(players) do
    if on and onTrack(rec) and rec.cautionPos then
      field[#field + 1] = rec
    elseif rec.inPack then
      rec.inPack = nil
    end
  end
  if #field == 0 then return end
  local geo = race.routeGeometry()
  -- LEADER ONLY (cautionLeaderOnly): the front car is held and nobody else,
  -- ever. With no route to measure, the front car is the frozen leader.
  if not geo and race.cautionLeaderOnly then
    local lead = field[1]
    for i = 2, #field do
      local rec = field[i]
      local dr, dl = rec.cautionDown or 0, lead.cautionDown or 0
      if dr < dl or (dr == dl and rec.cautionPos < lead.cautionPos) then lead = rec end
    end
    for _, rec in ipairs(field) do rec.inPack = rec == lead or nil end
    return
  end
  if not geo then
    for _, rec in ipairs(field) do rec.inPack = true end
    -- Otherwise it looks like the switch did nothing. Once per caution.
    if not race.packNoRoute then
      race.packNoRoute = true
      race.tellRaceControl('[PhoenixRM] Race control: the safety car needs a saved '
        .. 'layout loaded to measure the gaps along. None is, so every car is held '
        .. 'as its place locks.')
    end
    return
  end
  local along, lead = {}, nil
  for _, rec in ipairs(field) do
    along[rec] = race.routeAt(rec, geo)
    if not lead then
      lead = rec
    else
      local dr, dl = rec.cautionDown or 0, lead.cautionDown or 0
      if dr < dl or (dr == dl and along[rec] > along[lead]) then lead = rec end
    end
  end
  if race.cautionLeaderOnly then
    for _, rec in ipairs(field) do rec.inPack = rec == lead or nil end
    return
  end
  -- Metres behind the front car on the road. On a circuit a lapped car right
  -- behind it is right behind it; on a sprint nobody is ahead of it.
  local back = {}
  for _, rec in ipairs(field) do
    local d = along[lead] - along[rec]
    if geo.circuit then d = d % geo.total elseif d < 0 then d = 0 end
    back[rec] = rec == lead and -1 or d
  end
  table.sort(field, function (a, b)
    if back[a] ~= back[b] then return back[a] < back[b] end
    return a.cautionPos < b.cautionPos
  end)
  local gap, prev, open = race.cautionCatchGap, 0, true
  for i, rec in ipairs(field) do
    local d = math.max(back[rec], 0)
    if i == 1 then
      rec.inPack = true
    elseif open and d - prev <= (rec.inPack and gap * 3 or gap) then
      rec.inPack, prev = true, d
    else
      rec.inPack, open = nil, false
    end
  end
end

-- Is `a` past a gate `b` has not reached? Laps, then checkpoints: crossings,
-- each reported the frame it happens.
function race.gateAhead(a, b)
  local la, lb = progress.lapsDone(a), progress.lapsDone(b)
  if la ~= lb then return la > lb end
  return (a.cpCleared or 0) > (b.cpCleared or 0)
end

-- When `rec` reached the gate it is past, on the server's clock. Now when
-- unstamped: a lap credit moves the counter without a crossing.
function progress.gateStamp(rec)
  local onLap = rec.splits and rec.splits[rec.currentLap or 0]
  return onLap and onLap[rec.cpCleared or 0] or race.time
end

-- THE PASS WATCH. Under a caution the board holds the frozen order whatever
-- happens on the road, so a pass gains nothing while the yellow is out -- but
-- the green thaws the board back to the road, and a place taken under yellow
-- and never given back is kept from then on. So every car locked behind
-- another is compared with it AT THE GATES:
--   * through a gate PASS_LEAD seconds or more before it is a PASS: the driver
--     is told to give it back and race control is told who and whom.
--   * the other car through a gate that far ahead again is the place GIVEN
--     BACK, and both are told.
-- NEVER BY THE DISTANCE TO THE NEXT GATE: it is a straight line, and on a leg
-- that bends away from its gate the car behind reads closer. A pack running
-- nose to tail through such bends logged every car passing every other and
-- giving it back, several times a lap. The lead is timed from the crossing
-- stamps, so the push cadence does not shorten it; under it, two cars side by
-- side through a gate, a ping apart, are no pass.
-- Cars a lap or more down are compared by race distance like everybody, so a
-- lead-lap car going by a backmarker on the road is no pass. A car still OWED
-- laps (the free pass, or laps back) is left out: it is dropping to the tail,
-- and race.checkTail watches it instead. Once credited it is at the tail, its
-- race distance is its place, and a pass from there is a pass like any other.
--
-- `final` is the green: the cars in the pits have just been placed.
function race.checkCautionPasses(final)
  if not race.caution then return end
  -- A car back out of the pits takes its place first, then owed laps: a car
  -- slotted or credited on this push is watched from here.
  if not final then race.checkPitLane() end
  race.checkPitRejoin()
  race.checkTail()
  local PASS_LEAD = 0.5
  local field = {}
  for _, rec in pairs(players) do
    if onTrack(rec) and rec.cautionPos and not rec.lapsOwed and not rec.resetTail
        and not rec.pitRejoin then
      field[#field + 1] = rec
    end
  end
  table.sort(field, function (a, b)
    local da, db = a.cautionDown or 0, b.cautionDown or 0
    if da ~= db then return da < db end
    return a.cautionPos < b.cautionPos
  end)
  for i = 1, #field do
    local a = field[i]
    a.ucSeen = a.ucSeen or {}
    a.ucPass = a.ucPass or {}
    local names = nil
    for j = 1, i - 1 do
      local b = field[j]
      local open = a.ucPass[b.id]
      -- ucSeen: since when the car now in front has led through a gate.
      local front, back = a, b
      if open then front, back = b, a end
      local lead = nil
      if race.gateAhead(front, back) then
        a.ucSeen[b.id] = a.ucSeen[b.id] or progress.gateStamp(front)
        lead = race.time - a.ucSeen[b.id] >= PASS_LEAD
      else
        a.ucSeen[b.id] = nil
      end
      if open then
        if lead then
          open.restored = true
          a.ucPass[b.id], a.ucSeen[b.id] = nil, nil
          MP.SendChatMessage(a.id, string.format(
            '[PhoenixRM] Place given back to %s. Hold it until the green.', displayName(b)))
          race.tellRaceControl(string.format(
            '[PhoenixRM] Race control: %s gave the place back to %s.', open.passer, open.passed))
        else
          names = names and (names .. ', ' .. displayName(b)) or displayName(b)
        end
      elseif lead then
        -- Cleared, so it times the give-back from here.
        a.ucSeen[b.id] = nil
        local entry = {
          lap = race.boardLap(a), at = race.time,
          passer = displayName(a), passerId = a.id,
          passed = displayName(b), passedId = b.id, restored = false,
        }
        race.cautionPasses[#race.cautionPasses + 1] = entry
        a.ucPass[b.id] = entry
        names = names and (names .. ', ' .. entry.passed) or entry.passed
        -- Under a red the field is told to stop where it is, so the place
        -- goes back once the red is lifted, not by moving now.
        entry.underRed = race.flag == 'red' or nil
        MP.SendChatMessage(a.id, string.format(entry.underRed
          and '[PhoenixRM] PASSED UNDER THE RED FLAG: you went by %s. Stay stopped, '
            .. 'and give the place back when the red is lifted. Race control has been told.'
          or  '[PhoenixRM] PASSED UNDER CAUTION: you went by %s. Give the place '
            .. 'back now: it does not count, and race control has been told.', entry.passed))
        race.tellRaceControl(string.format(
          '[PhoenixRM] Race control: %s passed %s under %s (lap %d).',
          entry.passer, entry.passed, entry.underRed and 'the red flag' or 'caution', entry.lap))
      end
    end
    a.ucPassed = names
  end
end

-- End the caution: one path for the Green button and Restart.
local function restartRace(why)
  if not race.caution then return false end
  -- The fallback award: a car that never crossed again means the field never
  -- fully locked, and the green must not cancel the pass (or the laps back).
  awardLapCredits('restart called before the field was fully locked')
  -- OWED LAPS ARE SETTLED NOW, before the board thaws to the road: credited to
  -- a car at the tail, not to one still out of position. Either way the road
  -- then says what the board said.
  race.checkPitRejoin(true)
  race.checkTail(true)
  -- A pass still not given back is kept from here on, because the board goes
  -- back to the road. Nothing here can take it away (there are no penalties to
  -- give), so race control hears about every one before the order thaws.
  race.checkCautionPasses(true)
  for _, p in ipairs(race.cautionPasses) do
    if not p.restored and not p.reported then
      p.reported = true
      race.tellRaceControl(string.format(
        '[PhoenixRM] Race control: at the green, %s is still ahead of %s after '
        .. 'passing under caution (lap %d).', p.passer, p.passed, p.lap))
    end
  end
  -- Off the frozen board, before it thaws.
  local lead = cautionLeader()
  local gwc = race.gwcAttempt(lead and lead.currentLap)
  race.caution        = false
  race.cautionPending = false
  race.restartPending = false
  race.flag           = 'green'
  thawOrder()
  MP.SendChatMessage(-1, string.format(
    '[PhoenixRM] GREEN FLAG - RESTART! Racing resumes after %d lap%s under caution.%s',
    race.cautionLaps, race.cautionLaps == 1 and '' or 's', gwc))
  print(string.format('[PhoenixRM] RESTART at %.1fs after %d caution lap(s): %s',
    race.time, race.cautionLaps, why or 'called by an admin'))
  broadcastState()
  return true
end

-- The restart waiting on the leader, gated on them being on the LAST leg (a
-- restart called just past the line would fire at once). With slotCount 0 (an
-- unsaved route) the leader's crossing triggers it instead, in RM_onLap.
local function restartWatch()
  -- A red flag holds everything.
  if race.flag == 'red' then return end
  if race.slotCount <= 0 then return end
  local leader = cautionLeader()
  if not leader or not leader.distNext then return end
  if (leader.cpCleared or 0) < race.slotCount - 1 then return end
  if race.greenApproach(leader) then
    local lap = leader.currentLap
    -- Short of the line, so the leader's crossing is still a lap under caution.
    if restartRace(string.format('%s is %.1fm from the line', leader.name, leader.distNext)) then
      race.restartLap = lap
    end
  end
end

-- A full-course yellow, during a race only.
function RM_onCaution(pid)
  if not requireAuth(pid) then return end
  if not sessionRunning() then
    MP.SendChatMessage(pid, '[PhoenixRM] No race is running, so there is nothing to neutralise.')
    return
  end
  -- Qualifying runs but has no order to freeze (a separate test, or it was
  -- told no session was running).
  if isQualiSession() then
    MP.SendChatMessage(pid, '[PhoenixRM] Qualifying has no running order to freeze: '
      .. 'drivers are on their own laps and the board is a list of best times.')
    return
  end
  -- Already under yellow on the pace lap: the green ends it.
  if race.pacing then
    MP.SendChatMessage(pid, '[PhoenixRM] The field is already under yellow on the '
      .. 'pace lap. The green flag is what ends it.')
    return
  end
  if race.caution or race.cautionPending then
    MP.SendChatMessage(pid, '[PhoenixRM] The race is already under caution. '
      .. 'Restart when the track is clear.')
    return
  end
  local lead = cautionLeader()
  race.cautionCalledOn = lead and lead.currentLap or nil
  race.restartPending = false
  race.cautionLucky   = nil
  -- CALLED UNDER A RED, THE RED STAYS. It used to be overwritten with the
  -- yellow, which lifted the red without a word: the clock ran again and a
  -- stopped field was told to race back. Lifting the red (RM_onSetFlag) is what
  -- puts the field under this caution.
  local underRed = race.flag == 'red'
  if not underRed then race.flag = 'yellow' end
  race.cautionLap     = nil
  race.cautionLaps    = 0
  race.cautionSeq     = 0
  race.cautionCount   = race.cautionCount + 1
  race.cautionRulesUsed[race.cautionMode] = true
  local who = MP.GetPlayerName(pid) or pid
  if race.cautionMode == 'call' then
    race.freezeAtCall(who, underRed)
    -- The cars that reset in the crash it was called for: to the tail.
    race.resetCautionCalled()
    return
  end
  -- CALLED, NOT FROZEN: official when the LEADER takes the line (RM_onLap).
  race.cautionPending = true
  if underRed then
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] CAUTION CALLED UNDER THE RED FLAG: stay stopped. When the red '
      .. 'is lifted, race back to the line: positions lock as you complete that lap. '
      .. 'By %s.', tostring(who)))
    print(string.format('[PhoenixRM] CAUTION #%d called by %s at %.1fs under the red: '
      .. 'racing back to the line once it is lifted', race.cautionCount, tostring(who), race.time))
    race.resetCautionCalled()
    broadcastState()
    return
  end
  MP.SendChatMessage(-1, string.format(
    '[PhoenixRM] CAUTION - FULL COURSE YELLOW: RACE BACK TO THE LINE. Positions '
    .. 'lock as you complete this lap, and the leader decides which lap that is. '
    .. 'Slow down and hold station once you are past.%s By %s.',
    race.cautionSpeedLine(), tostring(who)))
  print(string.format('[PhoenixRM] CAUTION #%d called by %s at %.1fs: racing back to the line',
    race.cautionCount, tostring(who), race.time))
  race.resetCautionCalled()
  broadcastState()
end

-- The restart is CALLED: the admin decides there is one, the leader decides
-- when (the green on the run to the line, with the field packed up).
function RM_onRestart(pid)
  if not requireAuth(pid) then return end
  if not race.caution then
    MP.SendChatMessage(pid, race.cautionPending
      and '[PhoenixRM] The field is still racing back to the line. The restart '
          .. 'can be called once the caution is official.'
      or  '[PhoenixRM] The race is not under caution, so there is nothing to restart.')
    return
  end
  if race.restartPending then
    MP.SendChatMessage(pid, '[PhoenixRM] A restart is already called: the green '
      .. 'falls on the run to the line. Cancel it to hold the caution.')
    return
  end
  -- AT THE LATEST NOW, laps back and the free pass are awarded (a car that never
  -- crossed again keeps the field from locking), so a lapped car has the run to
  -- the green to drop to the tail rather than none.
  awardLapCredits('restart called before the field was fully locked')
  race.checkTail()
  race.restartPending = true
  race.drawGreenZone()
  local who = MP.GetPlayerName(pid) or pid
  MP.SendChatMessage(-1, string.format(
    '[PhoenixRM] RESTART THIS LAP: the green flag can fall anywhere on the run '
    .. 'to the line. Close up, hold position until then. By %s.', tostring(who)))
  -- Race control hears who still has to get to the tail: a lap back not taken
  -- by the green is not credited.
  for _, rec in pairs(players) do
    if rec.lapsOwed and onTrack(rec) then
      race.tellRaceControl(string.format(
        '[PhoenixRM] Race control: %s is OUT OF POSITION: owed %d lap%s back, '
        .. 'and must drop behind %s before the green.', displayName(rec), rec.lapsOwed,
        rec.lapsOwed == 1 and '' or 's', rec.tailBehind or 'the lead lap'))
    elseif rec.resetTail and onTrack(rec) then
      race.tellRaceControl(string.format(
        '[PhoenixRM] Race control: %s is OUT OF POSITION after a reset, and must drop '
        .. 'behind %s before the green.', displayName(rec), rec.tailBehind or 'the last car of their lap'))
    end
  end
  print(string.format('[PhoenixRM] Restart called by %s at %.1fs, waiting on the leader',
    tostring(who), race.time))
  broadcastState()
  -- Judged now too, for a leader already on the last leg.
  restartWatch()
end

-- Wave a called restart off. Only the call goes: the race stays neutralised and
-- the caution laps keep counting (pressing Caution again would count a second
-- yellow).
function RM_onCancelRestart(pid)
  if not requireAuth(pid) then return end
  if not race.restartPending then
    MP.SendChatMessage(pid, '[PhoenixRM] No restart is called, so there is nothing '
      .. 'to wave off.')
    return
  end
  race.restartPending = false
  local who = MP.GetPlayerName(pid) or pid
  MP.SendChatMessage(-1, string.format(
    '[PhoenixRM] RESTART WAVED OFF: stay under caution, hold your position. '
    .. 'By %s.', tostring(who)))
  print(string.format('[PhoenixRM] Restart cancelled by %s at %.1fs',
    tostring(who), race.time))
  broadcastState()
end

-- Start the race BEHIND THE PACE CAR, with no countdown: the alternative to
-- Start Countdown, not a step before it. Refused unless the pace lap is armed.
function RM_onStartRace(pid)
  if not requireAuth(pid) then return end
  if race.phase ~= 'grid' then return end
  if not paceLapArmed() then
    MP.SendChatMessage(pid, '[PhoenixRM] Start Race runs a PACE LAP, and the '
      .. 'pace lap is not armed for this session. Use Start Countdown, or turn '
      .. 'the pace lap on in Race settings.')
    return
  end
  if not race.dropUnready() then
    MP.SendChatMessage(pid, '[PhoenixRM] Nobody is ready yet. Wait for Ready, '
      .. 'or press Ready All to place everyone.')
    return
  end
  reportGridAudit(pid)
  -- Hide a countdown left up by an aborted start.
  broadcastCountdown(-1)
  releaseField(true)
  print('[PhoenixRM] Race started behind the pace car by '
    .. (MP.GetPlayerName(pid) or pid))
end

-- End Session: in a race anyone still on track is a DNF; qualifying keeps its
-- best laps. Every car comes back either way.
function RM_onEndRace(pid)
  if not requireAuth(pid) then return end
  if race.phase == 'grid' then
    -- Before the lights: no result, just stand the field down.
    broadcastCountdown(-1)
    race.phase = 'waiting'
    race.gridKind = 'grid'
    for _, rec in pairs(players) do
      if rec.status == 'gridded' then rec.status = 'waiting' end
      -- Called and never placed: the ghost was only for the call.
      if rec.status == 'called' then rec.status, rec.bystander = 'waiting', nil end
    end
    respawnAll('race')
    broadcastState()
    print('[PhoenixRM] Grid stood down by ' .. (MP.GetPlayerName(pid) or pid))
    return
  end
  if not sessionUnderWay() then return end
  MP.CancelEventTimer('RM_CountdownTick')
  broadcastCountdown(-1)  -- hide any countdown overlay
  if isQualiSession() then
    finishSession('ended by ' .. (MP.GetPlayerName(pid) or pid))
    return
  end
  -- A car is home: this is the finish countdown cut short, so the cars still
  -- out are classified on their laps, not retired.
  if race.flagOut then
    race.closeField('ended by ' .. (MP.GetPlayerName(pid) or pid))
    return
  end
  for _, rec in pairs(players) do
    if onTrack(rec) or rec.status == 'gridded' then
      retireAsDnf(rec, 'DNF - Session ended')
    end
  end
  finishSession('ended by ' .. (MP.GetPlayerName(pid) or pid))
end

-- RESTART FROM THE GRID: stop the race, save it (marked restarted, no cup
-- round), and line the same field up on the same grid. Qualifying is kept, and
-- the rerun's results are added to the stopped race's file. In the countdown
-- nothing has been raced, so nothing is saved.
function RM_onRestartFromGrid(pid)
  if not requireAuth(pid) then return end
  if isQualiSession() or (race.phase ~= 'racing' and race.phase ~= 'countdown') then return end
  local who = MP.GetPlayerName(pid) or tostring(pid)
  if race.phase == 'racing' then
    race.voided = 'Restarted from the grid by ' .. who
    RM_onEndRace(pid)
    race.voided = nil
    race.appendTo = race.lastResults
  else
    MP.CancelEventTimer('RM_CountdownTick')
    broadcastCountdown(-1)
  end
  race.regrid = true
  local formed = formGrid('race', who)
  race.regrid = false
  if not formed then race.appendTo = nil return end
  MP.SendChatMessage(-1, '[PhoenixRM] RACE RESTART: the field is back on the same grid. '
    .. 'Start Countdown when everyone is ready.')
  print('[PhoenixRM] Race restarted from the grid by ' .. who
    .. (race.appendTo and (', rerun goes into ' .. (race.appendTo.path or race.appendTo.name)) or ''))
end

function RM_onResetLeaderboard(pid)
  if not requireAuth(pid) then return end
  -- A RACE UNDER WAY IS SAVED FIRST. Reset threw it away, with no file, and
  -- took qualifying with it; Restart from grid is the way to run it again.
  if race.phase == 'racing' and not isQualiSession() then
    -- Its results are final at once: the reset takes the race with it.
    race.noReview = true
    RM_onEndRace(pid)
    race.noReview = nil
  end
  if race.reviewClose then race.reviewClose('the session was reset') end
  race.appendTo = nil
  MP.CancelEventTimer('RM_CountdownTick')
  broadcastCountdown(-1)
  -- Nothing stays ghosted through a session reset: no client is left to report
  -- the space clear.
  clearAllGhosts('session reset')
  wipe(players)
  wipe(lapFirsts)
  race.bestLapTime, race.bestLapPid = nil, nil
  race.phase = 'waiting'
  race.sessionKind = 'race'
  race.gridKind = 'grid'
  race.time = 0.0
  race.endsAt, race.endReason = nil, nil
  race.qualiTime = 0.0
  race.qualiOutLapRun = false
  race.racePaceLapRun = false
  -- The pace lap's CONDITION goes, the RULE stays.
  race.pacing    = false
  race.paceArmed = false
  race.greenAt   = 0.0
  race.caution      = false
  race.cautionPending = false
  race.restartPending = false
  race.cautionLucky = nil
  race.cautionLap   = nil
  race.cautionLaps  = 0
  race.cautionSeq   = 0
  race.cautionCount = 0
  race.cautionLapsTotal = 0
  race.extraLaps, race.extraCaution = 0, 0
  race.extraGwc, race.gwcTried, race.gwcSaidOut = 0, 0, nil
  race.restartLap, race.cautionCalledOn = nil, nil
  race.cautionRulesUsed = {}
  race.cautionPasses    = {}
  race.cautionPits      = {}
  race.stewardLog       = {}
  race.lapCredits       = {}
  thawOrder()
  -- The heat program goes with the evening (the records holding the draw are
  -- gone).
  race.heatCount    = 0
  race.heatTransfer = 0
  race.heatCurrent  = 0
  race.heatsDrawn   = false
  race.heatLaps     = 0
  race.heatDraw     = 'quali'
  race.forgetHeats()
  race.forgetQuali()
  if race.gridMode == 'heats' then race.gridMode = 'quali' end
  race.finalLap     = false
  race.finalLapLeft = 0
  race.raceExpired  = false
  race.raceExpiredAt = nil
  race.lastLapNum   = nil
  race.closeAt, race.flagOut = nil, false
  -- Display names survive in the identity registry.
  clearEntries()
  for id in pairs(onlinePlayers()) do
    ensurePlayer(id)
  end
  respawnAll('race')
  broadcastState()
  print('[PhoenixRM] Session reset by ' .. (MP.GetPlayerName(pid) or pid))
end

-- ---------------------------------------------------------------------------
-- Live position telemetry from clients
-- ---------------------------------------------------------------------------
-- Every racing client reports a few times a second:
--   lap  -- the lap it believes it is on (a sanity check only)
--   cp   -- checkpoints cleared on the current lap (metric 2)
--   dist -- meters to the next checkpoint's center (metric 3)
-- Stored, never broadcast here: the tick pushes the order on its own cadence.
local MAX_CHECKPOINTS = 500      -- sanity clamp on a reported checkpoint count
local MAX_REPORT_DIST = 1e6      -- meters; anything beyond this is nonsense

function RM_onProgress(pid, rawData)
  if not sessionRunning() then return end
  local rec = players[pidKey(pid) or -1]
  if not onTrack(rec) then return end
  -- Driving to the line to be put in: nowhere on the lap yet.
  if rec.joinOut then return end
  if type(rawData) ~= 'string' or rawData == '' then return end
  local ok, data = pcall(Util.JsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  -- What became of the car after a contact, whichever lap it was on.
  if data.aft and race.contacts then race.contacts.fate(pid, data.aft) end

  -- A report from another lap than the server's is dropped (positions would
  -- flicker at every crossing).
  local lap = tonumber(data.lap)
  if lap and math.floor(lap) ~= rec.currentLap then return end

  -- CHECKPOINTS cleared, not gates crossed: a branch gate clears the same one.
  local cp = tonumber(data.cp)
  if cp then
    cp = math.floor(cp)
    -- Clamped to the loaded track's length, or a flat ceiling without one.
    local ceiling = race.slotCount > 0 and race.slotCount or MAX_CHECKPOINTS
    if cp < 0 then cp = 0 elseif cp > ceiling then cp = ceiling end
    -- A count that went UP is a crossing (the client reports on the next frame),
    -- so the split is stamped; one that went down is a stale packet.
    if cp > (rec.cpCleared or 0) then progress.record(rec, rec.currentLap, cp) end
    rec.cpCleared = cp
  end

  local dist = tonumber(data.dist)
  if dist and dist >= 0 and dist <= MAX_REPORT_DIST then
    rec.distNext = dist
  end

  -- Between the pit entry and the pit exit, or not. Nil on a layout without
  -- both gates, and from an older client (race.pitUnderCaution).
  if type(data.pit) == 'boolean' then rec.pitLane = data.pit else rec.pitLane = nil end
  if rec.pitLane then rec.pitSeen = true end
  -- Out of the pits: the next visit starts with no stop made.
  if rec.pitLane == false then rec.pitStopped = nil end
end

-- A client crossed the S/F line after every checkpoint. ONE handler for both
-- sessions. The server decides Laps Led (first report per lap number) and the
-- finish (the lap target).
function RM_onLap(pid, rawData)
  if not sessionRunning() then return end
  local rec = ensurePlayer(pid)
  if not rec or not onTrack(rec) then return end
  local quali = isQualiSession()
  -- Every crossing starts the next lap's clock, one that scores nothing too.
  local measured = race.time - (rec.lineAt or race.greenAt)
  rec.lineAt = race.time
  -- What was on the lap, for the lap history (laps.lua).
  local note = race.lapsLine and race.lapsLine(rec, measured) or {}

  -- PUT IN MID-SESSION (race.putIn): this crossing is where the driver's
  -- session resumes. It completes nothing: their lap starts here.
  if rec.joinOut then
    rec.joinOut = nil
    -- The lap the field gave away counts as a crossing, and this car never drove
    -- it: without it they are a lap behind the count, and owe one more than
    -- everyone else. While the pace lap still runs, they are on it.
    if not race.pacing then
      rec.currentLap = math.max(rec.currentLap or 1, 1 + race.lapsGivenAway())
    end
    progress.clear(rec)
    progress.record(rec, rec.currentLap or 1, 0)
    local lap = race.boardLap(rec)
    MP.SendChatMessage(rec.id, quali and '[PhoenixRM] You are on a timed lap.'
      or race.pacing and '[PhoenixRM] You are on the pace lap: lap 1 starts when you next take the line.'
      or string.format('[PhoenixRM] You are racing: lap %d starts now.', lap))
    print(string.format('[PhoenixRM] %s took the line: %s', rec.name,
      race.pacing and 'on the pace lap' or ('back in on lap ' .. lap)))
    broadcastState()
    return
  end

  -- THE LINE IS CHECKPOINT 0 OF THE LAP STARTING, stamped above every early
  -- return (a qualifying out lap leaves a split; on the terminal crossing it is
  -- the flag itself).
  progress.record(rec, (rec.currentLap or 0) + 1, 0)

  -- THE FIRST LAP: qualifying's out lap is thrown away entirely (returned below,
  -- before the terminal check, so finalLap cannot stand a driver down on it). A
  -- RACE's first lap COUNTS but sets no TIME (a standing start is a different
  -- measurement), except in a one-lap race; behind the pace car there are two
  -- crossings, so the formation lap is always the untimed one. A driver put in
  -- (midEntry) starts lap 1 at speed: timed, unless it is the formation lap.
  local paced = paceLapArmed()
  local untimedFirstLap = false
  if not quali and (rec.currentLap or 0) <= 1 and (paced or not rec.midEntry)
      and ((race.totalLaps or 0) > 1 or paced) then
    rec.outLap = false
    untimedFirstLap = true
    -- A formation lap is a different fact: lap 1 of the race is starting.
    MP.SendChatMessage(rec.id, paced
      and '[PhoenixRM] Pace lap complete: you are racing. This is lap 1.'
      or  '[PhoenixRM] First lap done: it counts, but it set no lap time.')
  end
  if rec.outLap and quali then
    rec.outLap = false
    progress.clear(rec)
    rec.currentLap = rec.currentLap + 1
    broadcastState()
    -- Told to that driver alone, qualifying only.
    if isQualiSession() then
      MP.SendChatMessage(rec.id,
        '[PhoenixRM] Out lap complete: your next lap is TIMED.')
    end
    print(string.format('[PhoenixRM] %s completed their out lap (not timed)', rec.name))
    return
  end

  local lapTime = decodeNumber(rawData, 'lapTime')
  -- The launch is not a lap time; the crossing still counts.
  if untimedFirstLap then lapTime = nil end
  if race.lapTooQuick(rec, lapTime, measured) then lapTime, note.quick = nil, true end
  -- A CUT LAP (a checkpoint skipped on it) counts toward the distance, and its
  -- time sets nothing: no best, no fastest lap, no qualifying time, so no lap
  -- record. The client says so; a skip reported for this lap says so too.
  if race.lapWasCut(rec, rawData) then
    lapTime, note.cut = nil, true
    if quali then
      rec.qualiCutLaps = (rec.qualiCutLaps or 0) + 1
      MP.SendChatMessage(rec.id, '[PhoenixRM] Lap not timed: you skipped a checkpoint on it.')
    else
      rec.cutLaps = (rec.cutLaps or 0) + 1
    end
    print(string.format('[PhoenixRM] %s: lap %d was cut (time not counted)',
      rec.name, race.boardLap(rec)))
  end
  -- The broadcast feed's last lap: this crossing's time, or none (the launch, a
  -- cut lap), and the crossing, so a feed tells a new lap from the same time
  -- twice. (rec.lastLapOn is not the lastLap flag further down this function.)
  rec.lastLap = (lapTime and lapTime > 0 and lapTime < math.huge)
    and math.floor(lapTime * 1000 + 0.5) / 1000 or nil
  rec.lastLapOn = rec.currentLap
  if lapTime and lapTime > 0 then
    if not rec.raceBest or lapTime < rec.raceBest then
      rec.raceBest = lapTime
      -- The car it was set in, for the lap records.
      rec.bestCar = rec.carLabel
    end
    -- Fastest lap of the session, one comparison per lap.
    if not race.bestLapTime or lapTime < race.bestLapTime then
      race.bestLapTime = lapTime
      race.bestLapPid  = rec.id
      print(string.format('[PhoenixRM] FASTEST LAP: %s %.3fs', rec.name, lapTime))
    end
    -- Qualifying scores on the best lap.
    if quali and (not rec.qualiBest or lapTime < rec.qualiBest) then
      rec.qualiBest = lapTime
      print(string.format('[PhoenixRM] %s quali best: %.3fs (lap %d)',
        rec.name, lapTime, (rec.qualiLaps or 0) + 1))
    end
  end
  -- Before lockCaution, which can give this car the laps after this one.
  if race.lapsLap then race.lapsLap(rec, lapTime, measured, note) end

  local completed = rec.currentLap
  -- Did this crossing lead the lap? First to reach this lap number, which a
  -- lapped car coming past cannot claim. NOT THE FORMATION LAP: nobody leads a
  -- pace lap, and counting it gave the pole-sitter a lap led before racing.
  local ledThisLap = false
  if quali then
    rec.qualiLaps = (rec.qualiLaps or 0) + 1
  elseif not (paced and untimedFirstLap) and not lapFirsts[completed] then
    lapFirsts[completed] = pid
    rec.lapsLed = rec.lapsLed + 1
    ledThisLap = true
    -- A lap under caution counts toward the distance, counted off the LEADER's
    -- crossing, BEFORE the promotion below (the crossing that makes a caution
    -- official is not a lap under it).
    -- So is the lap restartWatch greened short of the line.
    if race.caution or race.restartLap == completed then
      if race.caution then race.cautionLaps = race.cautionLaps + 1 end
      race.cautionLapsTotal = race.cautionLapsTotal + 1
      print(string.format('[PhoenixRM] Caution lap %d (leader %s on lap %d)%s',
        race.cautionLaps, rec.name, race.boardLap(rec, completed), race.caution and '' or ', the restart lap'))
      -- Green until the call (freeze at the call): not a lap under it.
      if completed ~= race.cautionCalledOn then race.cautionLapNotCounted(completed) end
    end
    if race.restartLap and completed >= race.restartLap then race.restartLap = nil end
    -- The leader makes the caution official on this lap; everyone else locks as
    -- they complete the same lap.
    if race.cautionPending then
      race.cautionPending = false
      race.caution        = true
      race.cautionLap     = completed
      race.cautionSeq     = 0
      MP.SendChatMessage(-1, string.format(
        '[PhoenixRM] CAUTION IS OUT on lap %d: %s leads it. Positions lock as '
        .. 'you complete this lap. Hold station once you are past the line.%s',
        race.boardLap(rec, completed), displayName(rec), race.cautionSpeedLine()))
      print(string.format('[PhoenixRM] Caution official on lap %d, led by %s',
        race.boardLap(rec, completed), rec.name))
    end
  end
  -- This driver's caution place, once. Locking the last car closes the field
  -- and hands out laps (the free pass, laps back), possibly to THIS car: its
  -- crossing then counts on from the credited lap, and its client is told the
  -- lap it ends up on (race.creditCautionLaps).
  race.crossing = { rec = rec, laps = 0 }
  lockCaution(rec, completed)
  local credit = race.crossing
  race.crossing = nil
  if credit.laps > 0 then
    completed = completed + credit.laps
    MP.TriggerClientEvent(rec.id, 'RM_LapCredit', Util.JsonEncode({
      lap = completed + 1, laps = credit.laps, reason = credit.reason,
    }))
  end
  -- The restart the distance watch missed (no slotCount, or no telemetry near
  -- the line): the leader's crossing is the backstop. cautionLeader, not
  -- ledThisLap (a lapped car claims lap numbers the front has not reached). Not
  -- under red.
  if race.restartPending and race.flag ~= 'red' and rec == cautionLeader() then
    restartRace(string.format('%s took the line (distance watch did not fire)', rec.name))
  end
  -- Still under caution: the leader runs the next lap under it.
  if ledThisLap and race.caution then race.gwcStretch(completed + 1) end

  -- New lap: the old lap's telemetry must not rank this driver.
  progress.clear(rec, true)

  -- Is this crossing the driver's last? The lap target; a timed race's final lap
  -- NUMBER (everyone gets that whole lap); or, once finalLap is armed (qualifying's
  -- clock, a timed race's stuck-field valve), ANY crossing. A race won normally
  -- never arms finalLap: lapped cars race on to the distance and the finish
  -- countdown closes the race. The lap still COUNTS: its time can improve a
  -- position.
  local target = sessionLapTarget()
  local lastLap = (target and completed >= target) or race.finalLap
    or (race.lastLapNum ~= nil and completed >= race.lastLapNum)

  -- The leader's crossing after the clock ran out starts the final lap, decided
  -- after lastLap so they run the lap they just began.
  if not lastLap and ledThisLap and race.raceExpired and not race.lastLapNum
      and not race.flagOut then
    armRaceFinalLap(completed + 1)
  end

  if lastLap then
    local why
    if quali and race.finalLap and not (target and completed >= target) then
      why = 'Qualifying over: you took the flag on the final lap'
    elseif quali then
      why = 'Qualifying session complete: spectating until the flag'
    else
      why = 'You finished the race: spectating until the flag'
    end
    -- A finished car leaves the race (ghosted; back at the flag).
    retireDriver(rec, why, true)
    print(string.format('[PhoenixRM] %s completed %d lap(s) at %.3fs (led %d)%s',
      rec.name, completed, race.time, rec.lapsLed, race.finalLap and ' [final lap]' or ''))
    if quali and target and completed >= target then
      -- The allowance, not the crossing count it became.
      local used = race.qualiLapLimit
      MP.SendChatMessage(-1, string.format('[PhoenixRM] %s has used all %d qualifying lap%s.',
        displayName(rec), used, used == 1 and '' or 's'))
    elseif race.finalLap then
      MP.SendChatMessage(-1, string.format('[PhoenixRM] %s has taken the flag (%d still out).',
        displayName(rec), driversOnTrack()))
    end
    if not quali then race.noteFinisher(rec) end
    -- Everyone done (finished or dnf)? Close the session.
    if driversOnTrack() > 0 then
      broadcastState()
      return
    end
    -- ARM THE HOLD rather than close at once (idempotent: a bunched finish must
    -- not push it further away). Only the automatic ending is held; the phase
    -- stays 'racing' underneath, so ghosts and the flag stay up.
    local why = race.finalLap and 'every driver took the flag'
      or (quali and 'every driver used their lap allowance' or 'all drivers finished')
    -- Races only: nobody watches a qualifying finish.
    if quali then
      finishSession(why)
      return
    end
    if race.endsAt then
      broadcastState()
      return
    end
    if race.endDelay <= 0 then
      finishSession(why)
      return
    end
    race.endsAt    = race.time + race.endDelay
    race.endReason = why
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] %s: results in %d seconds.', why, race.endDelay))
    print('[PhoenixRM] Race decided (' .. why .. '), closing in '
      .. race.endDelay .. 's')
    broadcastState()
    return
  end
  rec.currentLap = completed + 1
  broadcastState()
end

-- ---------------------------------------------------------------------------
-- CHECKPOINT SKIPS: warnings, penalties and the lift-off
-- ---------------------------------------------------------------------------
-- The CLIENT sees a cut, because only it has the car: crossing a gate up to
-- CFG.checkpointSkipMaxGates ahead of the one it is due moves it on past that
-- gate and reports RM_CheckpointSkip. The SERVER rules on it: warnings first,
-- then the admin's penalty. The ruling lands on the driver's own row, which the
-- client reads for its HUD, as the blue flag and ucPassed do (no event of its
-- own: a client binds its server events once per game session). Everything
-- here hangs off `race`, for the locals ceiling.

-- A half-second setting: clamped, rounded to 0.5, and a whole number written as
-- one (config.json says 5, not 5.0).
function race.halfStep(v, lo, hi)
  if v ~= v then return lo end
  if v < lo then v = lo elseif v > hi then v = hi end
  v = math.floor(v * 2 + 0.5) / 2
  if v == math.floor(v) then v = math.floor(v) end
  return v
end

-- What `n` penalised skips cost, in words: '+5.0s', 'lift 3.0s', or both.
function race.skipCostText(n)
  n = n or 1
  local timePart = string.format('+%.1fs', n * race.checkpointSkipPenaltySeconds)
  local liftPart = n == 1 and string.format('lift %.1fs', race.checkpointSkipLiftSeconds)
    or string.format('lift %d x %.1fs', n, race.checkpointSkipLiftSeconds)
  if race.checkpointSkipPenaltyType == 'lift' then return liftPart end
  if race.checkpointSkipPenaltyType == 'liftAndTime' then return timePart .. ' and ' .. liftPart end
  return timePart
end

-- Was the lap this crossing completes cut? The client's flag on RM_Lap, or a
-- skip reported on the lap. Never with the rule off, so a lap is scored
-- exactly as it always was.
function race.lapWasCut(rec, rawData)
  if not race.enableCheckpointSkipPenalty then return false end
  if rec.cutOnLap ~= nil and rec.cutOnLap == rec.currentLap then return true end
  if type(rawData) ~= 'string' or rawData == '' then return false end
  local ok, data = pcall(Util.JsonDecode, rawData)
  return ok and type(data) == 'table' and (data.cut == true or data.cut == 1)
end

-- A LAP TIME COMES FROM THE DRIVER'S GAME, and the server's own clock, line to
-- line, is the one thing here to hold it to. Quicker than that by more than
-- lapTimeSlack is a time that was not driven: it sets nothing, and the lap still
-- counts, as a cut one does.
-- ONLY QUICKER, AND ONLY BY A LOT. The slack is lag at the line and a stutter on
-- the driver's PC, both of which shorten an honest lap against this clock. The
-- other way round proves nothing: a busy server's clock runs slow.
function race.lapTooQuick(rec, lapTime, measured)
  local slack = CFG.lapTimeSlack
  if slack <= 0 or not lapTime or lapTime <= 0 or lapTime >= measured - slack then return false end
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Lap not timed: your game sent %s, '
    .. 'but the server measured %s.', fmtLap(lapTime), fmtLap(measured)))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s sent a lap of %s; the server '
    .. 'measured %s. The lap counts, its time does not.',
    displayName(rec), fmtLap(lapTime), fmtLap(measured)))
  return true
end

-- An owed lift that can no longer be served becomes time: the serve window ran
-- out, or the car took the flag. Returns the seconds added.
function race.convertLift(rec, why)
  local n = rec.liftOwed or 0
  if n <= 0 then return 0 end
  -- Under 'black' it is a black flag where a stall can serve one. At the flag
  -- there is no stop left to make, so it is time.
  if why ~= 'at the flag' and race.liftBlackInForce()
     and race.raiseBlack(rec, race.blackFlagSeconds, 'Lift not served') then
    rec.liftsToBlack = (rec.liftsToBlack or 0) + n
    rec.liftOwed, rec.liftDeadline, rec.liftWindowLeft, rec.liftFrom = 0, nil, nil, nil
    return 0
  end
  local add = n * race.checkpointSkipPenaltySeconds
  rec.penaltySeconds = (rec.penaltySeconds or 0) + add
  rec.cutPen = (rec.cutPen or 0) + add
  rec.liftsConverted = (rec.liftsConverted or 0) + n
  rec.liftOwed, rec.liftDeadline, rec.liftWindowLeft, rec.liftFrom = 0, nil, nil, nil
  race.owePitTime(rec)
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Lift not served: +%.1fs penalty%s', add,
    onTrack(rec) and race.pitServeHint() or ''))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s lift converted to +%.1fs (%s)',
    displayName(rec), add, why or 'not served'))
  return add
end

-- ---------------------------------------------------------------------------
-- SERVING PENALTY SECONDS IN THE PITS (checkpointSkipPitServe)
-- ---------------------------------------------------------------------------
-- The stop is the client's, like every pit stop: RM_PitStop starts it and
-- RM_PenaltyServed ends it, and the server times the two on its own clock.

-- Stalls on the loaded layout. 0 with no layout loaded through this server.
function race.pitStalls()
  local l = race.layout
  return (l and type(l.pits) == 'table') and #l.pits or 0
end

-- ---------------------------------------------------------------------------
-- STARTING FROM THE PIT STALLS (race.qualiFromPits / race.raceFromPits)
-- ---------------------------------------------------------------------------
-- Stall n is Pn. The field opens with an out lap (outLapOwed) that arms the
-- pit start's first checkpoint for EVERY car, so no car may stand past that
-- checkpoint: it would never cross it on the way out, and its out lap would be
-- a lap longer than the rest of the field's.

-- The checkpoint a pit start arms first: the layout's pitFirstCheckpoint, or
-- CP 1. A sprint has no out lap and always arms CP 1.
function race.pitFirstGate()
  local l = race.layout
  local n = (l and type(l.checkpoints) == 'table') and #l.checkpoints or 0
  local k = math.floor(tonumber(l and l.pitFirstCheckpoint) or 1)
  if race.pointToPoint or k < 1 or k > n then return 1 end
  return k
end

-- Does the straight line from stall a to stall b pass through gate g? The
-- client's rectCrossesGate on the server's copy of the layout: the gate's
-- plane, its width across, its height above and depth below. Either direction.
local function lineCrossesGate(g, a, b, l)
  local fx, fy = tonumber(g.hx) or 0, tonumber(g.hy) or 1
  local da = (a.x - g.x) * fx + (a.y - g.y) * fy
  local db = (b.x - g.x) * fx + (b.y - g.y) * fy
  if not ((da < 0 and db >= 0) or (da > 0 and db <= 0)) then return false end
  local t  = da / (da - db)
  local ix = a.x + (b.x - a.x) * t
  local iy = a.y + (b.y - a.y) * t
  local iz = (a.z or 0) + ((b.z or 0) - (a.z or 0)) * t
  local w = tonumber(g.width) or tonumber(l.width) or 20
  if math.abs((ix - g.x) * fy - (iy - g.y) * fx) > w * 0.5 then return false end
  -- A legacy gate with a height and no depth meant the full span, centered.
  local h, d
  if g.depth == nil and g.height ~= nil then
    h = (tonumber(g.height) or 0) * 0.5
    d = h
  else
    h = tonumber(g.height) or tonumber(l.height) or 8
    d = tonumber(g.depth) or tonumber(l.depth) or 2
  end
  local dz = iz - (g.z or 0)
  return dz <= h and dz >= -d
end

-- The first pair of neighbouring stalls in use (1-2, 2-3, ... up to `count`)
-- that a gate of the pit start's first checkpoint runs between, as
-- (checkpoint, stall), or nil. Main gate and branch gates alike. `from` (1
-- unless given) is the first stall in use: with assigned stalls the cars may
-- stand anywhere from `from` to `count`, and the lane is followed through
-- every stall between, used or not.
function race.pitStartSplit(count, from)
  local l = race.layout
  if not l or type(l.pits) ~= 'table' or type(l.checkpoints) ~= 'table' then return nil end
  local k = race.pitFirstGate()
  local gates = { l.checkpoints[k] }
  for _, g in ipairs(race.branches or {}) do
    if g.slot == k then gates[#gates + 1] = g end
  end
  local n = math.min(count, #l.pits)
  for i = math.max(from or 1, 1), n - 1 do
    local a, b = l.pits[i], l.pits[i + 1]
    if a and b and a.x and b.x then
      for _, g in ipairs(gates) do
        if g.x and lineCrossesGate(g, a, b, l) then return k, i end
      end
    end
  end
  return nil
end

-- A driver's assigned pit stall (teams.lua: their own, else their team's), or
-- nil when they have none or it is past the loaded layout's stalls.
function race.stallOf(rec)
  if not rec then return nil end
  if race.teamOf then race.teamOf(rec) end
  local n = rec.pitStall
  if type(n) ~= 'number' or n < 1 or n > race.pitStalls() then return nil end
  return n
end

-- Which pit start order is in force for the session forming now.
function race.pitOrderNow()
  if race.sessionKind == 'quali' then return race.qualiPitOrder end
  return race.racePitOrder
end

-- The stall each car of `ordered` (grid order) starts in, as a list beside
-- it, or nil when there are not enough stalls. 'grid': stall n is Pn.
-- 'assigned': each car in its own stall, taken in grid order, so of two
-- teammates sharing one the car ahead on the grid gets it; a car with none,
-- or whose stall is taken, gets the first stall left free.
function race.pitStartPlan(ordered)
  local stalls = race.pitStalls()
  if #ordered > stalls then return nil end
  local plan, used = {}, {}
  if race.pitOrderNow() ~= 'assigned' then
    for i = 1, #ordered do plan[i] = i end
    return plan
  end
  for i, rec in ipairs(ordered) do
    local own = race.stallOf(rec)
    if own and not used[own] then plan[i], used[own] = own, true end
  end
  local free = 1
  for i = 1, #ordered do
    if not plan[i] then
      while used[free] do free = free + 1 end
      plan[i], used[free] = free, true
    end
  end
  return plan
end

-- A stall for one car joining a field already in the stalls: its own if no
-- car stands in it, else the first free one. nil when every stall is taken.
-- Only with assigned stalls: in grid order the next stall is the next slot.
function race.lateStall(rec)
  if race.gridKind ~= 'pits' or race.pitOrderNow() ~= 'assigned' then return nil end
  local used = {}
  for _, r in pairs(players) do
    if r ~= rec and r.startStall and (r.status == 'gridded' or r.status == 'called') then
      used[r.startStall] = true
    end
  end
  local own = race.stallOf(rec)
  if own and not used[own] then return own end
  for i = 1, race.pitStalls() do
    if not used[i] then return i end
  end
  return nil
end

-- Can a field of `count` start from the stalls? nil if so, else the reason,
-- worded for chat. `plan` (race.pitStartPlan) says which stalls are in use;
-- without one, stalls 1 to `count`.
function race.pitGridProblem(count, plan)
  if race.dragStrip then return 'a drag strip starts from its lanes' end
  if not race.layout then return 'no layout is loaded from this server' end
  local stalls = race.pitStalls()
  if stalls == 0 then return 'this layout has no pit stalls' end
  if stalls < count then
    return string.format('%d drivers, %d pit stalls', count, stalls)
  end
  local lo, hi = 1, count
  if plan and #plan > 0 then
    lo, hi = math.huge, 0
    for _, n in ipairs(plan) do
      if n < lo then lo = n end
      if n > hi then hi = n end
    end
  end
  local k, i = race.pitStartSplit(hi, lo)
  if k then
    return string.format('CP %d runs between pit stalls %d and %d, so cars '
      .. 'would start on both sides of it. Move that gate or set the pit '
      .. "start's first checkpoint", k, i, i + 1)
  end
  return nil
end

-- The rule in force. 'required' needs stalls on a loaded layout: without them
-- it would disqualify cars that had nowhere to stop, so it runs as 'optional'.
function race.pitServeMode()
  if not race.enableCheckpointSkipPenalty then return 'off' end
  local m = race.checkpointSkipPitServe
  if m == 'required' and race.pitStalls() == 0 then return 'optional' end
  return m == 'optional' and 'optional' or (m == 'required' and 'required' or 'off')
end

-- How a time penalty's line ends while serving is on.
function race.pitServeHint()
  local m = race.pitServeMode()
  if m == 'required' then
    local n = race.checkpointSkipPitLaps
    return string.format(' - serve it in the pits within %d lap%s', n, n == 1 and '' or 's')
  end
  return m == 'optional' and ' - serve it in the pits to clear it' or ''
end

-- Penalty seconds were added to a car still racing: under 'required' the
-- window starts again, as a new lift restarts its own.
function race.owePitTime(rec)
  if race.pitServeMode() ~= 'required' or not onTrack(rec) or rec.pitMissed then return end
  if (rec.penaltySeconds or 0) <= 0 then return end
  rec.pitServeBy = (rec.currentLap or 0) + race.checkpointSkipPitLaps
end

-- The window closed with seconds still owed. The car races on and is ruled
-- out at the flag (race.pitRuling), as a missed joker is.
function race.missPit(rec)
  rec.pitServeBy, rec.pitMissed = nil, true
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Penalty not served in the pits '
    .. 'within %d lap%s: disqualified at the flag', race.checkpointSkipPitLaps,
    race.checkpointSkipPitLaps == 1 and '' or 's'))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s did not serve %.1fs in '
    .. 'the pits in time: disqualified at the flag', displayName(rec), rec.penaltySeconds or 0))
end

-- ---------------------------------------------------------------------------
-- THE RESET PENALTY (race.resetPenalty)
-- ---------------------------------------------------------------------------
-- A reset is a repair and a refuel for nothing, wherever the car stood. In a
-- race with this rule on, one under green costs resetPenaltySeconds on the
-- race time, served in a pit stall as the rule says (by default within a lap,
-- or disqualified at the flag): the stop it would have needed for the repair,
-- and then some. Under a caution it costs the TAIL OF ITS OWN LAP instead,
-- which is what the seconds would be worth with the field bunched up.
--
-- The seconds join penaltySeconds, so the board, the classification, the
-- results and Discord all count them as they count every other. resetOwed is
-- the part still to serve UNDER THIS RULE, with its own window
-- (resetServeBy): serving a track cut's seconds is the checkpoint-skip rule's
-- business, and turning a reset rule on must not start disqualifying cuts.
-- A stop serves resetOwed, or every second owed where the cut rule serves too.

-- The serving in force: 'required' needs a stall to stop in, so without one
-- it runs as 'optional', as the cut rule does. 'off' with no seconds to serve.
function race.resetServeMode()
  if not race.resetPenalty or (race.resetPenaltySeconds or 0) <= 0 then return 'off' end
  local m = race.resetPenaltyServe
  if m == 'required' then return race.pitStalls() > 0 and 'required' or 'optional' end
  return m == 'optional' and 'optional' or 'off'
end

-- How a reset penalty's line ends: where the seconds can go.
function race.resetServeHint()
  local m = race.resetServeMode()
  if m == 'required' then
    local n = race.resetPenaltyLaps
    return string.format(' - serve it in the pits within %d lap%s', n, n == 1 and '' or 's')
  end
  return m == 'optional' and ' - serve it in the pits to clear it' or ''
end

-- The rule in one line, for the results header and the console.
function race.resetPenaltyText()
  local parts = {}
  local sec = race.resetPenaltySeconds or 0
  if sec <= 0 then
    parts[1] = 'no time'
  else
    local m = race.resetServeMode()
    parts[1] = string.format('+%.1fs', sec) .. (m == 'required'
      and string.format(', served in the pits within %d lap%s or disqualified',
        race.resetPenaltyLaps, race.resetPenaltyLaps == 1 and '' or 's')
      or m == 'optional' and ', could be served in the pits' or '')
  end
  if race.resetPenaltyTail then
    parts[#parts + 1] = string.format('under caution the tail of their lap (and resets %ds '
      .. 'before the call)', race.resetTailBefore or 0)
  end
  return table.concat(parts, '; ')
end

-- Penalty seconds a stop beginning now may serve: every second owed while the
-- cut rule serves them, else only the reset rule's.
function race.pitServable(rec)
  local pen = rec.penaltySeconds or 0
  if pen <= 0 or rec.pitMissed then return 0 end
  if race.pitServeMode() ~= 'off' then return pen end
  return math.min(pen, rec.resetOwed or 0)
end

-- resetOwed never exceeds the seconds on the time: race control taking time
-- off, or a stop serving it, takes it off this first.
function race.trimResetOwed(rec, served)
  local owed = (rec.resetOwed or 0) - (served or 0)
  owed = math.min(owed, rec.penaltySeconds or 0)
  if owed < 0.05 then owed = 0 end
  rec.resetOwed = owed
  if owed == 0 then rec.resetServeBy = nil end
end

-- A reset reported by a client inside its allowance (RM_onVehicleReset). In a
-- race under way, by a car racing: not on the grid, on the pace lap, or on
-- the way to the line after being put in.
function race.resetPenaltyFor(rec)
  if not race.resetPenalty or race.sessionKind ~= 'race' or race.phase ~= 'racing' then return end
  if rec.status ~= 'racing' or race.pacing or rec.joinOut then return end
  if race.resetPenaltyTail and (race.caution or race.cautionPending) then
    race.resetToTail(rec)
    return
  end
  race.resetTimePenalty(rec)
end

-- The seconds, and the window to serve them in. `why` is said when this is not
-- the reset itself (a car not at the tail when the green fell).
function race.resetTimePenalty(rec, why)
  local add = race.resetPenaltySeconds or 0
  local tail = why and (' (' .. why .. ')') or ''
  rec.penaltySeconds = (rec.penaltySeconds or 0) + add
  rec.resetPen = (rec.resetPen or 0) + add
  local mode = race.resetServeMode()    -- 'off' with no seconds set
  local owed = 0
  if mode ~= 'off' then
    owed = add
    rec.resetOwed = (rec.resetOwed or 0) + add
    -- Each penalty starts the window again from its own lap, as a cut's does.
    if mode == 'required' and not rec.pitMissed then
      rec.resetServeBy = (rec.currentLap or 0) + race.resetPenaltyLaps
    end
  end
  -- What a caution called in the next few seconds takes back: the crash it
  -- was called for (race.resetCautionCalled). With no seconds set too: those
  -- cars still go to the tail. Not one with a `why`: that is already a
  -- caution's own ruling.
  if not why then
    local keep = {}
    for _, r in ipairs(rec.resetRecent or {}) do
      if race.time - r.at <= (race.resetTailBefore or 0) then keep[#keep + 1] = r end
    end
    keep[#keep + 1] = { at = race.time, sec = add, owed = owed }
    rec.resetRecent = keep
  end
  if add <= 0 then
    race.stewardNote(rec, 'reset: no time set' .. tail)
    return
  end
  race.tellDriver(rec, string.format('RESET PENALTY: +%.1fs%s%s', add, tail, race.resetServeHint()))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s reset: +%.1fs%s',
    displayName(rec), add, tail))
  race.stewardNote(rec, string.format('reset: +%.1fs%s', add, tail))
end

-- A stop window closed with the reset's seconds still owed: disqualified at
-- the flag (race.pitRuling), as for a cut's.
function race.missResetPit(rec)
  rec.resetServeBy, rec.pitMissed = nil, true
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Reset penalty not served in the pits '
    .. 'within %d lap%s: disqualified at the flag', race.resetPenaltyLaps,
    race.resetPenaltyLaps == 1 and '' or 's'))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s did not serve a reset '
    .. 'penalty (%.1fs) in the pits in time: disqualified at the flag', displayName(rec),
    rec.resetOwed or 0))
  race.stewardNote(rec, 'reset penalty not served in the pits')
end

-- The reset window, from RM_Tick: laps on the server's count, so nothing to
-- pause. Not while a stop serving it is held (a stop that never reported back
-- stops counting as held after 15 s).
function race.resetTick()
  if race.sessionKind ~= 'race' then return end
  local changed = false
  for _, rec in pairs(players) do
    if rec.resetServeBy and onTrack(rec) and (rec.currentLap or 0) > rec.resetServeBy then
      local held = rec.pitStopAt and race.time - rec.pitStopAt < (rec.pitServing or 0) + 15
      if not held then
        if (rec.resetOwed or 0) > 0 and not rec.pitMissed then
          race.missResetPit(rec)
        else
          rec.resetServeBy = nil
        end
        changed = true
      end
    end
  end
  if changed then broadcastState() end
end

-- RESET UNDER CAUTION: the tail of its own lap. Placed at once where its
-- caution place is set; otherwise when it is (racing back to the line, or in
-- the pits: lockCaution and race.pitRejoinSlot call race.sendToTail).
function race.resetToTail(rec)
  if race.caution and rec.cautionPos and not rec.pitRejoin then
    race.sendToTail(rec)
    return
  end
  if rec.resetTailDue then return end
  rec.resetTailDue = true
  race.tellDriver(rec, rec.pitRejoin
    and 'RESET UNDER CAUTION: you restart at the tail of your lap, from where you rejoin'
    or  'RESET UNDER CAUTION: you restart at the tail of your lap, once your place locks at the line')
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s reset under caution: '
    .. 'to the tail of their lap.', displayName(rec)))
  race.stewardNote(rec, 'reset under caution: to the tail')
end

-- To the back of its lap on the frozen board (cautionSeq only grows, so the
-- next stamp is the last place of its lap group), and out of the pass watch
-- both ways until it is there on the road (race.checkTail). Every car that
-- resets goes back in the order it reset. Race control can still place it
-- (race.moveCautionPlace), which settles it.
function race.sendToTail(rec)
  local said = rec.resetTailDue
  rec.resetTailDue = nil
  race.cautionSeq = race.cautionSeq + 1
  rec.cautionPos  = race.cautionSeq
  -- Sent to the tail for this caution: a car locking after it still goes
  -- ahead of it (race.keepTailBehind).
  rec.cautionTail = true
  -- A car owed laps is dropping to the tail already, and race.checkTail is
  -- watching it for that.
  if not rec.lapsOwed then
    rec.resetTail = true
    rec.tailSeen, rec.tailBehind = nil, nil
  end
  rec.ucSeen, rec.ucPass, rec.ucPassed = nil, nil, nil
  for _, other in pairs(players) do
    if other.ucSeen then other.ucSeen[rec.id] = nil end
  end
  -- Passes on it and by it are moot: it restarts behind all of them.
  for _, p in ipairs(race.cautionPasses) do
    if not p.restored and (p.passedId == rec.id or p.passerId == rec.id) then
      p.restored, p.resetTail = true, true
      local passer = players[p.passerId]
      if passer and passer.ucPass then passer.ucPass[p.passedId] = nil end
      if p.passedId == rec.id and passer then
        MP.SendChatMessage(passer.id, string.format('[PhoenixRM] No need to give the place '
          .. 'back to %s: they reset and restart at the tail.', displayName(rec)))
      end
    end
  end
  if said then
    MP.SendChatMessage(rec.id, '[PhoenixRM] RESET UNDER CAUTION: you are at the back of '
      .. 'your lap on the board. Drop back behind the last car of your lap and hold it '
      .. 'until the green.')
    return
  end
  race.tellDriver(rec, 'RESET UNDER CAUTION: you restart at the tail of your lap')
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s reset under caution: '
    .. 'to the tail of their lap.', displayName(rec)))
  race.stewardNote(rec, 'reset under caution: to the tail')
end

-- RACING BACK TO THE LINE, cars lock one by one and each takes the next
-- stamp, which would put it behind a car already sent to the tail. So after
-- each lock the cars sent there take new stamps behind it, in their order.
function race.keepTailBehind()
  local tail = {}
  for _, other in pairs(players) do
    if other.cautionTail and other.cautionPos then tail[#tail + 1] = other end
  end
  if #tail == 0 then return end
  table.sort(tail, function (a, b) return a.cautionPos < b.cautionPos end)
  for _, other in ipairs(tail) do
    race.cautionSeq = race.cautionSeq + 1
    other.cautionPos = race.cautionSeq
  end
end

-- There: the tail of its lap on the road. Watched for passes from here.
function race.resetAtTail(rec)
  rec.resetTail, rec.tailSeen, rec.tailBehind = nil, nil, nil
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] IN POSITION: you restart P%d at the '
    .. 'tail of your lap. Hold it until the green.', rec.position or 0))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s is at the tail after '
    .. 'their reset.', displayName(rec)))
end

-- Not there when the green fell: the reset costs the time instead, as it
-- would have under green.
function race.resetTailMissed(rec)
  rec.resetTail, rec.tailSeen, rec.tailBehind = nil, nil, nil
  MP.SendChatMessage(rec.id, '[PhoenixRM] GREEN FLAG: you were not at the tail of your lap '
    .. 'after your reset under caution, so the reset penalty applies instead.')
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s was not at the tail at '
    .. 'the green after a reset under caution.', displayName(rec)))
  race.resetTimePenalty(rec, 'not at the tail at the green')
end

-- A CAUTION WAS JUST CALLED. Cautions are called by hand, a few seconds after
-- the crash, and the cars in it have usually reset by then: under green, so
-- each was given the seconds. The tail is the caution's ruling for a reset,
-- so those penalties are taken back and every car that reset in the
-- resetTailBefore seconds before the call goes to the tail with the rest.
function race.resetCautionCalled()
  if not race.resetPenalty or not race.resetPenaltyTail then return end
  local window = race.resetTailBefore or 0
  -- In the order they reset, which is the order they go to the back.
  local crash = {}
  for _, rec in pairs(players) do
    local back, owed, first = 0, 0, nil    -- first: nil with no reset to rule on
    for _, r in ipairs(rec.resetRecent or {}) do
      if race.time - r.at <= window then
        back, owed, first = back + r.sec, owed + r.owed, first or r.at
      end
    end
    rec.resetRecent = nil
    -- Already served, or taken off by race control: not there to give back, and
    -- taking it anyway would come off another penalty.
    local still = math.min(owed, rec.resetOwed or 0)
    back = back - (owed - still)
    if first and onTrack(rec) then
      crash[#crash + 1] = { rec = rec, back = back, owed = still, at = first }
    end
  end
  table.sort(crash, function (a, b) return a.at < b.at end)
  for _, c in ipairs(crash) do
    local rec, back = c.rec, c.back
    if back > 0 then
      rec.penaltySeconds = math.max(0, (rec.penaltySeconds or 0) - back)
      if rec.penaltySeconds < 0.05 then rec.penaltySeconds = 0 end
      rec.resetPen = math.max(0, (rec.resetPen or 0) - back)
      race.trimResetOwed(rec, c.owed)
      race.tellRaceControl(string.format('[PhoenixRM] Race control: %s reset just before the '
        .. 'caution: %.1fs taken back, to the tail instead.', displayName(rec), back))
      race.stewardNote(rec, string.format('reset before the caution: %.1fs taken back', back))
      MP.SendChatMessage(rec.id, string.format('[PhoenixRM] CAUTION: your reset penalty '
        .. '(%.1fs) is taken back. You restart at the tail of your lap instead.', back))
    end
    race.resetToTail(rec)
  end
  if #crash > 0 then broadcastState() end
end

-- A CAUTION WITHDRAWN before it went official (RM_onSetFlag): nobody restarts
-- at a tail, so a reset waiting to go there costs the seconds after all. Left
-- due, the next caution would send the car back for a reset it had forgotten.
function race.resetCautionWithdrawn()
  for _, rec in pairs(players) do
    if rec.resetTailDue then
      rec.resetTailDue = nil
      if onTrack(rec) then race.resetTimePenalty(rec, 'caution withdrawn') end
    end
  end
end

-- ---------------------------------------------------------------------------
-- MANDATORY PIT STOPS (race.pitStopsRequired)
-- ---------------------------------------------------------------------------
-- A race may require N stops, at most one counted per lap: two stalls on one
-- visit is one stop. A finisher short of N is disqualified at the flag, or
-- given pitStopPenaltySeconds per missing stop, as the admin chose. Like
-- Required serving, it needs stalls: with none it does not run, so nobody is
-- ruled out for having nowhere to stop.

-- The number a race starting now would require: 0 for qualifying, a drag
-- strip, or a layout with no stalls.
function race.pitStopsRequiredNow()
  if race.sessionKind ~= 'race' or race.dragStrip then return 0 end
  if race.pitStalls() == 0 then return 0 end
  return race.pitStopsRequired or 0
end

-- The number in force: the race's own once it has started, else the preview.
function race.pitStopsActive()
  if sessionUnderWay() or race.phase == 'finished' then
    return race.pitStopRun.required or 0
  end
  return race.pitStopsRequiredNow()
end

-- "2 pit stops required, one per lap: missing one disqualifies at the flag"
function race.pitStopRuleText()
  local r = race.pitStopRun
  return string.format('%d pit stop%s required, one per lap: %s', r.required,
    r.required == 1 and '' or 's',
    r.missed == 'time' and string.format('each one missed adds %.1fs', r.seconds)
      or 'missing one disqualifies at the flag')
end

-- A stop began (RM_onPitStop). It counts if the rule is running and this car
-- has not already had one counted on this lap.
function race.countRequiredStop(rec)
  local need = race.pitStopRun.required or 0
  if race.sessionKind ~= 'race' or need <= 0 then return end
  local lap = rec.currentLap or 0
  if rec.pitLastLap == lap then
    MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Same lap as your last stop: '
      .. 'not counted (%d of %d required stops made)', rec.pitCounted or 0, need))
    return
  end
  rec.pitLastLap = lap
  rec.pitCounted = (rec.pitCounted or 0) + 1
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Pit stop %d of %d done%s',
    rec.pitCounted, need, rec.pitCounted >= need and ': all required stops made' or ''))
end

-- Every time penalty on a car, as ONE figure: checkpoint skips and missed
-- mandatory stops add up. The classification adds them (progress.flagTime);
-- this is how the results file says it (discord.lua the same). '' with none, else
-- "(+5.0s pen)", "(+30.0s pit)", or "(+35.0s pen incl. 30.0s pit)".
function race.penaltyNote(rec)
  local pen, pit = rec.penaltySeconds or 0, rec.pitStopPenalty or 0
  if pen > 0 and pit > 0 then
    return string.format('(+%.1fs pen incl. %.1fs pit)', pen + pit, pit)
  end
  if pen > 0 then return string.format('(+%.1fs pen)', pen) end
  if pit > 0 then return string.format('(+%.1fs pit)', pit) end
  return ''
end

-- A car took the flag (retireDriver). Short of the stops: time on now, before
-- its place is worked out, or marked for race.pitStopRuling. On top of any
-- checkpoint penalty already on the car, never instead of it.
function race.pitStopsAtFlag(rec)
  local r = race.pitStopRun
  local need = r.required or 0
  if need <= 0 then return end
  local missing = need - (rec.pitCounted or 0)
  if missing <= 0 then return end
  local what = string.format('%d required pit stop%s not made', missing, missing == 1 and '' or 's')
  if r.missed == 'time' then
    rec.pitStopPenalty = missing * r.seconds
    -- With other time penalties on the car too (checkpoint skips, a black
    -- flag converted at the flag), the driver hears the total.
    local pen = rec.penaltySeconds or 0
    local all = pen > 0 and string.format(' (%.1fs of time penalties in all)',
      pen + rec.pitStopPenalty) or ''
    MP.SendChatMessage(rec.id, string.format('[PhoenixRM] %s: +%.1fs on your race time%s',
      what, rec.pitStopPenalty, all))
    race.tellRaceControl(string.format('[PhoenixRM] Race control: %s finished with %s: +%.1fs%s',
      displayName(rec), what, rec.pitStopPenalty, all))
  else
    rec.pitStopsShort = true
    MP.SendChatMessage(rec.id, '[PhoenixRM] ' .. what .. ': disqualified at the flag')
    race.tellRaceControl(string.format('[PhoenixRM] Race control: %s finished with %s: '
      .. 'disqualified', displayName(rec), what))
  end
end

-- finishSession, beside race.pitRuling. Returns how many were ruled out.
function race.pitStopRuling()
  local n = 0
  for _, rec in pairs(players) do
    if rec.status == 'finished' and rec.pitStopsShort then
      rec.status = 'dsq'
      rec.outReason = 'Disqualified - Pit Stop Not Made'
      n = n + 1
      print(string.format('[PhoenixRM] Pit stop ruling: %s %s (%d of %d)', rec.name,
        rec.outReason, rec.pitCounted or 0, race.pitStopRun.required or 0))
    end
  end
  return n
end

-- finishSession, after the joker ruling. Returns how many were ruled out.
function race.pitRuling()
  local n = 0
  for _, rec in pairs(players) do
    if rec.status == 'finished' and rec.pitMissed then
      rec.status = 'dsq'
      rec.outReason = 'Disqualified - Penalty Not Served'
      n = n + 1
      print(string.format('[PhoenixRM] Pit ruling: %s %s (%.1fs owed)', rec.name,
        rec.outReason, rec.penaltySeconds or 0))
    end
  end
  return n
end

-- A stop began: what it may serve is what is owed NOW. Anything added while
-- the car is held waits for the next stop.
function race.pitStopBegan(rec)
  rec.pitStopAt, rec.pitServing = nil, nil
  -- A black flag out is served by this stop whatever the pit rule. One raised
  -- while the car is held waits for the next.
  rec.blackStopAt, rec.blackServing, rec.blackStopCount = nil, nil, nil
  if race.sessionKind == 'race' and rec.blackFlag ~= nil then
    rec.blackStopAt, rec.blackServing = race.time, rec.blackFlag
    rec.blackStopCount = rec.blackFlags or 0
  end
  -- The cut rule's seconds, or the reset rule's (race.pitServable).
  if race.sessionKind ~= 'race' then return end
  local owed = race.pitServable(rec)
  if owed <= 0 then return end
  rec.pitStopAt, rec.pitServing = race.time, owed
end

-- The client held the stop for the seconds it owed. Not watchable, but it
-- cannot have been served sooner than that after the stop began.
-- `black`: the stop held a black flag's seconds too (race.serveBlack).
function RM_onPenaltyServed(pid, rawData)
  if not sessionRunning() or race.sessionKind ~= 'race' then return end
  local rec = players[pidKey(pid) or -1]
  if not onTrack(rec) then return end
  local claimed = decodeNumber(rawData, 'seconds')
  local black = false
  if rec.blackStopAt and type(rawData) == 'string' and rawData ~= '' then
    local ok, data = pcall(Util.JsonDecode, rawData)
    black = ok and type(data) == 'table' and (data.black == true or data.black == 1)
  end
  local served = race.servePitSeconds(rec, claimed)
  local blackServed = black and race.serveBlack(rec, served or 0)
  if served or blackServed then broadcastState() end
end

-- The penalty seconds half of a stop. The seconds served, or nil.
function race.servePitSeconds(rec, claimed)
  if not rec.pitStopAt then return nil end
  local from, owed = rec.pitStopAt, rec.pitServing or 0
  rec.pitStopAt, rec.pitServing = nil, nil
  if not claimed or claimed ~= claimed or claimed <= 0 then return nil end
  local served = math.min(claimed, owed, rec.penaltySeconds or 0)
  if served <= 0 then return nil end
  if race.time - from < served - 0.5 then
    print(string.format('[PhoenixRM] %s: %.1fs served %.1fs after the stop began: ignored',
      rec.name, served, race.time - from))
    return nil
  end
  rec.penaltySeconds = (rec.penaltySeconds or 0) - served
  if rec.penaltySeconds < 0.05 then rec.penaltySeconds = 0 end
  rec.penaltyServed = (rec.penaltyServed or 0) + served
  if rec.penaltySeconds == 0 then rec.pitServeBy = nil end
  -- A reset's seconds are served first: they are the ones on a window of a lap.
  race.trimResetOwed(rec, served)
  local left = rec.penaltySeconds > 0
    and string.format(' (%.1fs still owed)', rec.penaltySeconds) or ''
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Penalty served: %.1fs%s', served, left))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s served %.1fs in the pits%s',
    displayName(rec), served, left))
  return served
end

-- THE SERVE WINDOW, from RM_Tick. It runs on GREEN-FLAG RUNNING only: under a
-- caution, a caution called, a red or the pace lap it pauses, which is the
-- deadline moving with the clock (as greenAt does under red). Expired, the lift
-- becomes time. `liftWindowLeft` is the board's countdown.
function race.skipTick(dt, paused)
  if not race.enableCheckpointSkipPenalty or isQualiSession() then return end
  local changed = false
  for _, rec in pairs(players) do
    if rec.liftDeadline and onTrack(rec) then
      if paused then
        rec.liftDeadline = rec.liftDeadline + dt
      elseif race.time >= rec.liftDeadline then
        race.convertLift(rec, 'the serve window ran out')
        changed = true
      end
      if rec.liftDeadline then
        rec.liftWindowLeft = math.floor(math.max(rec.liftDeadline - race.time, 0) * 10 + 0.5) / 10
      end
    end
    -- A pit window is laps, on the server's own count: past its last lap with
    -- seconds still owed, it is missed. Not while a stop serving it is held; a
    -- stop that never reported back stops counting as held after 15 s.
    local held = rec.pitStopAt and race.time - rec.pitStopAt < (rec.pitServing or 0) + 15
    if rec.pitServeBy and onTrack(rec) and not held
       and (rec.currentLap or 0) > rec.pitServeBy then
      if (rec.penaltySeconds or 0) > 0 then race.missPit(rec) else rec.pitServeBy = nil end
      changed = true
    end
  end
  if changed then broadcastState() end
end

-- A client crossed a gate ahead of the one it was due. Ruled on once per
-- (lap, gate), on the server's own lap count, and only in a running race.
function RM_onCheckpointSkip(pid, rawData)
  if not race.enableCheckpointSkipPenalty or not sessionRunning() then return end
  local rec = players[pidKey(pid) or -1]
  if not onTrack(rec) or rec.joinOut then return end
  if type(rawData) ~= 'string' or rawData == '' then return end
  local ok, data = pcall(Util.JsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local lap, to, skipped = tonumber(data.lap), tonumber(data.to), tonumber(data.skipped)
  if not (lap and to and skipped) then return end
  lap, to, skipped = math.floor(lap), math.floor(to), math.floor(skipped)
  -- Another lap than the server's is a stale report (as RM_onProgress).
  if lap ~= rec.currentLap then return end
  if skipped < 1 or skipped > CFG.checkpointSkipMaxGates then return end
  if to <= skipped or (race.slotCount > 0 and to > race.slotCount) then return end
  -- One crossing, one ruling: a report sent twice costs once.
  local key = string.format('%d:%d', lap, to)
  rec.skipSeen = rec.skipSeen or {}
  if rec.skipSeen[key] then return end
  rec.skipSeen[key] = true
  rec.cutOnLap = lap

  local first, last = to - skipped, to - 1
  local cps = first == last and ('CP ' .. first) or ('CPs ' .. first .. '-' .. last)
  local racingLap = race.boardLap(nil, lap)
  local name = displayName(rec)
  -- Qualifying throws the lap time away (RM_onLap) and nothing else; nobody is
  -- scored on a formation lap.
  if isQualiSession() or race.pacing then
    print(string.format('[PhoenixRM] %s skipped %s on lap %d: lap not timed, no penalty (%s)',
      rec.name, cps, racingLap, isQualiSession() and 'qualifying' or 'pace lap'))
    return
  end

  local remaining = math.max(0, race.checkpointSkipWarningsAllowed - (rec.checkpointWarningsUsed or 0))
  local warn      = math.min(skipped, remaining)
  local penalised = skipped - warn
  rec.checkpointWarningsUsed = (rec.checkpointWarningsUsed or 0) + warn
  rec.checkpointSkips        = (rec.checkpointSkips or 0) + skipped
  local kind = race.checkpointSkipPenaltyType
  local hasTime = kind == 'time' or kind == 'liftAndTime'
  local hasLift = kind == 'lift' or kind == 'liftAndTime'
  if penalised > 0 then
    if hasTime then
      local add = penalised * race.checkpointSkipPenaltySeconds
      rec.penaltySeconds = (rec.penaltySeconds or 0) + add
      rec.cutPen = (rec.cutPen or 0) + add
    end
    if hasLift then
      -- The lift being served is timed from the first one owed.
      if (rec.liftOwed or 0) <= 0 then rec.liftFrom = race.time end
      rec.liftOwed     = (rec.liftOwed or 0) + penalised
      rec.liftDeadline = race.time + race.checkpointSkipLiftWindow   -- restarts on each penalty
      rec.liftWindowLeft = race.checkpointSkipLiftWindow
    end
    if hasTime then race.owePitTime(rec) end
  end

  -- The driver's line (the HUD says the same, off the row), race control's,
  -- and the console's.
  local allowed = race.checkpointSkipWarningsAllowed
  local msg
  if penalised == 0 then
    msg = string.format('Track Cut Warning (%d/%d) - next skip: %s',
      rec.checkpointWarningsUsed, allowed, race.skipCostText(1))
  elseif warn > 0 then
    msg = string.format('Track Cut: last warning used, %s for %d more checkpoint%s',
      race.skipCostText(penalised), penalised, penalised == 1 and '' or 's')
  else
    local head = penalised == 1 and 'Checkpoint skipped'
      or (penalised .. ' checkpoints skipped')
    local tail = allowed > 0 and ' (warnings used up)' or ''
    if kind == 'lift' then
      msg = string.format('%s: LIFT OFF THE THROTTLE for %s within %ds%s', head,
        penalised == 1 and string.format('%.1fs', race.checkpointSkipLiftSeconds)
          or string.format('%d x %.1fs', penalised, race.checkpointSkipLiftSeconds),
        race.checkpointSkipLiftWindow, tail)
    elseif kind == 'liftAndTime' then
      msg = string.format('%s: +%.1fs and LIFT OFF for %s%s', head,
        penalised * race.checkpointSkipPenaltySeconds,
        penalised == 1 and string.format('%.1fs', race.checkpointSkipLiftSeconds)
          or string.format('%d x %.1fs', penalised, race.checkpointSkipLiftSeconds), tail)
    else
      msg = string.format('%s: +%.1fs penalty%s', head,
        penalised * race.checkpointSkipPenaltySeconds, tail)
    end
  end
  if penalised > 0 and hasTime then msg = msg .. race.pitServeHint() end
  MP.SendChatMessage(rec.id, '[PhoenixRM] ' .. msg)

  local ruling = {}
  if warn > 0 then
    ruling[#ruling + 1] = string.format('warning %d/%d', rec.checkpointWarningsUsed, allowed)
  end
  if penalised > 0 and hasTime then
    ruling[#ruling + 1] = string.format('+%.1fs', penalised * race.checkpointSkipPenaltySeconds)
  end
  if penalised > 0 and hasLift then
    ruling[#ruling + 1] = penalised == 1
      and string.format('lift %.1fs owed', race.checkpointSkipLiftSeconds)
      or string.format('lift %d x %.1fs owed', penalised, race.checkpointSkipLiftSeconds)
  end
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s skipped %s on lap %d: %s',
    name, cps, racingLap, table.concat(ruling, ', ')))
  broadcastState()
end

-- A client served one lift (liftSeconds off the throttle at racing speed under
-- green). The client cannot be watched doing it, but it cannot have finished
-- one sooner than that after it was owed: the client's countdown only pauses.
function RM_onLiftServed(pid, rawData)
  if not race.enableCheckpointSkipPenalty or not sessionRunning() or isQualiSession() then return end
  local rec = players[pidKey(pid) or -1]
  if not onTrack(rec) or (rec.liftOwed or 0) <= 0 then return end
  if rec.liftFrom and race.time - rec.liftFrom < race.checkpointSkipLiftSeconds - 0.5 then
    print(string.format('[PhoenixRM] %s: lift served %.1fs after it was owed, '
      .. 'quicker than %.1fs: ignored', rec.name, race.time - rec.liftFrom,
      race.checkpointSkipLiftSeconds))
    return
  end
  rec.liftOwed    = rec.liftOwed - 1
  rec.liftsServed = (rec.liftsServed or 0) + 1
  if rec.liftOwed <= 0 then
    rec.liftOwed = 0
    rec.liftDeadline, rec.liftWindowLeft, rec.liftFrom = nil, nil, nil
  else
    -- The next one is timed from here.
    rec.liftFrom = race.time
  end
  MP.SendChatMessage(rec.id, '[PhoenixRM] Lift served - carry on')
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s lift served%s',
    displayName(rec), rec.liftOwed > 0 and string.format(' (%d more owed)', rec.liftOwed) or ''))
  broadcastState()
end

-- ---------------------------------------------------------------------------
-- BLACK FLAGS AND DISQUALIFICATION (race control)
-- ---------------------------------------------------------------------------
-- A black flag is served by a stop in a pit stall: the usual stop plus its
-- seconds, held by the client (pit.blackOwed) and timed here as penalty
-- seconds are. Past blackBy unserved, the car is disqualified at once. All of
-- it rides the driver row: no new event reaches a client. Race sessions only.

-- The usual stop's hold (the client's PIT_HOLD_SEC): what a black flag left
-- open at the flag costs on top of its own seconds.
race.BLACK_STOP_SEC = 5

-- An unserved lift can be a black flag only where a stall can serve it.
function race.liftBlackInForce()
  return race.checkpointSkipLiftUnserved == 'black' and race.pitStalls() > 0
end

-- A line for the results file's race control block.
function race.stewardNote(rec, what)
  local notes = race.stewardLog
  if #notes >= 200 then return end
  notes[#notes + 1] = { lap = race.boardLap(rec), name = displayName(rec), what = what }
end

-- Race control's free text, safe for chat and a padded results file: ASCII,
-- one line, 40 characters at most. nil when nothing is left of it.
function race.stewardReason(raw)
  if type(raw) ~= 'string' then return nil end
  local s = raw:gsub("[^%w %-%_%.%,%!%?%(%)']", ''):gsub('%s+', ' ')
  s = s:sub(1, 40):gsub('^ ', ''):gsub(' $', '')
  return s ~= '' and s or nil
end

-- Raise one, or add to the one out: one stop serves both, and the window
-- starts again. true, or nil and why not.
function race.raiseBlack(rec, seconds, why, by)
  if race.sessionKind ~= 'race' or not sessionRunning() then
    return nil, 'black flags are for a running race'
  end
  if not onTrack(rec) then return nil, displayName(rec) .. ' is not on track' end
  if race.pitStalls() == 0 then
    return nil, 'the loaded layout has no pit stalls to serve one in'
  end
  local n = tonumber(seconds)
  if not n or n ~= n then n = race.blackFlagSeconds end
  n = math.min(math.max(math.floor(n), 0), 120)
  why = why or 'Race control'
  local stacked = rec.blackFlag ~= nil
  rec.blackFlag = math.min((rec.blackFlag or 0) + n, 240)
  rec.blackBy   = (rec.currentLap or 0) + race.blackFlagLaps
  rec.blackWhy  = why
  rec.blackFlags = (rec.blackFlags or 0) + 1
  -- blackBy counts crossings: the pace lap is in it.
  local name, shown = displayName(rec), race.boardLap(rec, rec.blackBy)
  MP.SendChatMessage(-1, string.format('[PhoenixRM] BLACK FLAG for %s: %s', name, why))
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] BLACK FLAG: stop in a pit stall for '
    .. '%ds by lap %d, or you are disqualified%s', rec.blackFlag, shown,
    stacked and ' (added to the one already out)' or ''))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s black flag, %ds by lap %d (%s%s)',
    name, rec.blackFlag, shown, why, by and (', by ' .. by) or ''))
  race.stewardNote(rec, string.format('black flag, %ds (%s)', n, why))
  return true
end

function race.clearBlack(rec, by)
  if rec.blackFlag == nil then return nil, displayName(rec) .. ' has no black flag out' end
  race.dropBlack(rec)
  MP.SendChatMessage(-1, '[PhoenixRM] Black flag withdrawn for ' .. displayName(rec))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s black flag withdrawn%s',
    displayName(rec), by and (' by ' .. by) or ''))
  race.stewardNote(rec, 'black flag withdrawn')
  return true
end

-- The stop held the flag it began with. Not sooner than it could have: the
-- usual stop is the client's, so only the seconds on top are checked, as for
-- penalty seconds. `also`: penalty seconds served in the same stop.
function race.serveBlack(rec, also)
  local from, owed, count = rec.blackStopAt, rec.blackServing or 0, rec.blackStopCount or 0
  rec.blackStopAt, rec.blackServing, rec.blackStopCount = nil, nil, nil
  if not from or rec.blackFlag == nil then return false end
  if race.time - from < owed + (also or 0) - 0.5 then
    print(string.format('[PhoenixRM] %s: black flag served %.1fs after the stop began: ignored',
      rec.name, race.time - from))
    return false
  end
  rec.blackServed = (rec.blackServed or 0) + 1
  -- RAISED AGAIN WHILE HELD: that one waits for the next stop. Counted, not
  -- read off the seconds left: a 0 second flag adds none and is still a flag.
  local raised = (rec.blackFlags or 0) > count
  local left = math.max(rec.blackFlag - owed, 0)
  if raised then rec.blackFlag = left else race.dropBlack(rec) end
  local more = raised and string.format(' (one raised during the stop is still out: %ds)', left) or ''
  MP.SendChatMessage(rec.id, '[PhoenixRM] Black flag served' .. (more ~= '' and more or ' - carry on'))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s served the black flag%s',
    displayName(rec), more))
  race.stewardNote(rec, 'black flag served')
  return true
end

-- At the flag, still inside its window: its seconds and the stop it did not
-- make go on the race time, as unserved pit seconds do.
function race.convertBlack(rec)
  if rec.blackFlag == nil then return 0 end
  local add = rec.blackFlag + race.BLACK_STOP_SEC
  rec.penaltySeconds = (rec.penaltySeconds or 0) + add
  rec.blackConverted = (rec.blackConverted or 0) + 1
  race.dropBlack(rec)
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Black flag not served by the flag: +%.1fs', add))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s black flag converted to +%.1fs '
    .. 'at the flag', displayName(rec), add))
  race.stewardNote(rec, string.format('black flag not served by the flag: +%.1fs', add))
  return add
end

-- Ruled out of the race: a car on track goes to spectate, one already home is
-- only reclassified. true (and 'ended' when it was the last car out, which
-- has broadcast), or nil and why not.
function race.disqualify(rec, reason, by)
  if race.sessionKind ~= 'race' or not sessionRunning() then
    return nil, 'a driver can be disqualified only while a race is running'
  end
  local was = rec.status
  if was ~= 'racing' and was ~= 'finished' then
    return nil, displayName(rec) .. ' is not racing or home'
  end
  rec.status    = 'dsq'
  rec.outReason = 'Disqualified - ' .. (reason or 'Race Control')
  rec.liftOwed, rec.liftDeadline, rec.liftWindowLeft, rec.liftFrom = 0, nil, nil, nil
  race.dropBlack(rec)
  if was == 'racing' then
    if rec.heldPos == nil then rec.heldPos = rec.position or rec.gridPos end
    clearGhost(rec.id, 'driver disqualified')
    forceSpectate(rec.id, rec.outReason, 'race', nil, nil, 'dsq')
  end
  local name = displayName(rec)
  MP.SendChatMessage(-1, string.format('[PhoenixRM] %s DISQUALIFIED: %s', name, reason or 'Race Control'))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s disqualified (%s)%s', name,
    reason or 'Race Control', by and (' by ' .. by) or ''))
  race.stewardNote(rec, 'disqualified: ' .. (reason or 'Race Control'))
  print(string.format('[PhoenixRM] %s disqualified%s: %s', rec.name, by and (' by ' .. by) or '',
    rec.outReason))
  if was == 'racing' and driversOnTrack() == 0 then
    finishSession('every driver is home or out')
    return true, 'ended'
  end
  return true
end

-- RACE CONTROL'S LAP: a lap given to one driver (a lap back the free pass or
-- laps back did not hand over), or taken away. A circuit race, a car on track.
--
-- Under green it is credited at once: the lap counter moves, the client is told
-- the lap it now owns (RM_LapCredit), and the car is placed by its new race
-- distance. UNDER A CAUTION a lap given is AWARDED as the free pass is, never
-- credited where the car stands: a lapped car is wherever it is on the road,
-- often right behind the leader, and a lap it never drove would put it in the
-- lead by race distance at the green, with every lead-lap car it is now "ahead
-- of" reported as passed. So it takes the tail of its new lap on the board and
-- the lap is owed until it is there (race.checkTail), as the free pass's is. A
-- lap is taken only under green: the frozen board has no place for a car to
-- drop to that the road agrees with.
-- true, or nil and why not.
function race.adjustDriverLaps(rec, laps, why, by)
  if race.sessionKind ~= 'race' or not sessionRunning() then
    return nil, 'laps can be given or taken only while a race is running'
  end
  if race.pointToPoint then return nil, 'a point-to-point stage has no laps to give' end
  local n = tonumber(laps)
  if not n or n ~= n or n == 0 or n ~= math.floor(n) or math.abs(n) > 10 then
    return nil, 'give or take 1 to 10 laps'
  end
  local name = displayName(rec)
  if rec.status == 'finished' then return nil, name .. ' has finished' end
  if not onTrack(rec) then return nil, name .. ' is not on track' end
  if race.pacing then return nil, 'the pace lap is still running: nobody has a lap yet' end
  if rec.joinOut then return nil, name .. ' is on the way to the line after being put in' end
  if race.cautionPending then
    return nil, 'the field is racing back to the line: wait for the caution to go official'
  end
  local lap = rec.currentLap or 1
  if n < 0 then
    if race.caution then
      return nil, 'a lap is taken under green: take it after the restart'
    end
    -- The board's lap: the pace lap is not one to take.
    local shown = race.boardLap(rec)
    if shown + n < 1 then
      return nil, string.format('%s is on lap %d', name, shown)
    end
  end
  local abs = math.abs(n)
  local what = string.format('%s%d lap%s', n > 0 and '+' or '-', abs, abs == 1 and '' or 's')
  local tail = why and (' (' .. why .. ')') or ''
  if race.caution then
    if not rec.cautionPos then
      return nil, name .. ' has not locked its caution place yet: wait until it crosses the line'
    end
    local car = { name = name, laps = n }
    race.awardCautionLaps(rec, n, 'racecontrol', car)
    race.noteLapCredits('race control', { car })
    MP.SendChatMessage(-1, string.format('[PhoenixRM] Race control: %s %s%s. It counts once '
      .. 'they are at the tail of their new lap.', name, what, tail))
    race.tellRaceControl(string.format('[PhoenixRM] Race control: %s awarded %s%s, owed until at '
      .. 'the tail%s', name, what, tail, by and (', by ' .. by) or ''))
    race.stewardNote(rec, string.format('%s awarded under caution%s', what, tail))
    print(string.format('[PhoenixRM] %s awarded %s by race control%s', rec.name, what,
      by and (' (' .. by .. ')') or ''))
    return true
  end
  rec.currentLap = lap + n
  if race.lapsMoved then race.lapsMoved(rec, n) end
  MP.TriggerClientEvent(rec.id, 'RM_LapCredit', Util.JsonEncode({
    lap = rec.currentLap, laps = n, reason = 'racecontrol',
  }))
  local shown = race.boardLap(rec)
  MP.SendChatMessage(-1, string.format('[PhoenixRM] Race control: %s %s%s. Now on lap %d.',
    name, what, tail, shown))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s %s%s, now on lap %d%s',
    name, what, tail, shown, by and (', by ' .. by) or ''))
  race.stewardNote(rec, string.format('%s%s', what, tail))
  print(string.format('[PhoenixRM] %s %s by race control, now on lap %d%s', rec.name, what,
    shown, by and (' (' .. by .. ')') or ''))
  return true
end

-- RACE CONTROL'S TIME PENALTY: seconds added to one driver's race time, or
-- taken off it. Added, they join the car's penalty seconds (a checkpoint skip's,
-- a jump start's), so everything that states a penalty says it, the
-- classification counts it, and Serve in pits covers it like any other. Taken
-- off, they come off the penalty seconds first, then a missed pit stop's: never
-- below none, so it is never a time bonus. A car racing or home, while the race
-- runs. true, or nil and why not.
function race.adjustPenalty(rec, seconds, why, by)
  if race.sessionKind ~= 'race' or not sessionRunning() then
    return nil, 'time penalties can be given only while a race is running'
  end
  local n = tonumber(seconds)
  if not n or n ~= n or n == 0 or math.abs(n) > 600 then
    return nil, 'add or remove 0.1 to 600 seconds'
  end
  n = (n < 0 and -1 or 1) * math.floor(math.abs(n) * 10 + 0.5) / 10
  if n == 0 then return nil, 'add or remove 0.1 to 600 seconds' end
  local name = displayName(rec)
  if rec.status ~= 'racing' and rec.status ~= 'finished' then
    return nil, name .. ' is not racing or home'
  end
  local tail = why and (' (' .. why .. ')') or ''
  local pen, pit = rec.penaltySeconds or 0, rec.pitStopPenalty or 0
  if n > 0 then
    rec.penaltySeconds = pen + n
    race.owePitTime(rec)
    local total = rec.penaltySeconds + pit
    MP.SendChatMessage(-1, string.format('[PhoenixRM] TIME PENALTY for %s: +%.1fs%s',
      name, n, tail))
    race.tellDriver(rec, string.format('TIME PENALTY: +%.1fs%s', n,
      onTrack(rec) and race.pitServeHint() or ''))
    race.tellRaceControl(string.format('[PhoenixRM] Race control: %s +%.1fs time penalty%s, '
      .. '%.1fs in all%s', name, n, tail, total, by and (', by ' .. by) or ''))
    race.stewardNote(rec, string.format('+%.1fs time penalty%s', n, tail))
    print(string.format('[PhoenixRM] %s +%.1fs time penalty by race control%s', rec.name, n,
      by and (' (' .. by .. ')') or ''))
    return true
  end
  if pen + pit <= 0 then return nil, name .. ' has no time penalty to take off' end
  local off = math.min(-n, pen + pit)
  local fromPen = math.min(off, pen)
  rec.penaltySeconds = pen - fromPen
  if rec.penaltySeconds < 0.05 then rec.penaltySeconds = 0 end
  if rec.penaltySeconds == 0 then rec.pitServeBy = nil end
  -- Off a reset's seconds to serve first: race control has ruled on them.
  race.trimResetOwed(rec, fromPen)
  if off > fromPen then
    rec.pitStopPenalty = math.max(pit - (off - fromPen), 0)
    if rec.pitStopPenalty < 0.05 then rec.pitStopPenalty = 0 end
  end
  local left = (rec.penaltySeconds or 0) + (rec.pitStopPenalty or 0)
  local still = left > 0 and string.format('%.1fs still on', left) or 'none left'
  MP.SendChatMessage(-1, string.format('[PhoenixRM] Time penalty taken off %s: -%.1fs%s',
    name, off, tail))
  race.tellDriver(rec, string.format('TIME PENALTY REMOVED: -%.1fs (%s)', off, still))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s -%.1fs time penalty%s, %s%s',
    name, off, tail, still, by and (', by ' .. by) or ''))
  race.stewardNote(rec, string.format('-%.1fs time penalty removed%s', off, tail))
  print(string.format('[PhoenixRM] %s -%.1fs time penalty by race control%s', rec.name, off,
    by and (' (' .. by .. ')') or ''))
  return true
end

-- RACE CONTROL PLACES A CAR UNDER CAUTION: one driver moved to P`pos` of the
-- frozen board, so the restart order is the one race control wants (a car
-- that lost its place to a wreck, a lock that came out wrong). Within its own
-- lap only: the board orders laps first, and a place on another lap is a lap
-- given or taken (race.adjustDriverLaps). The cars it moves past shift one place
-- the other way, and a pass under caution between it and them is settled: race
-- control has ruled on that order. At the green the board goes back to the
-- road as ever, so the field is told, and the pass watch tells any car ahead
-- of it on the road that is now behind it on the board to give the place.
-- true, or nil and why not.
function race.moveCautionPlace(rec, pos, why, by)
  if race.sessionKind ~= 'race' or not sessionRunning() then
    return nil, 'a car is placed only while a race is running'
  end
  if race.cautionPending then
    return nil, 'the field is racing back to the line: wait for the caution to go official'
  end
  if not race.caution then return nil, 'a car is placed only under a caution' end
  local name = displayName(rec)
  if not onTrack(rec) then return nil, name .. ' is not on track' end
  if not rec.cautionPos then
    return nil, name .. ' has not locked its caution place yet: wait until it crosses the line'
  end
  if rec.pitRejoin then return nil, name .. ' is in the pits: it is placed as it rejoins' end
  local n = tonumber(pos)
  if not n or n ~= n or n ~= math.floor(n) or n < 1 then return nil, 'give a place from P1' end
  local order = raceClassification()
  local from = nil
  for i, r in ipairs(order) do
    if r == rec then from = i break end
  end
  if not from then return nil, name .. ' is not on the board' end
  if n == from then return nil, string.format('%s is already P%d', name, n) end
  local target = order[n]
  local down = rec.cautionDown or 0
  if not target or not onTrack(target) or not target.cautionPos or target.pitRejoin
      or (target.cautionDown or 0) ~= down then
    return nil, string.format('P%d is not on the same lap as %s: give or take a lap to move '
      .. 'a car between laps', n, name)
  end
  -- The cars it goes past, and the new numbering: every locked car in its
  -- order, with this one taken out and put where the target was.
  local lo, hi = math.min(from, n), math.max(from, n)
  local past = {}
  for i = lo, hi do
    if order[i] ~= rec then past[order[i]] = true end
  end
  local locked = {}
  for _, other in pairs(players) do
    if other ~= rec and other.cautionPos then locked[#locked + 1] = other end
  end
  table.sort(locked, function (a, b) return a.cautionPos < b.cautionPos end)
  local seq = 0
  for _, other in ipairs(locked) do
    if other == target and n < from then seq = seq + 1; rec.cautionPos = seq end
    seq = seq + 1; other.cautionPos = seq
    if other == target and n > from then seq = seq + 1; rec.cautionPos = seq end
  end
  race.cautionSeq = math.max(race.cautionSeq, seq)
  -- Passes between it and the cars it went past are race control's to rule,
  -- and it has. Its watch starts again from the new place.
  for _, p in ipairs(race.cautionPasses) do
    if not p.restored and ((p.passerId == rec.id and past[players[p.passedId] or false])
        or (p.passedId == rec.id and past[players[p.passerId] or false])) then
      p.restored, p.ruled = true, true
      local passer = players[p.passerId]
      if passer and passer.ucPass then passer.ucPass[p.passedId] = nil end
    end
  end
  rec.ucSeen = nil
  for other in pairs(past) do
    if other.ucSeen then other.ucSeen[rec.id] = nil end
  end
  -- Sent to the tail after a reset: race control's place stands instead, and
  -- the pass watch takes it from there.
  rec.resetTail, rec.tailSeen, rec.tailBehind, rec.cautionTail = nil, nil, nil, nil
  local tail = why and (' (' .. why .. ')') or ''
  MP.SendChatMessage(-1, string.format('[PhoenixRM] Race control: %s placed P%d for the '
    .. 'restart%s. Hold that order on the road until the green.', name, n, tail))
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] RACE CONTROL: you restart P%d. '
    .. 'Take that place on the road by the green.', n))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s moved P%d to P%d under '
    .. 'caution%s%s', name, from, n, tail, by and (', by ' .. by) or ''))
  race.stewardNote(rec, string.format('placed P%d under caution (was P%d)%s', n, from, tail))
  print(string.format('[PhoenixRM] %s moved P%d to P%d under caution by race control%s',
    rec.name, from, n, by and (' (' .. by .. ')') or ''))
  return true
end

-- THE one way a record changes id: whatever holds the old one follows.
function race.rekey(rec, id)
  local was = rec.id
  players[was], players[id] = nil, rec
  rec.id = id
  rec.wire = nil
  if race.bestLapPid == was then race.bestLapPid = id end
  if race.cautionLucky == was then race.cautionLucky = id end
  for lap, pid in pairs(lapFirsts) do
    if pid == was then lapFirsts[lap] = id end
  end
  for _, p in ipairs(race.cautionPasses) do
    if p.passerId == was then p.passerId = id end
    if p.passedId == was then p.passedId = id end
  end
  for _, o in pairs(players) do
    if o.ucSeen then o.ucSeen[id], o.ucSeen[was] = o.ucSeen[was], nil end
    if o.ucPass then o.ucPass[id], o.ucPass[was] = o.ucPass[was], nil end
  end
  if rosterUnbind then rosterUnbind(was) end
  identities[was] = nil
  rememberIdentity(rec)
  -- Race control's lists point at drivers by id.
  for admin in pairs(authenticatedPlayers) do
    if race.incidentsSend then race.incidentsSend(admin) end
    if race.reviewSend then race.reviewSend(admin) end
  end
end

-- This driver has gone: as if told now where BeamMP never said so, or the race
-- waits for them. True while their record is one that is kept.
function race.hasGone(rec)
  if not rec.away then RM_onPlayerDisconnect(rec.id) end
  return players[rec.id] == rec
end

-- SOMEBODY ELSE HAS THIS DRIVER'S ID. What they did in the session stays theirs,
-- on an id nobody is given: never the newcomer's, and never dropped (a leaver is
-- in the results, the cup and the League Manager). The next grid clears it.
function race.stepAside(rec)
  if not race.hasGone(rec) then return end
  print(string.format('[PhoenixRM] Session id %d reused: %s keeps their place in the session',
    rec.id, rec.name))
  race.rekey(rec, race.spareId())
end

-- The record this driver left on another connection, or nil.
function race.leftBy(rec)
  local online = onlinePlayers()
  for _, o in pairs(players) do
    if o ~= rec and o.name == rec.name and not race.isHere(o, online) then
      return race.hasGone(o) and o or nil
    end
  end
  return nil
end

-- A record left by a disconnect, moved onto the connection the driver came
-- back on (another id): the session's facts are the old record's, the
-- connection's its own. Returns the record now under the new id.
function race.moveRecord(old, new)
  local id = new.id
  old.name     = new.name
  old.alias    = new.alias or old.alias
  old.account  = new.account or old.account
  -- The car they have now, if it has been declared (RM_onVehicleConfig).
  if new.carSig then
    old.carSig, old.carPartsSig, old.carGame = new.carSig, new.carPartsSig, new.carGame
    old.carLabel, old.class = new.carLabel, new.class
  end
  old.noCar, old.carOk, old.adminEntry = new.noCar, new.carOk, new.adminEntry
  old.away, old.bystander = nil, new.bystander
  old.practicing, old.practiceGhost, old.ownTrack = nil, nil, nil
  race.rekey(old, id)
  return old
end

-- Back after leaving this session on a disconnect: race control can put them
-- back in with the laps they had (race.putIn), and is told so.
function race.tellBack(rec)
  if not sessionRunning() or rec.status ~= 'dnf' then return false end
  race.tellAdmins(string.format('%s is back (out on lap %d): Put in, under Race control, '
    .. 'puts them back in the %s once they are in a car.', displayName(rec), race.boardLap(rec),
    isQualiSession() and 'session' or 'race'))
  return true
end

-- GIVE A DRIVER A DISPLAY NAME. Returns their record, or nil while the name is
-- somebody else's. A guest has a new BeamMP name on every join, so naming one as
-- a guest who has gone is race control saying who is back: they get the record
-- they left, their heat and their time. With a part in the session already, they
-- keep their own, and the one who has gone loses the name.
function race.giveName(rec, name, account)
  local used, by = aliasInUse(name, rec.id, account)
  local back = false
  if used then
    -- Somebody logged in is known by their account when they are back.
    if race.isHere(by) or by.account or (by.alias or ''):lower() ~= name:lower() then return nil end
    back = rec.status == 'waiting'
    if back then
      -- Sitting out is their own choice, made since they came back.
      local out = rec.spectating
      rec = race.moveRecord(by, rec)
      rec.spectating = out or rec.spectating
    else
      by.alias = nil
      if rosterUnbind then rosterUnbind(by.id) end
      rememberIdentity(by)
    end
  end
  rec.alias = name
  race.giveBack(rec)
  if back then race.tellBack(rec) end
  race.dragEntryChanged()
  return rec
end

-- The crossings a field makes before its first counted lap: the pace lap, or
-- qualifying's out lap. currentLap has it in it.
function race.lapsGivenAway()
  return (paceLapArmed() or isQualiSession() and outLapOwed()) and 1 or 0
end

-- The lap a driver is on as the board numbers it, for a message. Or `lap`, any
-- other count of crossings (a deadline, a lap just completed).
function race.boardLap(rec, lap)
  return math.max((lap or rec.currentLap or 1) - race.lapsGivenAway(), 1)
end

-- PUT IN: race control puts a connected driver into the session under way. A
-- driver who left it (a disconnect, a retirement, a DNF) goes back in with the
-- laps they had: their record is the one they left (RM_onPlayerJoin). Anyone
-- else starts on lap 1. Either way the race resumes at the start/finish line:
-- until they cross it (rec.joinOut) the car is a ghost and reports no
-- progress, and that crossing starts their lap instead of completing one, so
-- the part lap driven to it counts for nothing. A circuit only.
function race.putIn(rec, by)
  -- Back before their old connection was reported gone: the join could not give
  -- them the record they left. First, for it may have been the last one running.
  local left = rec.status == 'waiting' and race.isHere(rec) and race.leftBy(rec)
  if left then rec = race.moveRecord(left, rec) end
  if not sessionRunning() then return nil, 'no session is running' end
  if race.pointToPoint then return nil, 'a point-to-point stage cannot be joined part way' end
  local name = displayName(rec)
  if not race.isHere(rec) then return nil, name .. ' is not connected' end
  if onTrack(rec) then return nil, name .. ' is already in the session' end
  if rec.status == 'finished' then return nil, name .. ' has finished' end
  if rec.status == 'dsq' then return nil, name .. ' is disqualified' end
  if rec.spectating then return nil, name .. ' is spectating: only they can rejoin the field' end
  if not race.hasCar(rec.id) then return nil, name .. ' has no car spawned' end
  local heats = race.heatCount > 0 and race.heatCurrent > 0 and race.sessionKind == 'race'
  if heats and rec.heat and rec.heat ~= race.heatCurrent then
    return nil, string.format('%s is drawn in heat %d', name, rec.heat)
  end
  local fresh = rec.status ~= 'dnf'
  local wasPos = rec.dnfPos or math.huge
  if fresh then
    race.freshSession(rec)
    rec.currentLap = 1
    rec.midEntry = true
    if heats then rec.heat = race.heatCurrent end
  end
  rec.status = runningStatus()
  rec.bystander, rec.leftOff, rec.away = nil, nil, nil
  rec.outReason, rec.dnfPos, rec.heldPos = nil, nil, nil
  rec.finishTime, rec.lapsDone, rec.atLine = nil, nil, nil
  rec.cautionPos, rec.cautionDown = nil, nil
  -- Nor the pits it dropped out in under this caution: with no place there is
  -- none to rejoin.
  rec.pitRejoin, rec.pitFrom, rec.pitNote = nil, nil, nil
  rec.cutOnLap, rec.skipSeen = nil, nil
  rec.outLap = false
  rec.joinOut = true
  -- The lap they left part way is run again from the line.
  if rec.splits then rec.splits[rec.currentLap] = nil end
  progress.clear(rec)
  -- A retirement classifies behind every car still running: those that
  -- retired after this one (or every one, for a new car) move down one.
  for _, o in pairs(players) do
    if o ~= rec and o.dnfPos and o.dnfPos < wasPos then o.dnfPos = o.dnfPos + 1 end
  end
  rememberIdentity(rec)
  local kind = isQualiSession() and 'session' or 'race'
  local lap = race.boardLap(rec)
  MP.SendChatMessage(-1, string.format('[PhoenixRM] %s is %s the %s on lap %d.', name,
    fresh and 'joining' or 'back in', kind, lap))
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Race control put you in the %s. Drive to the '
    .. 'start/finish line: lap %d starts as you cross it. Your car is a ghost until then.', kind, lap))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s put in the %s on lap %d%s.',
    name, kind, lap, by and (' by ' .. by) or ''))
  race.stewardNote(rec, fresh and 'put in the race from lap 1' or ('put back in the race on lap ' .. lap))
  print(string.format('[PhoenixRM] %s put in the %s on lap %d%s (%s)', rec.name, kind, lap,
    by and (' by ' .. by) or '', fresh and 'new entry' or 'laps kept'))
  return true
end

-- From RM_Tick: a black flag past its last lap disqualifies. Not while a stop
-- serving it is held (the pit window's 15 s grace for a report never sent).
function race.blackTick()
  if race.sessionKind ~= 'race' then return end
  local out = nil
  for _, rec in pairs(players) do
    if rec.blackBy and onTrack(rec) and (rec.currentLap or 0) > rec.blackBy then
      local held = rec.blackStopAt
        and race.time - rec.blackStopAt < (rec.blackServing or 0) + (rec.pitServing or 0) + 15
      if not held then
        out = out or {}
        out[#out + 1] = rec
      end
    end
  end
  if not out then return end
  for _, rec in ipairs(out) do
    MP.SendChatMessage(rec.id, '[PhoenixRM] Black flag not served in time: disqualified')
    local _, ended = race.disqualify(rec, 'Black Flag Ignored')
    if ended then return end
  end
  broadcastState()
end

-- RACE CONTROL on one driver: 'black' (seconds, or the rule's), 'clear',
-- 'dq', or 'putin' (race.putIn). Both tiers: a moderator runs the race. Every
-- refusal answers in chat. `report`: the driver's report it was made on.
function RM_onSteward(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  local by = tostring(MP.GetPlayerName(pid) or pid)
  local report = race.reviewSettled and tonumber(data.report) or nil
  -- The race is over: a late ruling, on the race as it closed (review.lua). The
  -- driver may have left since, so never on the live record below.
  if race.phase == 'finished' and race.reviewRule then
    local ok, said, n = race.reviewRule(data, by)
    if not ok then
      MP.SendChatMessage(pid, '[PhoenixRM] Not done: ' .. tostring(said) .. '.')
      race.reviewSend(pid)
    elseif report then
      race.reviewSettled(report, said, n)
    end
    return
  end
  local rec = players[math.floor(tonumber(data.pid) or -1)]
  local noted = #race.stewardLog
  local ok, why
  if not rec then
    ok, why = nil, 'that driver is not in this session'
  elseif data.action == 'black' then
    ok, why = race.raiseBlack(rec, data.seconds, race.stewardReason(data.reason), by)
  elseif data.action == 'clear' then
    ok, why = race.clearBlack(rec, by)
  elseif data.action == 'dq' then
    ok, why = race.disqualify(rec, race.stewardReason(data.reason), by)
  elseif data.action == 'putin' then
    ok, why = race.putIn(rec, by)
  elseif data.action == 'lap' then
    ok, why = race.adjustDriverLaps(rec, data.laps, race.stewardReason(data.reason), by)
  elseif data.action == 'time' then
    ok, why = race.adjustPenalty(rec, data.seconds, race.stewardReason(data.reason), by)
  elseif data.action == 'place' then
    ok, why = race.moveCautionPlace(rec, data.pos, race.stewardReason(data.reason), by)
  else
    return
  end
  if not ok then
    MP.SendChatMessage(pid, '[PhoenixRM] Not done: ' .. tostring(why) .. '.')
    broadcastState(pid)
    return
  end
  if report then
    local e = race.stewardLog[noted + 1]
    race.reviewSettled(report, e and e.what or 'a ruling was made')
  end
  if why ~= 'ended' then broadcastState() end
end

-- The admin's rules for the next session, every field in one event. Locked
-- while one is under way, like every rule that changes how a lap is scored. A
-- field left out keeps its value; every value is clamped.
function RM_onSetCheckpointSkip(pid, rawData)
  if not requireAuth(pid) then return end
  if sessionUnderWay() then
    MP.SendChatMessage(pid, '[PhoenixRM] Checkpoint skip rules are locked while a session '
      .. 'is running. Change them before the next one.')
    broadcastState(pid)
    return
  end
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  if data.enabled ~= nil then
    race.enableCheckpointSkipPenalty = data.enabled == true or data.enabled == 1
  end
  local n = tonumber(data.warnings)
  if n and n == n then
    race.checkpointSkipWarningsAllowed = math.min(math.max(math.floor(n), 0), 99)
  end
  if data.type == 'time' or data.type == 'lift' or data.type == 'liftAndTime' then
    race.checkpointSkipPenaltyType = data.type
  end
  n = tonumber(data.penaltySec)
  if n then race.checkpointSkipPenaltySeconds = race.halfStep(n, 0.5, 300) end
  n = tonumber(data.liftSec)
  if n then race.checkpointSkipLiftSeconds = race.halfStep(n, 0.5, 30) end
  n = tonumber(data.liftWindow)
  if n and n == n then
    race.checkpointSkipLiftWindow = math.min(math.max(math.floor(n), 5), 300)
  end
  if data.pitServe == 'off' or data.pitServe == 'optional' or data.pitServe == 'required' then
    race.checkpointSkipPitServe = data.pitServe
  end
  n = tonumber(data.pitLaps)
  if n and n == n then
    race.checkpointSkipPitLaps = math.min(math.max(math.floor(n), 1), 20)
  end
  if data.liftUnserved == 'time' or data.liftUnserved == 'black' then
    race.checkpointSkipLiftUnserved = data.liftUnserved
  end
  broadcastState()
  print(string.format('[PhoenixRM] Checkpoint skips %s by %s: %d warning(s), then %s '
    .. '(%.1fs, lift %.1fs within %ds or %s, pit serving %s within %d laps)',
    race.enableCheckpointSkipPenalty and 'ENABLED' or 'disabled',
    tostring(MP.GetPlayerName(pid) or pid), race.checkpointSkipWarningsAllowed,
    race.checkpointSkipPenaltyType, race.checkpointSkipPenaltySeconds,
    race.checkpointSkipLiftSeconds, race.checkpointSkipLiftWindow,
    race.checkpointSkipLiftUnserved == 'black' and 'a black flag' or 'time',
    race.checkpointSkipPitServe, race.checkpointSkipPitLaps))
end

-- The black flag rules for the next session: the stop's seconds and the laps
-- to serve it in. Locked while one is under way, like every scoring rule.
function RM_onSetBlackFlag(pid, rawData)
  if not requireAuth(pid) then return end
  if sessionUnderWay() then
    MP.SendChatMessage(pid, '[PhoenixRM] Black flag rules are locked while a session '
      .. 'is running. Change them before the next one.')
    broadcastState(pid)
    return
  end
  local data = adminPayload(pid, rawData, true)
  if not data then return end
  local n = tonumber(data.seconds)
  if n and n == n then race.blackFlagSeconds = math.min(math.max(math.floor(n), 0), 120) end
  n = tonumber(data.laps)
  if n and n == n then race.blackFlagLaps = math.min(math.max(math.floor(n), 1), 20) end
  broadcastState()
  print(string.format('[PhoenixRM] Black flags set by %s: stop %ds, within %d lap(s)',
    tostring(MP.GetPlayerName(pid) or pid), race.blackFlagSeconds, race.blackFlagLaps))
end

-- Clear Results Cache: delete every saved results file. ADMIN ONLY (the
-- league's only record, no undo); a race director's local copies are cleared on
-- the client.
function RM_onClearResults(pid)
  if not auth.requireFull(pid) then return end
  local ok, removed = pcall(clearResultsCache)
  if not ok then
    print('[PhoenixRM] Failed to clear results cache: ' .. tostring(removed))
    return
  end
  local msg = string.format('[PhoenixRM] Results cache cleared by %s (%d file%s removed from %s)',
    MP.GetPlayerName(pid) or pid, removed, removed == 1 and '' or 's', RESULTS_DIR)
  MP.SendChatMessage(-1, msg)
  print(msg)
end

-- SAVE RESULTS: where a closing session's results go, `server` (the results
-- folder) and `admins` (a copy to each logged-in admin's PC). Both off as
-- shipped. And `laps`, whether a race's file has every lap: on. ADMIN ONLY, as
-- Clear Results Cache is: turning the server copy off decides what a league
-- keeps. Written to config.json, so it survives a restart.
function RM_onSetResultsSave(pid, rawData)
  if not auth.requireFull(pid) then return end
  local data = adminPayload(pid, rawData)
  if not data then return end
  local said = {}
  if type(data.server) == 'boolean' and data.server ~= CFG.saveResultsOnServer then
    CFG.saveResultsOnServer = data.server
    said[#said + 1] = 'on the server ' .. (data.server and 'on' or 'off')
  end
  if type(data.admins) == 'boolean' and data.admins ~= CFG.copyResultsToAdmins then
    CFG.copyResultsToAdmins = data.admins
    said[#said + 1] = 'on admins\' PCs ' .. (data.admins and 'on' or 'off')
  end
  if type(data.laps) == 'boolean' and data.laps ~= CFG.lapsInResults then
    CFG.lapsInResults = data.laps
    said[#said + 1] = 'every lap ' .. (data.laps and 'on' or 'off')
  end
  if #said > 0 then
    local kept = saveConfigToDisk()
    print('[PhoenixRM] Save results: ' .. table.concat(said, ', ') .. ' by '
      .. (MP.GetPlayerName(pid) or pid)
      .. (kept and '' or ' (config.json could not be written: it reverts on restart)'))
  end
  -- Every admin's panel, so a second one does not show the old switches.
  for adminPid in pairs(authenticatedPlayers) do broadcastState(adminPid) end
end

-- ONLINE FEATURES: whether the server goes online by itself (update checks,
-- Update and restart, Discord posts). Off as shipped, for the reason under
-- Game hosts in the REFERENCE: on one host the startup update check cut the
-- server off BeamMP's own login, every join was refused, and only config.json
-- could turn it back off. So:
--   * ADMIN ONLY, as installing an update is, and the panel asks first, saying
--     why. Written to config.json, so it survives a restart.
--   * Switching it ON reaches nothing by itself. The network is next used by an
--     admin's Check now or login, a Discord post as a session closes, or the
--     check at the next start.
--   * Switching it OFF is refused only while an update is under way, which is
--     using the network until it is done or stopped. A Discord post queued
--     behind it is dropped (discord.lua), and a check still waiting to start
--     refuses itself (update.lua, M.online).
function RM_onSetOnlineFeatures(pid, rawData)
  if not auth.requireFull(pid) then return end
  local data = adminPayload(pid, rawData)
  if not data or type(data.on) ~= 'boolean' then return end
  local function pushAdmins()
    for adminPid in pairs(authenticatedPlayers) do broadcastState(adminPid) end
  end
  if data.on == (CFG.onlineFeatures == true) then return pushAdmins() end
  -- Only while it is ON the network: an upload from an admin's PC uses none.
  local onNet = race.updateNetworkBusy or race.updateBusy
  if not data.on and onNet and onNet() then
    MP.SendChatMessage(pid, '[PhoenixRM] Not while an update is under way: it is '
      .. 'using the network until it is done. Stop it on the Updates row first.')
    return pushAdmins()
  end
  CFG.onlineFeatures = data.on
  local kept = saveConfigToDisk()
  local who = tostring(MP.GetPlayerName(pid) or pid)
  race.tellRaceControl(data.on
    and string.format('[PhoenixRM] Online features turned ON by %s: update checks, '
      .. 'Update and restart and Discord posts can now reach the internet. If players '
      .. 'start being kicked with "Invalid key", set onlineFeatures to false in '
      .. 'config.json and restart the server.%s', who,
      kept and '' or ' (config.json could not be written: it reverts on restart)')
    or string.format('[PhoenixRM] Online features turned OFF by %s: the server no '
      .. 'longer goes online by itself.%s', who,
      kept and '' or ' (config.json could not be written: it reverts on restart)'))
  pushAdmins()
end

-- A client asks for state (the app opened, or it just joined).
function RM_onRequestState(pid, rawData)
  -- A listed account the join could not tell yet (the mod was still loading).
  auth.signInAccount(pid)
  broadcastState(pid)
  if race.contactsJoined then race.contactsJoined(pid) end
  if race.incidentsSend and isAuthenticated(pid) then race.incidentsSend(pid) end
  if race.reviewSend and isAuthenticated(pid) then race.reviewSend(pid) end
  -- ...and the track, so a late arrival gets the gates. Not to a client that
  -- has one: a UI reload asks again, and the public track would replace its
  -- practice or private editor track.
  -- Empty is the usual case: Util.JsonDecode('') does not throw, it logs a
  -- LUA ERROR, so it is never called on one.
  local haveTrack = false
  if type(rawData) == 'string' and rawData ~= '' then
    local ok, data = pcall(Util.JsonDecode, rawData)
    haveTrack = ok and type(data) == 'table' and data.haveTrack == true
  end
  if not haveTrack then
    race.sendLayoutTo(pid)
    -- Inert: the state push above says whether auto practice may run (practice.lua).
    if race.practiceOffer then race.practiceOffer(pid) end
  end
  -- ...and the Garage List (not on the state push).
  if race.garagePush then race.garagePush(pid) end
end

-- ---------------------------------------------------------------------------
-- Track layouts: persistent, per-map checkpoint configurations
-- ---------------------------------------------------------------------------
-- Named gate routes, per BeamNG level; the UI only sees this map's. Loading
-- one broadcasts it to every client. Every path hangs off DATA_DIR.
local LAYOUTS_DIR  = DATA_DIR
local LAYOUTS_FILE = LAYOUTS_DIR .. '/layouts.json'
-- ONE FILE PER MAP in a folder ("Race Layout", spaces and all, beside "Derby
-- Arena"; every path is quoted where it reaches a shell). The old flat
-- layouts.json is read ONCE, to migrate, when the folder does not exist; after
-- that it is kept as a backup and never read (merging it would resurrect
-- deleted layouts).
local LAYOUTS_TRACKS = LAYOUTS_DIR .. '/Race Layout'
local MAX_LAYOUT_NAME = 40
local layouts = nil  -- lazy-loaded array of { name, map, width, checkpoints }

-- Self-contained JSON for the files on disk (Util.JsonEncode is for the
-- network), so the headless tests exercise the real file format.
local function jsonStringify(v, indent)
  local t = type(v)
  if v == nil then return 'null' end
  if t == 'boolean' then return v and 'true' or 'false' end
  if t == 'number' then return string.format('%.10g', v) end
  if t == 'string' then
    return '"' .. v:gsub('[%c"\\]', function (c)
      if c == '"' then return '\\"' end
      if c == '\\' then return '\\\\' end
      if c == '\n' then return '\\n' end
      if c == '\r' then return '\\r' end
      if c == '\t' then return '\\t' end
      return string.format('\\u%04x', c:byte())
    end) .. '"'
  end
  if t ~= 'table' then return 'null' end

  -- LAID OUT FOR SOMEBODY TO OPEN (admins hand-edit these):
  --   * a NESTED object or array of scalars is one line (a checkpoint is a
  --     line, not six); the root never is (config.json is a flat object),
  --   * keys are SORTED, so a save does not reorder the file and diffs work.
  -- The parser skips whitespace, so hand-reformatted files still read.
  local pad   = indent or ''
  local inner = pad .. '  '
  local parts, leaf = {}, true

  if #v > 0 or next(v) == nil then  -- array (empty tables encode as [])
    for _, item in ipairs(v) do
      if type(item) == 'table' then leaf = false end
      parts[#parts + 1] = jsonStringify(item, inner)
    end
    if #parts == 0 then return '[]' end
    if leaf and pad ~= '' then return '[' .. table.concat(parts, ', ') .. ']' end
    return '[\n' .. inner .. table.concat(parts, ',\n' .. inner) .. '\n' .. pad .. ']'
  end

  local keys = {}
  for k in pairs(v) do
    if type(k) == 'string' then keys[#keys + 1] = k end
  end
  table.sort(keys)
  for _, k in ipairs(keys) do
    if type(v[k]) == 'table' then leaf = false end
    parts[#parts + 1] = jsonStringify(k) .. ': ' .. jsonStringify(v[k], inner)
  end
  if #parts == 0 then return '{}' end
  if leaf and pad ~= '' then return '{' .. table.concat(parts, ', ') .. '}' end
  return '{\n' .. inner .. table.concat(parts, ',\n' .. inner) .. '\n' .. pad .. '}'
end

local function jsonParse(text)
  local pos = 1
  local function err(msg) error(('json: %s at %d'):format(msg, pos), 0) end
  local function ws() pos = text:match('^[ \t\r\n]*()', pos) end
  local parseValue
  local function parseString()
    pos = pos + 1
    local out = {}
    while true do
      local c = text:sub(pos, pos)
      if c == '' then err('unterminated string') end
      if c == '"' then pos = pos + 1; break end
      if c == '\\' then
        local e = text:sub(pos + 1, pos + 1)
        if e == 'u' then
          local hex = text:sub(pos + 2, pos + 5)
          local cp = tonumber(hex, 16) or err('bad \\u escape')
          out[#out + 1] = cp < 128 and string.char(cp) or '?'
          pos = pos + 6
        else
          local map = { n = '\n', r = '\r', t = '\t', b = '\b', f = '\f' }
          out[#out + 1] = map[e] or e
          pos = pos + 2
        end
      else
        out[#out + 1] = c
        pos = pos + 1
      end
    end
    return table.concat(out)
  end
  parseValue = function ()
    ws()
    local c = text:sub(pos, pos)
    if c == '"' then return parseString() end
    if c == '{' then
      pos = pos + 1
      local obj = {}
      ws()
      if text:sub(pos, pos) == '}' then pos = pos + 1; return obj end
      while true do
        ws()
        if text:sub(pos, pos) ~= '"' then err('expected key') end
        local k = parseString()
        ws()
        if text:sub(pos, pos) ~= ':' then err('expected :') end
        pos = pos + 1
        obj[k] = parseValue()
        ws()
        local sep = text:sub(pos, pos)
        pos = pos + 1
        if sep == '}' then return obj end
        if sep ~= ',' then err('expected , or }') end
      end
    end
    if c == '[' then
      pos = pos + 1
      local arr = {}
      ws()
      if text:sub(pos, pos) == ']' then pos = pos + 1; return arr end
      while true do
        arr[#arr + 1] = parseValue()
        ws()
        local sep = text:sub(pos, pos)
        pos = pos + 1
        if sep == ']' then return arr end
        if sep ~= ',' then err('expected , or ]') end
      end
    end
    local lit = text:match('^true', pos) or text:match('^false', pos) or text:match('^null', pos)
    if lit then
      pos = pos + #lit
      if lit == 'true' then return true elseif lit == 'false' then return false end
      return nil
    end
    local num, nextPos = text:match('^(%-?%d+%.?%d*[eE]?[%+%-]?%d*)()', pos)
    if num then pos = nextPos; return tonumber(num) or err('bad number') end
    err('unexpected character')
  end
  local v = parseValue()
  ws()
  return v
end

-- The hosted level, normalised from "/levels/<name>/info.json" to "<name>".
local function normalizeMapName(raw)
  if type(raw) ~= 'string' then return nil end
  local name = raw:match('/?[Ll]evels/([^/]+)') or raw
  name = name:gsub('%.json$', ''):gsub('/info$', ''):gsub('^%s+', ''):gsub('%s+$', '')
  if name == '' then return nil end
  return name
end

local function getCurrentMap()
  -- Primary: the BeamMP settings API.
  if MP.Get and MP.Settings and MP.Settings.Map ~= nil then
    local ok, raw = pcall(MP.Get, MP.Settings.Map)
    local name = ok and normalizeMapName(raw)
    if name then return name end
  end
  -- Fallback: parse ServerConfig.toml in the server's working directory.
  local f = io.open('ServerConfig.toml', 'r')
  if f then
    for line in f:lines() do
      local raw = line:match('^%s*Map%s*=%s*"([^"]*)"')
      if raw then
        f:close()
        return normalizeMapName(raw) or 'unknown'
      end
    end
    f:close()
  end
  return 'unknown'
end

local function ensureLayoutsDir()
  makeDirectory(LAYOUTS_DIR)
end

-- Copy one small file whole (the migration only).
local function copyFile(from, to)
  local src = io.open(from, 'rb')
  if not src then return false end
  local body = src:read('*a')
  src:close()
  local dst = io.open(to, 'wb')
  if not dst then return false end
  dst:write(body)
  dst:close()
  return true
end

-- MOVE THE SERVER'S OWN DATA UNDER Data/, once, before anything is read
-- (onInit). COPIES and leaves the originals as a backup (never read again).
-- Keyed on Data/ being ABSENT, so a deliberately emptied Data/ stays empty.
local function migrateToDataFolder()
  local probe = io.open(DATA_DIR .. '/.rm', 'a')
  if probe then
    probe:close()
    removeFile(DATA_DIR .. '/.rm')
    return                      -- already migrated
  end
  makeDirectory(DATA_DIR)
  local moved = 0
  -- The plugin's own folder, or the one it had before the rename: a server
  -- that never had a Data/ folder kept its files beside the old main.lua.
  for _, folder in ipairs({ SERVER_DIR, 'Resources/Server/RaceManager' }) do
    for _, name in ipairs({ 'config.json', 'cup.json', 'roster.json', 'garage.json',
                            'layouts.json', 'derbyArenas.json' }) do
      if copyFile(folder .. '/' .. name, DATA_DIR .. '/' .. name) then
        moved = moved + 1
      end
    end
    -- The flat folders (tracks, arenas, results), file by file.
    for _, sub in ipairs({ 'Race Layout', 'Derby Arena', 'results' }) do
      local from = folder .. '/' .. sub
      local names = listDirectory(from)
      if #names > 0 then
        makeDirectory(DATA_DIR .. '/' .. sub)
        for _, name in ipairs(names) do
          if copyFile(from .. '/' .. name, DATA_DIR .. '/' .. sub .. '/' .. name) then
            moved = moved + 1
          end
        end
      end
    end
  end
  if moved > 0 then
    print(string.format('[PhoenixRM] Moved %d server file(s) into %s/. The '
      .. 'originals are kept as a backup and are no longer read.', moved, DATA_DIR))
  else
    print('[PhoenixRM] Created ' .. DATA_DIR .. '/ (nothing to migrate)')
  end
end

-- THE RENAME (0.24.0). The plugin was Resources/Server/RaceManager and the
-- client mod Resources/Client/RaceManager.zip; they are now "PhoenixRM Server"
-- and "PhoenixRM Client.zip". The installers clean up behind themselves, but a
-- release unzipped by hand over Resources/ leaves the old pair in place, and
-- BeamMP loads EVERY plugin folder and sends players EVERY client zip: two
-- copies. So at boot, before anything is read:
--   1. the old Data folder (tracks, cup, garage, settings, results) is MOVED
--      here, whole, if this folder has none yet; if it cannot be moved, what
--      PhoenixRM keeps is copied and the original stays as a backup;
--   2. the old plugin's .lua files and the old client zip go to _attic/, so the
--      next start loads one PhoenixRM. THIS start already loaded both, and
--      listed the old zip for players, so the console and every admin who logs
--      in are told to restart once (race.oldInstallNote).
-- Only files that are PhoenixRM's are touched: the old main.lua must carry
-- RM_BUILD and the [RaceManager] tag, and the old zip the client extension.
function race.adoptOldInstall()
  local OLD_DIR, OLD_CLIENT = 'Resources/Server/RaceManager', 'Resources/Client/RaceManager.zip'
  -- nil for a missing file, and for a folder (which opens on Linux, then fails
  -- to read).
  local function readAll(path)
    local f = io.open(path, 'rb')
    if not f then return nil end
    local ok, body = pcall(f.read, f, '*a')
    f:close()
    return ok and body or nil
  end
  local function writeAll(path, body)
    local f = io.open(path, 'wb')
    if not f then return false end
    f:write(body)
    f:close()
    return true
  end
  local function isDir(path)
    local probe = io.open(path .. '/.rm', 'a')
    if not probe then return false end
    probe:close()
    removeFile(path .. '/.rm')
    return true
  end
  -- A rename, or a copy and a delete where a rename is refused.
  local function shiftFile(from, to)
    if os.rename(from, to) then return true end
    local body = readAll(from)
    if not body or not writeAll(to, body) then return false end
    removeFile(from)
    return true
  end
  local done = {}

  -- 1. The data.
  if not isDir(DATA_DIR) and isDir(OLD_DIR .. '/Data') then
    if os.rename(OLD_DIR .. '/Data', DATA_DIR) and isDir(DATA_DIR) then
      done[#done + 1] = 'its Data folder (tracks, cup, garage, settings, results) was moved here'
    else
      makeDirectory(DATA_DIR)
      local copied = 0
      for _, sub in ipairs({ '', '/Race Layout', '/Derby Arena', '/Garage', '/Lap Records',
                             '/results' }) do
        local names = listDirectory(OLD_DIR .. '/Data' .. sub)
        if #names > 0 then makeDirectory(DATA_DIR .. sub) end
        for _, name in ipairs(names) do
          local body = readAll(OLD_DIR .. '/Data' .. sub .. '/' .. name)
          if body and writeAll(DATA_DIR .. sub .. '/' .. name, body) then copied = copied + 1 end
        end
      end
      done[#done + 1] = copied .. ' data file(s) were copied here, the originals kept '
        .. 'in ' .. OLD_DIR .. '/Data'
    end
  end

  -- 2. The old code and client mod.
  local attic = '_attic/PhoenixRM-rename_' .. os.date('%Y-%m-%d_%H-%M-%S')
  local moved = 0
  local oldMain = readAll(OLD_DIR .. '/main.lua')
  if oldMain and oldMain:find('RM_BUILD', 1, true) and oldMain:find('[RaceManager]', 1, true) then
    makeDirectory(attic .. '/Server/RaceManager')
    for _, name in ipairs(listDirectory(OLD_DIR)) do
      if name:lower():match('%.lua$')
          and shiftFile(OLD_DIR .. '/' .. name, attic .. '/Server/RaceManager/' .. name) then
        moved = moved + 1
      end
    end
  end
  local oldClient = readAll(OLD_CLIENT)
  if oldClient and oldClient:find('lua/ge/extensions/raceManager.lua', 1, true) then
    makeDirectory(attic .. '/Client')
    if shiftFile(OLD_CLIENT, attic .. '/Client/RaceManager.zip') then moved = moved + 1 end
  end
  if moved > 0 then
    done[#done + 1] = 'its plugin and client mod (' .. moved .. ' file(s)) were moved to ' .. attic
  end

  if #done == 0 then return end
  local msg = '[PhoenixRM] Found the older install in ' .. OLD_DIR .. ': '
    .. table.concat(done, '; ') .. '.'
  if moved > 0 then
    -- Told to every admin at login until the restart clears it.
    race.oldInstallNote = msg .. ' It was loaded beside this one at this start, so '
      .. 'RESTART THE SERVER once to run only Phoenix Race Manager.'
    print(race.oldInstallNote)
  else
    print(msg)
  end
end

-- ---------------------------------------------------------------------------
-- config.json: the settings file, beside layouts.json
-- ---------------------------------------------------------------------------
-- Read once at boot (written with the built-ins on first run). A key the file
-- omits keeps its built-in value and an unknown key is ignored, so a trimmed
-- file and an upgrade are both safe. Every value is validated: one bad line
-- costs that line, not the boot.
local CONFIG_FILE = LAYOUTS_DIR .. '/config.json'

local function applyConfigTable(data)
  if type(data) ~= 'table' then return 0 end
  local applied = 0
  local function num(key, lo, hi)
    local v = tonumber(data[key])
    if v == nil then return end
    if v < lo or v > hi then
      print(string.format('[PhoenixRM] config.json: %s = %s is outside %s..%s, keeping %s',
        key, tostring(data[key]), tostring(lo), tostring(hi), tostring(CFG[key])))
      return
    end
    CFG[key] = v; applied = applied + 1
  end
  local function bool(key)
    if type(data[key]) ~= 'boolean' then return end
    CFG[key] = data[key]; applied = applied + 1
  end
  local function str(key, allowed)
    local v = data[key]
    if type(v) ~= 'string' or v == '' then return end
    if allowed and not allowed[v] then
      print('[PhoenixRM] config.json: ' .. key .. ' = "' .. v .. '" is not a valid value, ignored')
      return
    end
    CFG[key] = v; applied = applied + 1
  end

  str('adminPassword')
  -- Not str(): empty is how the moderator tier is turned OFF and must be obeyed.
  if type(data.moderatorPassword) == 'string' then
    CFG.moderatorPassword = data.moderatorPassword; applied = applied + 1
  end
  for _, key in ipairs({ 'admins', 'moderators' }) do
    local list = auth.cleanList(data[key], key)
    if list then CFG[key] = list; applied = applied + 1 end
  end
  num('totalLaps', 1, CFG.maxTotalLaps)
  num('maxResets', -1, CFG.maxResetLimit)
  str('resetMode', { inplace = true, checkpoint = true })
  bool('resetRefuel')
  bool('nametags')
  num('countdownFrom', 1, 60)
  num('endDelay', 0, 120)
  num('lapTimeSlack', 0, 60)
  num('finishAfter', 1, 99)
  num('finishTimer', 0, 3600)
  bool('paceLap')
  -- paceGreenAt is bounded below paceArmAt (see the ordering checks below).
  num('paceGreenAt', 1, 100)
  num('paceReadyAt', 1, 2000)
  num('paceGreenNear', 0.5, 1000)
  num('paceGreenFar', 0.5, 1000)
  num('paceArmAt', 20, 1000)
  bool('luckyDog')
  bool('lapsBack')
  bool('blueFlags')
  num('blueFlagRearm', 0, 120)
  num('cautionLastLaps', 0, 50)
  num('gwcAttempts', 0, 10)
  str('cautionMode', { line = true, call = true })
  num('cautionSpeed', 10, 200)
  str('cautionSpeedUnit', { mph = true, kmh = true })
  bool('cautionSpeedWarn')
  bool('cautionSpeedLimiter')
  bool('cautionSpeedLeader')
  num('cautionCatchGap', 10, 200)
  bool('cautionLeaderOnly')
  num('pitSpeed', 10, 200)
  str('pitSpeedUnit', { mph = true, kmh = true })
  bool('pitSpeedLimiter')
  num('pitLaneRadius', 5, 100)
  -- 0 means a heat runs the race distance.
  num('heatLaps', 0, CFG.maxTotalLaps)
  bool('enableCheckpointSkipPenalty')
  num('checkpointSkipWarningsAllowed', 0, 99)
  str('checkpointSkipPenaltyType', { time = true, lift = true, liftAndTime = true })
  num('checkpointSkipPenaltySeconds', 0.5, 300)
  num('checkpointSkipLiftSeconds', 0.5, 30)
  num('checkpointSkipLiftWindow', 5, 300)
  num('checkpointSkipMaxGates', 1, 5)
  str('checkpointSkipPitServe', { off = true, optional = true, required = true })
  num('checkpointSkipPitLaps', 1, 20)
  str('checkpointSkipLiftUnserved', { time = true, black = true })
  num('blackFlagSeconds', 0, 120)
  num('blackFlagLaps', 1, 20)
  num('pitStopsRequired', 0, 10)
  str('pitStopMissed', { dsq = true, time = true })
  num('pitStopPenaltySeconds', 1, 600)
  num('pitWrongStallSeconds', 0, 60)
  num('pitRepairSeconds', 0, 120)
  num('pitTireSeconds', 0, 30)
  num('pitFuelSeconds', 0, 60)
  num('pitFuelTankSeconds', 0, 300)
  num('pitFuelLimit', 0, 2000)
  num('pitTireSetSeconds', 0, 60)
  bool('pitAllowFuel')
  bool('pitAllowTires')
  bool('pitAllowRepair')
  str('pitTireChange', { set = true, pair = true, single = true })
  bool('pitLockPlan')
  bool('tireWear')
  num('tireWearRate', 10, 1000)
  num('tireWearGrip', 50, 99)
  bool('tireWearFlat')
  bool('tireWarmup')
  num('tireWarmupRate', 25, 400)
  num('tireColdGrip', 50, 99)
  bool('tireResetFresh')
  bool('tireBrakeHeat')
  bool('tireHeatWear')
  bool('tireOverheat')
  num('tireHotGrip', 50, 99)
  bool('brakeCooling')
  bool('tireOptOut')
  str('jokerExtra', { dsq = true, time = true })
  num('jokerExtraSeconds', 0, 300)
  bool('jokerLap1')
  bool('freeStart')
  str('jumpStartPenalty', { time = true, joker = true })
  num('jumpStartSeconds', 0, 60)
  bool('resetPenalty')
  num('resetPenaltySeconds', 0, 60)
  str('resetPenaltyServe', { required = true, optional = true, off = true })
  num('resetPenaltyLaps', 1, 20)
  bool('resetPenaltyTail')
  num('resetTailBefore', 0, 60)
  CFG.resetPenaltySeconds   = race.halfStep(CFG.resetPenaltySeconds, 0, 60)
  CFG.resetPenaltyLaps      = math.floor(CFG.resetPenaltyLaps)
  CFG.resetTailBefore       = math.floor(CFG.resetTailBefore)
  CFG.jokerExtraSeconds     = race.halfStep(CFG.jokerExtraSeconds, 0, 300)
  CFG.jumpStartSeconds      = race.halfStep(CFG.jumpStartSeconds, 0, 60)
  CFG.pitStopsRequired      = math.floor(CFG.pitStopsRequired)
  CFG.pitStopPenaltySeconds = race.halfStep(CFG.pitStopPenaltySeconds, 1, 600)
  CFG.pitWrongStallSeconds  = race.halfStep(CFG.pitWrongStallSeconds, 0, 60)
  CFG.pitRepairSeconds      = race.halfStep(CFG.pitRepairSeconds, 0, 120)
  CFG.pitTireSeconds        = race.halfStep(CFG.pitTireSeconds, 0, 30)
  CFG.pitFuelSeconds        = race.halfStep(CFG.pitFuelSeconds, 0, 60)
  CFG.pitFuelTankSeconds    = race.halfStep(CFG.pitFuelTankSeconds, 0, 300)
  CFG.pitFuelLimit          = math.floor(CFG.pitFuelLimit + 0.5)
  CFG.pitTireSetSeconds     = race.halfStep(CFG.pitTireSetSeconds, 0, 60)
  CFG.tireWearRate          = math.floor(CFG.tireWearRate + 0.5)
  CFG.tireWearGrip          = math.floor(CFG.tireWearGrip + 0.5)
  CFG.tireWarmupRate        = math.floor(CFG.tireWarmupRate + 0.5)
  CFG.tireColdGrip          = math.floor(CFG.tireColdGrip + 0.5)
  CFG.tireHotGrip           = math.floor(CFG.tireHotGrip + 0.5)
  -- Whole numbers where a count is meant, and half seconds where a time is.
  CFG.blackFlagSeconds              = math.floor(CFG.blackFlagSeconds)
  CFG.blackFlagLaps                 = math.floor(CFG.blackFlagLaps)
  CFG.checkpointSkipPitLaps         = math.floor(CFG.checkpointSkipPitLaps)
  CFG.checkpointSkipWarningsAllowed = math.floor(CFG.checkpointSkipWarningsAllowed)
  CFG.checkpointSkipLiftWindow      = math.floor(CFG.checkpointSkipLiftWindow)
  CFG.checkpointSkipMaxGates        = math.floor(CFG.checkpointSkipMaxGates)
  CFG.checkpointSkipPenaltySeconds  = race.halfStep(CFG.checkpointSkipPenaltySeconds, 0.5, 300)
  CFG.checkpointSkipLiftSeconds     = race.halfStep(CFG.checkpointSkipLiftSeconds, 0.5, 30)
  num('blueFlagWithin', 0.2, 60)
  num('blueFlagClear', 0.2, 120)
  num('qualiLapLimit', 0, CFG.maxQualiLaps)
  num('qualiTimeLimit', 0, CFG.maxQualiTime)
  num('finalLapGrace', 10, 3600)
  bool('ghostOnReset')
  num('ghostMinSeconds', 0, 120)
  num('ghostMaxSeconds', 0, 300)
  num('holdTolerance', 0.1, 10)
  num('holdCorrectEvery', 0.05, 5)
  bool('readyCheck')
  bool('saveResultsOnServer')
  bool('copyResultsToAdmins')
  bool('lapsInResults')
  str('mapRestart',{ auto = true, watch = true, relaunch = true, exit = true, manual = true })
  num('mapRestartGrace', 10, 3600)
  bool('mapVoting')
  num('mapVotePercent', 1, 100)
  bool('onlineFeatures')
  bool('updateCheck')
  -- owner/name and nothing else: it becomes part of a URL a download job runs.
  if type(data.updateRepo) == 'string' then
    local repo = data.updateRepo
    -- The repo's old names. Every config.json saved before a move or rename
    -- names one, and only GitHub's redirect still reaches it. A fork's own
    -- repo is kept.
    local was = repo:lower()
    if was == 'aosjay13/beamng-race-manager-by-phoenix'
        or was == 'ashes-to-light-studios/phoenix-race-manager-for-beamng' then
      repo = 'Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP'
    end
    if #repo <= 140 and repo:match('^[%w][%w%-]*/[%w%-%._]+$') and not repo:find('..', 1, true) then
      CFG.updateRepo = repo; applied = applied + 1
    else
      print('[PhoenixRM] config.json: updateRepo is not owner/name, ignored')
    end
  end
  -- min above max would ghost nobody: swapped.
  if CFG.ghostMinSeconds > CFG.ghostMaxSeconds then
    print('[PhoenixRM] config.json: ghostMinSeconds is above ghostMaxSeconds; swapping them')
    CFG.ghostMinSeconds, CFG.ghostMaxSeconds = CFG.ghostMaxSeconds, CFG.ghostMinSeconds
  end
  -- The green threshold at or above the arming one fires at the release, so
  -- paceArmAt is pushed clear (not swapped: the numbers mean different things).
  if CFG.paceArmAt <= CFG.paceGreenAt then
    CFG.paceArmAt = CFG.paceGreenAt * 2
    print(string.format('[PhoenixRM] config.json: paceArmAt must be above '
      .. 'paceGreenAt or the green falls at the release; raised it to %.0fm',
      CFG.paceArmAt))
  end
  -- GET READY must come before the green can.
  if CFG.paceGreenFar < CFG.paceGreenNear then
    CFG.paceGreenNear, CFG.paceGreenFar = CFG.paceGreenFar, CFG.paceGreenNear
  end
  if CFG.paceReadyAt < CFG.paceGreenFar then
    CFG.paceReadyAt = CFG.paceGreenFar
    print(string.format('[PhoenixRM] config.json: paceReadyAt is inside the green '
      .. 'zone, so GET READY could come after the green; raised it to %.0fm', CFG.paceReadyAt))
  end
  -- blueFlagClear at or below blueFlagWithin has no hysteresis and strobes:
  -- pushed clear.
  if CFG.blueFlagClear <= CFG.blueFlagWithin then
    CFG.blueFlagClear = CFG.blueFlagWithin * 2
    print(string.format('[PhoenixRM] config.json: blueFlagClear must be above '
      .. 'blueFlagWithin or the flag strobes; raised it to %.1fs',
      CFG.blueFlagClear))
  end
  -- The rules only rules.lua lists (the hit rules).
  for _, s in ipairs(race.rules and race.rules.OWN or {}) do
    local key, lo, hi = s[1], s[3], s[4]
    if s[2] == 'bool' then
      bool(key)
    else
      num(key, lo, hi)
      CFG[key] = s[2] == 'half' and race.halfStep(CFG[key], lo, hi) or math.floor(CFG[key] + 0.5)
    end
  end
  return applied
end

-- What config.json should say, defined once for the writer and the "already
-- this?" test in loadConfigFromDisk (a mismatch would rewrite it every boot).
local function configFileText()
  local t = {
    adminPassword  = CFG.adminPassword,
    -- Written even when empty, so the tier can be found.
    moderatorPassword = CFG.moderatorPassword,
    -- Written even when empty, so the lists can be found.
    admins         = CFG.admins,
    moderators     = CFG.moderators,
    totalLaps      = CFG.totalLaps,
    maxResets      = CFG.maxResets,
    resetMode      = CFG.resetMode,
    resetRefuel    = CFG.resetRefuel,
    nametags       = CFG.nametags,
    countdownFrom  = CFG.countdownFrom,
    endDelay       = CFG.endDelay,
    lapTimeSlack   = CFG.lapTimeSlack,
    finishAfter    = CFG.finishAfter,
    finishTimer    = CFG.finishTimer,
    paceLap        = CFG.paceLap,
    paceGreenAt    = CFG.paceGreenAt,
    paceReadyAt    = CFG.paceReadyAt,
    paceGreenNear  = CFG.paceGreenNear,
    paceGreenFar   = CFG.paceGreenFar,
    paceArmAt      = CFG.paceArmAt,
    luckyDog       = CFG.luckyDog,
    lapsBack       = CFG.lapsBack,
    cautionMode    = CFG.cautionMode,
    cautionSpeed     = CFG.cautionSpeed,
    cautionSpeedUnit = CFG.cautionSpeedUnit,
    cautionSpeedWarn = CFG.cautionSpeedWarn,
    cautionSpeedLimiter = CFG.cautionSpeedLimiter,
    cautionSpeedLeader  = CFG.cautionSpeedLeader,
    cautionCatchGap     = CFG.cautionCatchGap,
    cautionLeaderOnly   = CFG.cautionLeaderOnly,
    pitSpeed         = CFG.pitSpeed,
    pitSpeedUnit     = CFG.pitSpeedUnit,
    pitSpeedLimiter  = CFG.pitSpeedLimiter,
    pitLaneRadius    = CFG.pitLaneRadius,
    cautionLastLaps  = CFG.cautionLastLaps,
    gwcAttempts      = CFG.gwcAttempts,
    heatLaps       = CFG.heatLaps,
    enableCheckpointSkipPenalty   = CFG.enableCheckpointSkipPenalty,
    checkpointSkipWarningsAllowed = CFG.checkpointSkipWarningsAllowed,
    checkpointSkipPenaltyType     = CFG.checkpointSkipPenaltyType,
    checkpointSkipPenaltySeconds  = CFG.checkpointSkipPenaltySeconds,
    checkpointSkipLiftSeconds     = CFG.checkpointSkipLiftSeconds,
    checkpointSkipLiftWindow      = CFG.checkpointSkipLiftWindow,
    checkpointSkipPitServe        = CFG.checkpointSkipPitServe,
    checkpointSkipPitLaps         = CFG.checkpointSkipPitLaps,
    checkpointSkipLiftUnserved    = CFG.checkpointSkipLiftUnserved,
    checkpointSkipMaxGates        = CFG.checkpointSkipMaxGates,
    blackFlagSeconds              = CFG.blackFlagSeconds,
    blackFlagLaps                 = CFG.blackFlagLaps,
    pitStopsRequired      = CFG.pitStopsRequired,
    pitStopMissed         = CFG.pitStopMissed,
    pitStopPenaltySeconds = CFG.pitStopPenaltySeconds,
    pitWrongStallSeconds  = CFG.pitWrongStallSeconds,
    pitRepairSeconds      = CFG.pitRepairSeconds,
    pitTireSeconds        = CFG.pitTireSeconds,
    pitFuelSeconds        = CFG.pitFuelSeconds,
    pitFuelTankSeconds    = CFG.pitFuelTankSeconds,
    pitFuelLimit          = CFG.pitFuelLimit,
    pitTireSetSeconds     = CFG.pitTireSetSeconds,
    pitAllowFuel          = CFG.pitAllowFuel,
    pitAllowTires         = CFG.pitAllowTires,
    pitAllowRepair        = CFG.pitAllowRepair,
    pitTireChange         = CFG.pitTireChange,
    pitLockPlan           = CFG.pitLockPlan,
    tireWear              = CFG.tireWear,
    tireWearRate          = CFG.tireWearRate,
    tireWearGrip          = CFG.tireWearGrip,
    tireWearFlat          = CFG.tireWearFlat,
    tireWarmup            = CFG.tireWarmup,
    tireWarmupRate        = CFG.tireWarmupRate,
    tireColdGrip          = CFG.tireColdGrip,
    tireResetFresh        = CFG.tireResetFresh,
    tireBrakeHeat         = CFG.tireBrakeHeat,
    tireHeatWear          = CFG.tireHeatWear,
    tireOverheat          = CFG.tireOverheat,
    tireHotGrip           = CFG.tireHotGrip,
    brakeCooling          = CFG.brakeCooling,
    tireOptOut            = CFG.tireOptOut,
    jokerExtra            = CFG.jokerExtra,
    jokerExtraSeconds     = CFG.jokerExtraSeconds,
    jokerLap1             = CFG.jokerLap1,
    freeStart             = CFG.freeStart,
    jumpStartPenalty      = CFG.jumpStartPenalty,
    jumpStartSeconds      = CFG.jumpStartSeconds,
    resetPenalty          = CFG.resetPenalty,
    resetPenaltySeconds   = CFG.resetPenaltySeconds,
    resetPenaltyServe     = CFG.resetPenaltyServe,
    resetPenaltyLaps      = CFG.resetPenaltyLaps,
    resetPenaltyTail      = CFG.resetPenaltyTail,
    resetTailBefore       = CFG.resetTailBefore,
    blueFlags      = CFG.blueFlags,
    blueFlagWithin = CFG.blueFlagWithin,
    blueFlagClear  = CFG.blueFlagClear,
    blueFlagRearm  = CFG.blueFlagRearm,
    qualiLapLimit  = CFG.qualiLapLimit,
    qualiTimeLimit = CFG.qualiTimeLimit,
    finalLapGrace  = CFG.finalLapGrace,
    ghostOnReset   = CFG.ghostOnReset,
    ghostMinSeconds = CFG.ghostMinSeconds,
    ghostMaxSeconds = CFG.ghostMaxSeconds,
    holdTolerance   = CFG.holdTolerance,
    holdCorrectEvery = CFG.holdCorrectEvery,
    readyCheck      = CFG.readyCheck,
    saveResultsOnServer = CFG.saveResultsOnServer,
    copyResultsToAdmins = CFG.copyResultsToAdmins,
    lapsInResults       = CFG.lapsInResults,
    mapRestart      = CFG.mapRestart,
    mapRestartGrace = CFG.mapRestartGrace,
    mapVoting       = CFG.mapVoting,
    mapVotePercent  = CFG.mapVotePercent,
    onlineFeatures  = CFG.onlineFeatures,
    updateCheck     = CFG.updateCheck,
    updateRepo      = CFG.updateRepo,
  }
  for _, s in ipairs(race.rules and race.rules.OWN or {}) do t[s[1]] = CFG[s[1]] end
  return jsonStringify(t)
end

saveConfigToDisk = function (listsSet)
  ensureLayoutsDir()
  -- The lists are edited by hand while the server runs: a save keeps the edit,
  -- unless the caller has just changed them itself.
  if not listsSet then auth.reloadLists() end
  local f = io.open(CONFIG_FILE, 'w')
  if not f then
    print('[PhoenixRM] Could not write ' .. CONFIG_FILE)
    return false
  end
  f:write(configFileText())
  f:close()
  return true
end

-- Push config.json's values into `race`, which was built before the file was
-- read.
local function applyConfigToRace()
  for _, s in ipairs(race.rules and race.rules.OWN or {}) do race[s[1]] = CFG[s[1]] end
  race.totalLaps      = CFG.totalLaps
  race.maxResets      = CFG.maxResets
  race.resetMode      = CFG.resetMode
  race.resetRefuel    = CFG.resetRefuel
  race.nametags       = CFG.nametags
  race.endDelay       = CFG.endDelay
  race.finishAfter    = math.floor(CFG.finishAfter)
  race.finishTimer    = math.floor(CFG.finishTimer)
  race.paceLap        = CFG.paceLap
  race.luckyDog       = CFG.luckyDog
  race.lapsBack       = CFG.lapsBack
  race.blueFlags      = CFG.blueFlags
  race.cautionMode    = CFG.cautionMode
  race.cautionSpeed     = math.floor(CFG.cautionSpeed + 0.5)
  race.cautionSpeedUnit = CFG.cautionSpeedUnit
  race.cautionSpeedWarn = CFG.cautionSpeedWarn
  race.cautionSpeedLimiter = CFG.cautionSpeedLimiter
  race.cautionSpeedLeader  = CFG.cautionSpeedLeader
  race.cautionCatchGap     = math.floor(CFG.cautionCatchGap + 0.5)
  race.cautionLeaderOnly   = CFG.cautionLeaderOnly
  race.pitSpeed         = math.floor(CFG.pitSpeed + 0.5)
  race.pitSpeedUnit     = CFG.pitSpeedUnit
  race.pitSpeedLimiter  = CFG.pitSpeedLimiter
  race.pitLaneRadius    = math.floor(CFG.pitLaneRadius + 0.5)
  race.cautionLastLaps  = math.floor(CFG.cautionLastLaps)
  race.gwcAttempts      = math.floor(CFG.gwcAttempts)
  race.heatLaps       = CFG.heatLaps
  race.enableCheckpointSkipPenalty   = CFG.enableCheckpointSkipPenalty
  race.checkpointSkipWarningsAllowed = CFG.checkpointSkipWarningsAllowed
  race.checkpointSkipPenaltyType     = CFG.checkpointSkipPenaltyType
  race.checkpointSkipPenaltySeconds  = CFG.checkpointSkipPenaltySeconds
  race.checkpointSkipLiftSeconds     = CFG.checkpointSkipLiftSeconds
  race.checkpointSkipLiftWindow      = CFG.checkpointSkipLiftWindow
  race.checkpointSkipPitServe        = CFG.checkpointSkipPitServe
  race.checkpointSkipPitLaps         = CFG.checkpointSkipPitLaps
  race.checkpointSkipLiftUnserved    = CFG.checkpointSkipLiftUnserved
  race.blackFlagSeconds              = CFG.blackFlagSeconds
  race.blackFlagLaps                 = CFG.blackFlagLaps
  race.pitStopsRequired      = CFG.pitStopsRequired
  race.pitStopMissed         = CFG.pitStopMissed
  race.pitStopPenaltySeconds = CFG.pitStopPenaltySeconds
  race.pitWrongStallSeconds  = CFG.pitWrongStallSeconds
  race.pitRepairSeconds      = CFG.pitRepairSeconds
  race.pitTireSeconds        = CFG.pitTireSeconds
  race.pitFuelSeconds        = CFG.pitFuelSeconds
  race.pitFuelTankSeconds    = CFG.pitFuelTankSeconds
  race.pitFuelLimit          = CFG.pitFuelLimit
  race.pitTireSetSeconds     = CFG.pitTireSetSeconds
  race.pitAllowFuel          = CFG.pitAllowFuel
  race.pitAllowTires         = CFG.pitAllowTires
  race.pitAllowRepair        = CFG.pitAllowRepair
  race.pitTireChange         = CFG.pitTireChange
  race.pitLockPlan           = CFG.pitLockPlan
  race.tireWear              = CFG.tireWear
  race.tireWearRate          = CFG.tireWearRate
  race.tireWearGrip          = CFG.tireWearGrip
  race.tireWearFlat          = CFG.tireWearFlat
  race.tireWarmup            = CFG.tireWarmup
  race.tireWarmupRate        = CFG.tireWarmupRate
  race.tireColdGrip          = CFG.tireColdGrip
  race.tireResetFresh        = CFG.tireResetFresh
  race.tireBrakeHeat         = CFG.tireBrakeHeat
  race.tireHeatWear          = CFG.tireHeatWear
  race.tireOverheat          = CFG.tireOverheat
  race.tireHotGrip           = CFG.tireHotGrip
  race.brakeCooling          = CFG.brakeCooling
  race.tireOptOut            = CFG.tireOptOut
  race.jokerExtra            = CFG.jokerExtra
  race.jokerExtraSeconds     = CFG.jokerExtraSeconds
  race.jokerLap1             = CFG.jokerLap1
  race.freeStart             = CFG.freeStart
  race.jumpStartPenalty      = CFG.jumpStartPenalty
  race.jumpStartSeconds      = CFG.jumpStartSeconds
  race.resetPenalty          = CFG.resetPenalty
  race.resetPenaltySeconds   = CFG.resetPenaltySeconds
  race.resetPenaltyServe     = CFG.resetPenaltyServe
  race.resetPenaltyLaps      = CFG.resetPenaltyLaps
  race.resetPenaltyTail      = CFG.resetPenaltyTail
  race.resetTailBefore       = CFG.resetTailBefore
  race.qualiLapLimit  = CFG.qualiLapLimit
  race.qualiTimeLimit = CFG.qualiTimeLimit
  race.readyCheck     = CFG.readyCheck
  auth.adminPw        = CFG.adminPassword
  auth.modPw          = CFG.moderatorPassword
end

local function loadConfigFromDisk()
  local f = io.open(CONFIG_FILE, 'r')
  if not f then
    -- First run: write the shipped settings as a complete file to edit.
    if saveConfigToDisk() then
      print('[PhoenixRM] Wrote default settings to ' .. CONFIG_FILE)
    end
    return
  end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(jsonParse, text)
  if not ok or type(data) ~= 'table' then
    -- A broken file never stops the boot.
    print('[PhoenixRM] ' .. CONFIG_FILE .. ' could not be read ('
      .. tostring(data) .. '); using built-in defaults')
    return
  end
  local n = applyConfigTable(data)
  -- Rewritten ONCE if not already what we would write: config.json is otherwise
  -- only written on first boot and a password change, so this is how an old file
  -- gains the readable layout and every setting added since. Values are the ones
  -- just loaded. Unknown keys are dropped, and named in the log.
  local unknown = {}
  for k in pairs(data) do
    if CFG[k] == nil then unknown[#unknown + 1] = tostring(k) end
  end
  if #unknown > 0 then
    table.sort(unknown)
    print('[PhoenixRM] config.json: ' .. table.concat(unknown, ', ')
      .. ' are not settings this plugin has; they do nothing and are not kept')
  end
  race.configCount = n
  if text ~= configFileText() then
    if saveConfigToDisk() then
      print('[PhoenixRM] Rewrote ' .. CONFIG_FILE
        .. ' with every setting, laid out to be edited')
    end
  end
end


-- The account lists again, from disk: an edit counts from the next join
-- without a restart. A file that will not read keeps the lists in force.
function auth.reloadLists()
  local f = io.open(CONFIG_FILE, 'r')
  if not f then return end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(jsonParse, text)
  if not ok or type(data) ~= 'table' then return end
  for _, key in ipairs({ 'admins', 'moderators' }) do
    local list = auth.cleanList(data[key], key)
    if list then CFG[key] = list end
  end
end

-- The moderators list as on disk now.
function auth.moderatorNames()
  auth.reloadLists()
  return CFG.moderators
end

-- The admins list as on disk now.
function auth.adminNames()
  auth.reloadLists()
  return CFG.admins
end

-- The file a map's tracks live in, sanitised (a map name comes from a path).
local function layoutFileFor(map)
  local safe = tostring(map or 'unknown'):gsub('[^%w%-_%.]', '_')
  if safe == '' then safe = 'unknown' end
  return LAYOUTS_TRACKS .. '/' .. safe .. '.json'
end

-- Files this process read and PARSED. A save deletes a map file with no layouts
-- in memory, but only one of these: a corrupt file is absent from memory too,
-- and deleting it destroyed a track for good.
local layoutFileParsed = {}

-- Read one map's file. `fallbackMap` (from the filename) only fills an entry
-- with no map of its own.
local function readLayoutFile(path, fallbackMap)
  local f = io.open(path, 'r')
  if not f then return {}, false end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(jsonParse, text)
  if not ok or type(data) ~= 'table' or type(data.layouts) ~= 'table' then
    print('[PhoenixRM] Could not parse ' .. path
      .. ', skipping it. It is LEFT ALONE, layouts in it are not loaded, and it '
      .. 'will not be deleted or overwritten.')
    return {}, false
  end
  local out = {}
  for _, l in ipairs(data.layouts) do
    if type(l) == 'table' and type(l.name) == 'string'
        and type(l.checkpoints) == 'table' and #l.checkpoints > 0 then
      if type(l.map) ~= 'string' or l.map == '' then l.map = fallbackMap end
      if type(l.map) == 'string' and l.map ~= '' then out[#out + 1] = l end
    end
  end
  return out, true
end

-- Every track file in the folder; nil when the folder is MISSING (migrate),
-- {} when empty (the last layout was deleted).
local function readLayoutFolder()
  local names = listDirectory(LAYOUTS_TRACKS)
  if #names == 0 then
    -- Empty or missing? Try to open a file in it.
    local probe = io.open(LAYOUTS_TRACKS .. '/.rm', 'a')
    if not probe then return nil end
    probe:close()
    removeFile(LAYOUTS_TRACKS .. '/.rm')
    return {}
  end
  local out = {}
  for _, name in ipairs(names) do
    local base = name:match('^(.*)%.json$')
    if base then
      local list, parsed = readLayoutFile(LAYOUTS_TRACKS .. '/' .. name, base)
      if parsed then layoutFileParsed[name] = true end
      for _, l in ipairs(list) do
        out[#out + 1] = l
      end
    end
  end
  return out
end

-- The legacy flat file, read only when the folder is not there yet.
local function readLegacyLayouts()
  local f = io.open(LAYOUTS_FILE, 'r')
  if not f then return {} end
  f:close()
  return readLayoutFile(LAYOUTS_FILE, nil)
end

-- Forward declared: a save reads getLayouts, and the first getLayouts saves.
local getLayouts

-- One map's file, written only if it changed, and never in place: to a .tmp,
-- READ BACK (a full disk writes short without raising), then swapped in. A
-- leftover .tmp is a failed write worth keeping. Text mode on both sides: the
-- files keep Windows line endings and the comparison stays exact (mixing 'rb'
-- with 'w' fails it on Windows). Returns 'same', 'wrote', or nil and a message.
local function writeLayoutFile(path, text)
  local cur = io.open(path, 'r')
  if cur then
    local have = cur:read('*a')
    cur:close()
    -- Sorted keys make equal contents equal bytes.
    if have == text then return 'same' end
  end

  local tmp = path .. '.tmp'
  local f, ferr = io.open(tmp, 'w')
  if not f then return nil, tostring(ferr) end
  f:write(text)
  f:close()

  local back = io.open(tmp, 'r')
  local landed = back and back:read('*a') or nil
  if back then back:close() end
  if landed ~= text then
    removeFile(tmp)
    return nil, 'short write to ' .. tmp .. ' (disk full?); ' .. path .. ' left as it was'
  end

  -- os.rename will not replace a file on Windows, so the old one goes first. If
  -- the rename fails the .tmp is KEPT: it is the only good copy.
  removeFile(path)
  local ok, rerr = os.rename(tmp, path)
  if not ok then
    return nil, 'could not put ' .. tmp .. ' in place of ' .. path .. ' ('
      .. tostring(rerr) .. '). The .tmp holds the current layouts; rename it by hand.'
  end
  return 'wrote'
end

local function saveLayoutsToDisk()
  ensureLayoutsDir()
  makeDirectory(LAYOUTS_TRACKS)
  -- Grouped first, so a map with no layouts left shows as an absence.
  local byMap = {}
  for _, l in ipairs(getLayouts()) do
    local m = l.map or 'unknown'
    if not byMap[m] then byMap[m] = {} end
    table.insert(byMap[m], l)
  end
  local failed = nil
  for map, list in pairs(byMap) do
    local path = layoutFileFor(map)
    -- Every map is serialised; only changed ones are written.
    local status, err = writeLayoutFile(path, jsonStringify({
      version = 1, map = map, layouts = list }))
    if not status then
      failed = failed or err
    else
      -- Ours now, so deleting its last layout later removes the file.
      layoutFileParsed[path:match('[^/]+$')] = true
    end
  end
  -- A map whose last layout was deleted loses its file (or the next boot hands
  -- it back), but ONLY files this process parsed or wrote.
  for _, name in ipairs(listDirectory(LAYOUTS_TRACKS)) do
    local base = name:match('^(.*)%.json$')
    if base and layoutFileParsed[name] then
      local live = false
      for map in pairs(byMap) do
        if layoutFileFor(map) == LAYOUTS_TRACKS .. '/' .. name then live = true break end
      end
      if not live then
        removeFile(LAYOUTS_TRACKS .. '/' .. name)
        layoutFileParsed[name] = nil
      end
    end
  end
  if failed then return false, failed end
  return true
end

getLayouts = function ()
  if not layouts then
    local folder = readLayoutFolder()
    if folder then
      layouts = folder   -- counted in onInit's summary line
    else
      -- First boot after the upgrade: split the flat file per map, once.
      layouts = readLegacyLayouts()
      print(string.format('[PhoenixRM] Migrating %d layout(s) from %s into %s/',
        #layouts, LAYOUTS_FILE, LAYOUTS_TRACKS))
      local ok, err = saveLayoutsToDisk()
      if ok then
        print('[PhoenixRM] Migration done. ' .. LAYOUTS_FILE
          .. ' is kept as a backup and is no longer read.')
      else
        print('[PhoenixRM] Migration FAILED (' .. tostring(err)
          .. '); still running from ' .. LAYOUTS_FILE)
      end
    end
  end
  return layouts
end

-- Checkpoints as the editor stores them: position, heading, optional size; the
-- same shape serves start positions.
sanitizeCheckpoints = function (raw)
  if type(raw) ~= 'table' then return nil end
  -- Marker symbols, mirroring marker.KINDS on the client. A symbol missing here
  -- is dropped on save and reloads as the default (marker_test compares the
  -- two). Built inside the function for the locals ceiling: save and load only.
  local MARKER_KINDS = {
    right = true, left = true, up = true, down = true,
    uturn = true, splitRight = true, splitLeft = true, pit = true,
  }
  local out = {}
  for i, cp in ipairs(raw) do
    if type(cp) ~= 'table' then return nil end
    local x, y, z = tonumber(cp.x), tonumber(cp.y), tonumber(cp.z)
    if not (x and y and z) then return nil end
    out[i] = { x = x, y = y, z = z, hx = tonumber(cp.hx) or 0, hy = tonumber(cp.hy) or 1 }
    if tonumber(cp.width)  then out[i].width  = tonumber(cp.width)  end
    if tonumber(cp.height) then out[i].height = tonumber(cp.height) end
    -- Depth: how far the gate drops below its placement point (height rises
    -- above). Independent of height.
    if tonumber(cp.depth) then out[i].depth = tonumber(cp.depth) end
    -- A pit stall's length, or the client resets its size on every load.
    if tonumber(cp.length) then out[i].length = tonumber(cp.length) end
    -- oneWay, only when set.
    if cp.oneWay == true then out[i].oneWay = true end
    -- A marker's symbol: stored, never interpreted, but whitelisted because the
    -- client uses it as a lookup key (an unknown one draws nothing).
    if type(cp.kind) == 'string' and MARKER_KINDS[cp.kind] then
      out[i].kind = cp.kind
    end
  end
  if #out == 0 then return nil end
  return out
end

-- Props: static scenery each client spawns from the layout. Mirrors
-- props.CATALOG on the client (prop_test compares the two). An unknown kind is
-- DROPPED, never defaulted: a cone where a wall was saved is another track.
-- Capped and rounded to the centimeter: a whole layout is one BeamMP event.
function race.sanitizeProps(raw)
  if type(raw) ~= 'table' then return nil end
  local KINDS = {
    cone = true, bollard = true, barrel = true, cushion = true,
    jersey = true, jerseyEnd = true, roadBarrier = true, plastic = true,
    plasticRed = true, block = true, crate = true, arrowBoard = true,
    signLeft = true, signRight = true, chevron = true, chevron3 = true,
    cornerLeft = true, cornerRight = true, tape = true,
  }
  local MAX = 200
  local function cm(v) return math.floor(v * 100 + 0.5) / 100 end
  local out = {}
  for _, p in ipairs(raw) do
    if #out >= MAX then
      print('[PhoenixRM] Props over the cap of ' .. MAX .. ': the rest were dropped')
      break
    end
    if type(p) == 'table' and type(p.kind) == 'string' and KINDS[p.kind] then
      local x, y, z = tonumber(p.x), tonumber(p.y), tonumber(p.z)
      local hx, hy = tonumber(p.hx) or 0, tonumber(p.hy) or 1
      if x and y and z then
        local len = math.sqrt(hx * hx + hy * hy)
        if len < 1e-6 then hx, hy, len = 0, 1, 1 end
        local e = { kind = p.kind, x = cm(x), y = cm(y), z = cm(z),
                    hx = math.floor(hx / len * 10000 + 0.5) / 10000,
                    hy = math.floor(hy / len * 10000 + 0.5) / 10000 }
        -- Only when switched off: solid is the default.
        if p.solid == false then e.solid = false end
        out[#out + 1] = e
      end
    end
  end
  if #out == 0 then return nil end
  return out
end

-- Branch gates. Rejected, not repaired (a half-loaded layout is not the track
-- that was saved). Every slot is checked against the route length: clamping
-- would arm a gate at another corner. Several may share a slot.
sanitizeBranches = function (raw, slotCount)
  if raw == nil then return nil end
  if type(raw) ~= 'table' then return nil end
  local out = {}
  for i, g in ipairs(raw) do
    if type(g) ~= 'table' then return nil end
    local slot = tonumber(g.slot)
    if not slot then return nil end
    slot = math.floor(slot)
    if slot < 1 or slot > slotCount then return nil end
    local x, y, z = tonumber(g.x), tonumber(g.y), tonumber(g.z)
    if not (x and y and z) then return nil end
    out[i] = {
      slot = slot, x = x, y = y, z = z,
      hx = tonumber(g.hx) or 0, hy = tonumber(g.hy) or 1,
    }
    if tonumber(g.width)  then out[i].width  = tonumber(g.width)  end
    if tonumber(g.height) then out[i].height = tonumber(g.height) end
    if tonumber(g.depth)  then out[i].depth  = tonumber(g.depth)  end
    if g.oneWay == true   then out[i].oneWay = true end
  end
  if #out == 0 then return nil end
  return out
end

-- Sectors: { from, to }, each a checkpoint number or 0 for the start/finish
-- line, which is always the LAST checkpoint and so is never named by number.
-- Display only (each client times its own), but rejected rather than repaired
-- like branch gates: a sector moved to another corner is not the one saved.
-- The cap mirrors TUNE.MAX_SECTORS on the client (sector_test compares them).
function race.sanitizeSectors(raw, gateCount)
  if raw == nil then return nil end
  if type(raw) ~= 'table' then return false end
  local MAX = 20
  local out = {}
  for i, sec in ipairs(raw) do
    if type(sec) ~= 'table' or i > MAX then return false end
    local from, to = tonumber(sec.from), tonumber(sec.to)
    if not (from and to) then return false end
    from, to = math.floor(from), math.floor(to)
    if from < 0 or to < 0 or from >= gateCount or to >= gateCount or from == to then
      return false
    end
    out[i] = { from = from, to = to }
  end
  if #out == 0 then return nil end
  return out
end

-- Only layouts for the map this server is hosting now.
local function layoutsForCurrentMap()
  local map = getCurrentMap()
  local list = {}
  for _, l in ipairs(getLayouts()) do
    if l.map == map then list[#list + 1] = l end
  end
  table.sort(list, function (a, b) return a.name:lower() < b.name:lower() end)
  return list, map
end

-- What this player may see: an admin, every layout; anyone else, those
-- approved for practice and the server's loaded track (it is on everyone's
-- screen anyway). Authoritative: the others never leave the server.
local function layoutsVisibleTo(pid, list)
  -- isAuthenticated, not requireAuth (which would tell a driver their login
  -- lapsed).
  local admin = pid and isAuthenticated(pid)
  local loaded = type(race.layout) == 'table' and tostring(race.layout.name):lower() or nil
  local out = {}
  for _, l in ipairs(list) do
    if admin or l.practice == true or l.name:lower() == loaded then
      -- Props stay out of the list, which carries every layout to every player
      -- in one event; they travel with RM_ApplyLayout. A copy, never the store.
      if type(l.props) == 'table' then
        local v = {}
        for k, val in pairs(l) do v[k] = val end
        v.props, v.propCount = nil, #l.props
        out[#out + 1] = v
      else
        out[#out + 1] = l
      end
    end
  end
  return out
end

local function sendLayoutList(targetPid)
  local all, map = layoutsForCurrentMap()

  -- Broadcast is -1, not nil.
  if targetPid and targetPid ~= -1 then
    local list = layoutsVisibleTo(targetPid, all)
    print(string.format('[PhoenixRM] Sending layout list to %s: %d of %d layout(s), map %s',
      tostring(targetPid), #list, #all, map))
    MP.TriggerClientEvent(targetPid, 'RM_Layouts',
      Util.JsonEncode({ map = map, layouts = list }))
    return
  end

  -- ONE ADDRESSED LIST PER PLAYER, never a broadcast plus a correction: the two
  -- are not ordered, and an admin was left with the driver-visible (empty) list
  -- two saves in three.
  local sent, withheld = 0, 0
  for pid in pairs(onlinePlayers()) do
    local list = layoutsVisibleTo(pid, all)
    if #list < #all then withheld = withheld + 1 end
    MP.TriggerClientEvent(pid, 'RM_Layouts', Util.JsonEncode({ map = map, layouts = list }))
    sent = sent + 1
  end
  print(string.format('[PhoenixRM] Sent the layout list to %d player(s): %d layout(s), '
    .. '%d given the practice-only view, map %s', sent, #all, withheld, map))

  -- KEPT, GUARDED: the old broadcast, for a build where MP.GetPlayers() is empty
  -- with players connected.
  if sent == 0 then
    local safe = layoutsVisibleTo(nil, all)
    print('[PhoenixRM] No players enumerated; falling back to a broadcast of '
      .. #safe .. ' layout(s)')
    MP.TriggerClientEvent(-1, 'RM_Layouts', Util.JsonEncode({ map = map, layouts = safe }))
  end
end

function RM_onRequestLayouts(pid)
  sendLayoutList(pid)
end

-- Approve or withdraw a layout for practice. Allowed mid-session: it changes
-- nothing about the running race.
function RM_onSetLayoutPractice(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data or type(data.name) ~= 'string' then return end

  local list = layoutsForCurrentMap()
  for _, l in ipairs(list) do
    if l.name:lower() == data.name:lower() then
      l.practice = data.practice == true
      local wrote, werr = saveLayoutsToDisk()
      if not wrote then
        print('[PhoenixRM] Failed to write ' .. LAYOUTS_FILE .. ': ' .. tostring(werr))
        return
      end
      sendLayoutList(-1)
      MP.SendChatMessage(pid, string.format('[PhoenixRM] "%s" is %s for practice.',
        l.name, l.practice and 'OPEN' or 'closed'))
      print(string.format('[PhoenixRM] Layout "%s" practice %s by %s',
        l.name, l.practice and 'ENABLED' or 'disabled', MP.GetPlayerName(pid) or pid))
      return
    end
  end
end

-- A driver stopped practising (End Practice, their lap target, a session).
function RM_onPracticeEnd(pid)
  local rec = players[pidKey(pid)]
  if not rec or not rec.practicing then return end
  local wasGhost = rec.practiceGhost
  rec.practicing, rec.practiceGhost = nil, nil
  print(string.format('[PhoenixRM] %s stopped practising', rec.name or pid))
  if wasGhost then broadcastState() end
end

-- Ghosted or solid, changed mid-practice.
function RM_onPracticeGhost(pid, rawData)
  local rec = players[pidKey(pid)]
  if not rec or not rec.practicing then return end
  local ok, data = pcall(Util.JsonDecode, rawData or '')
  if not ok or type(data) ~= 'table' then return end
  local on = data.on == true
  if (rec.practiceGhost == true) == on then return end
  rec.practiceGhost = on
  print(string.format('[PhoenixRM] %s is practising %s', rec.name or pid,
    on and 'ghosted' or 'solid'))
  broadcastState()
end

-- Send the loaded track to one client, or everyone (-1): on join, on a state
-- request and when a grid forms. Idempotent.
function race.sendLayoutTo(target)
  if type(race.layout) ~= 'table' then return false end
  MP.TriggerClientEvent(target or -1, 'RM_ApplyLayout', Util.JsonEncode(race.layout))
  -- Whoever got it is on the server's track now.
  for key, rec in pairs(players) do
    if (target or -1) == -1 or key == pidKey(target) then rec.ownTrack = nil end
  end
  return true
end

-- A DRIVER'S OWN PRACTICE TRACK (rec.ownTrack, a practice load of a layout other
-- than the server's) is kept when the server loads or clears its track; the
-- client offers the new one (practice.serverTrack). A grid, a map switch and
-- Clear Everything still give everyone the server's. `also`: a pid sent it
-- whatever it holds (the admin who pressed Load).
function race.toPublic(event, payload, also)
  local any = false
  for _, rec in pairs(players) do
    if rec.ownTrack then any = true; break end
  end
  local sent = 0
  if any then
    local keyAlso = also and pidKey(also)
    for key in pairs(onlinePlayers()) do
      local rec = players[key]
      if key == keyAlso or not (rec and rec.ownTrack) then
        MP.TriggerClientEvent(key, event, payload)
      end
      sent = sent + 1
    end
  end
  -- Nobody on a track of their own, or nobody enumerated: everyone.
  if sent == 0 then MP.TriggerClientEvent(-1, event, payload) end
end

-- Track purge: drop the layout cache and order every client to clear its gates,
-- on boot and before a new layout is applied.
local function clearTrackState(reason, quiet, spare, also)
  layouts = nil
  race.layout = nil
  -- The track's rules go with it, or the old out lap rides onto the next track.
  race.gridOffLine = false
  race.slotCount   = 0
  race.branches    = {}
  race.jokerGates  = 0
  -- `spare`: drivers on their own practice track keep it (race.toPublic).
  local payload = Util.JsonEncode({ reason = reason or 'clear' })
  if spare then
    race.toPublic('RM_ClearTrack', payload, also)
  else
    MP.TriggerClientEvent(-1, 'RM_ClearTrack', payload)
    for _, rec in pairs(players) do rec.ownTrack = nil end
  end
  -- And the panel: RM_ClearTrack only carries the gates.
  broadcastState()
  if not quiet then print('[PhoenixRM] Track state cleared: ' .. (reason or 'clear')) end
end

-- An explicit full clear (also refreshes everyone's layout list).
function RM_onClearTrackState(pid)
  if not requireAuth(pid) then return end
  clearTrackState('requested by ' .. (MP.GetPlayerName(pid) or pid), nil, true)
  -- Cleared on purpose: a restart does not bring it back.
  if race.practiceRemember then race.practiceRemember(nil) end
  sendLayoutList(-1)
end

-- Nothing loaded: no race track and no derby arena, one press. The derby is
-- cleared through its own global RM_* handlers (the `derby` local is declared
-- far below and would be a nil global here). Refused mid-session.
function RM_onClearEverything(pid)
  if not requireAuth(pid) then return end
  if sessionUnderWay() then
    MP.SendChatMessage(pid, '[PhoenixRM] Not while a session is running: end it first.')
    return
  end
  local who = MP.GetPlayerName(pid) or pid
  clearTrackState('cleared by ' .. who)
  if race.practiceRemember then race.practiceRemember(nil) end
  sendLayoutList(-1)
  -- An empty boundary and start grid; the derby's settings are left alone, and
  -- each handler refuses on its own during a running derby.
  RM_onDerbyClearBoundary(pid)
  RM_onDerbyClearStarts(pid)
  local msg = '[PhoenixRM] Everything cleared by ' .. who
    .. ': no race track and no derby arena are loaded.'
  MP.SendChatMessage(-1, msg)
  print(msg)
end

-- A layout entry from a client's payload, every field sanitized. Save and
-- import build theirs here, so a field added to one reaches the other.
-- `existing` carries practice approval through a re-save.
function race.layoutEntry(data, name, map, checkpoints, existing)
  local starts = sanitizeCheckpoints(data.startPositions)
  -- The gate the out lap arms first; nil is CP 1. A sprint has no out lap.
  local first = math.floor(tonumber(data.firstCheckpoint) or 1)
  if first <= 1 or first > #checkpoints or data.pointToPoint == true then first = nil end
  -- The same for a field started in the pit stalls (race.pitFirstGate).
  local pitFirst = math.floor(tonumber(data.pitFirstCheckpoint) or 1)
  if pitFirst <= 1 or pitFirst > #checkpoints or data.pointToPoint == true then pitFirst = nil end
  return {
    name        = name,
    map         = map,
    width       = tonumber(data.width)  or 20,
    height      = tonumber(data.height) or 8,
    depth       = tonumber(data.depth)  or 2,
    checkpoints = checkpoints,
    -- Optional joker route.
    joker       = sanitizeCheckpoints(data.joker),
    startPositions = starts,
    -- Optional pit stalls: an area, never in lap validation.
    pits         = sanitizeCheckpoints(data.pits),
    -- The pit lane's entry and exit gates (arrays: a lane may have several ways
    -- in). Optional signs: the client draws stalls by distance from the car.
    pitEntry     = sanitizeCheckpoints(data.pitEntry),
    pitExit      = sanitizeCheckpoints(data.pitExit),
    markers      = sanitizeCheckpoints(data.markers),
    props        = race.sanitizeProps(data.props),
    pointToPoint = data.pointToPoint == true,
    -- Filed under Drag Strip in the Layouts menu. A circuit cannot be one.
    drag         = data.pointToPoint == true and data.drag == true,
    -- Approved for practice? Opt-in, default false (a track mid-build must not go
    -- public), and carried through a re-save so editing never revokes it.
    practice     = (data.practice == true) or (existing ~= nil and existing.practice == true),
    -- Optional branch gates, validated against the route length.
    branches     = sanitizeBranches(data.branches, #checkpoints),
    -- Grid off the S/F line (see outLapOwed). A first checkpoint says so too,
    -- or it would be saved on a track that never runs an out lap.
    gridOffLine  = data.gridOffLine == true or (first ~= nil and starts ~= nil and #starts > 0),
    firstCheckpoint = first,
    pitFirstCheckpoint = pitFirst,
    -- Optional sectors; false (malformed) is turned away just below.
    sectors      = race.sanitizeSectors(data.sectors, #checkpoints),
    -- The recorded track map (RM_SaveOutline): the lap, and the extra routes
    -- (pit lane, joker, branches). A save that brings none keeps the stored
    -- ones; a branch route whose checkpoint is gone is dropped.
    outline      = race.sanitizeOutline(data.outline) or (existing ~= nil and existing.outline) or nil,
    paths        = race.sanitizePaths(data.paths, #checkpoints)
      or (existing ~= nil and race.sanitizePaths(existing.paths, #checkpoints)) or nil,
  }
end

-- THE TRACK MAP (client trackmap.lua): x, y pairs flattened, a tenth of a
-- meter. nil unless every value checks out. A lap takes three points, an extra
-- route two.
race.OUTLINE_MAX = 1200   -- numbers, so 600 points
function race.sanitizeOutline(v, least)
  if type(v) ~= 'table' then return nil end
  local n = #v
  if n < (least or 6) or n > race.OUTLINE_MAX or n % 2 ~= 0 then return nil end
  local out = {}
  for i = 1, n do
    local x = tonumber(v[i])
    if not x or x ~= x or math.abs(x) > 100000 then return nil end
    out[i] = math.floor(x * 10 + 0.5) / 10
  end
  return out
end

-- An extra route: { kind = 'pit' | 'joker' | 'branch', points } and, for a
-- branch, the checkpoint it is another way through (slot) and which of that
-- checkpoint's branch gates (alt). One of each per layout.
race.PATH_KINDS = { pit = true, joker = true, branch = true }
race.PATHS_MAX = 40
function race.sanitizePath(p, slots)
  if type(p) ~= 'table' or not race.PATH_KINDS[p.kind] then return nil end
  local pts = race.sanitizeOutline(p.points, 4)
  if not pts then return nil end
  local e = { kind = p.kind, points = pts }
  if p.kind == 'branch' then
    local slot, alt = tonumber(p.slot), tonumber(p.alt)
    if not (slot and alt) then return nil end
    slot, alt = math.floor(slot), math.floor(alt)
    if slot < 1 or slot > slots or alt < 1 or alt > 32 then return nil end
    e.slot, e.alt = slot, alt
  end
  return e
end

function race.pathKey(e)
  return e.kind .. ':' .. tostring(e.slot or '') .. ':' .. tostring(e.alt or '')
end

function race.pathLabel(e)
  if e.kind == 'pit' then return 'pit lane' end
  if e.kind == 'joker' then return 'joker' end
  return 'branch ' .. e.alt .. ' at checkpoint ' .. e.slot
end

function race.sanitizePaths(v, slots)
  if type(v) ~= 'table' then return nil end
  local out, seen = {}, {}
  for _, p in ipairs(v) do
    if #out >= race.PATHS_MAX then break end
    local e = race.sanitizePath(p, slots)
    if e and not seen[race.pathKey(e)] then
      seen[race.pathKey(e)] = true
      out[#out + 1] = e
    end
  end
  if #out == 0 then return nil end
  return out
end

-- The map a broadcast carries once after any of it was recorded for the loaded
-- track (RM_Update `trackOutline`), whole: the lap and every extra. Targeted
-- sends need none: a client without the track is sent RM_ApplyLayout.
function race.outlineWire(targetPid)
  if targetPid ~= nil or not race.outlineDirty then return nil end
  race.outlineDirty = false
  local l = race.layout
  if type(l) ~= 'table' or (type(l.outline) ~= 'table' and type(l.paths) ~= 'table') then return nil end
  return { name = l.name, points = l.outline, paths = l.paths }
end

-- A recorded route for a saved layout on this map: the lap (no kind) or an
-- extra, which replaces the same one. Allowed mid-session: it moves no gate,
-- and the client takes it without re-applying the track.
function RM_onSaveOutline(pid, rawData)
  if not requireAuth(pid) then return end
  local ok, data = pcall(Util.JsonDecode, rawData or '')
  if not ok or type(data) ~= 'table' or type(data.name) ~= 'string' then
    print('[PhoenixRM] RM_SaveOutline rejected: undecodable payload')
    return
  end
  local list, map = layoutsForCurrentMap()
  local l = nil
  for _, e in ipairs(list) do
    if e.name:lower() == data.name:lower() then l = e; break end
  end
  local function badRoute(why)
    print('[PhoenixRM] RM_SaveOutline rejected: ' .. why)
    MP.SendChatMessage(pid, '[PhoenixRM] Map not saved: the recorded route did not check out.')
  end
  local what, count
  if data.kind == nil then
    local outline = race.sanitizeOutline(data.outline)
    if not outline then return badRoute('the lap is malformed or over ' .. race.OUTLINE_MAX .. ' numbers') end
    if not l then
      MP.SendChatMessage(pid, string.format(
        '[PhoenixRM] Map not saved: there is no layout "%s" on this map. Save the layout first.', data.name))
      return
    end
    l.outline = outline
    what, count = 'the lap', #outline / 2
  else
    if not l then
      MP.SendChatMessage(pid, string.format(
        '[PhoenixRM] Map not saved: there is no layout "%s" on this map. Save the layout first.', data.name))
      return
    end
    local path = race.sanitizePath({ kind = data.kind, slot = data.slot, alt = data.alt, points = data.outline },
      #l.checkpoints)
    if not path then return badRoute('a ' .. tostring(data.kind) .. ' route that is malformed or out of range') end
    local paths, key, put = {}, race.pathKey(path), false
    for _, e in ipairs(type(l.paths) == 'table' and l.paths or {}) do
      if race.pathKey(e) == key then
        paths[#paths + 1] = path
        put = true
      else
        paths[#paths + 1] = e
      end
    end
    if not put then
      if #paths >= race.PATHS_MAX then return badRoute('over ' .. race.PATHS_MAX .. ' extra routes') end
      paths[#paths + 1] = path
    end
    l.paths = paths
    what, count = 'the ' .. race.pathLabel(path), #path.points / 2
  end
  local wrote, werr = saveLayoutsToDisk()
  if not wrote then
    print('[PhoenixRM] Failed to write ' .. LAYOUTS_FILE .. ': ' .. tostring(werr))
    return
  end
  sendLayoutList(-1)
  -- The loaded track is a table of its own once the cache reloads: matched by
  -- name.
  local live = race.layout
  if type(live) == 'table' and live.map == map and type(live.name) == 'string'
      and live.name:lower() == l.name:lower() then
    live.outline, live.paths = l.outline, l.paths
    race.outlineDirty = true
    broadcastState()
  end
  MP.SendChatMessage(pid, string.format('[PhoenixRM] Map: %s saved for "%s" (%d points).',
    what, l.name, count))
  print(string.format('[PhoenixRM] Map for "%s" on %s: %s recorded by %s, %d points',
    l.name, map, what, MP.GetPlayerName(pid) or pid, count))
end

-- Save the client's bundle as a named layout for this map; the same name
-- overwrites. Every rejection is logged.
function RM_onSaveLayout(pid, rawData)
  if not requireAuth(pid) then return end
  print(string.format('[PhoenixRM] RM_SaveLayout from %s: %s byte(s)',
    MP.GetPlayerName(pid) or pid, type(rawData) == 'string' and #rawData or 'non-string'))
  if type(rawData) ~= 'string' or rawData == '' then
    print('[PhoenixRM] Save rejected: empty payload')
    return
  end
  local ok, data = pcall(Util.JsonDecode, rawData)
  if not ok or type(data) ~= 'table' then
    print('[PhoenixRM] Save rejected: JSON decode failed (' .. tostring(data) .. ')')
    return
  end

  local name = type(data.name) == 'string'
    and data.name:gsub('^%s+', ''):gsub('%s+$', ''):sub(1, MAX_LAYOUT_NAME) or ''
  local checkpoints = sanitizeCheckpoints(data.checkpoints)
  if name == '' then
    print('[PhoenixRM] Save rejected: missing/empty layout name')
    return
  end
  if not checkpoints then
    print('[PhoenixRM] Save rejected: checkpoint array missing or malformed')
    return
  end

  local map = getCurrentMap()
  -- What is stored under this name already, for the silent-drop guard below.
  local existing = nil
  for _, l in ipairs(getLayouts()) do
    if l.map == map and l.name:lower() == name:lower() then existing = l; break end
  end
  local entry = race.layoutEntry(data, name, map, checkpoints, existing)
  local starts = entry.startPositions
  -- A branch array sent but invalid rejects the save.
  if data.branches ~= nil and not entry.branches then
    print('[PhoenixRM] Save rejected: branch gates malformed '
      .. '(bad or out-of-range checkpoint number, or bad coordinates)')
    return
  end
  if entry.sectors == false then
    print('[PhoenixRM] Save rejected: sectors malformed (a checkpoint number '
      .. 'out of range, one starting and ending at the same gate, or over 20)')
    MP.SendChatMessage(pid, '[PhoenixRM] Save refused: the sectors do not fit this route.')
    return
  end
  -- THE SILENT-DROP GUARD: a save writes what the client holds, so a client path
  -- that empties one section turns a same-name save into data loss. Emptying a
  -- WHOLE section the stored layout has is held for the admin to confirm
  -- (RM_SaveHeld, then confirmDrop).
  if existing and data.confirmDrop ~= true then
    local function had(t) return type(t) == 'table' and #t or 0 end
    local lost = {}
    local function checkSection(key, before, after)
      if before > 0 and after == 0 then lost[key] = before end
    end
    checkSection('joker',          had(existing.joker),          entry.joker and #entry.joker or 0)
    checkSection('pits',           had(existing.pits),           entry.pits and #entry.pits or 0)
    checkSection('pitEntry',       had(existing.pitEntry),       entry.pitEntry and #entry.pitEntry or 0)
    checkSection('pitExit',        had(existing.pitExit),        entry.pitExit and #entry.pitExit or 0)
    checkSection('startPositions', had(existing.startPositions), starts and #starts or 0)
    checkSection('branches',       had(existing.branches),       entry.branches and #entry.branches or 0)
    checkSection('markers',        had(existing.markers),        entry.markers and #entry.markers or 0)
    -- A client from before props sends none at all.
    checkSection('props',          had(existing.props),          entry.props and #entry.props or 0)
    -- Nor from before sectors.
    checkSection('sectors',        had(existing.sectors),        entry.sectors and #entry.sectors or 0)
    if next(lost) then
      local parts = {}
      for k, n in pairs(lost) do parts[#parts + 1] = n .. ' ' .. k end
      table.sort(parts)
      print('[PhoenixRM] Save held back: overwriting "' .. name .. '" would drop '
        .. table.concat(parts, ', ') .. ' -- waiting for the admin to confirm')
      MP.TriggerClientEvent(pid, 'RM_SaveHeld', Util.JsonEncode({ name = name, lost = lost }))
      return
    end
  end

  -- Saving tells the server this track's grid size.
  race.startSlots = starts and #starts or 0
  broadcastState()
  local all = getLayouts()
  local replaced = false
  for i, l in ipairs(all) do
    if l.map == map and l.name:lower() == name:lower() then
      all[i] = entry
      replaced = true
      break
    end
  end
  if not replaced then all[#all + 1] = entry end

  local wrote, werr = saveLayoutsToDisk()
  if not wrote then
    print('[PhoenixRM] Failed to write ' .. LAYOUTS_FILE .. ': ' .. tostring(werr))
    return
  end
  local msg = string.format('[PhoenixRM] Layout "%s" (%d gates%s%s%s, %s) %s by %s',
    name, #checkpoints,
    entry.joker and (' + ' .. #entry.joker .. ' joker gates') or '',
    starts and (' + ' .. #starts .. ' start positions') or '',
    entry.props and (' + ' .. #entry.props .. ' props') or '',
    map, replaced and 'updated' or 'saved', MP.GetPlayerName(pid) or pid)
  MP.SendChatMessage(-1, msg)
  print(msg)
  sendLayoutList(-1)
end

-- SHARED LAYOUT FILES. Export sends the admin full copies, props included
-- (the layout list leaves them out), one event per layout. Import ADDS and
-- never replaces: a layout identical to one already here is skipped, and a
-- different one under a taken name is saved as "Name (2)".

-- The same gates in the same places, the same kind of track.
function race.sameTrack(a, b)
  if type(a) ~= 'table' or type(b) ~= 'table' then return false end
  if (a.pointToPoint == true) ~= (b.pointToPoint == true) then return false end
  local ca, cb = a.checkpoints, b.checkpoints
  if type(ca) ~= 'table' or type(cb) ~= 'table' or #ca ~= #cb then return false end
  for i = 1, #ca do
    for _, k in ipairs({ 'x', 'y', 'z' }) do
      if math.abs((tonumber(ca[i][k]) or 0) - (tonumber(cb[i][k]) or 0)) > 0.05 then return false end
    end
  end
  return true
end

function RM_onExportLayouts(pid, rawData)
  if not requireAuth(pid) then return end
  local ok, data = pcall(Util.JsonDecode, rawData or '')
  if not ok or type(data) ~= 'table' or type(data.names) ~= 'table' then return end
  local wanted = {}
  for i, n in ipairs(data.names) do
    if i > 500 then break end
    if type(n) == 'string' then wanted[n:lower()] = true end
  end
  local list, map = layoutsForCurrentMap()
  local out = {}
  for _, l in ipairs(list) do
    if wanted[l.name:lower()] then out[#out + 1] = l end
  end
  if #out == 0 then
    MP.SendChatMessage(pid, '[PhoenixRM] None of those layouts are on this map.')
    return
  end
  for i, l in ipairs(out) do
    MP.TriggerClientEvent(pid, 'RM_LayoutExport',
      Util.JsonEncode({ map = map, index = i, total = #out, layout = l }))
  end
  print(string.format('[PhoenixRM] Sent %d layout(s) on %s to %s to export',
    #out, map, tostring(MP.GetPlayerName(pid) or pid)))
end

-- One layout of an import, `index` of `total`; the summary goes out after the
-- last. Only for the map the server is on.
function RM_onImportLayout(pid, rawData)
  if not requireAuth(pid) then return end
  local ok, data = pcall(Util.JsonDecode, rawData or '')
  if not ok or type(data) ~= 'table' or type(data.layout) ~= 'table' then return end
  race.imports = race.imports or {}
  local rec = race.imports[pid]
  if not rec or tonumber(data.index) == 1 then
    rec = { added = 0, renamed = {}, same = 0, failed = 0 }
    race.imports[pid] = rec
  end
  local map = getCurrentMap()
  local l = data.layout
  local base = type(l.name) == 'string'
    and l.name:gsub('^%s+', ''):gsub('%s+$', ''):sub(1, MAX_LAYOUT_NAME) or ''
  local checkpoints = sanitizeCheckpoints(l.checkpoints)
  local entry, why = nil, 'no name or no checkpoints'
  if type(data.map) ~= 'string' or data.map:lower() ~= map:lower() then
    why = 'it is for ' .. tostring(data.map) .. ', and the server is on ' .. map
  elseif base ~= '' and checkpoints and #checkpoints > 0 then
    entry = race.layoutEntry(l, base, map, checkpoints, nil)
    -- Never open for practice on arrival, whatever the payload says.
    entry.practice = false
    if (l.branches ~= nil and not entry.branches) or entry.sectors == false then
      entry, why = nil, 'its branch gates or sectors do not fit its route'
    end
  end

  if entry then
    local taken = {}
    for _, e in ipairs(getLayouts()) do
      if e.map == map then taken[e.name:lower()] = e end
    end
    local name, n = base, 1
    while taken[name:lower()] and not race.sameTrack(taken[name:lower()], entry) and n < 1000 do
      n = n + 1
      local tag = ' (' .. n .. ')'
      name = base:sub(1, MAX_LAYOUT_NAME - #tag) .. tag
    end
    if taken[name:lower()] then
      rec.same = rec.same + 1
      print(string.format('[PhoenixRM] Import: "%s" is already here as "%s", skipped', base, name))
    else
      entry.name = name
      local all = getLayouts()
      all[#all + 1] = entry
      local wrote, werr = saveLayoutsToDisk()
      if wrote then
        rec.added = rec.added + 1
        if name ~= base then rec.renamed[#rec.renamed + 1] = '"' .. base .. '" as "' .. name .. '"' end
        print(string.format('[PhoenixRM] Import: "%s" saved on %s (%d gates)', name, map, #checkpoints))
      else
        all[#all] = nil
        rec.failed = rec.failed + 1
        print('[PhoenixRM] Import: failed to write ' .. LAYOUTS_FILE .. ': ' .. tostring(werr))
      end
    end
  else
    rec.failed = rec.failed + 1
    print(string.format('[PhoenixRM] Import of "%s" refused: %s', base, why))
  end

  local index, total = tonumber(data.index), tonumber(data.total)
  if not index or not total or index >= total then
    race.imports[pid] = nil
    local who = tostring(MP.GetPlayerName(pid) or pid)
    local msg = string.format('[PhoenixRM] %d layout(s) imported on %s by %s', rec.added, map, who)
    if #rec.renamed > 0 then msg = msg .. ', name taken so saved as: ' .. table.concat(rec.renamed, ', ') end
    if rec.same > 0 then msg = msg .. string.format('. %d already here, skipped', rec.same) end
    if rec.failed > 0 then msg = msg .. string.format('. %d refused (see the server log)', rec.failed) end
    MP.SendChatMessage(-1, msg .. '.')
    print(msg)
    if rec.added > 0 then sendLayoutList(-1) end
  end
end

-- Show the field a flag, while a session runs; announced in chat too.
function RM_onSetFlag(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  local want = tostring(data.flag or '')
  if want ~= 'green' and want ~= 'yellow' and want ~= 'red' then return end
  if not sessionUnderWay() then
    MP.SendChatMessage(pid, '[PhoenixRM] No session is running, so there is nothing to flag.')
    return
  end
  -- LIFTING A RED IS NOT A GREEN: checked first, the field goes back to the pace
  -- lap or caution it was under; the green or restart is called separately.
  -- A manual green otherwise ends a pace lap (no timeout needed: the marshal can
  -- see the track) through dropGreenFlag.
  -- A caution still being raced back to counts: lifting a red under one once
  -- went green and left it armed, so the leader's crossing froze the board
  -- under a green flag.
  if want == 'green' and race.flag == 'red'
      and (race.pacing or race.caution or race.cautionPending) then
    race.flag = 'yellow'
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] The red is lifted and the clock runs again: %s. By %s.',
      race.pacing and 'the PACE LAP resumes, hold position'
        or race.cautionPending and 'the CAUTION is still out, race back to the line'
        or 'the race is STILL UNDER CAUTION, hold your position',
      tostring(MP.GetPlayerName(pid) or pid)))
    print('[PhoenixRM] Red lifted back to '
      .. (race.pacing and 'the pace lap' or 'the caution') .. ' by '
      .. tostring(MP.GetPlayerName(pid) or pid))
    broadcastState()
    return
  end
  if want == 'green' and race.pacing then
    dropGreenFlag('green called by ' .. tostring(MP.GetPlayerName(pid) or pid))
    return
  end
  -- A green on a neutralised race IS the restart, through restartRace, or the
  -- order would stay frozen. Kept for chat commands and older clients (the
  -- panel offers Restart instead).
  if want == 'green' and race.caution then
    restartRace('green flag called by ' .. tostring(MP.GetPlayerName(pid) or pid))
    return
  end
  -- A green before the leader made the caution official WITHDRAWS it: nothing
  -- was frozen and no lap ran under it, so it is not counted either. Left
  -- armed, the leader's crossing would freeze the board under a green flag.
  if want == 'green' and race.cautionPending then
    race.cautionPending = false
    race.cautionCount   = math.max(race.cautionCount - 1, 0)
    race.resetCautionWithdrawn()
  end
  if want == race.flag then return end
  local who = MP.GetPlayerName(pid) or pid
  local wasRed = race.flag == 'red'
  race.flag = want
  if want == 'red' then
    MP.SendChatMessage(-1, '[PhoenixRM] RED FLAG: stop where you are and wait. '
      .. 'The session is still running; the race clock is stopped until the red '
      .. 'is lifted. By ' .. who .. '.')
  elseif want == 'yellow' then
    -- NOT a caution (RM_onCaution is): a hazard pointed at, nothing frozen.
    -- It once said "race back to the line", which is the caution's instruction.
    MP.SendChatMessage(-1, '[PhoenixRM] YELLOW FLAG: hazard on track, take care. '
      .. (wasRed and 'The race clock is running again. ' or '') .. 'By ' .. who .. '.')
  else
    MP.SendChatMessage(-1, '[PhoenixRM] GREEN FLAG: racing. '
      .. (wasRed and 'The race clock is running again. ' or '') .. 'By ' .. who .. '.')
  end
  print('[PhoenixRM] Flag set to ' .. want .. ' by ' .. tostring(who))
  broadcastState()
end

-- Delete a saved layout (this map only); refused mid-session. A loaded one is
-- forgotten too. ADMIN ONLY: an evening's work with no undo.
function RM_onDeleteLayout(pid, rawData)
  if not auth.requireFull(pid) then return end
  if sessionUnderWay() then
    MP.SendChatMessage(pid, '[PhoenixRM] Cannot delete a layout while a session is under way.')
    return
  end
  if type(rawData) ~= 'string' or rawData == '' then return end
  local ok, data = pcall(Util.JsonDecode, rawData)
  if not ok or type(data) ~= 'table' or type(data.name) ~= 'string' then return end

  local map = getCurrentMap()
  local all = getLayouts()
  for i, l in ipairs(all) do
    if l.map == map and l.name:lower() == data.name:lower() then
      local gone = l.name
      table.remove(all, i)
      local wrote, werr = saveLayoutsToDisk()
      if not wrote then
        print('[PhoenixRM] Failed to write ' .. LAYOUTS_FILE .. ': ' .. tostring(werr))
        return
      end
      -- By name, not identity: a public load drops the cache (clearTrackState),
      -- so race.layout is never this table and the loaded track stayed loaded.
      if type(race.layout) == 'table' and race.layout.map == map
         and tostring(race.layout.name):lower() == gone:lower() then
        race.layout = nil
        clearTrackState('deleted the loaded layout "' .. gone .. '"', nil, true)
        if race.practiceRemember then race.practiceRemember(nil) end
      end
      local msg = string.format('[PhoenixRM] Layout "%s" deleted on %s by %s',
        gone, map, MP.GetPlayerName(pid) or pid)
      MP.SendChatMessage(-1, msg)
      print(msg)
      sendLayoutList(-1)
      return
    end
  end
  print(string.format('[PhoenixRM] Delete failed: no layout "%s" for map %s', data.name, map))
end

-- The PUBLIC load: the server's raced track, broadcast to everybody. Also the
-- boot restore (practice.lua). Purge first, so no gate of the previous layout
-- survives.
function race.loadPublic(l, byPid)
  clearTrackState('loading layout "' .. l.name .. '"', nil, true, byPid)
  -- The saved grid is the session's grid, and the hold is judged against it.
  race.startSlots = (type(l.startPositions) == 'table') and #l.startPositions or 0
  race.startPositions = (type(l.startPositions) == 'table') and l.startPositions or {}
  race.pointToPoint = l.pointToPoint == true
  race.dragStrip    = race.pointToPoint and l.drag == true
  -- Branch gates and the grid's relation to the line arrive with the track.
  race.branches    = (type(l.branches) == 'table') and l.branches or {}
  race.gridOffLine = l.gridOffLine == true
  race.slotCount   = #l.checkpoints
  -- The joker follows the loaded track (no route would disqualify the field).
  race.jokerGates  = (type(l.joker) == 'table') and #l.joker or 0
  if race.jokerGates == 0 and race.jokerEnabled then
    race.jokerEnabled = false
    MP.SendChatMessage(-1, '[PhoenixRM] Joker lap switched off: "' .. l.name
      .. '" has no Joker Route.')
    print('[PhoenixRM] Joker lap auto-disabled: the loaded track has no joker gates')
  end
  -- ...and the pace lap on a sprint stage (as RM_onSetPointToPoint).
  if race.pointToPoint and race.paceLap then
    race.paceLap = false
    MP.SendChatMessage(-1, '[PhoenixRM] Pace lap switched off: "' .. l.name
      .. '" is a sprint stage, driven once, with no lap to form up on.')
    print('[PhoenixRM] Pace lap auto-disabled: the loaded track is point-to-point')
  end
  race.layout = l
  if race.practiceRemember then race.practiceRemember(l.name) end
  print(string.format('[PhoenixRM] Broadcasting RM_ApplyLayout: "%s", %d checkpoint(s), %d start position(s), width %s',
    l.name, #l.checkpoints, race.startSlots, tostring(l.width)))
  race.toPublic('RM_ApplyLayout', Util.JsonEncode(l), byPid)
  -- On the server's track now: the admin who loaded it, and a driver whose own
  -- pick was this layout.
  for key, rec in pairs(players) do
    if (byPid and key == pidKey(byPid))
       or (rec.ownTrack and rec.ownTrack:lower() == l.name:lower()) then
      rec.ownTrack = nil
    end
  end
  -- A driver's practice list carries the server's track (layoutsVisibleTo).
  sendLayoutList(-1)
  -- And the panel: all of the above is session state, and RM_Tick does not
  -- push while waiting (the "click Load Layout twice" bug).
  broadcastState()
end

-- Load a saved layout, in one of three senses:
--   forPractice   any player, approved layouts, no session: targeted. With
--                 `auto`, picked in the list: the track only, for auto practice
--   forEditing    PRIVATE to the admin who asked; no server state moves, so two
--                 admins can build on one map at once
--   neither       PUBLIC: the server's raced track, broadcast to everybody
-- Locked during a session (practice has its own, stricter rule).
function RM_onLoadLayout(pid, rawData)
  if type(rawData) ~= 'string' or rawData == '' then return end
  local ok, data = pcall(Util.JsonDecode, rawData)
  if not ok or type(data) ~= 'table' or type(data.name) ~= 'string' then return end
  -- A practice load is the one any player may send: the admin guard runs after
  -- the payload is known.
  if data.forPractice ~= true then
    if not requireAuth(pid) then return end
    if sessionUnderWay() then return end
  end

  local list, map = layoutsForCurrentMap()
  for _, l in ipairs(list) do
    if l.name:lower() == data.name:lower() then
      -- PRACTICE: targeted, returns before any race.* field is touched. The
      -- approval is re-checked here; a client can ask for any name.
      if data.forPractice == true then
        -- The server's own track is on everyone's screen, approved or not:
        -- a driver may go back to it, or practise on it.
        local public = type(race.layout) == 'table'
          and tostring(race.layout.name):lower() == l.name:lower()
        if l.practice ~= true and not public then
          MP.SendChatMessage(pid, string.format(
            '[PhoenixRM] "%s" is not open for practice.', l.name))
          return
        end
        -- WAITING only: the grid phase is not "under way", and reloading a
        -- driver's gates on the grid would take the race from them. A derby or
        -- drag pass counts as a session too.
        if race.phase ~= 'waiting' or race.derbyUnderWay() or race.dragUnderWay() then
          MP.SendChatMessage(pid,
            '[PhoenixRM] Practice is for between sessions.')
          return
        end
        MP.TriggerClientEvent(pid, 'RM_ClearTrack', Util.JsonEncode({
          reason = 'loading "' .. l.name .. '" to practice on',
        }))
        MP.TriggerClientEvent(pid, 'RM_ApplyLayout', Util.JsonEncode(l))
        -- Kept over a public load (race.toPublic) unless it is the public one.
        local rec = ensurePlayer(pid)
        if rec then rec.ownTrack = (not public) and l.name or nil end
        -- No run, no roster entry, no chat: the client times it on its own and
        -- the panel says so. Start Practice sends this load without `auto`.
        if data.auto == true then
          print(string.format('[PhoenixRM] Practice layout "%s" picked by %s (auto practice)',
            l.name, MP.GetPlayerName(pid) or pid))
          return
        end
        MP.TriggerClientEvent(pid, 'RM_Practice', Util.JsonEncode({
          on = true, layout = l.name,
        }))
        -- For race.practiceRoster; ghosted only on an explicit true.
        if rec then
          rec.practicing    = l.name
          rec.practiceGhost = data.ghost == true
        end
        -- A drag strip practises as solo passes (client drag.lua), not laps.
        -- A circuit's best lap goes on its practice board (records.lua).
        MP.SendChatMessage(pid, string.format(l.pointToPoint == true
          and '[PhoenixRM] Practising on "%s". Your %s timed for you only, and count for nothing.'
          or '[PhoenixRM] Practising on "%s". Your best lap goes on its practice board under Records.',
          l.name, l.drag == true and 'passes are' or 'laps are'))
        print(string.format('[PhoenixRM] Practice layout "%s" loaded by %s (%s)',
          l.name, MP.GetPlayerName(pid) or pid,
          (rec and rec.practiceGhost) and 'ghosted' or 'solid'))
        broadcastState()
        return
      end
      -- PRIVATE LOAD: targeted purge and apply, returning before any race.* field
      -- moves, so another admin's session notices nothing.
      if data.forEditing == true then
        MP.TriggerClientEvent(pid, 'RM_ClearTrack', Util.JsonEncode({
          reason = 'opening "' .. l.name .. '" in the editor',
        }))
        MP.TriggerClientEvent(pid, 'RM_ApplyLayout', Util.JsonEncode(l))
        MP.SendChatMessage(pid, string.format(
          '[PhoenixRM] "%s" is open in your editor only. Nobody else has it: '
          .. 'press Load Layout when you want the server on it.', l.name))
        print(string.format(
          '[PhoenixRM] Layout "%s" opened for editing by %s (private, %d gates)',
          l.name, MP.GetPlayerName(pid) or pid, #l.checkpoints))
        return
      end

      race.loadPublic(l, pid)
      local msg = string.format('[PhoenixRM] Layout "%s" loaded on %s by %s (%d gates, %d start positions)',
        l.name, map, MP.GetPlayerName(pid) or pid, #l.checkpoints, race.startSlots)
      MP.SendChatMessage(-1, msg)
      print(msg)
      return
    end
  end
  print(string.format('[PhoenixRM] Load failed: no layout "%s" for map %s', data.name, map))
end

-- ---------------------------------------------------------------------------
-- Module 4: vehicle & setup locking (the Garage List)
-- ---------------------------------------------------------------------------
-- An admin drives a car and presses Whitelist; the client captures its exact
-- configuration (model, parts, tuning) as a signature. Enforcement, since the
-- server cannot inspect vehicles:
--   1. onVehicleSpawn / onVehicleEdited: a MODEL not on the list ("jbm") is
--      cancelled before it exists for anyone.
--   2. RM_VehicleConfig: a signature not on the list has its car removed.
-- NOBODY IS EXEMPT: lists are built with Enforcing off, and an empty list never
-- enforces.
local GARAGE_FILE        = LAYOUTS_DIR .. '/garage.json'
local MAX_GARAGE_ENTRIES = 60
local MAX_SIG_LENGTH     = 4000
-- The stored car (parts and tuning) so any machine can spawn an entry, capped
-- on its encoded size (about 6 KB is typical) so a client cannot fill the disk.
local MAX_CFG_LENGTH     = 32000

-- A capture's configuration and its encoded length, or nil. Length 0 means
-- "not measured" and passes: a config that will not encode never reaches disk.
local function garageConfigOf(raw)
  if type(raw) ~= 'table' or type(raw.parts) ~= 'table' then return nil, 0 end
  if next(raw.parts) == nil then return nil, 0 end
  local ok, text = pcall(Util.JsonEncode, raw)
  if not ok then return nil, 0 end
  return raw, (type(text) == 'string') and #text or 0
end

local garage = {
  enforce = false,   -- master switch for the whole rule
  -- How much of a car is matched:
  --   'model'  the model only; parts, tuning and paint free
  --   'parts'  model + parts; tuning and paint free (the default)
  --   'strict' model + parts + tuning
  -- Several allowed builds of one car are several entries under Parts.
  mode    = 'parts',
  -- { { model, label, sig, partsSig, game, class, name, pc, cfg } }
  -- `class` lives on the CAR (GT3 is GT3 whoever drives it); none anywhere
  -- keeps every class rule inert. `game` is the BeamNG build captured on, so a
  -- rejection can blame an update that renamed parts.
  list    = {},
}
local garageLoaded = false

-- The three modes, and what each is called where people read it.
garage.MODE_LABEL = { model = 'Model', parts = 'Parts', strict = 'Strict' }
function garage.validMode(m)
  return garage.MODE_LABEL[m] and m or nil
end
function garage.modeLabel(m)
  return garage.MODE_LABEL[m] or 'Parts'
end

-- A display name beside the captured label; matching reads neither.
garage.MAX_NAME = 40
function garage.nameOf(e)
  return e.name or e.label
end

-- Control characters out, spaces collapsed, capped; nil for nothing left.
-- VALID UTF-8 ONLY: Util.JsonEncode throws on a broken byte.
function garage.cleanName(raw)
  if type(raw) ~= 'string' then return nil end
  local s = raw:gsub('%c', ' ')
  if not utf8.len(s) then s = s:gsub('[\128-\255]', '') end
  s = s:gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
  if s == '' then return nil end
  if utf8.len(s) > garage.MAX_NAME then
    s = s:sub(1, utf8.offset(s, garage.MAX_NAME + 1) - 1):gsub(' $', '')
  end
  return s
end

local function loadGarageFromDisk()
  local f = io.open(GARAGE_FILE, 'r')
  if not f then return end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(jsonParse, text)
  if not ok or type(data) ~= 'table' then
    print('[PhoenixRM] Could not parse ' .. GARAGE_FILE .. ', starting with an empty garage')
    return
  end
  garage.enforce = data.enforce == true
  -- Anything unknown is 'parts', the default (an old file has no mode).
  garage.mode = garage.validMode(data.mode) or 'parts'
  garage.list = {}
  local derived = 0
  for _, e in ipairs(type(data.list) == 'table' and data.list or {}) do
    if type(e) == 'table' and type(e.sig) == 'string' and e.sig ~= '' then
      -- An entry from before the split has only the full signature; its parts
      -- half is the PREFIX before the LAST '|vars=' (greedy).
      local partsSig = e.partsSig
      if type(partsSig) ~= 'string' or partsSig == '' then
        partsSig = e.sig:match('^(.*)|vars=')
        if partsSig then derived = derived + 1 end
      end
      garage.list[#garage.list + 1] = {
        model    = tostring(e.model or '?'),
        label    = tostring(e.label or e.model or 'Vehicle'),
        name     = garage.cleanName(e.name),
        -- nil, not '', for unclassified.
        class    = (type(e.class) == 'string' and e.class ~= '') and e.class or nil,
        sig      = e.sig,
        -- nil only for a signature with no vars marker (none written by any
        -- release): it matches in strict mode only.
        partsSig = partsSig,
        game     = (type(e.game) == 'string' and e.game ~= '') and e.game or nil,
        pc       = (type(e.pc) == 'string' and e.pc ~= '') and e.pc or nil,
        -- The car itself; absent on old entries (the `pc` fallback).
        cfg      = (garageConfigOf(e.cfg)),
      }
    end
  end
  if derived > 0 then
    print('[PhoenixRM] Garage list: derived the parts signature for '
      .. derived .. ' entr' .. (derived == 1 and 'y' or 'ies') .. ' captured before '
      .. 'parts/tuning were split (no re-capture needed)')
  end
end

local function getGarage()
  if not garageLoaded then
    garageLoaded = true
    loadGarageFromDisk()
  end
  return garage
end

-- The compact view, cached until the garage changes (nil rebuilds).
local garageView = nil

-- The list goes out on its own event (RM_Garage), on a change and on request:
-- on every RM_Update it was half of each push at 60 cars. `seq` orders pushes
-- (a client drops an older one); `boot` tells a restarted server's seq apart.
garage.seq, garage.boot = 0, os.time()

function race.garagePush(target)
  local v = garageSnapshot()
  MP.TriggerClientEvent(target or -1, 'RM_Garage', Util.JsonEncode({
    rmProtocol = RM_PROTOCOL, boot = garage.boot, seq = garage.seq,
    garage = v.list, garageEnforce = v.enforce, garageMode = v.mode, garageSets = v.sets,
  }))
end

-- The list, the switch, the mode or the set names changed: rebuild, tell everyone.
function garage.changed()
  garageView = nil
  garage.seq = garage.seq + 1
  race.garagePush(-1)
end

local function saveGarageToDisk()
  -- Persisting and announcing are one event.
  garage.changed()
  -- And the drivers are re-judged against the new list at once (clients only
  -- re-declare on their own change).
  if garageRejudge then garageRejudge() end
  ensureLayoutsDir()
  local f, ferr = io.open(GARAGE_FILE, 'w')
  if not f then return false, tostring(ferr) end
  f:write(jsonStringify({
    -- v2 mode and partsSig, v3 class, v4 cfg, v5 name. Every older file loads.
    version = 5, enforce = getGarage().enforce, mode = getGarage().mode,
    list = getGarage().list,
  }))
  f:close()
  return true
end

-- ---------------------------------------------------------------------------
-- NAMED GARAGE SETS: a series in a file
-- ---------------------------------------------------------------------------
-- The approved list saved under a name ("GT3", "Trucks") and loaded back. One
-- file per set, hand-editable and copyable. NOT keyed by map: a GT3 field races
-- anywhere. A set carries the lock MODE, never the enforcement switch (a load
-- must not start or stop policing). One table for the locals ceiling.
local gset = {
  DIR = LAYOUTS_DIR .. '/Garage',
  MAX = 30,
  MAX_NAME = 40,
}

-- Sanitised like layoutFileFor: this reaches a filesystem and a shell.
function gset.fileFor(name)
  local safe = tostring(name or ''):gsub('[^%w%-_%. ]', '_')
  if safe == '' then safe = 'unnamed' end
  return gset.DIR .. '/' .. safe .. '.json'
end

-- Trimmed, capped, filename-safe; '' means nothing usable.
function gset.cleanName(raw)
  local s = tostring(raw or ''):gsub('^%s+', ''):gsub('%s+$', '')
  s = s:gsub('[^%w%-_%. ]', ''):sub(1, gset.MAX_NAME)
  return (s:gsub('%s+$', ''))
end

-- Set names on disk, read from the folder so a hand-dropped set appears.
function gset.names()
  local out = {}
  for _, file in ipairs(listDirectory(gset.DIR)) do
    local base = file:match('^(.*)%.json$')
    if base then out[#out + 1] = base end
  end
  table.sort(out)
  return out
end

function gset.save(name)
  ensureLayoutsDir()
  makeDirectory(gset.DIR)
  local g = getGarage()
  local f, ferr = io.open(gset.fileFor(name), 'w')
  if not f then return false, tostring(ferr) end
  -- No `enforce` key (see above).
  f:write(jsonStringify({ version = 1, name = name, mode = g.mode, list = g.list }))
  f:close()
  return true
end

-- The stored set, or nil and a reason. Does not install it: the caller does,
-- through the one path that persists and re-judges.
function gset.read(name)
  local f = io.open(gset.fileFor(name), 'r')
  if not f then return nil, 'no set called "' .. tostring(name) .. '"' end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(jsonParse, text)
  if not ok or type(data) ~= 'table' or type(data.list) ~= 'table' then
    return nil, 'the file for "' .. tostring(name) .. '" could not be read'
  end
  return data
end

-- The cached compact view. SHARED between broadcasts: nothing may write to it.
garageSnapshot = function ()
  if garageView then return garageView end
  -- getGarage() first, so the lazy load has happened.
  local g = getGarage()
  local list = {}
  for i, e in ipairs(g.list) do
    -- Neither the signature nor the stored car rides along (the car is kilobytes,
    -- fetched one entry at a time by RM_onTakeGarageCar): a `spawn` flag instead.
    -- `label` is what to show; `default` the captured label of a renamed entry.
    list[i] = { model = e.model, label = garage.nameOf(e), class = e.class,
                default = e.name and e.label or nil,
                spawn = (e.cfg ~= nil or e.pc ~= nil) or nil }
  end
  -- The saved set names, cached here; writing a set drops the cache.
  garageView = { list = list, enforce = g.enforce, mode = g.mode, sets = gset.names() }
  return garageView
end

-- The bare jbeam name: case, a leading path and .jbeam may differ between the
-- list (getJBeamFilename) and the spawn packet ("jbm"). Above garageMatch,
-- which reads it under Model.
local function garageModelKey(model)
  if type(model) ~= 'string' or model == '' then return nil end
  model = model:match('([^/]+)$') or model
  model = model:gsub('%.jbeam$', '')
  model = model:lower()
  if model == '' then return nil end
  return model
end

-- Enforcement only bites when it is switched on AND at least one car has been
-- captured - an empty whitelist would otherwise lock every player out.
local function garageEnforcing()
  local g = getGarage()
  return g.enforce and #g.list > 0
end

-- WHICH ENTRY THIS CAR IS under the mode in force, or nil: the ONE place the
-- mode is interpreted, and where the class lives. An entry with no partsSig is
-- skipped in parts mode. Under MODEL the car is matched by the model its
-- signature names (`model=` leads both halves), so any parts and any tune of
-- an approved model pass; with several entries of one model, the first is the
-- one whose class and name it takes.
local function garageMatch(partsSig, fullSig)
  local mode = getGarage().mode
  local strict = mode == 'strict'
  local wanted = nil
  if mode == 'model' then
    wanted = garageModelKey(type(partsSig) == 'string' and partsSig:match('^model=([^|]*)') or nil)
    if not wanted then return nil end
  end
  for _, e in ipairs(getGarage().list) do
    if wanted then
      if garageModelKey(e.model) == wanted then return e end
    elseif strict then
      if fullSig and fullSig ~= '' and e.sig == fullSig then return e end
    else
      if partsSig and partsSig ~= '' and e.partsSig == partsSig then return e end
    end
  end
  return nil
end

-- Re-rule every driver against the list as it stands (from saveGarageToDisk:
-- capture, removal, clear, enforcement and mode). Reads recorded declarations
-- only; no declaration stays nil, "no answer yet", never an offender.
garageRejudge = function ()
  local enforcing = garageEnforcing()
  -- The key is the player id rejectVehicle needs.
  for pid, rec in pairs(players) do
    -- One lookup, two answers: the class is re-derived even when not enforcing,
    -- so a newly tagged entry regroups its drivers at once.
    local entry = rec.carSig and garageMatch(rec.carPartsSig, rec.carSig) or nil
    local was, wasCar = rec.class, rec.carLabel
    rec.class = entry and entry.class or nil
    -- A rename reaches the cars already out, not just the next declaration.
    if entry then rec.carLabel = garage.nameOf(entry) end
    if rec.class ~= was or rec.carLabel ~= wasCar then rememberIdentity(rec) end
    local wasOk = rec.carOk
    if not enforcing or not rec.carSig then
      rec.carOk = nil
    else
      rec.carOk = entry ~= nil
    end
    -- And act on it: a driver sitting still never re-declares, so a list swap
    -- that stops covering them must remove their car here. On the TRANSITION only
    -- (no message storm), and NOT mid-session (garageAudit names offenders at
    -- the countdown).
    if rec.carOk == false and wasOk ~= false and not sessionUnderWay() then
      rejectVehicle(pid, nil, 'the Garage List changed and no longer covers this car')
    end
  end
end

-- Who is about to start in a car the list does not cover, from recorded
-- verdicts. Admins are listed too (never invisible); carOk nil is "not declared
-- yet", not an offender.
garageAudit = function ()
  local bad = {}
  if not garageEnforcing() then return bad end
  for pid, rec in pairs(players) do
    if rec.carOk == false and isEntrant(rec) then
      bad[#bad + 1] = {
        name  = displayName(rec),
        label = rec.carLabel or '?',
        admin = isAuthenticated(pid) and true or false,
      }
    end
  end
  table.sort(bad, function (a, b) return a.name < b.name end)
  return bad
end


local function garageHasModel(model)
  local wanted = garageModelKey(model)
  if not wanted then return false end
  for _, e in ipairs(getGarage().list) do
    if garageModelKey(e.model) == wanted then return true end
  end
  return false
end

-- An approved MODEL with a mismatched signature, captured on a different game
-- build: a game update renamed parts and the admin must re-capture. nil keeps an
-- ordinary rejection's wording.
local function garageVersionSkew(model, clientGame)
  if type(clientGame) ~= 'string' or clientGame == '' then return nil end
  local wanted = garageModelKey(model)
  if not wanted then return nil end
  for _, e in ipairs(getGarage().list) do
    if garageModelKey(e.model) == wanted and type(e.game) == 'string'
        and e.game ~= '' and e.game ~= clientGame then
      return e
    end
  end
  return nil
end

-- Tell a driver their car is not allowed and have it deleted. THE DELETION IS
-- THE CLIENT'S: MP.RemoveVehicle wants BeamMP's own vehicle id, and the config
-- report carries veh:getID(), so it matched nothing. The MP.RemoveVehicle call
-- is kept for the spawn hook, which has the right id. `advisory` (tell, do not
-- remove) is passed by nobody now that admins are not exempt; KEPT so the rule
-- can be flipped back from the two call sites.
rejectVehicle = function (pid, vid, why, advisory)
  if MP.RemoveVehicle and vid and not advisory then
    pcall(MP.RemoveVehicle, pid, vid)
  end
  MP.TriggerClientEvent(pid, 'RM_VehicleRejected', Util.JsonEncode({
    message = advisory
      and 'Vehicle/Setup not on the Garage List (admin: not removed).'
      or  'Vehicle/Setup not allowed in this session.',
    detail  = why or '',
    -- The client deletes its own car on this flag alone.
    remove  = not advisory,
  }))
  print(string.format('[PhoenixRM] %s vehicle from %s (%s)',
    advisory and 'Flagged' or 'Rejected',
    MP.GetPlayerName(pid) or pid, why or 'not on the Garage List'))
end

-- Admin captured the car they are currently driving.
function RM_onWhitelistVehicle(pid, rawData)
  if not requireAuth(pid) then return end
  if type(rawData) ~= 'string' or rawData == '' then return end
  local ok, data = pcall(Util.JsonDecode, rawData)
  if not ok or type(data) ~= 'table' then
    print('[PhoenixRM] Whitelist rejected: undecodable payload')
    return
  end
  local sig = data.sig and tostring(data.sig) or ''
  if sig == '' or #sig > MAX_SIG_LENGTH then
    -- Answered to the admin, or the car is believed listed when it is not.
    print('[PhoenixRM] Whitelist rejected: missing or oversized configuration signature ('
      .. #sig .. ' bytes, limit ' .. MAX_SIG_LENGTH .. ')')
    MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
      added = false,
      message = sig == ''
        and 'No configuration to capture: the vehicle is still loading, try again'
        or  ('That configuration is too long to store (' .. #sig .. ' bytes, limit '
             .. MAX_SIG_LENGTH .. ')'),
    }))
    return
  end
  local g = getGarage()
  local dupe = nil
  for _, e in ipairs(g.list) do
    if e.sig == sig then dupe = e; break end
  end
  if dupe then
    -- A re-capture of a listed car backfills what an older entry lacks: the
    -- stored parts first, else the config path. Nothing else moves (the
    -- signature matched).
    local incoming = (type(data.pc) == 'string' and data.pc ~= '') and data.pc:sub(1, 200) or nil
    local incomingCfg, cfgLen = garageConfigOf(data.cfg)
    if incomingCfg and cfgLen > MAX_CFG_LENGTH then incomingCfg = nil end
    if incomingCfg and dupe.cfg == nil then
      dupe.cfg = incomingCfg
      if incoming then dupe.pc = incoming end
      saveGarageToDisk()
      broadcastState()
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = true,
        message = 'Added the stored parts for "' .. garage.nameOf(dupe)
          .. '", so every driver can take this car',
      }))
      print('[PhoenixRM] Garage entry "' .. garage.nameOf(dupe) .. '" gained stored parts ('
        .. cfgLen .. ' bytes, by ' .. (MP.GetPlayerName(pid) or pid) .. ')')
      return
    end
    if incoming and dupe.pc ~= incoming then
      local had = dupe.pc
      dupe.pc = incoming
      saveGarageToDisk()
      broadcastState()
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = true,
        -- A path alone only works where the file is: say so.
        message = (had and 'Updated' or 'Added') .. ' the saved config path for "'
          .. garage.nameOf(dupe) .. '". This car still has no stored parts, so only '
          .. 'someone who already has that file can take it.',
      }))
      print('[PhoenixRM] Garage entry "' .. garage.nameOf(dupe) .. '" '
        .. (had and 'repointed to' or 'gained') .. ' config ' .. incoming
        .. ' (by ' .. (MP.GetPlayerName(pid) or pid) .. ')')
      return
    end
    MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
      added = false, message = 'That exact vehicle/setup is already on the Garage List',
    }))
    return
  end
  if #g.list >= MAX_GARAGE_ENTRIES then
    MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
      added = false, message = 'Garage List is full (' .. MAX_GARAGE_ENTRIES .. ' entries)',
    }))
    return
  end
  -- An older client sends no partsSig: recovered from the prefix, as on load.
  local partsSig = data.partsSig and tostring(data.partsSig) or ''
  if partsSig == '' or #partsSig > MAX_SIG_LENGTH then
    partsSig = sig:match('^(.*)|vars=')
  end
  local newCfg, newCfgLen = garageConfigOf(data.cfg)
  local entry = {
    model    = tostring(data.model or '?'),
    label    = tostring(data.label or data.model or 'Vehicle'),
    sig      = sig,
    partsSig = partsSig,
    game     = (type(data.game) == 'string' and data.game ~= '') and data.game or nil,
    -- The saved config's path (absent for a car edited in the session).
    pc       = (type(data.pc) == 'string' and data.pc ~= '') and data.pc:sub(1, 200) or nil,
    -- The car: what makes an entry spawnable elsewhere. Over the limit it is
    -- dropped, never truncated.
    cfg      = (newCfgLen <= MAX_CFG_LENGTH) and newCfg or nil,
  }
  if newCfg and newCfgLen > MAX_CFG_LENGTH then
    print('[PhoenixRM] Garage entry "' .. entry.label .. '" came with a '
      .. newCfgLen .. ' byte configuration, over the ' .. MAX_CFG_LENGTH
      .. ' byte limit; stored without it, so only a client that already has the '
      .. 'saved file can take this car')
  end
  g.list[#g.list + 1] = entry
  local wrote, werr = saveGarageToDisk()
  if not wrote then print('[PhoenixRM] Failed to write ' .. GARAGE_FILE .. ': ' .. tostring(werr)) end
  MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
    added = true, message = 'Added "' .. entry.label .. '" to the Garage List ('
      .. (g.mode == 'strict' and 'Strict: this exact tune'
          or g.mode == 'model' and 'Model: this model, any parts and tune'
          or 'Parts: these parts, any tune') .. ')',
  }))
  local msg = string.format('[PhoenixRM] "%s" added to the Garage List by %s (%d approved)',
    entry.label, MP.GetPlayerName(pid) or pid, #g.list)
  MP.SendChatMessage(-1, msg)
  print(msg)
  broadcastState()
end

-- A driver pressed Take: NOT admin-gated (the entry is approved, and the new car
-- is ruled on like any other). One entry to one player: the stored car is
-- kilobytes, fetched once on a press.
function RM_onTakeGarageCar(pid, rawData)
  local idx = decodeNumber(rawData, 'index')
  if not idx then return end
  idx = math.floor(idx)
  local g = getGarage()
  local e = g.list[idx]
  if not e then
    -- The list moved under them: answered, never dropped.
    MP.TriggerClientEvent(pid, 'RM_GarageCar', Util.JsonEncode({
      rmProtocol = RM_PROTOCOL,
      message = 'That garage entry is gone: the list changed while you were looking at it',
    }))
    return
  end
  if not e.cfg and not e.pc then
    MP.TriggerClientEvent(pid, 'RM_GarageCar', Util.JsonEncode({
      rmProtocol = RM_PROTOCOL,
      message = 'There is no saved car behind "' .. tostring(garage.nameOf(e))
        .. '": an admin has to re-capture it',
    }))
    return
  end
  MP.TriggerClientEvent(pid, 'RM_GarageCar', Util.JsonEncode({
    rmProtocol = RM_PROTOCOL,
    model = e.model, label = garage.nameOf(e),
    -- Both; the client prefers the parts, the path is the fallback.
    cfg = e.cfg, pc = e.pc,
  }))
end

function RM_onClearGarage(pid)
  if not requireAuth(pid) then return end
  local g = getGarage()
  local n = #g.list
  g.list = {}
  saveGarageToDisk()
  broadcastState()
  print('[PhoenixRM] Garage List cleared by ' .. (MP.GetPlayerName(pid) or pid)
    .. ' (' .. n .. ' entr' .. (n == 1 and 'y' or 'ies') .. ' removed)')
end

-- Drop a single approved car by its position in the list.
function RM_onRemoveGarageEntry(pid, rawData)
  if not requireAuth(pid) then return end
  local idx = decodeNumber(rawData, 'index')
  if not idx then return end
  idx = math.floor(idx)
  local g = getGarage()
  if idx < 1 or idx > #g.list then return end
  local removed = table.remove(g.list, idx)
  saveGarageToDisk()
  broadcastState()
  print('[PhoenixRM] "' .. garage.nameOf(removed) .. '" removed from the Garage List by '
    .. (MP.GetPlayerName(pid) or pid))
end

-- Tag an entry with a class (empty clears). NOT idle-locked: it regroups the
-- board, it does not change the race.
function RM_onSetGarageClass(pid, rawData)
  if not requireAuth(pid) then return end
  if type(rawData) ~= 'string' or rawData == '' then return end
  local ok, data = pcall(Util.JsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local idx = math.floor(tonumber(data.index) or 0)
  local g = getGarage()
  if idx < 1 or idx > #g.list then return end
  local class = tostring(data.class or '')
  -- Trimmed to the results file's 12-column class field, ASCII only (bytes,
  class = class:gsub('^%s+', ''):gsub('%s+$', ''):sub(1, 12)
  -- not characters, are padded).
  class = class:gsub('[^%w%-%. ]', '')
  g.list[idx].class = (class ~= '') and class or nil
  saveGarageToDisk()
  broadcastState()
  print(string.format('[PhoenixRM] "%s" is now %s (by %s)',
    garage.nameOf(g.list[idx]),
    g.list[idx].class and ('class ' .. g.list[idx].class) or 'unclassified',
    MP.GetPlayerName(pid) or pid))
end

-- Give an entry a display name (empty clears). `was` guards against the list
-- moving: it is addressed by index.
function RM_onSetGarageName(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  local idx = math.floor(tonumber(data.index) or 0)
  local g = getGarage()
  local e = g.list[idx]
  if not e then return end
  if type(data.was) == 'string' and data.was ~= garage.nameOf(e) then
    MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
      added = false, message = 'The Garage List changed while you were renaming. Try again.' }))
    return
  end
  local name = garage.cleanName(data.name)
  if name == e.label then name = nil end
  e.name = name
  saveGarageToDisk()
  broadcastState()
  print(string.format('[PhoenixRM] Garage entry "%s" is now shown as "%s" (by %s)',
    e.label, garage.nameOf(e), MP.GetPlayerName(pid) or pid))
end

-- Save the approved list as a named set.
function RM_onSaveGarageSet(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  local name = gset.cleanName(data.name)
  if name == '' then
    MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
      added = false, message = 'That garage set name has nothing usable in it' }))
    return
  end
  local g = getGarage()
  if #g.list == 0 then
    MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
      added = false, message = 'Nothing to save: the Garage List is empty' }))
    return
  end
  -- Overwriting an existing set is allowed at the cap.
  local existing = false
  for _, n in ipairs(gset.names()) do if n == name then existing = true break end end
  if not existing and #gset.names() >= gset.MAX then
    MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
      added = false, message = 'Too many saved garage sets (' .. gset.MAX .. '); delete one first' }))
    return
  end
  local ok, err = gset.save(name)
  if not ok then
    print('[PhoenixRM] Could not write garage set "' .. name .. '": ' .. tostring(err))
    MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
      added = false, message = 'Could not write that garage set to disk' }))
    return
  end
  garage.changed()       -- the set list changed, and it rides the push
  local msg = string.format('[PhoenixRM] Garage set "%s" %s by %s (%d car(s), %s)',
    name, existing and 'updated' or 'saved', MP.GetPlayerName(pid) or pid, #g.list, g.mode)
  MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
    added = true, message = 'Saved "' .. name .. '" (' .. #g.list .. ' car(s), '
      .. garage.modeLabel(g.mode) .. ')' }))
  MP.SendChatMessage(-1, msg)
  print(msg)
end

-- Install a saved set, REPLACING the list or ADDING to it (how a multi-class
-- night is built from per-class sets). Idle-locked: a swap mid-race changes who
-- is legal under running cars. One handler: only the last step differs.
function RM_onLoadGarageSet(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  local name = gset.cleanName(data.name)
  if name == '' then return end
  local append = data.append == true
  if sessionUnderWay() then
    MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
      added = false,
      message = 'Finish the session before ' .. (append and 'adding another'
        or 'loading a different') .. ' garage set' }))
    return
  end
  local stored, why = gset.read(name)
  if not stored then
    MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
      added = false, message = tostring(why) }))
    return
  end
  local g = getGarage()
  -- Adding to an empty list is a load (the mode comes off the set).
  if append and #g.list == 0 then append = false end
  -- Rebuilt as loadGarageFromDisk does, so an old or hand-edited set cannot put
  -- a half-formed entry on the live list.
  local list = {}
  for _, e in ipairs(stored.list) do
    if type(e) == 'table' and type(e.sig) == 'string' and e.sig ~= '' then
      local partsSig = e.partsSig
      if type(partsSig) ~= 'string' or partsSig == '' then
        partsSig = e.sig:match('^(.*)|vars=')
      end
      list[#list + 1] = {
        model    = tostring(e.model or '?'),
        label    = tostring(e.label or e.model or 'Vehicle'),
        name     = garage.cleanName(e.name),
        class    = (type(e.class) == 'string' and e.class ~= '') and e.class or nil,
        sig      = e.sig,
        partsSig = partsSig,
        game     = (type(e.game) == 'string' and e.game ~= '') and e.game or nil,
        pc       = (type(e.pc) == 'string' and e.pc ~= '') and e.pc or nil,
        -- The stored car travels with the set, or it comes back unspawnable.
        cfg      = (garageConfigOf(e.cfg)),
      }
    end
  end
  -- The mode travels with the series; the enforcement switch never does.
  local mode = garage.validMode(stored.mode) or 'parts'

  local added, skipped = #list, 0
  if append then
    -- The modes must agree: merging Parts and Strict would silently re-rule one
    -- side's cars.
    if mode ~= g.mode then
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = false,
        message = '"' .. name .. '" is a ' .. garage.modeLabel(mode)
          .. ' set and the list is ' .. garage.modeLabel(g.mode)
          .. '. The two rule cars differently, so they cannot be merged: load it '
          .. 'on its own, or re-save one of them in the other mode.' }))
      return
    end
    -- Deduped on the FULL signature only: two tunes of the same parts are two
    -- entries a driver can spawn.
    local have = {}
    for _, e in ipairs(g.list) do have[e.sig] = true end
    local fresh = {}
    for _, e in ipairs(list) do
      if have[e.sig] then
        skipped = skipped + 1
      else
        have[e.sig] = true
        fresh[#fresh + 1] = e
      end
    end
    -- Refused whole, never part-loaded (the missing cars would be found by a
    -- driver being deleted).
    if #g.list + #fresh > MAX_GARAGE_ENTRIES then
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = false,
        message = 'Adding "' .. name .. '" would need ' .. (#g.list + #fresh)
          .. ' entries and the Garage List holds ' .. MAX_GARAGE_ENTRIES
          .. '. Nothing was added.' }))
      return
    end
    for _, e in ipairs(fresh) do g.list[#g.list + 1] = e end
    added = #fresh
  else
    g.list = list
    g.mode = mode
  end
  -- Persists and re-judges every driver.
  saveGarageToDisk()
  broadcastState()
  local dupNote = skipped > 0
    and (', ' .. skipped .. ' already on the list') or ''
  local msg = string.format('[PhoenixRM] Garage set "%s" %s by %s (%d car(s)%s, %d total, %s%s)',
    name, append and 'added' or 'loaded', MP.GetPlayerName(pid) or pid, added, dupNote,
    #g.list, garage.modeLabel(g.mode),
    g.enforce and ', enforcing' or ', not enforced')
  MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
    added = true,
    message = (append
      and ('Added "' .. name .. '": ' .. added .. ' car(s)' .. dupNote
           .. ', ' .. #g.list .. ' on the list')
      or ('Loaded "' .. name .. '": ' .. added .. ' car(s)'))
      .. ', ' .. garage.modeLabel(g.mode)
      .. (g.enforce and '' or ' (enforcement is still off)') }))
  MP.SendChatMessage(-1, msg)
  print(msg)
end

-- Delete a garage set: ADMIN ONLY (nothing puts it back). Clear Garage is not,
-- because any saved set refills the live list.
function RM_onDeleteGarageSet(pid, rawData)
  if not auth.requireFull(pid) then return end
  local data = adminPayload(pid, rawData)
  if not data then return end
  local name = gset.cleanName(data.name)
  if name == '' then return end
  removeFile(gset.fileFor(name))
  garage.changed()
  print('[PhoenixRM] Garage set "' .. name .. '" deleted by '
    .. (MP.GetPlayerName(pid) or pid))
end

function RM_onSetGarageEnforce(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  getGarage().enforce = data.enabled == true or data.enabled == 1
  saveGarageToDisk()
  broadcastState()
  print('[PhoenixRM] Garage enforcement '
    .. (garage.enforce and ('ENABLED (' .. garage.mode .. ')') or 'disabled')
    .. ' by ' .. (MP.GetPlayerName(pid) or pid))
end

-- Model, Parts or Strict; saveGarageToDisk re-judges every driver.
function RM_onSetGarageMode(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  local mode = garage.validMode(tostring(data.mode or ''))
  if not mode then return end
  local g = getGarage()
  if g.mode == mode then return end
  g.mode = mode
  saveGarageToDisk()
  broadcastState()
  print('[PhoenixRM] Garage mode set to ' .. mode .. ' by ' .. (MP.GetPlayerName(pid) or pid))
end

-- A client declared its car's configuration. Recorded whether or not enforcing,
-- so switching it on can audit at once. Admins are refused like everyone (see
-- rejectVehicle to restore the exemption).
function RM_onVehicleConfig(pid, rawData)
  if type(rawData) ~= 'string' or rawData == '' then return end
  local ok, data = pcall(Util.JsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local sig = data.sig and tostring(data.sig) or ''
  if #sig > MAX_SIG_LENGTH then return end
  local partsSig = data.partsSig and tostring(data.partsSig) or ''
  -- An older client sends one signature: its parts half is the prefix.
  if partsSig == '' and sig ~= '' then partsSig = sig:match('^(.*)|vars=') or '' end
  local model = data.model and tostring(data.model) or ''

  -- A signature with no parts ('model=X|parts=', reported a frame too early) is
  -- never ruled on, and the standing verdict is left alone.
  if partsSig == '' or partsSig:match('|parts=$') then return end

  local rec = ensurePlayer(pid)
  local entry = garageMatch(partsSig, sig)
  if rec then
    rec.carSig      = sig
    rec.carPartsSig = partsSig
    -- The list's name for it, so lap records match the Garage tab.
    rec.carLabel    = entry and garage.nameOf(entry)
      or (data.label and tostring(data.label) or model)
    rec.carGame     = data.game and tostring(data.game) or nil
    -- The class does not wait for enforcement: scoring classes without policing
    -- setups is a fair thing to want.
    rec.class = entry and entry.class or nil
    rememberIdentity(rec)
  end

  if not garageEnforcing() then
    -- Not enforcing: clear the verdict rather than leave a stale red mark.
    if rec then rec.carOk = nil end
    return
  end

  local allowed = entry ~= nil
  if rec then rec.carOk = allowed end
  if allowed then return end

  -- Both signatures side by side in the console, for the admin (truncated).
  local gmode = getGarage().mode
  local shown = gmode == 'strict' and sig or gmode == 'model' and model or partsSig
  print(string.format('[PhoenixRM] Garage mismatch (%s mode) for %s',
    getGarage().mode, MP.GetPlayerName(pid) or pid))
  print('[PhoenixRM]   driving: ' .. shown:sub(1, 300))
  for _, e in ipairs(getGarage().list) do
    if garageModelKey(e.model) == garageModelKey(model) then
      local listed = gmode == 'strict' and e.sig or gmode == 'model' and e.model or e.partsSig
      print('[PhoenixRM]   listed : ' .. tostring(listed):sub(1, 300))
    end
  end

  local stale = garageVersionSkew(model, data.game and tostring(data.game) or nil)
  if stale then
    rejectVehicle(pid, nil, 'the Garage List entry for "' .. garage.nameOf(stale)
      .. '" was captured on BeamNG ' .. stale.game .. ' and you are on '
      .. tostring(data.game) .. ': a game update can rename vehicle parts, so an '
      .. 'admin needs to re-capture the Garage List')
    return
  end
  -- Naming the mode tells the driver whether to undo a part swap or a tune.
  rejectVehicle(pid, nil, gmode == 'strict'
    and 'this exact setup is not on the Garage List (Strict: parts AND tuning are locked)'
    or  gmode == 'model'
    and ('this model is not on the Garage List (Model: any parts and tune of an '
        .. 'approved model are allowed)')
    or  'these parts are not on the Garage List (Parts: tuning and paint are free, '
        .. 'parts are locked)')
end

-- BeamMP spawn/edit hooks: a model not on the list is cancelled at once
-- (return 1); the setup is ruled on by RM_VehicleConfig.
local function garageModelFromPacket(data)
  if type(data) ~= 'string' then return nil end
  return data:match('"jbm"%s*:%s*"([^"]*)"')
end

function RM_onVehicleSpawn(pid, vid, data)
  local model = garageModelFromPacket(data)
  if garageEnforcing() and model and not garageHasModel(model) then
    rejectVehicle(pid, vid, 'vehicle "' .. model .. '" is not on the Garage List')
    return 1  -- cancel the spawn
  end
  -- Allowed: they have a car now. Not asked of BeamMP, whose list does not hold
  -- it while this runs. NEVER AN ENTRY: a driver the grid formed without
  -- presses Join (the panel offers it off the broadcast), or an admin places
  -- them. Guarded: nothing here may cost anyone their spawn.
  if model == 'unicycle' then return end
  local ok, err = pcall(function ()
    local rec = players[pidKey(pid)]
    if rec and rec.noCar then
      rec.noCar = nil
      broadcastState()
    end
  end)
  if not ok then print('[PhoenixRM] Car spawn bookkeeping failed: ' .. tostring(err)) end
end

-- A car gone: still one left? The deleted one may still be on BeamMP's list.
-- A slot already handed out is kept: deleting and respawning on the grid is
-- not leaving it.
function RM_onVehicleDeleted(pid, vid)
  local rec = players[pidKey(pid)]
  if not rec then return end
  local noCar = (not race.hasCar(rec.id, vid)) or nil
  if noCar == rec.noCar then return end
  rec.noCar = noCar
  broadcastState()
end

function RM_onVehicleEdited(pid, vid, data)
  if not garageEnforcing() then return end
  local model = garageModelFromPacket(data)
  if model and not garageHasModel(model) then
    rejectVehicle(pid, vid, 'edited into "' .. model .. '", which is not on the Garage List')
    return 1  -- cancel the edit
  end
end

-- ===========================================================================
-- DEMO DERBY: its own module
-- ===========================================================================
-- Handed stable tables and plain functions once (`players` is cleared in place,
-- never replaced). Its RM_Derby* handlers are globals, reached by name.
local derbyMod = require('derby')

derbyMod.init({
  LAYOUTS_DIR = LAYOUTS_DIR, MAX_LAYOUT_NAME = MAX_LAYOUT_NAME,
  RM_PROTOCOL = RM_PROTOCOL,
  aliasNote = aliasNote, decodeString = decodeString, displayName = displayName,
  ensureLayoutsDir = ensureLayoutsDir,
  -- The filesystem helpers, for the derby's own per-map arena store.
  listDirectory = listDirectory, makeDirectory = makeDirectory,
  removeFile = removeFile,
  forceSpectate = forceSpectate, getCurrentMap = getCurrentMap,
  isEntrant = isEntrant, jsonParse = jsonParse, jsonStringify = jsonStringify,
  onlinePlayers = onlinePlayers, releaseSpectators = releaseSpectators,
  requireAuth = requireAuth, respawnField = respawnField,
  -- Deleting an arena is as irreversible as deleting a layout.
  requireAdmin = auth.requireFull,
  -- Where its results go, as the Admin panel's Save results row says.
  saveResults = resultsOut.save, noteResultsUnsaved = resultsOut.noteUnsaved,
  players = players, race = race, sanitizeCheckpoints = sanitizeCheckpoints,
})

-- Installed by the host; the inert defaults apply if the module fails to load.
race.derbyUnderWay    = derbyMod.underWay
race.derbyLateEntry   = derbyMod.lateEntry
derbyEntryListChanged = derbyMod.entryListChanged



-- ===========================================================================
-- DRAG RACING: its own module, on the derby's pattern
-- ===========================================================================
-- Reads race.startPositions (the lanes) and race.slotCount (a finish to cross)
-- and writes neither: the strip IS the loaded point-to-point layout. In a block,
-- so the handle costs no permanent local.
do
  local mod = require('drag')
  mod.init({
    LAYOUTS_DIR = LAYOUTS_DIR, RM_PROTOCOL = RM_PROTOCOL,
    displayName = displayName, ensureLayoutsDir = ensureLayoutsDir,
    forceSpectate = forceSpectate,
    isEntrant = isEntrant, jsonParse = jsonParse, jsonStringify = jsonStringify,
    onlinePlayers = onlinePlayers, releaseSpectators = releaseSpectators,
    requireAuth = requireAuth,
    saveResults = resultsOut.save, noteResultsUnsaved = resultsOut.noteUnsaved,
    players = players, race = race,
  })
  race.dragUnderWay     = mod.underWay
  race.dragEntryChanged = mod.entryListChanged
  race.dragWarm         = mod.warm
  race.dragSetCupHooks  = mod.setCupHooks
end


-- ===========================================================================
-- MAP SWITCHING: its own module
-- ===========================================================================
-- A function called in place, not a do-block: its locals come from its own 200
-- (a do-block's count against this chunk while it runs). pcall'd: a failed
-- maps.lua costs the Map row only.
;(function ()
  local mod = race.optional('maps', 'map switching is off')
  if mod then
    mod.paths.data = DATA_DIR
    mod.init({
      CFG = CFG, saveConfig = saveConfigToDisk,
      -- Either tier: a switch is undone by switching back.
      requireAuth = requireAuth, isAdmin = isAuthenticated,
      notifyField = notifyField,
      getCurrentMap = getCurrentMap,
      jsonParse = jsonParse, jsonStringify = jsonStringify,
      listDirectory = listDirectory, makeDirectory = makeDirectory,
      removeFile = removeFile, writeFile = writeLayoutFile,
      -- Why a switch must wait, or nil.
      busy = function ()
        if sessionUnderWay() then return 'a session is running' end
        if race.derbyUnderWay() then return 'a derby is running' end
        if race.dragUnderWay() then return 'a drag pass is running' end
        if race.updateBusy and race.updateBusy() then return 'an update is under way' end
        return nil
      end,
      -- Everyone is about to be sent off the server: the results are final now.
      leaving = function (why) if race.reviewClose then race.reviewClose(why) end end,
      -- A switch with no restart: what belonged to the old map goes, as a
      -- restart would have dropped it. The track (gates, grid, joker, pit), the
      -- start slots, the derby arena and the qualifying times.
      mapChanged = function (why)
        clearTrackState(why)
        race.startSlots, race.startPositions = 0, {}
        race.pointToPoint, race.dragStrip = false, false
        if derbyMod and derbyMod.clearArena then derbyMod.clearArena(why) end
        race.forgetQuali()
        broadcastState()
        -- The track the new map was last on (practice.lua).
        if race.practiceRestore then race.practiceRestore() end
      end,
    })
    race.mapsWarm = mod.warm
    race.mapLabel = mod.labelFor
    -- For update.lua: one restart at a time, and the same restart. Looked up
    -- on the module at call time, so the tests can stand in for the probe.
    race.mapsBusy = function ()
      if mod.vote then return 'a map vote is running' end
      if mod.state.phase ~= 'idle' then return 'a map switch is under way' end
      return nil
    end
    -- nil on the hosted version, which cannot restart itself.
    race.mapsRestart = mod.restarts and {
      probe           = function () return mod.probe() end,
      resolve         = function (info, noWatch) return mod.resolveRestart(info, noWatch) end,
      spawnRelauncher = function (info) return mod.spawnRelauncher(info) end,
      stopServer      = function (why) return mod.stopServer(why) end,
      -- So the tool's config check restarts an update too (maps.lua).
      canNudge        = function () return mod.canNudge() end,
      nudgeConfig     = function () return mod.nudgeConfig() end,
      renudge         = function (s) return mod.renudge(s) end,
      canStop         = function () return mod.sys.exit ~= nil end,
      -- A game panel (its crash restart has a 60 s throttle), the wait it
      -- needs, and how long the last self-stop was down.
      hosting         = function () return mod.hosting() end,
      holdSeconds     = function (method) return mod.restartHold(method) end,
      lastRestart     = function () return mod.hostRestart end,
    } or nil
    -- For the server console (console.lua).
    race.maps = mod
  end
end)()

-- ===========================================================================
-- UPDATES FROM GITHUB: its own module, installed the way maps.lua is. Its
-- state rides each admin's own broadcastState; it restarts through maps.lua.
-- ===========================================================================
;(function ()
  -- The hosted version: the Updates row still says how to update.
  if race.hosted then
    race.updateSnapshot = function ()
      return { hosted = true, current = RM_BUILD, online = false, enabled = false, phase = 'idle',
        canUpdate = false,
        releases = 'https://github.com/' .. CFG.updateRepo .. '/releases/latest' }
    end
    return
  end
  local mod = race.optional('update', 'in-game updates are off')
  if not mod then return end
  mod.paths.data = DATA_DIR
  mod.init({
    RM_BUILD = RM_BUILD, CFG = CFG,
    requireAuth = requireAuth, requireFull = auth.requireFull, isFull = auth.isFull,
    notifyField = notifyField,
    pushAdmins = function ()
      for pid in pairs(authenticatedPlayers) do broadcastState(pid) end
    end,
    busy = function ()
      if sessionUnderWay() then return 'a session is running' end
      if race.derbyUnderWay() then return 'a derby is running' end
      if race.dragUnderWay() then return 'a drag pass is running' end
      return race.mapsBusy and race.mapsBusy() or nil
    end,
    leaving = function (why) if race.reviewClose then race.reviewClose(why) end end,
    -- nil when maps.lua did not load: the update then says to install by hand.
    restart = race.mapsRestart,
    jsonParse = jsonParse, jsonStringify = jsonStringify,
    listDirectory = listDirectory, makeDirectory = makeDirectory, removeFile = removeFile,
  })
  race.updateSnapshot = mod.snapshot
  race.updateWarm     = mod.warm
  race.updateOnLogin  = mod.onLogin
  race.updateBusy     = mod.underWay
  race.updateNetworkBusy = mod.usingNetwork
end)()

-- ===========================================================================
-- LAP RECORDS: its own module, installed the way maps.lua is and for the
-- same reasons. Scored from finishSession through race.recordsSession.
-- ===========================================================================
;(function ()
  local mod = race.optional('records', 'lap records are off')
  if not mod then return end
  mod.init({
    DATA_DIR = DATA_DIR, race = race, players = players,
    displayName = displayName, fmtLap = fmtLap, getCurrentMap = getCurrentMap,
    mapLabel = function (map) return race.mapLabel and race.mapLabel(map) or map end,
    jsonParse = jsonParse, jsonStringify = jsonStringify, writeFile = writeLayoutFile,
    makeDirectory = makeDirectory, removeFile = removeFile,
    -- Clearing cannot be undone: the admin tier's.
    requireFull = auth.requireFull,
    -- Practice times: taken between sessions, on a layout saved on this map.
    idle = function ()
      return race.phase == 'waiting' and not race.derbyUnderWay() and not race.dragUnderWay()
    end,
    findLayout = function (name)
      for _, l in ipairs(layoutsForCurrentMap()) do
        if l.name:lower() == name:lower() then return l end
      end
    end,
  })
  -- A records fault must never stop a session closing. What the session did to
  -- the board, for a late ruling (review.lua).
  race.recordsSession = function (kind)
    local done, res = pcall(mod.onSession, kind)
    if not done then print('[PhoenixRM] Lap records failed: ' .. tostring(res)) end
    return done and res or nil
  end
  race.recordsRule = mod.rule
end)()

-- ===========================================================================
-- LAP HISTORY (laps.lua): every lap of qualifying and each race, for the Laps
-- view, the results file and the League Manager. It only writes down.
-- ===========================================================================
;(function ()
  local mod = race.optional('laps', 'laps are not listed after a session')
  if not mod then return end
  mod.init({
    race = race, players = players, displayName = displayName, fmtLap = fmtLap,
    onTrack = onTrack, running = sessionRunning, raceClassification = raceClassification,
  })
  -- A fault in it must never cost a driver a lap, or a session its results.
  local function safe(fn)
    return function (...)
      local done, out = pcall(fn, ...)
      if done then return out end
      print('[PhoenixRM] Lap history failed: ' .. tostring(out))
    end
  end
  race.lapsStart, race.lapsSync, race.lapsFinish = safe(mod.start), safe(mod.sync), safe(mod.finish)
  race.lapsLine, race.lapsLap, race.lapsMoved = safe(mod.line), safe(mod.lap), safe(mod.moved)
  race.lapsResults, race.lapsLeague, race.lapsPlaces = safe(mod.results), safe(mod.league), safe(mod.places)
end)()

-- ===========================================================================
-- DISCORD: an optional add-on, installed the way records.lua is. Off until an
-- admin sets a webhook; without the file every race.discord* is nil.
-- ===========================================================================
;(function ()
  if race.hosted then return end
  local mod = race.optional('discord', 'nothing is posted to Discord')
  if not mod then return end
  mod.paths.data = DATA_DIR
  mod.init({
    RM_BUILD = RM_BUILD, CFG = CFG, race = race, players = players,
    requireAuth = requireAuth, requireFull = auth.requireFull, isFull = auth.isFull,
    pushAdmins = function ()
      for pid in pairs(authenticatedPlayers) do broadcastState(pid) end
    end,
    tellAdmins = function (msg)
      for pid in pairs(authenticatedPlayers) do MP.SendChatMessage(pid, msg) end
    end,
    raceClassification = raceClassification, qualiClassification = qualiClassification,
    sessionAwards = sessionAwards,
    lapsDone = function (rec) return progress.lapsDone(rec) end,
    raceLength = function () return raceLengthLabel(raceDistance()) end,
    displayName = displayName, fmtLap = fmtLap,
    -- atMap: a finished race's own (review.lua).
    getCurrentMap = function () return race.atMap or getCurrentMap() end,
    mapLabel = function (map) return race.mapLabel and race.mapLabel(map) or map end,
    jsonParse = jsonParse, jsonStringify = jsonStringify, writeFile = writeLayoutFile,
    makeDirectory = makeDirectory, listDirectory = listDirectory,
  })
  race.discordSnapshot = mod.snapshot
  race.discordWarm     = mod.warm
  -- A Discord fault must never stop a session closing. True when a post is on
  -- its way, so the session can tell whether its results were kept anywhere.
  race.discordPost = function (kind, data)
    local done, res = pcall(mod.post, kind, data)
    if not done then print('[PhoenixRM] Discord post failed: ' .. tostring(res)) end
    return done and res == true
  end
end)()

-- ===========================================================================
-- THE LEAGUE MANAGER LINK: an optional add-on, installed the same way. Inert
-- unless Data/prlm.json holds a league's link file (prlm.lua); without the
-- module every race.prlm* is nil.
-- ===========================================================================
-- The account of a record whose connection is still the one it was made for.
function race.accountOfRecord(rec)
  if rec.account then return rec.account end
  if rec.id ~= nil and MP.GetPlayerName(rec.id) == rec.name then return auth.accountOf(rec.id) end
  return nil
end

;(function ()
  local mod = race.optional('prlm', 'nothing goes to the League Manager')
  if not mod then return end
  mod.paths.data = DATA_DIR
  mod.init({
    RM_BUILD = RM_BUILD, CFG = CFG, race = race, players = players,
    requireAuth = requireAuth, requireFull = auth.requireFull, isFull = auth.isFull,
    pushAdmins = function ()
      for pid in pairs(authenticatedPlayers) do broadcastState(pid) end
    end,
    tellAdmins = function (msg)
      for pid in pairs(authenticatedPlayers) do MP.SendChatMessage(pid, msg) end
    end,
    sendToAdmins = sendResultsToAdmins,
    raceClassification = raceClassification, sessionAwards = sessionAwards,
    lapsDone = function (rec) return progress.lapsDone(rec) end,
    flagTime = function (rec) return progress.flagTime(rec) end,
    raceDistance = raceDistance,
    accountOf = race.accountOfRecord,
    teamOf = function (rec) if race.teamOf then race.teamOf(rec) end end,
    teamName = function (id) return race.teamName and race.teamName(id) or nil end,
    displayName = displayName,
    getCurrentMap = function () return race.atMap or getCurrentMap() end,
    mapLabel = function (map) return race.mapLabel and race.mapLabel(map) or map end,
    jsonParse = jsonParse, jsonStringify = jsonStringify,
    makeDirectory = makeDirectory, listDirectory = listDirectory,
  })
  race.prlmSnapshot = mod.snapshot
  race.prlmWarm     = mod.warm
  -- A League Manager fault must never stop a session closing. True when the
  -- results were kept by it (on the server, an admin's PC, or on their way).
  race.prlmSession = function (kind, data)
    local done, res = pcall(mod.session, kind, data)
    if not done then print('[PhoenixRM] League Manager results failed: ' .. tostring(res)) end
    return done and res == true
  end
end)()

-- ===========================================================================
-- CONTACTS BETWEEN CARS (contacts.lua): a log of when cars touch, to find out
-- whether both games see it, and the Contact Lab, which tests it alone. Off
-- until a full admin starts one; neither changes anything about a race. Without
-- the module there is no row, no logging and no lab.
-- ===========================================================================
;(function ()
  local mod = race.optional('contacts', 'there is no contacts log and no Contact Lab')
  if not mod then return end
  mod.paths.data = DATA_DIR
  race.contacts = mod
  mod.init({
    players = players, requireFull = auth.requireFull, isFull = auth.isFull, makeDirectory = makeDirectory,
    -- Filled in by the blocks of hits.lua and incidents.lua below, when they load.
    hitRules = function () return race.hitsRules and race.hitsRules() end,
    onContact = function (c)
      if race.hitsContact then race.hitsContact(c) end
      if race.incidentsContact then race.incidentsContact(c) end
    end,
    onTick = function ()
      if race.hitsTick then race.hitsTick() end
      if race.incidentsTick then race.incidentsTick() end
    end,
    gradeKph = function () return race.hitMediumKph, race.hitHeavyKph end,
    boardLap = function (lap) return race.boardLap(nil, lap) end,
    -- For those two (contacts.roll). live is nil once that session is over, and
    -- false while it is under way but no contact counts.
    field = function (kind) return kind == 'derby' and derbyMod.field() or players end,
    live = function (kind)
      if kind == 'derby' then return derbyMod.live() end
      if race.phase ~= 'racing' then return nil end
      return not (race.pacing or race.caution or race.cautionPending or race.restartPending or race.flag == 'red')
    end,
    pushAdmins = function ()
      for pid in pairs(authenticatedPlayers) do broadcastState(pid) end
    end,
    idle = function ()
      return race.phase == 'waiting' and not race.derbyUnderWay() and not race.dragUnderWay()
    end,
    -- Was this player already a ghost `ago` seconds back?
    ghosted = function (pid, ago)
      return ghosts[pid] ~= nil and race.time - ago > ghosts[pid].startedAt
    end,
  })
  race.contactsSnapshot = mod.snapshot
  race.contactsJoined = mod.joined
end)()

-- ===========================================================================
-- TEAMS AND CAR NUMBERS: its own module, installed the way the others are.
-- Each driver row carries its team id and number; the list rides RM_Update on
-- targeted sends and the broadcast after a change (teams.lua).
-- ===========================================================================
;(function ()
  local mod = race.optional('teams', 'teams and car numbers are off')
  if not mod then return end
  mod.init({
    DATA_DIR = DATA_DIR, requireAuth = requireAuth,
    jsonParse = jsonParse, jsonStringify = jsonStringify, writeFile = writeLayoutFile,
    broadcast = function () broadcastState() end,
    pushAdmins = function ()
      for pid in pairs(authenticatedPlayers) do broadcastState(pid) end
    end,
  })
  race.teamOf       = mod.lookup
  race.teamsWire    = mod.wire
  race.teamsEntries = mod.entries
  race.teamName     = function (id)
    local t = id ~= nil and mod.team(id) or nil
    return t and t.name or nil
  end
  race.teamsWarm    = mod.warm
end)()

-- ===========================================================================
-- RACE RULES OVER A RESTART, and saved rulesets: its own module. broadcastState
-- writes Data/rules.json through race.rulesSync when a rule has moved; onInit
-- puts it back (rules.lua).
-- ===========================================================================
;(function ()
  local mod = race.optional('rules', 'race rules reset on a restart and rulesets are off')
  if not mod then return end
  mod.init({
    race = race, CFG = CFG, DATA_DIR = DATA_DIR,
    requireAuth = requireAuth, requireFull = auth.requireFull,
    underWay = sessionUnderWay,
    jsonParse = jsonParse, jsonStringify = jsonStringify, writeFile = writeLayoutFile,
    ensureDir = ensureLayoutsDir,
    broadcast = function () broadcastState() end,
    pushAdmins = function ()
      for pid in pairs(authenticatedPlayers) do broadcastState(pid) end
    end,
    -- A different heat count is a different program: RM_onSetHeats' off path.
    dropHeatDraw = function ()
      race.heatCurrent, race.heatsDrawn = 0, false
      for _, rec in pairs(players) do
        rec.heat, rec.heatPos, rec.transferred = nil, nil, nil
        rememberIdentity(rec)
      end
    end,
  })
  race.rulesSync = mod.sync
  race.rulesWire = mod.wire
  race.rulesWarm = mod.warm
  race.rulesCount = mod.count
  race.rules = mod   -- for the server console (console.lua)
end)()

-- ===========================================================================
-- HITS AND TAKEDOWNS (hits.lua): the score a derby or a banger race keeps from
-- the contacts above. After rules.lua, whose rules it reads. Without it, or
-- without contacts.lua, nothing scores and every session runs as it did.
-- ===========================================================================
;(function ()
  local mod = race.contacts and race.optional('hits', 'hits and takedowns are not scored')
  if not mod then return end
  mod.init({
    race = race, contacts = race.contacts, displayName = displayName, requireAuth = requireAuth,
    tellAdmins = function (text, title)
      for pid in pairs(authenticatedPlayers) do
        MP.TriggerClientEvent(pid, 'RM_Notice', Util.JsonEncode({ kind = 'session', msg = title, sub = text }))
      end
    end,
    field = race.contacts.host.field,
  })
  race.hitsRules, race.hitsContact, race.hitsTick = mod.rules, mod.contact, mod.tick
  race.hitsStart, race.hitsFinish, race.hitsSync = mod.start, mod.finish, mod.sync
  race.hitsDown, race.hitsBoard, race.hitsWire = mod.down, mod.board, mod.wire
  race.hitsBest, race.hitsAnnounce, race.hitsResults = mod.best, mod.announce, mod.results
  race.hitsLast = function () return mod.last end
  -- Puts one session's score in place of another's, and hands back what was
  -- there (review.lua: a derby may have been run since the race).
  race.hitsHold = function (last)
    local was = mod.last
    mod.last = last
    return was
  end
end)()

-- ===========================================================================
-- RACE CONTROL'S CONTACTS LIST (incidents.lua): a race's contacts, and which of
-- them look like incidents. It decides nothing and penalizes nobody. Without
-- it, or without contacts.lua, there is no list.
-- ===========================================================================
;(function ()
  local mod = race.contacts and race.optional('incidents', 'there is no contacts list for race control')
  if not mod then return end
  mod.init({
    race = race, contacts = race.contacts, displayName = displayName, players = players,
    admins = function () return authenticatedPlayers end,
  })
  race.incidentsStart, race.incidentsSync, race.incidentsTick = mod.start, mod.sync, mod.tick
  race.incidentsContact, race.incidentsPlace, race.incidentsSend = mod.contact, mod.place, mod.send
  race.incidentsBetween = mod.between
end)()

-- ===========================================================================
-- AFTER THE RACE (review.lua): provisional results, race control's late rulings
-- and the drivers' reports. Without it a race is final at the flag and race
-- control's buttons stop there, as they did.
-- ===========================================================================
;(function ()
  local mod = race.optional('review', 'race control cannot rule after a race, and there are no driver reports')
  if not mod then return end
  mod.init({
    race = race, players = players, lapFirsts = lapFirsts, requireAuth = requireAuth,
    admins = function () return authenticatedPlayers end,
    -- Places, class places and the rest, as every push works them out.
    place = buildDrivers,
    classification = raceClassification, tookPart = tookPart, displayName = displayName,
    lapsDone = function (rec) return progress.lapsDone(rec) end,
    rememberIdentity = rememberIdentity, accountOf = race.accountOfRecord,
    getCurrentMap = getCurrentMap,
    again = function (out, banked) return resultsOut.again(out, banked) end,
    broadcast = function () broadcastState() end,
  })
  -- None of it may stop a session closing or the next grid forming.
  local function guard(name)
    return function (...)
      local done, a, b, c = pcall(mod[name], ...)
      if done then return a, b, c end
      print('[PhoenixRM] After the race, ' .. name .. ' failed: ' .. tostring(a))
      return nil, 'the server could not do it: see its console'
    end
  end
  race.reviewOpen, race.reviewFiled, race.reviewClose = guard('open'), guard('filed'), guard('close')
  race.reviewRule, race.reviewSettled, race.reviewSend = guard('steward'), guard('settled'), guard('send')
  race.reviewLine, race.reviewWire = mod.line, mod.wire
end)()

-- ===========================================================================
-- SAVED OVERLAY LOOKS: the style editor's looks kept by name, for every
-- streamer on the server (looks.lua). onInit reads Data/looks.json.
-- ===========================================================================
;(function ()
  local mod = race.optional('looks', 'overlay looks cannot be kept on the server')
  if not mod then return end
  mod.init({
    DATA_DIR = DATA_DIR,
    isAuthed = function (pid) return authenticatedPlayers[pid] ~= nil end,
    isFull = auth.isFull,
    jsonParse = jsonParse, jsonStringify = jsonStringify, writeFile = writeLayoutFile,
    ensureDir = ensureLayoutsDir,
  })
  race.looksWarm = mod.warm
end)()

-- ===========================================================================
-- AUTO PRACTICE: everyone timed on the loaded track between sessions, and that
-- track kept over a restart (practice.lua). onInit reads Data/practice.json.
-- ===========================================================================
;(function ()
  local mod = race.optional('practice', 'auto practice is off')
  if not mod then return end
  mod.init({
    race = race, DATA_DIR = DATA_DIR,
    jsonParse = jsonParse, jsonStringify = jsonStringify, writeFile = writeLayoutFile,
    ensureDir = ensureLayoutsDir,
    adminPayload = adminPayload,
    broadcast = function () broadcastState() end,
    currentMap = getCurrentMap,
    idle = function ()
      return race.phase == 'waiting' and not race.derbyUnderWay() and not race.dragUnderWay()
    end,
    findLayout = function (name)
      for _, l in ipairs(layoutsForCurrentMap()) do
        if l.name:lower() == name:lower() then return l end
      end
    end,
    loadPublic = function (l) race.loadPublic(l) end,
  })
  race.practiceSync     = mod.sync
  race.practiceOffer    = mod.offer
  race.practiceRemember = mod.remember
  race.practiceRestore  = mod.restore
  race.practiceWarm     = mod.warm
  race.practiceAutoOn   = function () return mod.on end
  race.practiceAutoNow  = mod.now
end)()

-- ===========================================================================
-- THE SERVER CONSOLE: `prm help` and the rest, typed where the server runs
-- (console.lua). Its commands are the Admin panel's own handlers.
-- ===========================================================================
;(function ()
  local mod = race.optional('console', 'the prm commands on the server console are off')
  if not mod then return end
  mod.init({
    RM_BUILD = RM_BUILD, CFG = CFG, race = race, auth = auth, DATA_DIR = DATA_DIR,
    getCurrentMap = getCurrentMap, onlinePlayers = onlinePlayers,
    layouts = layoutsForCurrentMap, sessionUnderWay = sessionUnderWay, paceLap = paceLapArmed,
    raceLength = function () return raceLengthLabel() end,
    signedIn = function ()
      local n = 0
      for _ in pairs(authenticatedPlayers) do n = n + 1 end
      return n
    end,
    garage = function () return getGarage() end,
  })
end)()

-- ===========================================================================
-- DRIVER ROSTER (persistent display names)
-- ===========================================================================
-- A cup needs points to follow a driver across races and restarts. The anchor
-- is an admin's decision written down: a roster entry is a name an admin gave
-- somebody. A guest is reattached only by an admin (assigning, or typing the
-- name again: applyAlias lands here). A logged-in player's entry also keeps
-- their BeamMP account id, which BeamMP auth issues and a guest never has, so
-- that account is reattached on join. Touches no race state. Roster and cup
-- live in one installer function, called below, so their locals do not count
-- against this chunk; only forward-declared names escape.
local function installRosterAndCup()

-- Assigned by the cup: binding a connection to a real driver hands over the
-- rounds its provisional entry had scored.
local cupAbsorbEntry

local ROSTER_FILE = LAYOUTS_DIR .. '/roster.json'
local MAX_ROSTER_ENTRIES = 200

-- Declared ahead of rosterRemember, which merges through it.
local rosterAbsorb

-- lazy-loaded array of { id, name, guest, provisional, account }. `guest` is
-- the name last seen on the entry, for the admin; `account` the BeamMP account
-- id it is recognized by (nil for a guest).
local roster       = nil
local rosterNextId = 1     -- persisted, so an id is never reused after a restart
-- [pid] = entry id. Runtime only: a binding is about a LIVE connection, and a
-- restored one would hand a name to whoever inherited the id.
local rosterBound  = {}

local function loadRosterFromDisk()
  local f = io.open(ROSTER_FILE, 'r')
  if not f then return {} end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(jsonParse, text)
  if not ok or type(data) ~= 'table' or type(data.entries) ~= 'table' then
    print('[PhoenixRM] Could not parse ' .. ROSTER_FILE .. ', starting with an empty roster')
    return {}
  end
  local out = {}
  local highest = 0
  for _, e in ipairs(data.entries) do
    local id = tonumber(e and e.id)
    if id and type(e.name) == 'string' and e.name ~= '' then
      out[#out + 1] = {
        id    = math.floor(id),
        name  = e.name,
        guest = (type(e.guest) == 'string' and e.guest ~= '') and e.guest or nil,
        -- Kept: rosterAbsorb only merges a provisional entry.
        provisional = e.provisional == true,
        account = (e.account ~= nil and tostring(e.account) ~= '')
          and tostring(e.account) or nil,
      }
      if id > highest then highest = math.floor(id) end
    end
  end
  rosterNextId = math.max(tonumber(data.nextId) or 0, highest + 1)
  return out
end

local function getRoster()
  if not roster then
    roster = loadRosterFromDisk()
  end
  return roster
end

local function saveRosterToDisk()
  ensureLayoutsDir()
  local f, ferr = io.open(ROSTER_FILE, 'w')
  if not f then
    print('[PhoenixRM] Could not write ' .. ROSTER_FILE .. ': ' .. tostring(ferr))
    return false
  end
  f:write(jsonStringify({ version = 1, nextId = rosterNextId, entries = getRoster() }))
  f:close()
  return true
end

local function rosterById(id)
  if not id then return nil end
  for _, e in ipairs(getRoster()) do
    if e.id == id then return e end
  end
  return nil
end

-- Case-insensitive: a retyped name need not match the capitalisation. A named
-- entry wins over a placeholder: a placeholder is named after the player's
-- BeamMP name, which can be the same as the league name an admin typed.
local function rosterByName(name)
  if type(name) ~= 'string' then return nil end
  local lower = name:lower()
  local placeholder = nil
  for _, e in ipairs(getRoster()) do
    if e.name:lower() == lower then
      if not e.provisional then return e end
      placeholder = placeholder or e
    end
  end
  return placeholder
end

local function rosterByAccount(account)
  if not account then return nil end
  for _, e in ipairs(getRoster()) do
    if e.account == account then return e end
  end
  return nil
end

-- Does whoever holds this record's id right now own it? A departed driver is
-- still scored, and a recycled id belongs to somebody else.
local function isLive(rec)
  return rec ~= nil and rec.id ~= nil and MP.GetPlayerName(rec.id) == rec.name
end

-- The BeamMP account id of a connection, or nil for a guest (auth.accountOf).
local accountOf = auth.accountOf

-- A record's account: read at join, else from BeamMP while the record is live.
local function accountFor(rec)
  if not rec then return nil end
  if rec.account then return rec.account end
  if not isLive(rec) then return nil end
  rec.account = accountOf(rec.id)
  return rec.account
end

-- Tie an entry to this connection's account. One entry per account: a
-- placeholder already holding it is merged in, a named one lets go (an admin
-- just said otherwise).
local function rosterLinkAccount(entry, rec)
  local account = accountFor(rec)
  if not entry or not account or entry.account == account then return end
  local holders = {}
  for _, e in ipairs(getRoster()) do
    if e.account == account and e.id ~= entry.id then holders[#holders + 1] = e end
  end
  for _, e in ipairs(holders) do
    if not rosterAbsorb(e, entry) then
      e.account = nil
      print(string.format('[PhoenixRM] Roster: account of %s moved from "%s" to "%s"',
        rec.name, e.name, entry.name))
    end
  end
  if entry.account then
    print(string.format('[PhoenixRM] Roster: "%s" is now recognized by the account of %s',
      entry.name, rec.name))
  end
  entry.account = account
end

-- Is this entry already claimed by somebody else who is connected right now? A
-- driver named after they had gone is bound too, and holds it against nobody.
local function rosterClaimedBy(entryId, exceptPid)
  for pid, id in pairs(rosterBound) do
    if id == entryId and pid ~= exceptPid and (not players[pid] or isLive(players[pid])) then return pid end
  end
  return nil
end

rosterEntryFor = function (rec)
  if not rec then return nil end
  -- A derby's own record keeps the id its driver left on: not once it, and the
  -- binding with it, are somebody else's.
  local owner = rec.id and players[rec.id]
  if owner and owner.name ~= rec.name then return nil end
  return rosterById(rosterBound[rec.id])
end

-- rosterClaimedBy, except a claim by the same BeamMP account: a driver who
-- dropped and rejoined on a new id is still that driver.
local function rosterHeldAgainst(entryId, rec)
  local pid = rosterClaimedBy(entryId, rec.id)
  if pid == nil then return nil end
  local account, other = accountFor(rec), players[pid]
  if account and other and other.account == account then return nil end
  return pid
end

-- disown: an admin said this connection is not that driver, so its account
-- stops being recognized too. A disconnect is not that.
rosterUnbind = function (pid, disown)
  if pid == nil then return end
  local entry = disown and rosterById(rosterBound[pid]) or nil
  rosterBound[pid] = nil
  local rec = players[pid]
  if entry and entry.account and rec and entry.account == accountFor(rec) then
    entry.account = nil
    saveRosterToDisk()
    print(string.format('[PhoenixRM] Roster: "%s" no longer recognizes %s',
      entry.name, rec.name))
  end
end

-- A driver was given a display name:
--   1. the name is in the roster: bind to THAT entry (a reconnect gets its
--      points back);
--   2. this connection is bound under another name: rename it (points stay);
--   3. neither: a new entry.
rosterRemember = function (rec)
  if not rec or not rec.alias then return nil end
  local list  = getRoster()
  local named = rosterByName(rec.alias)
  local bound = rosterById(rosterBound[rec.id])
  local entry
  if named then
    if bound and bound.id ~= named.id then
      print(string.format('[PhoenixRM] Roster: %s re-bound from "%s" to the existing entry "%s"',
        rec.name, bound.name, named.name))
      -- Their provisional points move with them.
      rosterAbsorb(bound, named)
    end
    -- The spelling just typed is the one kept.
    named.name = rec.alias
    entry = named
  elseif bound then
    print(string.format('[PhoenixRM] Roster: entry "%s" renamed to "%s"', bound.name, rec.alias))
    bound.name = rec.alias
    entry = bound
  else
    if #list >= MAX_ROSTER_ENTRIES then
      print('[PhoenixRM] Roster full (' .. MAX_ROSTER_ENTRIES .. ' entries): "'
        .. rec.alias .. '" not saved. Reset the cup or prune the roster.')
      return nil
    end
    entry = { id = rosterNextId, name = rec.alias }
    rosterNextId = rosterNextId + 1
    list[#list + 1] = entry
    print(string.format('[PhoenixRM] Roster: new entry #%d "%s"', entry.id, entry.name))
  end
  entry.provisional = nil
  -- For the admin's eyes only, never matched on (see rosterEnsure).
  entry.guest = rec.name
  rosterLinkAccount(entry, rec)
  rosterBound[rec.id] = entry.id
  saveRosterToDisk()
  return entry
end

-- Move a PROVISIONAL entry's points onto the entry it turned out to be, then
-- retire it. Never two named entries: they are two drivers.
rosterAbsorb = function (from, into)
  if not from or not into or from.id == into.id then return false end
  if not from.provisional then return false end
  if cupAbsorbEntry then cupAbsorbEntry(from.id, into.id) end
  local list = getRoster()
  for i = #list, 1, -1 do
    if list[i].id == from.id then table.remove(list, i) end
  end
  for pid, id in pairs(rosterBound) do
    if id == from.id then rosterBound[pid] = into.id end
  end
  print(string.format('[PhoenixRM] Roster: provisional entry "%s" merged into "%s"',
    from.name, into.name))
  return true
end

-- Bind a connected driver to a roster entry: THE "this player is that driver"
-- control. Refuses with a reason rather than guess (a season of points moves).
rosterBindTo = function (rec, entryId)
  if not rec then return false, 'That driver is no longer on the server.' end
  local entry = rosterById(entryId)
  if not entry then return false, 'No such driver in the roster.' end
  local heldBy = rosterClaimedBy(entry.id, rec.id)
  if heldBy then
    local other = players[heldBy]
    return false, '"' .. entry.name .. '" is already assigned to '
      .. (other and other.name or ('player ' .. tostring(heldBy)))
      .. ': unassign them first.'
  end
  rec = race.giveName(rec, entry.name, accountFor(rec))
  if not rec then
    return false, 'The name "' .. entry.name .. '" is in use by somebody else on the server.'
  end
  local previous = rosterById(rosterBound[rec.id])
  if previous and previous.id ~= entry.id then
    rosterAbsorb(previous, entry)
  end
  entry.guest = rec.name
  rosterLinkAccount(entry, rec)
  rosterBound[rec.id] = entry.id
  rememberIdentity(rec)
  saveRosterToDisk()
  print(string.format('[PhoenixRM] Roster: %s bound to "%s"', rec.name, entry.name))
  return true, rec.name .. ' is now racing as "' .. entry.name .. '".'
end

-- Delete an entry (names only; the cup removes its own side).
rosterForget = function (entryId)
  local list = getRoster()
  for i = #list, 1, -1 do
    if list[i].id == entryId then
      local gone = table.remove(list, i)
      for pid, id in pairs(rosterBound) do
        if id == entryId then
          rosterBound[pid] = nil
          local rec = players[pid]
          if rec then rec.alias = nil; rememberIdentity(rec) end
        end
      end
      saveRosterToDisk()
      print('[PhoenixRM] Roster: entry "' .. gone.name .. '" forgotten')
      return true
    end
  end
  return false
end

-- The roster for the admin panel: entries, who is bound, which are provisional.
rosterList = function ()
  local out = {}
  for i, e in ipairs(getRoster()) do
    out[i] = {
      id = e.id, name = e.name, guest = e.guest,
      provisional = e.provisional == true,
      boundPid = rosterClaimedBy(e.id, nil),
      -- Recognized on join. The id itself stays on the server.
      linked = e.account ~= nil,
    }
  end
  table.sort(out, function (a, b)
    if a.provisional ~= b.provisional then return b.provisional end
    return a.name:lower() < b.name:lower()
  end)
  return out
end

-- The entry a driver is scored against, created PROVISIONAL if none (dropping an
-- unnamed driver's points would be worse than a "Guest_4471" line to rename).
-- Sets no alias.
local function rosterEnsure(rec)
  if not rec then return nil end
  local entry = rosterEntryFor(rec)
  if entry then return entry end
  local list = getRoster()

  -- Only the DISPLAY NAME or the BeamMP ACCOUNT may find an existing entry (a
  -- disconnected driver is unbound but still named when scored). The player's
  -- own name is never matched: a guest's is random per join and would merge
  -- strangers' seasons.
  entry = rec.alias and rosterByName(rec.alias) or nil
  if entry and rosterHeldAgainst(entry.id, rec) then entry = nil end
  -- An unnamed logged-in driver keeps ONE placeholder, not one per join.
  local account = accountFor(rec)
  if not entry and account then
    entry = rosterByAccount(account)
    if entry and rosterHeldAgainst(entry.id, rec) then entry = nil end
  end

  if not entry then
    -- A provisional entry of their own: a place to keep points, not a claim.
    if #list >= MAX_ROSTER_ENTRIES then
      print('[PhoenixRM] Roster full (' .. MAX_ROSTER_ENTRIES
        .. ' entries): ' .. rec.name .. ' could not be entered')
      return nil
    end
    entry = { id = rosterNextId, name = rec.name, provisional = true }
    -- Not taken from an entry somebody else holds: only an admin moves it.
    if account and not rosterByAccount(account) then entry.account = account end
    rosterNextId = rosterNextId + 1
    list[#list + 1] = entry
    print(string.format(
      '[PhoenixRM] Roster: provisional entry #%d for %s (no display name set): '
        .. 'bind them to a driver to keep their points together',
      entry.id, entry.name))
  end
  entry.guest = rec.name
  -- A departed driver is scored but not bound: the binding would pass to the
  -- next connection given their id.
  if isLive(rec) then rosterBound[rec.id] = entry.id end
  saveRosterToDisk()
  return entry
end

-- A logged-in player whose account an admin bound before gets that driver back:
-- name, points, binding. Never a guest (no account), never an entry somebody
-- connected holds. The account is re-read: the id may be recycled.
race.rosterOnJoin = function (rec)
  if not rec then return end
  rec.account = isLive(rec) and accountOf(rec.id) or nil
  -- Into the registry too: Start Quali and Reset rebuild every record from it.
  rememberIdentity(rec)
  -- The id's registry hands a name back on the same id and name, which an
  -- account repeats on every reconnect. It yields to whoever holds it now.
  if rec.alias and aliasInUse(rec.alias, rec.id, rec.account) then
    print(string.format('[PhoenixRM] Roster: %s rejoined without "%s": somebody else has it',
      rec.name, rec.alias))
    rec.alias = nil
    rememberIdentity(rec)
  end
  local entry = rosterByAccount(rec.account)
  if not entry or rosterBound[rec.id] == entry.id then return end
  local heldBy = rosterHeldAgainst(entry.id, rec)
  if heldBy then
    print(string.format('[PhoenixRM] Roster: %s not reattached to "%s": held by %s',
      rec.name, entry.name, tostring(players[heldBy] and players[heldBy].name or heldBy)))
    return
  end
  -- A placeholder is named after them already: no display name to set.
  if not entry.provisional then
    if aliasInUse(entry.name, rec.id, rec.account) then
      print(string.format('[PhoenixRM] Roster: %s reattached to "%s" without the name: '
        .. 'somebody else on the server is using it', rec.name, entry.name))
    else
      rec.alias = entry.name
    end
  end
  entry.guest = rec.name
  rosterBound[rec.id] = entry.id
  rememberIdentity(rec)
  saveRosterToDisk()
  print(string.format('[PhoenixRM] Roster: %s recognized as "%s" by BeamMP account',
    rec.name, entry.name))
end

-- ===========================================================================
-- CUP / SERIES POINTS (isolated module)
-- ===========================================================================
-- A championship across races; only an admin ending it clears it. A CONSUMER
-- of results only: entered from finishSession (and the derby and drag ends),
-- reading the finished classification, so scoring can never affect who won. It
-- writes only its own tables and the roster, runs nothing per tick, and lives
-- on disk, so sessions, resets and restarts pass through it.

local CUP_FILE = LAYOUTS_DIR .. '/cup.json'
local CUPS_DIR = LAYOUTS_DIR .. '/cups'   -- cups that were ended, one file each
local MAX_CUP_POSITIONS = 60     -- how deep a points table may go
local MAX_CUP_POINTS    = 9999   -- per position, and per bonus
local MAX_CUP_NAME      = 40
local MAX_CUP_ROUNDS    = 200

-- Built-in scoring systems. Selecting one FILLS the table (a starting point). A
-- position past the end scores 0, so no trailing zeroes.
local CUP_PRESETS = {
  { key = '30p-aggressive', label = '30P Aggressive',
    race = { 30, 27, 25, 23, 20, 19, 18, 17, 16, 15, 14, 13,
             12, 11, 10,  9,  8,  7,  6,  5,  4,  3,  2,  1 } },
  { key = '25p-aggressive', label = '25P Aggressive',
    race = { 25, 18, 15, 12, 10, 8, 6, 4, 2, 1 } },
  { key = '25p-moderate',   label = '25P Moderate',
    race = { 25, 20, 16, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1 } },
  { key = '24p-linear',     label = '24P Linear',
    race = { 24, 23, 22, 21, 20, 19, 18, 17, 16, 15, 14, 13,
             12, 11, 10,  9,  8,  7,  6,  5,  4,  3,  2,  1 } },
  { key = '35p-folk',       label = '35P Folk Race',
    race = { 35, 30, 25, 20, 18, 16, 15, 14, 13, 12, 11,
             10,  9,  8,  7,  6,  5,  4,  3,  2,  1 } },
  -- Podium only: score in the front three or not at all.
  { key = 'collision-course', label = 'Collision Course',
    race = { 3, 2, 1 } },
}

-- Bonuses as DATA: a pot, a discipline (`kind`, so fastest lap is never paid on
-- a derby), and who wins it. A new bonus is one row; the UI builds a control
-- per row.
local CUP_BONUSES = {
  { key = 'fastestLap',  kind = 'race',  label = 'Fastest Lap',
    award = function (ctx) return ctx.awards.fastestLapPid end },
  { key = 'halfwayLed',  kind = 'race',  label = 'Halfway Led',
    award = function (ctx) return ctx.awards.halfWayPid end },
  { key = 'hardCharger', kind = 'race',  label = 'Hard Charger',
    award = function (ctx) return ctx.awards.hardChargerPid end },
  -- Derby: only a real survivor ("last man standing"), not the top of a
  -- classification where everybody was demolished.
  { key = 'derbyWin',    kind = 'derby', label = 'Last Man Standing',
    award = function (ctx) return ctx.winnerPid end },
  -- Drag: the ladder, and the night's quickest single run.
  { key = 'dragWin',     kind = 'drag',  label = 'Event Win',
    award = function (ctx) return ctx.winnerPid end },
  { key = 'dragLowET',   kind = 'drag',  label = 'Low ET',
    award = function (ctx) return ctx.lowETPid end },
}

local function cupBonusesFor(kind)
  local out = {}
  for _, b in ipairs(CUP_BONUSES) do
    if b.kind == kind then out[#out + 1] = b end
  end
  return out
end

local function cupDefaultBonus()
  local t = {}
  for _, b in ipairs(CUP_BONUSES) do t[b.key] = 0 end
  return t
end

-- Built-ins only: this seeds the cup table, so `cup` does not exist yet. Saved
-- systems: cupAnyPresetByKey.
local function cupPresetByKey(key)
  for _, p in ipairs(CUP_PRESETS) do
    if p.key == key then return p end
  end
  return nil
end

local function cupCopyTable(src)
  local out = {}
  for i, v in ipairs(src or {}) do out[i] = v end
  return out
end

local cup = {
  enabled = false,
  name    = '',
  round   = 0,        -- rounds SCORED so far; the next race is round + 1
  scoring = {
    preset = '30p-aggressive',
    race   = cupCopyTable(cupPresetByKey('30p-aggressive').race),
    -- Derbies score on their own table (a derby is not a ten-lap race), with
    -- the same default so an all-derby cup scores at once.
    derbyPreset = '30p-aggressive',
    derby  = cupCopyTable(cupPresetByKey('30p-aggressive').race),
    -- ...and drag a third: a ladder is a meeting. Same default.
    dragPreset = '30p-aggressive',
    drag   = cupCopyTable(cupPresetByKey('30p-aggressive').race),
    -- Empty: qualifying pays nothing unless told to.
    quali  = {},
    bonus  = cupDefaultBonus(),
    -- League rule: the fastest lap pays only with a finish.
    fastestLapRequiresFinish = true,
    -- What a DNF is worth (a league decision):
    --   'none'       nothing (the default)
    --   'classified' its place in the final classification, below every finisher
    --   'held'       the place it was RUNNING in when it stopped, so a retirement
    --                from second and a finish in second both score second
    dnfScoring = 'none',
  },
  -- An ARRAY: the codec emits only string keys, so an integer-keyed map would
  -- save as {} and lose every point.
  entries = {},       -- { { entryId, name, rounds = {}, adjustments = {} } }
  -- Qualifying, held until the race of its round banks it.
  pendingQuali = {},  -- { { entryId, pos, pts } }
  -- Scoring systems an admin saved, shaped like a built-in ({ key, label, race }).
  -- End Cup leaves these alone: a points table outlives the season.
  savedPresets = {},
}
local cupLoaded = false
-- broadcastCupState is forward-declared near the top, for callers above here.

-- ---------------------------------------------------------------------------
-- Persistence
-- ---------------------------------------------------------------------------
-- Beside layouts.json, not under results/, which Clear Results Cache empties.
local function cupSanitizeTable(raw, cap)
  local out = {}
  for i, v in ipairs(type(raw) == 'table' and raw or {}) do
    if i > (cap or MAX_CUP_POSITIONS) then break end
    local n = math.floor(tonumber(v) or 0)
    if n < 0 then n = 0 elseif n > MAX_CUP_POINTS then n = MAX_CUP_POINTS end
    out[i] = n
  end
  -- Trailing zeroes carry nothing (past the end scores 0).
  while #out > 0 and out[#out] == 0 do out[#out] = nil end
  return out
end

local function loadCupFromDisk()
  local f = io.open(CUP_FILE, 'r')
  if not f then return end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(jsonParse, text)
  if not ok or type(data) ~= 'table' then
    print('[PhoenixRM] Could not parse ' .. CUP_FILE .. ', starting with no cup')
    return
  end
  cup.enabled = data.enabled == true
  cup.name    = type(data.name) == 'string' and data.name:sub(1, MAX_CUP_NAME) or ''
  cup.round   = math.max(math.floor(tonumber(data.round) or 0), 0)

  -- Saved systems, sanitised like a live table; a nameless or empty one is dropped.
  -- The label is cleaned to the save rule and the key REBUILT from it, never read:
  -- the panel splices the key into Lua, and older builds stored any characters.
  -- Cleaning can merge two names; the first keeps the key, because the picker's
  -- `track by p.key` throws on a duplicate.
  cup.savedPresets = {}
  if type(data.savedPresets) == 'table' then
    local seen = {}
    for _, p in ipairs(data.savedPresets) do
      if type(p) == 'table' then
        local label = type(p.label) == 'string' and p.label or ''
        label = label:gsub('[^%w %-%_%.]', ''):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
        local key = 'saved:' .. label:lower()
        local tbl = cupSanitizeTable(p.race)
        if label ~= '' and #tbl > 0 and not seen[key] then
          seen[key] = true
          cup.savedPresets[#cup.savedPresets + 1] = { key = key, label = label, race = tbl }
        end
      end
    end
  end

  -- Only when the file carries a scoring block: a truncated file must not leave
  -- an empty points table (which reads as "nobody scored").
  if type(data.scoring) == 'table' then
    local s = data.scoring
    cup.scoring.preset = type(s.preset) == 'string' and s.preset or 'custom'
    cup.scoring.race   = cupSanitizeTable(s.race)
    cup.scoring.quali  = cupSanitizeTable(s.quali)
    -- An older cup has no derby table: fall back to the race table, not to zero.
    if s.derby ~= nil then
      cup.scoring.derby = cupSanitizeTable(s.derby)
      cup.scoring.derbyPreset = type(s.derbyPreset) == 'string' and s.derbyPreset or 'custom'
    else
      cup.scoring.derby = cupCopyTable(cup.scoring.race)
      cup.scoring.derbyPreset = cup.scoring.preset
    end
    -- Same for drag.
    if s.drag ~= nil then
      cup.scoring.drag = cupSanitizeTable(s.drag)
      cup.scoring.dragPreset = type(s.dragPreset) == 'string' and s.dragPreset or 'custom'
    else
      cup.scoring.drag = cupCopyTable(cup.scoring.race)
      cup.scoring.dragPreset = cup.scoring.preset
    end
    cup.scoring.bonus  = cupDefaultBonus()
    for _, b in ipairs(CUP_BONUSES) do
      local n = math.floor(tonumber(type(s.bonus) == 'table' and s.bonus[b.key] or 0) or 0)
      if n < 0 then n = 0 elseif n > MAX_CUP_POINTS then n = MAX_CUP_POINTS end
      cup.scoring.bonus[b.key] = n
    end
    cup.scoring.fastestLapRequiresFinish = s.fastestLapRequiresFinish ~= false
    local dnf = tostring(s.dnfScoring or 'none')
    cup.scoring.dnfScoring =
      (dnf == 'classified' or dnf == 'held') and dnf or 'none'
  end

  cup.entries = {}
  for _, e in ipairs(type(data.entries) == 'table' and data.entries or {}) do
    local id = tonumber(e and e.entryId)
    if id and type(e.name) == 'string' then
      local entry = {
        entryId = math.floor(id),
        name    = e.name,
        rounds  = {},
        adjustments = {},
      }
      for _, r in ipairs(type(e.rounds) == 'table' and e.rounds or {}) do
        if type(r) == 'table' then entry.rounds[#entry.rounds + 1] = r end
      end
      for _, a in ipairs(type(e.adjustments) == 'table' and e.adjustments or {}) do
        if type(a) == 'table' and tonumber(a.delta) then
          entry.adjustments[#entry.adjustments + 1] = a
        end
      end
      cup.entries[#cup.entries + 1] = entry
    end
  end

  cup.pendingQuali = {}
  for _, q in ipairs(type(data.pendingQuali) == 'table' and data.pendingQuali or {}) do
    if type(q) == 'table' and tonumber(q.entryId) then
      cup.pendingQuali[#cup.pendingQuali + 1] = {
        entryId = math.floor(tonumber(q.entryId)),
        pos     = math.floor(tonumber(q.pos) or 0),
        pts     = math.floor(tonumber(q.pts) or 0),
      }
    end
  end
end

local function getCup()
  if not cupLoaded then
    cupLoaded = true
    loadCupFromDisk()
    if cup.enabled then
      print(string.format('[PhoenixRM] Cup "%s" resumed: round %d, %d driver(s)',
        cup.name ~= '' and cup.name or 'unnamed', cup.round, #cup.entries))
    end
  end
  return cup
end

-- The cup as its file holds it. A kept cup (keepCup) is the same, so putting
-- one back is a copy.
local function cupText()
  return jsonStringify({
    version      = 1,
    enabled      = getCup().enabled,
    name         = cup.name,
    round        = cup.round,
    scoring      = cup.scoring,
    entries      = cup.entries,
    pendingQuali = cup.pendingQuali,
    savedPresets = cup.savedPresets,
  })
end

-- Saving IS publishing: every change comes through here, so clients always hear.
local function saveCupToDisk()
  if broadcastCupState then broadcastCupState() end
  ensureLayoutsDir()
  local f, ferr = io.open(CUP_FILE, 'w')
  if not f then
    print('[PhoenixRM] Could not write ' .. CUP_FILE .. ': ' .. tostring(ferr))
    return false
  end
  f:write(cupText())
  f:close()
  return true
end

-- Has this cup anything to lose: a round banked, or a driver with an entry.
local function cupHasPoints()
  return getCup().round > 0 or #cup.entries > 0
end

-- Before its points go, the cup is written to a dated file of its own in
-- cups/, never over another. The path, or nil and why.
local function keepCup()
  ensureLayoutsDir()
  makeDirectory(CUPS_DIR)
  local name = cup.name:gsub('[^%w%-_]+', '_'):gsub('^_+', ''):gsub('_+$', '')
  local base = CUPS_DIR .. '/' .. os.date('%Y-%m-%d_%H-%M-%S') .. (name ~= '' and '_' .. name or '')
  local path, n = base .. '.json', 1
  while true do
    local probe = io.open(path, 'r')
    if not probe then break end
    probe:close()
    n = n + 1
    path = base .. '_' .. n .. '.json'
  end
  local f, err = io.open(path, 'w')
  if not f then return nil, tostring(err) end
  local ok, werr = f:write(cupText())
  f:close()
  if not ok then return nil, tostring(werr) end
  return path
end

-- A cup's points are about to go: only for a full admin, and only once they are
-- kept. True to go on. Nothing to lose is nothing to ask for.
local function cupLetGo(pid)
  if not cupHasPoints() then return true end
  if not auth.requireFull(pid) then return false end
  local path, err = keepCup()
  if not path then
    MP.SendChatMessage(pid, '[PhoenixRM] The cup was NOT ended: a copy of it could not be '
      .. 'written on the server (' .. err .. ').')
    print('[PhoenixRM] Cup not ended: could not write a copy to ' .. CUPS_DIR .. ': ' .. err)
    return false
  end
  MP.SendChatMessage(pid, '[PhoenixRM] The old standings are kept on the server: ' .. path)
  print('[PhoenixRM] Cup "' .. cup.name .. '" kept in ' .. path)
  return true
end

-- ---------------------------------------------------------------------------
-- Standings
-- ---------------------------------------------------------------------------
-- Totals are DERIVED, never stored: a stored total would disagree with the
-- breakdown the first time anything was corrected. Each discipline is totalled
-- on its own and the grand total derived from them. `upTo`: as of that round.
local function cupEntryTotals(e, upTo)
  local rounds = e.rounds
  if upTo then
    rounds = {}
    for _, r in ipairs(e.rounds) do
      if (tonumber(r.round) or 0) <= upTo then rounds[#rounds + 1] = r end
    end
  end
  local t = {
    race  = { rounds = 0, wins = 0, points = 0, quali = 0, bonus = 0, hits = 0, total = 0 },
    derby = { rounds = 0, wins = 0, points = 0, bonus = 0, total = 0 },
    drag  = { rounds = 0, wins = 0, points = 0, bonus = 0, total = 0 },
    adjust = 0, rounds = #rounds, total = 0,
  }
  for _, r in ipairs(rounds) do
    -- No recognised kind is a race (written before the others existed).
    local kind = (r.kind == 'derby' or r.kind == 'drag') and r.kind or 'race'
    local side = t[kind]
    side.rounds = side.rounds + 1
    side.points = side.points + (tonumber(r.racePts) or 0)
    -- A race is won by finishing first, a derby by being last running and a drag
    -- meeting by taking the ladder. Topping an ended-early classification wins
    -- nothing, or the wins column would disagree with the bonus.
    if kind == 'race' then
      if tonumber(r.racePos) == 1 then side.wins = side.wins + 1 end
    elseif r.status == 'winner' then
      side.wins = side.wins + 1
    end
    for _, b in ipairs(CUP_BONUSES) do
      side.bonus = side.bonus + (tonumber(r.bonus and r.bonus[b.key]) or 0)
    end
    if kind == 'race' then
      t.race.quali = t.race.quali + (tonumber(r.qualiPts) or 0)
      t.race.hits  = t.race.hits + (tonumber(r.hitPts) or 0)
    end
  end
  t.race.total  = t.race.points + t.race.quali + t.race.bonus + t.race.hits
  t.derby.total = t.derby.points + t.derby.bonus
  t.drag.total  = t.drag.points + t.drag.bonus
  for _, a in ipairs(e.adjustments) do
    t.adjust = t.adjust + (tonumber(a.delta) or 0)
  end
  -- Adjustments correct the CUP standing, outside every discipline.
  t.total = t.race.total + t.derby.total + t.drag.total + t.adjust
  return t
end

-- Cup standings, best first; ties on wins, then the earlier entry. Each row has
-- a combined position and one per discipline. As of round `upTo`, among the
-- entries `only` holds, when given.
local function cupStandings(upTo, only)
  local list = {}
  for _, e in ipairs(getCup().entries) do
    local t = (not only or only[e.entryId]) and cupEntryTotals(e, upTo)
    list[#list + 1] = t and {
      entryId  = e.entryId,
      name     = e.name,
      rounds   = t.rounds,
      -- Race side.
      raceRounds = t.race.rounds, raceWins = t.race.wins,
      racePts  = t.race.points, qualiPts = t.race.quali,
      raceBonusPts = t.race.bonus, raceHitPts = t.race.hits, raceTotal = t.race.total,
      -- Derby side.
      derbyRounds = t.derby.rounds, derbyWins = t.derby.wins,
      derbyPts = t.derby.points, derbyBonusPts = t.derby.bonus,
      derbyTotal = t.derby.total,
      -- Drag side.
      dragRounds = t.drag.rounds, dragWins = t.drag.wins,
      dragPts = t.drag.points, dragBonusPts = t.drag.bonus,
      dragTotal = t.drag.total,
      -- Combined.
      wins      = t.race.wins + t.derby.wins + t.drag.wins,
      bonusPts  = t.race.bonus + t.derby.bonus + t.drag.bonus,
      adjustPts = t.adjust,
      total     = t.total,
      -- The ledger, so the right adjustment can be removed.
      adjustments = e.adjustments,
    } or nil
  end
  local function rank(field, winField, posField)
    table.sort(list, function (a, b)
      if a[field] ~= b[field] then return a[field] > b[field] end
      if a[winField] ~= b[winField] then return a[winField] > b[winField] end
      return a.entryId < b.entryId
    end)
    for i, row in ipairs(list) do row[posField] = i end
  end
  rank('raceTotal',  'raceWins',  'racePos')
  rank('derbyTotal', 'derbyWins', 'derbyPos')
  rank('dragTotal',  'dragWins',  'dragPos')
  -- Combined last, so the array is left in the order the summary shows.
  rank('total', 'wins', 'pos')
  return list
end

-- ---------------------------------------------------------------------------
-- Broadcast
-- ---------------------------------------------------------------------------
-- The cup has its own channel (RM_CupUpdate), pushed on change, never folded
-- into the 3 Hz state broadcast. Presets and bonuses ride along so the panel
-- renders what the server supports.

-- Built-ins, then saved systems. Every preset LOAD goes through this.
local function cupAnyPresetByKey(key)
  local builtin = cupPresetByKey(key)
  if builtin then return builtin end
  for _, p in ipairs(cup.savedPresets or {}) do
    if p.key == key then return p end
  end
  return nil
end

-- The picker's list: built-ins, then saved systems (flagged: only those Delete).
local function cupPresetList()
  local out = {}
  for _, p in ipairs(CUP_PRESETS) do
    out[#out + 1] = { key = p.key, label = p.label }
  end
  for _, p in ipairs(cup.savedPresets or {}) do
    out[#out + 1] = { key = p.key, label = p.label, saved = true }
  end
  return out
end

-- The bonus registry for the panel; `kind` groups each under its table.
local function cupBonusList()
  local out = {}
  for i, b in ipairs(CUP_BONUSES) do
    out[i] = {
      key   = b.key,
      kind  = b.kind,
      label = b.label,
      value = cup.scoring.bonus[b.key] or 0,
    }
  end
  return out
end

broadcastCupState = function (targetPid)
  if race.standIn then return end
  MP.TriggerClientEvent(targetPid or -1, 'RM_CupUpdate', Util.JsonEncode({
    rmProtocol   = RM_PROTOCOL,
    cupEnabled   = getCup().enabled,
    -- Does a cup EXIST, not is it scoring: a paused cup must not read as "No cup
    -- running" beside Start New Cup.
    cupExists    = (cup.name ~= '' or cup.round > 0 or #cup.entries > 0),
    cupName      = cup.name,
    round        = cup.round,
    preset       = cup.scoring.preset,
    racePoints   = cup.scoring.race,
    derbyPreset  = cup.scoring.derbyPreset,
    derbyPoints  = cup.scoring.derby,
    dragPreset   = cup.scoring.dragPreset,
    dragPoints   = cup.scoring.drag,
    qualiPoints  = cup.scoring.quali,
    bonuses      = cupBonusList(),
    presets      = cupPresetList(),
    fastestLapRequiresFinish = cup.scoring.fastestLapRequiresFinish,
    dnfScoring   = cup.scoring.dnfScoring,
    -- Qualifying entries waiting for the next race to bank them.
    pendingQuali = #cup.pendingQuali,
    standings    = cupStandings(),
    -- The roster and who is connected, for the admin to pair up.
    roster       = rosterList and rosterList() or {},
    connected    = (function ()
      local out = {}
      for _, rec in pairs(players) do
        local entry = rosterEntryFor and rosterEntryFor(rec)
        -- Gone, so unbound: what they did still scores by name or account
        -- (rosterEnsure).
        if rec.away and not entry then
          entry = rosterByName(rec.alias) or rosterByAccount(rec.account)
        end
        out[#out + 1] = {
          pid = rec.id, guest = rec.name, alias = rec.alias,
          entryId = entry and entry.id or nil,
          -- No BeamMP account: never recognized on join.
          isGuest = accountFor(rec) == nil,
          -- Listed until the next grid, so their result can still be assigned.
          away = rec.away,
        }
      end
      table.sort(out, function (a, b) return a.pid < b.pid end)
      return out
    end)(),
  }))
end

function RM_onCupRequestState(pid)
  broadcastCupState(pid)
end

-- A join or a leave: who is on the server rides the cup broadcast, which goes
-- out on a change to the cup. To the admins, whose lists name and assign them.
function race.cupListSend()
  for admin in pairs(authenticatedPlayers) do broadcastCupState(admin) end
end

-- ---------------------------------------------------------------------------
-- Scoring
-- ---------------------------------------------------------------------------
local function cupFindEntry(entryId)
  for _, e in ipairs(getCup().entries) do
    if e.entryId == entryId then return e end
  end
  return nil
end

-- The cup entry for a driver, created on first sight. Keyed by roster entry, so
-- points survive a reconnect.
local function cupEntryFor(rec)
  local rosterEntry = rosterEnsure(rec)
  if not rosterEntry then return nil end
  local e = cupFindEntry(rosterEntry.id)
  if e then
    -- The roster owns the name.
    e.name = rosterEntry.name
    return e
  end
  e = { entryId = rosterEntry.id, name = rosterEntry.name, rounds = {}, adjustments = {} }
  cup.entries[#cup.entries + 1] = e
  return e
end

-- This driver's championship total, or nil with no entry. READ-ONLY: cupEntryFor
-- would enrol everyone a heat draw looks at. nil, not 0: the draw sorts "not
-- raced" apart from "scored nothing".
cupSeasonPoints = function (rec)
  local rosterEntry = rosterEntryFor and rosterEntryFor(rec) or nil
  if not rosterEntry then return nil end
  local e = cupFindEntry(rosterEntry.id)
  if not e then return nil end
  return cupEntryTotals(e).total
end

local function cupPointsFor(tableRef, pos)
  if not pos or pos < 1 then return 0 end
  return tonumber(tableRef[pos]) or 0
end

-- The qualifying ORDER, by best lap. Not qualiClassification(), which sorts by
-- grid slot: when qualifying ends that is where a driver STARTED it. No lap, no
-- position: left out.
local function cupQualiOrder()
  local list = {}
  for _, rec in pairs(players) do
    if rec.qualiBest then list[#list + 1] = rec end
  end
  table.sort(list, function (a, b)
    if a.qualiBest ~= b.qualiBest then return a.qualiBest < b.qualiBest end
    return a.id < b.id
  end)
  return list
end

-- Qualifying ended: work out its points and HOLD them for the race's round.
local function cupScoreQuali()
  if #cup.scoring.quali == 0 then return end   -- qualifying points are off
  cup.pendingQuali = {}
  for i, rec in ipairs(cupQualiOrder()) do
    local entry = cupEntryFor(rec)
    if entry then
      cup.pendingQuali[#cup.pendingQuali + 1] = {
        entryId = entry.entryId,
        pos     = i,
        pts     = cupPointsFor(cup.scoring.quali, i),
      }
    end
  end
  saveCupToDisk()
  print(string.format('[PhoenixRM] Cup: qualifying scored for %d driver(s), held for round %d',
    #cup.pendingQuali, cup.round + 1))
end

local function cupPendingFor(entryId)
  for _, q in ipairs(cup.pendingQuali) do
    if q.entryId == entryId then return q end
  end
  return nil
end

-- Pay out one discipline's bonuses (only its `kind`, so a derby never gets a
-- fastest lap); a zero bonus pays nothing. `byPid` maps a player id to the row
-- being written; a winner nobody scored is dropped.
local function cupAwardBonuses(kind, ctx, byPid)
  -- Said once, not again with every late ruling.
  local print = race.standIn and function () end or print
  for _, b in ipairs(cupBonusesFor(kind)) do
    local worth = tonumber(cup.scoring.bonus[b.key]) or 0
    if worth > 0 then
      local ok, winner = pcall(b.award, ctx)
      local target = ok and winner and byPid[winner] or nil
      if target then
        if b.key == 'fastestLap' and cup.scoring.fastestLapRequiresFinish
            and not target.classified then
          print('[PhoenixRM] Cup: fastest lap bonus withheld: ' .. target.entry.name
            .. ' did not finish')
        else
          target.row.bonus[b.key] = worth
          print(string.format('[PhoenixRM] Cup: %s +%d (%s)',
            target.entry.name, worth, b.label))
        end
      end
    end
  end
end

-- What each driver's row earned for its place, from the classification as it
-- stands: a finisher scores their place, a DSQ nothing (always), a DNF by
-- dnfScoring; then the bonuses. Also run again for a late ruling
-- (race.cupRescore), so qualifying's and the hits' points are not in here.
local function cupFillRace(final, byPid)
  for i, rec in ipairs(final) do
    local it = byPid[rec.id]
    if it then
      local classified = rec.finishTime ~= nil and rec.status ~= 'dsq'
      local dnf = rec.status == 'dnf'
      -- The position this driver is credited with, or nil for none at all.
      local scorePos = classified and i or nil
      if dnf then
        if cup.scoring.dnfScoring == 'classified' then
          scorePos = i
        elseif cup.scoring.dnfScoring == 'held' then
          -- The place they were RUNNING in; the classification if they stopped
          -- before a running order existed.
          scorePos = rec.heldPos or rec.dnfPos or i
        end
      end
      local r = it.row
      -- Only a real finish is a finishing position (and a win).
      r.racePos = classified and i or nil
      r.dnfPos  = dnf and scorePos or nil
      r.racePts = scorePos and cupPointsFor(cup.scoring.race, scorePos) or 0
      r.status  = classified and 'classified' or (rec.status == 'dsq' and 'dsq' or 'dnf')
      r.bonus   = {}
      it.classified = classified
    end
  end
  cupAwardBonuses('race', { awards = sessionAwards(final), final = final }, byPid)
end

-- A race ended. This is the only place a race round is banked. Returns the
-- round, and what a late ruling fills in again (race.cupRescore).
local function cupScoreRace()
  if cup.round >= MAX_CUP_ROUNDS then
    print('[PhoenixRM] Cup: round limit reached (' .. MAX_CUP_ROUNDS .. '), not scoring')
    return
  end
  local final  = raceClassification()
  local round  = cup.round + 1

  local scored, byPid = 0, {}
  for _, rec in ipairs(final) do
    local entry = cupEntryFor(rec)
    if entry then
      local pending = cupPendingFor(entry.entryId)
      local row = {
        kind     = 'race',
        round    = round,
        qualiPos = pending and pending.pos or nil,
        qualiPts = pending and pending.pts or 0,
        -- Hit points (hits.lua), when they count here: whole ones, a half up.
        hitPts   = race.hitCup == true and rec.hit and math.floor((rec.hit.p or 0) + 0.5) or nil,
      }
      entry.rounds[#entry.rounds + 1] = row
      byPid[rec.id] = { entry = entry, row = row }
      scored = scored + 1
    end
  end
  cupFillRace(final, byPid)

  cup.round = round
  cup.pendingQuali = {}
  saveCupToDisk()

  local standings = cupStandings()
  local leader = standings[1]
  print(string.format('[PhoenixRM] Cup "%s" round %d scored for %d driver(s)',
    cup.name ~= '' and cup.name or 'unnamed', round, scored))
  if leader then
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] Cup round %d scored: %s leads on %d point%s.',
      round, leader.name, leader.total, leader.total == 1 and '' or 's'))
  end
  -- The round this race banked, for the results file about to be written. With
  -- it, as they are now, the points tables and who is in the cup.
  local entries = {}
  for _, e in ipairs(cup.entries) do entries[e.entryId] = true end
  return round, { round = round, byPid = byPid, entries = entries,
    scoring = jsonParse(jsonStringify(cup.scoring)) }
end

-- The round `held` (cupScoreRace) banked, scored again from the classification
-- as race control has it now, on the points tables it was scored on. False when
-- none of its rows are in the cup any more: it was ended, or the round dropped.
-- Not saved here: race.cupSave, once the live race is back.
race.cupRescore = function (held)
  local where = {}
  for _, e in ipairs(getCup().entries) do
    for _, r in ipairs(e.rounds) do where[r] = e end
  end
  local any = false
  for pid, it in pairs(held.byPid) do
    it.entry = where[it.row]
    if it.entry then any = true else held.byPid[pid] = nil end
  end
  if not any then return false end
  local now = cup.scoring
  cup.scoring = held.scoring
  local done, err = pcall(cupFillRace, raceClassification(), held.byPid)
  cup.scoring = now
  if not done then error(err, 0) end
  return true
end
race.cupSave = function () saveCupToDisk() end

-- A derby ended: one round on the derby side. `classification` is the winner,
-- anyone still running, then the eliminated, last out first. Unlike a race,
-- EVERYBODY in it scores (elimination is how a derby ends). Only a real
-- survivor is 'winner': a derby can end with nobody alive.
local function cupScoreDerby(classification, info)
  if cup.round >= MAX_CUP_ROUNDS then
    print('[PhoenixRM] Cup: round limit reached (' .. MAX_CUP_ROUNDS .. '), not scoring')
    return
  end
  local round = cup.round + 1
  local winnerPid = nil
  for _, rec in ipairs(classification) do
    if rec.status == 'winner' then winnerPid = rec.id; break end
  end

  local scored, byPid = 0, {}
  for i, rec in ipairs(classification) do
    local entry = cupEntryFor(rec)
    if entry then
      local row = {
        kind    = 'derby',
        round   = round,
        racePos = i,
        racePts = cupPointsFor(cup.scoring.derby, i),
        bonus   = {},
        status  = rec.status == 'winner' and 'winner'
          or (rec.status == 'alive' and 'survived' or 'eliminated'),
      }
      entry.rounds[#entry.rounds + 1] = row
      -- `classified` is the fastest-lap rule's (a race concept): true here.
      byPid[rec.id] = { entry = entry, row = row, classified = true }
      scored = scored + 1
    end
  end

  -- A derby decided on points may be won by a car that was out: the Last Man
  -- Standing bonus is still the survivor's (false: nobody survived).
  local standing = winnerPid
  if info and info.lastStanding ~= nil then standing = info.lastStanding or nil end
  cupAwardBonuses('derby', { winnerPid = standing, duration = info and info.duration }, byPid)

  cup.round = round
  -- Held qualifying points belong to a RACE round: a derby leaves them.
  saveCupToDisk()

  local standings = cupStandings()
  local leader = standings[1]
  print(string.format('[PhoenixRM] Cup "%s" round %d (derby) scored for %d driver(s)',
    cup.name ~= '' and cup.name or 'unnamed', round, scored))
  if leader then
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] Cup round %d (derby) scored: %s leads on %d point%s.',
      round, leader.name, leader.total, leader.total == 1 and '' or 's'))
  end
  -- The round this derby banked, for the results file about to be written.
  return round
end

-- A drag tournament ended: the only place a drag round is banked. Every entrant
-- scores, as with a derby, from the order the ladder handed over.
local function cupScoreDrag(classification, info)
  if cup.round >= MAX_CUP_ROUNDS then
    print('[PhoenixRM] Cup: round limit reached (' .. MAX_CUP_ROUNDS .. '), not scoring')
    return
  end
  local round = cup.round + 1
  -- The ladder calls its winner `champion`, a derby `winner`: both accepted. An
  -- entrant who has left has no id, and is known by their own row instead.
  local winner = nil
  for _, rec in ipairs(classification) do
    if rec.status == 'champion' or rec.status == 'winner' then
      winner = rec
      break
    end
  end

  local scored, byPid = 0, {}
  for i, rec in ipairs(classification) do
    local entry = cupEntryFor(rec)
    if entry then
      local row = {
        kind    = 'drag',
        round   = round,
        racePos = i,
        racePts = cupPointsFor(cup.scoring.drag, i),
        bonus   = {},
        -- 'winner' is the ladder taken, not the top of a half-run order. The ROW
        -- says 'winner' either way: cupEntryTotals counts on that word.
        status  = rec == winner and 'winner' or 'out',
      }
      entry.rounds[#entry.rounds + 1] = row
      -- `classified` is the fastest-lap rule's (a race concept): true here.
      byPid[rec.id or rec] = { entry = entry, row = row, classified = true }
      scored = scored + 1
    end
  end

  cupAwardBonuses('drag', {
    winnerPid = winner and (winner.id or winner),
    -- The meeting's quickest single pass, often not the winner's.
    lowETPid  = info and info.lowETPid,
  }, byPid)

  cup.round = round
  -- Held qualifying points belong to a RACE round: a ladder leaves them.
  saveCupToDisk()

  local standings = cupStandings()
  local leader = standings[1]
  print(string.format('[PhoenixRM] Cup "%s" round %d (drag) scored for %d driver(s)',
    cup.name ~= '' and cup.name or 'unnamed', round, scored))
  if leader then
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] Cup round %d (drag) scored: %s leads on %d point%s.',
      round, leader.name, leader.total, leader.total == 1 and '' or 's'))
  end
  return round
end

-- THE entry points, filling the forward declarations. Returns the round a RACE
-- banked, for the results file; qualifying (held, not banked), a cup that is
-- off and one at its round cap return nil.
cupOnSessionComplete = function (kind)
  if not getCup().enabled then return nil end
  if kind == 'quali' then
    cupScoreQuali()
    return nil
  end
  return cupScoreRace()
end

-- The round just banked, as results-file lines; the one call that READS the
-- cup, after the classification is final. `round` is handed down rather than
-- read from cup.round: at the round cap they differ, and this would print the
-- PREVIOUS event's points. nil when there is nothing to say.
cupResultsLines = function (round, banked)
  -- A corrected result keeps its cup lines though the cup was paused since.
  if not round or not (getCup().enabled or race.standIn) then return nil end
  local scoring = banked and banked.scoring or cup.scoring

  -- What each driver scored THIS round, keyed by entry.
  local roundBy, anyRow = {}, false
  for _, e in ipairs(cup.entries) do
    for _, r in ipairs(e.rounds) do
      if r.round == round then
        roundBy[e.entryId] = r
        anyRow = true
        break
      end
    end
  end
  if not anyRow then return nil end

  local lines = {}
  local function add(s) lines[#lines + 1] = s end
  local function bonusOf(r)
    local n = 0
    for _, b in ipairs(CUP_BONUSES) do n = n + (tonumber(r.bonus and r.bonus[b.key]) or 0) end
    return n
  end

  -- The Hits column, only in a round that paid some.
  local hitCol = false
  for _, r in pairs(roundBy) do hitCol = hitCol or tonumber(r.hitPts) ~= nil end
  local function hits(v) return hitCol and string.format('%-6s ', v) or '' end

  local preset = cupPresetByKey(scoring.preset)
  add('')
  add(string.format('--- CUP: %s (round %d) ---',
    cup.name ~= '' and cup.name or 'unnamed cup', round))
  add(string.format(' Scoring: %s to P%d%s | DNF: %s',
    preset and preset.label or 'custom', #scoring.race,
    #scoring.quali > 0 and (', qualifying to P' .. #scoring.quali) or '',
    scoring.dnfScoring))
  -- One table, in championship order: today's points and where they leave you.
  -- As of this round: another may have been banked, and drivers entered, since
  -- (review.lua).
  local standings = cupStandings(round, banked and banked.entries)
  add(string.format('%-5s %-22s %-6s %-6s %-6s %s%-7s %s',
    'Pos', 'Driver', 'Race', 'Quali', 'Bonus', hits('Hits'), 'Round', 'Total'))
  for _, s in ipairs(standings) do
    local r = roundBy[s.entryId]
    local racePts  = r and (tonumber(r.racePts) or 0) or 0
    local qualiPts = r and (tonumber(r.qualiPts) or 0) or 0
    local bonusPts = r and bonusOf(r) or 0
    local hitPts   = r and (tonumber(r.hitPts) or 0) or 0
    local roundPts = racePts + qualiPts + bonusPts + hitPts
    -- Dashes for a driver not in this round: absent is not zero.
    add(string.format('P%-4d %-22s %-6s %-6s %-6s %s%-7s %d',
      s.pos, s.name,
      r and tostring(racePts)  or '-',
      r and tostring(qualiPts) or '-',
      r and tostring(bonusPts) or '-',
      hits(r and tostring(hitPts) or '-'),
      r and tostring(roundPts) or '-',
      s.total))
  end
  -- Which bonuses were paid, and to whom (a "+2" does not say what for).
  local paid = {}
  for _, b in ipairs(CUP_BONUSES) do
    for _, e in ipairs(cup.entries) do
      local r = roundBy[e.entryId]
      local worth = r and tonumber(r.bonus and r.bonus[b.key]) or nil
      if worth and worth > 0 then
        paid[#paid + 1] = string.format(' %s: %s (+%d)', b.label, e.name, worth)
      end
    end
  end
  if #paid > 0 then
    add('')
    add(' BONUSES THIS ROUND')
    for _, l in ipairs(paid) do add(l) end
  end
  -- Adjustments are listed, or the totals cannot be checked.
  local adjusted = {}
  for _, s in ipairs(standings) do
    if (s.adjustPts or 0) ~= 0 then
      adjusted[#adjusted + 1] = string.format(' %s: %+d (manual adjustment%s)',
        s.name, s.adjustPts, #(s.adjustments or {}) == 1 and '' or 's')
    end
  end
  if #adjusted > 0 then
    add('')
    add(' ADJUSTMENTS INCLUDED IN THE TOTALS')
    for _, l in ipairs(adjusted) do add(l) end
  end
  return lines
end

-- The round a derby banked, as cupOnSessionComplete; nil when nothing scored.
cupOnDerbyComplete = function (classification, info)
  if not getCup().enabled then return nil end
  -- An empty derby table means derbies do not count in THIS cup: no round and
  -- no derby bonus either (as qualifying).
  if #cup.scoring.derby == 0 then return nil end
  if type(classification) ~= 'table' or #classification == 0 then return nil end
  return cupScoreDerby(classification, info)
end

-- The same for a drag tournament: an empty drag table pays no round and no
-- drag bonus.
cupOnDragComplete = function (classification, info)
  if not getCup().enabled then return nil end
  if #cup.scoring.drag == 0 then return nil end
  if type(classification) ~= 'table' or #classification == 0 then return nil end
  return cupScoreDrag(classification, info)
end

-- ---------------------------------------------------------------------------
-- Admin events
-- ---------------------------------------------------------------------------
function RM_onCupSetEnabled(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  getCup().enabled = data.enabled == true or data.enabled == 1
  saveCupToDisk()
  print('[PhoenixRM] Cup points ' .. (cup.enabled and 'ENABLED' or 'disabled')
    .. ' by ' .. (MP.GetPlayerName(pid) or pid))
end

-- Start a NEW cup, clearing the old one (hence separate from enabling it).
function RM_onCupStart(pid, rawData)
  if not requireAuth(pid) then return end
  local name = decodeString(rawData, 'name') or ''
  name = name:gsub('%s+', ' '):gsub('^%s', ''):gsub('%s$', ''):sub(1, MAX_CUP_NAME)
  if name:find('[^%w %-%_%.]') then
    print('[PhoenixRM] Cup name rejected: letters, digits, spaces and - _ . only')
    return
  end
  getCup()
  -- Over a paused cup this discards it, as End Cup does.
  if not cupLetGo(pid) then return end
  cup.name    = name
  cup.round   = 0
  cup.entries = {}
  cup.pendingQuali = {}
  cup.enabled = true
  saveCupToDisk()
  MP.SendChatMessage(-1, '[PhoenixRM] Cup started: '
    .. (name ~= '' and name or 'unnamed') .. '. Points now count across races.')
  print('[PhoenixRM] Cup "' .. name .. '" started by ' .. (MP.GetPlayerName(pid) or pid))
end

-- End the cup and clear its points, kept in cups/ first (cupLetGo). The roster
-- stays (names are not cup property).
function RM_onCupReset(pid)
  if not requireAuth(pid) then return end
  getCup()
  if not cupLetGo(pid) then return end
  local was, rounds = cup.name, cup.round
  cup.enabled = false
  cup.name    = ''
  cup.round   = 0
  cup.entries = {}
  cup.pendingQuali = {}
  saveCupToDisk()
  MP.SendChatMessage(-1, '[PhoenixRM] Cup ended and standings cleared.')
  print(string.format('[PhoenixRM] Cup "%s" (%d round(s)) reset by %s',
    was ~= '' and was or 'unnamed', rounds, MP.GetPlayerName(pid) or pid))
end

-- Load a preset into a points table; `target` defaults to the race table.
function RM_onCupSetPreset(pid, rawData)
  if not requireAuth(pid) then return end
  local key = decodeString(rawData, 'preset')
  local preset = key and cupAnyPresetByKey(key)
  if not preset then
    print('[PhoenixRM] Unknown cup scoring preset: ' .. tostring(key))
    return
  end
  local sent = decodeString(rawData, 'target')
  local target = (sent == 'derby' or sent == 'drag') and sent or 'race'
  getCup()
  if target == 'drag' then
    cup.scoring.dragPreset = preset.key
    cup.scoring.drag = cupCopyTable(preset.race)
  elseif target == 'derby' then
    cup.scoring.derbyPreset = preset.key
    cup.scoring.derby = cupCopyTable(preset.race)
  else
    cup.scoring.preset = preset.key
    cup.scoring.race = cupCopyTable(preset.race)
  end
  saveCupToDisk()
  print('[PhoenixRM] Cup ' .. target .. ' scoring preset "' .. preset.label
    .. '" applied by ' .. (MP.GetPlayerName(pid) or pid))
end

-- Save the RACE table as a named system, outliving the cup. One table only: a
-- bundle would need a format and a merge rule.
local MAX_SAVED_PRESETS = 30
local MAX_PRESET_NAME   = 28

function RM_onCupSavePreset(pid, rawData)
  if not requireAuth(pid) then return end
  local name = decodeString(rawData, 'name')
  if type(name) ~= 'string' then return end
  name = name:gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
  if name == '' then
    MP.SendChatMessage(pid, '[PhoenixRM] A saved scoring system needs a name.')
    return
  end
  -- The cup name's rule. A moderator can save one, and the key is spliced into
  -- Lua in every admin's panel: luaStr escapes it there, this keeps it plain.
  if name:find('[^%w %-%_%.]') then
    MP.SendChatMessage(pid, '[PhoenixRM] A scoring system name can use letters, '
      .. 'digits, spaces and - _ . only.')
    return
  end
  if #name > MAX_PRESET_NAME then name = name:sub(1, MAX_PRESET_NAME) end
  getCup()
  if #cup.scoring.race == 0 then
    MP.SendChatMessage(pid, '[PhoenixRM] There is nothing to save: the race points table is empty.')
    return
  end
  -- Namespaced: a saved system cannot shadow a built-in key.
  local key = 'saved:' .. name:lower()
  local entry = { key = key, label = name, race = cupCopyTable(cup.scoring.race) }
  local replaced = false
  for i, existing in ipairs(cup.savedPresets) do
    if existing.key == key then cup.savedPresets[i] = entry; replaced = true; break end
  end
  if not replaced then
    if #cup.savedPresets >= MAX_SAVED_PRESETS then
      MP.SendChatMessage(pid, '[PhoenixRM] Too many saved scoring systems; delete one first.')
      return
    end
    cup.savedPresets[#cup.savedPresets + 1] = entry
  end
  saveCupToDisk()
  local msg = string.format('[PhoenixRM] Scoring system "%s" %s by %s (%d position%s deep)',
    name, replaced and 'updated' or 'saved', MP.GetPlayerName(pid) or pid,
    #entry.race, #entry.race == 1 and '' or 's')
  MP.SendChatMessage(-1, msg)
  print(msg)
end

-- Delete a saved system; a built-in says so rather than doing nothing.
function RM_onCupDeletePreset(pid, rawData)
  if not requireAuth(pid) then return end
  local key = decodeString(rawData, 'preset')
  if type(key) ~= 'string' or key == '' then return end
  getCup()
  for i, p in ipairs(cup.savedPresets) do
    if p.key == key then
      table.remove(cup.savedPresets, i)
      saveCupToDisk()
      print('[PhoenixRM] Saved scoring system "' .. p.label .. '" deleted by '
        .. (MP.GetPlayerName(pid) or pid))
      return
    end
  end
  MP.SendChatMessage(pid, '[PhoenixRM] That scoring system is built in and cannot be deleted.')
end

-- Custom scoring: every field optional, a present one replaced outright.
function RM_onCupSetScoring(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  getCup()
  local touched = false
  if type(data.race) == 'table' then
    cup.scoring.race = cupSanitizeTable(data.race)
    -- Hand-edited: no longer a preset, so the UI does not name one over it.
    cup.scoring.preset = 'custom'
    touched = true
  end
  if type(data.derby) == 'table' then
    cup.scoring.derby = cupSanitizeTable(data.derby)
    cup.scoring.derbyPreset = 'custom'
    touched = true
  end
  if type(data.drag) == 'table' then
    cup.scoring.drag = cupSanitizeTable(data.drag)
    cup.scoring.dragPreset = 'custom'
    touched = true
  end
  if type(data.quali) == 'table' then
    cup.scoring.quali = cupSanitizeTable(data.quali)
    touched = true
  end
  if type(data.bonus) == 'table' then
    for _, b in ipairs(CUP_BONUSES) do
      local v = data.bonus[b.key]
      if v ~= nil then
        local n = math.floor(tonumber(v) or 0)
        if n < 0 then n = 0 elseif n > MAX_CUP_POINTS then n = MAX_CUP_POINTS end
        cup.scoring.bonus[b.key] = n
      end
    end
    touched = true
  end
  if data.fastestLapRequiresFinish ~= nil then
    cup.scoring.fastestLapRequiresFinish =
      data.fastestLapRequiresFinish == true or data.fastestLapRequiresFinish == 1
    touched = true
  end
  if data.dnfScoring ~= nil then
    local mode = tostring(data.dnfScoring)
    if mode == 'none' or mode == 'classified' or mode == 'held' then
      cup.scoring.dnfScoring = mode
      touched = true
    end
  end
  if not touched then return end
  saveCupToDisk()
  print('[PhoenixRM] Cup scoring updated by ' .. (MP.GetPlayerName(pid) or pid)
    .. ' (race ' .. #cup.scoring.race .. ' deep, derby '
    .. (#cup.scoring.derby > 0 and (#cup.scoring.derby .. ' deep') or 'off')
    .. ', drag '
    .. (#cup.scoring.drag > 0 and (#cup.scoring.drag .. ' deep') or 'off')
    .. ', quali '
    .. (#cup.scoring.quali > 0 and (#cup.scoring.quali .. ' deep') or 'off') .. ')')
end

-- Fold one cup entry into another (the roster's forward declaration): a
-- provisional entry turned out to be a named driver. Rounds are appended, not
-- merged; an admin can see and drop a duplicate. Held qualifying points are
-- keyed by entry, so they are repointed too, or the driver qualified for nothing.
local function cupRepointPending(fromId, toId)
  for _, q in ipairs(cup.pendingQuali) do
    if q.entryId == fromId then q.entryId = toId end
  end
end

cupAbsorbEntry = function (fromId, toId)
  getCup()
  local from = cupFindEntry(fromId)
  if not from then return false end
  local into = cupFindEntry(toId)
  if not into then
    -- Nothing to merge into: the entry just changes hands.
    from.entryId = toId
    cupRepointPending(fromId, toId)
    saveCupToDisk()
    return true
  end
  for _, r in ipairs(from.rounds) do into.rounds[#into.rounds + 1] = r end
  for _, a in ipairs(from.adjustments) do into.adjustments[#into.adjustments + 1] = a end
  cupRepointPending(fromId, toId)
  for i = #cup.entries, 1, -1 do
    if cup.entries[i].entryId == fromId then table.remove(cup.entries, i) end
  end
  print(string.format('[PhoenixRM] Cup: %d round(s) and %d adjustment(s) moved to "%s"',
    #from.rounds, #from.adjustments, into.name))
  saveCupToDisk()
  return true
end

-- ---------------------------------------------------------------------------
-- Driver identity (admin-controlled)
-- ---------------------------------------------------------------------------
-- Assign a connected player to a roster entry: how a driver gets their name and
-- points back. An admin action, because BeamMP's guest names are random. For a
-- logged-in player it also teaches the roster their account (rosterOnJoin).
function RM_onCupBindDriver(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  local target = tonumber(data.pid)
  local entryId = tonumber(data.entryId)
  if not target then return end
  local rec = players[math.floor(target)]
  if not rec then
    MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
      success = false, message = 'That driver is no longer on the server.' }))
    return
  end

  -- entryId 0 or absent unassigns: the entry and its points stay, the account
  -- link does not (or the next join would assign them straight back).
  if not entryId or entryId <= 0 then
    rosterUnbind(rec.id, true)
    rec.alias = nil
    rememberIdentity(rec)
    broadcastState()
    if broadcastCupState then broadcastCupState() end
    MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
      success = true, message = rec.name .. ' is unassigned.' }))
    print('[PhoenixRM] Roster: ' .. rec.name .. ' unassigned by '
      .. (MP.GetPlayerName(pid) or pid))
    return
  end

  local bound, msg = rosterBindTo(rec, math.floor(entryId))
  if bound then
    broadcastState()
    if broadcastCupState then broadcastCupState() end
  end
  MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
    success = bound, message = msg }))
end

-- Delete a roster entry and the cup's record of it (stale placeholders).
function RM_onCupForgetDriver(pid, rawData)
  if not requireAuth(pid) then return end
  local entryId = decodeNumber(rawData, 'entryId')
  if not entryId then return end
  entryId = math.floor(entryId)
  if rosterForget(entryId) then
    getCup()
    for i = #cup.entries, 1, -1 do
      if cup.entries[i].entryId == entryId then table.remove(cup.entries, i) end
    end
    saveCupToDisk()
    broadcastState()
    print('[PhoenixRM] Roster: entry ' .. entryId .. ' forgotten by '
      .. (MP.GetPlayerName(pid) or pid))
  end
end

-- Add a driver who is not here: a league knows its entry list in advance. An
-- UNBOUND entry, offered in the Cup panel and Display Names. Not provisional:
-- an admin typed it.
function RM_onRosterAdd(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  local clean, why = sanitizeAlias(tostring(data.name or ''))
  if not clean then
    MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
      success = false, message = 'Name rejected: ' .. tostring(why) .. '.' }))
    return
  end
  local list = getRoster()
  local existing = rosterByName(clean)
  -- A placeholder does not block it: it carries a player's BeamMP name, which
  -- may be the league name, and only a connected player can rename it.
  if existing and not existing.provisional then
    MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
      success = false,
      message = '"' .. existing.name .. '" is already on the roster.' }))
    return
  end
  if #list >= MAX_ROSTER_ENTRIES then
    MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
      success = false,
      message = 'The roster is full (' .. MAX_ROSTER_ENTRIES .. ' drivers).' }))
    return
  end
  local entry = { id = rosterNextId, name = clean }
  rosterNextId = rosterNextId + 1
  list[#list + 1] = entry
  saveRosterToDisk()
  broadcastState()
  if broadcastCupState then broadcastCupState() end
  MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
    success = true, message = '"' .. clean .. '" added to the roster.' }))
  print(string.format('[PhoenixRM] Roster: "%s" added by %s (entry #%d, %d on the roster)',
    clean, MP.GetPlayerName(pid) or pid, entry.id, #list))
end

-- ---------------------------------------------------------------------------
-- Manual adjustments
-- ---------------------------------------------------------------------------
-- Corrections by hand ("minus five, track limits"), kept as a LEDGER beside the
-- earned points, never folded in, each with its reason, author and time.
-- Removing one deletes it: a mistake is not an event.
local MAX_ADJUST      = 9999
local MAX_ADJUST_NOTE = 60

local function cupCleanNote(raw)
  local s = tostring(raw or ''):gsub('%s+', ' '):gsub('^%s', ''):gsub('%s$', '')
  -- The display names' character class: this reaches the results export.
  s = s:gsub('[^%w %-%_%.%,%:%(%)/]', '')
  return s:sub(1, MAX_ADJUST_NOTE)
end

-- Adjust one driver's total by cup entry id (the driver, not a session id).
function RM_onCupAdjust(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  getCup()
  if not cup.enabled then
    print('[PhoenixRM] Cup adjustment ignored: no cup is running')
    return
  end
  local entryId = tonumber(data.entryId)
  local delta   = tonumber(data.delta)
  if not entryId or not delta then return end
  delta = math.floor(delta)
  if delta == 0 then return end
  if delta > MAX_ADJUST then delta = MAX_ADJUST end
  if delta < -MAX_ADJUST then delta = -MAX_ADJUST end
  local entry = cupFindEntry(math.floor(entryId))
  if not entry then
    print('[PhoenixRM] Cup adjustment ignored: no entry ' .. tostring(entryId))
    return
  end
  entry.adjustments[#entry.adjustments + 1] = {
    delta  = delta,
    reason = cupCleanNote(data.reason),
    by     = MP.GetPlayerName(pid) or ('Player ' .. tostring(pid)),
    at     = os.time(),
  }
  saveCupToDisk()
  local msg = string.format('[PhoenixRM] Cup: %s %s%d point%s%s',
    entry.name, delta > 0 and '+' or '', delta,
    (delta == 1 or delta == -1) and '' or 's',
    cupCleanNote(data.reason) ~= '' and (': ' .. cupCleanNote(data.reason)) or '')
  MP.SendChatMessage(-1, msg)
  print(msg .. ' (by ' .. (MP.GetPlayerName(pid) or pid) .. ')')
end

-- Remove one adjustment from a driver's ledger, by its index in that ledger.
function RM_onCupRemoveAdjust(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  getCup()
  local entry = cupFindEntry(math.floor(tonumber(data.entryId) or -1))
  local index = math.floor(tonumber(data.index) or 0)
  if not entry or index < 1 or index > #entry.adjustments then return end
  local removed = table.remove(entry.adjustments, index)
  saveCupToDisk()
  print(string.format('[PhoenixRM] Cup: adjustment of %+d removed from %s by %s',
    removed.delta or 0, entry.name, MP.GetPlayerName(pid) or pid))
end

-- Drop a whole round from a driver's record, to rerun a wrongly scored race.
-- The round COUNT stays: the event took place.
function RM_onCupDropRound(pid, rawData)
  local data = adminPayload(pid, rawData)
  if not data then return end
  getCup()
  local entry = cupFindEntry(math.floor(tonumber(data.entryId) or -1))
  local round = math.floor(tonumber(data.round) or 0)
  if not entry or round < 1 then return end
  local dropped = 0
  for i = #entry.rounds, 1, -1 do
    if tonumber(entry.rounds[i].round) == round then
      table.remove(entry.rounds, i)
      dropped = dropped + 1
    end
  end
  if dropped == 0 then return end
  saveCupToDisk()
  print(string.format('[PhoenixRM] Cup: round %d dropped from %s by %s',
    round, entry.name, MP.GetPlayerName(pid) or pid))
end

-- Hand the lazy loaders to onInit, which warms them at boot.
rosterWarm, cupWarm = getRoster, getCup

end
installRosterAndCup()

-- Here, after the CALL: these are nil until installRosterAndCup has run, so
-- they cannot go through derbyMod.init (cup_test guards it).
derbyMod.setCupHooks(cupOnDerbyComplete, cupResultsLines)
-- ...and the drag ladder's, through `race` for the same reason.
race.dragSetCupHooks(cupOnDragComplete, cupResultsLines)

-- ===========================================================================
-- End of CUP module
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Clock + lifecycle
-- ---------------------------------------------------------------------------
-- The race clock and the throttled broadcast: the one place the running order
-- is re-sorted, re-numbered and pushed. Clients never trigger it.
function RM_Tick()
  if not sessionRunning() then return end
  -- One clock: race.time stamps every finish; qualifying adds a wall clock.
  local dt = CFG.tickMs / 1000.0
  race.time = race.time + dt
  -- The hold at the flag, first: once it expires there is no session.
  if race.endsAt and race.time >= race.endsAt then
    local reason = race.endReason or 'race over'
    race.endsAt, race.endReason = nil, nil
    finishSession(reason)
    return
  end
  -- A red flag stops the race clocks. race.time cannot stop (ghost end times are
  -- on it), so the anchors move with it instead.
  if race.flag == 'red' then
    race.greenAt = race.greenAt + dt
    if race.raceExpiredAt then race.raceExpiredAt = race.raceExpiredAt + dt end
    if race.closeAt then race.closeAt = race.closeAt + dt end
    -- A lift's serve window stops with them.
    race.skipTick(dt, true)
    tickCounter = tickCounter + 1
    if tickCounter >= CFG.pushEveryTicks then
      tickCounter = 0
      -- The pass watch too: a red over a caution freezes nothing more, and a
      -- car driving past a stopped field is the plainest pass there is.
      if race.caution then race.checkCautionPasses() end
      broadcastState()
    end
    return
  end
  -- THE FINISH COUNTDOWN ran out: the cars still out are classified where they
  -- stand.
  if race.closeAt and race.time >= race.closeAt then
    race.closeField('the finish countdown ran out')
    return
  end
  -- THE GRACE, for both session kinds: once the flag is out, a driver with no
  -- crossing left to give must not hold the session open forever.
  if race.finalLap then
    race.finalLapLeft = race.finalLapLeft - CFG.tickMs / 1000.0
    if race.finalLapLeft <= 0 then
      local stranded = {}
      for _, rec in pairs(players) do
        if onTrack(rec) then stranded[#stranded + 1] = rec end
      end
      -- In running order, so each is told the place it keeps.
      table.sort(stranded, raceOrderLess)
      -- Snapshot first: retireDriver sends a client event per driver.
      for _, rec in ipairs(stranded) do
        retireDriver(rec, isQualiSession()
          and 'Qualifying over: the session closed before you reached the line'
          or  'Race over: the flag fell before you reached the line')
      end
      if #stranded > 0 then
        MP.SendChatMessage(-1, string.format(
          '[PhoenixRM] Final-lap grace expired: %d driver%s taken where they stood.',
          #stranded, #stranded == 1 and '' or 's'))
      end
      finishSession('the final-lap grace expired')
      return
    end
  elseif race.phase == 'qualifying' then
    race.qualiTime = race.qualiTime + CFG.tickMs / 1000.0
    if race.qualiTimeLimit > 0 and race.qualiTime >= race.qualiTimeLimit then
      beginFinalLap()
      -- No return: the broadcast below carries the final-lap flag.
    end
  elseif race.phase == 'racing' and race.raceTimeLimit > 0 and not race.pacing
      and not race.flagOut then
    -- Not once a car is home: an endurance race won on distance has no clock.
    if not race.raceExpired then
      -- Time up only arms the wait: the leader's next crossing starts the final
      -- lap. Measured from the GREEN (a pace lap is not race time).
      if raceElapsed() >= race.raceTimeLimit then
        race.raceExpired   = true
        race.raceExpiredAt = race.time
        broadcastState()
        MP.SendChatMessage(-1, '[PhoenixRM] TIME UP: the FINAL LAP starts when the '
          .. 'leader next takes the line.')
        print(string.format('[PhoenixRM] Timed race: %ds elapsed, waiting on the leader',
          math.floor(race.raceTimeLimit)))
      end
    elseif not race.lastLapNum
        and race.time - (race.raceExpiredAt or 0) >= CFG.finalLapGrace then
      -- No lead-lap crossing for longer than a lap should take (the leader
      -- retired, the field stopped): the flag goes out directly.
      race.finalLap     = true
      race.finalLapLeft = CFG.finalLapGrace
      broadcastState()
      MP.SendChatMessage(-1, '[PhoenixRM] CHECKERED FLAG: no leader crossing since the '
        .. 'clock expired. Everyone still out is classified as they cross.')
      print('[PhoenixRM] Timed race: no lead-lap crossing within the grace, flag out')
    end
  end
  -- Owed lifts: the serve window runs on green-flag running only.
  race.skipTick(dt, race.caution or race.cautionPending or race.pacing)
  -- The reset penalty's pit window: laps, so nothing to pause.
  race.resetTick()
  -- Black flags: a window in laps, so nothing to pause.
  race.blackTick()
  -- The pace lap: watch the leader home and drop the green. Every tick (ten
  -- metres is under half a second at pace), and a scan, not a sort.
  if race.pacing then paceLapWatch() end
  -- The called restart, the same way, only while one is called.
  if race.restartPending then restartWatch() end
  tickCounter = tickCounter + 1
  if tickCounter >= CFG.pushEveryTicks then
    tickCounter = 0
    -- Passes under caution, judged on the reports this push will show.
    if race.caution then race.checkCautionPasses() end
    broadcastState()
  end
end

function RM_onPlayerJoin(pid)
  pid = pidKey(pid)
  if not pid then return end
  local current = MP.GetPlayerName(pid)
  -- Session ids are recycled: another name on the record is a DIFFERENT person,
  -- who starts clean.
  local existing = players[pid]
  if existing and current and current ~= existing.name then
    race.stepAside(existing)
    existing = nil
  end
  -- Not in a race: a leaver's time is part of its results.
  if race.qualiOver and os.time() - race.qualiOver > race.QUALI_KEPT and not sessionUnderWay() then
    race.forgetQuali(true)
  end
  -- A name that no longer matches retires the stored identity. BEFORE
  -- ensurePlayer, or the new record would inherit it.
  identityFor(pid, current)
  -- The same driver back on the same id: their record is theirs to keep.
  local returning = existing ~= nil
  local rec = ensurePlayer(pid)
  if not rec then return end
  -- Back on another id: the record they left, as if on the same one.
  local old = race.leftBy(rec)
  if old then rec, returning = race.moveRecord(old, rec), true end
  rec.away = nil
  -- Arriving with no car while a field is formed: left off it and on no board.
  -- Join is the way in once they spawn one (or an admin's Place or Add).
  if race.phase ~= 'waiting' and race.carOut(rec) and not rec.spectating then
    rec.leftOff = true
  end
  -- Guarded: a roster fault must not cost the player their join.
  local okRoster, rosterErr = pcall(race.rosterOnJoin, rec)
  if not okRoster then print('[PhoenixRM] Roster on join failed: ' .. tostring(rosterErr)) end
  -- Their seat in a drag ladder too, by the name they have now.
  pcall(race.dragEntryChanged)
  -- A fresh connection is not practising, whatever a recycled id carried.
  rec.practicing, rec.practiceGhost = nil, nil
  rec.ownTrack = nil
  -- Connecting is not entering: opt-in makes a new arrival a spectator, 'all'
  -- puts them in the field. NOT INTO A RUNNING SESSION (derby and drag pass
  -- included): no slot, no laps, so a ghosted bystander until the next grid.
  if sessionUnderWay() or race.derbyUnderWay() or race.dragUnderWay() then
    -- Back after leaving it: classified as they left (a DNF for a disconnect),
    -- not wiped to waiting, which dropped them from the results.
    local classified = returning and (rec.status == 'finished' or rec.status == 'dnf'
      or rec.status == 'dsq')
    if not classified then rec.status = 'waiting' end
    rec.bystander = true
    local left = returning and race.tellBack(rec)
    MP.SendChatMessage(pid, '[PhoenixRM] A session is already running: you are '
      .. 'a spectator until it ends, and your car is a ghost so you cannot '
      .. 'interfere with it.' .. (left and ' Race control can put you back in it.' or ''))
    print(string.format('[PhoenixRM] %s joined mid-session: bystander + ghosted%s',
      rec.name, left and ' (left it earlier: can be put back in)' or ''))
  elseif race.phase == 'qualifying' and isEntrant(rec) then
    rec.status = 'qualifying'
  else
    -- Arriving while the grid is called: a slot at the back and a Ready button.
    race.callLate(rec)
  end
  -- Guarded: a bad config line must not cost the player their join.
  local okAuth, authErr = pcall(auth.signInAccount, pid)
  if not okAuth then print('[PhoenixRM] Account sign-in failed: ' .. tostring(authErr)) end
  broadcastState()
  race.cupListSend()
end

function RM_onPlayerDisconnect(pid)
  pid = pidKey(pid)
  if not pid then return end
  -- Session ids are reused: the next holder must not inherit admin rights.
  local wasAdmin = authenticatedPlayers[pid] ~= nil
  authenticatedPlayers[pid] = nil
  auth.declined[pid] = nil
  auth.misses['id:' .. tostring(pid)] = nil
  -- Ids are reused, so a ghost left here would be inherited by the next holder,
  -- with nobody left to clear it.
  clearGhost(pid, 'player disconnected')
  -- The binding goes with the connection; the ENTRY and its points stay.
  if rosterUnbind then rosterUnbind(pid) end
  -- An admin's Add lasts until they leave.
  if identities[pid] then identities[pid].adminEntry = nil end
  if players[pid] then players[pid].adminEntry = nil end
  local rec = players[pid]
  if not rec then
    -- Non-racer admin (e.g. a spectating host) left: still refresh adminPresent.
    if wasAdmin then broadcastState() end
    return
  end
  -- The record can outlive the connection; the practice cannot.
  rec.practicing, rec.practiceGhost = nil, nil
  rec.ownTrack = nil
  if onTrack(rec) or rec.status == 'gridded' then
    retireAsDnf(rec, 'DNF - Disconnected')
  elseif rec.status == 'waiting' or rec.status == 'called' then
    -- Called and never placed is never having started: no DNF for it.
    local wasCalled = rec.status == 'called'
    players[pid] = nil
    -- Back on another connection before this one was gone: theirs there.
    for _, o in pairs(players) do
      if o.name == rec.name then race.giveBack(o) end
    end
    if wasCalled then race.announceIfAllReady() end
  end
  -- A record kept is one whose driver has gone: never put in (race.putIn)
  -- until they are back.
  if players[pid] then players[pid].away = true end
  -- Guarded: it must not cost the race its ending.
  pcall(race.cupListSend)
  -- If the last driver out on track just dropped, the session is over.
  if sessionRunning() then
    for _, r in pairs(players) do
      if onTrack(r) then
        broadcastState()
        return
      end
    end
    finishSession('no drivers left on track')
    return
  end
  broadcastState()
end

function onInit()
  -- HOT RELOAD. BeamMP runs onInit again whenever a plugin file changes on a
  -- running server (an upload through a hosting panel's file manager does it),
  -- in the SAME Lua state: modules already required, and the client mod players
  -- download, stay as they were until the server restarts. Say so.
  local initBuild = rawget(_G, 'RM_initBuild')
  if initBuild ~= nil then
    if initBuild ~= RM_BUILD then
      print('[PhoenixRM] Plugin files changed while the server runs (' .. tostring(initBuild)
        .. ' -> ' .. RM_BUILD .. '): restart the server to finish the update. Players '
        .. 'still get the client mod the server started with.')
    else
      print('[PhoenixRM] Plugin files reloaded while the server runs')
    end
  end
  rawset(_G, 'RM_initBuild', RM_BUILD)
  -- An install from before the rename first (its Data folder comes across),
  -- then the data folder: the settings are in it.
  race.adoptOldInstall()
  migrateToDataFolder()
  -- Then the settings, pushed into the race table seeded at load
  -- (applyConfigToRace).
  loadConfigFromDisk()
  applyConfigToRace()
  -- And the rules the server was last running, over config.json's (rules.lua).
  -- Before anything broadcasts, or the defaults would be written over them.
  if race.rulesWarm then race.rulesWarm() end
  if race.looksWarm then race.looksWarm() end
  MP.RegisterEvent('RM_Login',            'RM_onLogin')
  MP.RegisterEvent('RM_Logout',           'RM_onLogout')
  MP.RegisterEvent('RM_ChangePassword',   'RM_onChangePassword')
  MP.RegisterEvent('RM_SetAccount',       'RM_onSetAccount')
  MP.RegisterEvent('RM_StartQualifying',  'RM_onStartQualifying')
  MP.RegisterEvent('RM_GenerateGrid',     'RM_onGenerateGrid')
  MP.RegisterEvent('RM_SetReady',         'RM_onSetReady')       -- ready check
  MP.RegisterEvent('RM_ReadyAll',         'RM_onReadyAll')
  MP.RegisterEvent('RM_SetReadyCheck',    'RM_onSetReadyCheck')
  MP.RegisterEvent('RM_SetTotalLaps',     'RM_onSetTotalLaps')
  MP.RegisterEvent('RM_SetRaceLimits',    'RM_onSetRaceLimits')
  MP.RegisterEvent('RM_SetFinishRule',    'RM_onSetFinishRule')
  MP.RegisterEvent('RM_RestartFromGrid',  'RM_onRestartFromGrid')
  MP.RegisterEvent('RM_SetAlias',         'RM_onSetAlias')
  MP.RegisterEvent('RM_SetNametags',      'RM_onSetNametags')
  -- Race entry (opt-in) + starting grid
  MP.RegisterEvent('RM_SetGridMode',        'RM_onSetGridMode')
  MP.RegisterEvent('RM_SetDriverGrid',      'RM_onSetDriverGrid')
  MP.RegisterEvent('RM_StartPositionCount', 'RM_onStartPositionCount')
  MP.RegisterEvent('RM_SetPointToPoint',    'RM_onSetPointToPoint')
  MP.RegisterEvent('RM_PitStop',            'RM_onPitStop')
  MP.RegisterEvent('RM_PenaltyServed',      'RM_onPenaltyServed')
  MP.RegisterEvent('RM_HoldPos',            'RM_onHoldPos')
  -- Qualifying session rules
  MP.RegisterEvent('RM_SetGhostQuali',    'RM_onSetGhostQuali')
  MP.RegisterEvent('RM_SetPitStart',      'RM_onSetPitStart')
  MP.RegisterEvent('RM_SetPitStopRule',   'RM_onSetPitStopRule')
  MP.RegisterEvent('RM_SetTireWear',      'RM_onSetTireWear')
  MP.RegisterEvent('RM_SetDrafting',      'RM_onSetDrafting')
  MP.RegisterEvent('RM_SetQualiLimits',   'RM_onSetQualiLimits')
  -- Module 1: vehicle reset ruleset + forced spectator reports
  MP.RegisterEvent('RM_SetMaxResets',     'RM_onSetMaxResets')
  MP.RegisterEvent('RM_SetResetMode',     'RM_onSetResetMode')
  -- Checkpoint skips: the rules, a skip reported, a lift served.
  MP.RegisterEvent('RM_SetCheckpointSkip', 'RM_onSetCheckpointSkip')
  MP.RegisterEvent('RM_CheckpointSkip',    'RM_onCheckpointSkip')
  MP.RegisterEvent('RM_LiftServed',        'RM_onLiftServed')
  MP.RegisterEvent('RM_SetBlackFlag',      'RM_onSetBlackFlag')
  MP.RegisterEvent('RM_Steward',           'RM_onSteward')     -- black flag, clear, DQ
  MP.RegisterEvent('RM_VehicleReset',     'RM_onVehicleReset')
  MP.RegisterEvent('RM_ResetDenied',      'RM_onResetDenied')
  -- Reset ghosting
  MP.RegisterEvent('RM_GhostStart',       'RM_onGhostStart')
  MP.RegisterEvent('RM_GhostEnd',         'RM_onGhostEnd')
  MP.RegisterEvent('RM_GhostBlocked',     'RM_onGhostBlocked')
  -- Module 2: rallycross joker lap
  MP.RegisterEvent('RM_SetJokerEnabled',  'RM_onSetJokerEnabled')
  MP.RegisterEvent('RM_SetJokerExtra',    'RM_onSetJokerExtra')
  MP.RegisterEvent('RM_SetJokerLap1',     'RM_onSetJokerLap1')
  MP.RegisterEvent('RM_JokerLap',         'RM_onJokerLap')
  MP.RegisterEvent('RM_SetFreeStart',     'RM_onSetFreeStart')
  MP.RegisterEvent('RM_SetJumpStart',     'RM_onSetJumpStart')
  MP.RegisterEvent('RM_SetResetPenalty',  'RM_onSetResetPenalty')
  MP.RegisterEvent('RM_JumpStart',        'RM_onJumpStart')
  -- Module 4: garage list (vehicle & setup locking)
  MP.RegisterEvent('RM_WhitelistVehicle', 'RM_onWhitelistVehicle')
  MP.RegisterEvent('RM_ClearGarage',      'RM_onClearGarage')
  MP.RegisterEvent('RM_RemoveGarageEntry','RM_onRemoveGarageEntry')
  -- Open to everyone, like the Take button it answers.
  MP.RegisterEvent('RM_TakeGarageCar',   'RM_onTakeGarageCar')
  MP.RegisterEvent('RM_SetGarageEnforce', 'RM_onSetGarageEnforce')
  MP.RegisterEvent('RM_SetGarageMode',    'RM_onSetGarageMode')
  MP.RegisterEvent('RM_SetGarageClass',   'RM_onSetGarageClass')  -- multi-class
  MP.RegisterEvent('RM_SetGarageName',    'RM_onSetGarageName')   -- display name
  MP.RegisterEvent('RM_SaveGarageSet',    'RM_onSaveGarageSet')   -- named sets
  MP.RegisterEvent('RM_LoadGarageSet',    'RM_onLoadGarageSet')
  MP.RegisterEvent('RM_DeleteGarageSet',  'RM_onDeleteGarageSet')
  MP.RegisterEvent('RM_SetHeatDraw',      'RM_onSetHeatDraw')     -- heat seeding
  MP.RegisterEvent('RM_VehicleConfig',    'RM_onVehicleConfig')
  MP.RegisterEvent('onVehicleSpawn',      'RM_onVehicleSpawn')
  MP.RegisterEvent('onVehicleEdited',     'RM_onVehicleEdited')
  -- No car, no grid: a car gone, a late Join, an admin's Add.
  MP.RegisterEvent('onVehicleDeleted',    'RM_onVehicleDeleted')
  MP.RegisterEvent('RM_JoinField',        'RM_onJoinField')
  MP.RegisterEvent('RM_SetAdminEntry',    'RM_onSetAdminEntry')
  MP.RegisterEvent('RM_StartCountdown',   'RM_onStartCountdown')
  MP.RegisterEvent('RM_StartRace',        'RM_onStartRace')      -- pace-lap start
  MP.RegisterEvent('RM_SetPaceLap',       'RM_onSetPaceLap')
  MP.RegisterEvent('RM_Caution',          'RM_onCaution')        -- full-course yellow
  MP.RegisterEvent('RM_Restart',          'RM_onRestart')
  MP.RegisterEvent('RM_CancelRestart',    'RM_onCancelRestart')  -- wave the restart off
  MP.RegisterEvent('RM_SetLuckyDog',      'RM_onSetLuckyDog')    -- the free pass rule
  MP.RegisterEvent('RM_SetBlueFlags',     'RM_onSetBlueFlags')   -- blue flags on or off
  MP.RegisterEvent('RM_SetCautionLastLaps', 'RM_onSetCautionLastLaps') -- no finish under caution
  MP.RegisterEvent('RM_SetGwcAttempts',   'RM_onSetGwcAttempts')  -- green-white-checkered
  MP.RegisterEvent('RM_AdjustLaps',       'RM_onAdjustLaps')      -- race control's +1 / -1 lap
  MP.RegisterEvent('RM_SetLapsBack',      'RM_onSetLapsBack')    -- every lapped car's laps back
  MP.RegisterEvent('RM_SetCautionMode',   'RM_onSetCautionMode') -- race back, or freeze at the call
  MP.RegisterEvent('RM_SetCautionSpeed',  'RM_onSetCautionSpeed') -- the pace and caution speed
  MP.RegisterEvent('RM_SetPitSpeed',      'RM_onSetPitSpeed')     -- the pit lane speed
  MP.RegisterEvent('RM_SetHeats',         'RM_onSetHeats')       -- Module 6
  MP.RegisterEvent('RM_DrawHeats',        'RM_onDrawHeats')
  MP.RegisterEvent('RM_SetHeatCurrent',   'RM_onSetHeatCurrent')
  MP.RegisterEvent('RM_EndRace',          'RM_onEndRace')
  MP.RegisterEvent('RM_ResetLeaderboard', 'RM_onResetLeaderboard')
  MP.RegisterEvent('RM_ClearResults',     'RM_onClearResults')
  MP.RegisterEvent('RM_SetResultsSave',   'RM_onSetResultsSave')
  MP.RegisterEvent('RM_SetOnlineFeatures', 'RM_onSetOnlineFeatures')
  MP.RegisterEvent('RM_Lap',              'RM_onLap')
  MP.RegisterEvent('RM_Progress',         'RM_onProgress')  -- live position telemetry
  MP.RegisterEvent('RM_RequestState',     'RM_onRequestState')
  MP.RegisterEvent('RM_RequestLayouts',   'RM_onRequestLayouts')
  MP.RegisterEvent('RM_SetLayoutPractice','RM_onSetLayoutPractice')
  MP.RegisterEvent('RM_PracticeEnd',      'RM_onPracticeEnd')
  MP.RegisterEvent('RM_PracticeGhost',    'RM_onPracticeGhost')
  MP.RegisterEvent('RM_SetAutoPractice',  'RM_onSetAutoPractice')
  MP.RegisterEvent('RM_SaveLayout',       'RM_onSaveLayout')
  MP.RegisterEvent('RM_SaveOutline',      'RM_onSaveOutline')
  MP.RegisterEvent('RM_ExportLayouts',    'RM_onExportLayouts')
  MP.RegisterEvent('RM_ImportLayout',     'RM_onImportLayout')
  MP.RegisterEvent('RM_LoadLayout',       'RM_onLoadLayout')
  MP.RegisterEvent('RM_DeleteLayout',     'RM_onDeleteLayout')
  MP.RegisterEvent('RM_SetFlag',          'RM_onSetFlag')
  MP.RegisterEvent('RM_SetSpectating',    'RM_onSetSpectating')
  MP.RegisterEvent('RM_Retire',           'RM_onRetire')
  MP.RegisterEvent('RM_ClearTrackState',  'RM_onClearTrackState')
  MP.RegisterEvent('RM_ClearEverything',  'RM_onClearEverything')
  -- Demo Derby module (isolated event namespace; see the DEMO DERBY section).
  MP.RegisterEvent('RM_DerbySetConfig',     'RM_onDerbySetConfig')
  MP.RegisterEvent('RM_DerbyAddMarker',     'RM_onDerbyAddMarker')
  MP.RegisterEvent('RM_DerbyClearBoundary', 'RM_onDerbyClearBoundary')
  MP.RegisterEvent('RM_DerbySetBoundaryMode', 'RM_onDerbySetBoundaryMode')
  MP.RegisterEvent('RM_DerbySetShape',      'RM_onDerbySetShape')
  MP.RegisterEvent('RM_DerbyAddStart',      'RM_onDerbyAddStart')
  MP.RegisterEvent('RM_DerbyClearStarts',   'RM_onDerbyClearStarts')
  MP.RegisterEvent('RM_DerbyMoveMarker',    'RM_onDerbyMoveMarker')
  MP.RegisterEvent('RM_DerbyRemoveMarker',  'RM_onDerbyRemoveMarker')
  MP.RegisterEvent('RM_DerbyMoveStart',     'RM_onDerbyMoveStart')
  MP.RegisterEvent('RM_DerbyRemoveStart',   'RM_onDerbyRemoveStart')
  MP.RegisterEvent('RM_DerbyVehicleReset',  'RM_onDerbyVehicleReset')
  MP.RegisterEvent('RM_DerbyResetDenied',   'RM_onDerbyResetDenied')
  MP.RegisterEvent('RM_DerbyStart',         'RM_onDerbyStart')
  MP.RegisterEvent('RM_DerbyEnd',           'RM_onDerbyEnd')
  MP.RegisterEvent('RM_DerbyDisqualified',  'RM_onDerbyDisqualified')
  MP.RegisterEvent('RM_DerbyDemolished',    'RM_onDerbyDemolished')
  MP.RegisterEvent('RM_DerbyRequestState',  'RM_onDerbyRequestState')
  MP.RegisterEvent('RM_DerbyFormUp',        'RM_onDerbyFormUp')
  MP.RegisterEvent('RM_DerbyReady',         'RM_onDerbyReady')     -- ready check
  MP.RegisterEvent('RM_DerbyReadyAll',      'RM_onDerbyReadyAll')
  -- Derby arena layouts (save/load, mirroring the track layout workflow)
  MP.RegisterEvent('RM_DerbyRequestLayouts','RM_onDerbyRequestLayouts')
  MP.RegisterEvent('RM_DerbySaveLayout',    'RM_onDerbySaveLayout')
  MP.RegisterEvent('RM_DerbyLoadLayout',    'RM_onDerbyLoadLayout')
  MP.RegisterEvent('RM_DerbyDeleteLayout',  'RM_onDerbyDeleteLayout')
  MP.RegisterEvent('RM_DerbyTick',          'RM_DerbyTick')
  -- A timer event only fires if registered (the derby countdown froze on 3).
  MP.RegisterEvent('RM_DerbyCountdownTick', 'RM_DerbyCountdownTick')
  MP.RegisterEvent('onPlayerJoin',          'RM_Derby_onPlayerJoin')
  MP.RegisterEvent('onPlayerDisconnect',    'RM_Derby_onPlayerDisconnect')
  -- Drag racing (isolated module; see drag.lua).
  MP.RegisterEvent('RM_DragSetConfig',    'RM_onDragSetConfig')
  MP.RegisterEvent('RM_DragBuild',        'RM_onDragBuild')
  MP.RegisterEvent('RM_DragClear',        'RM_onDragClear')
  MP.RegisterEvent('RM_DragStage',        'RM_onDragStage')
  MP.RegisterEvent('RM_DragGrid',         'RM_onDragGrid')
  MP.RegisterEvent('RM_DragSwap',         'RM_onDragSwap')
  MP.RegisterEvent('RM_DragRerun',        'RM_onDragRerun')
  MP.RegisterEvent('RM_DragPractice',     'RM_onDragPractice')
  MP.RegisterEvent('RM_DragRun',          'RM_onDragRun')
  MP.RegisterEvent('RM_DragReady',        'RM_onDragReady')      -- ready check
  MP.RegisterEvent('RM_DragReadyAll',     'RM_onDragReadyAll')
  MP.RegisterEvent('RM_DragAbort',        'RM_onDragAbort')
  MP.RegisterEvent('RM_DragWithdraw',     'RM_onDragWithdraw')
  MP.RegisterEvent('RM_DragSetDial',      'RM_onDragSetDial')
  MP.RegisterEvent('RM_DragStaged',       'RM_onDragStaged')
  MP.RegisterEvent('RM_DragFoul',         'RM_onDragFoul')
  MP.RegisterEvent('RM_DragResult',       'RM_onDragResult')
  MP.RegisterEvent('RM_DragRequestState', 'RM_onDragRequestState')
  MP.RegisterEvent('RM_DragTick',         'RM_DragTick')
  MP.RegisterEvent('onPlayerDisconnect',  'RM_Drag_onPlayerDisconnect')
  -- Map switching (isolated module; see maps.lua). RM_MapTick is its timer.
  MP.RegisterEvent('RM_MapRequest',       'RM_onMapRequest')
  MP.RegisterEvent('RM_MapSwitch',        'RM_onMapSwitch')
  MP.RegisterEvent('RM_MapCancel',        'RM_onMapCancel')
  MP.RegisterEvent('RM_MapVoteStart',     'RM_onMapVoteStart')
  MP.RegisterEvent('RM_MapVote',          'RM_onMapVote')
  MP.RegisterEvent('RM_MapVoteCancel',    'RM_onMapVoteCancel')
  MP.RegisterEvent('RM_MapVoteConfig',    'RM_onMapVoteConfig')
  MP.RegisterEvent('RM_MapRename',        'RM_onMapRename')
  MP.RegisterEvent('RM_MapTick',          'RM_MapTick')
  MP.RegisterEvent('onPlayerAuth',        'RM_Map_onPlayerAuth')
  MP.RegisterEvent('onPlayerDisconnect',  'RM_Map_onPlayerDisconnect')
  -- Updates from GitHub (isolated module; see update.lua). RM_UpdateTick is its timer.
  MP.RegisterEvent('RM_UpdateCheck',      'RM_onUpdateCheck')
  MP.RegisterEvent('RM_UpdateStart',      'RM_onUpdateStart')
  MP.RegisterEvent('RM_UpdateCancel',     'RM_onUpdateCancel')
  -- A release zip sent from an admin's PC, in pieces (no network involved).
  MP.RegisterEvent('RM_UpdateUpload',     'RM_onUpdateUpload')
  MP.RegisterEvent('RM_UpdateTick',       'RM_UpdateTick')
  MP.RegisterEvent('onPlayerAuth',        'RM_Update_onPlayerAuth')
  -- Lap records (isolated module; see records.lua). Request is open to anyone.
  MP.RegisterEvent('RM_RecordsRequest',   'RM_onRecordsRequest')
  MP.RegisterEvent('RM_RecordsClear',     'RM_onRecordsClear')
  MP.RegisterEvent('RM_RecordsRemove',    'RM_onRecordsRemove')
  MP.RegisterEvent('RM_PracticeLap',      'RM_onPracticeLap')
  -- Lap history (laps.lua). Open to anyone.
  MP.RegisterEvent('RM_LapsRequest',      'RM_onLapsRequest')
  -- Discord (optional add-on; see discord.lua). RM_DiscordTick is its timer.
  MP.RegisterEvent('RM_DiscordSet',       'RM_onDiscordSet')
  MP.RegisterEvent('RM_DiscordTest',      'RM_onDiscordTest')
  MP.RegisterEvent('RM_DiscordRetry',     'RM_onDiscordRetry')
  MP.RegisterEvent('RM_DiscordTick',      'RM_DiscordTick')
  -- The League Manager link (optional add-on; see prlm.lua). RM_PrlmTick is its timer.
  MP.RegisterEvent('RM_PrlmTest',         'RM_onPrlmTest')
  MP.RegisterEvent('RM_PrlmRetry',        'RM_onPrlmRetry')
  MP.RegisterEvent('RM_PrlmTonight',      'RM_onPrlmTonight')
  MP.RegisterEvent('RM_PrlmTonightClear', 'RM_onPrlmTonightClear')
  MP.RegisterEvent('RM_Contact',          'RM_onContact')
  MP.RegisterEvent('RM_ContactLog',       'RM_onContactLog')
  MP.RegisterEvent('RM_ContactLab',       'RM_onContactLab')
  MP.RegisterEvent('RM_SetHitRule',       'RM_onSetHitRule')
  MP.RegisterEvent('RM_ContactTick',      'RM_ContactTick')
  MP.RegisterEvent('RM_PrlmTick',         'RM_PrlmTick')
  -- After the race (isolated module; see review.lua). RM_Report is open to
  -- every driver; RM_ReviewTick is its timer.
  MP.RegisterEvent('RM_Report',           'RM_onReport')
  MP.RegisterEvent('RM_ReviewOp',         'RM_onReviewOp')
  MP.RegisterEvent('RM_SetReviewRule',    'RM_onSetReviewRule')
  MP.RegisterEvent('RM_ReviewTick',       'RM_ReviewTick')
  -- Teams and car numbers (teams.lua).
  MP.RegisterEvent('RM_TeamsSet',         'RM_onTeamsSet')
  -- Saved rulesets (rules.lua).
  MP.RegisterEvent('RM_Rules',            'RM_onRules')
  -- Saved overlay looks (looks.lua).
  MP.RegisterEvent('RM_Looks',            'RM_onLooks')
  -- Cup / series points (see the CUP section).
  MP.RegisterEvent('RM_CupSetEnabled',    'RM_onCupSetEnabled')
  MP.RegisterEvent('RM_CupStart',         'RM_onCupStart')
  MP.RegisterEvent('RM_CupReset',         'RM_onCupReset')
  MP.RegisterEvent('RM_CupSetPreset',     'RM_onCupSetPreset')
  MP.RegisterEvent('RM_CupSavePreset',    'RM_onCupSavePreset')
  MP.RegisterEvent('RM_CupDeletePreset',  'RM_onCupDeletePreset')
  MP.RegisterEvent('RM_CupSetScoring',    'RM_onCupSetScoring')
  MP.RegisterEvent('RM_CupRequestState',  'RM_onCupRequestState')
  MP.RegisterEvent('RM_CupAdjust',        'RM_onCupAdjust')
  MP.RegisterEvent('RM_CupRemoveAdjust',  'RM_onCupRemoveAdjust')
  MP.RegisterEvent('RM_CupDropRound',     'RM_onCupDropRound')
  MP.RegisterEvent('RM_CupBindDriver',    'RM_onCupBindDriver')
  MP.RegisterEvent('RM_RosterAdd',        'RM_onRosterAdd')
  MP.RegisterEvent('RM_CupForgetDriver',  'RM_onCupForgetDriver')
  -- What is typed on the server console (console.lua).
  MP.RegisterEvent('onConsoleInput',      'RM_onConsoleInput')
  MP.RegisterEvent('onPlayerJoin',        'RM_onPlayerJoin')
  MP.RegisterEvent('onPlayerDisconnect',  'RM_onPlayerDisconnect')
  MP.RegisterEvent('RM_Tick',             'RM_Tick')
  MP.RegisterEvent('RM_CountdownTick',    'RM_CountdownTick')
  -- Cancelled first: a hot reload runs onInit again and BeamMP does not
  -- de-duplicate timers, so a second RM_Tick ran the race clock at double speed.
  if MP.CancelEventTimer then MP.CancelEventTimer('RM_Tick') end
  MP.CreateEventTimer('RM_Tick', CFG.tickMs)
  -- Boot clean: a client connected across a reload drops its stale gates.
  clearTrackState('server startup', true)
  getLayouts()       -- warm the layout cache so saved tracks survive the restart visibly
  if race.practiceWarm then race.practiceWarm() end  -- and the track it was on
  getGarage()        -- and the approved vehicle list (Module 4)
  derbyMod.getDerbyLayouts()  -- and the saved derby arenas
  rosterWarm()       -- and the display names an admin has already assigned
  cupWarm()          -- and a cup left running when the server went down
  race.dragWarm()    -- and a drag ladder left half-run when it did
  if race.mapsWarm then race.mapsWarm() end  -- and whether a map switch took
  if race.updateWarm then race.updateWarm() end  -- an update too, then ask GitHub
  if race.prlmWarm then race.prlmWarm() end
  if race.discordWarm then race.discordWarm() end  -- and whether results go to Discord
  if race.teamsWarm then race.teamsWarm() end      -- and the league's teams and numbers
  -- A hot reload forgets every login: listed accounts still connected keep theirs.
  for pid in pairs(onlinePlayers()) do auth.grantAccount(pid) end
  -- One line for what was read; the loaders print only what needs reading.
  local got = {}
  local function some(n, word) got[#got + 1] = n .. ' ' .. word .. (n == 1 and '' or 's') end
  if race.configCount then some(race.configCount, 'setting') end
  some(#getLayouts(), 'layout')
  some(#derbyMod.getDerbyLayouts(), 'derby arena')
  if race.rulesCount then some(race.rulesCount(), 'saved ruleset') end
  local g = getGarage()
  some(#g.list, 'approved vehicle')
  if g.enforce then got[#got] = got[#got] .. ' (enforced: ' .. tostring(g.mode) .. ')' end
  some(#rosterWarm(), 'display name')
  print('[PhoenixRM] Server plugin loaded (build ' .. RM_BUILD
    .. ', circuit edition, map: ' .. getCurrentMap() .. '): ' .. table.concat(got, ', '))
  -- Only the lines that apply: nothing here is an error.
  if race.hosted then
    print('[PhoenixRM] Hosted version: this server runs no other programs, so it does not '
      .. 'restart or update itself, or post to Discord.')
    for _, name in ipairs({ 'update', 'discord' }) do
      local f = io.open(SERVER_DIR .. '/' .. name .. '.lua', 'r')
      if f then
        f:close()
        print('[PhoenixRM] ' .. name .. '.lua is left from a full install and is not used: delete it.')
      end
    end
  end
  if auth.adminPw == auth.DEFAULT then
    print('[PhoenixRM] WARNING: this server still has the default admin password, which anyone '
      .. 'can look up. Change it: prm password NEW on this console, or the Admin tab in game.')
  end
  if rawget(_G, 'RM_onConsoleInput') then
    print('[PhoenixRM] Type "prm help" on this console for its commands.')
  end
end
