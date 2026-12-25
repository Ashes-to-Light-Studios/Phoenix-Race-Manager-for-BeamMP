-- PhoenixRM - client GE extension (BeamMP bridge + checkpoint editor)
--
-- Multiplayer-only for racing. The BeamMP server (server/RaceManager/main.lua)
-- owns the session state; this extension does what only a client can do:
--   1. Checkpoint editor: place gate-style checkpoints at the local vehicle's
--      position AND heading. Each checkpoint is a FLAT RECTANGLE standing
--      perpendicular to the travel direction - a width (lateral span) by a
--      height (vertical extent, so high banking still gets covered). Both are
--      adjustable globally and per checkpoint from the UI.
--   2. Detect the LOCAL vehicle crossing each gate, in order, by intersecting
--      the frame-to-frame movement segment with that rectangle (the server has
--      no physics access). The last checkpoint placed is the start/finish line;
--      completing the checkpoint sequence and crossing it again scores a lap,
--      which is timed locally and reported upstream on RM_Lap. ONE event for
--      both kinds of session: which laps count is the server's rule, not this
--      file's (qualifying, for one, does not count the first).
--   3. Starting grid: place start positions along the grid, then put the local
--      car on the slot the server assigns and hold it there until GO.
--   4. Receive the server's state broadcasts, reset local lap tracking on
--      session changes, and hand the data to the UI app via guihooks.
--
-- Runs in BeamNG's GE Lua (LuaJIT / Lua 5.1 semantics) and talks to the
-- server through BeamMP's client bridge (TriggerServerEvent / AddEventHandler).
--
-- Author: Phoenix

local M = {}

-- ---------------------------------------------------------------------------
-- Tunables
-- ---------------------------------------------------------------------------
-- One table, not a local apiece: the top level is near Lua's 200-local limit,
-- and going over stops the file compiling, with no error in game.
local TUNE = {
  -- Most sectors a layout may define. The server caps it too (sector_test
  -- holds the two together).
  MAX_SECTORS = 20,
  DEFAULT_WIDTH = 20,    -- meters across the gate (lateral span)
  MIN_WIDTH = 2,
  MAX_WIDTH = 120,
  -- HEIGHT IS UP, DEPTH IS DOWN, both from the placement point, so a tall gate
  -- does not bury an equal amount of itself under the road.
  DEFAULT_HEIGHT = 8,     -- meters the gate rises ABOVE the placement point
  MIN_HEIGHT = 1,
  MAX_HEIGHT = 100,
  DEFAULT_DEPTH = 2,      -- meters it drops BELOW it
  -- Zero: the bottom bar never sits above the placement point.
  MIN_DEPTH = 0,
  MAX_DEPTH = 100,
  EDGE_RADIUS = 0.15,  -- meters; thickness of the drawn rectangle edge
  -- A race pole: fatter than an editor edge, but 0.35 read as pillars.
  POLE_RADIUS = 0.18,
  GHOST_ALPHA = 0.35,  -- mesh alpha applied to a ghosted car
  -- How far a placed thing clears the ground under it. A driven gate takes the
  -- car's origin, a clicked one the terrain hit; both are lifted by this.
  GROUND_CLEAR = 0.5,
  -- Meters per Raise/Lower press or shift+scroll step, gates and slots alike.
  LIFT_STEP = 0.1,
  -- A HELD arrow: one step, then after LIFT_HOLD_DELAY seconds it moves at
  -- LIFT_HOLD_SPEED m/s, gaining LIFT_HOLD_ACCEL m/s each second up to
  -- LIFT_HOLD_MAX, so digging a gate out is not a hundred clicks.
  LIFT_HOLD_DELAY = 0.4,
  LIFT_HOLD_SPEED = 0.5,
  LIFT_HOLD_ACCEL = 2.0,
  LIFT_HOLD_MAX   = 15,
  -- The panel repeats a held arrow every 0.2 s; silent this long, it was let go
  -- where the panel could not see (focus lost) and the hold ends.
  LIFT_HOLD_TIMEOUT = 0.6,
  -- Furthest one drag or ctrl+click may move a gate: a cursor ray near the
  -- horizon lands kilometers away.
  NUDGE_MAX_REACH = 500,
  -- Meters the cursor must travel before a drag moves anything (hand and
  -- raycast jitter).
  NUDGE_DRAG_MIN = 0.15,
  -- Frames a panel press suppresses world picking: the button's Lua can run a
  -- frame or two after the click is seen here.
  NUDGE_UI_GRACE = 3,
  -- Frames between panel pushes mid-drag: each push serialises the whole route.
  NUDGE_PUSH_FRAMES = 6,
  -- Heights to look for a buried point's surface at, shortest first, so the
  -- lowest surface above it wins and overhead geometry is never reached.
  GROUND_RESCUE_STEPS = { 2, 5, 12, 30, 60, 150 },
  GROUND_PROBE_DOWN = 200,
  -- A grid slot's ground rays start this far above the height they look near. A
  -- ray that starts underground hits nothing, so probing from the slot itself
  -- missed a road climbing past it and found the terrain under a deck instead.
  SLOT_PROBE_UP = 2.5,
  -- Longest step when walking the ground out to a new slot from a known one.
  SLOT_PROBE_STEP = 3,
  -- Last Checkpoint respawn (snapshot.trackZ). Heights above the road to look
  -- for a higher surface at the gate's center, for a car that crossed low on a
  -- banking. Short steps first, so an arch over the line is never reached.
  RESPAWN_SEARCH_UP = { 0.5, 1, 2, 3, 4, 6, 8, 10 },
  -- Most ride height a respawn keeps. A car airborne through the gate must not
  -- respawn in the air.
  RESPAWN_RIDE_MAX = 3.0,
  -- Reset ghost DURATIONS are a league rule the server broadcasts (ghost.rules);
  -- only local presentation and geometry live here.
  GHOST_FADE_OUT_SEC     = 1.0,   -- fade back to solid over the last second
  GHOST_OVERLAP_MARGIN   = 0.25,  -- meters added to every bound before testing
  GHOST_OVERLAP_WARN_SEC = 10.0,  -- blocked this long: warn the driver, tell the server
  -- Separation when a car cannot be measured: larger than any vehicle pair, but
  -- finite, so an unmeasurable car far away cannot block a ghost forever.
  GHOST_FALLBACK_RADIUS = 9.0,
  -- Longest a ghost will wait for its car to report a bounding box before
  -- starting the timer anyway.
  GHOST_SETTLE_MAX = 1.0,
  -- A rival switched off for invisible qualifying (ghost.stop) stays a ghost
  -- this long once it is back on: BeamMP moves it to its real place on the next
  -- position packet, some frames after the reset.
  GHOST_WAKE_SEC = 2.0,
  -- A car this new is not switched off yet: BeamMP is still setting its copy up.
  GHOST_STOP_DELAY = 3.0,
  -- Seconds; swallows same-crossing re-fires on the S/F gate. Low, so very short
  -- circuits still report.
  LAP_DEBOUNCE = 2.0,
  -- Meters a start position may be from the S/F line and still count as a grid
  -- behind it; past this the first crossing is a part lap (branch.gridIsOff).
  GRID_ON_LINE_RANGE = 250,
  -- Most cars a generated grid may put in one row. Two is a road-race grid and
  -- an oval's; three and four are short-track and dirt formats.
  GRID_MAX_WIDTH = 8,
  -- Meters a legal reset may move a car before it is treated as a RECOVERY
  -- teleport and undone. A repair in place moves it centimeters; BeamNG's
  -- recover/load-home drops it at a spawn point that is never this close.
  RECOVER_SNAP_RANGE = 25,
  -- An in-place reset keeps the car's yaw, so a spun car came back spun. Past
  -- this many degrees off the course it is turned to face it; inside it the
  -- driver's own heading is kept, since it follows a bend better than a line.
  RESET_FACE_TOLERANCE = 45,
  -- Meters from the next gate inside which the gate's own heading is the course
  -- direction. Closer than this the line to its center swings wildly.
  RESET_FACE_NEAR = 8,
  -- Meters off a mapped road's edge that still counts as being on it.
  RESET_ROAD_MARGIN = 3,
  -- Meters along the road route to the next gate that a reset car is aimed at.
  RESET_PATH_AHEAD = 15,
  -- A reset car faces the way it was last DRIVEN: sampled above this speed
  -- (m/s) with the nose within acos(ALIGN) of the velocity, so a spin, a slide
  -- or reversing samples nothing. Good within RANGE meters of where it was
  -- taken; past that, or with none, the next gate decides.
  RESET_TRAVEL_SPEED = 8,
  RESET_TRAVEL_ALIGN = 0.85,
  RESET_TRAVEL_RANGE = 150,
  -- The turn waits DELAY seconds for the reset to settle, then is re-checked
  -- for WINDOW seconds: BeamNG's recovery places the car over several frames
  -- and can put the old heading back after us. Never once the car is moving
  -- faster than STILL m/s, and at most TURNS times.
  RESET_FACE_DELAY  = 0.15,
  RESET_FACE_WINDOW = 1.2,
  RESET_FACE_STILL  = 3.0,
  RESET_FACE_TURNS  = 3,
  PROGRESS_EVERY = 0.3,   -- seconds between live-position reports
  -- CHECKPOINT SKIPS. A frame whose segment is longer than this many meters is
  -- a teleport (a reset to the last checkpoint, a recovery, a vehicle switch),
  -- never a skip: it can cut straight through gates. Racing speed is well under
  -- a meter a frame.
  SKIP_MAX_STEP = 30,
  -- Seconds after one of our own resets during which no skip is detected: a
  -- recovery can place the car over several frames.
  SKIP_RESET_QUIET = 0.5,
  -- A FREE START: meters a car may roll FORWARD of where the countdown let it
  -- go before GO. Past it is a jump start. Settling and rolling back are not.
  JUMP_START_DIST   = 1.0,
  -- THE LIFT-OFF: throttle INPUT at or under this is off; a car under this
  -- speed (m/s) is not serving it; nor is a car on the throttle. Both pause
  -- the countdown, which picks up where it stopped.
  LIFT_MAX_THROTTLE = 0.05,
  LIFT_MIN_SPEED    = 5,
  -- KEPT, OFF: throttle on for longer than the grace restarts the lift at its
  -- full length. Off, the throttle only pauses it. true brings it back.
  LIFT_RESTART      = false,
  LIFT_BLIP_GRACE   = 0.25,
  -- How often the vehicle VM is asked for the throttle while a lift is owed,
  -- how stale an answer may be before the countdown pauses, and how often the
  -- HUD line is redrawn as it counts down.
  LIFT_POLL_EVERY   = 0.1,
  LIFT_STALE        = 1.0,
  LIFT_HUD_EVERY    = 0.25,
  -- A lift reported served that the server has not taken off our row within
  -- this many seconds was refused: count it owed again.
  LIFT_ACK_WAIT     = 5.0,
  -- THE CAUTION SPEED WARNING: speed sampled this often; on once a car is
  -- SLOW_SLACK m/s (2 MPH) over for SLOW_CONFIRM seconds, off at the limit
  -- itself, so a car riding the number does not flicker.
  SLOW_EVERY        = 0.1,
  SLOW_SLACK        = 0.9,
  SLOW_CONFIRM      = 0.5,
  -- THE SPEED LIMITER (session.limiter): BeamNG's own, in the car's vehicle
  -- controller. Put on again this often while wanted (a reset, a pit stop's
  -- repair and a reloaded car all take it off), and set this many m/s under
  -- the limit (1 MPH), so the car settles at the number, not just over it.
  LIMIT_EVERY       = 0.25,
  LIMIT_UNDER       = 0.45,
  -- THE PIT LANE (pit.lane). Leaving is read on a gate this many metres wider
  -- each side (and taller), so a car that squeezes past the end of the exit
  -- gate is still out: turning the limiter off is never the dangerous mistake.
  -- Entering is read on the gate as placed.
  PIT_LANE_SLACK    = 10,
  -- With one exit gate, leaving is read this many metres each side of it: a
  -- car level with the exit out on the track has missed it, not stayed in. Not
  -- with two or more: the lane may run on past the first.
  PIT_LANE_PAST     = 60,
  -- A car this far from every pit gate and stall is not in the pit lane,
  -- whatever it crossed: the exit missed altogether.
  PIT_LANE_FAR      = 400,
  -- Near a stall: height either way, for the stall radius.
  PIT_LANE_DZ       = 5,
  -- A session gridded in the stalls starts in the pit lane: a car this close
  -- to a stall at the start is in it without crossing the entry.
  PIT_LANE_SEED     = 15,
  -- A black flag reported served: a row cleared within this is that serve,
  -- not race control withdrawing it.
  BLACK_ACK_WAIT    = 5.0,
  -- Seconds between two BLUE FLAG notices (and two backmarker heads-ups). The
  -- flag itself still shows for as long as it is out.
  BLUE_NOTICE_EVERY = 30,
  -- Meters before the S/F line the white flag shows: waved on the approach. Not
  -- off the progress report, which is 12 m between samples at 90 mph.
  WHITE_FLAG_AT = 50,
  -- Live lap clock push rate; the UI interpolates between pushes.
  LAP_TIME_EVERY = 0.25,
  -- Grid hold. Tighter than the server's 0.5 m, so the client normally corrects
  -- a car before the server sees it move.
  HOLD_DRIFT       = 0.75,  -- meters off the settled slot before putting it back
  HOLD_CREEP_SPEED = 0.60,  -- m/s on the slot: a lost freeze, re-pin where it is
  -- A placed car falls onto its suspension; enforcement waits for it to settle
  -- or it fights the settling.
  HOLD_SETTLE_GRACE = 3.0,  -- seconds allowed for a placed car to come to rest
  HOLD_SETTLED_SPEED = 0.20, -- m/s under which a car counts as settled
  -- ...but not before this: a car reports no velocity on the frame it is
  -- placed, so early stillness would anchor it at the drop height.
  HOLD_SETTLE_MIN  = 1.0,   -- seconds before stillness counts as settled
  HOLD_REPORT_EVERY = 0.25, -- seconds between position reports while held
  HOLD_CORRECT_COOLDOWN = 0.5, -- seconds after a correction before another
  -- Pit stall dwell: long enough to cost something. The repair lands part-way.
  -- The repair's seconds until the server sends its own (pitRepairSeconds).
  PIT_HOLD_SEC   = 5.0,
  -- Fuel until the server sends its own: once any goes in, and a whole tank's
  -- worth, prorated (pitFuelSeconds, pitFuelTankSeconds).
  PIT_FUEL_SEC      = 2.0,
  PIT_FUEL_TANK_SEC = 15.0,
  -- Less than this share of a tank to put in is a full tank: no fuel time.
  PIT_FUEL_MIN      = 0.005,
  -- Seconds between reads of the car's tanks while stalls are live. A read
  -- older than PIT_FUEL_STALE is no read.
  PIT_FUEL_EVERY    = 0.5,
  PIT_FUEL_STALE    = 2.0,
  -- NO REFUEL ON RESET (session.refuel): seconds the fuel the car had is sent
  -- again after a reset, for whenever the reset lands, and the rise between
  -- two reads (share of a tank) that is a refill nobody reported. Regen
  -- braking puts back far less in half a second.
  REFUEL_HOLD       = 1.0,
  REFUEL_JUMP       = 0.02,
  -- Shortest stop without a repair: a stop is a stop.
  PIT_MIN_SEC       = 1.0,
  -- A tire, and a whole set at once, until the server sends its own
  -- (pitTireSeconds, pitTireSetSeconds).
  PIT_TIRE_SEC      = 1.5,
  PIT_TIRE_SET_SEC  = 6.0,
  -- BeamNG's damage figure (beamstate.damage, flats taken out) at which a car
  -- counts as damaged: the game's own AI uses 1000.
  PIT_DAMAGE_J      = 1000,
  -- Seconds the freeze and ghost are re-asserted after a stop: recoverInPlace
  -- reloads the vehicle VM and both vehicle-side calls go with it.
  PIT_SETTLE_SEC = 1.5,
  -- Meters per direction-marker chevron.
  MARKER_CELL     = 3.0,
  -- Ceiling on marks per board, so an enormous one does not turn into a solid
  -- block of geometry drawn every frame.
  MARKER_MAX_MARKS = 60,
  -- Mark thickness as a fraction of the mark's own size, and how much fatter
  -- the dark outline behind it is drawn.
  MARKER_STROKE   = 0.17,
  MARKER_EDGE     = 1.9,
  -- Shapes (U turn, fork, P) draw larger than a cell, so a thinner ratio keeps
  -- the stroke comparable in meters. See place() in render.lua.
  MARKER_SHAPE_STROKE = 0.07,
  PIT_COOLDOWN   = 8.0,   -- before the same stall can trigger again
  -- A stall's footprint in meters, across and along: room to park, tested at
  -- the car's center.
  PIT_BOX_WIDTH  = 3.5,
  PIT_BOX_LENGTH = 6.0,
  PIT_BOX_MIN_W  = 2,  PIT_BOX_MAX_W = 20,
  PIT_BOX_MIN_L  = 3,  PIT_BOX_MAX_L = 30,
  -- m/s below which the car counts as stopped in the stall. Clipping a stall at
  -- speed must not freeze the car; the driver has to stop in it.
  PIT_STOP_SPEED = 0.7,
  PIT_PROMPT_EVERY = 1.5, -- seconds between "stop in the box" reminders
  -- Drawn height of a stall's walls. Not a rule: pit.inside ignores height.
  PIT_WALL_H     = 1.5,
  -- Meters (across the ground) within which a driver sees the stalls and the
  -- PIT OUT gate. Drawing only: pit.inside never reads it. Measured from the
  -- car, not from any gate it crossed, so no pit lane shape can hide a stall
  -- from a driver near it, and a lane far away costs nothing to draw.
  PIT_DRAW_DIST  = 200,
  START_SLOT_LEN  = 4.6,  -- meters; roughly one car long
  START_SLOT_WIDE = 2.2,
  -- A slot's z is the GROUND the car stands on, never the car's ref node: the
  -- ref node's height differs per car, and a fixed lift floated every slot.
  -- Deepest a slot may be lowered under the ground probed under it (a cone or a
  -- kerb at a corner reads as ground). Must stay under SLOT_PROBE_UP.
  SLOT_SINK_MAX  = 1.0,
  SLOT_DROP      = 0.1,   -- a placed car's lowest point starts this far up
  -- Ref-node heights past this are a bad measurement: GROUND_CLEAR is used.
  REF_HEIGHT_MAX = 3.0,
  -- Pole colors set outright: the stock value is black and cannot be lifted.
  -- `next` is the gate after the one aimed at, so the line through a corner
  -- reads early; a shade under the aimed gate so the two are not confused.
  POLE_MODE_RGB = {
    next = { 0.95, 0.45, 0.12 },
  },
  ROUTE_FILE = 'settings/raceManager/route.json',
}

-- Build stamp, pushed to the UI. Must match the server plugin and app.js -- see
-- the note in main.lua for why a mismatch is otherwise invisible.
local RM_BUILD = '0.38.1'

-- ---------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------
-- THE SESSION, AS ONE OBJECT: one local, and modules hold it without a getter
-- per rebound name. Mirrored from the server; the client owns only what it
-- measures (localLap, armedWp, timingActive).
local session = {
  -- Mirrored from the server broadcast.
  phase      = 'waiting',   -- waiting | grid | countdown | racing | qualifying | finished
  -- ASSIGNED PIT STALLS (teams.lua, on each driver row as pitStall; see
  -- pit.syncStalls): ours, which stalls a driver in the field has, the label
  -- drawn on each, and the seconds a stop in another driver's stall adds.
  stalls = { mine = nil, owned = {}, label = {}, sig = '', wrongSec = 0, teamShort = {} },
  totalLaps  = 5,
  raceFlag   = 'green',     -- green | yellow | red
  maxResets  = -1,          -- -1 unlimited, 0 none, N per driver per session
  resetMode  = 'inplace',   -- inplace | checkpoint
  -- A reset refuels (BeamNG's own), or the fuel the car had goes back in
  -- (session.refuel). The server's rule.
  resetRefuel = true,
  jokerEnabled = false,
  -- What a second joker run costs (the server's rule): 'time' | 'dsq', seconds.
  jokerExtra = 'time',
  jokerExtraSeconds = 30,
  -- The joker open on racing lap 1 too (the server's rule).
  jokerLap1 = false,
  -- A free start (the server's rule): the countdown lets go of the car and a
  -- roll off before GO is reported as a jump.
  freeStart = false,
  -- The reset penalty (the server's rule). `enabled`: every reset is reported,
  -- limited or not. `mode`: whether a stop serves a reset's seconds. The server
  -- rules on every reset.
  resetRule = { enabled = false, mode = 'off' },
  -- Sent to the tail of our lap after a reset under caution, not there yet.
  resetTail = false,
  -- THE PACE LAP, in two halves (see the server's race.paceLap):
  --   paceLap  the RULE: the race starts behind the pace car, so the final lap
  --            is one crossing further out (effectiveLapTarget).
  --   pacing   the CONDITION: the formation lap is running now.
  paceLap      = false,
  pacing       = false,
  -- THE CAUTION, distinct from a yellow raceFlag: a yellow is a local hazard,
  -- a caution freezes the running order.
  caution      = false,
  cautionLaps  = 0,
  -- Called and not yet official: the field is racing back to the line.
  cautionPending = false,
  -- THE BLUE FLAG, decided by the server, read off our own driver row:
  --   beingLapped   a car a lap or more up is close behind.
  --   lappingAhead  the car close ahead is a lap or more down.
  beingLapped  = false,
  lappingAhead = false,
  -- Off our own row too: the cars we passed under caution and have not given
  -- back (names), or nil.
  ucPassed     = nil,
  -- LAPS BACK under a caution, off our own row: laps awarded and not yet
  -- credited (they count once we are at the tail), the car we must drop behind
  -- until then (nil once in position), and our place on the frozen board.
  lapsOwed     = nil,
  tailBehind   = nil,
  myPos        = nil,
  -- PITTED UNDER CAUTION, off our own row: true from the stop until we are
  -- back in the order, where we rejoin the field.
  pitRejoin    = false,
  -- Our caution place has locked: the row carries cautionDown from the lock
  -- to the green. Under Race back to the line, a car still racing back has
  -- none yet.
  cautionLocked = false,
  -- The safety car (cautionSpeed.leader): our row is in the pack, so we are
  -- held to the caution speed. Off it we are driving up to the car ahead.
  inPack = false,
  -- PUT IN MID-SESSION (the server's race.putIn, our row's joinOut): `out`
  -- while we drive to the start/finish line, where our session resumes; a
  -- ghost until then. `latch`: we crossed it and told the server, whose row
  -- still says joinOut until it has the crossing. See session.join.sync.
  join = { out = false, latch = false },
  -- THE CAUTION SPEED (RM_Update cautionSpeed): the number and the unit it was
  -- set in, and whether a car over it is warned. `slow` is the warning (see
  -- session.slow.update); `imperial` is the driver's own Units option, nil
  -- until read.
  -- `limiter`: hold a car at it with the speed limiter too, where it is warned.
  -- `leader`: the safety car. A locked car is held only once it is inPack.
  -- `only`: with `leader`, only the front car is ever inPack: every other car
  -- is free to close up and never held.
  cautionSpeed = { v = 50, unit = 'mph', warn = true, limiter = false, leader = false, only = false },
  -- THE PIT LANE SPEED (RM_Update pitSpeed): the same, from the pit entry to
  -- the pit exit; `limiter` off is no pit lane speed at all. `radius`: a layout
  -- without both gates has its pit lane within this many metres of a stall.
  pitSpeed = { v = 40, unit = 'mph', limiter = false, radius = 15 },
  slow = {
    over = false, mps = 0, due = 0, overFor = 0, imperial = nil,
    -- Built when the speed or the units change, never per frame.
    text = '50 MPH (80 KM/H)', paceLine = nil,
    -- What holds the car now ('caution', 'pace' or 'pit', nil free) and the
    -- limit it holds it to in m/s (slow.held).
    kind = nil, limit = nil,
  },
  -- THE SPEED LIMITER being held on our car (session.limiter.update): the car
  -- it is on, the m/s it was set to, what holds it, the next re-assert, and
  -- what the car said when asked (true has one, false has none, nil unknown).
  limiter = {
    vehId = nil, mps = nil, kind = nil, due = 0,
    supported = nil, toldNone = nil,
  },
  -- CHECKPOINT SKIPS. The rules, mirrored from RM_Update (cpSkip): detection
  -- runs only while `enabled`, and looks `maxGates` gates past the armed one.
  cpSkip = {
    enabled = false, warnings = 1, type = 'time',
    penaltySec = 5, liftSec = 3, liftWindow = 30, maxGates = 2,
    -- Serving penalty seconds in a stall: the rule in force, and its window.
    pitMode = 'off', pitLaps = 3,
  },
  -- This lap had a skip on it: RM_Lap says so and the server times nothing.
  lapCut      = false,
  -- Has this car cleared a gate since GO? Until it has, the S/F line is never a
  -- skip target: a grid behind the line drives over it first.
  gateCleared = false,
  -- Teleport guard after one of our own resets: frames, and a time on localTime.
  skipQuietFrames = 0,
  skipQuietUntil  = -1,
  -- Our own row's tallies as last seen (nil reads 0), so a CHANGE is what
  -- raises a notice: warnings spent, penalty seconds, lifts owed.
  -- serveBy and missed: the pit window (the last lap a stop counts on) and a
  -- window that closed unserved.
  -- cut: of pen, the seconds the skip rule added (only grows): what a skip
  -- notice counts.
  -- resetOwed/resetBy: the reset penalty's seconds still to serve, and the
  -- last lap to serve them on.
  cpRow = { warn = 0, pen = 0, lift = 0, cut = 0, window = nil, serveBy = nil, missed = false,
    resetOwed = 0, resetBy = nil },
  -- THE LIFT-OFF being served (lift.update): the throttle and speed off the
  -- last poll, the countdown, and lifts sent served the row does not show yet.
  lift = {
    left = 0, overFor = 0, restarted = false, active = false,
    throttle = nil, speed = 0, at = -1, pollLeft = 0, paused = false,
    sent = 0, sentAge = 0,
  },
  -- A BLACK FLAG out for us, off our row: { sec, by, why }, or nil. And the
  -- rule (RM_Update bf): the stop's seconds, the laps, the stalls loaded.
  black = nil,
  bf    = { seconds = 10, laps = 3, stalls = 0 },
  -- A restart is called and the green falls as the leader reaches the line.
  restartPending = false,
  -- The heat program: a heat can run its own distance (effectiveLapTarget).
  heatCount    = 0,
  heatCurrent  = 0,
  heatLaps     = 0,
  -- Laps added to the race under way: caution laps that did not count, and
  -- race control's +1 / -1 (the server's race.extraLaps).
  extraLaps    = 0,
  -- The leader's next crossing cannot finish the race (a caution under a
  -- finish rule): no white or checkered on the approach.
  flagsHeld    = false,
  -- Which heat we were drawn into (nil: none). Compared with heatCurrent to
  -- explain why our car is intangible during somebody else's heat.
  myHeat       = nil,
  -- This driver's own lap, measured here because only the client sees the car
  -- cross anything. The server scores what this reports.
  localLap     = 1,
  armedWp      = 1,         -- next gate the local car must cross
  timingActive = false,     -- quali: false until the first S/F crossing (out lap)
  lapStart     = 0,         -- localTime at the start of the current lap
  prevPos      = nil,       -- vehicle position last frame (the crossing segment)
  resetsUsed   = 0,         -- what THIS client has spent
  -- Joker lap progress, per driver and per session.
  jokerArmed   = 1,         -- next joker gate the local car must cross
  jokerTaken   = false,     -- every run owed completed this race
  jokerLapUsed = nil,       -- lap the joker was first taken on, for the UI
  jokerRuns    = 0,         -- runs completed this race
  jokerDue     = 1,         -- runs owed, off our row: 2 after a jump start
  -- Where the server put this car for the start, and whether the hold is on.
  gridSlot   = nil,
  -- gridSlot indexes the PIT STALLS, not the start positions: the server
  -- gridded this session there (RM_GridAssign's grid = 'pits'). See gridList.
  gridFromPits = false,
  gridFrozen = false,
  -- TIMED RACE, mirrored from the server:
  --   raceExpired  the clock is out; the final lap begins when the leader next
  --                takes the line.
  --   lastLapNum   the leader has been past; completing this lap ends your race.
  raceExpired  = false,
  lastLapNum   = nil,
  -- 'laps' | 'timed' | 'endurance'. Needed here: the flags are decided on this
  -- client, and a timed race has no lap target to count towards.
  raceMode     = 'laps',
  -- Out of the session: finished, retired, or eliminated. 'race' | 'derby'.
  spectatorLock = nil,
  -- Is this client an authenticated admin? Cached to survive the pause menu,
  -- corrected whenever the server refuses a command (BeamMP reuses session ids).
  isAdmin = false,
  -- 'admin' | 'moderator'. isAdmin gates every control; this narrows three.
  -- nil MEANS FULL ADMIN: offline and pre-tier servers send no role.
  role = nil,
}

-- THE TRACK, AS ONE OBJECT. Its fields are rebound when a layout loads
-- (route = cps); `track` never is, so anything handed it sees every change.
local track = {
  -- The RM_ApplyLayout payload last applied, so an identical re-send is a no-op.
  appliedRaw = nil,
  -- Checkpoints: ordered { x, y, z, hx, hy }, where (hx, hy) is the normalized
  -- direction of travel captured at placement. The LAST one is the start/finish
  -- line. A gate may carry its own width/height/depth; absent, it inherits the
  -- defaults below.
  route = {},
  -- Optional rallycross joker route: a second, independent gate sequence.
  jokerRoute = {},
  -- Pit stalls. Never part of the checkpoint sequence.
  pitRoute = {},
  -- The pit lane's mouth and its exit. Arrays, because a lane can have more
  -- than one way in. Declared HERE and not only where a layout is applied: the
  -- renderer reads them every frame, including before any layout exists, and a
  -- nil here is a crash in the draw path rather than an empty lane.
  pitEntry = {},
  pitExit  = {},
  -- Starting grid, slot 1 is pole. Travels with the layout.
  startPositions = {},
  -- Circuit or sprint. A point-to-point stage is driven once and its last gate
  -- is a FINISH. Travels with the layout.
  pointToPoint = false,
  -- A point-to-point layout filed as a drag strip. Saved with the layout; only
  -- true while pointToPoint is.
  dragStrip = false,
  -- The gate an out lap arms first, by number (branch.firstGate). Past 1 for a
  -- grid part way round. Travels with the layout.
  firstCheckpoint = 1,
  -- The same for a field started in the pit stalls (branch.pitFirstGate): the
  -- pits are rarely where the track grid is. Travels with the layout.
  pitFirstCheckpoint = 1,
  -- SECTORS, defined by the admin: { from = a, to = b }, each end a checkpoint
  -- number or 0 for the start/finish line. 0 rather than the line's number,
  -- because the line is whichever gate is LAST and moves as gates are added.
  -- Empty: every checkpoint closes a sector of its own, as before sectors
  -- could be defined. Travels with the layout.
  sectors = {},
  -- Size given to newly placed gates, and the layout's stored default for any
  -- gate without an override of its own.
  checkpointWidth  = TUNE.DEFAULT_WIDTH,
  checkpointHeight = TUNE.DEFAULT_HEIGHT,
  checkpointDepth  = TUNE.DEFAULT_DEPTH,
}

-- WHO OWNS THE ROUTE BUFFER. The route tables are both the track this client
-- races against and the editor's working copy, so an incoming layout must not
-- overwrite what an admin has half-built (the app re-requests state on every
-- mount, and the server answers with the globally loaded layout).
local edit = {
  -- Is the panel open. Mirrored because the authoring furniture is drawn from
  -- Lua; a closed app means a closed editor.
  open   = false,
  -- Which list the editor appends to: main | joker | pit | branch | marker | start.
  target = 'main',
  -- Draw the gates at all (Hide/Show): this client's view, not the race.
  visualize = true,
  -- The player's own gate switches: checkpoint poles (armed and next), the Pit
  -- In sign (never the stalls) and the joker gate, each on its own. Separate
  -- from visualize, so hiding them to race never blanks the editor. The app
  -- holds the preferences; Lua keeps none.
  poles      = true,
  pitGates   = true,
  jokerGates = true,
  -- Fingerprint of the buffer as the server last handed it over. nil until a
  -- layout is applied, which keeps late joiners and drivers on the plain path.
  stamp   = nil,
  -- Name of a layout whose apply was refused, so the panel can name it.
  refused = nil,
}

-- DIRECTION MARKERS: signage, and nothing else. Placed like a checkpoint, but
-- never armed, crossed, timed or counted; the crossing code does not know they
-- exist.
local marker = {
  -- Placed markers: { x, y, z, hx, hy, width, height, depth, kind }.
  list = {},
  -- The symbol the next placed marker gets. Changeable after placement too.
  kind = 'right',
}

-- Every symbol, in one place. The order is the order the panel offers them.
marker.KINDS = { 'right', 'left', 'up', 'down', 'uturn', 'splitRight', 'splitLeft', 'pit' }
marker.LABEL = {
  right = 'Right', left = 'Left', up = 'Straight on', down = 'Slow / stop',
  uturn = 'U turn', splitRight = 'Split, keep right', splitLeft = 'Split, keep left',
  pit = 'Pit lane',
}

-- SYMBOL GEOMETRY: { x1, y1, x2, y2 } segments in a -1..1 cell, +x to the
-- marker's right as a driver faces it, +y up. Segments, not text, because
-- debugDrawer text does not scale with distance.
marker.GLYPH = {
  -- CHEVRONS, not arrows: tiled, they read as one long arrow (">>>>>>").
  right = { {-0.55,0.8, 0.45,0}, {0.45,0, -0.55,-0.8} },
  left  = { {0.55,0.8, -0.45,0}, {-0.45,0, 0.55,-0.8} },
  up    = { {-0.8,-0.55, 0,0.45}, {0,0.45, 0.8,-0.55} },
  down  = { {-0.8,0.55, 0,-0.45}, {0,-0.45, 0.8,0.55} },
  -- These are SHAPES, not tiled marks, so they carry a stem. Strokes are filled
  -- quads drawn fattened (outline) then as a face, ends extended by half the
  -- thickness, so short or shallow-angled segments overlap into a blob. Keep
  -- every segment longer than the stroke is wide and joins at right angles.
  -- U turn: up the left, across, down the right, arrowhead pointing down.
  uturn = { {-0.45,-0.85, -0.45,0.55},
            {-0.45,0.55, 0.45,0.55},
            {0.45,0.55, 0.45,-0.25},
            {0.45,-0.25, 0.10,0.10},
            {0.45,-0.25, 0.80,0.10} },
  splitRight = { {0,-0.8, 0,-0.1}, {0,-0.1, -0.45,0.5}, {0,-0.1, 0.5,0.5},
                 {0.5,0.5, 0.1,0.42}, {0.5,0.5, 0.44,0.08} },
  splitLeft  = { {0,-0.8, 0,-0.1}, {0,-0.1, 0.45,0.5}, {0,-0.1, -0.5,0.5},
                 {-0.5,0.5, -0.1,0.42}, {-0.5,0.5, -0.44,0.08} },
  -- A stencil P: stem, top bar, right side, waist bar, all axis-aligned (see
  -- the stroke note above).
  pit = { {-0.40,-0.80, -0.40,0.80},
          {-0.40,0.80, 0.30,0.80},
          {0.30,0.80, 0.30,0.15},
          {0.30,0.15, -0.40,0.15} },
}

-- Which symbols TILE as a repeating mark and which are one shape.
-- A chevron field wants to be dense; a U turn wants to be legible.
marker.TILES = { right = true, left = true, up = true, down = true }

function marker.validKind(k)
  k = tostring(k or '')
  for i = 1, #marker.KINDS do
    if marker.KINDS[i] == k then return k end
  end
  return nil
end

-- PROPS: static scenery saved with the layout (see props.lua). Required up here,
-- not with the other modules: the purge, the save and the fingerprint below
-- all read props.list. Initialised further down, once groundAt exists.
local props = require('raceManager/props')

-- BRANCHING ROUTES. Slot i is cleared by the main gate route[i] OR any branch
-- gate authored against slot i. Nothing remembers which: armedWp stays an index
-- bounded by #route, so laps, counts and the running order are unchanged. The
-- same rule covers a split lane and a head-on oval.
local branch = {
  -- As authored, flat: { { slot, x, y, z, hx, hy, ... }, ... }
  list   = {},
  -- slot -> gates, resolved when a layout is applied. nil for a slot with no
  -- branch, so the per-frame path is one index and no allocation.
  bySlot = {},
  -- Does this track grid away from the S/F line? Decides whether the first
  -- crossing is an out lap, and until then the line is the only armed gate.
  gridOffLine = false,
  -- Editor: the checkpoint the next placed branch gate belongs to.
  editSlot = 1,
}
local selfSpectating   = false     -- this player has opted out of the field

-- What the session WANTS held ('race' | 'derby' | nil), apart from whether the
-- freeze is applied, so it can be put back when a placement reset drops it.
local holdWanted     = nil
local setLocalVehicleFrozen      -- forward declaration, assigned further down

-- GRID HOLD, VERIFIED. The freeze is lost whenever the vehicle VM reloads (a
-- late placement echo, a driver reset, a respawn), so while a hold is wanted the
-- car's drift from its slot is watched and corrected. Driven by movement, never
-- a timer: re-freezing resets the drivetrain, so a car that is behaving is left
-- alone to rev and pick a gear against the hold.
local hold = {
  -- Where the car came to rest after placement; drift is measured from here,
  -- not from the slot, which is above the ground by the suspension drop.
  anchor      = nil,
  -- The slot itself, for putting a car back before it has settled.
  slot        = nil,
  rot         = nil,   -- the rotation it was placed with
  settleLeft  = 0,     -- seconds of grace left for a just-placed car to rest
  reportLeft  = 0,     -- seconds until the next position report to the server
  correctLeft = 0,     -- cooldown after a correction, so one slip is not a storm
  corrections = 0,     -- how many times this car has been pulled back
}
-- Forward declaration: the placement scheduler ghosts the field on the way in.
local setGhostReason             -- forward declaration, assigned further down

-- Everything ghosting knows, in ONE table: one local for state and functions,
-- and declared above onVehicleResetted, which arms a reset ghost, while the
-- functions are filled in further down.
local ghost = {
  -- veh[gameVehId] = { reason = true, ... }; ghosted while non-empty. Per car,
  -- so two drivers resetting a second apart never end each other's ghost.
  veh     = {},
  -- Our own car's id while we are a finished driver, so alphaFor keeps it
  -- unfaded and the reason comes off that car even after a reset into another.
  finishedOwn = nil,
  -- Everyone else's cars that are out of the race: [gameVehId] = tostring(pid)
  -- of the driver it went on for, and the server's last list of those drivers.
  -- A pid missing from the list ends the ghost (disconnect mid-ghost).
  finishedRemote = {},
  finishedList = {},
  -- Practice ghosts (ghost.practiceSync): our own car while we practise
  -- ghosted, the server's list of everyone else who is, and
  -- [tostring(pid)] = gameVehId (false until their car appears).
  practiceOwn = nil,
  practiceList = {},
  practiceRemote = {},
  -- The 'bystander' reason is on our own rig (ghost.syncBystander), never the
  -- field: true while it is wanted.
  bystander = false,
  applied = {},   -- [gameVehId] = true while the ghost is actually applied
  -- Cars whose reasons have gone but which still overlap another car: retried
  -- until the space is clear.
  pending = {},
  -- Rivals switched off for invisible qualifying (ghost.stop): [gameVehId] =
  -- { tag = true when we hid the nametag }. Back on, each one is in `waking`,
  -- [gameVehId] = seconds left, with the reason 'wake'. `born` is localTime at
  -- the spawn.
  off     = {},
  waking  = {},
  born    = {},
  -- Seconds left per vehicle, for the fade. Only reset ghosts have a clock.
  left    = {},
  -- Last alpha pushed per car, so the fade skips unchanged engine calls.
  alpha   = {},
  -- Field-wide reasons in force ('quali', 'placement'), re-asserted by the sweep.
  field   = {},
  -- Our own reset ghost. A repeat reset restarts it rather than stacking.
  own = {
    pid      = nil,    -- our BeamMP id, as the server knows us
    vehId    = nil,    -- the car the ghost is on
    settling = false,  -- placed, but not yet reporting a usable bounding box
    settleLeft = 0,    -- ...and a cap on how long that wait may last
    left     = 0,      -- seconds of base timer remaining
    total    = 0,      -- base duration this ghost was granted (for the fade)
    blocked  = 0,      -- seconds spent waiting for an occupied space to clear
    warned   = false,  -- the "move clear" warning has been sent once
  },
  -- Other clients' ghosts: remote[pid] = the SERVER-CLOCK time it ends. An end
  -- time, not a countdown, so latency shortens a ghost rather than lengthening
  -- it, and every receiver lands on the same instant.
  remote = {},
  -- Estimated server clock (race.time), set per broadcast and advanced locally.
  serverTime = 0,
  -- League rules, mirrored from the server; defaults until it is heard from.
  -- qualiInvisible: a 'quali' ghost is alpha 0, not GHOST_ALPHA: switched off.
  rules = { onReset = true, minSec = 5.0, maxSec = 15.0, qualiInvisible = false },
  -- What the cars were last drawn for: an invisible quali ghost in force.
  qualiHidden = false,
  -- Why our ghost is held past its timer, for the log.
  blockReason = nil,
  refresh  = 0,       -- seconds until the next re-assert sweep
  -- [pid] = that player's local vehicle id, cached: the lookup allocates and the
  -- fade runs every frame.
  remoteVeh = {},
  hudLeft  = 0,       -- seconds until the next HUD push is due
  hudShown = false,   -- a HUD push has been sent that the UI is still showing
  -- [vehId] = seconds left of a derby respawn ghost, counted locally: race.time
  -- is frozen during a derby, so an end time from it would never arrive.
  respawn  = {},
}

-- ---------------------------------------------------------------------------
-- Display names on the BeamMP nametag
-- ---------------------------------------------------------------------------
-- Adds the admin-set alias as a SUFFIX on BeamMP's own nametag, through
-- MPVehicleGE.setPlayerNickSuffix(guestName, tagSource, text). Never take over
-- the render (hideNicknames): BeamMP owns the fade, occlusion and player
-- settings. The tagSource key keeps other mods' suffixes separate.
-- Never write getPlayers()[pid].name: it is BeamMP's lookup key, and
-- onPlayerLeft matches on it, so a renamed player is never cleaned up.
local nametag = {
  -- Namespaced so BeamMP files our suffix separately from every other mod's.
  SOURCE  = 'raceManager',
  -- [guest name] = the suffix we last set, keyed by name as the API is.
  applied = {},
  on      = false,     -- mirrored from the server broadcast
  sig     = nil,       -- last applied alias set, to skip unchanged broadcasts
}

-- CLEARING PASSES '' NEVER nil: BeamMP's setter shifts its arguments on a nil
-- text and writes 'raceManager' under the 'default' source, where we cannot
-- find it again.
function nametag.set(guestName, text)
  if type(guestName) ~= 'string' or guestName == '' then return end
  if not (MPVehicleGE and type(MPVehicleGE.setPlayerNickSuffix) == 'function') then
    return
  end
  pcall(MPVehicleGE.setPlayerNickSuffix, guestName, nametag.SOURCE, text or '')
end

-- Take every suffix back off: rule off, session end, extension unload.
function nametag.clearAll()
  for guestName in pairs(nametag.applied) do nametag.set(guestName, '') end
  nametag.applied = {}
  nametag.sig = nil
end

-- Apply the aliases from the latest broadcast: `name` is the BeamMP name the
-- setter matches on, `alias` what an admin typed. Skipped when unchanged: the
-- setter searches BeamMP's player list per call, three broadcasts a second.
function nametag.apply(drivers)
  if not nametag.on then
    if next(nametag.applied) ~= nil then nametag.clearAll() end
    return
  end
  if type(drivers) ~= 'table' then return end

  local parts = {}
  for i = 1, #drivers do
    local row = drivers[i]
    if type(row) == 'table' and type(row.name) == 'string' and row.alias then
      parts[#parts + 1] = row.name .. '=' .. tostring(row.alias)
    end
  end
  table.sort(parts)
  local sig = table.concat(parts, '\1')
  if sig == nametag.sig then return end
  nametag.sig = sig

  local wanted = {}
  for i = 1, #drivers do
    local row = drivers[i]
    -- No suffix repeating the tag: a player named for their own account.
    if type(row) == 'table' and type(row.name) == 'string' and row.alias
        and tostring(row.alias):lower() ~= row.name:lower() then
      wanted[row.name] = ' (' .. tostring(row.alias) .. ')'
    end
  end
  -- Off first, so a removed or renamed alias loses its old suffix.
  for guestName in pairs(nametag.applied) do
    if not wanted[guestName] then
      nametag.set(guestName, '')
      nametag.applied[guestName] = nil
    end
  end
  for guestName, text in pairs(wanted) do
    if nametag.applied[guestName] ~= text then
      nametag.set(guestName, text)
      nametag.applied[guestName] = text
    end
  end
end

-- Pit stalls: an AREA a driver may choose to use, kept out of `route` so it is
-- never mandatory and never inside lap or split validation. Driving into one
-- stops the car, repairs it in place and releases it.
local pit = {
  active   = false,  -- a stop is running
  left     = 0,      -- seconds until release
  -- Seconds left of re-asserting the freeze and ghost after servicing: the
  -- repair reloads the vehicle VM asynchronously and takes both with it.
  settleLeft = 0,
  cooldown = 0,      -- a short delay before the same stall is live again
  -- The car has to LEAVE a stall before it can serve another stop. A cooldown
  -- alone re-caught a car still parked in it (a reset in place leaves it there),
  -- freezing and ghosting it for the rest of the race.
  mustLeave = false,
  -- No "in the lane" state: the stalls are drawn whenever the car is near them
  -- (TUNE.PIT_DRAW_DIST). Hiding them behind the entry gate and showing them
  -- again at the next checkpoint hid them from a driver who crossed a
  -- checkpoint IN the lane (a branch gate, a line spanning the pits).
  stops    = 0,      -- how many this session, for the log
  -- Throttles the "stop in the box" prompt while a car creeps through.
  promptLeft = 0,
  -- The car this stop ghosted, so it can be un-ghosted after a VM reload.
  ghostVeh = nil,
  -- Whether this stop announced the ghost (false if a reset ghost owns it).
  ghostSent = false,
  -- Penalty seconds this stop is serving on top of the service hold; reported
  -- only when the stop runs to the end.
  serving = 0,
  -- A black flag's seconds this stop is serving too (nil: none), and when one
  -- was reported served (localTime), so the row clearing just after is not
  -- told as withdrawn. Only just after: a flag raised during the stop stays
  -- out, and a later withdrawal of it is told.
  black = nil,
  blackSentAt = nil,
  -- The stall this stop is in, and the seconds it adds for being another
  -- driver's (pit.wrongExtra).
  stall = nil,
  wrong = 0,
  -- THE PIT LANE, for its speed (pit.laneUpdate). In from crossing a pit entry
  -- to crossing a pit exit; a layout without both is in within the stall
  -- radius instead. `known`: settled for this car and session (false re-reads
  -- it); `prev`: last frame's position, nil after a jump (no crossing read);
  -- `gates`: route gates cleared since it last went in or out.
  lane = { inside = false, known = false, mode = nil, veh = nil, prev = nil, gates = 0 },
  -- THE DRIVER'S PLAN: what a stop services, from the racer app or a key.
  -- The full service as shipped. Read as the car stops, so a change on the way
  -- down the pit lane counts; a stop already running keeps the plan it
  -- started with.
  -- tireSet: the tires a stop changes with wear on ('all', 'front', 'rear',
  -- 'left', 'right', or one corner 'fl', 'fr', 'rl', 'rr'). With wear off
  -- every tire is alike, so all of them. pit.effective is what is done.
  -- fuelTo: how full the fuel leaves the car, in percent (pit.FUEL_STEPS).
  plan = { fuel = true, repair = true, tires = true, tireSet = 'all', fuelTo = 100 },
  -- Each service's seconds: the server's (pitStopRule), TUNE until it says.
  -- tires: a tire; tireSet: a whole set at once.
  times = { repair = TUNE.PIT_HOLD_SEC, tires = TUNE.PIT_TIRE_SEC, tireSet = TUNE.PIT_TIRE_SET_SEC,
    fuel = TUNE.PIT_FUEL_SEC, fuelTank = TUNE.PIT_FUEL_TANK_SEC },
  -- The most fuel a stop fills the car to, in liters, every fuel tank together
  -- (pitStopRule.fuelLimit). 0: every tank full.
  fuelLimit = 0,
  -- What race control lets a driver pit for (pitStopRule): each service, and
  -- how finely tires may be changed with wear on: 'set' (all of them),
  -- 'pair' (or fronts, rears, lefts, rights) or 'single' (or one tire).
  -- lock: race control's strategy, every allowed service at every stop.
  allow = { fuel = true, tires = true, repair = true, change = 'single', lock = false, sig = nil },
  -- The car as last read before a stop: { veh, list, damage, flats, at }, list
  -- being { name, ratio, capacity } per fuel tank or battery. Read AHEAD of the
  -- stop: the reset puts the tanks back to the starting fuel, and the damage
  -- and flats to none, before a read queued at the stop would land.
  tanks = nil,
  fuelDue = 0,
  -- This stop: the car, whether it resets (repair) and wants fuel, the fuel
  -- seconds charged, and what each tank is put at ({ [name] = ratio }, or
  -- nil). The target is sent again after the reset, which refills the tanks
  -- to the starting fuel whenever it lands. fuelAsked: no fresh read existed,
  -- one was asked for at the stop. fuelTo: the liters the fuel limit fills
  -- the car to, when the limit and not the tanks or the plan is what stops the
  -- fill. fuelPct: the plan's fuelTo as the stop began.
  vehId = nil, reset = false, fuelWanted = false, fuelSec = 0, fuelTarget = nil, fuelAsked = false,
  fuelTo = nil, fuelPct = 100,
  -- Why this stop charges the repair ('chosen', 'damaged') and the tires
  -- ('chosen', 'flat'), or nil: not charged. tireSet: the chosen set's wheels
  -- with wear on (nil: every tire), tireLabel its name; tireNames: the tires
  -- changed and charged, tireExtra how many of them are flats outside the set.
  repairBy = nil, tiresBy = nil, tireSet = nil, tireLabel = nil, tireNames = nil, tireExtra = 0,
  -- The hold's parts: penalty and wrong stall seconds, the shortest stop, and
  -- the total so far. A read landing late moves the total, not the parts.
  hold = { extra = 0, min = 0, total = 0 },
}

-- The list THIS session's grid slot indexes: the pit stalls when the server
-- gridded the field there, else the start positions. Editor, derby, drag and
-- practice always mean the start positions and do not come through here.
local function gridList()
  return session.gridFromPits and track.pitRoute or track.startPositions
end

-- Local lap tracking (reset on every session change)
local localTime    = 0

-- FREE PRACTICE: timed on this client, never reported as a session lap (no
-- RM_Lap, progress, leaderboard or cup). The server hears practice ending, the
-- ghost choice, and each lap on a saved circuit for its practice board
-- (RM_PracticeLap). NOT a session: sessionRunning() stays false, so grid, hold, resets,
-- flags and spectating ignore it. It ENDS when a session starts (practice.stop).
--   on        practising right now
--   layout    the track pulled up, for the readout
--   lapTarget how many laps the driver asked for, 0 = unlimited
--   lapsDone  laps completed since practice started
--   ghost     the driver's choice: a ghost to everybody while practising
--   complete  the lap target was reached; the panel keeps the laps up
--   drag      a drag strip: solo passes (drag.lua), not laps. Kept through
--             `complete` so the panel still says passes
--   auto      started on its own on whatever circuit this client holds
--             (practice.autoCheck): solid, no pit stalls, no lap target,
--             nothing told back
--   outLap    auto only: the line is armed and no clock runs until it is
--             crossed, since the car can be anywhere on the map
--   run       counts starts, so the panel empties its laps on a new run
--   allowed   the server's autoPracticeNow: switch on and no session
local practice = { on = false, layout = nil, lapTarget = 0, lapsDone = 0,
                   ghost = true, complete = false, drag = false,
                   auto = false, outLap = false, run = 0,
                   allowed = false }

-- SELF-TIMING: this driver's lap and sector deltas, entirely local: a delta to
-- your own previous lap needs no server and no other car.
--   sectorStart  localTime the current sector began
--   prevLap      the last TIMED lap, which the lap delta is measured against
--   bestSector   [n] = fastest time seen for sector n this session
--   sectors      [n] = this lap's sector times, for the readout
--   passed       [gate] = localTime this car last crossed that gate, the line
--                as 0; a defined sector runs from one of these to the next.
local timing = { sectorStart = 0, prevLap = nil, bestSector = {}, sectors = {},
                 passed = {} }

-- Wiped on every session change. Starting the clock is crossing the line.
local function timingReset()
  timing.sectorStart = localTime
  timing.prevLap     = nil
  timing.bestSector  = {}
  timing.sectors     = {}
  timing.passed      = { [0] = localTime }
end

-- A gate number as a sector end: the line is 0, whatever its number. So is
-- anything past the route, which is where a reference to the old line lands
-- when the last gate is taken away.
function timing.gateKey(n)
  n = math.floor(tonumber(n) or 0)
  if n <= 0 or n >= #track.route then return 0 end
  return n
end

-- A layout's sectors as they arrive, kept only where both ends name a gate on
-- the route now loaded (the server checks the same on save).
function timing.unbundleSectors(raw)
  local out = {}
  if type(raw) ~= 'table' then return out end
  local n = #track.route
  for _, sec in ipairs(raw) do
    local from = type(sec) == 'table' and tonumber(sec.from)
    local to   = type(sec) == 'table' and tonumber(sec.to)
    if from and to then
      from, to = math.floor(from), math.floor(to)
      if from >= 0 and to >= 0 and from < n and to < n and from ~= to then
        out[#out + 1] = { from = from, to = to }
      end
    end
  end
  return out
end

-- The sectors for a save, each end as the server checks it (the line is 0).
-- Returns nil and the number of a sector that starts and ends at one gate,
-- which times nothing and would be refused.
function timing.bundleSectors()
  if #track.sectors == 0 then return nil end
  local out = {}
  for i, sec in ipairs(track.sectors) do
    local from, to = timing.gateKey(sec.from), timing.gateKey(sec.to)
    if from == to then return nil, i end
    out[i] = { from = from, to = to }
  end
  return out
end

-- A checkpoint is going away. A sector starting or ending there moves to the
-- gate before it; CP 1's goes to the line, which IS the gate before it.
function timing.sectorsLoseGate(index)
  for _, sec in ipairs(track.sectors) do
    if sec.from == index then sec.from = index - 1 end
    if sec.to == index then sec.to = index - 1 end
  end
end

-- A checkpoint moved in the order: sector ends follow the gate they name,
-- the way the first checkpoint does. The line (0) stays the line.
function timing.sectorsReorder(from, to)
  local lo, hi, step = math.min(from, to), math.max(from, to), (from < to) and -1 or 1
  local function moved(v)
    if v == 0 then return 0 end
    if v == from then return to end
    if v >= lo and v <= hi then return v + step end
    return v
  end
  for _, sec in ipairs(track.sectors) do
    sec.from, sec.to = moved(sec.from), moved(sec.to)
  end
end

-- One sector done: hold its time against this driver's best for that sector.
function timing.closeSector(n, count, t)
  if not (t > 0) then return end
  timing.sectors[n] = t
  local best = timing.bestSector[n]
  local delta = best and (t - best) or nil
  if not best or t < best then timing.bestSector[n] = t end
  guihooks.trigger('RaceManagerSector', {
    sector = n, count = count, time = t,
    delta = delta, best = not best or t <= timing.bestSector[n],
  })
end

-- Seconds until the next live-position report.
local progressLeft = 0

-- Countdown to the state request after joining a server. nil = none pending.
local joinRequestLeft = nil

-- Reset rules (Module 1). Past the allowance a reset is BLOCKED: the car goes
-- straight back to `snapshot`, the rolling last good position.
local snapshot = {
  pos   = nil,    -- vec3-ish { x, y, z } sampled while driving
  rot   = nil,    -- quaternion { x, y, z, w } for the same sample
  left  = 0,      -- seconds until the next sample is due
  EVERY = 0.25,   -- seconds between "last good position" samples
  -- Where the car crossed `wp` (lastGate): a height known to be on the track.
  crossed = { wp = nil, x = 0, y = 0, z = 0 },
  -- The way the car was last driven, { x, y, px, py } (unit heading, where):
  -- what an in-place reset turns it to face. See TUNE.RESET_TRAVEL_*.
  travel = nil,
  -- A turn waiting for the reset to settle: { left, window, turns }.
  face = nil,
  -- KEPT, OFF: practice resets turned to face the next gate (0.19.1). A reset
  -- outside a race is BeamNG's own; true brings the turn back for practice.
  PRACTICE_FACE = false,
}

-- What a LEGAL reset does while racing (mirrored from the server):
--   'inplace'    -- BeamNG's normal repair-where-you-stand (the default)
--   'checkpoint' -- the car is moved to the last checkpoint it crossed
local lastGate       = nil       -- last checkpoint the local car crossed (a wp table)
-- Was that crossing BACKWARDS? A gate driven both ways stores one heading, so
-- the direction is recorded per crossing for relocateToGate.
local lastGateBack   = false

-- Reset and teleport blocking: the two action groups, their filter state, the
-- echo window for our own teleports, and the blocked-attempt throttle.
local block = {}

-- Past the allowance the reset INPUTS are filtered off. The onVehicleResetted
-- restore still covers what the filter cannot see, such as v0.39's Pause menu
-- "repair and reset".
block.RESET_ACTIONS = {
  'reset_physics', 'reset_all_physics', 'recover_vehicle', 'recover_vehicle_alt',
  'recover_to_last_road', 'reload_vehicle', 'reload_all_vehicles',
  'loadHome', 'dropPlayerAtCamera',
}
block.resetInputs = false

-- THE TELEPORTS, blocked for the whole session: Home and drop-at-camera MOVE the
-- car and never report as a reset, so the reset hook cannot undo them. Per-frame
-- jump detection was withdrawn: without a reliable speed it dragged fast
-- leaders backwards. Binding Home to Recover Vehicle makes it a normal reset.
block.TELEPORT_ACTIONS = { 'loadHome', 'dropPlayerAtCamera' }
block.teleportInputs = false

-- BeamNG reports a teleport as a vehicle reset, including ours. Each of our
-- teleports is recorded (where and when); a reset from that spot inside the
-- window is our echo. Without this a blocked reset looped forever.
block.selfTeleport = { left = 0, x = 0, y = 0, z = 0 }
block.TELEPORT_WINDOW = 0.6      -- seconds an echo of our own teleport can arrive in
block.TELEPORT_RADIUS = 2.0      -- meters from where we put the car
-- A held key fires reset repeatedly: feedback is throttled, the block is not.
block.noticeLeft = 0
-- A live drag ladder with this driver in it: no resets. Assigned under the drag
-- module's require, which is below every reader.
block.dragLive = function () return false end
block.NOTICE_EVERY = 1.0   -- seconds between blocked-reset reports

-- ONE RECOVER PRESS IS ONE RESET. From v0.40 a held Recover resets in place at
-- 0.5 s and again on release, and both arrive as onVehicleResetted. A press runs
-- from the game's onStartRecovering to onStopRecovering plus a grace for the
-- release reset to land. nil, or { counted, left (nil while held), age }.
block.press = nil
block.PRESS_GRACE = 1.0    -- seconds after release that still belong to the press
block.PRESS_MAX   = 30     -- a press never outlives this, should the stop hook be lost


-- Qualifying, mirrored from the server. finalLap: the clock ran out and this
-- lap is the driver's last.
local finalLap       = false
-- Holder of the session's fastest lap, so they are congratulated once.
local lastBestLapPid  = nil
-- ...and the time they set, so beating your OWN fastest lap is announced too.
local lastBestLapTime = nil
local ghostQuali     = false
local qualiLapLimit  = 0         -- 0 = unlimited
local qualiTimeLimit = 0         -- seconds, 0 = unlimited
-- Does this session open with an untimed out lap? Server's call, mirrored for
-- the driver's readout.
local qualiOutLap    = false
-- Out of the field (spectating, another heat, joined mid-session): flagged by
-- the server, and our own car is ghosted so it cannot affect the race. Cleared
-- when the next grid forms.
local isBystander    = false

-- Forced spectator source ('race' | 'derby'), so neither can release the
-- other's spectators.
local spectatorReason = nil

local function inMultiplayer()
  return MPGameNetwork ~= nil and TriggerServerEvent ~= nil
end

-- The attached vehicle, via getPlayerVehicle(0) where it exists: be:* accessors
-- cross into C++ every call. Decided once.
local vehicleAccessor = nil    -- nil = undecided, 'ge' | 'engine'
local function playerVehicle()
  if vehicleAccessor == nil then
    if type(getPlayerVehicle) == 'function' and pcall(getPlayerVehicle, 0) then
      vehicleAccessor = 'ge'
    else
      vehicleAccessor = 'engine'
    end
  end
  if vehicleAccessor == 'ge' then return getPlayerVehicle(0) end
  if be then return be:getPlayerVehicle(0) end
  return nil
end

-- ---------------------------------------------------------------------------
-- "Our" vehicle, in a world full of other people's
-- ---------------------------------------------------------------------------
-- playerVehicle() is the ATTACHED vehicle, which is not "ours": when our car is
-- deleted BeamNG attaches the camera to the nearest car, a rival's. Anything
-- that removes, respawns, places or points a camera at our car goes through
-- ownVehicle(). nil here means no ownership API (singleplayer): all ours.
local function ownershipFn()
  if MPVehicleGE and type(MPVehicleGE.isOwn) == 'function' then return MPVehicleGE.isOwn end
  return nil
end

local function isOwnVehicle(vehId)
  if vehId == nil then return false end
  local isOwn = ownershipFn()
  if not isOwn then return true end   -- singleplayer: it is all ours
  local ok, own = pcall(isOwn, vehId)
  return ok and own == true
end

-- THE CLOSURE IS NOT WASTE: pcall(veh.getID, veh) indexes the userdata OUTSIDE
-- the protection, so a deleted vehicle whose __index raises throws instead of
-- returning nil. Verified.
local function vehicleId(veh)
  if not veh then return nil end
  local ok, id = pcall(function () return veh:getID() end)
  if ok then return id end
  return nil
end

-- IS THIS THING TOWED RATHER THAN RACED? info.json Type Trailer or Prop. A
-- driver can own a car and a trailer and sit in either; a trailer must never
-- be gridded, timed or declared to the Garage List (which deleted it and took
-- every watcher's camera with it). Cached per model. UNKNOWN IS NOT A TRAILER.
local towed = { cache = {} }

function towed.is(veh)
  if not veh then return false end
  local model = nil
  pcall(function () model = tostring(veh:getJBeamFilename()) end)
  if not model or model == '' then return false end
  local known = towed.cache[model]
  if known ~= nil then return known end
  local kind = nil
  pcall(function ()
    if not (core_vehicles and core_vehicles.getModel) then return end
    local info = core_vehicles.getModel(model)
    kind = info and info.model and info.model.Type or nil
  end)
  local is = (kind == 'Trailer' or kind == 'Prop')
  towed.cache[model] = is
  return is
end

-- A driver on foot. The game files its walker as a Prop, so towed.is says yes.
function towed.walker(veh)
  local ok, model = pcall(function () return tostring(veh:getJBeamFilename()) end)
  return ok and model == 'unicycle'
end

-- `id`: the car this driver last sat in. A search over owned vehicles answers
-- with whichever is listed first (the trailer, sometimes). Written only from
-- the attached vehicle; re-verified on every use, since vehicle ids are reused.
-- `noneUntil`: the blind scan found no car of ours, so it is not repeated
-- before then (a spectator with no car ran it every frame, over every car).
local ownCar = { id = nil, noneUntil = -1 }

-- Our own RACE CAR, or nil. A driver can own a car and a trailer: the attached
-- vehicle when it is ours and not towed, else the last one that was. The blind
-- scan is a last resort (it can return a trailer) and never seeds the cache.
-- sampledVehicle calls this every frame, so the remembered id keeps a driver
-- tabbed onto a rival from building a vehicle list per frame.
local function ownVehicle()
  local veh = playerVehicle()
  if not ownershipFn() then return veh end
  if veh then
    local id = vehicleId(veh)
    -- Ours and not a trailer: tabbing into your own trailer is a camera move.
    if id ~= nil and isOwnVehicle(id) and not towed.is(veh) then
      ownCar.id = id
      return veh
    end
  end
  -- Re-verified, not trusted: see the note on ownCar.
  if ownCar.id ~= nil then
    local got, found = pcall(getObjectByID, ownCar.id)
    if got and found and isOwnVehicle(ownCar.id) then return found end
    ownCar.id = nil
  end
  -- Cleared by any spawn or switch (M.onVehicleSpawned).
  if localTime < ownCar.noneUntil then return nil end
  if type(getAllVehicles) == 'function' then
    local ok, list = pcall(getAllVehicles)
    if ok and type(list) == 'table' then
      for _, v in ipairs(list) do
        if v and isOwnVehicle(vehicleId(v)) and not towed.is(v) then return v end
      end
    end
  end
  ownCar.noneUntil = localTime + 0.25
  return nil
end

-- Per-frame sample of OUR car and its position, taken lazily (localTime is the
-- frame stamp), so getPosition crosses into C++ once a frame. Our car, not the
-- camera's: sampling the watched car credited spectators with a rival's laps.
local sample = { at = -1, veh = nil, pos = nil }

local function sampledVehicle()
  if sample.at == localTime then return sample.veh, sample.pos end
  sample.at  = localTime
  sample.veh = ownVehicle()
  sample.pos = sample.veh and sample.veh:getPosition() or nil
  return sample.veh, sample.pos
end

-- This client's BeamMP session id, so a broadcast that carries every driver can
-- be narrowed down to our own row. nil offline.
local function localServerId()
  if MPConfig and MPConfig.getPlayerServerID then
    local ok, id = pcall(MPConfig.getPlayerServerID)
    if ok then return tonumber(id) end
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- Nudge mode: move and turn placed gates with the mouse, from free cam
-- ---------------------------------------------------------------------------
-- Move and turn placed gates with the mouse from free cam, for fixing a driven
-- gate afterwards. A MODE, because in free cam the mouse is the camera: a stray
-- click while flying around must never move a gate.
local nudge = {
  on       = false,   -- mode active: cursor released, picking live
  sel      = nil,     -- index into the ACTIVE editor list, not always `route`
  -- The list `sel` indexes, remembered for the drawing.
  list     = nil,
  dragging = false,
  -- Where the cursor ray landed at the grab (nil: nothing grabbed). A drag moves
  -- the gate BY the cursor's travel, never TO the ray hit, which passes through
  -- the gate to the ground behind it.
  grabX    = nil,
  grabY    = nil,
  -- Frames in which a click is assumed to come from the PANEL: ImGui cannot see
  -- the CEF overlay, so every M.nudge* call sets this.
  uiGrace  = 0,
  -- Engine bits, resolved once (false when absent: the mode is unavailable).
  im       = nil,
  cv       = nil,
  ready    = nil,
  -- Was the cursor free before this mode took it? true / false / nil = unknown.
  wasFree  = nil,
}

-- Pick radius in meters, measured to a gate's CENTER so overlapping wide gates
-- pick the right one.
nudge.PICK_RADIUS  = 8
nudge.TURN_PER_STEP = math.rad(5)   -- one scroll notch

-- Placement uses our own car, not whichever car the camera is watching.
local function vehiclePlacement()
  local veh = ownVehicle()
  if not veh then return nil end
  local pos = veh:getPosition()
  local dir = veh:getDirectionVector()
  local len = math.sqrt(dir.x * dir.x + dir.y * dir.y)
  local hx, hy = 0, 1
  if len > 1e-4 then hx, hy = dir.x / len, dir.y / len end
  return { x = pos.x, y = pos.y, z = pos.z, hx = hx, hy = hy }
end

local function clampWidth(w)
  w = tonumber(w) or TUNE.DEFAULT_WIDTH
  if w < TUNE.MIN_WIDTH then w = TUNE.MIN_WIDTH elseif w > TUNE.MAX_WIDTH then w = TUNE.MAX_WIDTH end
  return w
end

local function clampHeight(h)
  h = tonumber(h) or TUNE.DEFAULT_HEIGHT
  if h < TUNE.MIN_HEIGHT then h = TUNE.MIN_HEIGHT elseif h > TUNE.MAX_HEIGHT then h = TUNE.MAX_HEIGHT end
  return h
end

local function clampDepth(d)
  d = tonumber(d) or TUNE.DEFAULT_DEPTH
  if d < TUNE.MIN_DEPTH then d = TUNE.MIN_DEPTH elseif d > TUNE.MAX_DEPTH then d = TUNE.MAX_DEPTH end
  return d
end

-- Width across, height ABOVE the placement point, depth BELOW it. A legacy gate
-- with a height and no depth meant the full span, centered: split in half.
local function gateDims(wp)
  local w = clampWidth(wp.width or track.checkpointWidth)
  if wp.depth == nil and wp.height ~= nil then
    local half = wp.height * 0.5
    return w, clampHeight(half), clampDepth(half)
  end
  return w, clampHeight(wp.height or track.checkpointHeight),
         clampDepth(wp.depth or track.checkpointDepth)
end

-- ---------------------------------------------------------------------------
-- UI push helpers
-- ---------------------------------------------------------------------------
-- Last start-position count reported, with the out-lap answer folded in, so
-- it is sent only on a change.
local lastReportedStarts = nil
-- Report the grid's count and positions; the server polices the hold by
-- distance itself.
local function reportStartCount()
  if not inMultiplayer() then return end
  local n = #track.startPositions
  -- The First checkpoint picker flips gridOffLine without moving a slot.
  local key = n * 2 + (branch.gridIsOff() and 1 or 0)
  if key == lastReportedStarts then return end
  lastReportedStarts = key
  local positions = {}
  for i, sp in ipairs(track.startPositions) do
    positions[i] = { x = sp.x, y = sp.y, z = sp.z, hx = sp.hx, hy = sp.hy }
  end
  -- Branch gates are not reported: they clear the same checkpoint as the main one.
  TriggerServerEvent('RM_StartPositionCount', jsonEncode({
    count = n, positions = positions,
    gridOffLine = branch.gridIsOff(),
    -- The server refuses a joker rule on a track with no joker route.
    jokerGates  = #track.jokerRoute,
  }))
end

-- Which RACING lap this driver is on: behind the pace car the formation lap is
-- localLap 1. One function, so the joker is enforced and drawn on one rule.
local function racingLap()
  return (session.localLap or 0) - (session.paceLap and 1 or 0)
end

-- Is the joker still shut for this driver? True on the pace lap, and on racing
-- lap 1 unless jokerLap1. The rule the crossing test enforces.
local function jokerClosed()
  return racingLap() <= (session.jokerLap1 and 0 or 1)
end

-- The lap number that ends this driver's race, or nil (a timed race before the
-- leader has been past). Flags are per-driver, so this client decides them.
-- lastLapNum wins whenever it is set.
local function effectiveLapTarget()
  if track.pointToPoint then return 1 end
  if session.lastLapNum then return session.lastLapNum end
  -- A timed race has no lap target at all until the leader has been past.
  -- Endurance keeps one: it is the other half of "whichever comes first".
  if session.raceMode == 'timed' then return nil end
  -- A heat may run its own distance (the server's raceDistance rule).
  local laps = session.totalLaps
  if session.heatCount > 0 and session.heatCurrent > 0 and session.heatLaps > 0 then
    laps = session.heatLaps
  end
  -- Laps added mid-race (a caution in the last laps, race control).
  laps = laps + (session.extraLaps or 0)
  if laps <= 0 then return nil end
  -- The pace lap is an unscored crossing on top of the distance, as the
  -- server's sessionLapTarget adds it.
  return laps + (session.paceLap and 1 or 0)
end

-- This driver's flag right now. Yellow is the server's; white is per-driver,
-- so it is decided here. A sprint stage never shows white.
local function driverFlag()
  -- CHECKERED outranks everything until the session ends: a finished driver's
  -- race does not resume under a caution or a red. Not for a derby.
  if session.spectatorLock and session.spectatorLock ~= 'derby' then return 'checkered' end
  -- RED: held on the grid, let go for a free start, or called by an admin. A
  -- condition, not a phase.
  if session.raceFlag == 'red' or session.phase == 'grid' or session.gridFrozen
     or hold.jump then return 'red' end
  if session.raceFlag == 'yellow' then return 'yellow' end
  -- BLACK: this driver's own, over the last lap and the blue flag.
  if session.black and session.phase == 'racing' then return 'black' end
  local target = effectiveLapTarget()
  if session.phase == 'racing' and not track.pointToPoint and target
     and session.localLap >= target then
    return 'white'
  end
  -- BLUE: under white (your race ending outranks moving over) and under yellow
  -- (nobody lets anybody by under a caution).
  if session.beingLapped then return 'blue' end
  return 'green'
end

-- Fingerprint of everything an admin can author, so a drifted editor buffer
-- can be told from one exactly as it arrived. Centimeter resolution: raw floats
-- would drift on physics noise and refuse every layout.
function edit.fingerprint()
  local n = 0
  local function fold(list)
    n = (n * 31 + #list) % 2147483647
    for i = 1, #list do
      local w = list[i]
      n = (n * 31
        + math.floor((w.x or 0) * 100)
        + math.floor((w.y or 0) * 100)
        + math.floor((w.z or 0) * 100)) % 2147483647
    end
  end
  fold(track.route)
  fold(track.jokerRoute)
  fold(track.pitRoute)
  fold(track.startPositions)
  fold(branch.list)
  fold(props.list)
  n = (n * 31 + (track.firstCheckpoint or 1)) % 2147483647
  n = (n * 31 + (track.pitFirstCheckpoint or 1)) % 2147483647
  n = (n * 31 + #track.sectors) % 2147483647
  for i = 1, #track.sectors do
    local sec = track.sectors[i]
    n = (n * 31 + (sec.from or 0) * 1000 + (sec.to or 0)) % 2147483647
  end
  return n
end

-- RUNNING A RACE OR CONFIGURING ONE. 'grid' counts: the field is on its slots.
-- The derby is not consulted: `derby` is required far below and would resolve
-- as a nil global here.
function edit.running()
  return session.phase == 'grid' or session.phase == 'countdown'
      or session.phase == 'racing' or session.phase == 'qualifying'
end

-- The capability the editor is gated on. MODE, not identity: the server checks
-- admin on save, load and delete; checking here would break offline building.
function edit.canConfigure()
  return not edit.running()
end

-- Is the editor holding work an incoming layout would destroy? Open, drifted
-- from the server's copy, and no session running (a race layout wins).
function edit.holdsBuffer()
  if not edit.open then return false end
  if edit.stamp == nil then return false end
  if edit.running() then return false end
  return edit.fingerprint() ~= edit.stamp
end

local function pushRouteState()
  reportStartCount()
  guihooks.trigger('RaceManagerRoute', {
    clientBuild  = RM_BUILD,
    waypoints    = track.route,
    nextWp       = session.armedWp,
    width        = track.checkpointWidth,
    height       = track.checkpointHeight,
    depth        = track.checkpointDepth,
    visualize    = edit.visualize,
    -- Free practice. lapsLeft is computed here: the target may be 0 (unlimited).
    practice       = practice.on,
    practiceLayout = practice.layout,
    practiceLaps   = practice.lapTarget,
    practiceDone   = practice.lapsDone,
    practiceLeft   = (practice.on and not practice.auto and practice.lapTarget > 0)
                     and math.max(0, practice.lapTarget - practice.lapsDone) or nil,
    practiceAuto     = practice.on and practice.auto,
    practiceOutLap   = practice.on and practice.outLap,
    practiceRun      = practice.run,
    practiceGhost    = practice.ghost,
    practiceComplete = practice.complete,
    -- The server loaded this track while we are on our own: Load it or Keep mine.
    serverTrackOffer = track.offer,
    practiceDrag     = practice.drag and (practice.on or practice.complete),
    -- Starting grid
    startPositions = track.startPositions,
    pointToPoint   = track.pointToPoint,
    dragStrip      = track.dragStrip,
    gridSlot       = session.gridSlot,
    gridFrozen     = session.gridFrozen,
    -- Admin session, so a freshly mounted app knows it is still logged in...
    isAdmin      = session.isAdmin,
    -- ...and at which tier (the app is rebuilt on every pause menu).
    role         = session.role,
    -- Pit lane and joker route
    pitRoute     = track.pitRoute,
    pitEntry     = track.pitEntry,
    pitExit      = track.pitExit,
    pitActive    = pit.active,
    pitLeft      = pit.left,
    pitPlan      = pit.effective and pit.effective(pit.plan) or pit.plan,
    jokerRoute   = track.jokerRoute,
    jokerNext    = session.jokerArmed,
    jokerTaken   = session.jokerTaken,
    jokerLap     = session.jokerLapUsed,
    jokerEnabled = session.jokerEnabled,
    -- Also here so the panel has it offline and the instant it is switched.
    paceLap      = session.paceLap,
    pacing       = session.pacing,
    editorTarget = edit.target,
    -- Which flag is out FOR THIS DRIVER: white depends on their own lap.
    driverFlag   = driverFlag(),
    nudgeOn      = nudge.on,
    nudgeSel     = nudge.sel,
    -- Direction markers: signage, armed by nothing.
    markers      = marker.list,
    markerKind   = marker.kind,
    markerKinds  = marker.KINDS,
    markerLabels = marker.LABEL,
    -- Props: static scenery.
    props        = props.list,
    propKind     = props.kind,
    propKinds    = props.IDS,
    propLabels   = props.LABEL,
    -- Branch gates (the other ways through a checkpoint)
    branches     = branch.list,
    branchSlot   = branch.editSlot,
    gridOffLine  = branch.gridIsOff(),
    firstCheckpoint = branch.firstGate(),
    pitFirstCheckpoint = branch.pitFirstGate(),
    -- The stall pair the pit start's first checkpoint runs between, or nil:
    -- the Stalls tab's warning. A few segment tests, and only on a push.
    pitStartSplit = branch.pitStartSplit(),
    sectors      = track.sectors,
    maxSectors   = TUNE.MAX_SECTORS,
    -- A generated grid the spacing sliders may move; hand-placed is left alone.
    gridGenerated = branch.gridTool.generated,
    gridSpacing   = branch.gridTool.spacing,
    gridStagger   = branch.gridTool.stagger,
    gridWidth     = branch.gridTool.width,
    gridPicked    = branch.pickedIndices(),
    -- Reset ruleset (Module 1)
    maxResets    = session.maxResets,
    resetsUsed   = session.resetsUsed,
    resetMode    = session.resetMode,
    resetRefuel  = session.resetRefuel,
    -- Car taken away (finished or penalised), kept apart from "sitting this one
    -- out" so one route push cannot overwrite the other.
    carTaken     = session.spectatorLock ~= nil,
  })
end

-- BeamNG's own Messages HUD, on screen for everybody: a driver with the app
-- minimised and chat closed must still see "RED FLAG". The category is PER KIND,
-- so a repeat replaces its own message and a pit call never wipes a red flag.
-- Icons per kind; anything unlisted shows the flag.
local HUD_ICON = {
  vehicle = 'directions_car', spectate = 'visibility', resetsout = 'block',
  pit = 'build', finish = 'emoji_events', grid = 'grid_on',
  session = 'timer', joker = 'alt_route', derby = 'warning', stage = 'traffic',
  penalty = 'gavel', lift = 'gavel',
}

-- Ten seconds: read at racing speed, out of the corner of an eye.
local HUD_TTL = 10
local function hudMessage(kind, text, ttl)
  kind = tostring(kind or 'info')
  local category = 'raceManager_' .. kind
  local icon = HUD_ICON[kind] or 'flag'
  if type(ui_message) == 'function' then
    if pcall(ui_message, text, ttl or HUD_TTL, category, icon) then return end
  end
  pcall(guihooks.trigger, 'Message', {
    ttl = ttl or HUD_TTL, msg = text, category = category, icon = icon,
  })
end


-- Which notices also go to the HUD: only what a driver must ACT on. Commentary
-- (reset tallies, fastest lap, ghost, server, alias) stays in the app.
local HUD_NOTICE = {
  flag = true, session = true, spectate = true, resetsout = true,
  vehicle = true, joker = true, finish = true, grid = true,
  pit = true, derby = true,
  -- Checkpoint skips: a warning, a penalty, a lift to serve or served.
  penalty = true,
}

local function pushNotice(kind, msg, extra)
  local payload = { kind = kind, msg = msg }
  if type(extra) == 'table' then
    payload.sub    = extra.sub
    payload.color = extra.color
    -- A statement, never the flash, whatever its kind (GET READY).
    payload.still = extra.still == true or nil
  end
  guihooks.trigger('RaceManagerNotice', payload)
  -- One funnel: the HUD copy is decided here by kind, not at each call site.
  if HUD_NOTICE[kind] then
    hudMessage(kind, payload.sub and (msg .. ': ' .. payload.sub) or msg)
  end
end

-- Latches that turn a standing flag STATE into a one-time flash.
local flags = {
  -- Lap each approach flag was shown for; the approach is sampled every frame.
  whiteLap     = nil,
  checkeredLap = nil,
  -- The approach flash happened, so taking the flag says the placing instead.
  checkeredSeen = false,
  -- Shown this session, by whichever path got there first.
  checkered = false,
  -- localTime the BLUE FLAG notice and the backmarker heads-up were last told.
  blueAt    = -math.huge,
  lappingAt = -math.huge,
}

-- Every current broadcast carries this stamp. An unstamped one comes from an
-- outdated server plugin copy installed alongside (two copies alternating made
-- the UI flicker), so it is dropped and reported once.
local RM_PROTOCOL = 2
local staleServerWarned = false
local function fromCurrentServer(data)
  if type(data) == 'table' and data.rmProtocol == RM_PROTOCOL then return true end
  if not staleServerWarned then
    staleServerWarned = true
    pushNotice('server', 'Ignoring broadcasts from an outdated PhoenixRM server plugin: '
      .. 'remove old copies from the server\'s Resources/Server folder')
    log('W', 'raceManager', 'Dropped a state broadcast without the current protocol stamp: '
      .. 'an outdated copy of the server plugin appears to be installed alongside this one')
  end
  return false
end

-- ---------------------------------------------------------------------------
-- Gate geometry
-- ---------------------------------------------------------------------------
-- Flat rectangle crossing test. A gate is an upright rectangle at (x, y, z),
-- perpendicular to its heading f = (hx, hy); lateral r = (hy, -hx). The car's
-- frame-to-frame SEGMENT is tested against it, so it never tunnels. Dimensions
-- are passed in for tests/gate_test.lua.
-- EITHER DIRECTION COUNTS unless the gate is `oneWay` (hairpins, figure-8
-- crossovers): a gate is armed once, which is what stops a double score.
-- Returns (crossed, backwards): a shared gate cannot tell the car's direction.
local function rectCrossesGate(wp, prev, cur, w, h, d)
  local fx, fy = wp.hx, wp.hy

  -- Signed distance to the gate plane before and after this frame's movement.
  local dPrev = (prev.x - wp.x) * fx + (prev.y - wp.y) * fy
  local dCur  = (cur.x  - wp.x) * fx + (cur.y  - wp.y) * fy
  local forward  = (dPrev < 0 and dCur >= 0)
  local backward = (not wp.oneWay) and (dPrev > 0 and dCur <= 0)
  if not (forward or backward) then return false end

  local t  = dPrev / (dPrev - dCur)
  local ix = prev.x + (cur.x - prev.x) * t
  local iy = prev.y + (cur.y - prev.y) * t
  local iz = prev.z + (cur.z - prev.z) * t
  local lateral = (ix - wp.x) * fy - (iy - wp.y) * fx
  if math.abs(lateral) > w * 0.5 then return false end
  -- `h` above the placement point, `d` below it.
  local dz = iz - wp.z
  if dz > h or dz < -d then return false end
  return true, backward
end

-- Live wrapper: the gate's own dimensions, then the crossing test.
local function segmentCrossesGate(wp, prev, cur)
  local w, h, d = gateDims(wp)
  return rectCrossesGate(wp, prev, cur, w, h, d)
end

-- ---------------------------------------------------------------------------
-- Lap logic
-- ---------------------------------------------------------------------------
-- A session is running: lights out, laps count. Qualifying and racing detect
-- laps identically; the SERVER declines to score qualifying's out lap.
local function sessionRunning()
  return session.phase == 'racing' or session.phase == 'qualifying'
end

-- ---------------------------------------------------------------------------
-- STICKY HUD STATE
-- ---------------------------------------------------------------------------
-- CONDITIONS (forming up, neutralised, green coming) held on the HUD by
-- re-asserting a message in one category. Expires after two LAPS, the unit the
-- condition is measured in, so it never becomes furniture; the seconds cap
-- covers a driver who completes no laps.
local sticky = {
  key = nil, lap = 0, left = 0, due = 0,
  LAPS    = 2,
  MAX_SEC = 180,
  REFRESH = 2.0,
}

-- The cars we must let by, or nil: passed under the caution and still ahead.
-- Not while we are dropping to the tail or in the pits: the server has our
-- place in hand there. The Lights app and the panel's band read it too.
function session.letBy()
  if not (session.caution and session.ucPassed) then return nil end
  if session.raceFlag == 'red' or session.spectatorLock or session.lapsOwed
      or session.resetTail or session.pitRejoin or not sessionRunning() then return nil end
  return session.ucPassed
end

-- What the HUD should hold now, or nil: the one a driver must act on first.
local function stickyMessage()
  if not sessionRunning() or session.spectatorLock then return nil end
  -- A RED OUTRANKS ALL OF THEM. Laid over a caution or a restart, the lines
  -- below would tell a stopped field to race back, hold station or get ready.
  if session.raceFlag == 'red' then
    return 'red', 'RED FLAG - stop where you are and wait.'
  end
  -- Over the caution speed: before any instruction about position. Built when
  -- redrawn.
  if session.slow.over then return 'slow', nil end
  if session.greenReady then
    return 'ready', 'GET READY: hold position until the green flag falls.'
  end
  if session.pacing then
    if session.slow.paceLeaderOnly() then
      local line = session.inPack and session.slow.paceLeadLine or session.slow.paceFreeLine
      if line then return 'pace', line end
    end
    return 'pace', session.slow.paceLine
      or 'PACE LAP - hold position. GET READY comes before the green.'
  end
  -- A pass under yellow to undo: more urgent than holding station, and the
  -- server keeps it on our row until the place is back.
  local letBy = session.letBy()
  if letBy then
    return 'ucpass', 'LET ' .. letBy:upper() .. ' PASS: you passed them under caution, and it does not count.'
  end
  if session.restartPending then
    return 'restart', 'RESTART THIS LAP - hold position. GET READY comes before the green.'
  end
  -- Official is not locked: a car still on its way back is racing.
  if session.slow.racingBack() then
    return 'caution', 'CAUTION - race back to the line. Positions lock as you complete this lap.'
  end
  -- LAPS BACK, OUT OF POSITION: awarded, and not at the tail yet. Not credited
  -- until we are, and not at all if the green falls first. The server keeps
  -- the car to drop behind on our row until we are behind it.
  if session.caution and session.lapsOwed and session.tailBehind then
    return 'tail', 'OUT OF POSITION: drop back behind ' .. session.tailBehind
      .. '. You restart ' .. (session.myPos and ('P' .. session.myPos) or 'at the tail')
      .. '; your lap back counts once you are there, and not if the green falls first.'
  end
  -- RESET UNDER CAUTION: the tail of our own lap. Not there by the green, the
  -- reset penalty's seconds apply instead.
  if session.caution and session.resetTail and session.tailBehind then
    return 'tail', 'OUT OF POSITION: you reset, so drop back behind ' .. session.tailBehind
      .. '. You restart ' .. (session.myPos and ('P' .. session.myPos) or 'at the tail of your lap')
      .. '; not there by the green, the reset penalty applies.'
  end
  -- PITTED UNDER CAUTION, not back in the order yet.
  if session.caution and session.pitRejoin then
    return 'pitrejoin', 'PITTED UNDER CAUTION: you restart where you rejoin the field, '
      .. 'behind every car that goes by while you are in the pits.'
  end
  -- Behind the safety car, not caught up yet.
  if session.slow.catchingUp() then
    if session.cautionSpeed.only then
      return 'catchup', session.slow.freeLine
        or 'CAUTION - only the leader is held. Close up, no overtaking.'
    end
    return 'catchup', session.slow.catchLine
      or 'SAFETY CAR - catch up to the car ahead, no overtaking.'
  end
  if session.caution then
    return 'caution', session.slow.holdLine
      or 'CAUTION - hold position, no overtaking. Places are frozen.'
  end
  -- A LIFT-OFF owed for a skipped checkpoint, under everything above (it is
  -- only served under green anyway). It counts down, so stickyUpdate builds
  -- its text when it redraws it, not here every frame.
  if session.lift.active then return 'lift', nil end
  -- A BLACK FLAG, until it is served or withdrawn. Built when redrawn.
  if session.black then return 'black', nil end
  return nil
end

local function stickyUpdate(dt)
  local key, text = stickyMessage()
  if not key then
    sticky.key = nil
    return
  end
  if key ~= sticky.key then
    -- A new condition restarts the allowance: it is a different instruction.
    sticky.key, sticky.lap = key, session.localLap or 0
    sticky.left, sticky.due = sticky.MAX_SEC, 0
  end
  sticky.left = sticky.left - dt
  sticky.due  = sticky.due - dt
  local lapsShown = (session.localLap or 0) - sticky.lap
  -- A lift never expires: it lasts until it is served or turned into time.
  -- It counts down, in a category of its own so no flag flash is overdrawn.
  if key == 'lift' then
    if sticky.due > 0 then return end
    sticky.due = TUNE.LIFT_HUD_EVERY
    hudMessage('lift', session.lift.hudText(), TUNE.LIFT_HUD_EVERY + 0.75)
    return
  end
  -- Nor does a black flag: it lasts until it is served, withdrawn or a DQ.
  if key == 'black' then
    if sticky.due > 0 then return end
    sticky.due = sticky.REFRESH
    hudMessage('black', session.blackLine(), sticky.REFRESH + 2)
    return
  end
  -- Nor does SLOW DOWN: it lasts while the car is over. In the flag's category,
  -- so it replaces the caution line rather than stacking on it.
  if key == 'slow' then
    if sticky.due > 0 then return end
    sticky.due = sticky.REFRESH
    hudMessage('flag', session.slow.line(), sticky.REFRESH + 2)
    return
  end
  -- Nor does a place to give back: it lasts until the car is by. A new name on
  -- the list is said at once.
  if key == 'ucpass' then
    if sticky.text ~= text then sticky.text, sticky.due = text, 0 end
  elseif sticky.left <= 0 or lapsShown > sticky.LAPS then
    return
  end
  if sticky.due > 0 then return end
  sticky.due = sticky.REFRESH
  -- Outlives the refresh, so it never blinks out on a late frame.
  hudMessage('flag', text, sticky.REFRESH + 2)
end

local function resetLapTracking()
  session.timingActive = false
  -- A put-in still driving to the line goes with the session.
  session.join.out, session.join.latch = false, false
  session.lapStart     = localTime
  session.localLap     = 1
  timingReset()
  session.prevPos      = nil
  -- The pit lane is read afresh: a field gridded in the stalls starts in it.
  pit.laneForget()
  -- The flag latches go with the session.
  flags.whiteLap      = nil
  flags.checkeredLap  = nil
  flags.checkeredSeen = false
  flags.checkered     = false
  -- Joker credit and the reset allowance are per session.
  session.jokerArmed   = 1
  session.jokerTaken   = false
  session.jokerLapUsed = nil
  -- Not jokerDue: it is the server's, off our row, and GO's broadcast that
  -- carries a jump ruling is the one that starts the session.
  session.jokerRuns    = 0
  session.resetsUsed   = 0
  -- Checkpoint skips: a clean lap, no gate cleared yet, no lift being served.
  session.lapCut       = false
  session.gateCleared  = false
  session.lift.active  = false
  session.lift.sent, session.lift.sentAge = 0, 0
  lastGate     = nil
  lastGateBack = false
  block.noticeLeft = 0   -- a fresh session may report its first blocked attempt at once
  -- Report a distance on the next frame.
  progressLeft = 0
  -- Live from GO: the first target is checkpoint 1, qualifying included, or
  -- the layout's first checkpoint when the session opens on an out lap. That
  -- lap ends at the line like any other, so starting it part way round only
  -- skips gates behind the grid. qualiOutLap arrives before the phase edge.
  -- Outside a session the S/F line is armed, for sensible gate colors.
  -- A field started in the pit stalls arms the pit start's own first gate.
  local first = (qualiOutLap and not track.pointToPoint)
    and (session.gridFromPits and branch.pitFirstGate() or branch.firstGate()) or 1
  if sessionRunning() then
    session.armedWp = first
    session.timingActive = true
  elseif session.phase == 'grid' or session.phase == 'countdown' then
    -- On the grid the gate ahead is the one GO will arm.
    -- Presentation only: checkGates does not run outside a session.
    session.armedWp = first
  else
    session.armedWp = math.max(#track.route, 1)
  end
  pushRouteState()
end

-- Purge every route table and reset lap tracking. Gates are redrawn from the
-- tables every frame, so emptying them removes them from the world.
local function clearTrackState(reason)
  -- Auto practice times the track on screen: it goes with the track.
  if practice.auto then practice.stop('auto') end
  track.appliedRaw   = nil
  track.name         = nil
  -- The driver's own pick goes with it, and any offer of the server's track.
  track.own, track.offer, track.declined = nil, nil, nil
  track.route        = {}
  track.jokerRoute   = {}
  -- The pit lane too, or it rides into the next track and the next save.
  track.pitRoute     = {}
  track.pitEntry     = {}
  track.pitExit      = {}
  track.startPositions = {}
  session.gridSlot     = nil
  session.gridFromPits = false
  session.armedWp      = 1
  session.jokerArmed   = 1
  session.jokerTaken   = false
  session.jokerLapUsed = nil
  session.jokerRuns    = 0
  session.timingActive = false
  session.localLap     = 1
  session.lapStart     = localTime
  timingReset()
  session.prevPos      = nil
  progressLeft = 0
  lastGate     = nil
  lastGateBack = false
  -- Markers too: a stale sign is worse than none.
  marker.list   = {}
  -- And props: the frame loop takes them out of the world.
  props.list    = {}
  -- Branch gates too, or they arm gates from a track no longer loaded.
  branch.list   = {}
  branch.bySlot = {}
  branch.gridOffLine = false
  branch.editSlot    = 1
  track.firstCheckpoint = 1
  track.pitFirstCheckpoint = 1
  -- Sectors name checkpoints by number: they go with the route.
  track.sectors = {}
  -- The map and a lap being recorded for it. Defined below (the module block).
  if M.trackMapClear then M.trackMapClear() end
  pushRouteState()
  log('I', 'raceManager', 'Track state cleared (' .. tostring(reason or 'local') .. ')')
end

-- Console entry point: purge locally and ask the server to purge everyone.
function M.clearTrackState()
  clearTrackState('ui request')
  if inMultiplayer() then TriggerServerEvent('RM_ClearTrackState', '') end
end

-- Unload the track and the derby arena. On a server the SERVER makes it stick
-- (and refuses during a session or derby); the local purge is for offline.
function M.clearEverything()
  clearTrackState('clear everything')
  if inMultiplayer() then
    TriggerServerEvent('RM_ClearEverything', '')
  else
    -- pushNotice, not editorMsg: editorMsg is declared far below and would be a
    -- nil global here.
    pushNotice('session', 'Cleared: nothing is loaded')
  end
end

-- Is this driver on the given-away out lap? Worked out locally: the server's
-- row lags up to a third of a second, which would say NOT TIMED after the line.
-- qualiOutLap is the server's rule for races too (grid off the line); the
-- name stayed. A finished driver is never on an out lap. In practice, only
-- auto practice has one: the drive to the line.
local function onOutLap()
  if practice.on then return practice.outLap end
  -- Put in mid-session: the drive to the line is nobody's lap.
  if session.join.out then return true end
  return qualiOutLap and sessionRunning() and session.localLap <= 1 and not session.spectatorLock
end

local function onLapCompleted()
  local lapTime = localTime - session.lapStart
  if session.timingActive and lapTime < TUNE.LAP_DEBOUNCE then return end  -- double-fire guard

  -- Hand the time to the driver's HUD to hold on screen. Display only.
  local function announceLap(n)
    -- Delta to the PREVIOUS lap ("am I still improving"); sectors compare to
    -- best. nil on the first timed lap rather than a false 0.000.
    local delta = timing.prevLap and (lapTime - timing.prevLap) or nil
    timing.prevLap = lapTime
    guihooks.trigger('RaceManagerLapDone', { lapTime = lapTime, lap = n, delta = delta,
      -- A checkpoint was skipped: shown, but it counts for nothing.
      cut = session.lapCut or nil })
  end

  -- ONE report for every lap, out lap included: the server decides what it
  -- scores, and needs the crossing either way.
  -- A PRACTICE LAP IS ANNOUNCED AND NEVER REPORTED. Its only out lap is auto
  -- practice's drive to the line.
  if practice.on then
    session.lapStart = localTime
    timing.sectors = {}
    -- Auto practice's first line crossing starts the clock and is no lap.
    if practice.outLap then
      practice.outLap = false
      guihooks.trigger('RaceManagerLapDone', { outLap = true, lap = 1 })
      return
    end
    practice.lapsDone = practice.lapsDone + 1
    announceLap(practice.lapsDone)
    log('I', 'raceManager', string.format('Practice lap %d: %.3fs',
      practice.lapsDone, lapTime))
    -- To the layout's practice board: only the server's copy, unedited (an
    -- editor or library track has stamp -1 or drifts), and only on race
    -- control's tire rules.
    if not track.pointToPoint and type(track.name) == 'string' and practice.layout == track.name
        and edit.stamp and edit.stamp ~= -1 and edit.fingerprint() == edit.stamp
        and not (pit.wear and pit.wear.offRules()) then
      M.recordsPracticeLap(track.name, lapTime)
    end
    -- Reaching the target ends the run; the panel keeps the laps up. Auto
    -- practice has none: it was never asked for.
    if not practice.auto and practice.lapTarget > 0 and practice.lapsDone >= practice.lapTarget then
      practice.stop('complete')
    end
    return
  end
  if not sessionRunning() then return end
  local outLap = onOutLap()
  -- Put in mid-session, at the line: solid from here, so ghosted until clear
  -- of the field as after a reset. Before RM_Lap, which takes the ghost the
  -- server gave the drive to the line off everyone else's copy of our car.
  if session.join.out and ghost.rules.onReset then ghost.arm() end
  if inMultiplayer() then
    -- `cut`: a checkpoint was skipped on it, so its time sets nothing. Left out
    -- (nil) on a clean lap, which is every lap with the rule off.
    TriggerServerEvent('RM_Lap', jsonEncode({ lapTime = lapTime, cut = session.lapCut or nil }))
  end
  -- The crossing starts the lap we are on: nothing completed, no lap counted.
  if session.join.out then
    session.join.out, session.join.latch = false, true
    session.lapStart = localTime
    session.lapCut = false
    timing.sectors = {}
    guihooks.trigger('RaceManagerLapDone', { outLap = true, lap = session.localLap })
    pushNotice('session', session.phase == 'qualifying' and 'YOU ARE ON A TIMED LAP'
      or session.pacing and 'YOU ARE ON THE PACE LAP'
      or ('RACING: LAP ' .. session.join.boardLap()), { color = 'green' })
    log('I', 'raceManager', 'Put in: took the line, lap ' .. session.join.boardLap())
    return
  end
  if outLap then
    -- No time for an untimed lap; say that timing has started instead.
    guihooks.trigger('RaceManagerLapDone', { outLap = true, lap = session.localLap })
    -- Qualifying only: in a race the first lap is scored anyway.
    if session.phase == 'qualifying' then
      pushNotice('session', 'OUT LAP COMPLETE: you are on a TIMED lap now')
    end
    log('I', 'raceManager', string.format('Out lap done: %.3fs (not timed)', lapTime))
  else
    announceLap(session.join.boardLap())
    log('I', 'raceManager', string.format('Lap %d done: %.3fs (%s)',
      session.join.boardLap(), lapTime, session.phase))
  end
  session.localLap = session.localLap + 1
  session.lapStart = localTime
  -- A new lap starts clean.
  session.lapCut = false
  -- New sectors. The stamp is not reset: the crossing already moved it.
  timing.sectors = {}
end

-- ---------------------------------------------------------------------------
-- Joker route detection (Module 2)
-- ---------------------------------------------------------------------------
-- Joker gates, armed in their own order so a driver keeps main-route progress.
--   * Racing lap 1 (racingLap(), not the raw counter: behind the pace car the
--     formation lap is localLap 1) unless jokerLap1, and the pace lap: any
--     attempt is invalidated.
--   * Owed once per race, twice after a jump start (jokerDue): a run past
--     those is warned at its first gate and reported when complete, and the
--     server penalises it (jokerExtra).
local function checkJokerGates(prev, cur)
  if not session.jokerEnabled or #track.jokerRoute == 0 then return end
  if session.phase ~= 'racing' then return end
  local wp = track.jokerRoute[session.jokerArmed]
  if not wp or not segmentCrossesGate(wp, prev, cur) then return end

  -- The racing lap, the same rule the gates are drawn with; also what the
  -- results file prints.
  local lapNow = racingLap()
  if jokerClosed() then
    -- Re-armed from the first joker gate so a later lap can still take it.
    session.jokerArmed = 1
    pushNotice('joker', (session.jokerLap1 and 'JOKER NOT ALLOWED ON THE PACE LAP'
      or 'JOKER LAP NOT ALLOWED ON LAP 1') .. ': attempt invalidated')
    log('W', 'raceManager', 'Joker route attempted on lap ' .. lapNow .. ': attempt invalidated')
    pushRouteState()
    return
  end

  if session.jokerRuns >= session.jokerDue then
    local cost = session.jokerExtra == 'dsq' and 'disqualified at the flag'
      or (session.jokerExtraSeconds > 0 and string.format('+%gs penalty', session.jokerExtraSeconds))
    if session.jokerArmed == 1 then
      pushNotice('joker', 'JOKER ALREADY TAKEN' .. (cost and (': a second run is ' .. cost)
        or ': this run does not count'))
    end
    if session.jokerArmed >= #track.jokerRoute then
      session.jokerArmed = 1
      session.jokerRuns = session.jokerRuns + 1
      if inMultiplayer() then
        TriggerServerEvent('RM_JokerLap', jsonEncode({ lap = lapNow, extra = true }))
      end
      if cost then pushNotice('joker', 'SECOND JOKER: ' .. cost) end
      log('W', 'raceManager', 'Joker route taken again on lap ' .. lapNow)
    else
      session.jokerArmed = session.jokerArmed + 1
    end
    pushRouteState()
    return
  end

  if session.jokerArmed >= #track.jokerRoute then
    session.jokerRuns    = session.jokerRuns + 1
    session.jokerTaken   = session.jokerRuns >= session.jokerDue
    session.jokerLapUsed = session.jokerLapUsed or lapNow
    session.jokerArmed   = 1
    if inMultiplayer() then
      TriggerServerEvent('RM_JokerLap', jsonEncode({ lap = lapNow }))
    end
    pushNotice('joker', 'JOKER LAP COMPLETE (lap ' .. lapNow .. ')'
      .. (session.jokerTaken and '' or ': one more owed for the jump start'))
    log('I', 'raceManager', 'Joker route completed on lap ' .. lapNow)
  else
    session.jokerArmed = session.jokerArmed + 1
  end
  pushRouteState()
end

-- ---------------------------------------------------------------------------
-- Branching routes. On a track with no branch gates bySlot[i] is nil, so this
-- costs one index more than testing the main gate alone.
-- Does this track grid away from the S/F line? Inferred, never a switch:
--   * a first checkpoint past CP 1 (the admin saying the grid is part way round),
--   * a start position facing AGAINST the line (a head-on layout), or
--   * one further from it than any grid is long (GRID_ON_LINE_RANGE).
function branch.gridIsOff()
  local sf = track.route[#track.route]
  if not sf or #track.startPositions == 0 then return false end
  if branch.firstGate() > 1 then return true end
  local r2 = TUNE.GRID_ON_LINE_RANGE * TUNE.GRID_ON_LINE_RANGE
  for _, sp in ipairs(track.startPositions) do
    if (sp.hx or 0) * (sf.hx or 0) + (sp.hy or 1) * (sf.hy or 1) < 0 then return true end
    local dx, dy = sp.x - sf.x, sp.y - sf.y
    if dx * dx + dy * dy > r2 then return true end
  end
  return false
end

-- The gate an out lap arms first. Clamped here rather than on every edit, so a
-- route shortened under it falls back to CP 1 instead of arming nothing. The
-- S/F line itself is allowed: a grid between the last checkpoint and the line.
function branch.firstGate()
  local f = math.floor(tonumber(track.firstCheckpoint) or 1)
  if f < 1 or f > #track.route then return 1 end
  return f
end

-- The gate an out lap from the PIT STALLS arms first. Every car in the field
-- arms it, so none may stand past it: the server checks that before it grids a
-- field there (race.pitStartSplit), and branch.pitStartSplit warns the editor.
function branch.pitFirstGate()
  local f = math.floor(tonumber(track.pitFirstCheckpoint) or 1)
  if f < 1 or f > #track.route then return 1 end
  return f
end

-- The first pair of neighbouring stalls (by number) that a gate of the pit
-- start's first checkpoint runs between, as { i, i + 1 }, or nil. The line
-- between neighbours follows the lane; a gate on it means part of a field
-- gridded in the stalls would start past the gate and never cross it. The
-- server runs the same test on the stalls actually in use.
function branch.pitStartSplit()
  local stalls = track.pitRoute
  if #stalls < 2 or #track.route == 0 then return nil end
  local k = track.pointToPoint and 1 or branch.pitFirstGate()
  for i = 1, #stalls - 1 do
    -- Both ways: a one-way gate only counts a forward crossing, and which way
    -- the stalls are numbered along the lane is the admin's choice.
    local a, b = stalls[i], stalls[i + 1]
    if branch.crossedAt(k, a, b) or branch.crossedAt(k, b, a) then return { i, i + 1 } end
  end
  return nil
end

function branch.crossedAt(i, p0, p1)
  local wp = track.route[i]
  if wp then
    local crossed, backwards = segmentCrossesGate(wp, p0, p1)
    if crossed then return wp, backwards end
  end
  local alts = branch.bySlot[i]
  if alts then
    for k = 1, #alts do
      local crossed, backwards = segmentCrossesGate(alts[k], p0, p1)
      if crossed then return alts[k], backwards end
    end
  end
  return nil, false
end

-- ---------------------------------------------------------------------------
-- CHECKPOINT SKIPS (a track cut), seen here because only this side has the car.
-- The armed gate is tested first, exactly as before; only when it was NOT
-- crossed, and the rule is on, are the next maxGates slots looked at. Forward
-- crossings only, the first hit wins, and never past the S/F line, which can be
-- landed on but never skipped. The server rules on what it costs.
-- ---------------------------------------------------------------------------
-- branch.crossedAt, FORWARD ONLY. A gate driven against its heading is a shared
-- corner, a head-on oval's other lane, or a car going back for a gate it
-- missed: never a cut. Allocation-free, like the frame it runs in.
function branch.crossedForwardAt(i, p0, p1)
  local wp = track.route[i]
  if wp then
    local crossed, backwards = segmentCrossesGate(wp, p0, p1)
    if crossed and not backwards then return wp end
  end
  local alts = branch.bySlot[i]
  if alts then
    for k = 1, #alts do
      local crossed, backwards = segmentCrossesGate(alts[k], p0, p1)
      if crossed and not backwards then return alts[k] end
    end
  end
  return nil
end

-- May this frame's movement be read as a skip? Racing or qualifying with the
-- rule on, past the out lap (which covers a grid off the line and the pace
-- lap), in the session, and not a teleport: our own reset a moment ago, or a
-- segment longer than any frame at racing speed.
function branch.skipWatch(prev, pos)
  if not session.cpSkip.enabled then return false end
  if session.phase ~= 'racing' and session.phase ~= 'qualifying' then return false end
  if practice.on or session.spectatorLock or onOutLap() then return false end
  if session.skipQuietFrames > 0 or localTime < session.skipQuietUntil then return false end
  local dx, dy, dz = pos.x - prev.x, pos.y - prev.y, pos.z - prev.z
  local m = TUNE.SKIP_MAX_STEP
  return dx * dx + dy * dy + dz * dz <= m * m
end

-- The gate this segment skipped ahead to, and its slot, or nil.
function branch.skipAhead(prev, pos)
  local n = #track.route
  local last = session.armedWp + session.cpSkip.maxGates
  if last > n then last = n end
  for j = session.armedWp + 1, last do
    -- The line is no target until this car has cleared a gate: a grid behind
    -- it drives over the line first, and that was never a skip.
    if j < n or session.gateCleared then
      local wp = branch.crossedForwardAt(j, prev, pos)
      if wp then return wp, j end
    end
  end
  return nil
end

-- Our car was just moved by something other than driving (a reset, a spawn, a
-- vehicle switch): no skip for the next frames or SKIP_RESET_QUIET seconds,
-- whichever is longer. The armed-gate test is left alone.
function branch.skipQuiet()
  session.skipQuietFrames = 2
  session.skipQuietUntil  = localTime + TUNE.SKIP_RESET_QUIET
end

-- Tell the server, BEFORE the lap the skip may complete is reported: it rules
-- on its own lap count, and a finished car is no longer on track. Qualifying
-- has no penalty, so the driver hears it here.
function branch.reportSkip(from, to, skipped)
  if inMultiplayer() then
    TriggerServerEvent('RM_CheckpointSkip', jsonEncode({
      lap = session.localLap, from = from, to = to, skipped = skipped,
    }))
  end
  if session.phase == 'qualifying' then
    pushNotice('penalty', 'CHECKPOINT SKIPPED', { sub = 'This lap will not be timed' })
  end
  log('I', 'raceManager', string.format('Checkpoint skip on lap %d: armed on %d, crossed %d (%d skipped)',
    session.localLap, from, to, skipped))
end

-- The gate for slot i nearest this position: the one this car is driving
-- towards on a branched slot (head-on fields rank by it).
function branch.nearestAt(i, pos)
  local best = track.route[i]
  local alts = branch.bySlot[i]
  if not alts then return best end
  local bd = math.huge
  if best then
    local dx, dy, dz = pos.x - best.x, pos.y - best.y, pos.z - best.z
    bd = dx * dx + dy * dy + dz * dz
  end
  for k = 1, #alts do
    local g = alts[k]
    local dx, dy, dz = pos.x - g.x, pos.y - g.y, pos.z - g.z
    local d = dx * dx + dy * dy + dz * dz
    if d < bd then best, bd = g, d end
  end
  return best
end

-- Run `fn` over slot i's gates. A callback, not a list: the drawing pass calls
-- it every frame.
function branch.eachAt(i, fn, arg)
  local wp = track.route[i]
  if wp then fn(wp, arg) end
  local alts = branch.bySlot[i]
  if alts then
    for k = 1, #alts do fn(alts[k], arg) end
  end
end

local function checkGates()
  if session.spectatorLock then return end     -- out of the session: no more timing
  -- Nor a bystander driving the map during it: their laps are nobody's.
  if isBystander and sessionRunning() then return end
  if #track.route == 0 and #track.jokerRoute == 0 then return end
  -- ...or while practising, which is what makes practice timed. Drag practice
  -- is timed by drag.lua: its finish line is not a lap.
  if not practice.on
     and session.phase ~= 'qualifying' and session.phase ~= 'racing' then return end
  if practice.on and practice.drag then return end
  local veh, pos = sampledVehicle()
  if not veh or not pos then return end
  if session.prevPos then
    -- The checkpoint this car must clear next, by whichever of its gates.
    -- THE OUT LAP IS AN ORDINARY LAP THAT IS NOT SCORED: same gates, same order,
    -- and it ends on armedWp like any lap. NO S/F SHORTCUT: two versions let
    -- the line end it early, which ended out laps seconds after the green and
    -- dropped pace laps as the leader rolled over the line. A car gridded past
    -- slot 1 just runs a longer out lap.
    local wp, backwards = branch.crossedAt(session.armedWp, session.prevPos, pos)
    local crossed = wp ~= nil
    -- A CHECKPOINT SKIP, only when the armed gate was missed (branch.skipWatch).
    -- It is then a crossing of the gate it reached, so the car is not left
    -- armed on the one it cut past.
    local skipped = 0
    if not crossed and branch.skipWatch(session.prevPos, pos) then
      local j
      wp, j = branch.skipAhead(session.prevPos, pos)
      if wp then
        crossed, backwards, skipped = true, false, j - session.armedWp
      end
    end
    -- Auto practice's clock starts on the line driven the right way only, or a
    -- car crossing it backwards would be timed from there.
    if crossed and backwards and practice.outLap then crossed = false end
    -- The reset guard counts frames as well as time: a long frame must not
    -- outrun it.
    if session.skipQuietFrames > 0 then session.skipQuietFrames = session.skipQuietFrames - 1 end

    if crossed then
      lastGate     = wp   -- the "Last Checkpoint" reset mode respawns here
      lastGateBack = backwards
      do
        local c = snapshot.crossed
        c.wp, c.x, c.y, c.z = wp, pos.x, pos.y, pos.z
      end
      session.gateCleared = true
      pit.lane.gates = pit.lane.gates + 1 + skipped
      -- A skip moves the armed gate to the one crossed, and marks the lap.
      local skipFrom = session.armedWp
      if skipped > 0 then
        session.armedWp = skipFrom + skipped
        session.lapCut  = true
      end

      -- SECTOR CLOSED. Taken before onLapCompleted moves lapStart. The out lap
      -- is stamped but never scored. Not on a backwards crossing either: it
      -- clears the gate but is no time anybody drove, and would poison the best.
      -- Nor across a skip: the stretch cut was not driven.
      do
        local n = session.armedWp
        local scored = not backwards and not onOutLap() and skipped == 0
        local defined = track.sectors
        if #defined > 0 then
          -- THE ADMIN'S SECTORS. Each one ending at this gate closes, timed from
          -- this car's last crossing of the gate it starts at. Closed before
          -- this crossing is stamped, so one ending where the next begins times
          -- both. One whose start was never crossed (an out lap begun past it)
          -- has no time to give.
          local key = timing.gateKey(n)
          for i = 1, #defined do
            local from, to = timing.gateKey(defined[i].from), timing.gateKey(defined[i].to)
            local t0 = timing.passed[from]
            if to == key and from ~= to and t0 and scored then
              timing.closeSector(i, #defined, localTime - t0)
            end
          end
          -- Gates cut past were not crossed this lap: a sector starting at one
          -- has nothing to be timed from (last lap's stamp would time a lap).
          for k = skipFrom, n - 1 do timing.passed[timing.gateKey(k)] = nil end
          timing.passed[key] = localTime
        else
          -- None defined: every checkpoint closes one (sector number = gate).
          local sectorTime = localTime - timing.sectorStart
          if scored then timing.closeSector(n, #track.route, sectorTime) end
        end
        timing.sectorStart = localTime
      end
      if skipped > 0 then branch.reportSkip(skipFrom, session.armedWp, skipped) end
      if session.armedWp >= #track.route then
        onLapCompleted()
        session.armedWp = 1
      else
        session.armedWp = session.armedWp + 1
      end
      -- A position may have changed hands: report on the next frame.
      progressLeft = 0
      pushRouteState()
    end
    checkJokerGates(session.prevPos, pos)
  end
  -- MUTATED IN PLACE, so a steady frame allocates nothing. Every consumer reads
  -- .x/.y/.z only; vec3 arithmetic on prevPos must copy it first.
  local pp = session.prevPos
  if pp then
    pp.x, pp.y, pp.z = pos.x, pos.y, pos.z
  else
    session.prevPos = { x = pos.x, y = pos.y, z = pos.z }
  end
end

-- ---------------------------------------------------------------------------
-- THE LIFT-OFF PENALTY (checkpoint skips)
-- ---------------------------------------------------------------------------
-- Told and monitored, not enforced: the server puts `liftOwed` on our row, and
-- this counts each unit (liftSec seconds) down while the driver is off the
-- throttle at racing speed under green, then reports it served. The server
-- turns what is not served in time into seconds. The throttle INPUT is read in
-- the vehicle VM (keyboard, pad and wheel alike), ten times a second and only
-- while a lift is owed. A per-frame path: no allocation outside the poll.

-- Runs in the vehicle VM. `rmLift`, not a short name: tests/scope_test.lua
-- scans this string as code. A level-one long string on purpose:
-- tests/garage_test.lua lifts the first level-two one out of this file, and
-- that must stay the vehicle digest.
session.lift.PROBE = [=[
  pcall(function ()
    local rmLift = electrics and electrics.values and electrics.values.throttle_input
    if type(rmLift) ~= 'number' and type(input) == 'table' then rmLift = input.throttle end
    if type(rmLift) ~= 'number' then rmLift = -1 end
    obj:queueGameEngineLua('raceManager.onLiftThrottle(' .. string.format('%.3f', rmLift) .. ')')
  end)
]=]

-- Lifts owed that this client has not already reported served.
function session.lift.owed()
  return (session.cpRow.lift or 0) - session.lift.sent
end

function session.lift.update(dt)
  local L = session.lift
  -- A served lift the server never took off our row was refused: owed again.
  if L.sent > 0 then
    L.sentAge = L.sentAge + dt
    if L.sentAge > TUNE.LIFT_ACK_WAIT then L.sent, L.sentAge = 0, 0 end
  end
  if L.owed() <= 0 or session.phase ~= 'racing' or session.spectatorLock then
    L.active = false
    return
  end
  local full = session.cpSkip.liftSec
  if not L.active then
    L.active, L.left, L.overFor, L.restarted, L.paused = true, full, 0, false, false
    L.pollLeft, L.throttle, L.at = 0, nil, -1
  end
  -- The poll: the VM answers through M.onLiftThrottle. Speed is read here.
  L.pollLeft = L.pollLeft - dt
  if L.pollLeft <= 0 then
    L.pollLeft = TUNE.LIFT_POLL_EVERY
    local veh = ownVehicle()
    if veh then
      pcall(veh.queueLuaCommand, veh, L.PROBE)
      -- A vec3 may be a table or FFI data: read its fields, never its type.
      local ok, v = pcall(veh.getVelocity, veh)
      if ok and v then
        local x, y, z = tonumber(v.x) or 0, tonumber(v.y) or 0, tonumber(v.z) or 0
        L.speed = math.sqrt(x * x + y * y + z * z)
      end
    end
  end
  -- PAUSED, keeping what is left: neutralised, held (pit stall, grid), below
  -- racing speed, or no fresh throttle reading.
  L.paused = session.caution or session.cautionPending or session.restartPending
    or session.pacing or session.raceFlag == 'red'
    or pit.active or session.gridFrozen or holdWanted ~= nil
    or L.throttle == nil or localTime - L.at > TUNE.LIFT_STALE
    or L.speed < TUNE.LIFT_MIN_SPEED
  if L.paused then return end
  if L.throttle <= TUNE.LIFT_MAX_THROTTLE then
    L.overFor, L.restarted = 0, false
    L.left = L.left - dt
    if L.left <= 0 then
      -- SERVED. The next unit, if one is owed, starts on the next frame.
      L.active = false
      L.sent, L.sentAge = L.sent + 1, 0
      if inMultiplayer() then
        TriggerServerEvent('RM_LiftServed', jsonEncode({ lap = session.localLap }))
      end
      pushNotice('penalty', 'LIFT SERVED - carry on')
      if M.lightsMoment then M.lightsMoment('liftServed') end
      log('I', 'raceManager', 'Lift-off penalty served')
    end
  elseif TUNE.LIFT_RESTART then
    -- A blip is forgiven; held on, the lift starts again from the top.
    L.overFor = L.overFor + dt
    if L.overFor > TUNE.LIFT_BLIP_GRACE then
      if L.left < full then L.restarted = true end
      L.left = full
    end
  end
end

-- What the driver is doing about it, for the HUD line and the lights' meter.
-- Paused first: a car held or crawling is not serving it, whatever the pedal.
function session.lift.state()
  local L = session.lift
  if L.paused then return 'paused' end
  if L.throttle and L.throttle <= TUNE.LIFT_MAX_THROTTLE then return 'lifting' end
  if L.restarted then return 'restart' end
  return 'wait'
end

-- The HUD line (stickyUpdate), built only when it is redrawn. The window is
-- the server's, three times a second: whole seconds are all a line can show.
function session.lift.hudText()
  local L = session.lift
  local more = L.owed() - 1
  local tail = more > 0 and string.format(' (%d more after this)', more) or ''
  local win = session.cpRow.window
  local within = win and string.format(' - %ds to serve', math.ceil(win)) or ''
  if L.restarted then
    return string.format('THROTTLE ON - lift restarted (%.1fs)%s%s', L.left, within, tail)
  end
  return string.format('LIFT OFF THE THROTTLE: %.1fs%s%s%s', math.max(L.left, 0),
    L.paused and ' (paused)' or '', within, tail)
end

-- ---------------------------------------------------------------------------
-- THE SPEED WARNING (the caution speed and the pit lane speed)
-- ---------------------------------------------------------------------------
-- A car held to a speed and over it is told to slow down: on the HUD, the panel
-- and the Lights app. Held: the pace lap, a caution once its place has locked,
-- or the pit lane. Told here; slowed by the speed limiter (session.limiter),
-- where the admin has it on and the car has one.
-- A do block: the file is near Lua's 200-local limit.
do
local slow = session.slow

-- The driver's Units option (BeamNG's, the speedometer's): true imperial,
-- false metric, nil when it cannot be read.
function slow.readUnits()
  -- The engine's table, by rawget: feed.lua has a settings() of its own.
  local st = rawget(_G, 'settings')
  if type(st) ~= 'table' or type(st.getValue) ~= 'function' then return nil end
  local ok, v = pcall(st.getValue, 'uiUnitLength')
  if not ok or type(v) ~= 'string' then return nil end
  return v == 'imperial'
end

-- The speed in m/s, `per` the unit's m/s.
local SLOW_PER = { mph = 0.44704, kmh = 1 / 3.6 }
local function toMps(sp) return sp.v * (SLOW_PER[sp.unit] or SLOW_PER.mph) end
function slow.limitMps() return toMps(session.cautionSpeed) end
function slow.pitMps() return toMps(session.pitSpeed) end

-- `mps` in the driver's unit: '68 MPH'. Units unknown, the unit `unit` names
-- (the caution speed's by default).
function slow.speedText(mps, unit)
  local imp = slow.imperial
  if imp == nil then imp = (unit or session.cautionSpeed.unit) ~= 'kmh' end
  if imp then return string.format('%d MPH', math.floor(mps / SLOW_PER.mph + 0.5)) end
  return string.format('%d KM/H', math.floor(mps / SLOW_PER.kmh + 0.5))
end

-- A set speed in the driver's units, then with the other beside it:
-- '50 MPH', '50 MPH (80 KM/H)'.
local function speedPair(sp)
  local mps = toMps(sp)
  local mine = slow.speedText(mps, sp.unit)
  local imp = slow.imperial
  if imp == nil then imp = sp.unit ~= 'kmh' end
  local other = imp and string.format('%d KM/H', math.floor(mps / SLOW_PER.kmh + 0.5))
    or string.format('%d MPH', math.floor(mps / SLOW_PER.mph + 0.5))
  return mine, mine .. ' (' .. other .. ')'
end

-- After every broadcast: the driver's units, and the lines built from them.
-- Built here so nothing per frame allocates.
function slow.refresh()
  slow.imperial = slow.readUnits()
  local pitMine, pitText = speedPair(session.pitSpeed)
  if pitText ~= slow.pitText then
    slow.pitShort, slow.pitText = pitMine, pitText
    slow.pitLine = 'SLOW DOWN: the pit lane speed is ' .. pitText .. '.'
  end
  local mine, text = speedPair(session.cautionSpeed)
  -- The limit in the panel and the Lights app: the one holding the car.
  slow.cautionShort = mine
  slow.short = slow.kind == 'pit' and slow.pitShort or mine
  local warn = session.cautionSpeed.warn
  if text == slow.text and warn == slow.builtWarn and slow.paceLine then return end
  slow.text, slow.builtWarn = text, warn
  slow.paceLine = 'PACE LAP - hold position, ' .. text .. '. GET READY comes before the green.'
  slow.cautionLine = 'SLOW DOWN: the caution speed is ' .. text .. '.'
  slow.pacingLine = 'SLOW DOWN: the pace lap speed is ' .. text .. '.'
  -- Holding a locked place: the speed is said only while it is warned.
  slow.holdSub = warn and ('Hold position at ' .. text .. ', no overtaking - places are frozen')
    or 'Hold position, no overtaking - places are frozen'
  slow.holdLine = warn and ('CAUTION - hold position at ' .. text .. ', no overtaking. Places are frozen.')
    or 'CAUTION - hold position, no overtaking. Places are frozen.'
  -- The safety car, not in the pack yet (slow.catchingUp): free until then.
  slow.catchSub = 'Catch up to the car ahead, no overtaking: held at ' .. text .. ' once you reach it'
  slow.catchLine = 'SAFETY CAR - catch up to the car ahead, no overtaking. You are held at '
    .. text .. ' once you reach it.'
  -- Leader only: every car but the front one is free for the whole caution.
  slow.freeSub = 'Only the leader is held: close up, no overtaking'
  slow.freeLine = 'CAUTION - only the leader is held to ' .. text
    .. '. Close up to the car ahead, no overtaking.'
  slow.leadSub = 'You lead the field: hold ' .. text .. ', the field closes up behind you'
  -- Leader only on the pace lap.
  slow.paceLeadLine = 'PACE LAP - you lead the field: hold ' .. text
    .. '. GET READY comes before the green.'
  slow.paceFreeLine = 'PACE LAP - only the leader is held to ' .. text
    .. '. Close up, no overtaking. GET READY comes before the green.'
end

-- Leader only on the pace lap: the field is free and only the leader is held.
function slow.paceLeaderOnly()
  return session.pacing and session.cautionSpeed.only and session.cautionSpeed.warn
end

-- The HUD line for SLOW DOWN: the speed that is holding the car.
function slow.line()
  if slow.kind == 'pit' then return slow.pitLine end
  return (slow.kind == 'pace' and slow.pacingLine or slow.cautionLine) or 'SLOW DOWN'
end

-- Still racing back to the line: the caution is called, or official with our
-- own place not locked yet (Race back to the line, or a car that was off track
-- when it was frozen at the call).
function slow.racingBack()
  if session.cautionPending then return true end
  return session.caution and not session.cautionLocked and session.myStatus == 'racing'
end

-- Held to the caution speed now: the pace lap, or a caution once our place has
-- locked. Racing back is racing. A red outranks it: the field is stopped.
-- Behind the safety car, a locked car only once it is in the pack. Leader only
-- holds the pace lap's leader alone too (its row is inPack).
function slow.applies()
  if not session.cautionSpeed.warn or session.phase ~= 'racing' then return false end
  if session.spectatorLock or isBystander or session.myStatus ~= 'racing' then return false end
  if session.raceFlag == 'red' then return false end
  if session.pacing then return not session.cautionSpeed.only or session.inPack end
  if not (session.caution and session.cautionLocked) then return false end
  return not session.cautionSpeed.leader or session.inPack
end

-- Behind the safety car, locked and not in the pack: driving up to the car
-- ahead, free of the speed until the server has us there.
function slow.catchingUp()
  if not (session.cautionSpeed.warn and session.cautionSpeed.leader) then return false end
  if session.phase ~= 'racing' or session.pacing then return false end
  if session.spectatorLock or isBystander or session.myStatus ~= 'racing' then return false end
  if session.raceFlag == 'red' then return false end
  return session.caution and session.cautionLocked and not session.inPack
end

-- Held to the pit lane speed now: in the pit lane (pit.lane, which is only
-- ever in where stalls work: a session or practice, never a spectator).
function slow.pitApplies()
  return session.pitSpeed.limiter == true and pit.lane.inside == true
end

-- The limit this car is held to now in m/s, and what holds it ('pit', 'pace'
-- or 'caution'), or nil. In the pit lane under a caution, the lower one.
function slow.held()
  local mps, kind = nil, nil
  if slow.applies() then
    mps, kind = slow.limitMps(), session.pacing and 'pace' or 'caution'
  end
  if slow.pitApplies() then
    local p = slow.pitMps()
    if not mps or p < mps then mps, kind = p, 'pit' end
  end
  return mps, kind
end

function slow.update(dt)
  local limit, kind = slow.held()
  if kind ~= slow.kind then
    -- A different speed is a different warning: it is earned again.
    slow.kind, slow.over, slow.overFor, slow.due = kind, false, 0, 0
    slow.short = kind == 'pit' and slow.pitShort or slow.cautionShort
  end
  slow.limit = limit
  if not limit then return end
  slow.due = slow.due - dt
  if slow.due > 0 then return end
  slow.due = TUNE.SLOW_EVERY
  local veh = ownVehicle()
  if not veh then return end
  -- A vec3 may be a table or FFI data: read its fields, never its type.
  local ok, v = pcall(veh.getVelocity, veh)
  if not ok or not v then return end
  local x, y, z = tonumber(v.x) or 0, tonumber(v.y) or 0, tonumber(v.z) or 0
  slow.mps = math.sqrt(x * x + y * y + z * z)
  if slow.over then
    if slow.mps <= limit then slow.over, slow.overFor = false, 0 end
  elseif slow.mps > limit + TUNE.SLOW_SLACK then
    slow.overFor = slow.overFor + TUNE.SLOW_EVERY
    if slow.overFor >= TUNE.SLOW_CONFIRM then slow.over = true end
  else
    slow.overFor = 0
  end
end
end

-- What `n` penalised skips cost, as the server says it ('+5.0s', 'lift 3.0s').
function session.cpRow.cost(n)
  local cs = session.cpSkip
  local timePart = string.format('+%.1fs', n * cs.penaltySec)
  local liftPart = n == 1 and string.format('lift %.1fs', cs.liftSec)
    or string.format('lift %d x %.1fs', n, cs.liftSec)
  if cs.type == 'lift' then return liftPart end
  if cs.type == 'liftAndTime' then return timePart .. ' and ' .. liftPart end
  return timePart
end

-- OUR ROW'S TALLIES CHANGED: the server ruled on a skip, or turned a lift into
-- time. The notice is worked out from what moved, in the server's words, so it
-- reaches a driver with no chat open. A lift served was said as it was served.
-- Values going DOWN are a new session (or served lifts): no notice.
-- `cut` is the seconds the skip rule added, never the whole penalty: race
-- control, a jump start, a joker, a black flag and a reset add seconds too,
-- each told in the server's own words, and none of them is a skip.
function session.cpRow.apply(w, p, l, win, cut)
  local cr, cs, L = session.cpRow, session.cpSkip, session.lift
  cut = cut or 0
  local dw, dp, dl = w - cr.warn, cut - cr.cut, l - cr.lift
  -- Served lifts the server has taken off: that many of ours are acknowledged.
  if dl < 0 and L.sent > 0 then
    L.sent, L.sentAge = math.max(0, L.sent + dl), 0
  end
  cr.warn, cr.pen, cr.lift, cr.cut, cr.window = w, p, l, cut, win
  if session.phase ~= 'racing' or dw < 0 or dp < 0 then return end
  local msg
  if dl < 0 and dp > 0 and dw == 0 then
    msg = string.format('Lift not served: +%.1fs penalty', dp)
  else
    -- Checkpoints penalised by this ruling.
    local n = cs.type == 'time' and math.floor(dp / cs.penaltySec + 0.5) or math.max(dl, 0)
    if dw > 0 and n > 0 then
      msg = string.format('Track Cut: last warning used, %s for %d more checkpoint%s',
        cr.cost(n), n, n == 1 and '' or 's')
    elseif dw > 0 then
      msg = string.format('Track Cut Warning (%d/%d) - next skip: %s', w, cs.warnings, cr.cost(1))
    elseif n > 0 then
      local head = n == 1 and 'Checkpoint skipped' or (n .. ' checkpoints skipped')
      local tail = cs.warnings > 0 and ' (warnings used up)' or ''
      local lift = n == 1 and string.format('%.1fs', cs.liftSec)
        or string.format('%d x %.1fs', n, cs.liftSec)
      if cs.type == 'lift' then
        msg = string.format('%s: LIFT OFF THE THROTTLE for %s within %ds%s', head, lift,
          math.floor(cs.liftWindow), tail)
      elseif cs.type == 'liftAndTime' then
        msg = string.format('%s: +%.1fs and LIFT OFF for %s%s', head, n * cs.penaltySec, lift, tail)
      else
        msg = string.format('%s: +%.1fs penalty%s', head, n * cs.penaltySec, tail)
      end
    end
  end
  -- Seconds added, while they can be served: say where (the server's words).
  if msg and dp > 0 then msg = msg .. cr.pitHint() end
  if msg then pushNotice('penalty', msg) end
end

function session.cpRow.pitHint()
  local cs = session.cpSkip
  if cs.pitMode == 'required' then
    return string.format(' - serve it in the pits within %d lap%s', cs.pitLaps,
      cs.pitLaps == 1 and '' or 's')
  end
  return cs.pitMode == 'optional' and ' - serve it in the pits to clear it' or ''
end

-- The black flag's HUD line.
function session.blackLine()
  local b = session.black
  if not b then return '' end
  return string.format('BLACK FLAG - stop in a pit stall for %ds by lap %d, or you are disqualified',
    b.sec, b.by or 0)
end

-- The vehicle VM's answer to the poll: throttle input 0..1, or -1 unknown.
function M.onLiftThrottle(v)
  v = tonumber(v)
  if not v or v < 0 then return end
  session.lift.throttle, session.lift.at = v, localTime
end

-- ---------------------------------------------------------------------------
-- Live lap clock (display only)
-- ---------------------------------------------------------------------------
-- HUD feed only; the scored time is measured at the crossing. The UI
-- interpolates between pushes.
local lapTimeLeft    = 0
local lapTimerArmed  = false     -- was the clock running on the previous tick?

local function lapTimerUpdate(dt)
  -- Runs in any session from GO and in free practice (the app draws sectors
  -- inside the lap-time block, so without a clock they only showed at the line).
  -- Not on auto practice's drive to the line: a driver parked between sessions
  -- would carry a clock for nothing.
  local running = (sessionRunning() and not isBystander)
    or (practice.on and not practice.drag and not practice.outLap)
  if not running then
    -- Tell the UI once, so it drops the readout rather than freezing it.
    if lapTimerArmed then
      lapTimerArmed = false
      guihooks.trigger('RaceManagerLapTime', { running = false })
    end
    return
  end
  lapTimerArmed = true
  lapTimeLeft = lapTimeLeft - dt
  if lapTimeLeft > 0 then return end
  lapTimeLeft = TUNE.LAP_TIME_EVERY
  guihooks.trigger('RaceManagerLapTime', {
    running = true,
    -- Practice counts in practice.lapsDone; session.localLap stays at 1.
    lap     = practice.on and (practice.lapsDone + 1) or session.localLap,
    elapsed = localTime - session.lapStart,
    -- On the out lap the app shows the lap for what it is, not a time.
    outLap  = onOutLap(),
  })
end

-- ---------------------------------------------------------------------------
-- Live position telemetry
-- ---------------------------------------------------------------------------
-- The server has no physics, so the distance to the next checkpoint (the
-- running order's third tie-break) is measured here and sent with the lap and
-- checkpoint count every PROGRESS_EVERY. The distance is computed only then.
-- THE WHITE FLAG, per driver, on the approach to the line that starts their
-- last lap. Every frame, not off the throttled report (12 m between samples at
-- 90 mph); the early-outs reject on integer compares before touching the car.
local function whiteFlagWatch()
  if session.phase ~= 'racing' or session.spectatorLock or isBystander then return end
  -- Driving at the S/F line: the last checkpoint IS the line.
  if session.armedWp ~= #track.route or #track.route == 0 then return end
  -- The server extends the race at this crossing: the flag would be a lie.
  if session.flagsHeld then return end
  -- Put in, on the way to the line: it starts a lap and ends none.
  if session.join.out then return end

  -- Which flag on this approach: white before the last lap, checkered before
  -- the finish, one watcher so they agree on the line. A sprint has no white.
  local which, latch
  if track.pointToPoint then
    -- A sprint's only approach is to the finish, and its counter never reaches
    -- a lap target.
    which, latch = 'checkered', 'checkeredLap'
  else
    -- nil: a timed race before the leader has been past. No lap to wave at.
    local target = effectiveLapTarget()
    if not target then return end
    if session.localLap >= target then
      which, latch = 'checkered', 'checkeredLap'
    elseif target > 1 and session.localLap == target - 1 then
      -- The lap before the last: white on the approach that starts the final
      -- lap (how a car behind the leader learns lastLapNum landed).
      which, latch = 'white', 'whiteLap'
    else
      return
    end
  end
  if flags[latch] == session.localLap then return end

  local _, pos = sampledVehicle()
  if not pos then return end
  local wp = track.route[#track.route]
  if not wp then return end
  local dx, dy, dz = pos.x - wp.x, pos.y - wp.y, pos.z - wp.z
  local limit = TUNE.WHITE_FLAG_AT * TUNE.WHITE_FLAG_AT
  if (dx * dx + dy * dy + dz * dz) > limit then return end

  flags[latch] = session.localLap
  if which == 'checkered' then
    -- The approach flash, latched apart from the flag-taken notice that follows.
    flags.checkeredSeen = true
    pushNotice('flag', 'CHECKERED FLAG', { sub = 'Finish line', color = 'checkered' })
    if M.lightsMoment then M.lightsMoment('checkered') end
  else
    pushNotice('flag', 'WHITE FLAG', { sub = 'Last lap', color = 'white' })
    if M.lightsMoment then M.lightsMoment('white') end
  end
end

local function reportProgress(dt)
  if not sessionRunning() or session.spectatorLock or isBystander then return end
  if #track.route == 0 then return end

  progressLeft = progressLeft - dt
  if progressLeft > 0 then return end

  local veh, pos = sampledVehicle()
  if not veh or not pos then return end
  progressLeft = TUNE.PROGRESS_EVERY

  -- The gate this car is driving towards (nearest, on a branched slot).
  -- ON AN OUT LAP IT IS THE S/F LINE, ON PURPOSE: paceLapWatch waves the green
  -- off this as meters-to-the-line, and pointed at the armed gate the formation
  -- lap ended at checkpoint 1. `cp` is progress round the route; `dist` is to
  -- the line on the lap that is given away.
  local wp = onOutLap() and track.route[#track.route] or branch.nearestAt(session.armedWp, pos)
  if not wp then return end

  local dx, dy, dz = pos.x - wp.x, pos.y - wp.y, pos.z - wp.z

  -- armedWp is the gate ahead, so the count cleared on this lap is one less.
  local payload = {
    lap  = session.localLap,
    cp   = session.armedWp - 1,
    dist = math.sqrt(dx * dx + dy * dy + dz * dz),
  }
  -- In the pit lane or not, where the layout has a pit entry and a pit exit:
  -- under a caution the server lets cars by from one to the other.
  if pit.lane.mode == 'gates' then payload.pit = pit.lane.inside end
  session.place = payload                   -- where a contact happened (contacts.lua)
  payload.aft = M.contactsAftermath()       -- and what became of our car after one
  if inMultiplayer() then
    TriggerServerEvent('RM_Progress', jsonEncode(payload))
  end
  -- Same cadence to the driver's own header readout.
  guihooks.trigger('RaceManagerProgress', payload)
end

-- ===========================================================================
-- Vehicle & setup capture (Module 4)
-- ===========================================================================
-- The server sees only the jbeam model, so the exact build is fingerprinted
-- here (model, parts, tuning) for the Garage List.

-- The setup's name. Since v0.39 the .pc filename is only a sanitised derivative
-- of it, so the config's own name keys come first; the stem is the fallback.
local function configDisplayName(cfg)
  if type(cfg) ~= 'table' then return nil end
  for _, key in ipairs({ 'configName', 'name', 'title' }) do
    local v = cfg[key]
    if type(v) == 'string' and v ~= '' then return v end
  end
  if type(cfg.partConfigFilename) == 'string' then
    return cfg.partConfigFilename:match('([^/\\]+)%.pc$')
  end
  return nil
end

-- The BeamNG build, reported so the server can explain a Garage List that stops
-- matching after a game update renames parts (v0.39 did). nil = unknown, never
-- a mismatch.
local function gameVersion()
  for _, name in ipairs({ 'beamng_versionb', 'beamng_version', 'beamng_buildinfo' }) do
    local ok, v = pcall(function () return _G[name] end)
    if ok and type(v) == 'string' and v ~= '' then return v end
  end
  return nil
end

-- GARAGE: one table for the Garage List state (the locals ceiling).
--   pcCache       the spawn configuration, digested once per car (an edited
--                 car's partConfig is the whole build inline, ~73 KB: hashing
--                 it every poll hitched the game every two seconds)
--   vehParts      the digests the car itself reported
--   vehProbe      what the car last said about itself, for the panel
--   probeLeft     cooldown between questions to the vehicle
--   probesLeft    hard cap, so a silent car is not asked forever
--   settleSig     the signature we have been seeing
--   settleCount   how many polls running it has been the same
--   SETTLE_POLLS  how many it takes to be believed
--   lastDeclared  the previous declaration, for the log only
local garage = {
  pcCache = nil, vehParts = nil, vehProbe = nil,
  probeLeft = 0, probesLeft = 3,
  settleSig = nil, settleCount = 0, SETTLE_POLLS = 3,
  lastDeclared = nil,
  -- The last signature this client captured, so a rejection can say whether
  -- the car's identity moved since it was approved.
  lastCaptured = nil,
  -- Parts from BeamMP's spawn event, by vehicle id (see watchMPSpawns).
  spawnParts = {},
  spawnHooked = false,
  -- Vehicles BeamMP announced an edit for: their spawn parts are fresh.
  editPc = {},
  -- Vehicles whose spawn parts were dropped as stale. They must not fall back
  -- to the spawn config, which keys differently (see readSpawnConfig).
  mpDropped = {},
  -- The UI router timed out entering "play" (see garage.unstickUi).
  uiPlayStuck = false,
}

-- Livery slots (paint, plates, decals) are not part of the build: changing one
-- must never read as a part change. Matched on the slot name, narrowly:
-- `skidplate` is a real part, so plates are matched as `licenseplate` in full.
local function isCosmeticSlot(name)
  name = tostring(name):lower()
  return name:find('paint', 1, true) ~= nil
      or name:find('licenseplate', 1, true) ~= nil
      or name:find('license_plate', 1, true) ~= nil
      or name:find('livery', 1, true) ~= nil
      or name:find('decal', 1, true) ~= nil
      or name:find('skin', 1, true) ~= nil
end

-- THE DIGEST: `count:length:hashA:hashB` over the sorted "key=value;" form,
-- computed IDENTICALLY here and in the vehicle VM so a car's identity does not
-- depend on which source answered. `skipCosmetic` for the parts half only.
local function digestOf(t, skipCosmetic)
  if type(t) ~= 'table' then return '0:0:0:0' end
  local keys, n = {}, 0
  for k in pairs(t) do
    if not (skipCosmetic and isCosmeticSlot(k)) then
      keys[#keys + 1] = tostring(k); n = n + 1
    end
  end
  table.sort(keys)
  local out = {}
  for i = 1, #keys do
    local v = t[keys[i]]
    -- QUANTIZED to three decimals: %.6g wrote float noise in the last digits,
    -- so one untouched car hashed differently across spawns.
    if type(v) == 'number' then v = string.format('%.3f', v) else v = tostring(v) end
    out[#out + 1] = keys[i] .. '=' .. v
  end
  local str = table.concat(out, ';')
  local h1, h2 = 5381, 0
  for i = 1, #str do
    local c = str:byte(i)
    h1 = (h1 * 33 + c) % 4294967296
    h2 = (h2 * 65599 + c) % 4294967296
  end
  return n .. ':' .. #str .. ':' .. h1 .. ':' .. h2
end

-- The same digest for a plain string. An edited car's partConfig is the whole
-- configuration inline, past the server's 4000-byte signature limit.
local function digestText(str)
  if type(str) ~= 'string' or str == '' then return '-' end
  local h1, h2 = 5381, 0
  for i = 1, #str do
    local c = str:byte(i)
    h1 = (h1 * 33 + c) % 4294967296
    h2 = (h2 * 65599 + c) % 4294967296
  end
  return #str .. ':' .. h1 .. ':' .. h2
end

-- THE PARTS, DUG OUT OF THE SPAWN CONFIG, for an edited car whose partConfig
-- is the whole configuration. Three traps:
--   * It is a Lua table literal, not JSON: jsonDecode only when it looks like it.
--   * Load it with loadstring: LuaJIT's `load` rejects a string (the 5.3 test
--     harness accepts one, so tests cannot catch this).
--   * There is no flat `parts`: walk partsTree.children, keyed by SLOT NAME
--     (as BeamMP's spawn record and BeamJoy's convertPartsTree are), or one car
--     digests two ways depending on the source.
local function collectPartsTree(node, path, out, depth)
  if type(node) ~= 'table' or depth > 24 then return end
  local kids = node.children
  if type(kids) ~= 'table' then return end
  for slot, child in pairs(kids) do
    if type(child) == 'table' then
      local chosen = child.chosenPartName
      -- An empty slot is recorded ('-'): "no roof rack" differs from a rack.
      out[tostring(slot)] = (type(chosen) == 'string' and chosen ~= '') and chosen or '-'
      collectPartsTree(child, path, out, depth + 1)
    end
  end
end

-- The parts live in config.partsTree; config.parts is empty. nil when there is
-- no tree, so callers keep their "not loaded yet" handling.
function garage.partsFromTree(cfg)
  if type(cfg) ~= 'table' or type(cfg.partsTree) ~= 'table' then return nil end
  local out = {}
  collectPartsTree(cfg.partsTree, '', out, 0)
  if next(out) == nil then return nil end
  return out
end

-- THE PAINT, read off the vehicle: a .pc's `paints` is only written when an
-- admin ticks "save paints", so an entry built from parts alone came back in the
-- model's default colour. Never part of any signature.
function garage.paintsFrom(veh)
  if not veh or type(createVehiclePaint) ~= 'function' then return nil end
  local out = {}
  -- The three layers, read off the fields spawn.setVehicleObject writes them to
  -- (color, colorPalette0, colorPalette1), so they round trip. getColorFTable
  -- returned nothing here. `paintField`, not `field`: that shadows a top-level
  -- local (tests/scope_test.lua).
  for i, paintField in ipairs({ 'color', 'colorPalette0', 'colorPalette1' }) do
    local got = nil
    pcall(function ()
      local c = veh[paintField]
      -- createVehiclePaint substitutes WHITE for a missing .x; skip instead.
      if type(c.x) ~= 'number' then return end
      local md = nil
      pcall(function ()
        if type(stringToTable) == 'function' then
          md = stringToTable(veh:getField('metallicPaintData', i - 1))
        end
      end)
      if type(md) ~= 'table' then md = nil end
      local paint = createVehiclePaint(c, md)
      if type(validateVehiclePaint) == 'function' then pcall(validateVehiclePaint, paint) end
      got = paint
    end)
    -- Stop at the first missing layer: the list is positional.
    if not got then break end
    out[#out + 1] = got
  end
  return (#out > 0) and out or nil
end

-- The car as BeamNG will spawn it: the parts themselves, not a .pc path only
-- the capturing admin has (a missing file spawns the model's default, which
-- then failed enforcement). '-' (empty slot in a signature) becomes '' for the
-- loader.
function garage.spawnConfigFrom(cfg)
  local parts = garage.partsFromTree(cfg)
  if not parts and type(cfg) == 'table' and type(cfg.parts) == 'table'
     and next(cfg.parts) ~= nil then
    parts = cfg.parts
  end
  if not parts then return nil end
  local out = {}
  for slot, part in pairs(parts) do
    out[slot] = (part == '-') and '' or part
  end
  return { parts = out,
           vars = (type(cfg) == 'table' and type(cfg.vars) == 'table') and cfg.vars or {} }
end

-- CATCH THE PARTS AS THEY GO PAST. A car spawned from a saved config exposes
-- nothing afterwards (partConfig is a path; partmgmt, vehData and the car report
-- 0), but BeamMP's spawn and edit events carry a flat `parts` table. Wrap them
-- and keep it. The original is always called; the payload shape is not assumed.
local function watchMPSpawns()
  if garage.spawnHooked then return end
  if not (MPVehicleGE and type(MPVehicleGE.onServerVehicleSpawned) == 'function') then
    return
  end

  -- Shared by both wrappers; `what` is 'spawn' or 'edit'.
  local function catch(args, argc, what)
    pcall(function ()
      for i = 1, argc do
        local a = args[i]
        if type(a) == 'string' and a:sub(1, 1) == '{' and type(jsonDecode) == 'function' then
          local okD, decoded = pcall(jsonDecode, a)
          if okD and type(decoded) == 'table' then a = decoded end
        end
        if type(a) == 'table' then
          local cfg = type(a.vcf) == 'table' and a.vcf or a
          if type(cfg.parts) == 'table' and next(cfg.parts) ~= nil then
            local id = a.vid or a.gameVehicleID or cfg.vid
            if id ~= nil then
              local n = 0
              for _ in pairs(cfg.parts) do n = n + 1 end
              local pc = cfg.partConfigFilename
              if what == 'spawn' then
                garage.spawnParts[tostring(id)] = cfg.parts
              else
                -- An edit refills the parts: the spawn event fires once.
                garage.spawnParts[tostring(id)] = cfg.parts
                -- Always truthy: an edit payload need not name a config.
                garage.editPc[tostring(id)] = pc or '(unnamed)'
              end
              garage.mpDropped[tostring(id)] = nil
              log('I', 'raceManager', 'Caught ' .. n .. ' parts from the BeamMP '
                .. what .. ' event for vehicle ' .. tostring(id)
                .. ' (' .. tostring(pc or '?') .. ')')
            end
          end
        end
      end
    end)
  end

  local original = MPVehicleGE.onServerVehicleSpawned
  MPVehicleGE.onServerVehicleSpawned = function (...)
    -- `...` does not reach inside the pcall's function.
    local args, argc = { ... }, select('#', ...)
    catch(args, argc, 'spawn')
    return original(...)
  end

  -- Edits refresh the caught parts; logged when absent, since silence reads as
  -- "no edit happened".
  if type(MPVehicleGE.onServerVehicleEdited) == 'function' then
    local originalEdit = MPVehicleGE.onServerVehicleEdited
    MPVehicleGE.onServerVehicleEdited = function (...)
      local args, argc = { ... }, select('#', ...)
      catch(args, argc, 'edit')
      return originalEdit(...)
    end
  else
    log('W', 'raceManager', 'MPVehicleGE.onServerVehicleEdited is ABSENT on '
      .. 'this build, so no edit can ever be announced')
  end

  garage.spawnHooked = true
  log('I', 'raceManager', 'Watching BeamMP spawn events for vehicle parts')
end

local function partsFromMP(vid)
  -- The spawn event first: the only source for a car spawned from a saved config.
  local caught = garage.spawnParts[tostring(vid)]
  if type(caught) == 'table' and next(caught) ~= nil then
    return caught, 'spawn event'
  end

  if not (MPVehicleGE and type(MPVehicleGE.getVehicles) == 'function') then
    return nil, 'no MPVehicleGE'
  end
  local list = nil
  pcall(function () list = MPVehicleGE.getVehicles() end)
  if type(list) ~= 'table' then return nil, 'no vehicle list' end
  for _, v in pairs(list) do
    if type(v) == 'table' and tostring(v.gameVehicleID) == tostring(vid) then
      for _, key in ipairs({ 'vcf', 'vehicleConfig', 'config', 'spawnData', 'data' }) do
        local c = v[key]
        if type(c) == 'table' then
          if type(c.parts) == 'table' and next(c.parts) ~= nil then
            return c.parts, key
          end
          if type(c.vcf) == 'table' and type(c.vcf.parts) == 'table'
              and next(c.vcf.parts) ~= nil then
            return c.vcf.parts, key .. '.vcf'
          end
        end
      end
      local keys = {}
      for k in pairs(v) do keys[#keys + 1] = tostring(k) end
      table.sort(keys)
      return nil, 'no parts on the MP record; it has: ' .. table.concat(keys, ' ')
    end
  end
  return nil, 'vehicle ' .. tostring(vid) .. ' is not in the MP list'
end

local function partsFromConfigString(str)
  if type(str) ~= 'string' or #str < 2 then return nil end
  if str:match('%.pc$') then return nil end

  local cfg = nil
  -- jsonDecode only when it looks like JSON; BeamNG writes Lua ({["key"]=...}).
  if str:sub(1, 2) == '{"' and type(jsonDecode) == 'function' then
    pcall(function () cfg = jsonDecode(str) end)
  end
  if type(cfg) ~= 'table' and type(deserialize) == 'function' then
    cfg = nil
    pcall(function () cfg = deserialize(str) end)
  end
  if type(cfg) ~= 'table' then
    cfg = nil
    -- loadstring first: on LuaJIT it is the only one that takes source.
    local mk = loadstring or load
    pcall(function ()
      local fn = mk('return ' .. str, 'partConfig')
      if fn then
        -- No environment: it only needs to build a table.
        if setfenv then setfenv(fn, {}) end
        cfg = fn()
      end
    end)
  end
  if type(cfg) ~= 'table' then return nil end

  -- The tree is the real shape; a flat `parts` is accepted too.
  if type(cfg.partsTree) == 'table' then
    local out = {}
    collectPartsTree(cfg.partsTree, '', out, 0)
    if next(out) ~= nil then return out end
  end
  if type(cfg.parts) ~= 'table' and type(cfg.config) == 'table' then
    cfg = cfg.config
  end
  if type(cfg.parts) ~= 'table' or next(cfg.parts) == nil then return nil end
  return cfg.parts
end

-- Ask the car for its DIGEST, never its configuration (compiling a whole config
-- as Lua every poll froze the game once a part changed). No bitwise operators:
-- the vehicle VM's Lua is not ours to choose. `userAsked` (Whitelist pressed)
-- bypasses the poll's budget, which is usually spent by then.
local function requestVehicleParts(veh, userAsked)
  if not veh then return end
  if userAsked then
    if garage.probeLeft > 13.0 then return end        -- asked less than 2s ago
  elseif garage.probeLeft > 0 or garage.probesLeft <= 0 then
    return
  end
  -- Fifteen seconds: this runs in the vehicle VM on the PHYSICS THREAD. A part
  -- change respawns the car and re-arms this; the timer only catches a re-tune.
  garage.probeLeft = 15.0
  if not userAsked then garage.probesLeft = garage.probesLeft - 1 end
  if not garage.vehProbe then garage.vehProbe = 'asked' end
  pcall(function ()
    veh:queueLuaCommand([==[
      pcall(function ()
        -- `rmDigest`, not `D`: tests/scope_test.lua scans this string too.
        -- Hashed incrementally, so no config-sized string is built on the
        -- physics thread; the result equals digestOf() byte for byte.
        -- rmCosmetic must match isCosmeticSlot exactly, or a car digests two
        -- ways and stops matching its own whitelist entry.
        local function rmCosmetic(name)
          name = tostring(name):lower()
          return name:find('paint', 1, true) ~= nil
              or name:find('licenseplate', 1, true) ~= nil
              or name:find('license_plate', 1, true) ~= nil
              or name:find('livery', 1, true) ~= nil
              or name:find('decal', 1, true) ~= nil
              or name:find('skin', 1, true) ~= nil
        end
        local function rmDigest(t, skipCosmetic)
          if type(t) ~= 'table' then return '0:0:0:0' end
          local k, n = {}, 0
          for a in pairs(t) do
            if not (skipCosmetic and rmCosmetic(a)) then
              k[#k+1] = tostring(a); n = n + 1
            end
          end
          table.sort(k)
          local h1, h2, len = 5381, 0, 0
          local function feed(str)
            for i = 1, #str do
              local c = str:byte(i)
              h1 = (h1 * 33 + c) % 4294967296
              h2 = (h2 * 65599 + c) % 4294967296
            end
            len = len + #str
          end
          for i = 1, #k do
            if i > 1 then feed(';') end
            local val = t[k[i]]
            -- Quantized as digestOf does (three decimals, fixed width).
            if type(val) == 'number' then val = string.format('%.3f', val)
            else val = tostring(val) end
            feed(k[i]); feed('='); feed(val)
          end
          return n .. ':' .. len .. ':' .. h1 .. ':' .. h2
        end
        -- `v.config` first: partmgmt.getConfig() assembles the config, real
        -- work on the physics thread every poll.
        local cfg
        if type(v) == 'table' and type(v.config) == 'table'
            and type(v.config.parts) == 'table' and next(v.config.parts) ~= nil then
          cfg = v.config
        elseif partmgmt and partmgmt.getConfig then
          local c = partmgmt.getConfig()
          if type(c) == 'table' then cfg = c end
        end
        cfg = cfg or (type(v) == 'table' and v.config) or {}
        obj:queueGameEngineLua('raceManager.onVehicleDigest("'
          .. rmDigest(cfg.parts, true) .. '","' .. rmDigest(cfg.vars) .. '")')
      end)
    ]==])
  end)
end

local function localVehicleConfig(userAsked)
  local veh = ownVehicle()
  if not veh then return nil, 'Get in a vehicle first' end
  local attached = playerVehicle()
  if attached and vehicleId(attached) ~= vehicleId(veh) then
    return nil, 'Switch back to your own car first'
  end
  local model = '?'
  pcall(function () model = tostring(veh:getJBeamFilename()) end)
  local vid = vehicleId(veh)

  -- configPc is the saved config's PATH (opts.config for replaceVehicle), nil
  -- for a car edited in the session.
  local parts, vars, configName, source, configPc = {}, {}, nil, nil, nil
  -- The car in the shape another client can spawn it from (spawnConfigFrom).
  local spawnCfg = nil
  local offered, notes = 0, {}

  -- First non-empty answer wins. No vehicle has zero parts, so empty means the
  -- source could not see this car.
  local function take(cfg, from)
    if next(parts) ~= nil or type(cfg) ~= 'table' then return end
    -- partsTree first; `parts` is empty on a live client.
    local got = garage.partsFromTree(cfg)
    if not got and type(cfg.parts) == 'table' and next(cfg.parts) ~= nil then
      got = cfg.parts
    end
    if not got then return end
    parts      = got
    vars       = type(cfg.vars) == 'table' and cfg.vars or {}
    -- From the same table as the signature parts, so the entry spawns this car.
    spawnCfg   = garage.spawnConfigFrom(cfg)
    -- The colour, read off the vehicle (garage.paintsFrom).
    if spawnCfg then spawnCfg.paints = garage.paintsFrom(veh) end
    configName = configDisplayName(cfg)
    if type(cfg.partConfigFilename) == 'string' and cfg.partConfigFilename ~= '' then
      configPc = cfg.partConfigFilename
    end
    source     = from
  end

  -- What each source answered, for the refusal shown in the panel: 'absent' is
  -- no API; a number is an API that found that many parts (0: not this car).
  local function note(from, ok, cfg)
    if not ok then notes[#notes + 1] = from .. '=error'; return end
    if type(cfg) ~= 'table' then
      notes[#notes + 1] = from .. '=' .. type(cfg)
      return
    end
    -- Counted the same way `take` resolves, or the panel misreports.
    local n, seen = 0, garage.partsFromTree(cfg)
    if not seen and type(cfg.parts) == 'table' then seen = cfg.parts end
    if type(seen) == 'table' then for _ in pairs(seen) do n = n + 1 end end
    notes[#notes + 1] = from .. '=' .. n
  end

  -- THE PER-VEHICLE STORE FIRST, pinned to this vehicle id. partmgmt answers
  -- about whichever car is current and gave one untouched car two alternating
  -- digests, so a whitelisted car was refused on the other answer.
  if core_vehicle_manager and core_vehicle_manager.getVehicleData and vid then
    offered = offered + 1
    local ok, data = pcall(core_vehicle_manager.getVehicleData, vid)
    if ok and type(data) == 'table' then take(data.config, 'vehicleData') end
    note('vehData', ok, type(data) == 'table' and data.config or data)
  else
    notes[#notes + 1] = 'vehData=absent'
  end

  -- Fallback: on a build with an empty per-vehicle store it is the only source.
  -- Named in the log, so a wandering signature can be recognised.
  if core_vehicle_partmgmt and core_vehicle_partmgmt.getConfig then
    offered = offered + 1
    local ok, cfg = pcall(core_vehicle_partmgmt.getConfig)
    if ok then take(cfg, 'partmgmt') end
    note('partmgmt', ok, cfg)
  else
    notes[#notes + 1] = 'partmgmt=absent'
  end

  -- EACH SOURCE FOR WHAT IT IS GOOD AT: tuning always from the car (it reports
  -- a re-tune live, and no parts), parts always from the config. Preferring
  -- either "when available" changes a signature's shape under a stored entry.
  local pd, vd = nil, nil
  if garage.vehParts and garage.vehParts.vid == vid and garage.vehParts.pd then
    pd, vd = garage.vehParts.pd, garage.vehParts.vd
    notes[#notes + 1] = 'car=' .. (pd:match('^(%d+)') or '?')
  else
    notes[#notes + 1] = 'car=' .. (garage.vehProbe or 'none')
  end

  -- The car never supplies the parts: '0:0:0:0' is cleared here so a real parts
  -- list below can fill it.
  if pd == '0:0:0:0' then pd = nil end

  -- A parts table read here is digested exactly as the car does it, so both
  -- routes produce one signature shape.
  if not pd and next(parts) ~= nil then
    pd, vd = digestOf(parts, true), digestOf(vars)
  end

  -- The spawn config, read and digested ONCE per car: it can be tens of KB.
  local function readSpawnConfig()
    local raw = nil
    pcall(function () raw = veh:getField('partConfig', 0) end)

    -- THE PARTS CAUGHT AT SPAWN CAN BE OLDER THAN THE CAR: with no edit event,
    -- an inline partConfig proves a rebuild, so the caught parts are dropped.
    local key = tostring(vid)
    if type(raw) == 'string' and raw ~= '' and not raw:match('%.pc$')
        and garage.spawnParts[key] and not garage.editPc[key] then
      garage.spawnParts[key] = nil
      garage.mpDropped[key] = true
      log('W', 'raceManager', 'The parts caught at spawn are older than this '
        .. 'car (its configuration is now inline, ' .. #raw .. ' bytes) and '
        .. 'BeamMP announced no edit, so they are dropped rather than left to '
        .. 'answer for a build they no longer describe')
    end

    -- BeamMP's record first: the only source for a car from a saved config.
    local mpParts, mpWhy = partsFromMP(vid)
    if mpParts then
      local c = 0
      for _ in pairs(mpParts) do c = c + 1 end
      local freed, n = {}, 0
      for slot in pairs(mpParts) do
        if isCosmeticSlot(slot) then
          n = n + 1
          if n <= 12 then freed[#freed + 1] = slot end
        end
      end
      garage.pcCache = {
        vid = vid, digest = '-', len = 0,
        parts = digestOf(mpParts, true), count = c, from = 'mp',
      }
      log('I', 'raceManager', 'Read ' .. c .. ' parts from the BeamMP spawn '
        .. 'record (' .. tostring(mpWhy) .. '); ' .. n .. ' left free as '
        .. 'livery: ' .. (n > 0 and table.concat(freed, ' ') or 'NONE'))
      return
    end

    -- BeamMP's vehicle record carries no configuration (only the spawn EVENT
    -- does); kept, guarded, in case a future build keeps it.
    log('D', 'raceManager', 'BeamMP spawn record has no configuration ('
      .. tostring(mpWhy) .. '); using the spawn configuration instead')

    -- NO FALLING BACK ACROSS SOURCES: the tree enumerates different slots than
    -- the spawn record, so the digest would move on a respray and the car be
    -- removed. Declare nothing instead (never an offender), cached as a refusal
    -- so an inline configuration is not re-read every poll.
    if garage.mpDropped[key] then
      garage.pcCache = { vid = vid, digest = '-', len = 0, parts = nil,
                         count = 0, from = 'dropped' }
      log('W', 'raceManager', 'This car was known through the BeamMP spawn '
        .. 'event and that answer is now stale, so it is UNJUDGED until it '
        .. 'respawns rather than being re-identified from a source that '
        .. 'enumerates different slots')
      return
    end

    if type(raw) ~= 'string' or raw == '' then
      -- NOT CACHED: a car one frame old has no configuration yet. Caching the
      -- miss blocked that vehicle permanently.
      garage.pcCache = nil
    else
      local fromCfg = partsFromConfigString(raw)
      garage.pcCache = {
        vid = vid, digest = digestText(raw), len = #raw,
        parts = fromCfg and digestOf(fromCfg, true) or nil,
        count = fromCfg and (function ()
          local c = 0
          for _ in pairs(fromCfg) do c = c + 1 end
          return c
        end)() or 0,
        from = 'tree',
      }
      if fromCfg then
        -- Name the slots the livery filter freed: if the paint slot is not
        -- listed, it is not called what this code thinks.
        local freed, n = {}, 0
        for slot in pairs(fromCfg) do
          if isCosmeticSlot(slot) then
            n = n + 1
            if n <= 12 then freed[#freed + 1] = slot end
          end
        end
        log('I', 'raceManager', 'Read ' .. garage.pcCache.count
          .. ' parts out of the spawn configuration; ' .. n
          .. ' left free as livery: ' .. (n > 0 and table.concat(freed, ' ')
            or 'NONE -- a paint or plate change will be treated as a part'))
      else
        -- Not silent: an empty parts digest matches every car, so log why.
        log('W', 'raceManager', 'Could not read parts out of the spawn '
          .. 'configuration (' .. #raw .. ' bytes), and BeamMP had none either ('
          .. tostring(mpWhy) .. ') -- the Parts lock has nothing to compare. '
          .. 'It begins: ' .. raw:sub(1, 120))
      end
    end
  end
  if not (garage.pcCache and garage.pcCache.vid == vid) then readSpawnConfig() end
  notes[#notes + 1] = 'pc=' .. (garage.pcCache and garage.pcCache.len > 0 and garage.pcCache.len or 'none')
    .. ((garage.pcCache and garage.pcCache.parts) and ('/' .. garage.pcCache.count .. 'p') or '')

  local detail = ' [' .. table.concat(notes, ', ') .. ']'

  -- No source at all is a different failure from every source being empty:
  -- "try again" would be wrong advice.
  if offered == 0 then
    log('E', 'raceManager', 'No vehicle configuration source on this build')
    return nil, 'This game build exposes no vehicle configuration to read' .. detail
  end

  -- The spawn config is a FALLBACK: a spawn-time snapshot that outranked the
  -- live tree hid a part swapped afterwards. Only used when the tree is unread.
  if not pd and garage.pcCache and garage.pcCache.parts then
    pd = garage.pcCache.parts
  end

  -- BOTH HALVES OR NEITHER, and '0:0:0:0' is not a parts digest. The parts
  -- arrive first and the tuning a moment later, so declaring early produced two
  -- signatures for one untouched car, and an approved car was removed. Declare
  -- nothing until both are real: no declaration is "no verdict", never an
  -- offender.
  if pd == '0:0:0:0' then pd = nil end

  if not pd or not vd then
    -- Ask the car to report, so the next press has something to read.
    requestVehicleParts(veh, userAsked)
    -- Silent: the two-second poll runs this too, and logging buried the
    -- vehicle-side answers. The caller tells a person who pressed something.
    return nil, 'Reading the vehicle, press again in a moment' .. detail
  end

  -- partsSig is Parts mode, which promises free tuning: the parts digest and
  -- nothing a re-tune can move. The byte layout matches entries already on disk.
  local partsSig = 'model=' .. model .. '|pd=' .. pd
  -- STRICT IS PARTS PLUS TUNING, NOTHING ELSE. A hash of the raw partConfig
  -- (which includes livery) made Strict block paint and plates.
  local sig = partsSig .. '|vd=' .. (vd or '0:0:0:0')
  source = source or 'digest'
  configName = configName or nil
  return {
    model    = model,
    label    = configName and (model .. ' - ' .. configName) or model,
    partsSig = partsSig,
    sig      = sig,
    vid      = vid,
    -- Which source answered, for the log.
    source   = source,
    -- The saved config, for the log and a client that has the same file.
    pc       = configPc,
    -- What the car IS: the only field another machine can build it from.
    cfg      = spawnCfg,
  }
end

-- A SIGNATURE HAS TO HOLD STILL BEFORE ANYBODY IS JUDGED ON IT. Every source
-- (spawn config parts, the car's tuning, BeamMP's record) reads empty for a
-- moment after a car appears, and each transition is a new signature the server
-- would refuse. So nothing is judged until it repeats SETTLE_POLLS polls
-- running; meanwhile nothing is declared, which is never an offender.

-- The current signature once it has stopped moving, else nil and a reason.
local function settledConfig(userAsked)
  local cfg, why = localVehicleConfig(userAsked)
  if not cfg then
    garage.settleSig, garage.settleCount = nil, 0
    return nil, why
  end
  if cfg.sig == garage.settleSig then
    garage.settleCount = garage.settleCount + 1
  else
    garage.settleSig, garage.settleCount = cfg.sig, 1
  end
  if garage.settleCount < garage.SETTLE_POLLS then
    return nil, 'Reading the vehicle, press again in a moment [settling '
      .. garage.settleCount .. '/' .. garage.SETTLE_POLLS .. ']'
  end
  return cfg
end

-- Last signature declared to the server, so the poll only talks on a change.
local lastReportedSig = nil
local configCheckLeft = 0

-- Exposed for tests/garage_test.lua: the digest decides whether a car may race.
function M.digestForTest(t, skipCosmetic) return digestOf(t, skipCosmetic) end

-- THE CAR'S ANSWER: two digests, called by name from the vehicle VM. Anything
-- not shaped like four colon-separated numbers is discarded.
function M.onVehicleDigest(partsDigest, varsDigest)
  local function clean(d)
    d = tostring(d or '')
    return d:match('^%d+:%d+:%d+:%d+$') and d or nil
  end
  local pd, vd = clean(partsDigest), clean(varsDigest)
  if not pd then return end
  local veh = ownVehicle()
  local before = garage.vehParts and garage.vehParts.pd
  garage.vehParts = {
    vid = veh and vehicleId(veh),
    pd  = pd,
    vd  = vd or '0:0:0:0',
  }
  garage.vehProbe = 'digest'
  -- A car that answers keeps its budget, so a part change shows up.
  garage.probesLeft = 3
  if before ~= pd then
    log('I', 'raceManager', 'Vehicle build digest: ' .. pd
      .. (before and (' (was ' .. before .. ')') or ''))
    -- The server holds the OLD build: re-declare now.
    lastReportedSig = nil
  end
end

function M.onVehicleProbe(status)
  garage.vehProbe = tostring(status or '?')
  log('I', 'raceManager', 'Vehicle probe: ' .. garage.vehProbe)
end

-- Retained entry point: a queued call from an older client build must not land
-- on a nil. Stores exactly what onVehicleDigest does, through digestOf.
function M.onVehicleParts(cfg)
  if type(cfg) ~= 'table' or type(cfg.parts) ~= 'table' then return end
  if next(cfg.parts) == nil then return end      -- still nothing: keep waiting
  M.onVehicleDigest(digestOf(cfg.parts, true), digestOf(cfg.vars))
end

local function reportVehicleConfig(force)
  if not inMultiplayer() then return end
  local cfg = settledConfig()
  if not cfg then return end
  -- Keyed on the FULL signature: the client is not told the mode, and an admin
  -- may switch to strict mid-evening.
  if not force and cfg.sig == lastReportedSig then return end
  lastReportedSig = cfg.sig
  -- Logged on every CHANGE, with WHAT MOVED: parts moving on a paint change is a
  -- missed livery slot; nothing moving while refused is a stale garage entry.
  local moved = 'first'
  if garage.lastDeclared then
    local wasP, nowP = garage.lastDeclared:match('|pd=([^|]*)'), cfg.sig:match('|pd=([^|]*)')
    local wasV, nowV = garage.lastDeclared:match('|vd=([^|]*)'), cfg.sig:match('|vd=([^|]*)')
    local bits = {}
    if wasP ~= nowP then bits[#bits + 1] = 'PARTS' end
    if wasV ~= nowV then bits[#bits + 1] = 'TUNING' end
    moved = #bits > 0 and table.concat(bits, '+') or 'nothing'
  end
  garage.lastDeclared = cfg.sig
  log('I', 'raceManager', 'Declared to the server [' .. tostring(cfg.source)
    .. ', changed: ' .. moved .. ']: ' .. tostring(cfg.sig))
  TriggerServerEvent('RM_VehicleConfig', jsonEncode({
    vid = cfg.vid, model = cfg.model, label = cfg.label,
    sig = cfg.sig, partsSig = cfg.partsSig,
    game = gameVersion(),
  }))
end

-- A car appeared: re-declare it shortly, not on this frame (its parts are not
-- loaded yet). lastReportedSig is cleared so a respawn counts as a change.
local function armVehicleConfigReport()
  lastReportedSig = nil
  configCheckLeft = 1.0
  -- Everything cached belongs to the car that went away; ids get reused.
  garage.vehParts = nil
  garage.pcCache = nil
  garage.settleSig, garage.settleCount = nil, 0
  -- A fresh question budget per car.
  garage.probesLeft = 3
  -- Not asked here: a part change rebuilds the vehicle and can fire this more
  -- than once; the poll asks a second later, when the car can answer.
  garage.probeLeft = 1.0
end

-- Polls the configuration on a slow timer: no single reliable GE event covers
-- spawns, swaps and re-tunes across BeamNG versions.
local function vehicleConfigUpdate(dt)
  if not inMultiplayer() then return end
  -- Installed from the poll: MPVehicleGE may not exist at load. No-op once hooked.
  watchMPSpawns()
  if garage.probeLeft > 0 then garage.probeLeft = garage.probeLeft - dt end
  configCheckLeft = configCheckLeft - dt
  if configCheckLeft > 0 then return end
  configCheckLeft = 2.0
  reportVehicleConfig(false)
end

-- The game's own vehicle selector, as its E key opens it (core_vehicles picks
-- the new or old menu). KEPT: the old menu's hook, for a build without it.
function M.openVehicleSelector()
  if core_vehicles and type(core_vehicles.openSelectorUI) == 'function'
     and pcall(core_vehicles.openSelectorUI) then
    return
  end
  guihooks.trigger('MenuOpenModule', 'vehicleselect')
end

-- Admin action: capture the car being driven right now and add it to the
-- server's Garage List.
function M.whitelistCurrentVehicle()
  if not inMultiplayer() then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'The Garage List needs a BeamMP server' })
    return
  end
  -- userAsked: may question the car past the poll's budget. Settled too, or the
  -- entry stops matching the car a second later.
  local cfg, why = settledConfig(true)
  if not cfg then
    guihooks.trigger('RaceManagerEditorMsg', { msg = why or 'Get in a vehicle first' })
    -- Logged per press, not per poll.
    log('W', 'raceManager', 'Whitelist refused: ' .. tostring(why))
    return
  end
  -- The car travels with the capture. The server stores it but never puts it on
  -- the state broadcast (garage.snapshot ships a flag).
  TriggerServerEvent('RM_WhitelistVehicle', jsonEncode({
    model = cfg.model, label = cfg.label,
    sig = cfg.sig, partsSig = cfg.partsSig, game = gameVersion(),
    pc = cfg.pc, cfg = cfg.cfg,
  }))
  if type(cfg.cfg) ~= 'table' then
    -- Said out loud: without parts only the capturing admin can spawn it.
    log('W', 'raceManager', 'Whitelisted without a spawnable configuration: '
      .. 'drivers on other machines cannot take this car')
  else
    -- The paint layers are counted: a silent empty read cost the colour once.
    local layers = type(cfg.cfg.paints) == 'table' and #cfg.cfg.paints or 0
    log('I', 'raceManager', 'Captured configuration: '
      .. tostring(cfg.cfg.parts and (function ()
           local n = 0
           for _ in pairs(cfg.cfg.parts) do n = n + 1 end
           return n
         end)() or 0) .. ' parts, ' .. layers .. ' paint layer(s)')
    if layers == 0 then
      log('W', 'raceManager', 'No paint could be read off this car, so the entry '
        .. 'will spawn in the model default colour. Run '
        .. 'raceManager.diagnoseVehicleConfig() to see which colour fields this '
        .. 'build exposes')
    end
  end
  -- The captured signature in full, beside the "Declared to the server" lines:
  -- same string means the list is at fault, a different one shows which half.
  log('I', 'raceManager', 'Whitelisting current vehicle: ' .. cfg.label
    .. ' (read from ' .. tostring(cfg.source) .. ')')
  garage.lastCaptured = cfg.sig
  log('I', 'raceManager', 'Captured signature: ' .. tostring(cfg.sig))
end

-- Console diagnosis for a refused Whitelist: raceManager.diagnoseVehicleConfig()
-- Prints what every configuration source answers, which the panel cannot.
function M.diagnoseVehicleConfig()
  local function line(s) log('I', 'raceManager', s); print('[PhoenixRM] ' .. s) end
  local function describe(cfg)
    if type(cfg) ~= 'table' then return 'not a table (' .. type(cfg) .. ')' end
    local np, nv = 0, 0
    if type(cfg.parts) == 'table' then for _ in pairs(cfg.parts) do np = np + 1 end end
    if type(cfg.vars)  == 'table' then for _ in pairs(cfg.vars)  do nv = nv + 1 end end
    return np .. ' parts, ' .. nv .. ' vars, name=' .. tostring(configDisplayName(cfg))
  end

  line('--- vehicle configuration diagnosis ---')
  line('multiplayer: ' .. tostring(inMultiplayer()))
  local veh = ownVehicle()
  line('ownVehicle: ' .. (veh and 'yes' or 'NO -- nothing to read'))
  local attached = playerVehicle()
  line('attached vehicle id: ' .. tostring(attached and vehicleId(attached))
    .. ', own vehicle id: ' .. tostring(veh and vehicleId(veh)))

  if core_vehicle_partmgmt and core_vehicle_partmgmt.getConfig then
    local ok, cfg = pcall(core_vehicle_partmgmt.getConfig)
    line('core_vehicle_partmgmt.getConfig: ' .. (ok and describe(cfg)
      or ('RAISED: ' .. tostring(cfg))))
  else
    line('core_vehicle_partmgmt.getConfig: ABSENT on this build')
  end

  local vid = veh and vehicleId(veh)
  if core_vehicle_manager and core_vehicle_manager.getVehicleData then
    if vid then
      local ok, data = pcall(core_vehicle_manager.getVehicleData, vid)
      line('core_vehicle_manager.getVehicleData(' .. tostring(vid) .. '): '
        .. (ok and (type(data) == 'table' and describe(data.config)
                    or 'not a table (' .. type(data) .. ')')
            or ('RAISED: ' .. tostring(data))))
    else
      line('core_vehicle_manager.getVehicleData: no vehicle id to ask about')
    end
  else
    line('core_vehicle_manager.getVehicleData: ABSENT on this build')
  end

  local cfg, why = localVehicleConfig()
  if cfg then
    line('RESOLVED via ' .. tostring(cfg.source) .. ': ' .. cfg.label)
    line('signature: ' .. cfg.sig:sub(1, 200))
  else
    line('REFUSED: ' .. tostring(why))
  end

  -- The source that answered for the parts.
  local pcc = garage.pcCache
  -- The colour, field by field: an absent field and a rejected read look the
  -- same from the panel.
  do
    local bits = {}
    for _, paintField in ipairs({ 'color', 'colorPalette0', 'colorPalette1' }) do
      local got = nil
      pcall(function ()
        local c = veh and veh[paintField]
        got = (type(c) == 'nil') and 'absent' or (type(c.x) == 'number' and 'ok' or ('no .x (' .. type(c) .. ')'))
      end)
      bits[#bits + 1] = paintField .. '=' .. tostring(got or 'raised')
    end
    local paints = garage.paintsFrom(veh)
    line('paint: ' .. (paints and (#paints .. ' layer(s)') or 'NONE -- the car will '
      .. 'spawn in the model default colour') .. '  [' .. table.concat(bits, ', ') .. ']')
    line('  createVehiclePaint: ' .. type(createVehiclePaint)
      .. ', stringToTable: ' .. type(stringToTable))
  end
  line('spawn config: ' .. tostring(pcc and pcc.from or 'none')
    .. ', ' .. tostring(pcc and pcc.count or 0) .. ' parts')
  line('--- end ---')
end

-- This client's results copies, inside BeamNG's user folder: exploreFolder
-- refuses anything outside the virtual filesystem. On M for the locals ceiling.
M.RESULTS_LOCAL_DIR = 'settings/raceManager/results'
-- The server never sends over 60000 bytes (MAX_RESULTS_PUSH), so anything
-- bigger is not a results file and does not reach the disk.
M.RESULTS_LOCAL_MAX = 65536

-- A copy of the results for an admin who is not the server owner, sent while
-- the server's Save results is on for admins' PCs.
function M.onResultsFile(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local text = tostring(data.text or '')
  if text == '' then return end
  if #text > M.RESULTS_LOCAL_MAX then
    log('W', 'raceManager', 'Results copy refused: ' .. #text .. ' bytes')
    pushNotice('session', 'Results too large to copy to this PC')
    return
  end
  -- ONLY THE SHAPE THE SERVER WRITES, else a name of our own. This is the folder
  -- My Results opens in Explorer, which hides known extensions, and Clear My
  -- Results deletes .txt only: a results.txt.cmd from a server would sit there.
  -- The .json beside it is the same session for the League Manager (the
  -- server's prlm.lua), sent only by a server linked to a league.
  local name = tostring(data.name or '')
  local ext = name:match('%.json$') and '.json' or '.txt'
  if #name > 64 or not name:match('^[A-Za-z_]*results_[%d_%-]+%' .. ext .. '$') then
    name = 'results_' .. os.date('%Y-%m-%d_%H-%M-%S') .. ext
    log('W', 'raceManager', 'Results copy: unexpected file name from the server, saved as ' .. name)
  end

  if FS and FS.directoryCreate then pcall(function () FS:directoryCreate(M.RESULTS_LOCAL_DIR, true) end) end
  local path = M.RESULTS_LOCAL_DIR .. '/' .. name
  local wrote = false
  if type(writeFile) == 'function' then
    -- writeFile RETURNS nil on failure rather than raising: pcall alone reads
    -- every failed write as saved.
    local called, done = pcall(writeFile, path, text)
    wrote = called and done == true
  else
    local f = io.open(path, 'w')
    if f then f:write(text); f:close(); wrote = true end
  end
  if not wrote then
    log('W', 'raceManager', 'Could not write a local results copy to ' .. path)
    pushNotice('session', 'Could not save your results copy on this PC')
    return
  end
  log('I', 'raceManager', 'Results saved locally: ' .. path .. ' (' .. #text .. ' bytes)')
  -- One notice for the pair: the text copy says it.
  if ext == '.txt' then pushNotice('session', 'Results saved to your own copy: ' .. name) end
end

-- Open this client's results folder (inside BeamNG's files, so it can).
function M.openLocalResults()
  if FS and FS.directoryCreate then pcall(function () FS:directoryCreate(M.RESULTS_LOCAL_DIR, true) end) end
  local real = nil
  if FS and FS.getFileRealPath then
    local okR, r = pcall(function () return FS:getFileRealPath(M.RESULTS_LOCAL_DIR) end)
    if okR then real = r end
  end
  if Engine and Engine.Platform and Engine.Platform.exploreFolder then
    pcall(Engine.Platform.exploreFolder, '/' .. M.RESULTS_LOCAL_DIR .. '/')
  end
  log('I', 'raceManager', 'Local results folder: ' .. tostring(real or M.RESULTS_LOCAL_DIR))
  pushNotice('session', 'Your results copies: ' .. tostring(real or M.RESULTS_LOCAL_DIR))
end

-- Delete THIS PC's results copies, and nothing else: the server's record is
-- untouched, so this needs no admin. Depth 0, *.txt and the League Manager's
-- *.json beside them, only.
function M.clearLocalResults()
  if not (FS and FS.findFiles and FS.removeFile) then
    pushNotice('session', 'This build has no file access, so the copies cannot be removed')
    log('W', 'raceManager', 'clearLocalResults: FS:findFiles/removeFile unavailable')
    return
  end
  local okList, files = pcall(function ()
    local all = {}
    for _, pattern in ipairs({ '*.txt', '*.json' }) do
      for _, path in pairs(FS:findFiles(M.RESULTS_LOCAL_DIR, pattern, 0, false, false) or {}) do
        all[#all + 1] = path
      end
    end
    return all
  end)
  if not okList or type(files) ~= 'table' then
    pushNotice('session', 'Could not read your results folder')
    log('W', 'raceManager', 'clearLocalResults: findFiles failed: ' .. tostring(files))
    return
  end
  -- pairs and a counter: the list from C is not promised to be hole-free, and
  -- ipairs would stop at a hole and leave files behind.
  local found, removed = 0, 0
  for _, path in pairs(files) do
    found = found + 1
    if pcall(function () FS:removeFile(path) end) then removed = removed + 1 end
  end
  log('I', 'raceManager', 'Local results cleared: ' .. removed .. ' of ' .. found .. ' file(s)')
  -- Counted, not assumed.
  if found == 0 then
    pushNotice('session', 'You had no saved results copies to clear')
  elseif removed == found then
    pushNotice('session', 'Your results copies cleared: ' .. removed
      .. ' file' .. (removed == 1 and '' or 's') .. ' removed from this PC')
  else
    pushNotice('session', 'Cleared ' .. removed .. ' of ' .. found
      .. ' results copies: the rest could not be deleted')
  end
end

-- The server's results folder is SHOWN, not opened: exploreFolder fails
-- internally (no raise) for a path outside the virtual filesystem.
function M.openResultsFolder(path)
  path = tostring(path or '')
  if path == '' then
    pushNotice('session', 'The server did not report where its results are kept')
    return
  end
  log('I', 'raceManager', 'Results folder: ' .. path)
  pushNotice('session', 'Results are on the server at: ' .. path)
end

function M.clearGarage()
  if inMultiplayer() then TriggerServerEvent('RM_ClearGarage', '') end
end

function M.removeGarageEntry(index)
  index = math.floor(tonumber(index) or 0)
  if index < 1 then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_RemoveGarageEntry', jsonEncode({ index = index }))
  end
end

function M.setGarageEnforce(enabled)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetGarageEnforce', jsonEncode({ enabled = enabled and true or false }))
  end
end

-- How much of a car the server matches: 'model' (the model alone; parts and
-- tuning free), 'parts' (tuning and paint free) or 'strict' (parts plus tuning).
function M.setGarageMode(mode)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetGarageMode', jsonEncode({ mode = tostring(mode or '') }))
  end
end

-- An entry's class. Empty clears it.
function M.setGarageClass(index, class)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetGarageClass', jsonEncode({
      index = math.floor(tonumber(index) or 0),
      class = tostring(class or ''),
    }))
  end
end

-- The Garage List, sent on its own when it changes.
function M.onGarage(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  if not fromCurrentServer(data) then return end
  guihooks.trigger('RaceManagerGarage', data)
end

-- A Garage List entry's display name. Empty shows the captured label again.
-- `was` is the name on screen, so the server can refuse if the list moved.
function M.setGarageName(index, name, was)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetGarageName', jsonEncode({
      index = math.floor(tonumber(index) or 0),
      name = tostring(name or ''), was = tostring(was or ''),
    }))
  end
end

-- TAKE A CAR OFF THE GARAGE LIST (anyone may). Asked for by index; the server
-- sends the car back on RM_GarageCar. The parts never ride the state broadcast,
-- which carries the list three times a second.
function M.takeGarageCar(index, replace)
  index = math.floor(tonumber(index) or 0)
  if index < 1 then return end
  if not inMultiplayer() then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'The Garage List needs a BeamMP server' })
    return
  end
  if not (core_vehicles and core_vehicles.replaceVehicle and core_vehicles.spawnNewVehicle) then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'This game build cannot spawn a vehicle' })
    return
  end
  -- Swap or add is a local question, so it is remembered rather than sent.
  garage.takeReplace = (replace == true or replace == 1)
  TriggerServerEvent('RM_TakeGarageCar', jsonEncode({ index = index }))
end

-- The server's answer: one entry with its car. `cfg` (parts and tuning) builds
-- it anywhere; `pc` is the fallback for older entries and spawns the model
-- default on a machine without the file.
local function onGarageCar(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  if not fromCurrentServer(data) then return end
  if type(data.message) == 'string' and data.message ~= '' then
    guihooks.trigger('RaceManagerEditorMsg', { msg = data.message })
    return
  end
  local model = tostring(data.model or '')
  if model == '' then return end

  -- Encoded or already decoded, depending on the BeamMP build.
  local config, fromParts = nil, false
  local raw = data.cfg
  if type(raw) == 'string' and raw ~= '' then
    local okC, decoded = pcall(jsonDecode, raw)
    raw = okC and decoded or nil
  end
  if type(raw) == 'table' and type(raw.parts) == 'table' then
    config, fromParts = raw, true
  end
  if not config and type(data.pc) == 'string' and data.pc ~= '' then
    config = data.pc
  end
  if not config then
    guihooks.trigger('RaceManagerEditorMsg',
      { msg = 'That garage entry has no configuration to spawn' })
    return
  end

  -- THE PAINT GOES IN THE OPTIONS: spawn.setVehicleObject reads options.paint,
  -- paint2 and paint3 and never the config's paints.
  local opts = { config = config }
  if type(config) == 'table' and type(config.paints) == 'table' then
    opts.paint  = config.paints[1]
    opts.paint2 = config.paints[2]
    opts.paint3 = config.paints[3]
  end
  local replace = garage.takeReplace == true
  local spawned, err = pcall(function ()
    if replace then
      core_vehicles.replaceVehicle(model, opts)
    else
      core_vehicles.spawnNewVehicle(model, opts)
    end
  end)
  if not spawned then
    log('E', 'raceManager', 'Could not take garage car ' .. model .. ': ' .. tostring(err))
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'The game refused that spawn' })
    return
  end
  log('I', 'raceManager', (replace and 'Replaced with ' or 'Spawned ') .. model
    .. ' from ' .. (fromParts and 'its stored parts' or ('the saved file ' .. tostring(config))))
  if not fromParts then
    -- A missing file spawns a stock car, which looks like the wrong car.
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'That entry predates stored parts: '
      .. 'if this is not the right car, an admin should re-capture it' })
  end
  garage.unstickUi()
  -- The new car re-declares itself through the config poll.
end

-- A GAMEPAD THAT ONLY HAS PEDALS. Joining a server, the UI router's "play"
-- transition can time out (route_mounted_not_acknowledged), leaving UINav with
-- the pad: only the triggers reach the car. The vehicle selector ends with
-- navigate("play"), which fixes it; a garage spawn does the same, but only when
-- the router is stuck, since navigating a healthy UI bounces what is open.
function garage.unstickUi()
  if not garage.uiPlayStuck then return end
  local router = extensions and extensions.ui_router
  if not (router and router.navigate) then return end
  garage.uiPlayStuck = false
  local ok = pcall(router.navigate, 'play')
  log('I', 'raceManager', 'UI was stuck short of "play" after joining; re-entered it'
    .. (ok and '' or ' (navigate threw)'))
end

-- Router hooks. A timed-out "play" marks the UI stuck; any transition that
-- commits afterwards means it is not. The commit hook fires before the mount
-- ack, so the timeout that follows it still lands last and wins.
function M.routeChangeCancelled(payload)
  local to = type(payload) == 'table' and payload.toRoute
  if type(to) == 'table' and to.name == 'play'
     and payload.reason ~= 'navigation_replaced' then
    garage.uiPlayStuck = true
  end
end

function M.onAfterRouteChange()
  garage.uiPlayStuck = false
end

-- Named garage sets: one click restores a series' approved list. The server
-- owns the naming rules.
function M.saveGarageSet(name)
  if inMultiplayer() then
    TriggerServerEvent('RM_SaveGarageSet', jsonEncode({ name = tostring(name or '') }))
  end
end

-- `append` MERGES the set into the list (a multi-class night). The server owns
-- matching modes, duplicates and the cap.
function M.loadGarageSet(name, append)
  if inMultiplayer() then
    TriggerServerEvent('RM_LoadGarageSet', jsonEncode({
      name = tostring(name or ''), append = append == true,
    }))
  end
end

function M.deleteGarageSet(name)
  if inMultiplayer() then
    TriggerServerEvent('RM_DeleteGarageSet', jsonEncode({ name = tostring(name or '') }))
  end
end

-- Saved rulesets: op is save, load, delete or defaults. The server owns the
-- names and every refusal.
function M.rulesetAction(op, name)
  if inMultiplayer() then
    TriggerServerEvent('RM_Rules', jsonEncode({ op = tostring(op or ''), name = tostring(name or '') }))
  end
end

-- The server ordered this client to drop a refused car. The server cannot:
-- MP.RemoveVehicle wants BeamMP's own vehicle id, not veh:getID(). Not
-- removeLocalVehicle(), which would respawn the car at session end.
local function deleteOwnVehicleNow()
  local veh = ownVehicle()
  if not veh then return false end
  local attached = playerVehicle()
  -- removeCurrent deletes the ATTACHED car, so only once it is known to be ours.
  if core_vehicles and core_vehicles.removeCurrent
      and attached and vehicleId(attached) == vehicleId(veh) then
    if pcall(core_vehicles.removeCurrent) then return true end
  end
  return pcall(function () veh:delete() end)
end

-- ===========================================================================
-- Vehicle reset control & forced spectating (Module 1)
-- ===========================================================================
-- The reset allowance is the server's rule but only the client sees a reset.
-- Past the allowance a reset is BLOCKED by putting the car straight back.

-- The car removed by removeLocalVehicle, to put back at session end.
local removedVehicle = nil   -- { model, config, pos, rot }

-- Everything needed to put this exact car back.
local function captureVehicleSnapshot()
  local veh = ownVehicle()
  if not veh then return nil end
  local snap = {}
  pcall(function () snap.model = tostring(veh:getJBeamFilename()) end)
  pcall(function ()
    local pos = veh:getPosition()
    snap.pos = vec3(pos.x, pos.y, pos.z)
  end)
  pcall(function ()
    local rot = veh:getRotation()
    snap.rot = quat(rot.x, rot.y, rot.z, rot.w)
  end)
  if core_vehicle_partmgmt and core_vehicle_partmgmt.getConfig then
    local ok, cfg = pcall(core_vehicle_partmgmt.getConfig)
    if ok and type(cfg) == 'table' then snap.config = cfg end
  end
  -- The grid slot, recorded now: the 'finished' phase clears gridSlot before
  -- the release, and the respawn would otherwise land the field on the line.
  snap.slot = session.gridSlot
  if not snap.model then return nil end
  return snap
end

-- DELIBERATELY UNREACHABLE, AND DELIBERATELY KEPT. Finishing a race ghosts the
-- car in place now, so nothing sets `removedVehicle`; releaseSpectator guards
-- the respawn branch on it, so the subsystem is inert. It is the way back if
-- ghosting (obj:setGhostEnabled) is ever lost to a game update. Never for a
-- derby: deleting in BeamMP deletes the car for every client.
local function removeLocalVehicle()
  local veh = ownVehicle()
  if not veh then return end
  removedVehicle = captureVehicleSnapshot() or removedVehicle
  local attached = playerVehicle()
  if core_vehicles and core_vehicles.removeCurrent
      and attached and vehicleId(attached) == vehicleId(veh) then
    if pcall(core_vehicles.removeCurrent) then return end
  end
  pcall(function () veh:delete() end)
end

-- Put this client back on its OWN car (after a placement the game picks one
-- arbitrarily). Switches the vehicle, never the camera mode.
local function bindCameraToOwnVehicle()
  local veh = ownVehicle()
  if not veh then return false end
  local bound = false
  if be and be.enterVehicle then
    bound = pcall(function () be:enterVehicle(0, veh) end)
  end
  log('I', 'raceManager', 'Attached to own vehicle ' .. tostring(vehicleId(veh))
    .. (bound and '' or ' (enterVehicle unavailable)'))
  return true
end

-- Forward declarations: the respawn needs both, defined with the placement code.
local headingRot
local placeOnStartPosition

local function respawnRemovedVehicle()
  local snap = removedVehicle
  if not snap or not snap.model then return false end
  -- OWN car, not the attached one, which may be a rival's.
  if ownVehicle() then
    removedVehicle = nil
    return false
  end
  removedVehicle = nil
  local opts = { config = snap.config }
  if snap.pos then opts.pos = snap.pos end
  if snap.rot then opts.rot = snap.rot end
  -- SPAWN ON A GRID SLOT: cars removed at the line respawned interpenetrated and
  -- welded. Our slot, then any slot, then the snapshot. Position only:
  -- headingRot's half-turn is right for setPositionRotation and wrong for
  -- spawnNewVehicle, so placeOnStartPosition turns it afterwards.
  local slot = snap.slot or session.gridSlot
  local list = gridList()
  local sp = slot and list[slot]
  if not (type(sp) == 'table' and sp.x) then sp = list[1] end
  if type(sp) == 'table' and sp.x and sp.y and sp.z then
    opts.pos = vec3(sp.x, sp.y, sp.z)
    opts.rot = nil          -- set below, by the call that knows the convention
    log('I', 'raceManager', 'Respawning on grid slot ' .. tostring(slot or 1)
      .. ' rather than where the car was removed')
  else
    -- Say so: a car back in the wrong place with nothing logged is undiagnosable.
    log('W', 'raceManager', 'Respawning where the car was removed: no start '
      .. 'position to use (slot=' .. tostring(slot) .. ', grid has '
      .. tostring(#list) .. ' placed)')
  end
  local spawned = false
  if core_vehicles and core_vehicles.spawnNewVehicle then
    spawned = pcall(core_vehicles.spawnNewVehicle, snap.model, opts)
  end
  if not spawned and core_vehicles and core_vehicles.replaceVehicle then
    spawned = pcall(core_vehicles.replaceVehicle, snap.model, opts)
  end
  if spawned then
    -- Not placed here: the spawn is asynchronous and the car does not exist yet.
    -- The placement scheduler places it after a grace (releaseSpectator).
    log('I', 'raceManager', 'Respawned ' .. tostring(snap.model) .. ' after the session ended')
  else
    -- Keep the snapshot for another attempt: it is the only record of the car.
    removedVehicle = snap
    log('W', 'raceManager', 'Could not respawn ' .. tostring(snap.model)
      .. ' automatically: spawn a vehicle manually')
  end
  return spawned
end



-- ---------------------------------------------------------------------------
-- Being out of a session: freeze the INPUT, never the existence
-- ---------------------------------------------------------------------------
-- The car stays where it is and only DRIVING it is blocked: deleting it removed
-- it for every BeamMP client, and respawning a field welded cars together. The
-- camera is the driver's own.
local spectate = {
  -- Every input that drives a car, NOT the vehicle-switch actions: tabbing
  -- between cars is the point of spectating.
  DRIVE = {
    'accelerate', 'brake', 'throttle', 'steering', 'steer_left', 'steer_right',
    'parkingbrake', 'parkingbrake_toggle', 'clutch',
    'shiftUp', 'shiftDown', 'shiftToggle', 'toggleGearboxMode',
    'nitrousOxideActive', 'toggleWalkingMode',
  },
  blocked = false,
  -- What a derby wreck is set to (see releaseControls): zero across the board,
  -- handbrake and steering included, so survivors can shove it straight.
  NEUTRAL = {
    'throttle', 'brake', 'steering', 'clutch', 'parkingbrake',
    'nitrousOxideActive',
  },
  -- What makes a car go, filtered only while a derby stands its cars down. A
  -- single input.event cannot beat a pedal still held down; the filter can.
  -- Brakes and steering are absent: a blocked input LATCHES its value, and the
  -- stand-down has already applied full brake.
  PROPULSION = {
    'accelerate', 'throttle', 'nitrousOxideActive',
  },
  propulsionBlocked = false,
  -- Guarded down to the function: a trailer has no mainController, and the
  -- error would surface in the vehicle VM where our pcall cannot see it.
  IGNITION_OFF = 'if controller and controller.mainController '
    .. 'and controller.mainController.setEngineIgnition then '
    .. 'controller.mainController.setEngineIgnition(false) end',
  IGNITION_ON  = 'if controller and controller.mainController '
    .. 'and controller.mainController.setEngineIgnition then '
    .. 'controller.mainController.setEngineIgnition(true) end',
  -- Only an ignition we cut is ours to put back.
  engineCut = false,
  -- The node grabber and funStuff (fire, explosions, flings) decide a derby,
  -- so they are off for its length. These are the game's own names from
  -- actionFilter's actionTemplates: a wrong name blocks nothing, silently.
  GRAB = {
    -- actionTemplates.nodegrabber
    'nodegrabberAction', 'nodegrabberGrab', 'nodegrabberRender',
    'nodegrabberStrength', 'nodegrabberPadGrab', 'nodegrabberPadMode',
    -- actionTemplates.funStuff
    'forceField', 'funBoom', 'funBreak', 'funExtinguish', 'funFire',
    'funHinges', 'funTires', 'funRandomTire', 'latchesOpen', 'latchesClose',
    'funBoost', 'funBoostBackwards', 'funFling', 'funFlingDownward',
  },
  grabBlocked = false,
}

-- Arm or disarm one input-filter group. core_input_actionFilter can be absent
-- or renamed, so every caller does nothing rather than throw. Returns whether
-- the engine took it.
local function setActionGroupBlocked(group, actions, blocked)
  if not (core_input_actionFilter and core_input_actionFilter.setGroup
      and core_input_actionFilter.addAction) then
    return false
  end
  return (pcall(function ()
    core_input_actionFilter.setGroup(group, actions)
    core_input_actionFilter.addAction(0, group, blocked)
  end))
end

function spectate.setGrabberBlocked(blocked)
  blocked = blocked and true or false
  if blocked == spectate.grabBlocked then return end
  if setActionGroupBlocked('raceManagerGrabber', spectate.GRAB, blocked) then
    spectate.grabBlocked = blocked
    log('I', 'raceManager', 'Node grabber ' .. (blocked and 'BLOCKED' or 'released'))
  end
end

-- An eliminated derby driver's driving keys, dead at the source.
function spectate.setInputsBlocked(blocked)
  blocked = blocked and true or false
  if blocked == spectate.blocked then return end
  if setActionGroupBlocked('raceManagerSpectate', spectate.DRIVE, blocked) then
    spectate.blocked = blocked
    log('I', 'raceManager', 'Driving inputs ' .. (blocked and 'BLOCKED' or 'released'))
  end
end

-- HAND THE CAR BACK AS A ROLLING CHASSIS. The filter freezes each input at its
-- value when it armed, so every covered input is zeroed ONCE after it arms.
-- The handbrake is RELEASED and the ignition CUT: a derby wreck is an obstacle
-- that coasts to a stop and can be shoved, solid, never driven.
function spectate.releaseControls()
  -- ownVehicle(): the camera may already be on somebody else's car.
  local veh = ownVehicle()
  if not veh then return false end
  local ok = pcall(function ()
    for _, input in ipairs(spectate.NEUTRAL) do
      veh:queueLuaCommand(('input.event("%s", 0, 1)'):format(input))
    end
    veh:queueLuaCommand(spectate.IGNITION_OFF)
  end)
  -- Remembered, so the release restores only an ignition we cut.
  spectate.engineCut = ok or spectate.engineCut
  log('I', 'raceManager', ok
    and 'Derby elimination: controls neutralised, ignition off, free to roll'
    or  'Derby elimination: could not neutralise controls')
  return ok
end

-- Restore the ignition at release, only if we cut it (race finishers never
-- lose theirs).
function spectate.restoreEngine()
  if not spectate.engineCut then return end
  spectate.engineCut = false
  local veh = ownVehicle()
  if not veh then return end
  pcall(function () veh:queueLuaCommand(spectate.IGNITION_ON) end)
  log('I', 'raceManager', 'Spectator released: ignition restored')
end

-- Put the camera on a MOVING car that is not ours, once, by switching vehicle
-- (not camera mode). After that the target is the driver's.
function spectate.attachToRunner()
  if type(getAllVehicles) ~= 'function' or not (be and be.enterVehicle) then return false end
  local ok, list = pcall(getAllVehicles)
  if not ok or type(list) ~= 'table' then return false end
  local best, bestSpeed = nil, 0.5      -- m/s; below this a car is parked
  for _, v in ipairs(list) do
    -- Never a trailer: it moves exactly as fast as the car towing it.
    if v and not isOwnVehicle(vehicleId(v)) and not towed.is(v) then
      local moving = 0
      pcall(function ()
        local vel = v:getVelocity()
        if vel then moving = math.sqrt(vel.x * vel.x + vel.y * vel.y + vel.z * vel.z) end
      end)
      if moving > bestSpeed then best, bestSpeed = v, moving end
    end
  end
  -- Nothing moving: stay put rather than flick between parked cars.
  if not best then return false end
  local switched = pcall(function () be:enterVehicle(0, best) end)
  log('I', 'raceManager', switched
    and ('Spectating a moving car (%.0f m/s)'):format(bestSpeed)
    or 'Could not switch to a moving car')
  return switched
end

local function enterSpectator(reason, source)
  session.spectatorLock   = source or 'race'
  spectatorReason = reason or 'You are out of this session'
  -- DRIVING IS BLOCKED FOR A DERBY AND KEPT FOR A RACE. A finisher is a ghost
  -- that is no longer scored, so driving their car cannot affect the race.
  spectate.setInputsBlocked(session.spectatorLock == 'derby')
  if session.spectatorLock == 'derby' then
    -- Eliminated in a derby: the wreck stays where it is, driver in it. After
    -- the filter, never before, or a held pedal puts the value straight back.
    spectate.releaseControls()
    log('I', 'raceManager', 'Derby elimination: the wreck stays in the arena')
  else
    -- Finished or out of a race: the car STAYS and is ghosted (ghost.setFinished),
    -- instead of a delete and respawn burst per driver as the field finishes.
    ghost.setFinished(true)
  end
  guihooks.trigger('RaceManagerSpectator', {
    spectating = true, reason = spectatorReason, source = session.spectatorLock,
  })
  pushNotice('spectate', spectatorReason)
  pushRouteState()
  log('I', 'raceManager', 'Spectator mode (' .. tostring(session.spectatorLock)
    .. '): ' .. tostring(spectatorReason))
end

-- Only the source that imposed the lock can lift it, so a derby can never hand
-- a race DNF their car back. A respawn (retained path only) is QUEUED, so a
-- whole field is not spawned on one tick. Forward-declared below.
local queueFieldPlacement

local function releaseSpectator(source, order, count)
  if not session.spectatorLock then return end
  if source and source ~= session.spectatorLock then return end
  session.spectatorLock   = nil
  spectatorReason = nil
  -- Driving first, and the ignition with it.
  spectate.setInputsBlocked(false)
  spectate.restoreEngine()
  -- The finished ghost comes off, here and on everyone else's car.
  ghost.setFinished(false)
  -- NOTHING IS RESPAWNED AND NOTHING IS PLACED: the car was never removed, so
  -- the driver is released where they are. The branch below only runs for a
  -- snapshot left by the retained removal path.
  if removedVehicle then
    local slot = nil
    if source ~= 'derby' then
      slot = removedVehicle.slot or session.gridSlot or (gridList()[1] and 1 or nil)
    end
    if queueFieldPlacement then
      queueFieldPlacement({ respawn = true, slot = slot, order = order, count = count })
    else
      respawnRemovedVehicle()
      bindCameraToOwnVehicle()
    end
  end
  guihooks.trigger('RaceManagerSpectator', { spectating = false })
  pushRouteState()
  log('I', 'raceManager', 'Spectator mode released (' .. tostring(source or 'any')
    .. ', order ' .. tostring(order or 1) .. '/' .. tostring(count or 1) .. ')')
end

-- The lap we are on as the board numbers it: the pace lap, or qualifying's out
-- lap, is a crossing and no lap. The server's race.boardLap. Or `lap`, any other
-- count of crossings.
function session.join.boardLap(lap)
  -- paceLap is the setting: a point-to-point stage has it on and runs none.
  local given = session.paceLap and not track.pointToPoint
  if session.phase == 'qualifying' then given = qualiOutLap end
  return math.max((lap or session.localLap or 0) - (given and 1 or 0), 1)
end

-- A deadline off our row, which counts crossings, as the board numbers it. nil
-- is none.
function session.join.dueLap(raw)
  raw = tonumber(raw)
  return raw and session.join.boardLap(raw)
end

-- PUT IN MID-SESSION: our row's joinOut, read on every broadcast. On its edge
-- we are driving again: a retirement's spectating lifted, and our lap tracking
-- armed on the start/finish line, so the first crossing starts lap `lap` (the
-- server's: the one we left, or 1) and the gates on the way to it count for
-- nothing. The resets and joker runs we had carry on.
function session.join.sync(rowJoin, lap, resets, joker)
  local J = session.join
  if not rowJoin then
    -- The server has our crossing, and its row the lap that started: past ours
    -- by the lap the field gave away. A report from any other lap is dropped.
    if J.latch and tonumber(lap) then session.localLap = math.max(math.floor(tonumber(lap)), 1) end
    J.out, J.latch = false, false
    return
  end
  if J.out or J.latch or not sessionRunning() then return end
  if session.myStatus ~= 'racing' and session.myStatus ~= 'qualifying' then return end
  J.out = true
  if session.spectatorLock == 'race' then releaseSpectator('race') end
  session.timingActive = true
  session.lapStart = localTime
  session.localLap = math.max(math.floor(tonumber(lap) or 1), 1)
  timingReset()
  session.prevPos = nil
  pit.laneForget()
  session.lapCut, session.gateCleared = false, false
  lastGate, lastGateBack = nil, false
  -- A retirement showed its checkered flag: this run gets its own.
  flags.checkered, flags.checkeredSeen = false, false
  session.armedWp = math.max(#track.route, 1)
  session.resetsUsed = math.max(math.floor(tonumber(resets) or 0), 0)
  session.jokerArmed = 1
  session.jokerRuns = math.max(math.floor(tonumber(joker) or 0), 0)
  session.jokerTaken = session.jokerRuns >= session.jokerDue
  progressLeft = 0
  pushNotice('session', 'YOU ARE IN', { color = 'green',
    sub = 'Drive to the start/finish line: lap ' .. J.boardLap()
      .. ' starts as you cross it. Your car is a ghost until then' })
  pushRouteState()
  log('I', 'raceManager', 'Put in mid-session: lap ' .. J.boardLap() .. ' starts at the line')
end

-- NOTHING RE-ASSERTS THE CAMERA: forcing freecam made spectating impossible.
-- The watched car is followed, and only its ceasing to EXIST (gone, not parked)
-- triggers a re-acquire.
local function spectatorUpdate(dt)
  if not session.spectatorLock then
    spectate.target = nil
    return
  end
  spectate.recheck = (spectate.recheck or 0) - dt
  if spectate.recheck > 0 then return end
  spectate.recheck = 0.25

  local now = playerVehicle()
  local id  = now and vehicleId(now) or nil
  -- Still on something the driver chose: record it. The common branch.
  if id and getObjectByID and getObjectByID(id) then
    spectate.target = id
    return
  end
  -- The watched car is gone: advance once to the next moving car. No guard on a
  -- recorded target: in a bunched finish the car is removed before one tick runs.
  if spectate.attachToRunner() then
    local v = playerVehicle()
    spectate.target = v and vehicleId(v) or nil
    log('I', 'raceManager', 'Spectate target gone: moved to the next moving car')
  end
end

-- The reset allowance applies in any live session and its countdown.
-- Not on a bystander: out of the race, their resets are their own.
local function resetsEnforced()
  return session.maxResets >= 0 and not isBystander
    and (sessionRunning() or session.phase == 'countdown')
end

-- Derby reset state, ONE TABLE shared with the derby module, so neither side
-- reads a copy. `active` is filled in by the module.
local derbyResets = { max = -1, used = 0, active = function () return false end }
-- "Is a derby standing its cars down?" Assigned by the derby module; read by
-- the reset-input block, which would otherwise undo it a frame later.
spectate.derbyStoodDown = function () return false end

-- NO RESETS AT ALL WHILE A DERBY IS RUNNING: a reset repairs the car, which
-- undoes a derby. Being wrecked is final.
local function derbyResetsEnforced()
  return derbyResets.active()
end

-- Reset/recover keys off via the input action filter; older builds fall back to
-- the restore in onVehicleResetted.
local function setResetInputsBlocked(blocked)
  blocked = blocked and true or false
  if blocked == block.resetInputs then return end
  if setActionGroupBlocked('raceManagerResets', block.RESET_ACTIONS, blocked) then
    block.resetInputs = blocked
    log('I', 'raceManager', 'Reset inputs ' .. (blocked and 'BLOCKED' or 'released'))
  end
end

-- Kill propulsion while a derby stands its cars down. NOT for a grid hold: see
-- below.
function spectate.setPropulsionBlocked(blocked)
  blocked = blocked and true or false
  if blocked == spectate.propulsionBlocked then return end
  if setActionGroupBlocked('raceManagerPropulsion', spectate.PROPULSION, blocked) then
    spectate.propulsionBlocked = blocked
    log('I', 'raceManager', 'Propulsion ' .. (blocked and 'BLOCKED' or 'released'))
  end
end

-- Driving inputs are NOT filtered while a car is held: setFreeze leaves the
-- drivetrain live so drivers can rev and pick a gear before the lights.
-- Teleports get their own filter group: blocked for the whole session, even
-- for a driver with resets to spare.
local function setTeleportInputsBlocked(blocked)
  blocked = blocked and true or false
  if blocked == block.teleportInputs then return end
  if setActionGroupBlocked('raceManagerTeleport', block.TELEPORT_ACTIONS, blocked) then
    block.teleportInputs = blocked
    log('I', 'raceManager', 'Teleport inputs ' .. (blocked and 'BLOCKED' or 'released'))
  end
end

local function resetInputBlockUpdate()
  -- Teleports off for the whole session; a driver OUT of it keeps them.
  setTeleportInputsBlocked(sessionRunning() and not session.spectatorLock and not isBystander)
  -- Not while a Recover press is open: from v0.40 its last allowed reset lands
  -- with the key still down, and a filter armed then can swallow the release.
  local wantBlocked = (not session.spectatorLock
    and ((resetsEnforced() and session.resetsUsed >= session.maxResets and not block.press)
      or (derbyResetsEnforced() and derbyResets.used >= derbyResets.max)))
    -- A drag driver stood down for a pass is still in the ladder.
    or block.dragLive()
  -- ...and while a derby stands its cars down: a reset would reload the car out
  -- from under the freeze.
  setResetInputsBlocked(wantBlocked or spectate.derbyStoodDown())
  -- Recomputed every frame, so a missed broadcast cannot leave it armed. Covers
  -- a derby WRECK too: one put out for leaving the arena may still have a pedal
  -- held, and only the filter beats a held pedal.
  spectate.setPropulsionBlocked(spectate.derbyStoodDown()
    or session.spectatorLock == 'derby')
end

-- Rolling "last good position", for the whole of a live session: the recovery
-- undo needs it even with unlimited resets.
local function snapshotUpdate(dt)
  local dragLive = block.dragLive()
  local wanted = resetsEnforced() or derbyResetsEnforced() or sessionRunning() or dragLive
  if not wanted or session.gridFrozen then return end
  if session.spectatorLock and not dragLive then return end
  snapshot.left = snapshot.left - dt
  if snapshot.left > 0 then return end
  snapshot.left = snapshot.EVERY
  -- OUR car: a reset refusal teleports to this sample.
  local veh = ownVehicle()
  if not veh then return end
  local ok = pcall(function ()
    local pos = veh:getPosition()
    local rot = veh:getRotation()
    snapshot.pos = vec3(pos.x, pos.y, pos.z)
    snapshot.rot = quat(rot.x, rot.y, rot.z, rot.w)
    snapshot.sampleTravel(veh, pos)
  end)
  if not ok then snapshot.pos, snapshot.rot = nil, nil end
end

-- Record the way the car is being driven, when it is plainly being driven:
-- fast, and nose first.
function snapshot.sampleTravel(veh, pos)
  local v, f = veh:getVelocity(), veh:getDirectionVector()
  local sp = math.sqrt(v.x * v.x + v.y * v.y)
  local fl = math.sqrt(f.x * f.x + f.y * f.y)
  if sp < TUNE.RESET_TRAVEL_SPEED or fl < 1e-6 then return end
  if (v.x * f.x + v.y * f.y) / (sp * fl) < TUNE.RESET_TRAVEL_ALIGN then return end
  snapshot.travel = { x = v.x / sp, y = v.y / sp, px = pos.x, py = pos.y }
end

-- That heading, if it was taken near `pos`; else nil.
function snapshot.travelDir(pos)
  local t = snapshot.travel
  if not t then return nil end
  local dx, dy = pos.x - t.px, pos.y - t.py
  if dx * dx + dy * dy > TUNE.RESET_TRAVEL_RANGE * TUNE.RESET_TRAVEL_RANGE then return nil end
  return t.x, t.y
end

-- Remember a teleport this mod just performed, so the vehicle-reset hook it
-- provokes can be recognized as our own doing rather than a driver reset.
local function noteSelfTeleport(x, y, z)
  block.selfTeleport.left = block.TELEPORT_WINDOW
  block.selfTeleport.x, block.selfTeleport.y, block.selfTeleport.z = x, y, z
  -- Whether a trailer was coupled, recorded BEFORE the car moves: a teleport
  -- uncouples it, and by the echo there is nothing left to ask. Inline for the
  -- locals ceiling. attachedCouplers pairs are { vehA, vehB, nodeA, nodeB }.
  block.selfTeleport.hadRig = false
  local veh = ownVehicle()
  if veh then
    local id = vehicleId(veh)
    pcall(function ()
      if not (core_vehicles and type(core_vehicles.attachedCouplers) == 'table') then return end
      for _, pair in ipairs(core_vehicles.attachedCouplers) do
        if pair[1] == id or pair[2] == id then
          block.selfTeleport.hadRig = true; return
        end
      end
    end)
  end
end

-- True when the reset just reported is our own teleport's echo: inside the
-- window AND the car is where we put it (so a driver reset right after a block
-- is still caught). Since v0.39 the echo can lag a frame or two, so the radius
-- grows with the car's speed times the time elapsed.
local function isSelfTeleportEcho()
  if block.selfTeleport.left <= 0 then return false end
  -- OUR car, not the watched one.
  local veh = ownVehicle()
  if not veh then return false end
  local elapsed = block.TELEPORT_WINDOW - block.selfTeleport.left
  if elapsed < 0 then elapsed = 0 end
  local ok, near = pcall(function ()
    local p = veh:getPosition()
    local st = block.selfTeleport
    local dx, dy, dz = p.x - st.x, p.y - st.y, p.z - st.z
    local v = veh:getVelocity()
    local speed = math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
    local allowed = block.TELEPORT_RADIUS + speed * elapsed
    return (dx * dx + dy * dy + dz * dz) <= allowed * allowed
  end)
  return ok and near == true
end

-- Is this car standing IN the stall? A box on the stall's own axes, not a
-- crossing: clipping a stall at speed must not trigger a stop.
function pit.inside(wp, pos)
  local _, h, d = gateDims(wp)
  local w, len = pit.dims(wp)
  local dx, dy, dz = pos.x - wp.x, pos.y - wp.y, pos.z - wp.z
  local fx, fy = wp.hx or 0, wp.hy or 1
  local lat = dx * fy - dy * fx          -- across the stall
  local fwd = dx * fx + dy * fy          -- along it
  return math.abs(lat) <= w * 0.5
     and math.abs(fwd) <= len * 0.5
     and dz <= h and dz >= -d
end

-- A stall's clamped footprint (its own fields, never a gate width). The
-- renderer reads this too, so what is drawn is what is tested.
function pit.dims(wp)
  local w = tonumber(wp.width) or TUNE.PIT_BOX_WIDTH
  local l = tonumber(wp.length) or TUNE.PIT_BOX_LENGTH
  if w < TUNE.PIT_BOX_MIN_W then w = TUNE.PIT_BOX_MIN_W elseif w > TUNE.PIT_BOX_MAX_W then w = TUNE.PIT_BOX_MAX_W end
  if l < TUNE.PIT_BOX_MIN_L then l = TUNE.PIT_BOX_MIN_L elseif l > TUNE.PIT_BOX_MAX_L then l = TUNE.PIT_BOX_MAX_L end
  return w, l
end

-- A new stall takes the size of the one it follows, like a gate does; the
-- first takes the default. Overwrites the checkpoint width editorAdd gave it.
function pit.sizeFrom(place, prev)
  place.width, place.length = pit.dims(prev or {})
end

-- Ghosted for the stop: a frozen car in a stall cannot get out of the way.
-- Gated on the SERVER's reset-ghost switch so every client agrees (a ghost only
-- to its own driver is worse than none); broadcast for the stop's length.
function pit.setGhost(on)
  if on then
    if pit.ghostVeh then return end
    if not ghost.rules.onReset then return end   -- server has ghosting off
    -- The server ignores a ghost outside a session: it would be ours alone.
    if not sessionRunning() then return end
    local veh = ownVehicle()
    local vehId = veh and vehicleId(veh) or nil
    if not vehId then return end
    pit.ghostVeh = vehId
    -- reasonRig: a trailer on the hitch is part of the car.
    ghost.reasonRig(vehId, 'pit', true, veh)
    -- Only broadcast if no RESET ghost is running: they share one ghost per
    -- player on the server, and a 5 s pit ghost would cut a 15 s one short.
    pit.ghostSent = inMultiplayer() and ghost.own.vehId == nil
    -- The hold so far, and the most fuel can add if it is not timed yet.
    local hold = pit.left + (pit.fuelAsked and ((pit.fuelWanted and pit.times.fuel + pit.times.fuelTank or 0)
      + pit.times.repair + math.max(pit.times.tireSet, pit.times.tires * 4)) or 0)
    if pit.ghostSent then
      TriggerServerEvent('RM_GhostStart', jsonEncode({ duration = hold }))
    end
    log('I', 'raceManager', string.format('Pit ghost on for vehicle %s (%.1fs)%s',
      tostring(vehId), hold,
      pit.ghostSent and '' or ' (local only: a reset ghost already owns the broadcast)'))
  else
    local vehId = pit.ghostVeh
    if not vehId then return end
    pit.ghostVeh = nil
    ghost.reasonRig(vehId, 'pit', false)
    -- Only end what we started.
    if pit.ghostSent and inMultiplayer() and ghost.own.vehId == nil then
      TriggerServerEvent('RM_GhostEnd', '')
    end
    pit.ghostSent = false
  end
end

function pit.release(reason)
  if not pit.active then return end
  pit.active   = false
  pit.left     = 0
  pit.settleLeft = 0
  -- Served only by a stop held to the end; any other release serves nothing.
  local served, black = pit.serving, pit.black
  pit.serving, pit.black = 0, nil
  pit.stall, pit.wrong = nil, 0
  -- The tanks once more, however the stop ended: a reset late under load would
  -- otherwise leave the starting fuel. Then the read is stale.
  if pit.reset then pit.fuelSend() end
  pit.reset, pit.fuelWanted, pit.fuelSec, pit.fuelTarget, pit.fuelAsked = false, false, 0, nil, false
  pit.fuelTo = nil
  pit.repairBy, pit.tiresBy, pit.tireSet, pit.tireLabel, pit.tireNames, pit.tireExtra = nil, nil, nil, nil, nil, 0
  pit.tireWhole, pit.flatsLeft = false, 0
  pit.tanks, pit.fuelDue = nil, 0
  -- The stop may have refuelled: the next read is the fuel the car has.
  session.refuel.afterStop()
  if (served > 0 or black) and reason == 'complete' and inMultiplayer() and sessionRunning() then
    TriggerServerEvent('RM_PenaltyServed', jsonEncode({ seconds = served, black = black ~= nil or nil }))
    if black then pit.blackSentAt = localTime end
  end
  pit.cooldown = TUNE.PIT_COOLDOWN
  -- It may not stop in this box again until it has driven out of it.
  pit.mustLeave = true
  pit.setGhost(false)
  setLocalVehicleFrozen(false)
  pushRouteState()
  log('I', 'raceManager', 'Pit stop ended (' .. tostring(reason or 'complete') .. ')')
end

-- Stalls work in a session and in practice. Practice is local: no ghost, no report.
-- Not in auto practice: everyone is in it, and a car parked in a stall between
-- sessions is not making a stop.
function pit.live()
  if session.spectatorLock then return false end
  -- A bystander parking in a stall is not making a stop: no hold, no repair.
  if isBystander and sessionRunning() then return false end
  return sessionRunning() or (practice.on and not practice.auto)
end

-- Penalty seconds a stop starting now serves: our row's, in a race, while the
-- rule is on and the window has not closed.
function pit.owed()
  local cs, cr = session.cpSkip, session.cpRow
  if practice.on or session.sessionKind ~= 'race' or not sessionRunning() then return 0 end
  if cr.missed then return 0 end
  if cs.enabled and cs.pitMode ~= 'off' then return cr.pen or 0 end
  -- Only the reset penalty's seconds (the server's penalties.pitServable).
  if session.resetRule.mode == 'off' then return 0 end
  return math.min(cr.pen or 0, cr.resetOwed or 0)
end

-- A black flag's seconds a stop starting now serves, or nil. Served whatever
-- the pit rule, in a race only.
function pit.blackOwed()
  if practice.on or session.sessionKind ~= 'race' or not sessionRunning() then return nil end
  return session.black and session.black.sec or nil
end

-- Seconds a stop in stall `i` adds for being another driver's: only for a
-- driver with a stall of their own on this layout, only in a race or
-- qualifying. Our own stall, and a stall nobody in the field has, are free.
function pit.wrongExtra(i)
  local st = session.stalls
  if practice.on or not sessionRunning() or not (st.wrongSec > 0) then return 0 end
  local mine = st.mine
  if not mine or not track.pitRoute[mine] then return 0 end
  if i == mine or not st.owned[i] then return 0 end
  return st.wrongSec
end

-- The assigned stalls, from RM_Update: the rule's seconds, the team codes
-- when the list comes, our own stall, and who has each. A stall's owners are
-- the drivers in the field with it, spectators left out. Owners and labels
-- are rebuilt only when an assignment, a number or a name moves: a league
-- without stalls pays one field read per row.
function pit.syncStalls(data, myId)
  local st = session.stalls
  if type(data.pitStopRule) == 'table' then
    local r, t = data.pitStopRule, pit.times
    st.wrongSec = tonumber(r.wrongStall) or 0
    -- A server without services leaves the shipped times.
    t.repair = tonumber(r.repair) or t.repair
    t.tires = tonumber(r.tires) or t.tires
    t.fuel = tonumber(r.fuel) or t.fuel
    t.fuelTank = tonumber(r.fuelTank) or t.fuelTank
    t.tireSet = tonumber(r.tireSet) or t.tireSet
    -- A server without the limit fills every tank.
    local limit = tonumber(r.fuelLimit)
    if limit and limit == limit then pit.fuelLimit = math.max(limit, 0) end
    -- What a driver may pit for. A server without the switches allows all.
    local a = pit.allow
    if r.allowFuel ~= nil then a.fuel = r.allowFuel == true end
    if r.allowTires ~= nil then a.tires = r.allowTires == true end
    if r.allowRepair ~= nil then a.repair = r.allowRepair == true end
    if r.tireChange == 'set' or r.tireChange == 'pair' or r.tireChange == 'single' then a.change = r.tireChange end
    if r.lockPlan ~= nil then a.lock = r.lockPlan == true end
    local sig = string.format('%s%s%s%s%s', tostring(a.fuel), tostring(a.tires), tostring(a.repair), a.change,
      tostring(a.lock))
    if sig ~= a.sig then
      a.sig = sig
      pushRouteState()
      pit.wear.refresh()
    end
  end
  if type(data.teams) == 'table' then
    local m = {}
    for _, t in pairs(data.teams) do
      if type(t) == 'table' and tonumber(t.id) and type(t.short) == 'string' then m[tonumber(t.id)] = t.short end
    end
    st.teamShort, st.sig = m, nil
  end
  if type(data.drivers) ~= 'table' then return end
  local mine, parts = nil, nil
  for _, d in ipairs(data.drivers) do
    local n = tonumber(d.pitStall)
    if n then
      if myId and tonumber(d.id) == myId then mine = n end
      if not d.spectating and not d.unlisted then
        parts = parts or {}
        parts[#parts + 1] = string.format('%d:%s:%s:%s:%s', n, tostring(d.id), tostring(d.number or ''),
          tostring(d.alias or d.name or ''), tostring(d.team or ''))
      end
    end
  end
  local sig = (parts and table.concat(parts, '|') or '') .. '/' .. tostring(mine)
  st.mine = mine
  if sig == st.sig then return end
  st.sig = sig
  local owners = {}
  for _, d in ipairs(data.drivers) do
    local n = tonumber(d.pitStall)
    if n and not d.spectating and not d.unlisted then
      owners[n] = owners[n] or {}
      owners[n][#owners[n] + 1] = d
    end
  end
  st.owned, st.label = {}, {}
  for n, list in pairs(owners) do
    st.owned[n] = true
    -- Plain ASCII, as every other label drawn in the world.
    local who
    if n == mine then
      who = nil
    else
      -- Teammates sharing it: the team's code. Otherwise numbers, or names.
      local team = list[1].team
      for _, d in ipairs(list) do if d.team ~= team then team = nil end end
      local code = #list > 1 and team ~= nil and st.teamShort[tonumber(team)] or nil
      if code then
        who = code
      else
        local names = {}
        for k, d in ipairs(list) do
          if k > 3 then names[#names + 1] = '+' .. (#list - 3); break end
          local num = type(d.number) == 'string' and d.number ~= '' and ('#' .. d.number) or nil
          names[#names + 1] = num or tostring(d.alias or d.name or '?'):sub(1, 14)
        end
        who = table.concat(names, ' ')
      end
    end
    st.label[n] = who and ('PIT ' .. n .. ': ' .. who) or ('PIT ' .. n .. ' (YOURS)')
  end
end

-- What the stop is holding for, as the driver is told it.
function pit.stopText()
  local svc = {}
  if pit.repairBy then
    svc[#svc + 1] = string.format('REPAIR %gs%s', pit.times.repair, pit.repairBy == 'damaged' and ' (DAMAGED)' or '')
  end
  if pit.tiresBy then svc[#svc + 1] = pit.tireText() end
  if pit.fuelSec > 0 then
    svc[#svc + 1] = string.format('FUEL %.1fs', pit.fuelSec)
      .. (pit.fuelTo and string.format(' (TO %gL)', pit.fuelTo)
        or pit.fuelPct < 100 and string.format(' (TO %d%%)', pit.fuelPct) or '')
  end
  if #svc == 0 then
    svc[1] = not pit.fuelWanted and 'NO SERVICE' or pit.fuelAsked and 'FUEL'
      or pit.fuelTo and string.format('FUEL LIMIT %gL', pit.fuelTo)
      or pit.fuelPct < 100 and string.format('NO FUEL NEEDED (TO %d%%)', pit.fuelPct) or 'TANK FULL'
  end
  local t = 'PIT STOP: ' .. table.concat(svc, ' + ')
  if pit.wrong > 0 then
    t = t .. string.format(' + NOT YOUR STALL %gs (yours is PIT %d)', pit.wrong, session.stalls.mine or 0)
  end
  if pit.serving > 0 then t = t .. string.format(' + PENALTY %.1fs', pit.serving) end
  if pit.black then t = t .. string.format(' + BLACK FLAG %ds', pit.black) end
  return t
end

-- The pit stop: hold, repair in place, hand back. Never a respawn anchor.
function pit.update(dt)
  if pit.cooldown > 0 then pit.cooldown = pit.cooldown - dt end

  -- A stop cannot outlive its session or its practice.
  if pit.active and not pit.live() then
    pit.release('session or practice ended')
    return
  end

  if pit.active then
    pit.left = pit.left - dt
    -- The hold is only a clock; the service happened on entry. recoverInPlace
    -- reloads the vehicle VM, which drops the freeze and the ghost, so both are
    -- re-asserted until the car settles rather than once at a guessed moment.
    if pit.settleLeft > 0 then
      pit.settleLeft = pit.settleLeft - dt
      local veh = ownVehicle()
      if veh then
        setLocalVehicleFrozen(true, 'pit')
        if pit.ghostVeh then ghost.apply(pit.ghostVeh, veh, true, TUNE.GHOST_ALPHA) end
        -- And the echo window: the reload's reset hook can land several frames
        -- later under load and must not be charged as a driver reset.
        local ok, p2 = pcall(function () return veh:getPosition() end)
        if ok and p2 then noteSelfTeleport(p2.x, p2.y, p2.z) end
      end
      -- And the tanks, for whenever the reset lands.
      pit.fuelDue = pit.fuelDue - dt
      if pit.fuelDue <= 0 then
        pit.fuelDue = TUNE.PIT_FUEL_EVERY / 2
        pit.fuelSend()
      end
    end
    if pit.left <= 0 then
      local served, black = pit.serving, pit.black
      pit.release('complete')
      if black then
        pushNotice('pit', 'BLACK FLAG SERVED - GO!')
        if M.lightsMoment then M.lightsMoment('blackServed') end
      else
        if M.lightsMoment then M.lightsMoment('pitGo') end
        pushNotice('pit', served > 0 and string.format('PENALTY SERVED (%.1fs) - GO!', served) or 'GO!')
      end
    end
    return
  end

  if pit.promptLeft > 0 then pit.promptLeft = pit.promptLeft - dt end

  if #track.pitRoute == 0 then return end
  if not pit.live() or session.gridFrozen then return end
  local veh, pos = sampledVehicle()
  if not veh or not pos then return end
  pit.fuelPoll(veh, dt)

  -- Which stall, worked out before the cooldown so driving out re-arms it.
  local inStall = nil
  for i, wp in ipairs(track.pitRoute) do
    if pit.inside(wp, pos) then inStall = i; break end
  end
  if not inStall then
    pit.mustLeave = false
    return
  end
  if pit.mustLeave or pit.cooldown > 0 then return end

  -- The car must be STOPPED in the stall: a driver performs a stop. Running
  -- through costs the lap and nothing else.
  local ok, speed = pcall(function ()
    local v = veh:getVelocity()
    return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
  end)
  if not ok or not speed then return end

  if speed > TUNE.PIT_STOP_SPEED then
    -- In the box and still rolling: prompt, throttled.
    if pit.promptLeft <= 0 then
      pit.promptLeft = TUNE.PIT_PROMPT_EVERY
      pushNotice('pit', 'PIT STALL: come to a stop inside the box')
    end
    return
  end
  pit.active   = true
  -- Penalty seconds go ON TOP of the service hold, so serving costs exactly
  -- what keeping them would.
  pit.serving  = pit.owed()
  pit.black    = pit.blackOwed()
  pit.stall    = inStall
  pit.wrong    = pit.wrongExtra(inStall)
  -- What this stop services: the plan as it stands as the car stops.
  pit.vehId    = vehicleId(veh)
  local plan   = pit.effective(pit.plan)
  local read   = pit.tanks
  if read and (read.veh ~= pit.vehId or localTime - read.at > TUNE.PIT_FUEL_STALE) then read = nil end
  pit.fuelWanted = plan.fuel == true
  pit.fuelPct  = plan.fuelTo
  pit.repairBy = plan.repair == true and 'chosen' or nil
  pit.tiresBy  = plan.tires == true and 'chosen' or nil
  -- With wear on, tires are changed where the car stands, unless a flat needs
  -- the reset (nothing else fixes one). Wear off, or the car's wheels not yet
  -- reported, a tire stop is the reset. Flats come from the read only.
  pit.tireSet  = pit.tiresBy and pit.wear.rules.on and pit.wear.setNames(pit.vehId, plan.tireSet) or nil
  pit.tireLabel = pit.tireSet and plan.tireSet ~= 'all' and pit.SET_TEXT[plan.tireSet] or nil
  -- All of them at once: a whole set, on its own time.
  pit.tireWhole = pit.tiresBy ~= nil and (not pit.wear.rules.on or plan.tireSet == 'all')
  -- Where race control has repairs off nothing resets the car: a flat stays.
  pit.reset    = pit.allow.repair and (plan.repair == true
    or (pit.tiresBy ~= nil and (pit.tireSet == nil or (read ~= nil and read.flats > 0))))
  pit.fuelSec, pit.fuelTarget, pit.fuelTo = 0, nil, nil
  pit.fuelAsked = read == nil and (pit.fuelWanted or pit.reset)
  if read then
    pit.fuelPlan(read.list)
    pit.fixes(read)
  end
  pit.tireWork(read)
  local hold   = pit.hold
  hold.extra   = pit.wrong + pit.serving + (pit.black or 0)
  hold.min     = pit.reset and TUNE.PIT_SETTLE_SEC or TUNE.PIT_MIN_SEC
  hold.total   = pit.holdTotal()
  pit.left     = hold.total
  pit.stops    = pit.stops + 1
  pit.promptLeft = 0
  pit.settleLeft = pit.reset and TUNE.PIT_SETTLE_SEC or 0
  pit.fuelDue  = 0
  -- No fresh read: asked for now (filled where it stands if nothing resets
  -- and the fill is to full: short of it, the read's answer sends the fill).
  -- Under a reset it may land after it, so only a fill is put back.
  if pit.fuelAsked then
    pcall(veh.queueLuaCommand, veh, string.format(pit.READ,
      (pit.fuelWanted and not pit.reset and pit.fuelLimit <= 0 and pit.fuelPct >= 100) and 'true' or 'false'))
  elseif pit.fuelWanted and not pit.reset then
    pit.fuelSend()
  end
  -- SERVICE THE CAR, ONCE, ON ENTRY: straighten it on the stall, repair, freeze,
  -- ghost. Straight BEFORE repaired, because recoverInPlace repairs where the car
  -- is; cars arrive sideways. Noted as our own teleport first, or the reset hook
  -- charges an allowance. No reset (repair or tires), no straightening:
  -- setPositionRotation is a reset too, and would repair the car.
  local stallWp = pit.reset and track.pitRoute[inStall] or nil
  if stallWp then
    local wp = stallWp
    -- The car's own height: it is already on the stall's surface. (groundAt is
    -- declared below and would be a nil global here.)
    local okPlace = pcall(function ()
      noteSelfTeleport(wp.x, wp.y, pos.z)
      local r = headingRot(wp.hx or 0, wp.hy or 1)
      veh:setPositionRotation(wp.x, wp.y, pos.z, r.x, r.y, r.z, r.w)
    end)
    if not okPlace then
      log('W', 'raceManager', 'Pit stall: could not straighten the car, leaving it as it landed')
    end
  end
  -- The reset reports as a vehicle reset; noteSelfTeleport above covers it.
  if pit.reset then
    pcall(function () veh:queueLuaCommand('recovery.recoverInPlace()') end)
  end
  setLocalVehicleFrozen(true, 'pit')
  pit.setGhost(true)
  pushNotice('pit', pit.stopText())
  pushRouteState()
  log('I', 'raceManager', string.format(
    'Pit stop %d started in stall %d (%s; repair %s, tires %s, %.1fs fuel%s)%s%s%s', pit.stops, inStall,
    pit.planText(plan), tostring(pit.repairBy or 'no'), tostring(pit.tiresBy or 'no'), pit.fuelSec,
    pit.fuelAsked and ', car not read yet' or '',
    pit.wrong > 0 and string.format(', not our stall (+%gs)', pit.wrong) or '',
    pit.serving > 0 and string.format(', serving %.1fs', pit.serving) or '',
    pit.black and string.format(', black flag %ds', pit.black) or ''))
  if inMultiplayer() and sessionRunning() then
    TriggerServerEvent('RM_PitStop', jsonEncode({ stall = inStall, serving = pit.serving,
      black = pit.black, wrong = pit.wrong > 0 and pit.wrong or nil,
      repair = pit.repairBy ~= nil or nil, tires = pit.tiresBy and math.max(#(pit.tireNames or {}), 1) or nil,
      fuel = pit.fuelWanted or nil }))
  end
end

-- ---------------------------------------------------------------------------
-- PIT SERVICES: what a stop does, and how long it takes
-- ---------------------------------------------------------------------------
-- Repair is BeamNG's reset: the whole car back to new, flats and all (nothing
-- else fixes a flat), and the tanks back to the car's STARTING fuel. So the
-- stop charges for what the reset fixes: a reset on a damaged car pays the
-- repair, a reset with a flat pays a tire for each. Tires are charged per tire.
-- With wear off a tire stop is the reset too; with wear on (tires.lua) tires
-- are changed in place unless a flat needs the reset. Fuel is done in place;
-- a reset without fuel puts back the fuel the car came in with, with fuel
-- full. In the vehicle VM: level-one long strings, `rm` names (scope_test).

-- Read the car: every fuel tank and battery as { name, ratio, capacity, liters }
-- (capacity in J; liters a fuel tank's capacity, the game's own unit, 0 for a
-- battery), the
-- damage figure with flats taken out (each adds 1000 to it), the flat tires
-- (a slow puncture counted) by count and by wheel, and every wheel with a
-- tire. Fill the tanks when %s is true.
pit.READ = [=[
pcall(function ()
  local rmFill, rmOut, rmDmg, rmFlats, rmFlatN, rmTires = %s, {}, 0, 0, {}, {}
  pcall(function ()
    rmDmg = beamstate.damage or 0
    for _, rmW in pairs(wheels.wheels or {}) do
      local rmName = string.format('%%q', tostring(rmW.name))
      if rmW.treadNodes and next(rmW.treadNodes) ~= nil then rmTires[#rmTires + 1] = rmName end
      if rmW.isTireDeflated then
        rmFlats, rmDmg = rmFlats + 1, rmDmg - 1000
        rmFlatN[#rmFlatN + 1] = rmName
      elseif rmW.isPunctured then
        rmFlats = rmFlats + 1
        rmFlatN[#rmFlatN + 1] = rmName
      end
    end
  end)
  for rmKey, rmS in pairs(energyStorage.getStorages() or {}) do
    if (rmS.type == 'fuelTank' or rmS.type == 'electricBattery') and (rmS.energyCapacity or 0) > 0 then
      rmOut[#rmOut + 1] = string.format('{%%q,%%.6f,%%.1f,%%.3f}', tostring(rmS.name or rmKey),
        (rmS.storedEnergy or 0) / rmS.energyCapacity, rmS.energyCapacity,
        rmS.type == 'fuelTank' and tonumber(rmS.capacity) or 0)
      if rmFill and rmS.setRemainingRatio then rmS:setRemainingRatio(1) end
    end
  end
  obj:queueGameEngineLua(string.format('raceManager.onPitRead(%%d,{%%s},%%.1f,%%d,{%%s},{%%s})', obj:getID(),
    table.concat(rmOut, ','), math.max(rmDmg, 0), rmFlats, table.concat(rmFlatN, ','), table.concat(rmTires, ',')))
end)
]=]
-- Put each named tank at a share of full: %s is { [name] = ratio }.
pit.FUEL_SET = [=[
pcall(function ()
  local rmT = %s
  for rmKey, rmS in pairs(energyStorage.getStorages() or {}) do
    local rmR = rmT[rmS.name or rmKey]
    if rmR and rmS.setRemainingRatio then rmS:setRemainingRatio(rmR) end
  end
end)
]=]

-- A tire set as the driver is told it, the order a key steps through them,
-- and what each of race control's tire choices allows ('single': all).
pit.SET_TEXT = { all = 'ALL', front = 'FRONTS', rear = 'REARS', left = 'LEFTS', right = 'RIGHTS',
  fl = 'FRONT LEFT', fr = 'FRONT RIGHT', rl = 'REAR LEFT', rr = 'REAR RIGHT' }
pit.SET_ORDER = { 'all', 'front', 'rear', 'left', 'right', 'fl', 'fr', 'rl', 'rr' }
pit.SETS = { set = { all = true }, pair = { all = true, front = true, rear = true, left = true, right = true } }

function pit.setAllowed(set)
  if not pit.SET_TEXT[set] then return false end
  local only = pit.SETS[pit.allow.change]
  return not only or only[set] == true
end

-- Tires with wear off are the reset, so they need repairs allowed too.
function pit.tiresPossible()
  return pit.allow.tires and ((pit.wear and pit.wear.rules.on) or pit.allow.repair)
end

-- The plan as race control allows it: a service it has off is not done, and
-- a tire set finer than it allows is all of them. Locked, every allowed
-- service, all four tires, a full tank, whatever the driver picked.
pit.FULL = { fuel = true, repair = true, tires = true, tireSet = 'all', fuelTo = 100 }
-- How full a driver may have the fuel leave the car, and a key's order.
pit.FUEL_STEPS = { 100, 75, 50, 25 }
function pit.effective(plan)
  local a = pit.allow
  if a.lock then plan = pit.FULL end
  return { fuel = plan.fuel == true and a.fuel, repair = plan.repair == true and a.repair,
    tires = plan.tires == true and pit.tiresPossible(),
    tireSet = pit.setAllowed(plan.tireSet) and plan.tireSet or 'all', fuelTo = plan.fuelTo }
end

-- 'FUEL (TO 50%) + TIRES (FRONTS) + REPAIR', any part of it, or 'NO SERVICE'. The set
-- is shown with wear on only: without it a stop changes every tire.
function pit.planText(plan)
  local t = {}
  if plan.fuel then t[#t + 1] = plan.fuelTo < 100 and string.format('FUEL (TO %d%%)', plan.fuelTo) or 'FUEL' end
  if plan.tires then
    local set = pit.wear.rules.on and plan.tireSet ~= 'all' and pit.SET_TEXT[plan.tireSet]
    t[#t + 1] = set and ('TIRES (' .. set .. ')') or 'TIRES'
  end
  if plan.repair then t[#t + 1] = 'REPAIR' end
  return #t > 0 and table.concat(t, ' + ') or 'NO SERVICE'
end

-- The car, read every PIT_FUEL_EVERY while stalls are live and no stop runs.
function pit.fuelPoll(veh, dt)
  pit.fuelDue = pit.fuelDue - dt
  if pit.fuelDue > 0 then return end
  pit.fuelDue = TUNE.PIT_FUEL_EVERY
  pcall(veh.queueLuaCommand, veh, string.format(pit.READ, 'false'))
end

-- What the reset fixes besides what was chosen, from a read: the repair for a
-- damaged car, the tires for a flat. Only under a reset.
function pit.fixes(read)
  if not pit.reset then return end
  if not pit.repairBy and (tonumber(read.damage) or 0) >= TUNE.PIT_DAMAGE_J then pit.repairBy = 'damaged' end
  if not pit.tiresBy and (tonumber(read.flats) or 0) > 0 then pit.tiresBy = 'flat' end
end

-- The tires this stop changes and charges: the chosen set (every tire with
-- wear off), and under a reset each flat, which the reset fixes. Without the
-- reset a flat in the set stays flat, and is neither changed nor charged.
-- Fitted fresh (and cold) with wear or warm-up on. Again when a late read
-- lands: until then a stop with wear off does not know the car's tires.
function pit.tireWork(read)
  pit.tireNames, pit.tireExtra, pit.flatsLeft = nil, 0, 0
  if not pit.tiresBy then return end
  local flat = {}
  for _, n in ipairs(read and read.flatNames or {}) do flat[n] = true end
  local out, seen, extra, left = {}, {}, 0, 0
  if pit.tiresBy == 'chosen' then
    for _, n in ipairs(pit.tireSet or (read and read.tires) or {}) do
      if not seen[n] then
        seen[n] = true
        if flat[n] and not pit.reset then left = left + 1 else out[#out + 1] = n end
      end
    end
  end
  if pit.reset and read then
    for _, n in ipairs(read.flatNames or {}) do
      if not seen[n] then seen[n], out[#out + 1], extra = true, n, extra + 1 end
    end
  end
  pit.tireNames, pit.tireExtra, pit.flatsLeft = out, pit.tiresBy == 'chosen' and extra or 0, left
  if #out > 0 then pit.wear.fit(pit.vehId, out) end
end

-- A whole set is its own time; anything less, and the flats, a tire each.
function pit.tireSeconds()
  local n = #(pit.tireNames or {})
  if pit.tiresBy == 'chosen' and pit.tireWhole and (pit.flatsLeft or 0) == 0 then
    return pit.times.tireSet + pit.times.tires * (pit.tireExtra or 0)
  end
  return pit.times.tires * n
end

-- 'TIRES 6s (ALL 4)', 'TIRES 3s (FRONTS + 1 FLAT)', 'TIRES 1.5s (1 FLAT)',
-- 'TIRES 1.5s (FRONTS, 1 FLAT LEFT: NO REPAIRS)'.
function pit.tireText()
  local n, extra, left = #(pit.tireNames or {}), pit.tireExtra or 0, pit.flatsLeft or 0
  local what
  if pit.tiresBy == 'flat' then
    what = string.format('%d FLAT%s', n, n == 1 and '' or 'S')
  else
    what = pit.tireLabel or (n - extra + left > 0 and string.format('ALL %d', n - extra + left) or 'ALL')
    if extra > 0 then what = what .. string.format(' + %d FLAT%s', extra, extra == 1 and '' or 'S') end
    if left > 0 then what = what .. string.format(', %d FLAT LEFT: NO REPAIRS', left) end
  end
  return string.format('TIRES %gs (%s)', pit.tireSeconds(), what)
end

-- The hold: the services charged, fuel, penalties and wrong stall, never
-- under the shortest stop.
function pit.holdTotal()
  local h = pit.hold
  return math.max((pit.repairBy and pit.times.repair or 0) + (pit.tiresBy and pit.tireSeconds() or 0)
    + pit.fuelSec + h.extra, h.min)
end

-- This stop's fuel from a read of the tanks: the seconds it costs (fuel wanted
-- and more than PIT_FUEL_MIN of a tank to put in) and what each tank is put
-- at after it. Not wanted, each keeps what it had; nothing is sent unless the
-- reset would change it. The fuel tanks together are filled to the driver's
-- percent of what they hold or to race control's limit in liters, the lower,
-- each by the same share of its room, and a car already over it keeps what it
-- has. A battery charges to the percent alone: the limit is liters. `late`: the
-- read may have landed after the reset, so it is the starting fuel rather than
-- the car's: only a fill goes back, and short of full the fill is to the target
-- itself, the starting fuel being no measure of what the car came in with.
function pit.fuelPlan(list, late)
  local tanks, cap, liters, litersCap = {}, 0, 0, 0
  for _, s in ipairs(list) do
    local name, r, c, l = nil, nil, nil, nil
    if type(s) == 'table' then name, r, c, l = s[1], tonumber(s[2]), tonumber(s[3]), tonumber(s[4]) end
    if type(name) == 'string' and r and c and c > 0 then
      r = math.min(math.max(r, 0), 1)
      l = l and l > 0 and l or nil
      tanks[#tanks + 1] = { name = name, r = r, c = c, l = l }
      cap = cap + c
      if l then liters, litersCap = liters + r * l, litersCap + l end
    end
  end
  -- scale: what each fuel tank keeps of its read; share: of its room filled.
  local limit, want, scale, share = pit.fuelLimit or 0, pit.fuelPct / 100, 1, 1
  if litersCap > 0 then
    local goal = litersCap * want
    if limit > 0 and limit < goal then goal, pit.fuelTo = limit, limit end
    if late and pit.fuelWanted and liters > goal then scale = goal / liters end
    local have = liters * scale
    local room = litersCap - have
    share = room > 0 and math.max(goal - have, 0) / room or 0
  end
  local added, keep = 0, {}
  for _, t in ipairs(tanks) do
    local to = t.l and t.r * scale or t.r
    if pit.fuelWanted then to = t.l and to + (1 - to) * share or late and want or math.max(t.r, want) end
    added = added + math.max(to - t.r, 0) * t.c
    keep[t.name] = to
  end
  local add = cap > 0 and added / cap or 0
  if pit.fuelWanted and add >= TUNE.PIT_FUEL_MIN then
    pit.fuelSec = math.floor((pit.times.fuel + pit.times.fuelTank * add) * 10 + 0.5) / 10
  end
  pit.fuelTarget = next(keep) ~= nil and (pit.fuelWanted or (pit.reset and not late)) and keep or nil
end

-- The tanks at this stop's target, on our car.
function pit.fuelSend()
  local t = pit.fuelTarget
  if not t then return end
  local veh = ownVehicle()
  if not veh or vehicleId(veh) ~= pit.vehId then return end
  local parts = {}
  for name, r in pairs(t) do parts[#parts + 1] = string.format('[%q]=%.6f', name, r) end
  pcall(veh.queueLuaCommand, veh, string.format(pit.FUEL_SET, '{' .. table.concat(parts, ',') .. '}'))
end

-- The car's answer to READ. Between stops it is the read a stop starts from.
-- During one, only the read the stop asked for counts: a poll landing now may
-- have read the car after the reset.
function M.onPitRead(vehId, list, damage, flats, flatNames, tireNames)
  vehId = tonumber(vehId)
  if type(list) ~= 'table' or not vehId then return end
  local read = { veh = vehId, list = list, damage = tonumber(damage) or 0, flats = tonumber(flats) or 0,
    flatNames = type(flatNames) == 'table' and flatNames or {},
    tires = type(tireNames) == 'table' and tireNames or {}, at = localTime }
  if not pit.active then
    pit.tanks = read
    session.refuel.onRead(read)
    return
  end
  if not pit.fuelAsked or vehId ~= pit.vehId then return end
  pit.fuelAsked = false
  -- Read after the reset, it is the starting fuel, no damage and no flats:
  -- only a fill goes back (fuelPlan's `late`), and nothing more is charged.
  pit.fuelPlan(list, pit.reset)
  pit.fixes(read)
  pit.tireWork(read)
  local hold = pit.hold
  local total = pit.holdTotal()
  pit.left, hold.total = pit.left + total - hold.total, total
  if pit.reset or pit.fuelWanted then pit.fuelSend() end
  pushNotice('pit', pit.stopText())
  pushRouteState()
end

-- Our car reset: during a stop, the reset is the service, and it refilled the
-- tanks to the starting fuel.
function pit.onReset()
  if pit.active and pit.reset then pit.fuelSend() end
end

-- ---------------------------------------------------------------------------
-- NO REFUEL ON RESET (the server's resetRefuel off)
-- ---------------------------------------------------------------------------
-- BeamNG's reset puts the tanks back to the car's starting fuel, so with the
-- rule off a reset (either reset mode, and one refused past the allowance,
-- which still reset the car) would be a free refill. The car's tanks are read
-- every PIT_FUEL_EVERY during a session (pit.READ, answered on M.onPitRead),
-- and after a reset of ours the last read goes back in, sent for REFUEL_HOLD
-- seconds for whenever the reset lands. Reads in that window may be of the
-- refilled car and are not kept. Outside the pits fuel only goes down, so a
-- read REFUEL_JUMP above the last one is a refill the hook missed (a read that
-- landed after the reset), and the last read goes back in as well. A pit stop
-- does its own fuel: nothing here runs during one, and the read after it is
-- the new level.
session.refuel = { read = nil, target = nil, left = 0, every = 0, pollIn = 0, quietUntil = -1 }

function session.refuel.on()
  return session.resetRefuel == false and (sessionRunning() or session.phase == 'countdown')
    and not session.spectatorLock and not isBystander
end

function session.refuel.send()
  local rf = session.refuel
  local t = rf.target
  if not t then return end
  local veh = ownVehicle()
  if not veh or vehicleId(veh) ~= t.veh then return end
  local parts = {}
  for name, r in pairs(t.ratios) do parts[#parts + 1] = string.format('[%q]=%.6f', name, r) end
  if #parts == 0 then return end
  pcall(veh.queueLuaCommand, veh, string.format(pit.FUEL_SET, '{' .. table.concat(parts, ',') .. '}'))
end

-- Put `read` back in the car, now and for REFUEL_HOLD seconds.
function session.refuel.restore(read, why)
  local rf = session.refuel
  rf.target, rf.left, rf.every = read, TUNE.REFUEL_HOLD, TUNE.PIT_FUEL_EVERY / 2
  rf.quietUntil = localTime + TUNE.REFUEL_HOLD + TUNE.PIT_FUEL_EVERY
  rf.send()
  log('I', 'raceManager', 'Fuel put back after ' .. tostring(why or 'a reset') .. ' (no refuel on reset)')
end

-- Our car reset. Not during a pit stop: the stop does the fuel.
function session.refuel.onReset(vehId)
  local rf = session.refuel
  if not rf.on() or pit.active then return end
  local read = rf.read
  if not read or read.veh ~= vehId then return end
  rf.restore(read, 'a reset')
end

-- A read of our car's tanks (M.onPitRead, outside a stop).
function session.refuel.onRead(read)
  local rf = session.refuel
  if not rf.on() or rf.left > 0 or localTime < rf.quietUntil then return end
  local ratios = {}
  for _, s in ipairs(read.list or {}) do
    local name, r = nil, nil
    if type(s) == 'table' then name, r = s[1], tonumber(s[2]) end
    if type(name) == 'string' and r then ratios[name] = math.min(math.max(r, 0), 1) end
  end
  local old = rf.read
  if old and old.veh == read.veh then
    for name, r in pairs(ratios) do
      local was = old.ratios[name]
      if was and r > was + TUNE.REFUEL_JUMP then
        rf.restore(old, 'a refill outside the pits')
        return
      end
    end
  end
  rf.read = { veh = read.veh, ratios = ratios, at = localTime }
end

-- A placement that reset the car and may not refuel it (drag refuel off), in
-- or out of a session: `read` (an M.onPitRead) goes back in, and the restore
-- window runs even though the rule above is off.
function session.refuel.keep(read)
  local rf = session.refuel
  local ratios = {}
  for _, s in ipairs(read.list or {}) do
    if type(s) == 'table' and type(s[1]) == 'string' and tonumber(s[2]) then
      ratios[s[1]] = math.min(math.max(tonumber(s[2]), 0), 1)
    end
  end
  if next(ratios) == nil then return end
  rf.force = TUNE.REFUEL_HOLD + TUNE.PIT_FUEL_EVERY
  rf.restore({ veh = read.veh, ratios = ratios, at = localTime }, 'a drag placement')
end

-- A pit stop ended: whatever it put in is the car's fuel from here.
function session.refuel.afterStop()
  local rf = session.refuel
  rf.read, rf.target, rf.left = nil, nil, 0
  rf.quietUntil = localTime + TUNE.PIT_FUEL_EVERY * 2
end

-- Per frame: the restore window, else a read every PIT_FUEL_EVERY (none
-- needed while the pit stalls read the car already).
function session.refuel.update(dt)
  local rf = session.refuel
  -- session.refuel.keep's window, which the session rule does not gate.
  local forced = (rf.force or 0) > 0
  if forced then rf.force = rf.force - dt end
  if (not rf.on() and not forced) or pit.active then
    rf.target, rf.left = nil, 0
    if not rf.on() then rf.read = nil end
    return
  end
  if rf.left > 0 then
    rf.left = rf.left - dt
    rf.every = rf.every - dt
    if rf.every <= 0 then
      rf.every = TUNE.PIT_FUEL_EVERY / 2
      rf.send()
    end
    if rf.left <= 0 then rf.target = nil end
    return
  end
  if not rf.on() then return end
  rf.pollIn = rf.pollIn - dt
  if rf.pollIn > 0 then return end
  rf.pollIn = TUNE.PIT_FUEL_EVERY
  if pit.tanks and localTime - pit.tanks.at < TUNE.PIT_FUEL_EVERY then return end
  local veh = ownVehicle()
  if veh then pcall(veh.queueLuaCommand, veh, string.format(pit.READ, 'false')) end
end

-- Race control has locked the strategy: the driver is told what every stop
-- does instead.
function pit.locked()
  if not pit.allow.lock then return false end
  pushNotice('pit', 'PIT: STRATEGY LOCKED', { sub = 'race control sets every stop: '
    .. pit.planText(pit.effective(pit.plan)) })
  return true
end

-- The driver's plan: `name` 'fuel', 'tires' or 'repair', on, off, or flipped
-- (nil). From the racer app and the keybinds.
function M.setPitService(name, on)
  if name ~= 'fuel' and name ~= 'repair' and name ~= 'tires' then return end
  if pit.locked() then return end
  if on == nil then on = not pit.plan[name] end
  local allowed = name == 'tires' and pit.tiresPossible() or (name ~= 'tires' and pit.allow[name])
  if on and not allowed then
    pushNotice('pit', 'PIT: ' .. name:upper() .. ' NOT ALLOWED', { sub = (name == 'tires' and pit.allow.tires)
      and 'without tire wear new tires are a repair, and repairs are off' or 'race control has it off' })
    return
  end
  pit.plan[name] = on and true or false
  pushNotice('pit', 'PIT PLAN: ' .. pit.planText(pit.effective(pit.plan)),
    pit.active and { sub = 'from your next stop' } or nil)
  pushRouteState()
  if name == 'tires' then pit.wear.refresh() end
end

-- How full a stop's fuel leaves the car: a percent from pit.FUEL_STEPS, or the
-- next one (nil). Picking one puts fuel in the plan.
function M.setPitFuelTo(pct)
  if pit.locked() then return end
  local to
  for i, step in ipairs(pit.FUEL_STEPS) do
    if step == pct then to = step; break end
    if step == pit.plan.fuelTo then to = pit.FUEL_STEPS[i % #pit.FUEL_STEPS + 1] end
  end
  if pit.allow.fuel then pit.plan.fuelTo = to end
  M.setPitService('fuel', true)
end

-- The tires a stop changes with wear on: a set from pit.SET_ORDER, or the
-- next one race control allows (nil). Picking a set puts tires in the plan.
function M.setPitTireSet(set)
  if pit.locked() then return end
  if not pit.setAllowed(set) then
    local order = {}
    for _, s in ipairs(pit.SET_ORDER) do
      if pit.setAllowed(s) then order[#order + 1] = s end
    end
    local cur = pit.plan.tireSet
    set = order[1]
    for i, s in ipairs(order) do
      if s == cur then set = order[i % #order + 1]; break end
    end
  end
  pit.plan.tireSet = set
  M.setPitService('tires', true)
  pit.wear.refresh()
end

-- TIRE WEAR: see tires.lua. On the pit table, so the stop above reaches it.
pit.wear = require('raceManager/tires')
pit.wear.init({
  ownVehicle = ownVehicle, vehicleId = vehicleId, isOwn = isOwnVehicle,
  byId = function (id)
    local ok, veh = pcall(getObjectByID, id)
    return ok and veh or nil
  end,
  -- Wear survives a reset or reload in a session or a practice the driver
  -- started. Outside them a reset is a fresh car, tires included. Auto practice
  -- is outside them: it is on whenever a circuit is loaded.
  keepWear = function ()
    return (practice.on and not practice.auto) or (session.phase ~= 'waiting' and session.phase ~= 'finished')
  end,
  -- No event: where a driver's own tire switch holds.
  free = function ()
    return (session.phase == 'waiting' or session.phase == 'finished') and not (practice.on and not practice.auto)
  end,
  -- A session: where a driver's brake cooling is locked. Not practice, which is
  -- where they try it.
  locked = function () return session.phase ~= 'waiting' and session.phase ~= 'finished' end,
  now = function () return localTime end,
  notice = function (msg) pushNotice('tires', msg) end,
  tireSet = function () return pit.plan.tireSet end,
  -- The set the next stop changes: nil with no stalls or no tires in the plan.
  pitTires = function ()
    if #track.pitRoute == 0 then return nil end
    local plan = pit.effective(pit.plan)
    return plan.tires and plan.tireSet or nil
  end,
})
M.onTireWear  = pit.wear.onReport
M.onTireHello = pit.wear.onHello
-- The driver's own switch: tires off between events, where race control allows.
M.setTiresOff = pit.wear.setMine
-- Their brakes' front and rear cooling, where race control leaves it to them.
M.setBrakeCooling = pit.wear.setCooling
-- And what they see of their tires: the figures behind the grip, and a log file.
M.setTireDetails = pit.wear.setDetails
M.setTireLog     = pit.wear.setLogging
M.onTireLog      = pit.wear.onLog
-- The PhoenixRM Tire Wear HUD app, as it mounts.
M.tiresResend = pit.wear.refresh

-- ---------------------------------------------------------------------------
-- THE PIT LANE AND THE SPEED LIMITER
-- ---------------------------------------------------------------------------
-- The pit lane runs from crossing a pit entry gate to crossing a pit exit
-- gate. A layout without both has it within the stall radius instead
-- (session.pitSpeed.radius): a lane right beside the track wants the gates,
-- or the radius reaches the track too. A do block: the file is near Lua's
-- 200-local limit.
do
local lane = pit.lane

-- 'gates' (an entry and an exit), 'stalls' (the radius round them), or nil:
-- no pit lane on this layout.
function pit.laneMode()
  if #track.pitEntry > 0 and #track.pitExit > 0 then return 'gates' end
  if #track.pitRoute > 0 then return 'stalls' end
  return nil
end

-- Within `r` metres of a stall, across the ground (PIT_LANE_DZ up or down).
function pit.nearStall(pos, r)
  local r2 = r * r
  for _, wp in ipairs(track.pitRoute) do
    local dx, dy = pos.x - wp.x, pos.y - wp.y
    if dx * dx + dy * dy <= r2 and math.abs(pos.z - (wp.z or pos.z)) <= TUNE.PIT_LANE_DZ then
      return true
    end
  end
  return false
end

local function anyWithin(list, pos, r2)
  for _, wp in ipairs(list) do
    local dx, dy = pos.x - wp.x, pos.y - wp.y
    if dx * dx + dy * dy <= r2 then return true end
  end
  return false
end

-- Through `wp` this frame: (crossed, backwards). `side`: metres the gate grows
-- each side, for the crossings that take a car OUT of the lane; it grows by
-- PIT_LANE_SLACK up and down then.
local function crossing(wp, prev, cur, side)
  local w, h, d = gateDims(wp)
  if side then
    local k = TUNE.PIT_LANE_SLACK
    w, h, d = w + 2 * side, h + k, d + k
  end
  return rectCrossesGate(wp, prev, cur, w, h, d)
end

-- In or out of the lane through its gates, the way each gate faces (the way
-- the car was driven through it when it was placed). Backwards through the
-- entry is out; backwards through the exit is in.
local function throughGates(prev, cur, inside)
  for _, wp in ipairs(track.pitEntry) do
    local c, back = crossing(wp, prev, cur)
    if c and not back then inside = true end
    c, back = crossing(wp, prev, cur, TUNE.PIT_LANE_SLACK)
    if c and back then inside = false end
  end
  local side = #track.pitExit == 1 and TUNE.PIT_LANE_PAST or TUNE.PIT_LANE_SLACK
  for _, wp in ipairs(track.pitExit) do
    local c, back = crossing(wp, prev, cur, side)
    if c and not back then inside = false end
    c, back = crossing(wp, prev, cur)
    if c and back then inside = true end
  end
  return inside
end

-- Told on the way in and out: the speed, and that the limiter holds it.
-- Nothing with the pit lane speed off: the lane is only watched then.
local function told(inside)
  if not session.pitSpeed.limiter then return end
  local slow = session.slow
  if inside then
    pushNotice('pit', 'PIT LANE', { sub = 'limiter on, ' .. (slow.pitText or '') .. '. This stop: '
      .. pit.planText(pit.effective(pit.plan)), color = 'amber' })
  else
    pushNotice('pit', 'PIT EXIT', { sub = 'limiter off', color = 'green' })
  end
end

-- Every frame, before the warning and the limiter read it. Only where stalls
-- work (a session or practice), and only on a layout that has a pit lane;
-- anywhere else it is out and forgotten. Gates are watched with the pit lane
-- speed off too: the server is told who is in the pits (reportProgress). The
-- stall radius is only for the speed.
function pit.laneUpdate()
  local mode = pit.laneMode()
  local veh, pos = nil, nil
  if mode and (session.pitSpeed.limiter or mode == 'gates') and pit.live() then veh, pos = sampledVehicle() end
  if not pos then
    lane.inside, lane.known, lane.prev, lane.mode = false, false, nil, mode
    return
  end
  local id = vehicleId(veh)
  -- Another car, or the layout changed under it: read afresh.
  if mode ~= lane.mode or id ~= lane.veh then lane.known, lane.prev = false, nil end
  lane.mode, lane.veh = mode, id
  local was = lane.inside
  if mode == 'stalls' then
    -- A few metres more to leave than to arrive, so a car on the edge does not
    -- flicker in and out.
    lane.inside = pit.nearStall(pos, session.pitSpeed.radius + (was and 5 or 0))
  elseif not lane.known then
    -- A field gridded in the stalls starts in the pit lane; anybody else is
    -- in once they cross an entry.
    lane.inside = (session.gridFromPits and sessionRunning()
      and pit.nearStall(pos, TUNE.PIT_LANE_SEED)) or false
  elseif lane.prev then
    lane.inside = throughGates(lane.prev, pos, was)
    -- The exit missed altogether: nowhere near the pits is not in them, nor is
    -- a car a lap of gates on, where the whole track is near them.
    if lane.inside then
      local r2 = TUNE.PIT_LANE_FAR * TUNE.PIT_LANE_FAR
      if lane.gates > #track.route or not (anyWithin(track.pitEntry, pos, r2) or anyWithin(track.pitExit, pos, r2)
          or anyWithin(track.pitRoute, pos, r2)) then
        lane.inside = false
      end
    end
  end
  -- Told only on a change seen while driving, not on the first read. The server
  -- hears of it on the next report, sent this frame.
  if lane.inside ~= was then progressLeft, lane.gates = 0, 0 end
  if lane.known and lane.inside ~= was then told(lane.inside) end
  lane.known = true
  -- In place, as checkGates does: a steady frame allocates nothing.
  local pp = lane.prev
  if pp then
    pp.x, pp.y, pp.z = pos.x, pos.y, pos.z
  else
    lane.prev = { x = pos.x, y = pos.y, z = pos.z }
  end
end

-- A session starting: the lane is read afresh (gridded in the stalls or not).
function pit.laneForget()
  lane.inside, lane.known, lane.prev = false, false, nil
end

-- THE SPEED LIMITER. BeamNG v0.40's vehicle controller has a temporary top
-- speed limit: a PID on the throttle against wheel speed, the one a factory
-- limiter uses, so any input device and either gearbox mode is held the same
-- way. It only takes throttle away: it never brakes, so a car arriving fast
-- coasts down to it. A car's reset takes it off, so it is put on again every
-- LIMIT_EVERY while wanted.
local lim = session.limiter

-- Run in the vehicle VM. Guarded down to the functions: a car whose main
-- controller is not BeamNG's (some mods), or an older game, has none, and the
-- car says which. `rm` names: tests/scope_test.lua scans these strings as code.
-- Level-one long strings: tests/garage_test.lua lifts the first level-two one
-- out of this file.
lim.ON = [=[
pcall(function ()
  local rmC = controller and controller.mainController
  local rmHas = rmC and rmC.setTopSpeedLimitTemporary and rmC.setTopSpeedLimitTemporaryActive
  if rmHas then
    rmC.setTopSpeedLimitTemporary(%.3f)
    rmC.setTopSpeedLimitTemporaryActive(true)
  end
  obj:queueGameEngineLua('raceManager.onLimiterAck(' .. tostring(obj:getID()) .. ',' .. (rmHas and 'true' or 'false') .. ')')
end)
]=]
lim.OFF = [=[
pcall(function ()
  local rmC = controller and controller.mainController
  if rmC and rmC.setTopSpeedLimitTemporaryActive then rmC.setTopSpeedLimitTemporaryActive(false) end
end)
]=]

local function send(vehId, mps, veh)
  if not veh then
    local ok, v = pcall(getObjectByID, vehId)
    veh = ok and v or nil
  end
  if not veh then return end
  pcall(veh.queueLuaCommand, veh, mps and string.format(lim.ON, mps) or lim.OFF)
end

-- The limit this car is held to by its limiter in m/s, and what holds it, or
-- nil. The warning's own rule (slow.applies, slow.pitApplies), where the admin
-- has the limiter on for it; in the pit lane under a caution, the lower. Set
-- LIMIT_UNDER below the number so the car settles at it, not just over.
function lim.wanted()
  local slow = session.slow
  local mps, kind = nil, nil
  if session.cautionSpeed.limiter and slow.applies() then
    mps, kind = slow.limitMps(), session.pacing and 'pace' or 'caution'
  end
  if slow.pitApplies() then
    local p = slow.pitMps()
    if not mps or p < mps then mps, kind = p, 'pit' end
  end
  if not mps then return nil end
  return math.max(mps - TUNE.LIMIT_UNDER, 1), kind
end

-- Off on the car it is on, now.
function lim.off()
  if lim.vehId == nil then return end
  send(lim.vehId, nil)
  lim.vehId, lim.mps, lim.kind, lim.due, lim.supported = nil, nil, nil, 0, nil
end

function lim.update(dt)
  local mps, kind = lim.wanted()
  local veh = mps and ownVehicle() or nil
  local id = veh and vehicleId(veh) or nil
  -- Not wanted any more, or on another car than ours now.
  if lim.vehId ~= nil and lim.vehId ~= id then lim.off() end
  if not id then return end
  lim.kind = kind
  lim.due = lim.due - dt
  if id == lim.vehId and mps == lim.mps and lim.due > 0 then return end
  lim.due = TUNE.LIMIT_EVERY
  lim.vehId, lim.mps = id, mps
  send(id, mps, veh)
end

-- Our car reset (a repair, a pit stop's service, a recovery): the reload took
-- the limiter off with everything else. On again this frame, not in a quarter
-- of a second.
function lim.onReset(vehId)
  if vehId ~= nil and vehId == lim.vehId then lim.due = 0 end
end

-- A car gone takes its limiter with it: nothing to switch off.
function lim.forget(vehId)
  if vehId ~= nil and vehId == lim.vehId then
    lim.vehId, lim.mps, lim.kind, lim.due, lim.supported = nil, nil, nil, 0, nil
  end
end

-- The car's answer: it has a limiter (true) or none (false). Told once per car
-- that has none: the warning is all it gets.
function M.onLimiterAck(vehId, has)
  vehId = tonumber(vehId)
  if vehId == nil or vehId ~= lim.vehId then return end
  lim.supported = has == true
  if not lim.supported and lim.toldNone ~= vehId then
    lim.toldNone = vehId
    pushNotice('pit', 'NO SPEED LIMITER ON THIS CAR',
      { sub = 'hold ' .. ((lim.kind == 'pit' and session.slow.pitShort or session.slow.cautionShort) or 'the speed')
        .. ' yourself', color = 'amber' })
    log('W', 'raceManager', 'Speed limiter: this car has none (vehicle ' .. tostring(vehId) .. ')')
  end
end
end

-- Age out both reset-side timers.
local function resetGuardUpdate(dt)
  local st = block.selfTeleport
  if st.left           > 0 then st.left           = st.left           - dt end
  if block.noticeLeft  > 0 then block.noticeLeft  = block.noticeLeft  - dt end
  local press = block.press
  if press then
    press.age = press.age + dt
    if press.left then press.left = press.left - dt end
    if (press.left and press.left <= 0) or press.age > block.PRESS_MAX then
      block.press = nil
    end
  end
end

-- Heading (hx, hy) to a quaternion standing a VEHICLE facing it. Vehicles face
-- -Y at identity, so a half-turn is baked in.
headingRot = function (hx, hy)
  local yaw  = math.atan2(hx, hy) + math.pi
  local half = yaw * 0.5
  return quat(0, 0, math.sin(half), math.cos(half))
end

-- THE GROUND UNDER A POINT, or nil (leave the height alone rather than guess).
-- One probe for grid generation, click placement, drags and reset relocation.
local function groundAt(x, y, z)
  if type(castRayStatic) ~= 'function' then return nil end
  z = tonumber(z) or 0
  -- STRAIGHT DOWN FROM THE POINT first: probing from high above returns the
  -- HIGHEST surface (a bridge deck, a roof, a canopy), and liftAboveGround then
  -- stranded gates in the sky. The epsilon catches a gate resting on the surface.
  local ok, dist = pcall(castRayStatic, vec3(x, y, z + 0.05), vec3(0, 0, -1),
    TUNE.GROUND_PROBE_DOWN)
  if ok and type(dist) == 'number' and dist < TUNE.GROUND_PROBE_DOWN then
    return z + 0.05 - dist
  end
  -- Nothing below: the point is buried. Walk UP in short steps, each ray only
  -- long enough to reach back down, so the LOWEST surface above it wins and a
  -- bridge or roof overhead is never reached.
  for _, up in ipairs(TUNE.GROUND_RESCUE_STEPS) do
    local from = z + up
    ok, dist = pcall(castRayStatic, vec3(x, y, from), vec3(0, 0, -1), up + 0.1)
    if ok and type(dist) == 'number' and dist <= up then
      return from - dist
    end
  end
  return nil
end

-- Lift a point so it clears the ground under it by at least `clear` meters.
-- Points already higher than that are left exactly where they are: this rescues
-- a buried thing without flattening a gate deliberately placed up on a bridge.
local function liftAboveGround(x, y, z, clear)
  local g = groundAt(x, y, z)
  if not g then return z end
  local floor = g + (clear or TUNE.GROUND_CLEAR)
  return (z < floor) and floor or z
end

-- Lower a gate by `step`, never past the ground and never into ground we cannot
-- see: the probe happens BEFORE the move, so no ground means no drop.
local function lowerToGround(x, y, z, step, clear)
  clear = clear or TUNE.GROUND_CLEAR
  local g = groundAt(x, y, z)
  if not g then return z end
  local floor = g + clear
  local want = z - math.abs(step)
  return (want < floor) and floor or want
end

-- Respawn height for `wp` from the road the car drove at the crossing, never
-- the gate's z (a clicked gate can sit ON an arch over the road). nil when
-- unknown. A table field for the locals ceiling.
function snapshot.trackZ(wp)
  local c = snapshot.crossed
  if not wp or c.wp ~= wp or type(castRayStatic) ~= 'function' then return nil end
  local road = groundAt(c.x, c.y, c.z)
  if not road then return nil end
  -- The surface at the gate's center NEAREST the road, both ways: a probe down
  -- would miss a banking crossed low and find the terrain under a mesh track.
  local below, above
  local ok, dist = pcall(castRayStatic, vec3(wp.x, wp.y, road + 0.05),
    vec3(0, 0, -1), TUNE.GROUND_PROBE_DOWN)
  if ok and type(dist) == 'number' and dist < TUNE.GROUND_PROBE_DOWN then
    below = road + 0.05 - dist
  end
  for _, up in ipairs(TUNE.RESPAWN_SEARCH_UP) do
    ok, dist = pcall(castRayStatic, vec3(wp.x, wp.y, road + up), vec3(0, 0, -1), up + 0.1)
    if ok and type(dist) == 'number' and dist <= up then
      above = road + up - dist
      break
    end
  end
  local g = below
  if above and (not g or (above - road) < (road - g)) then g = above end
  if not g then return nil end
  -- At the height the car rode through the gate (a truck is taller), capped.
  local ride = c.z - road
  if ride < TUNE.GROUND_CLEAR then ride = TUNE.GROUND_CLEAR end
  if ride > TUNE.RESPAWN_RIDE_MAX then ride = TUNE.RESPAWN_RIDE_MAX end
  return g + ride
end

-- "Last Checkpoint": stand the car on a gate's center facing the direction of
-- travel, flagged as our own teleport, and make it the last good position.
local function relocateToGate(wp)
  -- ownVehicle(), as every teleport here: moving a rival's car on this client
  -- fights BeamMP's sync and tears the car apart.
  local veh = ownVehicle()
  if not veh or not wp then return false end
  -- Facing the way the car was GOING: a gate driven both ways stores one
  -- heading, and a head-on layout would respawn half the field into the other.
  local hx, hy = wp.hx, wp.hy
  if lastGateBack and wp == lastGate then hx, hy = -hx, -hy end
  local rot = headingRot(hx, hy)
  -- trackZ answers from where the car drove; the lift is the fallback for an
  -- old layout's gate sitting on the surface (a car's origin there is half
  -- underground).
  local z = snapshot.trackZ(wp) or liftAboveGround(wp.x, wp.y, wp.z, TUNE.GROUND_CLEAR)
  noteSelfTeleport(wp.x, wp.y, z)
  local ok = pcall(function ()
    veh:setPositionRotation(wp.x, wp.y, z, rot.x, rot.y, rot.z, rot.w)
  end)
  if ok then
    snapshot.pos = vec3(wp.x, wp.y, z)
    snapshot.rot = rot
  else
    block.selfTeleport.left = 0
  end
  return ok
end

-- Toward the gate along BeamNG's road route, as a unit (x, y), or nil: no road
-- graph, off the road, or no route. A straight line to a gate past a hairpin
-- points backwards; the route goes round it.
function snapshot.pathDir(pos, wp)
  if not (map and type(map.getPointToPointPath) == 'function' and type(map.getMap) == 'function') then
    return nil
  end
  local dx, dy
  pcall(function ()
    local nodes = map.getMap().nodes
    if type(map.findClosestRoad) == 'function' then
      local n1, n2, dist = map.findClosestRoad(vec3(pos.x, pos.y, pos.z), 20)
      local a, b = n1 and nodes[n1], n2 and nodes[n2]
      if not (a and b and dist) then return end
      if dist > math.max(a.radius or 0, b.radius or 0) + TUNE.RESET_ROAD_MARGIN then return end
    end
    local path = map.getPointToPointPath(vec3(pos.x, pos.y, pos.z), vec3(wp.x, wp.y, wp.z))
    if type(path) ~= 'table' or #path < 2 then return end
    -- The node nearest the car among the first few, then the first one past it
    -- far enough to aim at. path[1] can be behind the car.
    local near, nearD = 1, math.huge
    for i = 1, math.min(#path, 4) do
      local n = nodes[path[i]]
      if n then
        local ex, ey = n.pos.x - pos.x, n.pos.y - pos.y
        local e = ex * ex + ey * ey
        if e < nearD then near, nearD = i, e end
      end
    end
    local ahead = TUNE.RESET_PATH_AHEAD * TUNE.RESET_PATH_AHEAD
    for i = near + 1, #path do
      local n = nodes[path[i]]
      if n then
        local ex, ey = n.pos.x - pos.x, n.pos.y - pos.y
        if ex * ex + ey * ey >= ahead then dx, dy = ex, ey; break end
      end
    end
  end)
  if not dx then return nil end
  local d = math.sqrt(dx * dx + dy * dy)
  if d < 1e-6 then return nil end
  return dx / d, dy / d
end

-- KEPT, OFF: the 0.18.5 aim, the road under the car signed by the straight line
-- to the gate (cx, cy). Called from nowhere: on a hairpin the sign flips it
-- backwards. courseDir would call it in place of pathDir if a build loses
-- map.getPointToPointPath but keeps findClosestRoad.
function snapshot.roadTangentDir(pos, cx, cy)
  if not (map and type(map.findClosestRoad) == 'function' and type(map.getMap) == 'function') then
    return nil
  end
  local tx, ty
  pcall(function ()
    local n1, n2, dist = map.findClosestRoad(vec3(pos.x, pos.y, pos.z), 20)
    if not n1 or not n2 or not dist then return end
    local nodes = map.getMap().nodes
    local a, b = nodes[n1], nodes[n2]
    if not a or not b then return end
    if dist > math.max(a.radius or 0, b.radius or 0) + TUNE.RESET_ROAD_MARGIN then return end
    local x, y = b.pos.x - a.pos.x, b.pos.y - a.pos.y
    local l = math.sqrt(x * x + y * y)
    if l < 1e-6 then return end
    x, y = x / l, y / l
    local dot = x * cx + y * cy
    if math.abs(dot) < 0.5 then return end
    if dot < 0 then x, y = -x, -y end
    tx, ty = x, y
  end)
  return tx, ty
end

-- The way to the checkpoint this car must clear next, as a unit (x, y), or nil
-- with no route. Wherever the car is, it points at THAT gate: along the road
-- route where the map has one, else straight at it. Never a road direction
-- flipped to match, which turned cars round on a hairpin.
-- A table field rather than a local: see the locals ceiling note on `block`.
function snapshot.courseDir(pos)
  if #track.route == 0 then return nil end
  local wp = branch.nearestAt(session.armedWp, pos)
  if not wp then return nil end
  local cx, cy = wp.x - pos.x, wp.y - pos.y
  local d = math.sqrt(cx * cx + cy * cy)
  if d < TUNE.RESET_FACE_NEAR then
    -- On top of the gate: its heading, turned to agree with the way in.
    cx, cy = wp.hx or 0, wp.hy or 1
    local from = lastGate ~= wp and lastGate or nil
    if from and cx * (wp.x - from.x) + cy * (wp.y - from.y) < 0 then cx, cy = -cx, -cy end
    d = math.sqrt(cx * cx + cy * cy)
    if d < 1e-6 then return nil end
    return cx / d, cy / d
  end
  local px, py = snapshot.pathDir(pos, wp)
  if px then return px, py end
  return cx / d, cy / d
end

-- Turn the car where it stands to face the course, after an in-place reset:
-- the way it was last driven, else the next gate. Left alone inside
-- TUNE.RESET_FACE_TOLERANCE. Position is untouched. `at` is where a teleport
-- this frame just put it, which getPosition may not show yet.
function snapshot.faceCourse(veh, at)
  if not veh then return false end
  local pos, fwd, up
  pcall(function ()
    pos = at or veh:getPosition()
    fwd = veh:getDirectionVector()
  end)
  if not pos or not fwd then return false end
  local cx, cy = snapshot.travelDir(pos)
  if not cx then cx, cy = snapshot.courseDir(pos) end
  if not cx then return false end
  local fl = math.sqrt(fwd.x * fwd.x + fwd.y * fwd.y)
  if fl > 1e-6
    and (fwd.x * cx + fwd.y * cy) / fl >= math.cos(math.rad(TUNE.RESET_FACE_TOLERANCE)) then
    return false
  end
  -- Keep the car's own up on a slope or banking: yaw alone would level it and
  -- dig a bumper into the hill. Same call BeamNG's recovery uses.
  local rot = nil
  if type(quatFromDir) == 'function' then
    pcall(function ()
      up = veh:getDirectionVectorUp()
      local k = cx * up.x + cy * up.y
      local dx, dy, dz = cx - up.x * k, cy - up.y * k, -up.z * k
      local dl = math.sqrt(dx * dx + dy * dy + dz * dz)
      if dl > 1e-6 then
        rot = quatFromDir(vec3(-dx / dl, -dy / dl, -dz / dl), vec3(up.x, up.y, up.z))
      end
    end)
  end
  rot = rot or headingRot(cx, cy)
  noteSelfTeleport(pos.x, pos.y, pos.z)
  local ok = pcall(function ()
    veh:setPositionRotation(pos.x, pos.y, pos.z, rot.x, rot.y, rot.z, rot.w)
  end)
  if ok then
    snapshot.pos = vec3(pos.x, pos.y, pos.z)
    snapshot.rot = rot
    log('I', 'raceManager', 'In-place reset turned to face the course')
  else
    block.selfTeleport.left = 0
  end
  return ok
end

-- Turn the car once the reset has settled, not inside the reset hook: BeamNG's
-- recovery places the car after the hook fires and put the spun heading back.
function snapshot.faceSoon()
  snapshot.face = { left = TUNE.RESET_FACE_DELAY, window = TUNE.RESET_FACE_WINDOW, turns = 0 }
end

-- Every frame: apply the waiting turn, and apply it again if something turns
-- the car back inside the window. Dropped the moment the driver moves off.
function snapshot.faceUpdate(dt)
  local f = snapshot.face
  if not f then return end
  f.left, f.window = f.left - dt, f.window - dt
  if f.window <= 0 or f.turns >= TUNE.RESET_FACE_TURNS or not sessionRunning()
      or session.spectatorLock or session.gridFrozen then
    snapshot.face = nil
    return
  end
  if f.left > 0 then return end
  f.left = TUNE.RESET_FACE_DELAY
  local veh = ownVehicle()
  if not veh then snapshot.face = nil return end
  local moving = false
  pcall(function ()
    local v = veh:getVelocity()
    moving = (v.x * v.x + v.y * v.y) > TUNE.RESET_FACE_STILL * TUNE.RESET_FACE_STILL
  end)
  if moving then snapshot.face = nil return end
  if snapshot.faceCourse(veh) then f.turns = f.turns + 1 end
end

-- Undo a reset the driver was not entitled to: put the car back where it was.
local function restoreLastGoodPosition()
  local veh = ownVehicle()      -- a teleport: see relocateToGate
  if not veh or not snapshot.pos then return false end
  local rot = snapshot.rot or quat(0, 0, 0, 1)
  -- Armed BEFORE the teleport: its hook can arrive on this frame (the old loop).
  noteSelfTeleport(snapshot.pos.x, snapshot.pos.y, snapshot.pos.z)
  local ok = pcall(function ()
    veh:setPositionRotation(snapshot.pos.x, snapshot.pos.y, snapshot.pos.z,
      rot.x, rot.y, rot.z, rot.w)
  end)
  if not ok then block.selfTeleport.left = 0 end
  return ok
end

-- A reset in a live drag ladder that the filter did not see (the Pause menu's):
-- the car goes back where it was. The repair stands: nothing undoes one.
function block.dragRefuse()
  local restored = restoreLastGoodPosition()
  if block.noticeLeft > 0 then return end
  block.noticeLeft = block.NOTICE_EVERY
  pushNotice('reset', 'RESET BLOCKED: no resets in the drag ladder', { color = 'amber' })
  log('W', 'raceManager', 'Drag reset blocked (position '
    .. (restored and 'restored' or 'NOT restored') .. ')')
end

-- BeamNG's recovery hooks, queued from the vehicle VM: they bracket one Recover
-- press (see block.press).
function M.onStartRecovering()
  block.press = { counted = false, left = nil, age = 0 }
end

function M.onStopRecovering()
  if block.press then block.press.left = block.PRESS_GRACE end
end

-- BeamNG hook, for every vehicle: filter to our own first.
function M.onVehicleResetted(vehId)
  -- A RESET RELOADS THE CAR'S VM, which drops setGhostEnabled while the
  -- bookkeeping still says ghosted. Any car: a rival's copy when they reset,
  -- ours, and our own teleports (they report as resets). Put it back at once.
  ghost.reassert(vehId)
  M.contactsReset(vehId)    -- any car: where it was, and its damage, are gone
  -- Ours only: the attached car may be a rival's.
  if not isOwnVehicle(vehId) then return end
  local veh = ownVehicle()
  if not veh or vehicleId(veh) ~= vehId then return end
  -- A map lap being recorded is thrown away: the path jumps.
  M.trackMapReset(vehId)
  -- EVERY reset of ours moves the car in a frame or few (a repair, a recovery,
  -- the last checkpoint, our own restore), and that segment can cut through
  -- gates: no checkpoint skip is read from it.
  branch.skipQuiet()
  -- Nor a pit lane crossing. And the reset reloaded the car's VM, which took
  -- the speed limiter off: on again now (a pit stop's repair is one of these).
  pit.lane.prev = nil
  session.limiter.onReset(vehId)
  pit.onReset()
  pit.wear.onReset(vehId)
  -- And the tanks: a reset refills them (no refuel on reset puts it back).
  session.refuel.onReset(vehId)
  -- Our own teleport's echo: never counted, blocked or reported.
  if isSelfTeleportEcho() then
    -- ...but it reloaded the VM and dropped the freeze: put a wanted hold back
    -- here, the one moment it is known to be lost.
    if holdWanted then
      setLocalVehicleFrozen(true, holdWanted)
      log('I', 'raceManager', 'Hold re-applied after placement reset (' .. tostring(holdWanted) .. ')')
    end
    return
  end
  if session.spectatorLock then
    -- Out of the session: a spectator may recover their car, free. The reset
    -- reloads the VM, so the finished ghost and the input block are re-applied
    -- (forced, since the action set may have been re-registered).
    spectate.setInputsBlocked(false)   -- force the next call to re-apply
    spectate.setInputsBlocked(session.spectatorLock == 'derby')
    if session.spectatorLock ~= 'derby' then ghost.setFinished(true) end
    -- ...but not a drag driver stood down for a pass: still in the ladder.
    if block.dragLive() then block.dragRefuse() else pit.wear.onDriverReset(vehId) end
    return
  end
  -- A bystander is out of the race too: never counted, refused, ghosted again
  -- (theirs already is, re-asserted above) or pulled back onto the track.
  if isBystander and (sessionRunning() or session.phase == 'countdown') then
    pit.wear.onDriverReset(vehId)
    return
  end

  -- A driver reset on the grid dropped the freeze: back on the slot, pinned,
  -- this frame.
  if holdWanted then
    hold.restore('driver reset while held on the grid')
    pushNotice('grid', 'Reset on the grid: you are back on your slot and held')
    return
  end

  if block.dragLive() then
    block.dragRefuse()
    return
  end

  -- Ghost armed HERE, before deciding what the reset was worth: every branch
  -- below (in place, checkpoint, even a blocked restore) can put the car inside
  -- another. Qualifying too: welding is physics, not regulations.
  if ghost.rules.onReset and (session.phase == 'racing' or session.phase == 'qualifying') then
    ghost.arm()
  end

  -- The second reset of one held Recover is the same reset: neither counted nor
  -- refused. One per press, so a lost stop hook cannot hand out free resets.
  local press = block.press
  local repeatOfPress = press ~= nil and press.counted
  if repeatOfPress then block.press = nil end

  if resetsEnforced() and session.resetsUsed >= session.maxResets and not repeatOfPress then
    -- Over the allowance. The inputs are already filtered, so this is a path the
    -- filter cannot see: put the car back and tell the server.
    local restored = restoreLastGoodPosition()
    -- A held key fires this repeatedly: the block runs every time, the talk is
    -- throttled.
    if block.noticeLeft <= 0 then
      block.noticeLeft = block.NOTICE_EVERY
      if inMultiplayer() then TriggerServerEvent('RM_ResetDenied', '') end
      -- Said on the refusal, not when the last one is spent: being refused is
      -- what changes the driver's options. Every attempt says it again.
      if session.maxResets == 0 then
        pushNotice('resetsout', 'No resets in this session',
          { sub = 'You are on your own out there', color = 'amber' })
      else
        pushNotice('resetsout', "Uh oh! You're out of resets",
          { sub = 'All ' .. session.maxResets .. ' used', color = 'amber' })
      end
      log('W', 'raceManager', 'Reset blocked: allowance of ' .. session.maxResets
        .. ' exhausted (position ' .. (restored and 'restored' or 'NOT restored') .. ')')
    end
    -- No pushRouteState: a blocked reset changes nothing in it.
    return
  end

  -- Allowed.
  pit.wear.onDriverReset(vehId)
  -- "Last Checkpoint" moves the car to the last gate crossed (before the first
  -- gate it falls back to in place).
  if session.resetMode == 'checkpoint' and session.phase == 'racing' and lastGate and not session.gridFrozen then
    relocateToGate(lastGate)
    -- Moved to a checkpoint, on the track: out of the pit lane (with no gates,
    -- the stall radius reads it again on the next frame).
    pit.lane.inside = false
  elseif sessionRunning() and not session.gridFrozen then
    -- BOTH RESET KEYS MEAN THE SAME THING: the recovery key's teleport to a
    -- spawn point is undone. Measured against prevPos (snapshot.pos is up to
    -- 0.25 s old: a fast car looks teleported), read DIRECTLY (sampledVehicle
    -- caches the pre-teleport position this frame), and on ownVehicle().
    local was = session.prevPos
    local veh = ownVehicle()
    local pos = nil
    if veh then pcall(function () pos = veh:getPosition() end) end
    if pos and was then
      local dx, dy, dz = pos.x - was.x, pos.y - was.y, pos.z - was.z
      if (dx * dx + dy * dy + dz * dz) > (TUNE.RECOVER_SNAP_RANGE * TUNE.RECOVER_SNAP_RANGE) then
        noteSelfTeleport(was.x, was.y, was.z)
        pcall(function ()
          local rot = veh:getRotation()
          veh:setPositionRotation(was.x, was.y, was.z, rot.x, rot.y, rot.z, rot.w)
        end)
        pushNotice('reset', 'Recovered in place: a race reset does not move you off the track')
        log('I', 'raceManager', 'Undid a recovery teleport during a session')
      end
    end
    -- And facing the course: both keys keep a heading that can be backwards.
    snapshot.faceSoon()
  elseif practice.on and not session.gridFrozen and snapshot.PRACTICE_FACE then
    -- KEPT, OFF (see PRACTICE_FACE): outside a race a reset is left to BeamNG.
    snapshot.faceCourse(ownVehicle())
  end

  -- EVERY legal reset makes the new position the good one, unlimited resets
  -- included, or the next press drags the car back to the first reset. prevPos
  -- is RE-SEEDED, never cleared: a nil leaves the next recovery nothing to undo.
  snapshot.left = 0
  do
    local _, nowPos = sampledVehicle()
    if nowPos then
      -- In place, as checkGates does.
      local pp = session.prevPos
      if pp then
        pp.x, pp.y, pp.z = nowPos.x, nowPos.y, nowPos.z
      else
        session.prevPos = { x = nowPos.x, y = nowPos.y, z = nowPos.z }
      end
    end
  end
  if resetsEnforced() then
    if repeatOfPress then return end
    if press then press.counted = true end
    session.resetsUsed = session.resetsUsed + 1
    if inMultiplayer() then TriggerServerEvent('RM_VehicleReset', '') end
    local left = session.maxResets - session.resetsUsed
    -- The last one is still just a tally; "out" is said on the next refusal.
    pushNotice('reset', string.format('Reset %d/%d used: %d left', session.resetsUsed, session.maxResets, left))
    pushRouteState()
    return
  end

  -- UNLIMITED RESETS ARE NOT TALLIED, but the reset penalty rules on each one,
  -- and the server only knows of a reset it is told about.
  if session.resetRule.enabled and session.phase == 'racing' and session.sessionKind == 'race' then
    if repeatOfPress then return end
    if press then press.counted = true end
    if inMultiplayer() then TriggerServerEvent('RM_VehicleReset', '') end
    return
  end

  -- Demo derby: no resets at all while one is running and we are in it.
  if derbyResetsEnforced() then
    if true then
      local restored = restoreLastGoodPosition()
      if block.noticeLeft <= 0 then
        block.noticeLeft = block.NOTICE_EVERY
        if inMultiplayer() then TriggerServerEvent('RM_DerbyResetDenied', '') end
        pushNotice('reset', 'RESET BLOCKED: no resets in a derby')
        log('W', 'raceManager', 'Derby reset blocked (position '
          .. (restored and 'restored' or 'NOT restored') .. ')')
      end
      return
    end
  end
end

-- BeamNG hook: a vehicle appeared.
function M.onVehicleSpawned(vehId)
  -- It may be ours: look again rather than trust the last "none".
  ownCar.noneUntil = -1
  -- A new car re-declares its configuration, shortly (not knowable yet).
  armVehicleConfigReport()
  -- Our car appearing somewhere is no checkpoint skip.
  if isOwnVehicle(vehId) then branch.skipQuiet() end
  if not holdWanted then pit.wear.onSpawned(vehId) end
  if vehId ~= nil then ghost.born[vehId] = localTime end
  -- Whose it is BeamMP files only after this hook: the sweep asks next frame.
  ghost.refresh = 0
  -- A car appearing under a field-wide ghost is ghosted now, not at the next
  -- sweep: a mass respawn is exactly when cars appear.
  if next(ghost.field) ~= nil and not isOwnVehicle(vehId) then
    local got, veh = pcall(getObjectByID, vehId)
    for reason in pairs(ghost.field) do
      ghost.reason(vehId, reason, true, got and veh or nil)
    end
  end
  -- A spectator's new car starts solid: ghost it now, not at the next sweep.
  if ghost.ownOut() and isOwnVehicle(vehId) then ghost.syncBystander() end
  -- A car reloaded on a held grid arrives unfrozen: back on the slot, held.
  if holdWanted and isOwnVehicle(vehId) then
    hold.restore('vehicle respawned while held on the grid')
    pushNotice('grid', 'Back on your grid slot, held for the countdown')
  end
  if not session.spectatorLock then return end
  if not isOwnVehicle(vehId) then return end
  -- A spectator spawned a fresh car: re-apply the input block (the spawn may
  -- re-register the action set) and, for a race finisher, the ghost: a new car
  -- starts solid and could be driven into the race.
  spectate.setInputsBlocked(false)
  spectate.setInputsBlocked(session.spectatorLock == 'derby')
  if session.spectatorLock ~= 'derby' then
    ghost.setFinished(true)
    pushNotice('spectate', 'Your car is a ghost: nobody still racing can touch it')
  else
    pushNotice('spectate', 'You are spectating until the session ends')
  end
  log('W', 'raceManager', 'Vehicle spawned in spectator mode ('
    .. tostring(session.spectatorLock) .. ')')
end

-- BeamNG hook: a vehicle is removed. Id-keyed state is dropped: ids are REUSED,
-- and the next car would inherit a ghost (or the belief it is ghosted).
-- BeamNG hook: the player switched cars. The next frame's segment runs from
-- one car to the other, which is no checkpoint skip.
function M.onVehicleSwitched()
  ownCar.noneUntil = -1
  branch.skipQuiet()
  -- Into a rival we switched off (BeamMP's player list can): back on.
  local id = vehicleId(playerVehicle())
  if id and ghost.off[id] then ghost.reassert(id) end
end

function M.onVehicleDestroyed(vehId)
  if vehId == nil then return end
  if ownCar.id == vehId then ownCar.id = nil end
  session.limiter.forget(vehId)
  pit.wear.forget(vehId)
  ghost.veh[vehId]     = nil
  ghost.applied[vehId] = nil
  ghost.left[vehId]    = nil
  ghost.alpha[vehId]   = nil
  ghost.off[vehId]     = nil
  ghost.waking[vehId]  = nil
  ghost.born[vehId]    = nil
  ghost.finishedRemote[vehId] = nil
  for pid, id in pairs(ghost.remoteVeh) do
    if id == vehId then ghost.remoteVeh[pid] = nil end
  end
  for key, id in pairs(ghost.practiceRemote) do
    if id == vehId then ghost.practiceRemote[key] = false end
  end
  if ghost.practiceOwn == vehId then ghost.practiceOwn = nil end
  if M.radarForget then M.radarForget(vehId) end
  M.contactsForget(vehId)
  -- Our own car gone ends our ghost: nothing is left to restore.
  if ghost.own.vehId == vehId then
    ghost.own.vehId    = nil
    ghost.own.settling = false
    ghost.own.left     = 0
    ghost.own.total    = 0
    ghost.own.blocked  = 0
    ghost.own.warned   = false
    if inMultiplayer() then TriggerServerEvent('RM_GhostEnd', '') end
  end
end

-- ===========================================================================
-- Starting grid: placement, assignment and the hold until GO
-- ===========================================================================
-- Slots travel with the layout; the server assigns each driver a slot and this
-- client places and holds its own car (the server has no physics).

-- Who imposed the hold: 'race' (grid) or 'derby' (form-up), so a race phase
-- change never releases a car held for a derby, or the other way round.
local freezeSource = nil

-- Freezing a car, through core_vehicleBridge.executeAction(veh, 'setFreeze')
-- as BeamNG's career code does: a queued `controller.setFreeze(1)` reported
-- success and did nothing. The direct call is the fallback for older builds.
setLocalVehicleFrozen = function (frozen, source)
  -- OUR car: freezing a rival's on this client fights BeamMP's sync and the car
  -- detonates for everyone watching it.
  local veh = ownVehicle()
  if not veh then return false end
  local want = frozen and true or false
  local ok = false
  if core_vehicleBridge and core_vehicleBridge.executeAction then
    ok = pcall(core_vehicleBridge.executeAction, veh, 'setFreeze', want)
  end
  if not ok then
    ok = pcall(function ()
      veh:queueLuaCommand('controller.setFreeze(' .. (want and '1' or '0') .. ')')
    end)
  end
  if ok then
    session.gridFrozen = want
    freezeSource = want and (source or 'race') or nil
  end
  return ok
end

-- How far `veh`'s ref node (what getPosition and setPositionRotation use) sits
-- over its lowest point, from the spawn box as stock spawn.lua stacks a
-- trailer. GROUND_CLEAR when it cannot be measured.
function hold.refHeight(veh)
  local ok, h = pcall(function ()
    local bb = veh:getSpawnWorldOOBB()
    if not bb then return nil end
    local p, c, up = veh:getPosition(), bb:getCenter(), veh:getDirectionVectorUp()
    return (p.x - c.x) * up.x + (p.y - c.y) * up.y + (p.z - c.z) * up.z
      + math.abs(bb:getHalfExtents().z)
  end)
  if ok and type(h) == 'number' and h >= 0 and h <= TUNE.REF_HEIGHT_MAX then return h end
  return TUNE.GROUND_CLEAR
end

-- The ref-node height that stands `veh` on slot `sp` with SLOT_DROP to fall.
-- The slot's height is held to its band, the ground probed under its footprint
-- down to SLOT_SINK_MAX under it, so a layout saved when slots floated half a
-- meter up (or any lifted gate or derby start) still lands on the ground.
function hold.carZ(sp, veh)
  local z = tonumber(sp.z) or 0
  local ok, top = pcall(branch.footGround, sp, z)
  if ok and type(top) == 'number' then
    z = math.min(math.max(z, top - TUNE.SLOT_SINK_MAX), top)
  end
  return z + hold.refHeight(veh) + TUNE.SLOT_DROP
end

-- Put our car on a start position, facing down the track (headingRot).
-- Returns ok and the height used, which is what a hold puts the car back to.
placeOnStartPosition = function (sp, keep)
  local veh = ownVehicle()      -- a teleport: see relocateToGate
  if not veh or not sp then return false end
  local rot = headingRot(sp.hx, sp.hy)
  local z = hold.carZ(sp, veh)
  -- `keep`: damage and fuel stay as they are (hold.moveKeep).
  if keep and hold.moveKeep(veh, sp.x, sp.y, z, rot) then return true, z end
  -- Our own teleport: being gridded never costs an allowance.
  noteSelfTeleport(sp.x, sp.y, z)
  local ok = pcall(function ()
    veh:setPositionRotation(sp.x, sp.y, z, rot.x, rot.y, rot.z, rot.w)
  end)
  if not ok then block.selfTeleport.left = 0 end
  return ok, z
end

-- Holding a car for a standing start: place it, freeze ONCE, leave it alone.
-- Each freeze re-pins the car and resets the drivetrain, so repeating it
-- bleeds the revs and drops a pre-selected gear. One path for both modes.
local function requestHold(source)
  holdWanted = source
  local ok = setLocalVehicleFrozen(true, source)
  if ok then
    pushRouteState()
    log('I', 'raceManager', 'Hold requested (' .. tostring(source) .. ')')
  else
    -- Never quietly: an unheld car looks like a start that has not begun.
    log('W', 'raceManager', 'Hold (' .. tostring(source) .. ') could not be applied')
  end
  return ok
end

-- KEEP THE DAMAGE: setPositionRotation is a vehicle reset, which repairs the
-- car and refuels it. This moves the ref node's cluster instead, as the game's
-- own drop-at-camera-without-reset does (server/commands.lua); a part already
-- broken off stays where it fell. Nothing to echo, so no noteSelfTeleport.
-- False when the engine refused, and the caller resets the car after all.
function hold.moveKeep(veh, x, y, z, rot)
  local ok, err = pcall(function ()
    local ref = veh:getRefNodeId()
    local turn = quat(veh:getClusterRotationSlow(ref)):inversed() * rot
    veh:setClusterPosRelRot(ref, x, y, z, turn.x, turn.y, turn.z, turn.w)
    veh:applyClusterVelocityScaleAdd(ref, 0, 0, 0, 0)
    veh:setOriginalTransform(x, y, z, rot.x, rot.y, rot.z, rot.w)
  end)
  if not ok then
    log('W', 'raceManager', 'Move without a reset failed, resetting instead: ' .. tostring(err))
  end
  return ok
end

-- Put a held car back on its slot, facing down the track, frozen. Shared by the
-- drift watch, a grid reset, a grid respawn and the server's correction. A
-- table field: onVehicleResetted, far above, calls it.
function hold.restore(reason)
  if not holdWanted then return false end
  local veh = ownVehicle()
  if not veh then return false end
  -- Where it settled, or the slot itself during the settle window.
  local to = hold.anchor or hold.slot
  if to then
    local rot = hold.rot or quat(0, 0, 0, 1)
    -- Placed without a reset (drag repair off): put back the same way.
    if not (hold.keep and hold.moveKeep(veh, to.x, to.y, to.z, rot)) then
      noteSelfTeleport(to.x, to.y, to.z)
      local ok = pcall(function ()
        veh:setPositionRotation(to.x, to.y, to.z, rot.x, rot.y, rot.z, rot.w)
      end)
      if not ok then block.selfTeleport.left = 0 end
    end
    -- Dropped again, so it settles again before anything measures it.
    hold.anchor = nil
    hold.settleLeft = TUNE.HOLD_SETTLE_GRACE
  end
  -- After the teleport: its reset echo would reload the VM and drop the freeze.
  setLocalVehicleFrozen(true, holdWanted)
  hold.corrections = hold.corrections + 1
  -- Logged on the cooldown; the count keeps the total honest.
  if hold.correctLeft <= 0 then
    log('W', 'raceManager', string.format(
      'Grid hold restored (%s): correction #%d', tostring(reason), hold.corrections))
  end
  hold.correctLeft = TUNE.HOLD_CORRECT_COOLDOWN
  return true
end

-- Watch a held car and report where it is. Locally a car off its slot is put
-- back (fix the symptom, not each cause); the server is told on a steady
-- cadence, so a modified client still has the server behind it. Nothing is
-- enforced until the car has SETTLED onto its suspension. A car merely moving
-- is re-frozen where it stands (no teleport, no reset); one that has LEFT its
-- slot is teleported back.
local function holdUpdate(dt)
  if hold.correctLeft > 0 then hold.correctLeft = hold.correctLeft - dt end
  if not holdWanted then
    hold.reportLeft = 0
    return
  end
  local veh = ownVehicle()
  if not veh then return end
  local ok, pos, vel = pcall(function ()
    return veh:getPosition(), veh:getVelocity()
  end)
  if not ok or not pos then return end

  local speed = 0
  if vel then speed = math.sqrt(vel.x * vel.x + vel.y * vel.y + vel.z * vel.z) end

  -- Reported whatever enforcement decides, settling included, every
  -- HOLD_REPORT_EVERY.
  if inMultiplayer() then
    hold.reportLeft = hold.reportLeft - dt
    if hold.reportLeft <= 0 then
      hold.reportLeft = TUNE.HOLD_REPORT_EVERY
      TriggerServerEvent('RM_HoldPos', jsonEncode({
        x = pos.x, y = pos.y, z = pos.z, slot = session.gridSlot,
      }))
    end
  end

  -- Settling: left alone until it stops moving or the grace runs out.
  if hold.settleLeft > 0 then
    hold.settleLeft = hold.settleLeft - dt
    -- Settling is vertical. Moving ACROSS the ground is leaving, measured from
    -- the slot (there is no anchor yet).
    local away = 0
    if hold.slot then
      local ax, ay = pos.x - hold.slot.x, pos.y - hold.slot.y
      away = math.sqrt(ax * ax + ay * ay)
    end
    if away > TUNE.HOLD_DRIFT then
      -- The notice is throttled (restore re-arms the settle window, so a shoved
      -- car stays in this branch: unthrottled it was 120 UI pushes a second).
      -- The correction itself runs every frame: it is idempotent.
      local announce = hold.correctLeft <= 0
      if announce then
        hold.correctLeft = TUNE.HOLD_CORRECT_COOLDOWN
        hold.corrections = hold.corrections + 1
      end
      hold.restore(string.format('left the slot (%.2fm) before settling', away))
      if announce then
        pushNotice('grid', 'Hold the car, the countdown has not finished')
      end
      return
    end
    local waited = TUNE.HOLD_SETTLE_GRACE - hold.settleLeft
    if hold.settleLeft > 0
       and (waited < TUNE.HOLD_SETTLE_MIN or speed > TUNE.HOLD_SETTLED_SPEED) then
      return
    end
    hold.settleLeft = 0
    hold.anchor = vec3(pos.x, pos.y, pos.z)
    log('I', 'raceManager', string.format(
      'Grid hold settled at (%.2f, %.2f, %.2f)', pos.x, pos.y, pos.z))
    return
  end

  if hold.anchor then
    -- HORIZONTAL distance only: sagging and kerbs move a car vertically.
    local dx = pos.x - hold.anchor.x
    local dy = pos.y - hold.anchor.y
    local drift = math.sqrt(dx * dx + dy * dy)
    if drift > TUNE.HOLD_DRIFT then
      -- Off the slot: put it back every frame (idempotent; a car whose freeze
      -- will not take must not ratchet forward). Only the notice is throttled,
      -- and the throttle has to be armed here too.
      local announce = hold.correctLeft <= 0
      if announce then
        hold.correctLeft = TUNE.HOLD_CORRECT_COOLDOWN
        hold.corrections = hold.corrections + 1
      end
      hold.restore(string.format('%.2fm off the slot at %.1f m/s', drift, speed))
      if announce then
        pushNotice('grid', 'Hold the car, the countdown has not finished')
      end
      return
    end
    if speed > TUNE.HOLD_CREEP_SPEED then
      -- Moving on its slot: the freeze is lost. Re-pin it where it stands.
      setLocalVehicleFrozen(true, holdWanted)
      if hold.correctLeft <= 0 then
        hold.correctLeft = TUNE.HOLD_CORRECT_COOLDOWN
        hold.corrections = hold.corrections + 1
        log('W', 'raceManager', string.format(
          'Grid hold re-pinned a car moving at %.2f m/s on its slot', speed))
      end
      return
    end
  end

end

-- GO, or any exit from the start procedure: release the car. `source` names the
-- mode letting go; nil forces it (session end, unload).
local function releaseGridHold(source)
  -- Intent first: a late reset echo checks holdWanted before re-freezing.
  if not source or not holdWanted or holdWanted == source then
    holdWanted = nil
  end
  -- A stale anchor would drag a racing car back onto its grid slot.
  if not holdWanted then
    hold.anchor = nil
    hold.slot = nil
    hold.rot = nil
    hold.keep = nil
    hold.settleLeft = 0
    hold.reportLeft = 0
  end
  if not session.gridFrozen then return end
  if source and freezeSource and freezeSource ~= source then return end
  setLocalVehicleFrozen(false)
  session.gridFrozen = false
  freezeSource = nil
  pushRouteState()
end

-- THE FREE START: the countdown lets go of a car held for the race, and the
-- car is watched until GO. Rolling JUMP_START_DIST forward of where it was let
-- go is a jump start, reported once; the server rules on it at GO.
function hold.freeStart()
  if hold.jump or holdWanted ~= 'race' then return end
  local veh = ownVehicle()
  if not veh then return end
  local ok, pos, dir = pcall(function () return veh:getPosition(), veh:getDirectionVector() end)
  if not ok or not pos then return end
  -- Forward is down the track: the slot's heading, else the car's nose.
  local t = snapshot.travel
  local fx, fy = t and t.x, t and t.y
  if not fx and dir then
    local l = math.sqrt(dir.x * dir.x + dir.y * dir.y)
    if l > 1e-6 then fx, fy = dir.x / l, dir.y / l end
  end
  if not fx then return end
  releaseGridHold('race')
  hold.jump = { x = pos.x, y = pos.y, fx = fx, fy = fy, sent = false }
  pushNotice('grid', 'FREE START: hold the car on the brakes and go on the green')
  log('I', 'raceManager', 'Free start: released for the countdown')
end

-- Every frame while the countdown runs a free start: one position read.
function hold.jumpUpdate()
  local j = hold.jump
  if not j then return end
  -- GO or a countdown called off: the start is over either way.
  if session.phase ~= 'countdown' then
    hold.jump = nil
    return
  end
  if j.sent then return end
  local veh = ownVehicle()
  if not veh then return end
  local ok, pos = pcall(veh.getPosition, veh)
  if not ok or not pos then return end
  local ahead = (pos.x - j.x) * j.fx + (pos.y - j.y) * j.fy
  if ahead <= TUNE.JUMP_START_DIST then return end
  j.sent = true
  if inMultiplayer() then TriggerServerEvent('RM_JumpStart', '{}') end
  pushNotice('penalty', 'JUMP START: you moved before the green')
  log('W', 'raceManager', string.format('Jump start: %.1fm forward before GO', ahead))
end

-- ===========================================================================
-- Field placement: one ghosted, staggered queue
-- ===========================================================================
-- Everything that moves this client's car as part of a FIELD (forming a grid,
-- putting cars back) goes through here, so cars arriving together never land
-- inside each other:
--   * Ghosting for the whole operation.
--   * A stagger: each client waits (its order) x STAGGER; the server hands out
--     the order with the slot.
--   * A settle TIMER sized for the whole field (cars on a grid are frozen, so
--     a motion test would fire at once or never), plus a hard timeout.
local FIELD = {
  STAGGER     = 0.18,   -- seconds between one car landing and the next
  SETTLE      = 1.2,    -- seconds after the last car lands
  SPAWN_GRACE = 0.5,    -- seconds for a spawned vehicle to exist
  TIMEOUT     = 15.0,   -- hard cap: collisions come back regardless
  -- keepFuel with a reset: how long the placement waits for the fuel read it
  -- puts back afterwards.
  FUEL_WAIT   = 1.0,
  -- Re-coupling a trailer after the placement ghost lifts; the lift is itself
  -- queued, so the attempt is retried over a window.
  COUPLE_FOR   = 3.0,   -- seconds the retry window stays open
  COUPLE_EVERY = 0.4,   -- seconds between attempts inside it
}

local field = {
  active  = false,
  -- Trailer re-coupling: had one when queued, window left, next attempt.
  hadRig     = false,
  coupleLeft = 0,
  coupleNext = 0,
  step    = nil,     -- wait | spawn | grace | place | settle
  delay   = 0,       -- until OUR car is placed
  grace   = 0,       -- until a just-spawned vehicle is usable
  settle  = 0,       -- until collisions come back
  timeout = 0,
  respawn = false,   -- put our removed car back as part of this operation
  spawned = false,   -- ...and it was: the camera is rebound only if ours moved
  slot    = nil,     -- slot to stand on
  slots   = nil,     -- which slot list that indexes (race grid or derby arena)
  hold    = false,   -- freeze once placed
  holdSource = nil,  -- 'race' | 'derby': only the owner releases the hold
  -- Drag repair / refuel off: placed without a reset (keepDamage), or with
  -- one and the tanks put back as read before it (keepFuel, fuelRead).
  keepDamage = false, keepFuel = false, fuelAskAt = 0, fuelRead = nil,
}

-- Stand the car on its slot. Only from the scheduler: placing is what has to be
-- staggered and ghosted.
local function placeOnAssignedSlot()
  local slot = field.slot
  local list = field.slots or gridList()
  local sp = slot and list[slot]
  -- Any placed slot beats wherever the car appeared.
  if not sp then sp = list[1] end
  -- Stood in a stall: it is no pit stop until the car has driven out of it.
  if list == track.pitRoute then pit.mustLeave = true end
  if not sp then
    pushNotice('grid', 'Start position ' .. tostring(slot) .. ' is not placed on this track')
    log('W', 'raceManager', 'Grid slot ' .. tostring(slot) .. ' has no start position')
    return
  end
  local placed, dropZ = placeOnStartPosition(sp, field.keepDamage)
  if not placed then
    log('W', 'raceManager', 'Could not place the car on grid slot ' .. tostring(slot))
    return
  end
  -- Repair off and refuel on: no reset refilled it, so fill it here. Repair on
  -- and refuel off: the reset did, so the tanks as read go back in.
  local veh = ownVehicle()
  if field.keepDamage and not field.keepFuel and veh then
    pcall(veh.queueLuaCommand, veh, string.format(pit.READ, 'true'))
  elseif field.keepFuel and not field.keepDamage and field.fuelRead then
    session.refuel.keep(field.fuelRead)
  end
  -- The car's drop height, not sp.z: a slot's z is the ground under it.
  dropZ = dropZ or sp.z
  -- Where the hold is measured from, kept apart from snapshot.pos (the reset
  -- rules' sample, which moves as the driver laps).
  if field.hold then
    -- The slot is the DROP point; the anchor is captured once the car settles.
    hold.keep   = field.keepDamage or nil
    hold.anchor = nil
    hold.slot   = vec3(sp.x, sp.y, dropZ)
    hold.rot    = headingRot(sp.hx, sp.hy)
    hold.settleLeft  = TUNE.HOLD_SETTLE_GRACE
    hold.corrections = 0
  end
  if field.hold then requestHold(field.holdSource or 'race') end
  -- The slot is also where a blocked reset restores to, facing down the track,
  -- and the way a reset faces until the car has been driven: the last
  -- session's sample is from another race.
  snapshot.pos = vec3(sp.x, sp.y, dropZ)
  snapshot.rot = headingRot(sp.hx, sp.hy)
  snapshot.travel = nil
  local hl = math.sqrt((sp.hx or 0) ^ 2 + (sp.hy or 0) ^ 2)
  if hl > 1e-6 then
    snapshot.travel = { x = sp.hx / hl, y = sp.hy / hl, px = sp.x, py = sp.y }
  end
  pushNotice('grid', 'You start from P' .. slot .. ': hold for the countdown')
  log('I', 'raceManager', 'Placed on start slot ' .. slot
    .. ' (' .. tostring(field.holdSource or 'race') .. ')')
end

local function endFieldOperation()
  field.active = false
  field.step   = nil
  field.slot   = nil
  field.slots  = nil
  field.respawn = false
  field.spawned = false
  field.holdSource = nil
  field.keepDamage, field.keepFuel, field.fuelRead = false, false, nil
  if setGhostReason then setGhostReason('placement', false) end
  -- The trailer goes back on from HERE, as collisions come back: a ghosted car
  -- has nothing for a coupler to find. Retried, since the lift is queued.
  if field.hadRig then
    field.coupleLeft = FIELD.COUPLE_FOR
    field.coupleNext = 0
  end
end

-- Read the tanks before a placement that resets the car and must not refuel
-- it. The answer lands on pit.tanks (M.onPitRead); the place step waits for it.
function field.askFuel()
  field.fuelAskAt, field.fuelRead = localTime, nil
  local veh = ownVehicle()
  if veh then pcall(veh.queueLuaCommand, veh, string.format(pit.READ, 'false')) end
end

-- Queue a placement. A release and a grid slot arriving on one tick are ONE
-- operation under a single ghost.
queueFieldPlacement = function (opts)
  local order = math.max(math.floor(tonumber(opts.order) or 1), 1)
  local count = math.max(math.floor(tonumber(opts.count) or order), order)
  local delay  = (order - 1) * FIELD.STAGGER
  local settle = (count - 1) * FIELD.STAGGER + FIELD.SETTLE

  -- Coalesce only before the car is placed: once settling, a new request is a
  -- new placement, or its slot would never be stood on.
  if field.active and field.step ~= 'settle' then
    field.respawn = field.respawn or (opts.respawn == true)
    if opts.slot then
      field.slot  = opts.slot
      field.slots = opts.slots
      field.hold  = opts.hold == true
      field.holdSource = opts.holdSource
      field.keepDamage, field.keepFuel = opts.keepDamage == true, opts.keepFuel == true
      if field.keepFuel and not field.keepDamage then field.askFuel() end
    end
    if field.step == 'wait' then field.delay = math.max(field.delay, delay) end
    field.settle  = math.max(field.settle, settle)
    field.timeout = math.max(field.timeout, FIELD.TIMEOUT)
    return
  end

  field.active  = true
  field.step    = 'wait'
  field.delay   = delay
  field.grace   = 0
  field.settle  = settle
  field.timeout = FIELD.TIMEOUT
  field.respawn = opts.respawn == true
  field.spawned = false
  field.slot    = opts.slot
  field.slots   = opts.slots
  field.hold    = opts.hold == true
  field.holdSource = opts.holdSource
  field.keepDamage, field.keepFuel = opts.keepDamage == true, opts.keepFuel == true
  field.fuelRead = nil
  if field.keepFuel and not field.keepDamage then field.askFuel() end
  if setGhostReason then setGhostReason('placement', true) end
  -- Was a trailer on the back? Asked before anything moves (see the same check
  -- in noteSelfTeleport).
  field.hadRig = false
  do
    local rigVeh = ownVehicle()
    if rigVeh then
      local rigId = vehicleId(rigVeh)
      pcall(function ()
        if not (core_vehicles and type(core_vehicles.attachedCouplers) == 'table') then return end
        for _, pair in ipairs(core_vehicles.attachedCouplers) do
          if pair[1] == rigId or pair[2] == rigId then field.hadRig = true; return end
        end
      end)
    end
  end
  log('I', 'raceManager', string.format(
    'Field placement queued (order %d/%d, +%.2fs, respawn=%s, slot=%s)',
    order, count, delay, tostring(field.respawn), tostring(field.slot)))
end

local function fieldUpdate(dt)
  -- Runs whether or not a placement is active: the re-couple window opens as
  -- one ENDS.
  if field.coupleLeft > 0 then
    field.coupleLeft = field.coupleLeft - dt
    field.coupleNext = field.coupleNext - dt
    if field.coupleNext <= 0 then
      field.coupleNext = FIELD.COUPLE_EVERY
      local rigVeh = ownVehicle()
      local rigId  = rigVeh and vehicleId(rigVeh) or nil
      -- ALREADY COUPLED IS THE NORMAL CASE, AND THEN THIS MUST NOT FIRE.
      -- beamstate.attachCouplers arms EVERY coupler node to latch anything in
      -- reach at a strength of 1,000,000, with no already-attached test: on a
      -- packed grid that latched cars to their neighbours, which then came apart
      -- violently at the green. Kept, guarded, for a rig that really is loose.
      local coupled = false
      if rigId then coupled = next(ghost.rigMates(rigId)) ~= nil end
      if coupled then
        field.coupleLeft = 0
        field.coupleNext = 0
      elseif rigVeh then
        pcall(function () rigVeh:queueLuaCommand('beamstate.attachCouplers()') end)
      end
    end
    if field.coupleLeft <= 0 then
      field.hadRig = false
      log('I', 'raceManager', 'Trailer re-couple window closed')
    end
  end
  if not field.active then return end
  field.timeout = field.timeout - dt

  -- Timeout: whatever is stuck, the driver gets their car and collisions back.
  if field.timeout <= 0 then
    if field.step ~= 'settle' then
      if field.respawn and respawnRemovedVehicle() then field.spawned = true end
      if field.slot then placeOnAssignedSlot() end
      if field.slot or field.spawned then bindCameraToOwnVehicle() end
      log('W', 'raceManager', 'Field placement timed out: finishing it anyway')
    end
    endFieldOperation()
    pushRouteState()
    return
  end

  if field.step == 'wait' then
    field.delay = field.delay - dt
    if field.delay > 0 then return end
    field.step = 'spawn'
    return
  end

  if field.step == 'spawn' then
    if field.respawn then
      field.respawn = false
      if respawnRemovedVehicle() then
        field.spawned = true
        field.grace = FIELD.SPAWN_GRACE
        field.step  = 'grace'
        return
      end
    end
    field.step = 'place'
    return
  end

  if field.step == 'grace' then
    field.grace = field.grace - dt
    if field.grace > 0 and not ownVehicle() then return end
    field.step = 'place'
    return
  end

  if field.step == 'place' then
    -- keepFuel with a reset: the read from before it, or FUEL_WAIT without.
    if field.keepFuel and not field.keepDamage and not field.fuelRead then
      local t, veh = pit.tanks, ownVehicle()
      if t and veh and t.veh == vehicleId(veh) and t.at >= field.fuelAskAt then
        field.fuelRead = t
      elseif localTime - field.fuelAskAt < FIELD.FUEL_WAIT then
        return
      end
    end
    if field.slot then placeOnAssignedSlot() end
    -- After placing or respawning OUR car the game's camera pick is arbitrary.
    -- Nothing of ours moved (a spectator at a grid forming): leave the camera
    -- on whoever they are watching.
    if field.slot or field.spawned then bindCameraToOwnVehicle() end
    field.step = 'settle'
    pushRouteState()
    return
  end

  -- 'settle': collisions come back once the whole field has landed.
  field.settle = field.settle - dt
  if field.settle > 0 then return end
  endFieldOperation()
  pushRouteState()
end

-- Finish a queued placement now, for paths with no more ticks coming (unload,
-- leaving the server).
local function flushFieldPlacement()
  if not field.active then return end
  if field.respawn and respawnRemovedVehicle() then field.spawned = true end
  if field.slot then placeOnAssignedSlot() end
  if field.slot or field.spawned then bindCameraToOwnVehicle() end
  endFieldOperation()
end

-- The server assigned a grid slot: stand on it and hold. `order`/`count`
-- stagger the placement.
local function applyGridSlot(slot, order, count, kind)
  session.gridSlot = slot
  -- No direction is assigned: the slot points the car, and whichever gate for
  -- the next checkpoint it reaches clears it.
  if not slot then
    -- Standing down: nothing to place, and nothing should hold this car.
    session.gridFromPits = false
    releaseGridHold('race')
    pushRouteState()
    return
  end
  -- 'pits': the slot is a PIT STALL (the server's race.gridKind).
  session.gridFromPits = (kind == 'pits')
  -- A car gridded in a stall is standing still in it at the green, which is a
  -- pit stop by every rule pit.update has. It has to drive out first. Harmless
  -- anywhere else: the first live frame outside a stall clears it.
  pit.mustLeave = true
  queueFieldPlacement({
    slot = slot, hold = true, order = order or slot, count = count,
    slots = session.gridFromPits and track.pitRoute or nil,
  })
  pushRouteState()
end

-- ===========================================================================
-- Ghosting: qualifying, field placement, and reset
-- ===========================================================================
-- A ghosted car has no vehicle-to-vehicle collision. Reasons are refcounted
-- PER VEHICLE: 'quali' (rivals during a flying lap), 'placement' (a field
-- landing through itself), 'reset' (intangible until provably clear), plus pit,
-- finished, practice and derby respawn.
-- The toggle is BeamNG's own vehicle-side obj:setGhostEnabled(bool), reached
-- through queueLuaCommand (MPVehicleGE has no ghost API). It leaves world and
-- terrain collision alone. Every client must ghost the SAME car, so RM_Ghost
-- carries the BeamMP player id (MPVehicleGE's ownerID); vehicle ids are local.

-- Walk vehicles via getAllVehicles(), falling back to the scene-object walk.
-- `skipId` drops one car, usually ours.
local function forEachVehicle(skipId, fn)
  if type(getAllVehicles) == 'function' then
    local ok, list = pcall(getAllVehicles)
    if ok and type(list) == 'table' then
      for _, veh in ipairs(list) do
        if veh then
          -- Closure, for vehicleId's reason.
          local gotId, id = pcall(function () return veh:getID() end)
          if gotId and id ~= skipId then fn(veh, id) end
        end
      end
      return
    end
  end
  if not be then return end
  local count = be:getObjectCount() or 0
  for i = 0, count - 1 do
    local veh = be:getObject(i)
    if veh then
      local ok, id = pcall(function () return veh:getID() end)
      if ok and id ~= skipId then fn(veh, id) end
    end
  end
end

-- BeamMP's records of everybody's cars, or {} when it has none to give.
function ghost.mpCars()
  if not (MPVehicleGE and type(MPVehicleGE.getVehicles) == 'function') then return {} end
  local ok, list = pcall(MPVehicleGE.getVehicles)
  return ok and type(list) == 'table' and list or {}
end

-- Which local vehicle belongs to a player id (different on every client).
function ghost.vehicleForPid(pid)
  if pid == nil then return nil, nil end
  for _, v in pairs(ghost.mpCars()) do
    if type(v) == 'table' and tostring(v.ownerID) == tostring(pid) and v.gameVehicleID then
      local got, obj = pcall(getObjectByID, v.gameVehicleID)
      if got and obj then return obj, v.gameVehicleID end
    end
  end
  return nil, nil
end

-- Set one car's mesh alpha, only when it has moved: the fade runs every frame
-- and setMeshAlpha crosses into the engine per car. Alpha 0 is invisible
-- qualifying and nothing else, and switches the car off altogether.
function ghost.fade(vehId, veh, alpha)
  if not veh then return end
  local was = ghost.alpha[vehId]
  if was and math.abs(was - alpha) < 0.01 then return end
  ghost.alpha[vehId] = alpha
  -- Closure, for vehicleId's reason.
  pcall(function () veh:setMeshAlpha(alpha, '', false) end)
  if alpha > 0 or not ghost.stop(vehId, veh) then ghost.start(vehId, veh) end
end

-- BeamMP's record of a car, or nil when it has none (singleplayer, or not
-- filed yet).
function ghost.mpRecord(vehId)
  if not (MPVehicleGE and type(MPVehicleGE.getVehicleByGameID) == 'function') then
    return nil
  end
  local ok, rec = pcall(MPVehicleGE.getVehicleByGameID, vehId)
  return ok and type(rec) == 'table' and rec or nil
end

-- SWITCH A RIVAL OFF, on this client only: setActive(0), as the game parks its
-- traffic. No physics, no drawing and no sound: there is no volume for a whole
-- car, so this is the only way to silence one. Alpha 0 alone also lost to
-- BeamMP's fadeVehicles setting, which writes every car's alpha each frame.
-- ONLY a car BeamMP lists as another player's. "Not isOwn" will not do: it is
-- true of our own car until BeamMP files it, and our car switched off stops on
-- everyone's screen. Returns false for a car left on.
function ghost.stop(vehId, veh)
  local rec = ghost.mpRecord(vehId)
  if not rec or rec.isLocal ~= false or rec.ownerID == nil
     or tostring(rec.ownerID) == tostring(localServerId()) then return false end
  -- Nor one we are looking through, nor one BeamMP is still setting up.
  if vehicleId(playerVehicle()) == vehId then return false end
  local born = ghost.born[vehId]
  if born and localTime - born < TUNE.GHOST_STOP_DELAY then return false end
  local off = ghost.off[vehId]
  local ok, stopped = pcall(function ()
    if veh:getActive() == false then
      -- Off already: ours to switch back on only if we did it.
      return off ~= nil
    end
    veh:setActive(0)
    return true
  end)
  if not ok or not stopped then return false end
  off = off or {}
  ghost.off[vehId] = off
  -- Its nametag would hang where it stopped. The car's own flag, never
  -- hideNicknames: that takes everyone's.
  if not rec.hideNametag then
    rec.hideNametag = true
    off.tag = true
  end
  -- Off again before its wake ran out.
  ghost.waking[vehId] = nil
  if ghost.veh[vehId] then ghost.veh[vehId].wake = nil end
  return true
end

-- Switch it back on. It wakes WHERE IT STOPPED, at the speed it had, with a
-- stale BeamMP position sync: physics reset first, then BeamMP's own sync
-- reset, or it can go unstable (BeamNG.Earth found this with real players).
-- Still a ghost ('wake') until it has been moved to its real place, then solid
-- through the usual gate. `quiet`: no ticks are coming to end a wake.
function ghost.start(vehId, veh, quiet)
  local off = ghost.off[vehId]
  if not off then return end
  ghost.off[vehId] = nil
  if off.tag then
    local rec = ghost.mpRecord(vehId)
    if rec then rec.hideNametag = nil end
  end
  pcall(function ()
    veh:setActive(1)
    veh:queueLuaCommand('obj:requestReset(RESET_PHYSICS) '
      .. 'if positionVE and positionVE.onReset then positionVE.onReset() end')
  end)
  if quiet then return end
  pcall(function () veh:queueLuaCommand('obj:setGhostEnabled(true)') end)
  local set = ghost.veh[vehId] or {}
  set.wake = true
  ghost.veh[vehId] = set
  ghost.applied[vehId] = true
  ghost.waking[vehId] = TUNE.GHOST_WAKE_SEC
end

-- A car that should be a ghost, made one again whatever `applied` says: after
-- a reset its VM no longer is. Fade too (the cache would skip it).
function ghost.reassert(vehId, veh)
  if vehId == nil or not ghost.veh[vehId] then return end
  if not veh then
    local got, found = pcall(getObjectByID, vehId)
    veh = got and found or nil
  end
  if not veh then return end
  ghost.alpha[vehId] = nil
  ghost.apply(vehId, veh, true, ghost.alphaFor(vehId))
end

-- Apply or lift the ghost on one car: collision, then the fade. On TRANSITIONS
-- only: queueLuaCommand marshals a string into the vehicle VM.
function ghost.apply(vehId, veh, on, alpha)
  if not veh then return end
  -- A switched-off car is not told: ghost.start ghosts it again.
  if not ghost.off[vehId] then
    pcall(function ()
      veh:queueLuaCommand('obj:setGhostEnabled(' .. (on and 'true' or 'false') .. ')')
    end)
  end
  ghost.fade(vehId, veh, on and (alpha or TUNE.GHOST_ALPHA) or 1)
  ghost.applied[vehId] = on or nil
end

-- A per-car reason applied to the WHOLE RIG: a trailer must be intangible with
-- its car (half a rig passing through a rival while the other half hits them
-- is worse than no ghost). Same named reason, so both go solid on one tick.
-- Field-wide reasons do not come through here: they walk every vehicle anyway
-- and skip our own rig by id.
function ghost.reasonRig(vehId, reason, on, veh)
  ghost.reason(vehId, reason, on, veh)
  for id in pairs(ghost.rigMates(vehId)) do
    ghost.reason(id, reason, on, nil)
  end
end

-- Add or drop one reason on one vehicle and make the car match. `veh` when the
-- caller already holds it, to skip a scene lookup.
function ghost.reason(vehId, reason, on, veh)
  if vehId == nil then return end
  local set = ghost.veh[vehId]
  if on then
    set = set or {}
    set[reason] = true
    ghost.veh[vehId] = set
  elseif set then
    set[reason] = nil
    if next(set) == nil then ghost.veh[vehId] = nil end
  end
  local want = ghost.veh[vehId] ~= nil
  if want then ghost.pending[vehId] = nil end
  if want == (ghost.applied[vehId] == true) then return end
  if not veh then
    local got, found = pcall(getObjectByID, vehId)
    veh = got and found or nil
  end
  -- A switched-off car has to wake before it can go solid.
  if not want and veh and ghost.off[vehId] then
    ghost.start(vehId, veh)
    ghost.fade(vehId, veh, ghost.alphaFor(vehId))
    return
  end
  -- THE GATE back to solid, for every reason: no car gets its collisions back
  -- while another car is inside it. It waits in `pending`, retried each update;
  -- ghosts can drive apart, so it cannot deadlock.
  if not want and veh and ghost.wouldWeld(vehId, veh) then
    ghost.pending[vehId] = true
    return
  end
  ghost.pending[vehId] = nil
  ghost.apply(vehId, veh, want, ghost.alphaFor(vehId))
end

-- Is another car inside this one (ghost or not)? For cars we do not own: no
-- countdown, no driver to warn. ghost.occupied does this for our own car.
function ghost.wouldWeld(vehId, veh)
  local c1, x1, y1, z1 = ghost.bounds(veh, TUNE.GHOST_OVERLAP_MARGIN)
  local mine = ghost.center(veh)
  -- A car that cannot be located does not block here (unlike occupied, where
  -- it is our own car): "ghost until measured" once left a car intangible all race.
  if not c1 and not mine then return false end
  local weld = false
  -- Our own rig is not a hazard: a coupled trailer is inside the box by design,
  -- and both checks need this or the rig stays ghosted forever.
  local mates = ghost.rigMates(vehId)
  forEachVehicle(vehId, function (other, otherId)
    if weld then return end
    if mates[otherId] then return end
    -- Switched off: not there, and a ghost again when it is.
    if ghost.off[otherId] then return end
    local c2, x2, y2, z2 = ghost.bounds(other, 0)
    if c1 and c2 and type(overlapsOBB_OBB) == 'function' then
      local okHit, hit = pcall(overlapsOBB_OBB, c1, x1, y1, z1, c2, x2, y2, z2)
      if not okHit or hit then weld = true end
      return
    end
    local theirs = ghost.center(other)
    if not (mine and theirs) then return end
    local dx, dy, dz = mine.x - theirs.x, mine.y - theirs.y, mine.z - theirs.z
    if (dx * dx + dy * dy + dz * dz)
        <= (TUNE.GHOST_FALLBACK_RADIUS * TUNE.GHOST_FALLBACK_RADIUS) then
      weld = true
    end
  end)
  return weld
end

-- Is this player WATCHING rather than driving among the cars? Spectating by
-- choice, out of the race (finished, retired, out of the derby), sitting out a
-- running session (another heat, a mid-session arrival), or with no car at all.
-- Then translucency tells them nothing: it means "you will pass through this
-- car", and they either have no car or theirs is a ghost to everyone. It only
-- hid the race (reported: spectating practice, the practisers were see-through).
-- The LOOK only: collision is untouched, so every client still ghosts the same
-- cars, and the cars fade again the moment they are back in the field.
function ghost.watching()
  return selfSpectating or session.spectatorLock ~= nil
    or (isBystander and sessionRunning()) or session.myNoCar == true
end

-- Alpha mid-ghost: translucent, fading to solid over the last second. An
-- occupancy block does not fade: a stuck car stays visibly a ghost.
function ghost.alphaFor(vehId)
  -- Our own finished or practising car is never faded on our screen: its
  -- collision is off, but alpha is a separate call. Decided only here.
  if vehId ~= nil and vehId == ghost.finishedOwn then return 1 end
  if vehId ~= nil and vehId == ghost.practiceOwn then return 1 end
  -- Nor is anyone's while we are only watching (ghost.watching).
  if ghost.watching() then return 1 end
  -- 'bystander' only ever sits on our own rig.
  local set = vehId ~= nil and ghost.veh[vehId] or nil
  if set and set.bystander then return 1 end
  -- Over any other reason's fade: a rival resetting mid-quali stays unseen.
  if set and set.quali and ghost.rules.qualiInvisible then return 0 end
  local left = ghost.left[vehId]
  local fade = TUNE.GHOST_FADE_OUT_SEC
  if not left or fade <= 0 or left >= fade then return TUNE.GHOST_ALPHA end
  if left <= 0 then return TUNE.GHOST_ALPHA end
  local t = 1 - (left / fade)          -- 0 at fade start, 1 at contact
  return TUNE.GHOST_ALPHA + (1 - TUNE.GHOST_ALPHA) * t
end

-- Every ghosted car drawn again at the alpha alphaFor gives it now. On a
-- change only: fade skips no-ops, but this walks every ghost.
function ghost.redraw()
  for vehId in pairs(ghost.applied) do
    local got, veh = pcall(getObjectByID, vehId)
    if got and veh then ghost.fade(vehId, veh, ghost.alphaFor(vehId)) end
  end
end

-- A car's oriented bounding box, as overlapsOBB_OBB wants it, with `margin`
-- added to each half-extent.
function ghost.bounds(veh, margin)
  if not veh then return nil end
  -- getSpawnWorldOOBB first (BeamNG's spawn-occupancy box): oriented, so a car
  -- lying crossways through another is caught.
  local ok, c, x, y, z = pcall(function ()
    local bb = veh:getSpawnWorldOOBB()
    if not bb then return nil end
    local he = bb:getHalfExtents()
    return bb:getCenter(),
      bb:getAxis(0) * (he.x + margin),
      bb:getAxis(1) * (he.y + margin),
      bb:getAxis(2) * (he.z + margin)
  end)
  if ok and c then return c, x, y, z end
  -- Then the axis-aligned world box. getSpawnWorldOOBB can return nil, and
  -- "nil means occupied" once ghosted a driver for a whole race.
  ok, c, x, y, z = pcall(function ()
    local bb = veh:getWorldBox()
    if not bb then return nil end
    local he = bb:getExtents()
    return bb:getCenter(),
      vec3(he.x * 0.5 + margin, 0, 0),
      vec3(0, he.y * 0.5 + margin, 0),
      vec3(0, 0, he.z * 0.5 + margin)
  end)
  if ok and c then return c, x, y, z end
  -- Then the car's own dimensions, oriented by its heading: below this is only
  -- a radius wide enough that somebody is nearly always inside it.
  ok, c, x, y, z = pcall(function ()
    local p = veh:getPosition()
    local dir = veh:getDirectionVector()
    local up = veh:getDirectionVectorUp()
    local len = veh:getInitialLength() * 0.5
    local wid = veh:getInitialWidth() * 0.5
    local hgt = veh:getInitialHeight() * 0.5
    if not (p and dir and up and len and wid and hgt) then return nil end
    local fwd   = vec3(dir.x, dir.y, dir.z)
    local upv   = vec3(up.x, up.y, up.z)
    local right = fwd:cross(upv)
    return vec3(p.x, p.y, p.z) + upv * hgt,
      right * (wid + margin),
      fwd * (len + margin),
      upv * (hgt + margin)
  end)
  if ok and c then return c, x, y, z end
  return nil
end

-- Where a car is, for the last-resort distance test.
function ghost.center(veh)
  if not veh then return nil end
  local ok, p = pcall(function () return veh:getPosition() end)
  if not ok or not p then return nil end
  return p
end

-- Every vehicle coupled to this one, transitively (car, dolly, trailer).
-- Without it our own trailer counts as a rival: ghosted as one, and occupying
-- our space forever. Guarded: core_vehicles may be absent.
function ghost.rigMates(vehId)
  local mates = {}
  if not vehId then return mates end
  pcall(function ()
    if not (core_vehicles and type(core_vehicles.attachedCouplers) == 'table') then return end
    local seen = { [vehId] = true }
    local grew = true
    while grew do
      grew = false
      for _, pair in ipairs(core_vehicles.attachedCouplers) do
        local a, b = pair[1], pair[2]
        if seen[a] and b and not seen[b] then seen[b] = true; mates[b] = true; grew = true end
        if seen[b] and a and not seen[a] then seen[a] = true; mates[a] = true; grew = true end
      end
    end
  end)
  return mates
end

-- Is anything sharing this car's space? THE HARD INVARIANT: restoring collision
-- on overlapping cars welds them, which ends both races. Every way of failing
-- to know returns BLOCKED; a long ghost is a nuisance, an early one is a wreck.
function ghost.occupied(vehId, veh)
  local c1, x1, y1, z1 = ghost.bounds(veh, TUNE.GHOST_OVERLAP_MARGIN)
  local mine = ghost.center(veh)
  -- Our own car cannot be located: stay ghosted (it is being deleted).
  if not c1 and not mine then
    ghost.blockReason = 'this car cannot be located'
    return true
  end

  local blocked, sawAny, reason = false, false, nil
  -- Our own rig is not somebody else's car.
  local mates = ghost.rigMates(vehId)
  forEachVehicle(vehId, function (other, otherId)
    if blocked then return end
    if mates[otherId] then return end
    -- Switched off: not there. Its last place would block us with nothing to see.
    if ghost.off[otherId] then return end
    -- Another car blocks whether or not it is a ghost: its ghost ends on its
    -- own client's clock, and after a mass respawn every car is one. Two ghosts
    -- can always drive apart, so waiting cannot deadlock.
    sawAny = true
    local c2, x2, y2, z2 = ghost.bounds(other, 0)
    -- The precise test. The margin is on OUR box only.
    if c1 and c2 and type(overlapsOBB_OBB) == 'function' then
      local okHit, hit = pcall(overlapsOBB_OBB, c1, x1, y1, z1, c2, x2, y2, z2)
      if not okHit then
        reason = 'overlap test failed'
        blocked = true
      elseif hit then
        reason = 'another car is in this space'
        blocked = true
      end
      return
    end
    -- Unmeasurable is not overlapping: a blunt radius test, not a verdict, or a
    -- far-off unmeasurable car blocks forever.
    local theirs = ghost.center(other)
    if not (mine and theirs) then
      reason = 'a nearby car cannot be located'
      blocked = true
      return
    end
    local dx, dy, dz = mine.x - theirs.x, mine.y - theirs.y, mine.z - theirs.z
    if (dx * dx + dy * dy + dz * dz)
        <= (TUNE.GHOST_FALLBACK_RADIUS * TUNE.GHOST_FALLBACK_RADIUS) then
      reason = 'a car that cannot be measured is close by'
      blocked = true
    end
  end)
  -- Nothing else on track is a clear frame.
  if not sawAny then
    ghost.blockReason = nil
    return false
  end
  ghost.blockReason = blocked and reason or nil
  return blocked
end

-- Field-wide reasons: ghost every car this client sees except its own rig.
setGhostReason = function (reason, on)
  -- ON skips our own car (ownVehicle: the attached car may be a rival's; with
  -- none, everything is ghosted, right for a mass respawn). OFF skips NOTHING:
  -- ON can reach our car while ownership is unresolved, and an OFF that skipped
  -- it would leave the reason on forever. Clearing a missing reason is free.
  local skipId, skipRig = nil, nil
  if on then
    local mine = ownVehicle()
    skipId = mine and vehicleId(mine) or nil
    -- ...and anything coupled to it: our own trailer is not a rival.
    skipRig = skipId and ghost.rigMates(skipId) or nil
  end
  forEachVehicle(skipId, function (veh, id)
    if skipRig and skipRig[id] then return end
    ghost.reason(id, reason, on, veh)
  end)
  if on then ghost.field[reason] = true else ghost.field[reason] = nil end
end

local function clearGhostReasons()
  -- Nobody else switches these back on. The reasons go first, or the reset hook
  -- of a car waking here would switch it off again.
  ghost.veh = {}
  for vehId in pairs(ghost.off) do
    local got, veh = pcall(getObjectByID, vehId)
    if got and veh then ghost.start(vehId, veh, true) end
  end
  ghost.off = {}
  ghost.waking = {}
  ghost.field = {}
  ghost.remote = {}
  ghost.pending = {}
  ghost.left = {}
  ghost.blockReason = nil
  ghost.own = { settling = false, left = 0, total = 0, blocked = 0, warned = false }
  ghost.finishedOwn = nil
  ghost.finishedRemote = {}
  ghost.finishedList = {}
  ghost.practiceOwn = nil
  ghost.practiceList = {}
  ghost.practiceRemote = {}
  ghost.bystander = false
  ghost.respawn = {}
  ghost.qualiHidden = false
  -- Swept over EVERY car, whatever the bookkeeping thinks: an entry lost to a
  -- reused id or a reloaded extension would otherwise stay intangible.
  ghost.applied = {}
  ghost.alpha = {}
  ghost.remoteVeh = {}
  forEachVehicle(nil, function (veh, id) ghost.apply(id, veh, false) end)
  ghost.applied = {}
  ghost.alpha = {}
  ghost.pending = {}
end

-- Arm our own reset ghost, LOCALLY at once (the dangerous frame is this one),
-- then broadcast. A repeat reset RESTARTS the timer, never stacks: the
-- occupancy check is what really decides when collision comes back.
function ghost.arm()
  local veh = ownVehicle()
  local vehId = veh and vehicleId(veh) or nil
  if not vehId then return end
  local rules = ghost.rules
  local base = rules.minSec
  ghost.own.pid      = localServerId()
  ghost.own.vehId    = vehId
  ghost.own.total    = base
  ghost.own.left     = base
  ghost.own.blocked  = 0
  ghost.own.warned   = false
  -- The timer starts once the car reports a usable bounding box.
  ghost.own.settling   = true
  ghost.own.settleLeft = TUNE.GHOST_SETTLE_MAX
  ghost.left[vehId]  = base
  ghost.reasonRig(vehId, 'reset', true)
  -- A held key re-arms the ghost every time, but the server is only told on a
  -- change of duration or every half second.
  local changed = base ~= ghost.own.sentBase
  local stale   = (localTime - (ghost.own.sentAt or -math.huge)) >= 0.5
  if inMultiplayer() and (changed or stale) then
    ghost.own.sentBase = base
    ghost.own.sentAt   = localTime
    TriggerServerEvent('RM_GhostStart', jsonEncode({ duration = base }))
  end
  log('I', 'raceManager', string.format(
    'Reset ghost armed on vehicle %s for %.1fs', tostring(vehId), base))
end

-- Lift our own ghost and tell the server. `why` 'clear' (the occupancy check
-- passed) is the only case the driver is told about.
function ghost.release(why)
  local vehId = ghost.own.vehId
  if vehId then
    ghost.left[vehId] = nil
    ghost.reasonRig(vehId, 'reset', false)
  end
  ghost.own.vehId    = nil
  ghost.own.settling = false
  ghost.own.left     = 0
  ghost.own.total    = 0
  ghost.own.blocked  = 0
  ghost.own.warned   = false
  -- Forget what was reported, so the next ghost reports its duration.
  ghost.own.sentBase = nil
  ghost.own.sentAt   = nil
  if inMultiplayer() then TriggerServerEvent('RM_GhostEnd', '') end
  if why == 'clear' then pushNotice('ghost', 'Contact restored') end
  log('I', 'raceManager', 'Reset ghost released on vehicle ' .. tostring(vehId)
    .. ' (' .. tostring(why or 'clear') .. ')')
end

-- Someone else's ghost. `endsAt` is on the SERVER clock, so a late client
-- ghosts for less, never more. Only nil clears it, never elapsed time: the
-- owner may still be inside somebody, and un-ghosting here on our own clock
-- welds the pair in OUR physics. Elapsed time drives the fade only.
function ghost.applyRemote(pid, endsAt)
  if pid == nil then return end
  ghost.remote[pid] = endsAt
  local veh, vehId = ghost.vehicleForPid(pid)
  -- Cached: resolving builds a table, fine here, not in the per-frame fade.
  ghost.remoteVeh[pid] = vehId
  -- Not in our world yet: the refresh sweep applies it when it appears.
  if not vehId then return end
  if endsAt ~= nil then
    local left = endsAt - ghost.serverTime
    ghost.left[vehId] = left > 0 and left or nil
    -- Their trailer too: coupling is simulated on every client.
    ghost.reasonRig(vehId, 'reset', true)
    ghost.apply(vehId, veh, true, ghost.alphaFor(vehId))
  else
    ghost.left[vehId] = nil
    -- Lifted rig-wide, the same reach it was applied with, or the trailer keeps
    -- a reason nothing clears.
    ghost.reasonRig(vehId, 'reset', false)
  end
end

-- ---------------------------------------------------------------------------
-- The FINISHED ghost: a driver who has taken the flag, still in their own car
-- ---------------------------------------------------------------------------
-- A finisher keeps their car, ghosted, instead of a delete and respawn per
-- driver as the field finishes.
-- APPLIED TO OUR OWN CAR TOO: our car is simulated here, so a local collision
-- would shove a racer and that shove would sync to everyone. The driver keeps
-- the LOOK (alpha 1 for them, via ghost.alphaFor). Finished cars pass through
-- each other. Nothing here writes a position, so finishing mid-contact cannot
-- teleport anyone: removing a constraint injects no energy, which is why the
-- weld gate is only on the way BACK to solid.
function ghost.setFinished(on)
  local veh = ownVehicle()
  local vehId = veh and vehicleId(veh) or nil
  if on then
    if not vehId then return end
    ghost.finishedOwn = vehId
    -- Re-asserted: the ways back in here are a reset and a respawn, which reload
    -- the VM and drop setGhostEnabled while the bookkeeping says "ghosted".
    ghost.applied[vehId] = nil
    ghost.reasonRig(vehId, 'finished', true, veh)
  else
    -- Off the RECORDED id: the driver may be in a different car by now.
    local id = ghost.finishedOwn
    ghost.finishedOwn = nil
    if id then
      local got, found = pcall(getObjectByID, id)
      ghost.reasonRig(id, 'finished', false, got and found or nil)
    end
    if vehId and vehId ~= id then ghost.reasonRig(vehId, 'finished', false, veh) end
  end
end

-- Everyone else out of the race (finished, retired, waiting, sitting out), from
-- the broadcast's authoritative list, or the last one again: a client that
-- missed the moment still converges.
-- BY CAR, EVERY ONE THEY HAVE, EVERY TIME: a car usually turns up after its
-- driver was listed (BeamMP holds a joiner's back until this player has all but
-- stopped), and a driver on foot has two.
function ghost.applyFinishedRoster(list)
  if type(list) == 'table' then ghost.finishedList = list end
  local mine, listed = tostring(localServerId()), {}
  for _, pid in ipairs(ghost.finishedList) do
    if tostring(pid) ~= mine then listed[tostring(pid)] = true end
  end
  for _, v in pairs(ghost.mpCars()) do
    local key = type(v) == 'table' and tostring(v.ownerID) or nil
    -- isSpawned false: still queued, or deleted here and its id free for another.
    if key and listed[key] and v.gameVehicleID and v.isSpawned ~= false then
      local got, veh = pcall(getObjectByID, v.gameVehicleID)
      -- Not a barrier they have put out.
      if got and veh and (towed.walker(veh) or not towed.is(veh)) then
        ghost.finishedRemote[v.gameVehicleID] = key
        ghost.reason(v.gameVehicleID, 'finished', true, veh)
        -- Its trailer with it, which hitches up after the car is a ghost. Never
        -- another car: that one may still be racing.
        for id in pairs(ghost.rigMates(v.gameVehicleID)) do
          local found, mate = pcall(getObjectByID, id)
          if found and mate and towed.is(mate) then
            ghost.finishedRemote[id] = key
            ghost.reason(id, 'finished', true, mate)
          end
        end
      end
    end
  end
  -- Walked off what we applied, so a disconnect is noticed, and a trailer left
  -- behind since is not forgotten.
  for vehId, key in pairs(ghost.finishedRemote) do
    if not listed[key] then
      ghost.finishedRemote[vehId] = nil
      ghost.reason(vehId, 'finished', false)
    end
  end
end

-- A BYSTANDER GHOSTS ITS OWN RIG, NOT THE FIELD. Every other client ghosts us
-- through the finished roster; ghosting the field here as well hid every
-- contact and all the damage from a spectator. Unfaded for us, as setFinished.
-- Every own car, not just ownVehicle(): a spectator can spawn a second. Lifted
-- from every car holding the reason, so a car whose ownership went unresolved
-- (or a trailer since uncoupled) cannot keep it.
-- Our own rig is ghosted as a bystander's while we drive to the line after
-- being put in mid-session (session.join) too.
function ghost.ownOut()
  return isBystander or session.join.out
end

function ghost.syncBystander()
  if not ghost.ownOut() then
    if not ghost.bystander then return end
    ghost.bystander = false
    local held = {}
    for id, set in pairs(ghost.veh) do
      if set.bystander then held[#held + 1] = id end
    end
    for _, id in ipairs(held) do ghost.reason(id, 'bystander', false) end
    return
  end
  ghost.bystander = true
  -- Singleplayer has no ownership test: every car would read as ours.
  if not ownershipFn() then
    local veh = ownVehicle()
    local id = vehicleId(veh)
    if id then ghost.reasonRig(id, 'bystander', true, veh) end
    return
  end
  forEachVehicle(nil, function (veh, id)
    if isOwnVehicle(id) and not towed.is(veh) then
      ghost.reasonRig(id, 'bystander', true, veh)
    end
  end)
end

-- PRACTICE GHOSTS, on every client including the driver's own (setFinished's
-- reason). Ours is decided locally, everyone else's from `ghostPractice` on the
-- broadcast. Re-issued on every call: practice is where drivers reset most.
function ghost.practiceCar(vehId, on, veh)
  if on then ghost.applied[vehId] = nil end
  if not veh then
    local got, found = pcall(getObjectByID, vehId)
    veh = got and found or nil
  end
  ghost.reasonRig(vehId, 'practice', on, veh)
end

function ghost.practiceSync(list)
  if type(list) == 'table' then ghost.practiceList = list end
  -- Auto practice is solid: it would ghost the whole server between sessions.
  local own = (practice.on and practice.ghost and not practice.auto) and ownVehicle() or nil
  local ownId = own and vehicleId(own) or nil
  if ghost.practiceOwn and ghost.practiceOwn ~= ownId then
    ghost.practiceCar(ghost.practiceOwn, false)
  end
  ghost.practiceOwn = ownId
  if ownId then ghost.practiceCar(ownId, true, own) end
  local mine = tostring(localServerId())
  local seen = {}
  for _, pid in ipairs(ghost.practiceList) do
    local key = tostring(pid)
    if key ~= mine then
      seen[key] = true
      local veh, vehId = ghost.vehicleForPid(pid)
      local was = ghost.practiceRemote[key]
      if was and was ~= vehId then ghost.practiceCar(was, false) end
      ghost.practiceRemote[key] = vehId or false
      if vehId then ghost.practiceCar(vehId, true, veh) end
    end
  end
  -- Walked off what we applied, so a driver who stopped goes solid.
  for key, vehId in pairs(ghost.practiceRemote) do
    if not seen[key] then
      ghost.practiceRemote[key] = nil
      if vehId then ghost.practiceCar(vehId, false) end
    end
  end
end

-- The server's ghost roster, { { pid, endsAt } }. Authoritative: a pid not in
-- it has no ghost. Our own row is skipped: only we can tell our space is clear.
function ghost.applyRoster(list)
  local mine = localServerId()
  local seen = {}
  for _, row in ipairs(list) do
    local pid = row and row.pid
    if pid ~= nil and tostring(pid) ~= tostring(mine) then
      seen[pid] = true
      ghost.applyRemote(pid, tonumber(row.endsAt))
    end
  end
  for pid in pairs(ghost.remote) do
    if not seen[pid] then ghost.applyRemote(pid, nil) end
  end
end

-- The driver's own countdown and "you are stuck" warning, on its own channel,
-- ~10 Hz and silent with no ghost; the UI interpolates.
function ghost.pushHud(dt)
  local active = ghost.own.vehId ~= nil
  if not active and not ghost.hudShown then return end
  ghost.hudLeft = ghost.hudLeft - dt
  if active and ghost.hudShown and ghost.hudLeft > 0 then return end
  ghost.hudLeft  = 0.1
  ghost.hudShown = active
  guihooks.trigger('RaceManagerGhost', {
    active  = active,
    left    = ghost.own.left,
    total   = ghost.own.total,
    blocked = ghost.own.blocked > 0,
    warn    = ghost.own.blocked >= TUNE.GHOST_OVERLAP_WARN_SEC,
  })
end

-- One update for the ghost reasons, in order: qualifying, our own reset ghost
-- and its occupancy check, everyone else's ghosts and the fade, then the sweep
-- that re-asserts reasons onto cars that appeared since.
local function ghostUpdate(dt)
  -- Only on a change: setGhostReason walks every vehicle.
  local wantQuali = ghostQuali and session.phase == 'qualifying' and not session.spectatorLock
  if wantQuali ~= (ghost.field.quali == true) then
    setGhostReason('quali', wantQuali)
  end
  -- Invisible on or off redraws: a car keeping another reason keeps its alpha.
  local hidden = wantQuali and ghost.rules.qualiInvisible
  if hidden ~= ghost.qualiHidden then
    ghost.qualiHidden = hidden
    ghost.redraw()
  end

  -- --- joined mid-session (or sitting out) ----------------------------------
  -- The server flags a mid-session arrival instead of entering them; their car
  -- is ghosted for as long as the flag lasts (cleared when the next grid forms).
  if ghost.ownOut() ~= ghost.bystander then ghost.syncBystander() end
  -- Starting or stopping watching redraws every ghost at once: solid while we
  -- watch, faded again once we drive.
  local watching = ghost.watching()
  if watching ~= ghost.watchingWas then
    ghost.watchingWas = watching
    ghost.redraw()
  end
  -- Said when the session RUNS, not when the ghost goes on: forming a grid
  -- calls everyone, and a called car is a ghost until Ready.
  local sayOut = isBystander and sessionRunning()
  if sayOut ~= (ghost.outSaid == true) then
    ghost.outSaid = sayOut
    if sayOut then
      -- Three ways to be one, three sentences: waiting out another heat (tested
      -- first), spectating by choice, or a mid-session arrival.
      local why
      if session.myHeat and session.heatCurrent > 0
         and session.myHeat ~= session.heatCurrent then
        why = 'Heat ' .. session.heatCurrent .. ' is running and you are in heat '
          .. session.myHeat .. '. Drive where you like: your car is a ghost, so '
          .. 'you cannot touch the race or be touched by it.'
      elseif selfSpectating then
        why = 'You are spectating: your car is a ghost, so nobody can hit it.'
      else
        why = 'A session is already running: you are a ghost until it ends'
      end
      pushNotice('spectate', why)
    end
  end

  -- --- this client's own reset ghost -------------------------------------
  local own = ghost.own
  -- Ends with the race (flag, stood down, session over): nothing left to be
  -- careful around.
  if own.vehId and not ((session.phase == 'racing' or session.phase == 'qualifying') and not session.spectatorLock) then
    ghost.release('session ended')
  end
  if own.vehId then
    local got, veh = pcall(getObjectByID, own.vehId)
    veh = got and veh or nil
    if not veh then
      -- The car is gone: nothing to un-ghost.
      ghost.release('vehicle gone')
    else
      if own.settling then
        -- Settled: the first frame with a usable box, or a short fixed wait (a
        -- car that never reports one must still start its timer).
        own.settleLeft = own.settleLeft - dt
        if ghost.bounds(veh, 0) or own.settleLeft <= 0 then own.settling = false end
      else
        if own.left > 0 then
          own.left = math.max(own.left - dt, 0)
          ghost.left[own.vehId] = own.left
          -- The fade only: the car is already ghosted.
          ghost.fade(own.vehId, veh, ghost.alphaFor(own.vehId))
        else
          -- Timer done: collision comes back on the first CLEAR frame. No limit.
          if ghost.occupied(own.vehId, veh) then
            own.blocked = own.blocked + dt
            ghost.left[own.vehId] = nil     -- blocked cars stay visibly ghosts
            ghost.fade(own.vehId, veh, TUNE.GHOST_ALPHA)
            if not own.warned and own.blocked >= TUNE.GHOST_OVERLAP_WARN_SEC then
              own.warned = true
              pushNotice('ghost', 'Still ghosted, MOVE CLEAR of the other car')
              if inMultiplayer() then
                TriggerServerEvent('RM_GhostBlocked',
                  jsonEncode({ seconds = own.blocked }))
              end
              log('W', 'raceManager', string.format(
                'Reset ghost blocked for %.1fs: %s', own.blocked,
                tostring(ghost.blockReason or 'another car is in this space')))
            end
          else
            ghost.release('clear')
          end
        end
      end
    end
  end
  ghost.pushHud(dt)

  -- --- other people's ghosts ---------------------------------------------
  -- The server clock runs on between pushes (each broadcast re-anchors it), so
  -- the fade is smooth.
  ghost.serverTime = ghost.serverTime + dt
  for pid, endsAt in pairs(ghost.remote) do
    local vehId = ghost.remoteVeh[pid]
    if vehId then
      -- A lapsed ghost stays flat translucent: it is still intangible.
      local left = endsAt - ghost.serverTime
      ghost.left[vehId] = left > 0 and left or nil
      local got, veh = pcall(getObjectByID, vehId)
      if got and veh then ghost.fade(vehId, veh, ghost.alphaFor(vehId)) end
    end
  end

  -- --- rivals switched back on --------------------------------------------
  for vehId, left in pairs(ghost.waking) do
    left = left - dt
    ghost.waking[vehId] = left > 0 and left or nil
    if left <= 0 then ghost.reason(vehId, 'wake', false) end
  end

  -- --- cars waiting to go solid -------------------------------------------
  -- Retried every 0.2 s until clear: wouldWeld measures every car on track.
  ghost.pendingIn = (ghost.pendingIn or 0) - dt
  if ghost.pendingIn <= 0 then
    ghost.pendingIn = 0.2
    for vehId in pairs(ghost.pending) do
      local got, veh = pcall(getObjectByID, vehId)
      veh = got and veh or nil
      if not veh then
        ghost.pending[vehId] = nil
      elseif ghost.veh[vehId] then
        -- A reason came back: it is a ghost on its own account again.
        ghost.pending[vehId] = nil
      elseif not ghost.wouldWeld(vehId, veh) then
        ghost.pending[vehId] = nil
        ghost.apply(vehId, veh, false, 1)
      end
    end
  end

  -- --- re-assert sweep -----------------------------------------------------
  -- Cars appear (a join, a respawn) after the event that ghosted them.
  ghost.refresh = ghost.refresh - dt
  if ghost.refresh > 0 then return end
  ghost.refresh = 2.0
  for reason in pairs(ghost.field) do setGhostReason(reason, true) end
  -- A spectator's car spawned since, or one whose ownership was unresolved.
  if ghost.ownOut() then ghost.syncBystander() end
  for pid, endsAt in pairs(ghost.remote) do ghost.applyRemote(pid, endsAt) end
  ghost.applyFinishedRoster()
  ghost.practiceSync()
  -- EVERY GHOSTED CAR, re-issued: a reload we never heard about (a reset hook
  -- that did not fire for a rival's copy) left a car solid for the rest of the
  -- session, because `applied` said it was done. Costs one call per ghost.
  for vehId in pairs(ghost.veh) do ghost.reassert(vehId) end
end

-- ---------------------------------------------------------------------------
-- In-world gate visualization: one flat rectangle per checkpoint
-- ---------------------------------------------------------------------------
-- THE RENDERER, in its own module. Everything it needs is handed over ONCE, as
-- stable tables or plain functions: `track.route` is rebound, `track` is not.
local render = require('raceManager/render')

render.init({
  track = track, session = session, edit = edit, TUNE = TUNE,
  marker = marker, nudge = nudge, branch = branch, pit = pit,
  gateDims = gateDims, sampledVehicle = sampledVehicle,
  sessionRunning = sessionRunning, jokerClosed = jokerClosed,
})

-- The two this file calls directly. palette and drawStartPosition go straight
-- to the derby, not through locals.
local drawStartPositions = render.drawStartPositions
local drawGates          = render.drawGates

local derby = require('raceManager/derby')

-- Which editor targets belong to the ARENA (the server owns it). Declared here,
-- under the module: the derby init table below closes over it, and a local
-- declared further down would be a nil global to it.
local DERBY_TARGETS = { derbyMarker = true, derbyStart = true, derbyCenter = true }

-- Console: raceManager.inputDiag(). Every filter group here is recomputed from
-- live state each frame, so dead inputs mean wrong STATE, not a stuck filter.
-- Prints what this mod armed AND what the engine reports: an action blocked
-- that none of ours covers is BeamNG's or BeamMP's filter, not this mod.
function M.inputDiag()
  local function line(s) log('I', 'raceManager', s); print('[PhoenixRM] ' .. s) end
  line('--- input diagnosis ---')
  line('phase: ' .. tostring(session.phase)
    .. ', spectatorLock: ' .. tostring(session.spectatorLock)
    .. ', derby phase: ' .. tostring(derby.derbyState and derby.derbyState.phase)
    .. ', derby out: ' .. tostring(derby.derbyState and derby.derbyState.out)
    .. ', derby stood down: ' .. tostring(derby.derbyState and derby.derbyState.stoodDown))
  line('resets: ' .. tostring(session.resetsUsed) .. '/' .. tostring(session.maxResets)
    .. ', derby resets: ' .. tostring(derbyResets.used) .. '/' .. tostring(derbyResets.max))

  -- What THIS FILE believes it has armed.
  local groups = {
    { 'raceManagerSpectate',   spectate.blocked,           spectate.DRIVE },
    { 'raceManagerPropulsion', spectate.propulsionBlocked, spectate.PROPULSION },
    { 'raceManagerGrabber',    spectate.grabBlocked,       spectate.GRAB },
    { 'raceManagerResets',     block.resetInputs,          block.RESET_ACTIONS },
    { 'raceManagerTeleport',   block.teleportInputs,       block.TELEPORT_ACTIONS },
  }
  for _, g in ipairs(groups) do
    line(string.format('  %-22s %s (%d action%s)', g[1],
      g[2] and 'BLOCKED' or 'released', #g[3], #g[3] == 1 and '' or 's'))
  end

  -- ...and what the engine says. Blocked while ours is released: somebody else.
  if not (core_input_actionFilter and core_input_actionFilter.isActionBlocked) then
    line('core_input_actionFilter.isActionBlocked is absent: this build cannot be '
      .. 'asked, and every filter call this mod makes may be doing nothing')
    return
  end
  local blocked, n = {}, 0
  for _, g in ipairs(groups) do
    for _, action in ipairs(g[3]) do
      local ok, is = pcall(core_input_actionFilter.isActionBlocked, action)
      if ok and is then blocked[#blocked + 1] = action; n = n + 1 end
    end
  end
  table.sort(blocked)
  line('engine reports blocked (' .. n .. '): '
    .. (n > 0 and table.concat(blocked, ', ') or 'nothing this mod covers'))
  -- Steering and reset by name: pad and keyboard use different actions.
  for _, pair in ipairs({
    { 'steering (pad/wheel)', 'steering' },
    { 'steer left (kbd)',     'steer_left' },
    { 'steer right (kbd)',    'steer_right' },
    { 'throttle (pad)',       'throttle' },
    { 'accelerate (kbd)',     'accelerate' },
    { 'recover_vehicle',      'recover_vehicle' },
    { 'reset_physics',        'reset_physics' },
    { 'recover_to_last_road', 'recover_to_last_road' },
  }) do
    local ok, is = pcall(core_input_actionFilter.isActionBlocked, pair[2])
    line(string.format('  %-22s %s', pair[1],
      (not ok) and 'could not be asked' or (is and 'BLOCKED' or 'free')))
  end
end

derby.init({
  -- Plain functions.
  palette = render.palette, drawStartPosition = render.drawStartPosition,
  -- The countdown for the Lights app. Through M: lights.lua installs further down.
  lightsCountdown = function (n) if M.lightsCountdown then M.lightsCountdown(n, true) end end,
  -- The broadcast feed (feed.lua): each state and countdown. Through M, the same way.
  feedDerby = function (d) if M.feedDerby then M.feedDerby(d) end end,
  feedDerbyCountdown = function (n) if M.feedDerbyCountdown then M.feedDerbyCountdown(n) end end,
  -- ownVehicle() for anything that moves, freezes, measures or places;
  -- playerVehicle() only for questions about the camera.
  playerVehicle = playerVehicle, ownVehicle = ownVehicle,
  vehiclePlacement = vehiclePlacement,
  -- The arena point the mouse holds, or nil (always nil for track targets). The
  -- derby draws its own highlight so its cached geometry is not rebuilt.
  nudgePick = function ()
    if not (nudge.on and nudge.sel and DERBY_TARGETS[edit.target]) then return nil end
    local list = derby.editList(edit.target)
    return list and list[nudge.sel] or nil
  end,
  placeOnStartPosition = placeOnStartPosition,
  setLocalVehicleFrozen = setLocalVehicleFrozen,
  queueFieldPlacement = queueFieldPlacement, pushNotice = pushNotice,
  inMultiplayer = inMultiplayer, localServerId = localServerId,
  fromCurrentServer = fromCurrentServer,
  releaseGridHold = releaseGridHold, requestHold = requestHold,
  -- A derby forming ends practice (assigned further down).
  practiceStop = function (why) practice.stop(why) end,
  -- Mutable scalars this file owns: getters, never values.
  phase = function () return session.phase end,
  isAdmin = function () return session.isAdmin end,
  editorOpen = function () return edit.open end,
  visualize = function () return edit.visualize end,
  maxResets = function () return session.maxResets end,
  -- Tables, by reference, so both halves see the same object.
  spectate = spectate,
  -- A getter: track.startPositions is reassigned when a layout loads.
  startPositions = function () return track.startPositions end,
  -- Shared by reference: the reset code polices both through one path.
  resets = derbyResets,
})

-- Not aliased into locals: each alias costs a slot and captures the function at
-- load time. The UI reaches the module's entry points through M.
for _, name in ipairs({
  'derbyAddMarker', 'derbyAddStartPosition', 'derbyClearBoundary',
  'derbyClearStartPositions', 'derbyDeleteLayout', 'derbyEnd',
  'derbyFormUp', 'derbyLoadLayout', 'derbyMoveMarker',
  'derbyMoveStartPosition', 'derbyPreviewMarker', 'derbyPreviewStartPosition',
  'derbyRemoveMarker', 'derbyRemoveStartPosition', 'derbyRequestLayouts',
  'derbyRequestState', 'derbySaveLayout', 'derbySetBoundaryMode',
  'derbySetConfig', 'derbySetShape',
  'derbySetShapeCenter', 'derbyStart', 'derbyToggleVisualize',
  'setDerbyEditorOpen', 'derbyReady', 'derbyReadyDriver', 'derbyReadyAll',
}) do
  M[name] = derby[name]
end


local drag = require('raceManager/drag')
block.dragLive = drag.resetsBlocked

drag.init({
  -- Plain functions.
  inMultiplayer = inMultiplayer, fromCurrentServer = fromCurrentServer,
  -- The tree for the Lights app and the broadcast feed. Through M: both install
  -- further down.
  lightsTree = function (t)
    if M.lightsTree then M.lightsTree(t) end
    if M.feedTree then M.feedTree(t) end
  end,
  feedDrag = function (d) if M.feedDrag then M.feedDrag(d) end end,
  localServerId = localServerId,
  sampledVehicle = sampledVehicle, pushNotice = pushNotice,
  -- The staging steps, straight to the game's Messages app (drag.lua).
  hudMessage = hudMessage,
  ownVehicle = ownVehicle,
  queueFieldPlacement = queueFieldPlacement,
  releaseGridHold = releaseGridHold, requestHold = requestHold,
  segmentCrossesGate = segmentCrossesGate,
  -- Is this car still landing? A getter: `field` is this file's alone.
  placementActive = function () return field.active end,
  -- A ladder pass ends practice; a solo pass counts toward it. Assigned below.
  practiceStop = function (why) practice.stop(why) end,
  practicePass = function (r) practice.passDone(r) end,
  -- Getters, not references: track.route and track.startPositions are
  -- REASSIGNED when a layout loads (tests/wiring_test.lua checks this).
  finishGate = function ()
    local n = #track.route
    return n > 0 and track.route[n] or nil
  end,
  startPositions = function () return track.startPositions end,
})

-- Not aliased into locals (see the derby).
for _, name in ipairs({
  'dragAbort', 'dragBuild', 'dragClear', 'dragPractice', 'dragRequestState',
  'dragRun', 'dragSetConfig', 'dragSetDial', 'dragSetStaging', 'dragStage',
  'dragWithdraw', 'dragReady', 'dragReadyDriver', 'dragReadyAll',
  'dragGrid', 'dragSwap', 'dragSetService', 'dragRerun',
}) do
  M[name] = drag[name]
end

-- Map switching, in a block so the handle is not a top-level local.
do
  local maps = require('raceManager/maps')
  maps.init({ inMultiplayer = inMultiplayer })
  for _, name in ipairs({
    'mapRequest', 'mapSwitch', 'mapCancel', 'onMaps',
    'mapVoteStart', 'mapVote', 'mapVoteCancel', 'mapVoteConfig', 'mapRename',
  }) do
    M[name] = maps[name]
  end
end

-- Updates from GitHub (server/RaceManager/update.lua). The state rides this
-- admin's own RM_Update; these only ask. On M, for the locals ceiling.
function M.updateCheck()
  if inMultiplayer() then TriggerServerEvent('RM_UpdateCheck', '') end
end

function M.updateStart(version)
  if type(version) ~= 'string' or version == '' or not inMultiplayer() then return end
  TriggerServerEvent('RM_UpdateStart', jsonEncode({ version = version }))
end

function M.updateCancel()
  if inMultiplayer() then TriggerServerEvent('RM_UpdateCancel', '') end
end

-- The Discord add-on (server/RaceManager/discord.lua), the same way: its state
-- is prmDiscord on this admin's RM_Update. The server checks every field.
function M.discordSet(json)
  if type(json) ~= 'string' or json == '' or #json > 2000 or not inMultiplayer() then return end
  TriggerServerEvent('RM_DiscordSet', json)
end

function M.discordTest()
  if inMultiplayer() then TriggerServerEvent('RM_DiscordTest', '') end
end

function M.discordRetry()
  if inMultiplayer() then TriggerServerEvent('RM_DiscordRetry', '') end
end

-- The League Manager link (server/RaceManager/prlm.lua): its state is
-- prmLeague on this admin's RM_Update, sent only by a server linked to a league.
function M.prlmTest()
  if inMultiplayer() then TriggerServerEvent('RM_PrlmTest', '') end
end

function M.prlmRetry()
  if inMultiplayer() then TriggerServerEvent('RM_PrlmRetry', '') end
end

function M.prlmTonight()
  if inMultiplayer() then TriggerServerEvent('RM_PrlmTonight', '') end
end

function M.prlmTonightClear()
  if inMultiplayer() then TriggerServerEvent('RM_PrlmTonightClear', '') end
end

-- Teams and car numbers (server/RaceManager/teams.lua), the same way: the
-- list rides RM_Update, and the server checks every field and either admin
-- tier may edit.
function M.teamsSet(json)
  if type(json) ~= 'string' or json == '' or #json > 2000 or not inMultiplayer() then return end
  TriggerServerEvent('RM_TeamsSet', json)
end

-- Lap records, the same way. onRecords is the RM_Records handler.
do
  local records = require('raceManager/records')
  records.init({ inMultiplayer = inMultiplayer })
  for _, name in ipairs({
    'recordsRequest', 'recordsClear', 'recordsRemove', 'recordsPracticeLap', 'onRecords',
  }) do
    M[name] = records[name]
  end
end

-- Lap history, the same way. onLaps is the RM_Laps handler.
do
  local laps = require('raceManager/laps')
  laps.init({ inMultiplayer = inMultiplayer })
  for _, name in ipairs({ 'lapsRequest', 'onLaps' }) do M[name] = laps[name] end
end

-- The Lights app's light and the start sounds, the same way. See lights.lua.
do
  local lights = require('raceManager/lights')
  lights.init({
    session = session,
    pit = pit,
    -- Behind the pace car GO is not a green. paceLap is the rule; the server
    -- arms it for a race only, and never on a point-to-point stage.
    pacedStart = function ()
      return session.paceLap and session.sessionKind == 'race' and not track.pointToPoint
    end,
  })
  for _, name in ipairs({
    'lightsSync', 'lightsCountdown', 'lightsMoment', 'lightsTree',
    'lightsResend', 'lightsSetSound', 'lightsUpdate',
  }) do
    M[name] = lights[name]
  end
end

-- The Radar app's cars, the same way. See radar.lua.
do
  local radar = require('raceManager/radar')
  radar.init({
    ownVehicle = ownVehicle, forEachVehicle = forEachVehicle, myPid = localServerId,
    isTowed = function (veh) return towed.is(veh) end,
    -- Getters: these tables are all reassigned.
    isGhost = function (id) return ghost.applied[id] == true end,
    rows = function () return session.drivers end,
    slots = function () return #track.route end,
    racing = function () return session.phase == 'racing' and session.sessionKind ~= 'quali' end,
    -- Nothing to show around a car that is gone or parked as a finished ghost,
    -- or a bystander's: nobody racing can touch it either.
    quiet = function ()
      return session.spectatorLock ~= nil or ghost.finishedOwn ~= nil
        or (isBystander and sessionRunning())
    end,
  })
  M.radarUpdate = radar.radarUpdate
  M.radarForget = radar.forget
  M.carOutline = radar.outline
end

-- Drafting, the server's switch, the same way. See draft.lua.
do
  local draft = require('raceManager/draft')
  draft.init({ forEachVehicle = forEachVehicle })
  M.draftSync, M.draftUpdate, M.draftRestore = draft.sync, draft.update, draft.restore
end

-- The Mini-Map app's shape and cars, and the feed's, the same way. See
-- trackmap.lua.
do
  local trackmap = require('raceManager/trackmap')
  local function pushRec()
    guihooks.trigger('RaceManagerTrackMapRec', trackmap.trackMapRecState())
  end
  trackmap.init({
    ownVehicle = ownVehicle, forEachVehicle = forEachVehicle, sample = sampledVehicle,
    isTowed = function (veh) return towed.is(veh) end,
    -- Getters: these tables are all reassigned.
    route = function () return track.route end,
    pointToPoint = function () return track.pointToPoint == true end,
    -- The gate test timing uses, on one gate.
    crossesGate = function (wp, p0, p1) return segmentCrossesGate(wp, p0, p1) end,
    pitEntry = function () return track.pitEntry end,
    pitExit = function () return track.pitExit end,
    pitRoute = function () return track.pitRoute end,
    joker = function () return track.jokerRoute end,
    jokerOn = function () return session.jokerEnabled == true end,
    branchesAt = function (i) return branch.bySlot[i] end,
    branches = function () return branch.list end,
    rows = function () return session.drivers end,
    inSession = sessionRunning,
    isAdmin = function () return session.isAdmin == true end,
    unsaved = function () return edit.fingerprint() ~= edit.stamp end,
    inMultiplayer = inMultiplayer,
    editorMsg = function (text) guihooks.trigger('RaceManagerEditorMsg', { msg = text }) end,
    pushRec = pushRec,
    feedWants = function () return M.feedWantsCars() end,
    feedTrack = function (s) M.feedTrack(s) end,
    feedCars = function (list, seq) M.feedCars(list, seq) end,
  })
  for _, name in ipairs({
    'trackMapLayout', 'trackMapOutline', 'trackMapClear', 'trackMapState', 'trackMapSame',
    'trackMapRecord', 'trackMapReset', 'trackMapOpen', 'trackMapClose', 'trackMapUpdate',
    'trackMapShape', 'trackMapCars', 'trackMapHeld', 'trackMapHeldPaths',
  }) do
    M[name] = trackmap[name]
  end
  -- The editor panel asks where a recording stands when it opens.
  M.trackMapRecStatus = pushRec
end

-- The welcome splash, the same way. See splash.lua.
do
  local splash = require('raceManager/splash')
  for _, name in ipairs({ 'splashOffer', 'splashReset', 'splashShow', 'splashUpdate' }) do
    M[name] = splash[name]
  end
end

-- The broadcast feed: race data for a stream's overlay, served on this PC from
-- the RM_Update every client already gets, so nothing changes on the server
-- (and it works on a rented host). See feed.lua.
do
  local feed = require('raceManager/feed')
  -- Race control (/control) calls the extension's own functions by name, and
  -- asks whether this game is logged in.
  feed.init({ build = RM_BUILD, ext = M,
    isAdmin = function () return session.isAdmin == true end,
    role = function () return session.role end })
  for _, name in ipairs({
    'feedBoot', 'feedSet', 'feedStatus', 'feedState', 'feedCountdown',
    'feedOffline', 'feedStop', 'feedUpdate', 'feedWantsCars', 'feedTrack', 'feedCars',
    'feedNewKey', 'feedOpenStyle', 'feedOpenFolder',
    'feedSetControl', 'feedNewControlKey', 'feedCopyControl', 'feedCopyPrlm', 'feedBanner', 'feedLooks',
    'feedLayouts', 'feedDerby', 'feedDerbyCountdown', 'feedDrag', 'feedTree', 'feedReview',
  }) do
    M[name] = feed[name]
  end
end

-- Contacts between cars: while a full admin has the log on, this game reports
-- its own car's contacts with other players' cars (contacts.lua). The Contact
-- Lab runs the same code over one admin's own cars (contactlab.lua).
do
  local contacts = require('raceManager/contacts')
  local lab = require('raceManager/contactlab')
  contacts.init({
    inMultiplayer = inMultiplayer, ownVehicle = ownVehicle, vehicleId = vehicleId,
    forEachVehicle = forEachVehicle, isOwn = isOwnVehicle, mpRecord = ghost.mpRecord,
    isTowed = function (veh) return towed.is(veh) end,
    isGhost = function (id) return ghost.applied[id] == true end,
    outline = M.carOutline,
    place = function () return session.place end,
    onMode = lab.onMode, onTouch = lab.onTouch, onFrame = lab.onFrame, onAfter = lab.onAfter, labSend = lab.send,
  })
  lab.init({
    build = RM_BUILD, contacts = contacts, inMultiplayer = inMultiplayer,
    ownVehicle = ownVehicle, vehicleId = vehicleId, groundAt = groundAt,
    headingRot = headingRot, refHeight = hold.refHeight, noteSelfTeleport = noteSelfTeleport,
  })
  M.contactsOnLog = contacts.onLog
  M.contactsReset = contacts.onReset
  M.contactsForget = contacts.forget
  M.contactsAftermath = contacts.aftermath
  M.onContactFlats = contacts.onFlats   -- answers from the vehicle VM
  M.contactsState = lab.onState
  M.contactLab = lab.lab
  M.contactLabLag = lab.setLag
  function M.contactsUpdate(dt)
    contacts.update(dt)
    lab.update(dt)
  end
end

function M.onIncidents(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if ok and type(data) == 'table' then guihooks.trigger('RaceManagerIncidents', data) end
end

-- After the race (server/RaceManager/review.lua): race control's view of it, a
-- driver's report, and what race control may do besides a ruling.
function M.onReview(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if ok and type(data) == 'table' then
    guihooks.trigger('RaceManagerReview', data)
    if M.feedReview then M.feedReview(data) end
  end
end

function M.report(pid, note, lap)
  pid = tonumber(pid)
  if not pid or not inMultiplayer() then return end
  TriggerServerEvent('RM_Report', jsonEncode({
    pid = pid, lap = tonumber(lap), note = type(note) == 'string' and note:sub(1, 400) or nil,
  }))
end

-- 'final', 'more', 'undo' (a ruling's number) or 'dismiss' (a report's).
function M.reviewOp(op, n)
  if inMultiplayer() then TriggerServerEvent('RM_ReviewOp', jsonEncode({ op = op, n = tonumber(n) })) end
end

function M.setReviewRule(key, value)
  if inMultiplayer() then TriggerServerEvent('RM_SetReviewRule', jsonEncode({ key = key, value = value })) end
end

function M.contactLogSet(on)
  if inMultiplayer() then TriggerServerEvent('RM_ContactLog', on and 'on' or 'off') end
end

-- One hit scoring or contacts list rule (server/RaceManager/hits.lua): a key
-- and its value.
function M.setHitRule(key, value)
  if inMultiplayer() then TriggerServerEvent('RM_SetHitRule', jsonEncode({ key = key, value = value })) end
end

-- Install from this PC: a release zip sent to the server over BeamMP's own
-- connection, for a server that cannot download it. See upload.lua.
do
  local upload = require('raceManager/upload')
  upload.init({ inMultiplayer = inMultiplayer })
  for _, name in ipairs({
    'uploadList', 'uploadOpenFolder', 'uploadStart', 'uploadCancel', 'uploadInstall',
    'uploadStatus', 'uploadAck', 'uploadUpdate',
  }) do
    M[name] = upload[name]
  end
end

-- Props get their host here, once groundAt and the renderer exist.
props.init({
  groundAt = groundAt, ownVehicle = ownVehicle, palette = render.palette,
  -- Ghosts while being edited, so the ground probes see the road.
  editing = function ()
    return edit.open and session.isAdmin and edit.target == 'prop'
  end,
  -- No collision rebuild (a hitch) while anybody is racing.
  busy = function ()
    local d = derby.derbyState.phase
    local g = drag.dragState and drag.dragState.phase
    return edit.running() or d == 'forming' or d == 'countdown' or d == 'running'
      or g == 'staging' or g == 'tree' or g == 'running'
  end,
  overlay = function ()
    return edit.open and session.isAdmin and edit.visualize and edit.target == 'prop'
  end,
  selected = function (i)
    return nudge.on and nudge.sel == i and nudge.list == props.list
  end,
})

-- After joining, ask for the live state once the socket is up.
local function joinRequestUpdate(dt)
  if not joinRequestLeft then return end
  joinRequestLeft = joinRequestLeft - dt
  if joinRequestLeft > 0 then return end
  joinRequestLeft = nil
  M.requestState()
  -- The drag ladder too: its own channel, pushed only on a change.
  drag.dragRequestState()
  -- And whether a map vote is running or voting is locked, for the vote band.
  M.mapRequest(false)
end

function M.onUpdate(dt)
  localTime = localTime + dt
  stickyUpdate(dt)          -- conditions held on the HUD: pace lap, caution, restart
  joinRequestUpdate(dt)     -- deferred state request after joining a server
  practice.autoCheck()      -- auto practice on or off, before the gates are read
  checkGates()
  pit.laneUpdate()          -- in or out of the pit lane, for its speed
  session.lift.update(dt)   -- a lift-off penalty being served (checkpoint skips)
  session.slow.update(dt)   -- over the caution or pit lane speed: one check unless held
  lapTimerUpdate(dt)        -- live lap clock for this driver's own HUD
  whiteFlagWatch()          -- the last-lap flag, waved on the approach
  reportProgress(dt)        -- live position telemetry (distance to next gate)
  drawGates(derby.derbyState.phase == 'running')
  drawStartPositions()      -- starting grid slots
  nudge.update(dt)          -- mouse editing, only while the mode is on
  fieldUpdate(dt)           -- ghosted, staggered grid placement / mass respawn
  holdUpdate(dt)            -- grid hold: verify it is holding, report position
  hold.jumpUpdate()         -- a free start: a roll off before GO is a jump
  pit.update(dt)            -- pit stalls: hold, repair in place, release
  session.refuel.update(dt) -- no refuel on reset: the car's fuel, read and put back
  pit.wear.update(dt)       -- tire wear: our car carries it while it is on
  session.limiter.update(dt) -- the speed limiter on our car: on, off, or put back
  snapshotUpdate(dt)        -- Module 1: rolling "last good position"
  snapshot.faceUpdate(dt)   -- Module 1: turn a reset car once the reset settles
  resetGuardUpdate(dt)      -- Module 1: teleport-echo window + notice throttle
  resetInputBlockUpdate()   -- Module 1: dead reset keys once the allowance is gone
  spectatorUpdate(dt)       -- Module 1: follow the spectate target when it goes
  -- The node grabber is off for the whole of a derby -- form-up, countdown and
  -- running -- not just while the cars are moving. Dragging a car into position
  -- on the grid before GO is the same cheat with better timing.
  spectate.setGrabberBlocked(derby.derbyState.phase == 'forming'
    or derby.derbyState.phase == 'countdown' or derby.derbyState.phase == 'running')
  ghostUpdate(dt)           -- ghost mode qualifying
  ghost.respawnUpdate(dt)   -- derby respawn ghosts, on the local clock
  vehicleConfigUpdate(dt)   -- Module 4: declare setup changes to the server
  derby.derbyUpdate(dt)
  derby.derbyDrawBoundary()
  -- The drag pass: the tree, the launch, the finish line and the trap speed.
  -- Costs one comparison a frame when no ladder is running.
  drag.dragUpdate(dt)
  -- The Radar app: a scan four times a second alone, twenty with a car near.
  if M.radarUpdate then M.radarUpdate(dt) end
  -- The Lights app's lift meter: one comparison unless a lift is being served.
  if M.lightsUpdate then M.lightsUpdate(dt) end
  -- Drafting: one comparison while it is on.
  M.draftUpdate()
  -- The Mini-Map app and the feed's map: a scan five times a second while
  -- either wants one, else two comparisons.
  M.trackMapUpdate(dt)
  M.splashUpdate(dt)        -- the welcome splash, only while it is up
  M.feedUpdate(dt)          -- the broadcast feed: one comparison while it is off
  M.contactsUpdate(dt)      -- contacts between cars: two comparisons while it is off
  M.uploadUpdate(dt)        -- Install from this PC: one comparison unless sending
  M.libraryUpdate(dt)       -- A layout import: one lookup unless sending
  -- Props: the world follows props.list; the overlay only on the Props tab.
  props.update(dt)
  props.draw()
end

-- Checkpoint editor API (called by the UI app)
-- ---------------------------------------------------------------------------
-- Console: dump(raceManager.ghostStatus()). Why is this car still a ghost:
-- which source measures the space around it (`boundsFrom`), and what blocks
-- the restore.
function M.ghostStatus()
  local veh = ownVehicle()
  local measured, how = false, 'no vehicle'
  if veh then
    if ghost.bounds(veh, 0) then measured = true end
    local okA, bbA = pcall(function () return veh:getSpawnWorldOOBB() end)
    local okB, bbB = pcall(function () return veh:getWorldBox() end)
    local okC = pcall(function () return veh:getInitialLength() end)
    how = (okA and bbA and 'spawnWorldOOBB')
      or (okB and bbB and 'worldBox')
      or (okC and 'vehicle dimensions')
      or 'nothing - falling back to a plain radius'
  end
  local ghosted = 0
  for _ in pairs(ghost.veh) do ghosted = ghosted + 1 end
  local reasons = {}
  for r in pairs(ghost.field) do reasons[#reasons + 1] = r end
  return {
    ownGhosted     = ghost.own.vehId ~= nil,
    settling       = ghost.own.settling,
    secondsLeft    = ghost.own.left,
    blockedFor     = ghost.own.blocked,
    blockReason    = ghost.blockReason,
    boundsMeasured = measured,
    boundsFrom     = how,
    carsGhosted    = ghosted,
    fieldReasons   = table.concat(reasons, ','),
    phase          = session.phase,
    ghostQuali     = ghostQuali,
    qualiInvisible = ghost.rules.qualiInvisible,
  }
end

function M.setEditorOpen(open)
  edit.open = open == true
  -- A closed editor cannot keep the mouse.
  if not edit.open then nudge.release() end
end

-- Sprint or circuit, and whether the sprint is a drag strip. Told to the
-- server, which owns the lap count.
function M.setPointToPoint(on, drag)
  track.pointToPoint = on == true
  track.dragStrip    = track.pointToPoint and drag == true
  render.invalidateLabels()      -- the gate labels say which mode this is
  if inMultiplayer() then
    TriggerServerEvent('RM_SetPointToPoint', jsonEncode({
      enabled = track.pointToPoint, drag = track.dragStrip,
    }))
  end
  pushRouteState()
  log('I', 'raceManager', 'Track mode: ' .. (track.dragStrip and 'DRAG STRIP'
    or track.pointToPoint and 'POINT TO POINT' or 'circuit'))
end

function M.setEditorTarget(target)
  target = tostring(target or 'main')
  if target ~= 'joker' and target ~= 'start' and target ~= 'pit'
     and target ~= 'pitEntry' and target ~= 'pitExit'
     and target ~= 'branch' and target ~= 'marker' and target ~= 'prop'
     and not DERBY_TARGETS[target] then target = 'main' end
  edit.target = target
  pushRouteState()
  log('I', 'raceManager', 'Editor target: ' .. edit.target)
end

local function activeEditorRoute()
  -- The arena's lists first (the derby module answers nil for track targets).
  if DERBY_TARGETS[edit.target] then
    return derby.editList(edit.target) or {}
  end
  if edit.target == 'joker' then return track.jokerRoute end
  if edit.target == 'pit'   then return track.pitRoute end
  if edit.target == 'pitEntry' then return track.pitEntry end
  if edit.target == 'pitExit'  then return track.pitExit end
  if edit.target == 'start' then return track.startPositions end
  if edit.target == 'branch' then return branch.list end
  if edit.target == 'marker' then return marker.list end
  if edit.target == 'prop' then return props.list end
  return track.route
end

-- Nudge mode's behavior (the table is declared at the top: the frame loop and
-- the drawing reach it from above here).
-- The cursor helpers are lua/ge/client/canvas.lua, reached with
-- require('client/canvas'); there is NO core_canvas global. Resolved once and
-- remembered as false: a failed require walks the whole package path.
function nudge.canvas()
  if nudge.cv ~= nil then return nudge.cv or nil end
  local ok, mod = pcall(require, 'client/canvas')
  nudge.cv = (ok and type(mod) == 'table' and type(mod.showCursor) == 'function')
    and mod or false
  return nudge.cv or nil
end

-- Was the cursor free when we arrived? No Lua getter exists, so this probes the
-- Canvas; nil means unknown (see nudge.release).
function nudge.cursorFree()
  local ok, on = pcall(function ()
    local c = scenetree and scenetree.findObject('Canvas')
    return c and c:isCursorOn()
  end)
  if ok and type(on) == 'boolean' then return on end
  return nil
end

-- Show or hide the cursor; lockMouse alone still frees the mouse from the
-- camera, which is the half that matters.
function nudge.cursor(show)
  local cv = nudge.canvas()
  if cv then
    local ok = pcall(function ()
      if show then cv.showCursor() else cv.hideCursor() end
    end)
    if ok then return true end
  end
  if type(lockMouse) == 'function' then
    return pcall(lockMouse, not show) and true or false
  end
  return false
end

-- Which pieces are missing, named, so a refusal says what.
function nudge.missing()
  local gaps = {}
  local okIm, im = pcall(function () return ui_imgui end)
  nudge.im = (okIm and type(im) == 'table' and type(im.IsMouseDown) == 'function')
    and im or nil
  if not nudge.im then gaps[#gaps + 1] = 'ui_imgui' end
  if type(cameraMouseRayCast) ~= 'function' then gaps[#gaps + 1] = 'cameraMouseRayCast' end
  if not (nudge.canvas() or type(lockMouse) == 'function') then
    gaps[#gaps + 1] = 'the cursor lock'
  end
  return gaps
end

function nudge.available()
  if nudge.ready ~= nil then return nudge.ready end
  local gaps = nudge.missing()
  nudge.ready = (#gaps == 0)
  if not nudge.ready then
    log('W', 'raceManager', 'Nudge mode unavailable, missing: '
      .. table.concat(gaps, ', '))
  end
  return nudge.ready
end

-- Give the mouse back, on every exit. RE-LOCK ONLY when the probe positively
-- said it was locked when we arrived: re-locking a cursor the admin already had
-- free left them unable to click anything. Unknown leaves it free.
function nudge.release()
  if not nudge.on then return end
  nudge.lift = nil   -- a held arrow ends with the mode
  -- Send anything un-sent, or the panel and the arena disagree.
  nudge.flush()
  if nudge.routeDirty then nudge.routeDirty = false; pushRouteState() end
  nudge.on, nudge.sel, nudge.dragging, nudge.list = false, nil, false, nil
  if nudge.wasFree == false then
    nudge.cursor(false)
    log('I', 'raceManager', 'Nudge mode off, mouse handed back to the camera')
  else
    log('I', 'raceManager', 'Nudge mode off, cursor left free (it was not ours to take)')
  end
  nudge.wasFree = nil
end

function nudge.set(on)
  on = on and true or false
  if on == nudge.on then return end
  if not on then nudge.release(); pushRouteState(); return end
  if not nudge.available() then
    guihooks.trigger('RaceManagerEditorMsg', {
      msg = 'Place mode cannot start, missing: ' .. table.concat(nudge.missing(), ', ') })
    return
  end
  nudge.on, nudge.sel, nudge.dragging = true, nil, false
  -- Recorded BEFORE the cursor is touched.
  nudge.wasFree = nudge.cursorFree()
  nudge.cursor(true)
  log('I', 'raceManager', 'Nudge mode on, mouse released from the camera')
  pushRouteState()
end

-- Nearest gate to the cursor ray by perpendicular distance to its center; not
-- behind the camera.
function nudge.pick(list, ray)
  if not (ray and ray.pos and ray.dir) then return nil end
  local ox, oy, oz = ray.pos.x, ray.pos.y, ray.pos.z
  local dx, dy, dz = ray.dir.x, ray.dir.y, ray.dir.z
  local dlen = math.sqrt(dx * dx + dy * dy + dz * dz)
  if dlen < 1e-6 then return nil end
  dx, dy, dz = dx / dlen, dy / dlen, dz / dlen
  local best, bestD = nil, nudge.PICK_RADIUS
  for i, wp in ipairs(list) do
    local vx, vy, vz = wp.x - ox, wp.y - oy, wp.z - oz
    local along = vx * dx + vy * dy + vz * dz
    if along > 0 then
      local px, py, pz = vx - dx * along, vy - dy * along, vz - dz * along
      local d = math.sqrt(px * px + py * py + pz * pz)
      if d < bestD then best, bestD = i, d end
    end
  end
  return best
end

-- Turn a gate in place, renormalized: a drifted heading changes the gate width.
function nudge.turn(wp, radians)
  if not wp then return end
  local hx, hy = tonumber(wp.hx) or 0, tonumber(wp.hy) or 1
  local c, s = math.cos(radians), math.sin(radians)
  local nx, ny = hx * c - hy * s, hx * s + hy * c
  local len = math.sqrt(nx * nx + ny * ny)
  if len < 1e-6 then return end
  wp.hx, wp.hy = nx / len, ny / len
end

-- Where the cursor ray crosses the horizontal plane at `z`. A DRAG FOLLOWS THIS,
-- not the world raycast, which jumps between ground and canopy over trees. The
-- drag moves a gate at its own height; height is the wheel's and buttons' job.
-- nil when the ray is too flat to meet the plane.
function nudge.planeAt(ray, z)
  if not (ray and ray.pos and ray.dir) then return nil end
  local dz = ray.dir.z
  if not dz or math.abs(dz) < 1e-4 then return nil end
  local t = (z - ray.pos.z) / dz
  if t <= 0 or t > TUNE.NUDGE_MAX_REACH * 4 then return nil end
  return ray.pos.x + ray.dir.x * t, ray.pos.y + ray.dir.y * t
end

-- Move a gate keeping its height above the ground. `newGround` is probed from
-- the gate's own height (below any canopy) by the caller; hit.z over trees is
-- the treetops.
function nudge.moveTo(wp, hit, ground, newGround)
  if not (wp and hit) then return end
  local lift = wp.z - (ground or wp.z)
  wp.x, wp.y = hit.x, hit.y
  wp.z = (newGround or hit.z) + lift
end

-- Heading for a clicked gate: from the gate it follows toward the new point, so
-- clicking along a road faces each gate down it. The first gate takes the
-- camera's flattened direction.
function nudge.headingFor(list, x, y, ray, after)
  local prev = after or list[#list]
  if prev then
    local dx, dy = x - prev.x, y - prev.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 1e-3 then return dx / len, dy / len end
  end
  if ray and ray.dir then
    local dx, dy = ray.dir.x, ray.dir.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 1e-3 then return dx / len, dy / len end
  end
  return 0, 1
end

-- Ctrl+click: a new gate there, appended, or inserted after the selected gate.
-- Goes through the ordinary editor entry points.
function nudge.place(list, hit, ray)
  if not (hit and hit.pos) then return end
  local x, y = hit.pos.x, hit.pos.y
  -- The ray lands on the ground; a gate clears it like a driven one.
  local z = liftAboveGround(x, y, hit.pos.z, TUNE.GROUND_CLEAR)
  -- Headed from the gate it goes AFTER (an insert with a selection), not the
  -- last gate of the route.
  local after = (nudge.sel and edit.target ~= 'branch') and list[nudge.sel] or list[#list]
  local hx, hy = nudge.headingFor(list, x, y, ray, after)
  local place = { x = x, y = y, z = z, hx = hx, hy = hy }
  -- The arena is the server's: request it and draw what the broadcast returns.
  -- The selection is left alone; the new index is unknown until then.
  if DERBY_TARGETS[edit.target] then
    derby.editPlace(edit.target, place)
    nudge.dragging = false
    return
  end
  -- A branch gate belongs to a slot, not an order: always an add.
  if nudge.sel and edit.target ~= 'branch' then
    local at = nudge.sel + 1
    M.insertCheckpoint(at, place)
    nudge.sel = at
  else
    M.editorAdd(place)
    nudge.sel = #list
  end
  -- A new slot is the pick, alone.
  if edit.target == 'start' then branch.pick(nudge.sel, true, true) end
  nudge.dragging = false
  pushRouteState()
end

-- Send an arena edit ONCE, when it stops moving: a drag moves the local copy
-- every frame, and every frame to the server would be a lobby broadcast.
-- `nudge.pending` is the index that moved, which the selection may not be.
function nudge.flush()
  local i = nudge.pending
  nudge.pending = nil
  if not i then return end
  if not DERBY_TARGETS[edit.target] then return end
  local list = derby.editList(edit.target)
  local wp = list and list[i]
  if wp then derby.editMove(edit.target, i, wp) end
end

-- Turn the picked gate from the panel (for a mouse with no wheel). `dir` -1 or 1.
function M.nudgeTurn(dir)
  -- Only from the panel: ignore the world click this CEF click also produced.
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  if not (nudge.on and nudge.sel and nudge.list) then return end
  local wp = nudge.list[nudge.sel]
  if not wp then return end
  local angle = (tonumber(dir) or 1) >= 0 and nudge.TURN_PER_STEP or -nudge.TURN_PER_STEP
  if edit.target == 'start' then
    branch.turnGroup(nudge.sel, angle)
  else
    nudge.turn(wp, angle)
  end
  if edit.target == 'branch' then branch.rebuild() end
  -- One discrete change: send it now.
  if DERBY_TARGETS[edit.target] then
    nudge.pending = nudge.sel
    nudge.flush()
  end
  pushRouteState()
end

-- Move the picked gate (or picked slots) up or down by `step`. A gate stops at
-- its ground clearance and a prop on the ground; slots go by stepSlot. Nothing
-- is sent or pushed. Returns whether it moved, and whether a slot landed.
function nudge.liftBy(up, step)
  local wp = nudge.sel and nudge.list and nudge.list[nudge.sel]
  if not wp then return false, false end
  if edit.target == 'start' then return branch.liftGroup(nudge.sel, up, step) end
  local clear = (edit.target == 'prop') and 0 or TUNE.GROUND_CLEAR
  local was = wp.z
  if up then
    wp.z = liftAboveGround(wp.x, wp.y, wp.z + step, clear)
  else
    wp.z = lowerToGround(wp.x, wp.y, wp.z, step, clear)
  end
  if edit.target == 'branch' then branch.rebuild() end
  return math.abs(wp.z - was) > 1e-6, false
end

-- Why a slot did not move, once per press or hold.
function nudge.liftStuck(up)
  if edit.target ~= 'start' then return end
  guihooks.trigger('RaceManagerEditorMsg', { msg = up
    and 'Start positions sit on the ground: Raise only undoes Lower'
    or 'Start positions go at most ' .. TUNE.SLOT_SINK_MAX .. ' m under the ground' })
end

-- One LIFT_STEP up or down for the picked gate, from the panel.
function M.nudgeLift(dir)
  -- Only from the panel (see nudgeTurn).
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  if not (nudge.on and nudge.sel and nudge.list) then return end
  local up = (tonumber(dir) or 1) >= 0
  if not nudge.liftBy(up, TUNE.LIFT_STEP) then nudge.liftStuck(up) end
  if DERBY_TARGETS[edit.target] then
    nudge.pending = nudge.sel
    nudge.flush()
  end
  pushRouteState()
end

-- An arrow HELD on the panel: one LIFT_STEP now, then nudge.liftTick moves it
-- faster the longer it is held. The panel repeats this while held (a keep-alive)
-- and sends dir 0 on release. A slot lowered onto the ground stops there: going
-- under it takes another press.
function M.nudgeLiftHold(dir)
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  dir = tonumber(dir) or 0
  local h = nudge.lift
  if dir == 0 then
    if h then nudge.liftEnd() end
    return
  end
  local up = dir > 0
  if h and h.up == up then h.quiet = 0; return end
  if h then nudge.liftEnd() end
  if not (nudge.on and nudge.sel and nudge.list) then return end
  h = { up = up, age = 0, quiet = 0, stuck = false, halt = false }
  nudge.lift = h
  local moved, landed = nudge.liftBy(up, TUNE.LIFT_STEP)
  if not moved then h.stuck = true; nudge.liftStuck(up) end
  h.halt = landed
  -- The arena hears it once, on release (as a drag).
  if DERBY_TARGETS[edit.target] then nudge.pending = nudge.sel end
  pushRouteState()
end

-- The hold is over: send what moved.
function nudge.liftEnd()
  nudge.lift = nil
  nudge.flush()
  nudge.routeDirty = false
  pushRouteState()
end

-- One frame of a held arrow. Ends itself when the panel stops repeating.
function nudge.liftTick(dt)
  local h = nudge.lift
  if not h then return end
  h.age, h.quiet = h.age + dt, h.quiet + dt
  if h.quiet > TUNE.LIFT_HOLD_TIMEOUT or not (nudge.sel and nudge.list) then
    nudge.liftEnd()
    return
  end
  if h.halt or h.age < TUNE.LIFT_HOLD_DELAY then return end
  local v = math.min(TUNE.LIFT_HOLD_SPEED
    + TUNE.LIFT_HOLD_ACCEL * (h.age - TUNE.LIFT_HOLD_DELAY), TUNE.LIFT_HOLD_MAX)
  local moved, landed = nudge.liftBy(h.up, v * dt)
  if moved then
    h.stuck, h.halt = false, landed
    if DERBY_TARGETS[edit.target] then nudge.pending = nudge.sel end
    nudge.routeDirty = true
  elseif not h.stuck then
    h.stuck = true
    nudge.liftStuck(h.up)
  end
end

-- Delete the picked gate, from the panel rather than a guessed keybind.
function M.nudgeDelete()
  -- Reached only from the panel: see the note on nudgeTurn.
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  if not (nudge.on and nudge.sel) then return end
  local i = nudge.sel
  nudge.sel, nudge.dragging = nil, false
  if DERBY_TARGETS[edit.target] then
    derby.editRemove(edit.target, i)
    pushRouteState()
    return
  end
  if edit.target == 'start' then
    branch.removeGroup(i)
  else
    M.removeCheckpoint(i)
  end
  pushRouteState()
end

-- One frame of the mode, fully guarded: a throw here takes the mod down.
function nudge.update(dt)
  if not nudge.on then return end
  -- Ends when its editor closes, the admin logs out or a session starts. The
  -- arena's targets need the Derby Editor open, the track's the track editor.
  local ownerOpen
  if DERBY_TARGETS[edit.target] then
    ownerOpen = derby.derbyState.editorOpen
  else
    ownerOpen = edit.open
  end
  if not (ownerOpen and session.isAdmin) or sessionRunning() then
    nudge.release()
    return
  end
  local im = nudge.im
  if not im then return end
  -- Never steal a click meant for a UI panel.
  local wantsUi = false
  pcall(function () wantsUi = im.GetIO().WantCaptureMouse end)
  -- A panel press cannot become a drag (the grace may arrive a frame late; a
  -- drag needs several frames of held movement anyway).
  if nudge.uiGrace > 0 then
    nudge.uiGrace = nudge.uiGrace - 1
    nudge.dragging = false
    nudge.grabX, nudge.grabY = nil, nil
  end

  local list = activeEditorRoute()
  nudge.list = list
  -- A held panel arrow (its uiGrace keeps the press from picking or dragging).
  nudge.liftTick(tonumber(dt) or 0)
  local ray, hit
  pcall(function () ray = getCameraMouseRay() end)
  pcall(function () hit = cameraMouseRayCast(false) end)

  local down, held, up = false, false, false
  pcall(function ()
    down = im.IsMouseClicked(0)
    held = im.IsMouseDown(0)
    up   = im.IsMouseReleased(0)
  end)

  local ctrl, shift = false, false
  pcall(function ()
    local io_ = im.GetIO()
    ctrl, shift = io_.KeyCtrl == true, io_.KeyShift == true
  end)

  -- Ctrl+click PLACES, checked first so one click never places and then drags.
  if down and ctrl and not wantsUi then
    nudge.place(list, hit, ray)
    return
  end

  -- A click that picks nothing keeps the selection: a panel press arrives here
  -- as a world click too, and clearing on a miss greyed out the buttons.
  if down and not wantsUi and nudge.uiGrace <= 0 then
    local picked = nudge.pick(list, ray)
    local grid = edit.target == 'start'
    if grid and shift and picked then
      -- Shift+click adds a grid slot to the group or takes it out. No drag.
      branch.pick(picked, nil)
      if branch.gridTool.picked[list[picked]] then nudge.sel = picked end
      branch.syncSel()
      picked = nil
      pushRouteState()
    elseif grid and picked then
      -- A slot outside the group starts a new one; inside, the group is held.
      if not branch.gridTool.picked[list[picked]] then branch.pick(picked, true, true) end
      nudge.sel = picked
      pushRouteState()
    elseif picked and picked ~= nudge.sel then
      nudge.sel = picked
      pushRouteState()
    end
    nudge.dragging = picked ~= nil
    -- Where the cursor was at the grab. A drag moves the gate BY the cursor's
    -- travel, never TO the ray hit (it passes through the gate to the ground
    -- behind, which teleported gates under the map; a click is several frames).
    local wpSel = picked and list[picked]
    if wpSel then
      -- The drag plane stays at the grab height: a slot reseated on the ground
      -- mid-drag would otherwise move the plane, and the plane the slot.
      nudge.grabZ = wpSel.z
      nudge.grabX, nudge.grabY = nudge.planeAt(ray, wpSel.z)
      nudge.lifts = grid and branch.groupLifts(branch.groupOf(picked)) or nil
    else
      nudge.grabX, nudge.grabY = nil, nil
    end
  end
  if up then
    nudge.dragging = false
    nudge.grabX, nudge.grabY = nil, nil
    nudge.lifts = nil
    -- A drag ending is when the arena's owner is told.
    nudge.flush()
  end

  local wp = nudge.sel and list[nudge.sel]
  if not wp then
    if nudge.sel ~= nil then
      nudge.sel, nudge.dragging = nil, false
      pushRouteState()
    end
    nudge.dragging = false
    return
  end

  -- No early returns: the scroll handling shares this frame. A drag is purely
  -- horizontal on the plane at the grab height; the floor can only lift a gate
  -- out of a hill, and a grid slot keeps its height over the ground.
  if nudge.dragging and held and nudge.grabX then
    local cx, cy = nudge.planeAt(ray, nudge.grabZ or wp.z)
    if cx then
      local dx, dy = cx - nudge.grabX, cy - nudge.grabY
      local d2 = dx * dx + dy * dy
      if d2 > TUNE.NUDGE_MAX_REACH * TUNE.NUDGE_MAX_REACH then
        -- The plane crossing shot off past the horizon: re-anchor, do not apply.
        nudge.grabX, nudge.grabY = cx, cy
      elseif d2 >= TUNE.NUDGE_DRAG_MIN * TUNE.NUDGE_DRAG_MIN then
        nudge.grabX, nudge.grabY = cx, cy
        -- A gate dragged into rising ground lifts only. A prop follows it.
        if edit.target == 'start' then
          branch.dragGroup(nudge.sel, dx, dy, nudge.lifts)
        elseif edit.target == 'prop' then
          wp.x, wp.y = wp.x + dx, wp.y + dy
          props.seat(wp)
        else
          wp.x, wp.y = wp.x + dx, wp.y + dy
          wp.z = liftAboveGround(wp.x, wp.y, wp.z, TUNE.GROUND_CLEAR)
        end
        if edit.target == 'branch' then branch.rebuild() end
        if edit.target == 'start' then branch.gridTool.generated = false end
        -- Noted, not sent: nudge.flush sends it on release.
        if DERBY_TARGETS[edit.target] then nudge.pending = nudge.sel end
        nudge.routeDirty = true
      end
    end
  end
  -- The world draws the local copy every frame; the panel hears a drag or a
  -- held arrow every few frames and once more when it ends.
  if nudge.routeDirty then
    nudge.pushIn = (nudge.pushIn or 0) - 1
    if nudge.pushIn <= 0 or not (nudge.dragging or nudge.lift) then
      nudge.routeDirty, nudge.pushIn = false, TUNE.NUDGE_PUSH_FRAMES
      pushRouteState()
    end
  end

  -- Scroll turns the selected gate; SHIFT+SCROLL raises and lowers it, the only
  -- control that moves a gate vertically (the size sliders set its extent, not
  -- its position, and cannot dig a buried gate out). A picked grid group turns
  -- and lifts as one block.
  local wheel = 0
  pcall(function () wheel = im.GetIO().MouseWheel or 0 end)
  if wheel ~= 0 and not wantsUi then
    if shift then
      -- The arrows' step; floored as they are (nudge.liftBy).
      if not nudge.liftBy(wheel > 0, math.abs(wheel) * TUNE.LIFT_STEP) then
        nudge.liftStuck(wheel > 0)
      end
    elseif edit.target == 'start' then
      branch.turnGroup(nudge.sel, wheel * nudge.TURN_PER_STEP)
    else
      nudge.turn(wp, wheel * nudge.TURN_PER_STEP)
    end
    if edit.target == 'branch' then branch.rebuild() end
    pushRouteState()
  end
end

-- Rebuild slot -> branch gates after every edit, so the editor and the crossing
-- code agree. A slot with none gets no entry (the crossing path tests for nil).
function branch.rebuild()
  local bySlot = {}
  for _, g in ipairs(branch.list) do
    local slot = tonumber(g.slot)
    if slot then
      slot = math.floor(slot)
      local at = bySlot[slot]
      if not at then at = {}; bySlot[slot] = at end
      at[#at + 1] = g
    end
  end
  branch.bySlot = bySlot
end

-- The lowest checkpoint with no branch gate yet, for drive-and-click mirror laps.
function branch.nextFreeSlot()
  for i = 1, math.max(#track.route, 1) do
    if not branch.bySlot[i] then return i end
  end
  return math.max(#track.route, 1)
end

-- Which checkpoint the next placed branch gate belongs to.
function M.setBranchSlot(slot)
  slot = math.floor(tonumber(slot) or 1)
  if slot < 1 then slot = 1 end
  if #track.route > 0 and slot > #track.route then slot = #track.route end
  branch.editSlot = slot
  pushRouteState()
end

-- The gate the out lap arms first. The S/F line counts: a grid can sit between
-- the last checkpoint and the line.
function M.setFirstCheckpoint(slot)
  slot = math.floor(tonumber(slot) or 1)
  if slot < 1 or slot > #track.route then slot = 1 end
  track.firstCheckpoint = slot
  pushRouteState()
  log('I', 'raceManager', 'Out lap starts at checkpoint ' .. slot)
end

-- The gate an out lap from the pit stalls arms first.
function M.setPitFirstCheckpoint(slot)
  slot = math.floor(tonumber(slot) or 1)
  if slot < 1 or slot > #track.route then slot = 1 end
  track.pitFirstCheckpoint = slot
  pushRouteState()
  log('I', 'raceManager', 'Out lap from the pit stalls starts at checkpoint ' .. slot)
end

-- --- Sectors ------------------------------------------------------------------
-- Stretches of the lap timed on their own, named by the gates they run between
-- (0 is the line). Display only: nothing is scored by them. Every edit forgets
-- this driver's bests, which belonged to the sectors as they were.
function timing.sectorEnd(v)
  v = math.floor(tonumber(v) or 0)
  if v < 0 or v >= #track.route then v = 0 end
  return v
end

-- A new sector starts where the last one ends and runs to the next gate, so
-- adding them one after another walks round the lap.
function M.addSector()
  if #track.route < 2 then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Place the main route first' })
    return
  end
  if #track.sectors >= TUNE.MAX_SECTORS then
    guihooks.trigger('RaceManagerEditorMsg', {
      msg = 'A layout has at most ' .. TUNE.MAX_SECTORS .. ' sectors',
    })
    return
  end
  local last = track.sectors[#track.sectors]
  local from = last and timing.gateKey(last.to) or 0
  track.sectors[#track.sectors + 1] = { from = from, to = timing.sectorEnd(from + 1) }
  timing.bestSector = {}
  pushRouteState()
  log('I', 'raceManager', 'Sector ' .. #track.sectors .. ' added')
end

-- Either end, or both; nil leaves that end where it is.
function M.setSector(index, from, to)
  local sec = track.sectors[math.floor(tonumber(index) or 0)]
  if not sec then return end
  if from ~= nil then sec.from = timing.sectorEnd(from) end
  if to ~= nil then sec.to = timing.sectorEnd(to) end
  timing.bestSector = {}
  pushRouteState()
end

-- The ones after it close up and take the numbers down by one.
function M.removeSector(index)
  index = math.floor(tonumber(index) or 0)
  if not track.sectors[index] then return end
  table.remove(track.sectors, index)
  timing.bestSector = {}
  pushRouteState()
  log('I', 'raceManager', 'Sector ' .. index .. ' removed')
end

-- Re-point a placed branch gate at another checkpoint (two on one is fine).
function M.setBranchGateSlot(index, slot)
  index = math.floor(tonumber(index) or 0)
  local g = branch.list[index]
  if not g then return end
  slot = math.floor(tonumber(slot) or 1)
  if slot < 1 then slot = 1 end
  if #track.route > 0 and slot > #track.route then slot = #track.route end
  g.slot = slot
  branch.rebuild()
  pushRouteState()
end

-- Drop one branch gate; its checkpoint keeps its other gates.
function M.removeBranchGate(index)
  index = math.floor(tonumber(index) or 0)
  if not branch.list[index] then return end
  table.remove(branch.list, index)
  branch.rebuild()
  pushRouteState()
  log('I', 'raceManager', 'Branch gate ' .. index .. ' removed')
end

-- Place at the car (or `place`). A gate's size is fixed HERE, inherited from
-- the gate before it, never read live from a global (a slider once resized a
-- whole circuit retroactively). Start positions get no dimensions.
function M.editorAdd(place)
  local driven = place == nil
  place = place or vehiclePlacement()
  if not place then
    log('W', 'raceManager', 'Editor: no player vehicle, cannot place')
    return
  end
  local target = activeEditorRoute()
  -- A prop has no gate size; a driven one goes in front of the car.
  if edit.target == 'prop' then
    target[#target + 1] = props.fromPlace(place, driven)
    pushRouteState()
    return
  end
  if edit.target ~= 'start' then
    local prev = target[#target]
    place.width  = clampWidth(prev and prev.width  or track.checkpointWidth)
    place.height = clampHeight(prev and prev.height or track.checkpointHeight)
    place.depth  = clampDepth(prev and prev.depth  or track.checkpointDepth)
    if edit.target == 'pit' then pit.sizeFrom(place, prev) end
  end
  -- A branch gate is placed AGAINST a checkpoint, and a second one ADDS another
  -- way through it (moving is Nudge or Move Here).
  if edit.target == 'branch' then
    if #track.route == 0 then
      guihooks.trigger('RaceManagerEditorMsg', { msg = 'Place the main route first' })
      return
    end
    local slot = math.floor(branch.editSlot or 1)
    if slot < 1 then slot = 1 end
    if slot > #track.route then slot = #track.route end
    place.slot = slot
    branch.list[#branch.list + 1] = place
    branch.rebuild()
    branch.editSlot = branch.nextFreeSlot()
    pushRouteState()
    log('I', 'raceManager', 'Branch gate added for CP ' .. slot)
    return
  end
  -- A marker takes the editor's current symbol, changeable afterwards.
  if edit.target == 'marker' then
    place.kind = marker.validKind(marker.kind) or 'right'
  end
  -- A slot is the ground under its level footprint, not the car's ref node.
  if edit.target == 'start' then branch.seatSlot(place, 0) end
  target[#target + 1] = place
  -- A hand-placed slot ends the generator's ownership of the grid.
  if edit.target == 'start' then branch.gridTool.generated = false end
  pushRouteState()
end

-- `index` nil sets the symbol for the next marker; a number re-labels that
-- placed marker without moving it.
function M.setMarkerKind(kind, index)
  local k = marker.validKind(kind)
  if not k then return end
  local i = tonumber(index)
  if i then
    i = math.floor(i)
    local m = marker.list[i]
    if not m then return end
    m.kind = k
    log('I', 'raceManager', 'Marker ' .. i .. ' set to ' .. k)
  else
    marker.kind = k
    log('I', 'raceManager', 'Next marker will be ' .. k)
  end
  pushRouteState()
end

-- `index` nil sets what the next prop is; a number swaps that placed prop.
function M.setPropKind(kind, index)
  if props.setKind(kind, index) then pushRouteState() end
end

-- A ghost prop is drawn and never collides: a guide, not a wall.
function M.setPropSolid(index, on)
  if props.setSolid(index, on) then pushRouteState() end
end

-- Half a turn, for a board whose face came out on the far side.
function M.flipProp(index)
  if props.flip(index) then pushRouteState() end
end

function M.editorUndo()
  local target = activeEditorRoute()
  if #target > 0 then
    target[#target] = nil
    if edit.target == 'joker' then
      if session.jokerArmed > #track.jokerRoute then session.jokerArmed = math.max(#track.jokerRoute, 1) end
    elseif edit.target == 'main' and session.armedWp > #track.route then
      session.armedWp = math.max(#track.route, 1)
    elseif edit.target == 'branch' then
      branch.rebuild()
      branch.editSlot = branch.nextFreeSlot()
    end
    pushRouteState()
  end
end

function M.editorClear()
  -- Each target clears its own list; only main clears the track.
  if edit.target == 'pit' then
    track.pitRoute = {}
    pushRouteState()
    log('I', 'raceManager', 'Pit stalls cleared')
    return
  end
  -- Without this, clearing on the Marker tab wiped the main route.
  if edit.target == 'marker' then
    marker.list = {}
    pushRouteState()
    log('I', 'raceManager', 'Markers cleared')
    return
  end
  if edit.target == 'prop' then
    props.list = {}
    pushRouteState()
    log('I', 'raceManager', 'Props cleared')
    return
  end
  if edit.target == 'joker' then
    track.jokerRoute   = {}
    session.jokerArmed   = 1
    session.jokerTaken   = false
    session.jokerLapUsed = nil
    session.jokerRuns    = 0
    pushRouteState()
    log('I', 'raceManager', 'Joker route cleared')
    return
  end
  if edit.target == 'start' then
    track.startPositions = {}
    session.gridSlot = nil
    branch.gridTool.generated = false
    pushRouteState()
    log('I', 'raceManager', 'Start positions cleared')
    return
  end
  -- Branch gates only: the lap they branch off survives.
  if edit.target == 'branch' then
    branch.list   = {}
    branch.bySlot = {}
    branch.editSlot = 1
    pushRouteState()
    log('I', 'raceManager', 'Branch gates cleared')
    return
  end
  clearTrackState('editor clear')
end

-- --- Start position editing -------------------------------------------------
-- Placed slots stay editable: move one to where the car is standing now, or
-- drop it and let the rest of the grid close up.
function M.moveStartPosition(index)
  index = math.floor(tonumber(index) or 0)
  if not track.startPositions[index] then
    log('W', 'raceManager', 'moveStartPosition: no start position at ' .. tostring(index))
    return
  end
  local place = vehiclePlacement()
  if not place then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Get in a vehicle first' })
    return
  end
  branch.floorSlot(place)
  local picked = branch.gridTool.picked
  if picked[track.startPositions[index]] then picked[place] = true end
  track.startPositions[index] = place
  -- Hand-placed now: the grid sliders let go of it.
  branch.gridTool.generated = false
  pushRouteState()
  log('I', 'raceManager', 'Start position ' .. index .. ' moved to the current vehicle')
end

function M.removeStartPosition(index)
  index = math.floor(tonumber(index) or 0)
  if not track.startPositions[index] then return end
  table.remove(track.startPositions, index)
  if session.gridSlot and session.gridSlot > #track.startPositions then session.gridSlot = nil end
  branch.gridTool.generated = false
  pushRouteState()
end

-- Preview: stand the car on a placed slot so the creator can check spacing
-- without starting a race. Never freezes - this is an editor convenience.
function M.previewStartPosition(index)
  index = math.floor(tonumber(index) or 0)
  local sp = track.startPositions[index]
  if not sp then return end
  if not placeOnStartPosition(sp) then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Could not move the vehicle' })
  end
end

-- Move a placed gate (any editor list) to where the car is, keeping its size.
function M.moveCheckpoint(index)
  index = math.floor(tonumber(index) or 0)
  local list = activeEditorRoute()
  local wp = list[index]
  if not wp then
    log('W', 'raceManager', 'moveCheckpoint: nothing at index ' .. tostring(index))
    return
  end
  local place = vehiclePlacement()
  if not place then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Get in a vehicle first' })
    return
  end
  -- A prop goes in front of the car, as when placed, keeping its kind.
  if edit.target == 'prop' then place = props.fromPlace(place, true, wp.kind) end
  wp.x, wp.y, wp.z = place.x, place.y, place.z
  wp.hx, wp.hy = place.hx, place.hy
  pushRouteState()
  log('I', 'raceManager', string.format('%s %d moved to the current vehicle',
    edit.target, index))
end

-- Stand the car on a placed gate, facing the way through it, so the creator can
-- see what a driver will see. Never freezes: this is an editor convenience.
function M.previewCheckpoint(index)
  index = math.floor(tonumber(index) or 0)
  local wp = activeEditorRoute()[index]
  if not wp then return end
  -- On a prop is inside it: stand back and face it instead.
  if edit.target == 'prop' then wp = props.viewpoint(wp) end
  if not placeOnStartPosition(wp) then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Could not move the vehicle' })
  end
end

-- --- Taking things back -----------------------------------------------------
-- Remove, insert and reorder on whichever list the editor is pointed at. Each
-- must renumber the BRANCH GATES in step: they address a checkpoint by number.
function branch.shiftSlots(from, delta)
  for _, g in ipairs(branch.list) do
    local s = tonumber(g.slot)
    if s and s >= from then g.slot = s + delta end
  end
  -- The out lap's first checkpoint is addressed by number too.
  local f = track.firstCheckpoint or 1
  if f > 1 and f >= from then track.firstCheckpoint = math.max(f + delta, 1) end
  local pf = track.pitFirstCheckpoint or 1
  if pf > 1 and pf >= from then track.pitFirstCheckpoint = math.max(pf + delta, 1) end
  -- And the ends of the sectors. The line (0) is not a number that moves.
  for _, sec in ipairs(track.sectors) do
    if sec.from > 0 and sec.from >= from then sec.from = math.max(sec.from + delta, 0) end
    if sec.to > 0 and sec.to >= from then sec.to = math.max(sec.to + delta, 0) end
  end
end

-- Drop the branch gates of a checkpoint that is going away.
function branch.dropSlot(slot)
  local dropped = 0
  for i = #branch.list, 1, -1 do
    if tonumber(branch.list[i].slot) == slot then
      table.remove(branch.list, i)
      dropped = dropped + 1
    end
  end
  return dropped
end

function M.removeCheckpoint(index)
  index = math.floor(tonumber(index) or 0)
  local list = activeEditorRoute()
  if not list[index] then
    log('W', 'raceManager', 'removeCheckpoint: nothing at index ' .. tostring(index))
    return
  end
  table.remove(list, index)
  if edit.target == 'main' then
    local dropped = branch.dropSlot(index)
    timing.sectorsLoseGate(index)
    branch.shiftSlots(index + 1, -1)
    branch.rebuild()
    if dropped > 0 then
      guihooks.trigger('RaceManagerEditorMsg', {
        msg = 'Checkpoint ' .. index .. ' removed: ' .. dropped
          .. ' branch gate(s) on that slot dropped with it',
      })
    end
    if session.armedWp > #track.route then session.armedWp = math.max(#track.route, 1) end
  elseif edit.target == 'joker' then
    if session.jokerArmed > #track.jokerRoute then session.jokerArmed = math.max(#track.jokerRoute, 1) end
  elseif edit.target == 'branch' then
    branch.rebuild()
    branch.editSlot = branch.nextFreeSlot()
  end
  pushRouteState()
  log('I', 'raceManager', string.format('%s %d removed', edit.target, index))
end

-- Place a gate BEFORE an existing one, at the car.
function M.insertCheckpoint(index, place)
  index = math.floor(tonumber(index) or 0)
  local list = activeEditorRoute()
  if index < 1 then index = 1 end
  if index > #list + 1 then index = #list + 1 end
  local driven = place == nil
  place = place or vehiclePlacement()
  if not place then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Get in a vehicle first' })
    return
  end
  if edit.target == 'prop' then
    place = props.fromPlace(place, driven)
  elseif edit.target == 'start' then
    branch.floorSlot(place)
  else
    local prev = list[index] or list[#list]
    place.width  = clampWidth(prev and prev.width  or track.checkpointWidth)
    place.height = clampHeight(prev and prev.height or track.checkpointHeight)
    place.depth  = clampDepth(prev and prev.depth  or track.checkpointDepth)
    if edit.target == 'pit' then pit.sizeFrom(place, prev) end
  end
  if edit.target == 'branch' then
    guihooks.trigger('RaceManagerEditorMsg', {
      msg = 'Branch gates are placed against a slot, not in an order',
    })
    return
  end
  table.insert(list, index, place)
  if edit.target == 'main' then
    branch.shiftSlots(index, 1)
    branch.rebuild()
  end
  pushRouteState()
  log('I', 'raceManager', string.format('%s inserted at %d', edit.target, index))
end

-- Move one gate (or grid slot) in the order; slot 1 of a grid is pole.
function M.reorderCheckpoint(from, to)
  from = math.floor(tonumber(from) or 0)
  to   = math.floor(tonumber(to) or 0)
  local list = activeEditorRoute()
  if not list[from] or from == to then return end
  if to < 1 then to = 1 end
  if to > #list then to = #list end
  local item = table.remove(list, from)
  table.insert(list, to, item)
  if edit.target == 'main' then
    -- Branch slots follow: `from` goes to `to`, everything between shifts one.
    local lo, hi, step = math.min(from, to), math.max(from, to), (from < to) and -1 or 1
    for _, g in ipairs(branch.list) do
      local s = tonumber(g.slot)
      if s == from then g.slot = to
      elseif s and s >= lo and s <= hi then g.slot = s + step end
    end
    local f = track.firstCheckpoint or 1
    if f > 1 then
      if f == from then track.firstCheckpoint = to
      elseif f >= lo and f <= hi then track.firstCheckpoint = f + step end
    end
    local pf = track.pitFirstCheckpoint or 1
    if pf > 1 then
      if pf == from then track.pitFirstCheckpoint = to
      elseif pf >= lo and pf <= hi then track.pitFirstCheckpoint = pf + step end
    end
    timing.sectorsReorder(from, to)
    branch.rebuild()
  end
  pushRouteState()
  log('I', 'raceManager', string.format('%s %d moved to %d', edit.target, from, to))
end

-- --- Building a grid without driving it -------------------------------------

-- The grid generator's state: what was generated, from where, how far apart,
-- so the sliders can re-lay it.
branch.gridTool = {
  generated = false,   -- was this grid laid out by the generator?
  anchor    = nil,     -- { x, y, z, hx, hy } the row-1 slot it was built from
  count     = 0,
  spacing   = 8,       -- meters between rows
  stagger   = 6,       -- meters between the cars ACROSS a row
  width     = 2,       -- cars per row
  -- The slots picked to move together, keyed by slot TABLE so a remove or a
  -- reorder keeps pointing at the same slots. Weak: a dropped slot falls out.
  picked    = setmetatable({}, { __mode = 'k' }),
}

-- --- Keeping a slot out of the ground ---------------------------------------
-- A slot is drawn, and a car dropped, as a LEVEL box START_SLOT_LEN by
-- START_SLOT_WIDE. On a hill or a banking the centre can clear the ground with
-- one end in it, so every slot height here is taken over the whole footprint.

-- The ground at (x, y) near height `z`: the first surface down from
-- SLOT_PROBE_UP above it, else groundAt's search.
function branch.groundNear(x, y, z)
  if type(castRayStatic) == 'function' then
    local from = z + TUNE.SLOT_PROBE_UP
    local reach = TUNE.SLOT_PROBE_UP + TUNE.GROUND_PROBE_DOWN
    local ok, dist = pcall(castRayStatic, vec3(x, y, from), vec3(0, 0, -1), reach)
    if ok and type(dist) == 'number' and dist < reach then return from - dist end
  end
  return groundAt(x, y, z)
end

-- The ground at (x1, y1), walked to from (x0, y0) where it is g0, a step at a
-- time: one probe from far away starts under a climb and misses it. g0 when
-- nothing is found.
function branch.groundToward(x0, y0, g0, x1, y1)
  local dx, dy = x1 - x0, y1 - y0
  local n = math.ceil(math.sqrt(dx * dx + dy * dy) / TUNE.SLOT_PROBE_STEP)
  if n < 1 then n = 1 end
  local g = g0
  for s = 1, n do
    g = branch.groundNear(x0 + dx * s / n, y0 + dy * s / n, g) or g
  end
  return g
end

-- The highest ground under a slot's footprint (centre and corners) probed near
-- `z`, and the ground at its centre. nil, nil with no ground found.
function branch.footGround(sp, z)
  local fx, fy = sp.hx or 0, sp.hy or 1
  local rx, ry = fy, -fx
  local hl, hw = TUNE.START_SLOT_LEN * 0.5, TUNE.START_SLOT_WIDE * 0.5
  local mid = branch.groundNear(sp.x, sp.y, z)
  local top = mid
  for sf = -1, 1, 2 do
    for sr = -1, 1, 2 do
      local g = branch.groundNear(sp.x + fx * sf * hl + rx * sr * hw,
                                  sp.y + fy * sf * hl + ry * sr * hw, z)
      if g and (not top or g > top) then top = g end
    end
  end
  return top, mid
end

-- A slot's height off the highest ground under it, held to its band: 0 on the
-- ground, down to -SLOT_SINK_MAX when lowered by hand. A floating slot reads 0,
-- so its next move puts it on the ground.
function branch.bandLift(lift)
  return math.min(math.max(tonumber(lift) or 0, -TUNE.SLOT_SINK_MAX), 0)
end

function branch.slotLift(sp)
  local top = branch.footGround(sp, sp.z)
  if not top then return 0 end
  return branch.bandLift(sp.z - top)
end

-- Stand a slot `lift` off the highest ground under it, probed near `z` (its
-- own height by default). Left where it is when no ground is found.
function branch.seatSlot(sp, lift, z)
  local top = branch.footGround(sp, z or sp.z)
  if top then sp.z = top + branch.bandLift(lift) end
end

-- Hold a slot to its band where it stands: a floating one comes down onto the
-- ground, a buried one up to SLOT_SINK_MAX under it.
function branch.floorSlot(sp)
  branch.seatSlot(sp, branch.slotLift(sp))
end

-- Raise or lower a slot by `step`. Down lands a floating slot on the ground
-- first, then sinks it a step at a time; up never lifts it off the ground (a
-- car lands on the ground under a floating slot anyway). Free with no ground.
-- Returns whether it moved, and whether it just landed on the ground.
function branch.stepSlot(sp, step, up)
  step = math.abs(step)
  local was = sp.z
  local top = branch.footGround(sp, sp.z)
  if not top then
    sp.z = up and (sp.z + step) or (sp.z - step)
    return true, false
  end
  local lo = top - TUNE.SLOT_SINK_MAX
  if up then
    sp.z = math.max(math.min(sp.z + step, math.max(top, sp.z)), lo)
  elseif sp.z > top + 1e-3 then
    sp.z = top
    return true, true
  else
    -- A slot already past the band (an old layout) is not sunk further.
    sp.z = math.max(sp.z - step, math.min(lo, sp.z))
  end
  return math.abs(sp.z - was) > 1e-6, false
end

-- Lay N slots back down an anchor's heading, `width` abreast, each row CENTERED
-- on the anchor (so changing the width does not walk the grid sideways).
-- `stagger` is the gap between adjacent cars across a row.
function branch.layOutGrid(anchor, count, spacing, stagger, width, replace)
  local fx, fy = anchor.hx, anchor.hy
  local rx, ry = fy, -fx        -- the right-hand perpendicular
  width = math.floor(tonumber(width) or 2)
  if width < 1 then width = 1 end
  if width > TUNE.GRID_MAX_WIDTH then width = TUNE.GRID_MAX_WIDTH end
  if replace then track.startPositions = {} end
  local mid = (width - 1) * 0.5
  -- Every slot stands on the highest ground under its own footprint, probed
  -- from the anchor's height, so no corner is under the map (a flat plane
  -- through a hill buries rows; a bridge grid stays on the deck). The anchor's
  -- z is a car's ref node or a slot, so no offset is taken from it.
  local _, under = branch.footGround(anchor, anchor.z)
  -- Walked to from the slot a row ahead in the same column, so a climb or a
  -- banking away from the anchor is followed rather than probed from below.
  local ahead = {}
  local base = { x = anchor.x, y = anchor.y, g = under or anchor.z }
  for i = 0, count - 1 do
    local row  = math.floor(i / width)
    local col  = i % width
    local back = row * spacing
    local side = (col - mid) * stagger
    local x = anchor.x - fx * back + rx * side
    local y = anchor.y - fy * back + ry * side
    local from = ahead[col] or base
    local g = branch.groundToward(from.x, from.y, from.g, x, y)
    local sp = { x = x, y = y, z = g, hx = fx, hy = fy }
    branch.seatSlot(sp, 0)
    ahead[col] = { x = x, y = y, g = g }
    track.startPositions[#track.startPositions + 1] = sp
  end
end

-- Generate start positions. `from` names a placed slot to anchor on (its
-- heading too), else the car. NOT M.generateGrid: that later definition forms
-- the race grid, and last-assignment-wins erased this one.
function M.generateStartPositions(count, spacing, stagger, from, width)
  count   = math.floor(tonumber(count) or 0)
  spacing = tonumber(spacing) or 8
  stagger = tonumber(stagger) or 6
  width   = math.floor(tonumber(width) or 2)
  if width < 1 then width = 1 end
  if width > TUNE.GRID_MAX_WIDTH then width = TUNE.GRID_MAX_WIDTH end
  if count < 1 then return end
  if count > 60 then count = 60 end

  local anchor, replace
  local slot = math.floor(tonumber(from) or 0)
  if track.startPositions[slot] then
    -- Rebuild the grid from an existing slot, keeping everything before it.
    local sp = track.startPositions[slot]
    anchor = { x = sp.x, y = sp.y, z = sp.z, hx = sp.hx, hy = sp.hy }
    for i = #track.startPositions, slot, -1 do table.remove(track.startPositions, i) end
    replace = false
  else
    anchor = vehiclePlacement()
    if not anchor then
      guihooks.trigger('RaceManagerEditorMsg', { msg = 'Get in a vehicle first' })
      return
    end
    replace = false
  end

  branch.layOutGrid(anchor, count, spacing, stagger, width, replace)
  -- Remembered for the sliders.
  branch.gridTool.generated = true
  branch.gridTool.anchor    = anchor
  branch.gridTool.count     = count
  branch.gridTool.spacing   = spacing
  branch.gridTool.stagger   = stagger
  branch.gridTool.width     = width
  pushRouteState()
  guihooks.trigger('RaceManagerEditorMsg', {
    msg = 'Generated ' .. count .. ' start positions, ' .. width .. ' abreast ('
      .. spacing .. 'm between rows, ' .. stagger .. 'm across)',
  })
  log('I', 'raceManager', 'Generated ' .. count .. ' start positions, '
    .. width .. ' abreast')
end

-- Re-lay the generated grid (the sliders). Only the slots it built; a hand-built
-- grid is never respaced.
function M.respaceGrid(spacing, stagger, width)
  if not branch.gridTool.generated or not branch.gridTool.anchor then return end
  spacing = tonumber(spacing) or branch.gridTool.spacing
  stagger = tonumber(stagger) or branch.gridTool.stagger
  width   = math.floor(tonumber(width) or branch.gridTool.width)
  if spacing < 1 then spacing = 1 end
  if spacing > 60 then spacing = 60 end
  if stagger < 0 then stagger = 0 end
  if stagger > 30 then stagger = 30 end
  if width < 1 then width = 1 end
  if width > TUNE.GRID_MAX_WIDTH then width = TUNE.GRID_MAX_WIDTH end
  -- The generator owns the last `count` slots.
  local keep = #track.startPositions - branch.gridTool.count
  if keep < 0 then keep = 0 end
  -- Headings survive the move: on a head-on grid the way a car faces is the
  -- only thing saying which direction it races.
  -- So do picks: the slots are new tables after this.
  local picked = branch.gridTool.picked
  local held = {}
  for i = keep + 1, #track.startPositions do
    local sp = track.startPositions[i]
    held[i - keep] = sp and { hx = sp.hx, hy = sp.hy, picked = picked[sp] } or nil
  end
  for i = #track.startPositions, keep + 1, -1 do table.remove(track.startPositions, i) end
  branch.layOutGrid(branch.gridTool.anchor, branch.gridTool.count,
    spacing, stagger, width, false)
  for i = 1, branch.gridTool.count do
    local sp, was = track.startPositions[keep + i], held[i]
    if sp and was and was.hx and was.hy then
      -- Laid out square to the anchor: a slot turned off that axis has a
      -- different footprint, so it is floored again on its own.
      local skew = math.abs(was.hx * sp.hy - was.hy * sp.hx) > 1e-3
      sp.hx, sp.hy = was.hx, was.hy
      if skew then branch.floorSlot(sp) end
    end
    if sp and was and was.picked then picked[sp] = true end
  end
  -- Headings follow the slot, not the row, when the width re-flows them.
  branch.gridTool.spacing = spacing
  branch.gridTool.stagger = stagger
  branch.gridTool.width   = width
  pushRouteState()
end

-- Turn a range of grid slots around: a head-on grid from one generated block.
function M.flipStartPositions(from, to)
  from = math.floor(tonumber(from) or 1)
  to   = math.floor(tonumber(to) or #track.startPositions)
  if from < 1 then from = 1 end
  if to > #track.startPositions then to = #track.startPositions end
  local n = 0
  for i = from, to do
    local sp = track.startPositions[i]
    if sp then
      sp.hx, sp.hy = -(sp.hx or 0), -(sp.hy or 1)
      n = n + 1
    end
  end
  pushRouteState()
  guihooks.trigger('RaceManagerEditorMsg', { msg = 'Turned ' .. n .. ' start position(s) around' })
end

-- --- Moving several slots at once -------------------------------------------
-- Picked from the panel's ticks or shift+click in Place mode. Every edit Place
-- mode makes to a picked slot is made to all of them, as one rigid block.

-- The picked slots in grid order, as { i, sp }.
function branch.pickedSlots()
  local picked, out = branch.gridTool.picked, {}
  for i, sp in ipairs(track.startPositions) do
    if picked[sp] then out[#out + 1] = { i = i, sp = sp } end
  end
  return out
end

-- The same as slot numbers, for the panel.
function branch.pickedIndices()
  local out = {}
  for _, m in ipairs(branch.pickedSlots()) do out[#out + 1] = m.i end
  return out
end

-- What an edit to slot `i` moves: the picked group when `i` is in it, else `i`.
function branch.groupOf(i)
  local sp = track.startPositions[i]
  if not sp then return {} end
  if branch.gridTool.picked[sp] then return branch.pickedSlots() end
  return { { i = i, sp = sp } }
end

-- Each member's height over its ground, taken BEFORE a move.
function branch.groupLifts(members)
  local lifts = {}
  for _, m in ipairs(members) do lifts[m.sp] = branch.slotLift(m.sp) end
  return lifts
end

-- Place mode's handle stays on a picked slot: the one it was on, else the first.
function branch.syncSel()
  if not (nudge.on and edit.target == 'start') then return end
  local cur = nudge.sel and track.startPositions[nudge.sel]
  if cur and branch.gridTool.picked[cur] then return end
  local first = branch.pickedSlots()[1]
  nudge.sel = first and first.i or nil
  nudge.dragging = false
end

-- `on` true/false sets slot `i`, nil toggles it. `only` drops every other pick.
function branch.pick(i, on, only)
  local sp = track.startPositions[i]
  if not sp then return end
  local picked = branch.gridTool.picked
  if only then
    for k in pairs(picked) do picked[k] = nil end
  end
  if on == nil then on = not picked[sp] end
  picked[sp] = on or nil
end

-- Slide the group BY (dx, dy), each slot keeping its height over the ground
-- under it, so a block dragged over a crest neither buries nor floats.
function branch.dragGroup(i, dx, dy, lifts)
  for _, m in ipairs(branch.groupOf(i)) do
    local sp = m.sp
    local lift = lifts and lifts[sp] or branch.slotLift(sp)
    sp.x, sp.y = sp.x + dx, sp.y + dy
    branch.seatSlot(sp, lift)
  end
end

-- Turn the group about its centre, positions and headings together. One slot
-- turns in place; its footprint still moves, so it is reseated too.
function branch.turnGroup(i, radians)
  local members = branch.groupOf(i)
  if #members == 0 then return end
  local lifts = branch.groupLifts(members)
  local cx, cy = 0, 0
  for _, m in ipairs(members) do cx, cy = cx + m.sp.x, cy + m.sp.y end
  cx, cy = cx / #members, cy / #members
  local c, s = math.cos(radians), math.sin(radians)
  for _, m in ipairs(members) do
    local sp = m.sp
    local ox, oy = sp.x - cx, sp.y - cy
    sp.x, sp.y = cx + ox * c - oy * s, cy + ox * s + oy * c
    nudge.turn(sp, radians)
    branch.seatSlot(sp, lifts[sp])
  end
  if #members > 1 then branch.gridTool.generated = false end
end

-- Raise or lower the group, each slot against its own ground (stepSlot).
-- Returns whether any slot moved, and whether any landed on the ground.
function branch.liftGroup(i, up, step)
  local moved, landed = false, false
  for _, m in ipairs(branch.groupOf(i)) do
    local mv, ld = branch.stepSlot(m.sp, step, up)
    moved, landed = moved or mv, landed or ld
    -- Mid-drag, the drag would put the old height back on its next frame.
    if nudge.lifts then nudge.lifts[m.sp] = branch.slotLift(m.sp) end
  end
  return moved, landed
end

-- Delete the group, last first so the indices still name the right slots.
function branch.removeGroup(i)
  local members = branch.groupOf(i)
  for k = #members, 1, -1 do M.removeStartPosition(members[k].i) end
end

-- The panel's tick on slot `index`: `on` true/false, or nil to toggle.
function M.pickStartPosition(index, on)
  -- A panel press is a world click too (see nudgeTurn).
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  index = math.floor(tonumber(index) or 0)
  if on ~= nil then on = (on == true or on == 'true') end
  branch.pick(index, on)
  local sp = track.startPositions[index]
  -- A tick in Place mode hands the mouse that slot.
  if sp and branch.gridTool.picked[sp] and nudge.on and edit.target == 'start' then
    nudge.sel, nudge.dragging = index, false
  end
  branch.syncSel()
  pushRouteState()
end

-- Pick every slot, or none.
function M.pickAllStartPositions(on)
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  on = (on == true or on == 'true')
  local picked = branch.gridTool.picked
  for k in pairs(picked) do picked[k] = nil end
  if on then
    for _, sp in ipairs(track.startPositions) do picked[sp] = true end
  end
  branch.syncSel()
  pushRouteState()
end

-- Move the picked slots as one block so the first of them lands where the car
-- is, turned to face the way it faces. Each keeps its height over the ground.
function M.movePickedStartPositions()
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  local members = branch.pickedSlots()
  if #members == 0 then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Pick the slots to move first' })
    return
  end
  local place = vehiclePlacement()
  if not place then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Get in a vehicle first' })
    return
  end
  local lead = members[1].sp
  local turn = math.atan2(place.hy, place.hx) - math.atan2(lead.hy or 1, lead.hx or 0)
  local c, s = math.cos(turn), math.sin(turn)
  local lifts = branch.groupLifts(members)
  local lx, ly = lead.x, lead.y
  -- Every slot's ground is walked to from the car's, not probed from wherever
  -- the block used to be: that can be a hill away.
  local ground = groundAt(place.x, place.y, place.z) or (place.z - TUNE.GROUND_CLEAR)
  for _, m in ipairs(members) do
    local sp = m.sp
    local ox, oy = sp.x - lx, sp.y - ly
    sp.x, sp.y = place.x + ox * c - oy * s, place.y + ox * s + oy * c
    nudge.turn(sp, turn)
    local g = branch.groundToward(place.x, place.y, ground, sp.x, sp.y)
    sp.z = g + lifts[sp]
    branch.seatSlot(sp, lifts[sp])
  end
  branch.gridTool.generated = false
  pushRouteState()
  guihooks.trigger('RaceManagerEditorMsg', {
    msg = 'Moved ' .. #members .. ' start position(s) to your car' })
  log('I', 'raceManager', 'Moved ' .. #members .. ' picked start positions to the current vehicle')
end

-- No slot carries a direction: the slot points the car, and Flip splits a
-- head-on field.

function M.setCheckpointWidth(w)
  track.checkpointWidth = clampWidth(w)
  pushRouteState()
end

function M.setCheckpointHeight(h)
  track.checkpointHeight = clampHeight(h)
  pushRouteState()
end

function M.setCheckpointDepth(d)
  track.checkpointDepth = clampDepth(d)
  pushRouteState()
end

-- Per-gate size. Blank (or zero) width or height inherits the default.
function M.setCheckpointOverride(index, w, h, d)
  index = math.floor(tonumber(index) or 0)
  local wp = activeEditorRoute()[index]
  if not wp then
    log('W', 'raceManager', 'setCheckpointOverride: no checkpoint at index ' .. tostring(index))
    return
  end
  local function opt(v, clamp)
    v = tonumber(v)
    if not v or v <= 0 then return nil end
    return clamp(v)
  end
  wp.width  = opt(w, clampWidth)
  wp.height = opt(h, clampHeight)
  -- Depth zero is real (a gate that stops at the surface): only nil inherits.
  local dv = tonumber(d)
  wp.depth = dv and clampDepth(dv) or clampDepth(track.checkpointDepth)
  pushRouteState()
end

-- A pit stall's box: car-sized, so not setCheckpointOverride's ranges.
function M.setPitStallSize(index, w, l)
  local wp = track.pitRoute[math.floor(tonumber(index) or 0)]
  if not wp then
    log('W', 'raceManager', 'setPitStallSize: no pit stall at index ' .. tostring(index))
    return
  end
  w, l = tonumber(w), tonumber(l)
  wp.width  = (w and w > 0) and w or nil
  wp.length = (l and l > 0) and l or nil
  wp.width, wp.length = pit.dims(wp)
  pushRouteState()
end

-- Console: dump(raceManager.nudgeStatus()). Why Place mode will not turn on.
function M.nudgeStatus()
  local gaps = nudge.missing()
  return {
    on          = nudge.on,
    selected    = nudge.sel,
    usable      = #gaps == 0,
    missing     = gaps,
    imgui       = nudge.im ~= nil,
    rayCast     = type(cameraMouseRayCast) == 'function',
    mouseRay    = type(getCameraMouseRay) == 'function',
    canvas      = nudge.canvas() ~= nil,
    lockMouse   = type(lockMouse) == 'function',
    -- nil: no isCursorOn to ask, so leaving the mode leaves the cursor free.
    cursorProbe = nudge.cursorFree(),
    cursorWasFree = nudge.wasFree,
    editorOpen  = edit.open,
    isAdmin     = session.isAdmin,
  }
end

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

-- ---------------------------------------------------------------------------
-- Broadcast camera: put the view on a named driver
-- ---------------------------------------------------------------------------
-- The spectator board sends a BeamMP PLAYER id (vehicle ids are local), and only
-- this client can resolve it to a car. The ONE place that sets the camera MODE:
-- a broadcaster clicking a name is asking for a chase view of that car.
function M.spectateDriver(pid)
  pid = tonumber(pid)
  if pid == nil then return false end
  -- Our own row through ownVehicle(), which also works offline.
  local veh = nil
  if pid == localServerId() then veh = ownVehicle() end
  if not veh then veh = ghost.vehicleForPid(pid) end
  if not veh then
    -- Not loaded here yet: say so, rather than a dead row.
    pushNotice('spectate', 'No car on this client for that driver yet')
    guihooks.trigger('RaceManagerWatch', { pid = pid, ok = false })
    return false
  end
  -- Out of free cam first, or enterVehicle appears to do nothing.
  if commands and commands.isFreeCamera and commands.setGameCamera then
    local inFree = false
    pcall(function () inFree = commands.isFreeCamera() == true end)
    if inFree then pcall(commands.setGameCamera) end
  end
  local switched = false
  if be and be.enterVehicle then
    switched = pcall(function () be:enterVehicle(0, veh) end)
  end
  if switched and core_camera and core_camera.setByName then
    pcall(core_camera.setByName, 0, 'orbit')
  end
  -- Reported either way, so the board marks where the camera actually landed.
  guihooks.trigger('RaceManagerWatch', { pid = pid, ok = switched })
  log('I', 'raceManager', 'Broadcast camera -> pid ' .. tostring(pid)
    .. (switched and '' or ' FAILED (enterVehicle unavailable)'))
  return switched
end

function M.setFlag(f)
  f = tostring(f or '')
  if f ~= 'green' and f ~= 'yellow' and f ~= 'red' then return end
  if inMultiplayer() then TriggerServerEvent('RM_SetFlag', jsonEncode({ flag = f })) end
end

function M.setNudgeMode(on)
  nudge.set(on == true or on == 'true')
end

function M.editorToggleVisualize()
  edit.visualize = not edit.visualize
  pushRouteState()
end

-- Drawing only: a hidden gate still arms, scores and catches a skip. Anything
-- but false or 'false' is on, so a missing preference never hides a gate.
function M.setShowPoles(on)
  edit.poles = on ~= false and on ~= 'false'
end
function M.setShowPitGates(on)
  edit.pitGates = on ~= false and on ~= 'false'
end
function M.setShowJokerGates(on)
  edit.jokerGates = on ~= false and on ~= 'false'
end

-- ---------------------------------------------------------------------------
-- Track layouts (server-side, persistent, per-map)
-- ---------------------------------------------------------------------------
-- Named layouts live on the server, per map; a load is pushed to every client.
local function editorMsg(msg)
  guihooks.trigger('RaceManagerEditorMsg', { msg = msg })
end

-- `confirmDrop`: the admin accepted that this save empties a section the
-- stored layout has (otherwise the server holds it with RM_SaveHeld).
function M.saveLayout(name, confirmDrop)
  name = tostring(name or ''):gsub('^%s+', ''):gsub('%s+$', '')
  print('[raceManager] saveLayout("' .. name .. '") with ' .. #track.route .. ' checkpoint(s)')
  if name == '' then
    log('W', 'raceManager', 'saveLayout: no layout name given, nothing sent')
    editorMsg('Enter a layout name first')
    return
  end
  if #track.route == 0 then
    log('W', 'raceManager', 'saveLayout: no checkpoints placed, nothing sent')
    editorMsg('Place checkpoints before saving a layout')
    return
  end
  if not inMultiplayer() then
    log('W', 'raceManager', 'saveLayout: not connected to a BeamMP server, nothing sent')
    editorMsg('Layouts need a BeamMP server (use Save/Load for offline routes)')
    return
  end
  -- A sanitized copy: plain numeric fields only, the shape the server expects.
  local function bundle(src, what)
    local out = {}
    for i, wp in ipairs(src) do
      local x, y, z = tonumber(wp.x), tonumber(wp.y), tonumber(wp.z)
      if not (x and y and z) then
        log('E', 'raceManager', 'saveLayout: ' .. what .. ' checkpoint ' .. i
          .. ' has non-numeric coordinates, aborting')
        editorMsg('Save failed: ' .. what .. ' checkpoint ' .. i .. ' is invalid')
        return nil
      end
      out[i] = { x = x, y = y, z = z, hx = tonumber(wp.hx) or 0, hy = tonumber(wp.hy) or 1 }
      -- Carry per-checkpoint overrides through only when set.
      if tonumber(wp.width)  then out[i].width  = clampWidth(wp.width)   end
      if tonumber(wp.height) then out[i].height = clampHeight(wp.height) end
      if tonumber(wp.depth)  then out[i].depth  = clampDepth(wp.depth)   end
      if tonumber(wp.length) then out[i].length = tonumber(wp.length)    end  -- pit stalls
      if wp.oneWay == true   then out[i].oneWay = true end
      -- A marker's symbol travels too, validated (a bad kind draws nothing).
      if wp.kind ~= nil then out[i].kind = marker.validKind(wp.kind) or 'right' end
    end
    return out
  end
  local cps = bundle(track.route, 'route')
  if not cps then return end
  -- The joker route, grid and branch gates travel with the layout too.
  local jokerCps = nil
  if #track.jokerRoute > 0 then
    jokerCps = bundle(track.jokerRoute, 'joker')
    if not jokerCps then return end
  end
  local starts = nil
  if #track.startPositions > 0 then
    starts = bundle(track.startPositions, 'start position')
    if not starts then return end
  end
  -- Bundled by hand: a branch gate carries its slot.
  local alts = nil
  if #branch.list > 0 then
    alts = {}
    for i, g in ipairs(branch.list) do
      local x, y, z, slot = tonumber(g.x), tonumber(g.y), tonumber(g.z), tonumber(g.slot)
      if not (x and y and z and slot) then
        log('E', 'raceManager', 'saveLayout: branch gate ' .. i .. ' is invalid, aborting')
        editorMsg('Save failed: branch gate ' .. i .. ' is invalid')
        return
      end
      local out = {
        slot = math.floor(slot), x = x, y = y, z = z,
        hx = tonumber(g.hx) or 0, hy = tonumber(g.hy) or 1,
      }
      if tonumber(g.width)  then out.width  = clampWidth(g.width)   end
      if tonumber(g.height) then out.height = clampHeight(g.height) end
      if tonumber(g.depth)  then out.depth  = clampDepth(g.depth)   end
      if g.oneWay == true   then out.oneWay = true end
      alts[#alts + 1] = out
    end
    if #alts == 0 then alts = nil end
  end
  local secs, badSector = timing.bundleSectors()
  if badSector then
    editorMsg('Save failed: sector ' .. badSector .. ' starts and ends at the same gate')
    return
  end
  local payload = jsonEncode({
    name        = name,
    width       = clampWidth(track.checkpointWidth),
    height      = clampHeight(track.checkpointHeight),
    depth       = clampDepth(track.checkpointDepth),
    checkpoints = cps,
    joker       = jokerCps,
    startPositions = starts,
    branches       = alts,
    -- Inferred, never asked for (see branch.gridIsOff).
    gridOffLine    = branch.gridIsOff(),
    -- nil for CP 1, so a layout that never set it saves as it did.
    firstCheckpoint = branch.firstGate() > 1 and branch.firstGate() or nil,
    pitFirstCheckpoint = branch.pitFirstGate() > 1 and branch.pitFirstGate() or nil,
    -- nil with none defined, so a layout without them saves as it did.
    sectors        = secs,
    pits           = bundle(track.pitRoute, 'pit stall') or {},
    -- Empty tables, not nil, so a re-save never drops the lane's gates.
    pitEntry       = bundle(track.pitEntry, 'pit entry') or {},
    pitExit        = bundle(track.pitExit, 'pit exit') or {},
    markers        = bundle(marker.list, 'marker') or {},
    -- Empty, not nil, for the same reason as the pit gates.
    props          = props.bundle(),
    pointToPoint   = track.pointToPoint,
    drag           = track.pointToPoint and track.dragStrip,
    -- The map this track came with (a shared file's too), saved under its
    -- own name only; nil keeps the server's.
    outline        = M.trackMapHeld(name),
    paths          = M.trackMapHeldPaths(name),
    confirmDrop    = confirmDrop == true,
  })
  print('[raceManager] saveLayout: sending RM_SaveLayout (' .. #payload .. ' bytes) to server')
  TriggerServerEvent('RM_SaveLayout', payload)
end

function M.loadLayout(name, forEditing)
  name = tostring(name or '')
  if name == '' then return end
  if not inMultiplayer() then
    editorMsg('Layouts need a BeamMP server')
    return
  end
  -- Pressing Load is the admin saying yes: the buffer guard only stops someone
  -- ELSE's layout landing on unsaved work.
  edit.stamp   = nil
  edit.refused = nil
  -- `forEditing` asks for a PRIVATE load to this client only; the raced track
  -- does not move. nil when unset, so an older server sees the old payload.
  TriggerServerEvent('RM_LoadLayout', jsonEncode({
    name       = name,
    forEditing = forEditing and true or nil,
  }))
end

-- Admin: open or close a saved layout for practice. Allowed mid-session: it
-- changes nothing about the running race.
function M.setLayoutPractice(name, on)
  name = tostring(name or '')
  if name == '' then return end
  if not inMultiplayer() then
    editorMsg('Layouts need a BeamMP server')
    return
  end
  TriggerServerEvent('RM_SetLayoutPractice', jsonEncode({
    name = name, practice = on == true,
  }))
end

-- --- Free practice ---------------------------------------------------------

-- Pull up an approved track to practice on (anyone). The server decides what a
-- practice load may do; this end cannot approve its own layout. `drive`: picked
-- in the list, the track only, for auto practice to time. Never over a run the
-- driver started: clearing the track does not end one.
function M.practiceLayout(name, drive)
  name = tostring(name or '')
  if name == '' then return end
  if not inMultiplayer() then
    editorMsg('Practice needs a BeamMP server')
    return
  end
  drive = drive == true
  if drive and practice.on and not practice.auto then return end
  -- Its own pick unless it is the server's track (onApplyLayout, track.own).
  track.ownPending = (name:lower() ~= tostring(session.publicTrack or ''):lower()) and name or nil
  -- `ghost` only when true, so an older server ignores it.
  TriggerServerEvent('RM_LoadLayout', jsonEncode({
    name = name, forPractice = true, auto = drive or nil,
    ghost = (not drive and practice.ghost) or nil,
  }))
end

-- Clear the laps run so far: the count, the deltas and the best start again.
-- The lap under way keeps its clock and becomes lap 1. A drag strip numbers its
-- own passes (drag.lua), so it has none.
function M.resetPracticeLaps()
  if not practice.on or practice.drag then return end
  practice.lapsDone = 0
  -- A new run to the panel, which empties its list and best.
  practice.run      = practice.run + 1
  timing.prevLap    = nil
  timing.bestSector = {}
  pushRouteState()
end

-- Practice lap target; 0 is unlimited (the default).
function M.setPracticeLaps(n)
  practice.lapTarget = math.max(0, math.floor(tonumber(n) or 0))
  pushRouteState()
end

-- Ghosted or solid while practising. One ghost in a pair passes through, so both
-- must pick solid to touch.
function M.setPracticeGhost(on)
  on = on ~= false
  if practice.ghost == on then return end
  practice.ghost = on
  -- Kept for the next Start Practice: auto practice is always solid.
  if practice.on and not practice.auto then
    ghost.practiceSync()
    if inMultiplayer() then
      TriggerServerEvent('RM_PracticeGhost', jsonEncode({ on = on }))
    end
  end
  pushRouteState()
end

-- Every way practice stops. The gates stay drawn: the track is still loaded.
function practice.stop(why)
  if not practice.on then
    -- A completed run's laps close on every way out.
    if practice.complete then
      practice.complete = false
      practice.lapsDone = 0
      pushRouteState()
    end
    return
  end
  local done = practice.lapsDone
  local wasAuto = practice.auto
  practice.on = false
  practice.auto, practice.outLap = false, false
  practice.complete = why == 'complete'
  if not practice.complete then practice.lapsDone = 0 end
  drag.soloStop()
  timingReset()
  ghost.practiceSync()
  -- The server keeps no record of an auto run, so there is nothing to end.
  if why ~= 'idle' and not wasAuto and inMultiplayer() then
    TriggerServerEvent('RM_PracticeEnd', '')
  end
  if why == 'complete' then
    local unit = practice.drag and 'pass' or 'lap'
    pushNotice('session', 'PRACTICE COMPLETE: ' .. done .. ' '
      .. unit .. (done == 1 and '' or (practice.drag and 'es' or 's')))
  elseif wasAuto then
    -- Quiet unless the driver asked: it ends with every session and track.
    -- The next frame arms the line again (practice.autoCheck).
    if why == 'driver' then
      pushNotice('session', 'Practice ended: timing starts again when you cross the line')
    end
  elseif why == 'session' or why == 'derby' or why == 'drag' then
    pushNotice('session', 'Practice ended: a '
      .. (why == 'drag' and 'drag pass' or why) .. ' is starting')
  elseif why ~= 'idle' then
    pushNotice('session', 'Practice ended')
  end
  pushRouteState()
end

-- Stop practising, or close a finished run's laps.
function M.endPractice()
  practice.stop('driver')
end

-- A solo drag pass is done (drag.lua): counted as a lap is, never reported.
function practice.passDone(r)
  if not (practice.on and practice.drag) then return end
  practice.lapsDone = practice.lapsDone + 1
  log('I', 'raceManager', string.format('Practice pass %d: RT %s, ET %s',
    practice.lapsDone, tostring(r and r.rt), tostring(r and r.et)))
  -- Auto practice has no target: it runs until a session or a pass.
  if not practice.auto and practice.lapTarget > 0 and practice.lapsDone >= practice.lapTarget then
    practice.stop('complete')
    return
  end
  pushRouteState()
end

-- Drag practice: back to the line for the next pass.
function M.practiceNextPass()
  -- Never under auto practice: it places nothing, the car drives back.
  if practice.on and practice.drag and not practice.auto then drag.soloStage() end
end

-- Admin: auto practice on or off for the whole server (server practice.lua).
function M.setAutoPractice(on)
  if not inMultiplayer() then return end
  TriggerServerEvent('RM_SetAutoPractice', jsonEncode({ on = on == true }))
end

-- AUTO PRACTICE, every frame: on whatever circuit this client holds (the
-- public track, a practice track kept after End Practice, saved or not) while
-- the server allows it. Never over a run the driver started or one the lap
-- target finished, nor with the editor open. A sprint has no line to lap.
function practice.autoCheck()
  -- A DRAG STRIP is timed pass by pass from whichever lane the car pulls up
  -- to (drag.autoWatch), while no pass is on the strip and the car is not
  -- held on the drag grid.
  local strip = track.dragStrip == true and #track.startPositions > 0 and drag.autoFree()
  local fits = practice.allowed and not edit.open and session.phase == 'waiting'
    and #track.route > 0 and (not track.pointToPoint or strip)
  if practice.on then
    if practice.auto and (not fits or practice.drag ~= strip) then practice.stop('auto') end
    return
  end
  if not fits or practice.complete then return end
  practice.on, practice.auto, practice.outLap = true, true, not strip
  practice.run      = practice.run + 1
  practice.layout   = track.name or 'this track'
  practice.lapsDone = 0
  practice.drag     = strip
  session.localLap  = 1
  session.lapStart  = localTime
  -- The line, not CP 1: the car can be anywhere, and the drive there is no lap.
  session.armedWp   = #track.route
  timingReset()
  if strip then drag.autoWatch() end
  log('I', 'raceManager', 'Auto practice on "' .. practice.layout .. '": '
    .. (strip and 'a pass from any lane' or 'timed from the line'))
  pushRouteState()
end

-- THE SERVER LOADED A TRACK while this client is on its own pick: the server
-- kept the pick (race.toPublic) and the driver is asked, Load it or Keep mine.
-- track.declined is the server's track when the pick was made, or the one kept.
function practice.serverTrack(name)
  session.publicTrack = name
  local offer = nil
  if track.own then
    if name:lower() == tostring(track.name or ''):lower() then
      track.own = false   -- the server is on this layout now
    elseif name ~= '' and name ~= track.declined then
      offer = name
    end
  end
  if offer ~= track.offer then
    track.offer = offer
    pushRouteState()
  end
end

-- The driver's answer. Load ends a run they started, then takes the server's.
function M.serverTrackChoice(load)
  local name = track.offer
  if not name then return end
  track.declined, track.offer = name, nil
  if load == true then
    if practice.on and not practice.auto then practice.stop('driver') end
    M.practiceLayout(name, true)
  end
  pushRouteState()
end

-- The server has put this client on a practice track.
local function onPractice(rawData)
  -- rawData: every DISPATCH handler decodes the wire string itself (a table
  -- argument failed the type check and practice never switched on).
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  -- Targeted auto messages (server practice.lua M.targeted) are off; the
  -- state push decides (practice.autoCheck).
  if data.auto == true then return end
  -- A new run, or the end of one: the last solo pass is not carried over.
  drag.soloStop()
  practice.on     = data.on == true
  practice.auto, practice.outLap = false, false
  practice.run    = practice.run + 1
  practice.layout = data.layout
  practice.lapsDone = 0
  practice.complete = false
  -- RM_ApplyLayout landed first, so the track here is the one to practise.
  -- A strip needs a lane and a finish line; without them it runs as laps.
  practice.drag = practice.on and track.dragStrip == true
    and #track.startPositions > 0 and #track.route > 0
  session.localLap  = 1
  session.lapStart  = localTime
  session.armedWp   = 1
  timingReset()
  ghost.practiceSync()
  if practice.on and practice.drag then
    -- On the ladder's lane 1, on the ladder's rules; the tree drops itself.
    drag.soloStage()
    pushNotice('session', 'DRAG PRACTICE: ' .. tostring(data.layout or 'strip')
      .. ' -- your passes are timed for you only')
  elseif practice.on then
    -- Stand the car on start position 1 first, so lap one is a lap and not the
    -- drive out to the circuit. Through the field queue, ghosted, NOT held.
    -- A layout with no start positions leaves the driver where they are.
    if #track.startPositions > 0 then
      queueFieldPlacement({
        slot  = 1,
        slots = track.startPositions,
        hold  = false,
        holdSource = 'practice',
        order = 1, count = 1,     -- one car, no field to stagger behind
      })
    end
    pushNotice('session', 'PRACTICE: ' .. tostring(data.layout or 'track')
      .. (track.pointToPoint and ' -- your laps are timed for you only'
        or ' -- your best lap goes on its practice board'))
  end
  pushRouteState()
end

function M.deleteLayout(name)
  name = tostring(name or '')
  if name == '' then return end
  if not inMultiplayer() then
    editorMsg('Layouts need a BeamMP server')
    return
  end
  TriggerServerEvent('RM_DeleteLayout', jsonEncode({ name = name }))
end

-- Console helper: creates a one-gate circuit (a bare start/finish line).
-- raceManager.setFinishLine(x, y, z [, headingX, headingY])
function M.setFinishLine(x, y, z, hx, hy)
  local len = math.sqrt((hx or 0) ^ 2 + (hy or 0) ^ 2)
  if len > 1e-4 then hx, hy = hx / len, hy / len else hx, hy = 0, 1 end
  track.route = { { x = x, y = y, z = z, hx = hx, hy = hy } }
  session.armedWp = 1
  pushRouteState()
end

-- ---------------------------------------------------------------------------
-- The editor is closed while a session is running
-- ---------------------------------------------------------------------------
-- ENFORCED: every action below mutates the route buffer, and the panel's own
-- guards once missed qualifying everywhere. One wrapper pass, so a new editor
-- action is covered by adding its name. Previews and the visualise toggle are
-- deliberately absent; so are save, load and delete, which the SERVER refuses
-- mid-session on its own (slightly different) terms.
for _, name in ipairs({
  'editorAdd', 'editorUndo', 'editorClear', 'setFinishLine',
  'moveCheckpoint', 'removeCheckpoint', 'insertCheckpoint', 'reorderCheckpoint',
  'setCheckpointWidth', 'setCheckpointHeight', 'setCheckpointDepth',
  'setCheckpointOverride', 'setPitStallSize', 'setPointToPoint',
  'moveStartPosition', 'removeStartPosition',
  'generateStartPositions', 'respaceGrid', 'flipStartPositions',
  'setBranchSlot', 'setBranchGateSlot', 'removeBranchGate', 'setFirstCheckpoint',
  'setPitFirstCheckpoint',
  'addSector', 'setSector', 'removeSector',
  'nudgeTurn', 'nudgeLift', 'nudgeLiftHold', 'nudgeDelete',
}) do
  local inner = M[name]
  -- A missing name is a typo here: say so at load rather than wrap nil.
  if type(inner) ~= 'function' then
    log('E', 'raceManager', 'editor guard: no such action "' .. name .. '"')
  else
    M[name] = function (...)
      if not edit.canConfigure() then
        editorMsg('Not while a session is running: end it first.')
        return
      end
      return inner(...)
    end
  end
end

-- ---------------------------------------------------------------------------
-- Server -> client
-- ---------------------------------------------------------------------------
-- SCOPED in a do-block: a block's locals are released at `end` (the 200-local
-- limit counts active locals) while the closures inside keep them. Nothing above
-- names these handlers: they are reached through DISPATCH and M.
do
local function onServerUpdate(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  if not fromCurrentServer(data) then return end

  -- League regulations arrive with every state broadcast (Modules 1 & 2).
  if type(data.maxResets) == 'number' then session.maxResets = math.floor(data.maxResets) end
  if data.resetMode == 'checkpoint' or data.resetMode == 'inplace' then
    session.resetMode = data.resetMode
  end
  -- An older server sends none: BeamNG's reset, which refuels.
  session.resetRefuel = data.resetRefuel ~= false
  if type(data.youSpectating) == 'boolean' then selfSpectating = data.youSpectating end
  session.jokerEnabled = data.jokerEnabled == true
  if data.jokerExtra == 'time' or data.jokerExtra == 'dsq' then session.jokerExtra = data.jokerExtra end
  if type(data.jokerExtraSeconds) == 'number' then session.jokerExtraSeconds = data.jokerExtraSeconds end
  session.jokerLap1 = data.jokerLap1 == true
  session.freeStart = data.freeStart == true
  -- The reset penalty: on or not, and how a stop serves its seconds. An older
  -- server sends none: no rule.
  do
    local r = data.resetRule
    session.resetRule.enabled = type(r) == 'table' and r.enabled == true
    local m = type(r) == 'table' and r.mode
    session.resetRule.mode = (m == 'optional' or m == 'required') and m or 'off'
  end
  -- The pace lap is the racing phase under yellow, so its notice is pushed on
  -- its own edge, after the YELLOW FLAG one, to be the one left on screen.
  local wasPacing = session.pacing
  local wasReady  = session.greenReady
  session.paceLap = data.paceLap == true
  session.pacing  = data.pacing == true
  -- For the lights: a pace-lap start is a race's alone.
  if data.sessionKind then session.sessionKind = data.sessionKind end
  -- For the radar: positions and laps of the cars around this one.
  if type(data.drivers) == 'table' then session.drivers = data.drivers end
  -- For the track map: team colors, and a map recorded for this track.
  M.trackMapState(data)
  -- GET READY: the leader is on the run to the line and the green is coming.
  session.greenReady = data.greenReady == true
  -- The caution has its own notices too (see below).
  local wasCaution = session.caution
  local wasPending = session.cautionPending
  local wasRestart = session.restartPending
  session.caution = data.caution == true
  session.cautionPending = data.cautionPending == true
  session.restartPending = data.restartPending == true
  session.flagsHeld = data.flagsHeld == true
  -- Our caution place has locked: cautionDown is set at the lock (0 on the lead
  -- lap). Read before the notices below, which tell a car still racing back.
  local wasLocked = session.cautionLocked
  local wasInPack = session.inPack
  session.cautionLocked = false
  session.inPack = false
  do
    -- The pace lap's too: Leader only holds its leader by the same flag.
    local me = (session.caution or session.pacing) and localServerId()
    if me and type(data.drivers) == 'table' then
      for _, d in ipairs(data.drivers) do
        if tonumber(d.id) == me then
          session.cautionLocked = d.cautionDown ~= nil
          session.inPack = d.inPack == true
          break
        end
      end
    end
  end
  -- Checkpoint skips: the rules (detection reads them every frame). A server
  -- that sends none has no such rule: off.
  do
    local cs, r = session.cpSkip, data.cpSkip
    if type(r) == 'table' then
      cs.enabled  = r.enabled == true
      cs.warnings = math.max(0, math.floor(tonumber(r.warnings) or cs.warnings))
      if r.type == 'time' or r.type == 'lift' or r.type == 'liftAndTime' then cs.type = r.type end
      cs.penaltySec = math.max(0.5, tonumber(r.penaltySec) or cs.penaltySec)
      cs.liftSec    = math.max(0.5, tonumber(r.liftSec) or cs.liftSec)
      cs.liftWindow = tonumber(r.liftWindow) or cs.liftWindow
      cs.maxGates   = math.min(math.max(math.floor(tonumber(r.maxGates) or cs.maxGates), 1), 5)
      -- pitMode, not pitServe: the server has already fallen back to optional
      -- when the layout has no stalls. Missing is an older server: off.
      cs.pitMode = (r.pitMode == 'optional' or r.pitMode == 'required') and r.pitMode or 'off'
      cs.pitLaps = math.max(1, math.floor(tonumber(r.pitLaps) or cs.pitLaps))
      cs.liftUnserved = r.liftUnserved == 'black' and 'black' or 'time'
    else
      cs.enabled = false
    end
  end
  -- Black flags: the rule, for the panel and the notices.
  if type(data.bf) == 'table' then
    session.bf.seconds = math.max(0, math.floor(tonumber(data.bf.seconds) or session.bf.seconds))
    session.bf.laps    = math.max(1, math.floor(tonumber(data.bf.laps) or session.bf.laps))
    session.bf.stalls  = math.max(0, math.floor(tonumber(data.bf.stalls) or 0))
  end
  if type(data.cautionLaps) == 'number' then session.cautionLaps = data.cautionLaps end
  -- The caution speed. An older server sends none: the old 50 MPH, no warning.
  -- Nor a limiter, nor a pit lane speed.
  do
    local cs, r = session.cautionSpeed, data.cautionSpeed
    if type(r) == 'table' and tonumber(r.v) then
      cs.v    = tonumber(r.v)
      cs.unit = r.unit == 'kmh' and 'kmh' or 'mph'
      cs.warn = r.warn == true
      cs.limiter = r.limiter == true
      cs.leader = r.leader == true
      cs.only = cs.leader and r.only == true
    else
      cs.v, cs.unit, cs.warn, cs.limiter, cs.leader, cs.only = 50, 'mph', false, false, false, false
    end
    local ps, p = session.pitSpeed, data.pitSpeed
    if type(p) == 'table' and tonumber(p.v) then
      ps.v       = tonumber(p.v)
      ps.unit    = p.unit == 'kmh' and 'kmh' or 'mph'
      ps.limiter = p.limiter == true
      ps.radius  = math.max(tonumber(p.radius) or 15, 1)
    else
      ps.limiter = false
    end
    session.slow.refresh()
  end
  -- The heat program: only what the lap target needs.
  session.heatCount   = tonumber(data.heatCount) or 0
  session.heatCurrent = tonumber(data.heatCurrent) or 0
  session.heatLaps    = tonumber(data.heatLaps) or 0
  session.extraLaps   = tonumber(data.extraLaps) or 0
  -- The flag, and a notice the moment it CHANGES.
  local wasFlag = session.raceFlag
  -- STILL RUNNING AFTER THIS UPDATE. session.phase is only brought up to date
  -- further down, so a race that ends under caution (caution off and phase
  -- 'finished' on the same update) read as a caution lifted mid-race and
  -- flashed RESTART - GREEN FLAG over the results.
  local runningOn = sessionRunning() and (data.phase == 'racing' or data.phase == 'qualifying')
  if data.flag == 'green' or data.flag == 'yellow' or data.flag == 'red' then
    session.raceFlag = data.flag
  end
  if session.raceFlag ~= wasFlag and runningOn then
    -- The flag is the headline; the instruction is the second line.
    if session.raceFlag == 'red' then
      pushNotice('flag', 'RED FLAG',
        { sub = 'Stop where you are and wait', color = 'red' })
    elseif session.raceFlag == 'yellow' then
      -- Three yellows, three instructions. A caution frozen at the call is
      -- official in the same update, so it must not be told to race back.
      pushNotice('flag', 'YELLOW FLAG', {
        sub = session.slow.racingBack() and 'Caution: race back to the line'
          or session.caution and 'Caution: positions frozen, hold your place'
          or 'Hazard on track, take care',
        color = 'yellow' })
    else
      pushNotice('flag', 'GREEN FLAG', { sub = 'Racing', color = 'green' })
    end
  end
  -- ...and the pace lap's, over the yellow: the caution speed, this driver's
  -- units first.
  -- Leader only: the leader is told it is held, the field that it is free.
  if session.pacing and not wasPacing then
    local sub = 'Hold position - ' .. session.slow.text
    if session.slow.paceLeaderOnly() then
      sub = session.inPack and session.slow.leadSub or session.slow.freeSub
    end
    pushNotice('flag', 'PACE LAP', { sub = sub, color = 'yellow' })
  elseif session.pacing and session.inPack ~= wasInPack and session.slow.paceLeaderOnly()
      and session.raceFlag ~= 'red' and session.myStatus == 'racing' then
    -- The pace leader changed (it pitted or left): we lead now, or no longer.
    pushNotice('flag', session.inPack and 'YOU LEAD THE FIELD' or 'FREE TO CLOSE UP',
      { sub = session.inPack and session.slow.leadSub or session.slow.freeSub, color = 'yellow' })
  end
  -- A STATEMENT, NOT A FLASH. Drivers took a flash here for the green and
  -- jumped the start: nothing may flash before the green flag does.
  if session.greenReady and not wasReady then
    pushNotice('flag', 'GET READY: hold position until the green flag falls',
      { still = true, color = 'yellow' })
  end
  -- Three edges, three instructions, in the order a driver meets them.
  -- Called under a red, the red still stands: the caution comes when it lifts.
  local underRed = session.raceFlag == 'red'
  if session.cautionPending and not wasPending then
    pushNotice('flag', underRed and 'CAUTION CALLED UNDER THE RED' or 'CAUTION - RACE BACK TO THE LINE',
      { sub = underRed and 'Stay stopped. Race back to the line when the red is lifted'
          or 'Positions lock as you complete this lap', color = 'yellow' })
  end
  -- Our own crossing locked our place after the leader's: from here we are
  -- held to the speed. First, so a restart called on the same push is the
  -- notice left on screen.
  -- Behind the safety car, locked and not caught up: the lock frees us to
  -- close up instead.
  local only = session.cautionSpeed.only
  local holdSub = session.slow.catchingUp() and (only and session.slow.freeSub or session.slow.catchSub)
    or (only and session.inPack and session.slow.leadSub) or session.slow.holdSub
  if session.caution and wasCaution and session.cautionLocked and not wasLocked
      and not underRed and session.myStatus == 'racing' then
    pushNotice('flag', 'PLACE LOCKED', { sub = holdSub, color = 'yellow' })
  elseif session.caution and wasLocked and session.cautionLocked and session.inPack ~= wasInPack
      and session.cautionSpeed.leader and session.cautionSpeed.warn
      and not underRed and session.myStatus == 'racing' then
    -- Into the pack, held from here; out of it (fallen back), free to close up.
    -- Leader only: we became the front car (the leader pitted), or stopped
    -- being it.
    if only then
      pushNotice('flag', session.inPack and 'YOU LEAD THE FIELD' or 'FREE TO CLOSE UP',
        { sub = session.inPack and session.slow.leadSub or session.slow.freeSub, color = 'yellow' })
    else
      pushNotice('flag', session.inPack and 'CAUGHT UP' or 'CATCH UP',
        { sub = session.inPack and session.slow.holdSub or session.slow.catchSub, color = 'yellow' })
    end
  end
  if session.caution and not wasCaution then
    -- Official on the leader's crossing: a car behind it is still racing back.
    pushNotice('flag', underRed and 'CAUTION CALLED UNDER THE RED' or 'CAUTION',
      { sub = underRed and 'Stay stopped. Positions are frozen where you stand'
          or session.slow.racingBack() and 'The leader has taken the line. Race back: your place locks as you complete this lap'
          or holdSub, color = 'yellow' })
  elseif session.restartPending and not wasRestart then
    -- The green is coming, at the line.
    pushNotice('flag', 'RESTART THIS LAP',
      { sub = 'Hold position - GET READY comes before the green', color = 'yellow' })
  elseif wasRestart and not session.restartPending and session.caution then
    pushNotice('flag', 'RESTART WAVED OFF',
      { sub = 'Stay under caution, hold your position', color = 'yellow' })
  elseif wasCaution and not session.caution and runningOn then
    -- The restart gets its own word: the one green a driver must be READY for.
    pushNotice('flag', 'RESTART - GREEN FLAG',
      { sub = 'Racing resumes', color = 'green' })
  end
  -- youAreAdmin is only on a targeted reply, so this is a join or a panel open.
  if type(data.youAreAdmin) == 'boolean' then M.splashOffer() end
  -- Admin status, only on a targeted reply (RM_RequestState). The server is the
  -- authority: a mismatch corrects the local flag.
  if type(data.youAreAdmin) == 'boolean' and data.youAreAdmin ~= session.isAdmin then
    session.isAdmin = data.youAreAdmin
    session.role = session.isAdmin and (data.youRole or 'admin') or nil
    guihooks.trigger('RaceManagerAuth', {
      success = session.isAdmin, role = session.role, restored = true,
    })
    pushRouteState()
  -- The tier can change while the flag does not (logged back in as moderator).
  elseif session.isAdmin and type(data.youRole) == 'string'
      and data.youRole ~= session.role then
    session.role = data.youRole
    guihooks.trigger('RaceManagerAuth', {
      success = true, role = session.role, restored = true,
    })
    pushRouteState()
  end
  -- Final lap, from the broadcast so a reconnecting client is told too; notice
  -- on the edge only.
  local wasFinalLap = finalLap
  finalLap = data.finalLap == true
  if finalLap and not wasFinalLap then
    -- Qualifying: the clock expired. A race: a timed race whose leader never
    -- came back (a race won normally runs the finish countdown instead).
    pushNotice('session', session.phase == 'qualifying'
      and 'TIME EXPIRED: FINAL LAP. Your session ends as you cross the line.'
      or  'CHECKERED FLAG: your race ends as you cross the line.')
  end

  -- Timed race, both edges, from the broadcast for the same reason.
  local wasExpired, wasLastLap = session.raceExpired, session.lastLapNum
  session.raceExpired = data.raceExpired == true
  session.lastLapNum  = (type(data.lastLapNum) == 'number') and data.lastLapNum or nil
  if type(data.raceMode) == 'string' then session.raceMode = data.raceMode end
  if session.raceExpired and not wasExpired and not session.lastLapNum then
    pushNotice('session', 'TIME UP: the FINAL LAP starts when the leader takes the line.')
  end
  if session.lastLapNum and not wasLastLap then
    pushNotice('session', 'FINAL LAP: finish lap ' .. session.join.boardLap(session.lastLapNum)
      .. ' to take the flag.')
  end
  -- Race entry + qualifying rules. The type is the PUBLIC track's: a practice
  -- track came from a targeted load and keeps its own, run or not (track.own).
  if (not practice.on or practice.auto) and not track.own then
    if type(data.pointToPoint) == 'boolean' then track.pointToPoint = data.pointToPoint end
    if type(data.dragStrip) == 'boolean' then track.dragStrip = data.dragStrip end
  end
  ghostQuali = data.ghostQuali == true
  ghost.rules.qualiInvisible = data.ghostQualiInvisible == true
  M.draftSync(data.drafting)
  qualiOutLap = data.qualiOutLap == true
  if type(data.qualiLapLimit)  == 'number' then qualiLapLimit  = data.qualiLapLimit  end
  if type(data.qualiTimeLimit) == 'number' then qualiTimeLimit = data.qualiTimeLimit end
  -- Ghost rules are the server's, so the whole league runs the same numbers.
  -- The clock is re-anchored every push: ghost end times are on it.
  if type(data.raceTime) == 'number' then ghost.serverTime = data.raceTime end
  if type(data.ghostOnReset) == 'boolean' then ghost.rules.onReset = data.ghostOnReset end
  if type(data.ghostMinSec)  == 'number'  then ghost.rules.minSec  = data.ghostMinSec  end
  if type(data.ghostMaxSec)  == 'number'  then ghost.rules.maxSec  = data.ghostMaxSec  end
  -- The authoritative ghost roster, so a client that joined mid-ghost sees it.
  if type(data.ghosts) == 'table' then ghost.applyRoster(data.ghosts) end
  -- Finished ghosts, applied even when EMPTY: empty is the un-ghost.
  if type(data.ghostFinished) == 'table' then
    ghost.applyFinishedRoster(data.ghostFinished)
  end
  -- Drivers practising ghosted. Empty during a session: practice is between them.
  if type(data.ghostPractice) == 'table' then
    ghost.practiceSync(data.ghostPractice)
  end
  -- Our own row: bystander, blue flag, heat, status.
  local myId = localServerId()
  local wasLapped  = session.beingLapped
  local wasLapping = session.lappingAhead
  local wasPassed  = session.ucPassed
  local wasOwed    = session.lapsOwed
  local wasPitRejoin = session.pitRejoin
  session.beingLapped, session.lappingAhead = false, false
  session.ucPassed = nil
  session.lapsOwed, session.tailBehind, session.myPos = nil, nil, nil
  session.pitRejoin = false
  session.myHeat = nil
  -- Our status and slot, for the Ready button ('called': the grid waits on us).
  local wasStatus = session.myStatus
  session.myStatus, session.myGridPos = nil, nil
  -- No car, no grid: the Join banner (the grid formed without us and we have a
  -- car now), and the Race Entry row's "no car spawned".
  local wasJoinable = session.myJoinable == true
  session.myJoinable, session.myNoCar = false, false
  -- Checkpoint-skip tallies off our row; nil is 0 (the server leaves zeros out).
  local rowWarn, rowPen, rowLift, rowWindow, rowCut = 0, 0, 0, nil, 0
  local cpr = session.cpRow
  local wasMissed = cpr.missed
  cpr.serveBy, cpr.missed = nil, false
  cpr.resetOwed, cpr.resetBy = 0, nil
  session.resetTail = false
  local wasBlack = session.black
  session.black = nil
  session.jokerDue = 1
  -- Put in mid-session (session.join.sync), off our row.
  local rowJoin, rowLap, rowResets, rowJoker = false, nil, nil, nil
  if myId and type(data.drivers) == 'table' then
    for _, d in ipairs(data.drivers) do
      if tonumber(d.id) == myId then
        session.myStatus  = d.status
        session.myGridPos = tonumber(d.gridPos)
        session.myJoinable = d.joinable == true
        session.myNoCar    = d.noCar == true and d.adminEntry ~= true
        rowWarn   = tonumber(d.checkpointWarningsUsed) or 0
        rowPen    = tonumber(d.penaltySeconds) or 0
        rowLift   = tonumber(d.liftOwed) or 0
        rowWindow = tonumber(d.liftWindowLeft)
        rowCut    = tonumber(d.cutPen) or 0
        cpr.serveBy = session.join.dueLap(d.pitServeBy)
        cpr.missed  = d.pitMissed == true
        -- The reset penalty, off the same row.
        cpr.resetOwed = tonumber(d.resetOwed) or 0
        cpr.resetBy   = session.join.dueLap(d.resetServeBy)
        session.resetTail = d.resetTail == true
        isBystander = d.bystander == true
        -- The blue flag rides on the row: a fact about one driver.
        session.beingLapped  = d.blue == true
        session.lappingAhead = d.lapping == true
        session.ucPassed     = type(d.ucPassed) == 'string' and d.ucPassed or nil
        session.lapsOwed     = tonumber(d.lapsOwed)
        session.tailBehind   = type(d.tailBehind) == 'string' and d.tailBehind or nil
        session.pitRejoin    = d.pitRejoin == true
        session.myPos        = tonumber(d.position)
        session.myHeat       = tonumber(d.heat)
        -- Joker runs owed: 2 once a jump start is ruled that way.
        session.jokerDue     = math.max(1, math.floor(tonumber(d.jokerDue) or 1))
        rowJoin, rowLap = d.joinOut == true, tonumber(d.currentLap)
        rowResets, rowJoker = tonumber(d.resets), tonumber(d.jokerTaken)
        -- A black flag: its seconds may be 0, which is still a flag.
        if d.blackFlag ~= nil then
          session.black = { sec = tonumber(d.blackFlag) or 0, by = session.join.dueLap(d.blackBy),
            why = type(d.blackWhy) == 'string' and d.blackWhy or nil }
        end
        break
      end
    end
  end
  -- A run owed added after one was taken: the joker is open again.
  if session.jokerRuns > 0 then session.jokerTaken = session.jokerRuns >= session.jokerDue end
  session.join.sync(rowJoin, rowLap, rowResets, rowJoker)
  -- A warning, a penalty or a lift turned into time: told as the row changes.
  session.cpRow.apply(rowWarn, rowPen, rowLift, rowWindow, rowCut)
  -- Assigned pit stalls: ours, who has each, and the wrong-stall seconds.
  pit.syncStalls(data, myId)
  -- Tire wear: on or off, how fast, how much grip a worn tire keeps.
  pit.wear.sync(data.tireWear)
  if cpr.missed and not wasMissed and sessionRunning() then
    pushNotice('penalty', 'PENALTY NOT SERVED IN THE PITS: disqualified at the flag')
  end
  -- A black flag: told as it is raised, and again when one is added to it.
  -- Gone without our stop reporting it served, it was withdrawn.
  if session.black and sessionRunning() and (not wasBlack or session.black.sec > wasBlack.sec) then
    local b = session.black
    pushNotice('flag', 'BLACK FLAG', { color = 'black',
      sub = string.format('Stop in a pit stall: %ds, by lap %d%s', b.sec, b.by or 0,
        b.why and (' (' .. b.why .. ')') or '') })
  elseif wasBlack and not session.black then
    local justServed = pit.blackSentAt and localTime - pit.blackSentAt < TUNE.BLACK_ACK_WAIT
    if not justServed and sessionRunning() and not session.spectatorLock then
      pushNotice('penalty', 'Black flag withdrawn')
    end
    pit.blackSentAt = nil
  end
  -- Told on the edge: the header shows it, but a driver about to be caught is
  -- watching the road. ONCE PER BLUE_NOTICE_EVERY: told on every edge, a
  -- backmarker dicing with a faster car got a flash, a HUD line and a light
  -- each time the order swapped. The standing flag still shows while it is out.
  if session.beingLapped and not wasLapped and sessionRunning()
     and localTime - flags.blueAt >= TUNE.BLUE_NOTICE_EVERY then
    flags.blueAt = localTime
    pushNotice('flag', 'BLUE FLAG',
      { sub = 'Faster car a lap up behind you - let them by', color = 'blue' })
    if M.lightsMoment then M.lightsMoment('blue') end
  end
  -- LAPS BACK AWARDED: told on the edge, with the place we restart in and, if
  -- we are not there yet, the car to drop behind. The sticky line holds the
  -- instruction until we are; RM_LapCredit says when the laps count.
  if session.lapsOwed and not wasOwed and session.caution and sessionRunning() then
    local n = session.lapsOwed
    local pos = session.myPos and ('P' .. session.myPos) or 'the tail'
    pushNotice('flag', n == 1 and 'LAP BACK AWARDED' or (n .. ' LAPS BACK AWARDED'), {
      sub = session.tailBehind
        and ('You restart ' .. pos .. ': drop back behind ' .. session.tailBehind
          .. '. It counts once you are there.')
        or  ('You restart ' .. pos .. ' at the tail of the lead lap'),
      color = 'green' })
  end
  -- PITTED UNDER CAUTION: told on the edge. The server says where we rejoined
  -- in chat once we are back in the order.
  if session.pitRejoin and not wasPitRejoin and session.caution and sessionRunning() then
    pushNotice('flag', 'PITTED UNDER CAUTION', {
      sub = 'You restart where you rejoin the field, behind every car that goes by',
      color = 'yellow' })
  end
  -- Passed under caution: told on the edge, and again for each new car. The
  -- sticky line holds it until the place is back.
  if session.ucPassed and session.ucPassed ~= wasPassed and sessionRunning() then
    -- Under a red nobody moves: who, and when, but not LET THEM PASS yet.
    if session.raceFlag == 'red' then
      pushNotice('flag', 'GIVE THE PLACE BACK', { color = 'yellow',
        sub = 'You passed ' .. session.ucPassed .. ' - give it back when the red is lifted' })
    else
      pushNotice('flag', 'LET ' .. session.ucPassed:upper() .. ' PASS',
        { sub = 'You passed them under caution', color = 'yellow' })
    end
  end
  -- The other half is a heads-up, not a flag: on the app's strip only (not the
  -- HUD), and as seldom as the flag.
  if session.lappingAhead and not wasLapping and sessionRunning()
     and localTime - flags.lappingAt >= TUNE.BLUE_NOTICE_EVERY then
    flags.lappingAt = localTime
    pushNotice('traffic', 'Backmarker ahead: they are being shown the blue flag')
  end
  -- Called to the grid: on the HUD (the app may be closed), on the edge, and
  -- not after pressing Not ready.
  if session.myStatus == 'called' and wasStatus ~= 'called' and wasStatus ~= 'gridded' then
    pushNotice('grid', 'The grid is forming', {
      sub = 'Press READY in the PhoenixRM App to take '
        .. (session.myGridPos and ('slot P' .. session.myGridPos) or 'your slot'),
    })
  end
  -- The grid formed without us and we have a car now: told once, on the edge.
  -- Nothing puts us in but Join (or an admin).
  if session.myJoinable and not wasJoinable then
    pushNotice('grid', 'The grid formed without you', {
      sub = 'Press JOIN in the PhoenixRM App to start from the back',
    })
  end

  -- Nametag aliases: the switch is the server's, the suffix is applied locally.
  if type(data.nametags) == 'boolean' and data.nametags ~= nametag.on then
    nametag.on = data.nametags
    if not nametag.on then nametag.clearAll() end
  end
  if type(data.drivers) == 'table' then nametag.apply(data.drivers) end

  -- Fastest lap, told once to the driver who set it. Keyed on the TIME as well,
  -- so beating your own fastest lap is announced too.
  local bestPid  = tonumber(data.bestLapPid)
  local bestTime = tonumber(data.bestLapTime)
  if bestPid ~= lastBestLapPid or bestTime ~= lastBestLapTime then
    if bestPid and myId and bestPid == myId and bestTime then
      local mins = math.floor(bestTime / 60)
      pushNotice('fastest', 'FASTEST LAP', {
        sub = string.format('%d:%06.3f', mins, bestTime - mins * 60),
      })
    end
    lastBestLapPid  = bestPid
    lastBestLapTime = bestTime
  end

  local newPhase = data.phase or 'waiting'
  if newPhase ~= session.phase then
    local wasPhase = session.phase
    session.phase = newPhase
    -- Any session change re-arms lap detection from a clean slate.
    resetLapTracking()
    -- A session starting fits fresh tires on every car of ours.
    if (wasPhase == 'waiting' or wasPhase == 'finished') and newPhase ~= 'waiting' and newPhase ~= 'finished' then
      pit.wear.fresh()
    end
    -- The way this car was driven belongs to the session that is ending.
    if newPhase == 'waiting' or newPhase == 'finished' then
      snapshot.travel, snapshot.face = nil, nil
    end
    -- Practice ends, or every lap would take the practice branch.
    if newPhase ~= 'waiting' then practice.stop('session') end
    -- Qualifying's out lap is announced as the lights go out.
    if qualiOutLap and newPhase == 'qualifying' then
      pushNotice('session',
        'OUT LAP: this lap is NOT timed. Timing starts as you cross the line.')
    end
    -- The racing notice was removed on purpose (it described the results table,
    -- not when to go). Restore the `elseif qualiOutLap and newPhase == 'racing'`
    -- arm and the server's notifyField line together to bring it back.
    -- Leaving the start procedure must never leave a car frozen.
    if newPhase ~= 'grid' and newPhase ~= 'countdown' then releaseGridHold('race') end
    if newPhase ~= 'grid' and newPhase ~= 'countdown' and not sessionRunning() then
      session.gridSlot = nil
      session.gridFromPits = false
    end
  end
  session.totalLaps = data.totalLaps or session.totalLaps
  -- Auto practice may run (switch on, no session); practice.autoCheck acts on it.
  practice.allowed = data.autoPracticeNow == true
  if type(data.layoutName) == 'string' then practice.serverTrack(data.layoutName) end

  -- The flag rides this 3 Hz broadcast: on pushRouteState alone a caution
  -- did not reach the panel until something unrelated pushed.
  data.driverFlag = driverFlag()
  data.myPid      = localServerId()
  data.myStatus   = session.myStatus
  data.myGridPos  = session.myGridPos
  data.myJoinable = session.myJoinable == true
  data.myNoCar    = session.myNoCar == true
  -- Our own checkpoint-skip state for the header readout, nil when clean.
  do
    local cr, L = session.cpRow, session.lift
    data.myCpSkip = (cr.warn > 0 or cr.pen > 0 or cr.lift > 0 or cr.missed) and {
      warn = cr.warn, pen = cr.pen, lift = cr.lift, window = cr.window,
      liftLeft = L.active and math.max(L.left, 0) or nil,
      pitMode = session.cpSkip.pitMode, serveBy = cr.serveBy, missed = cr.missed or nil,
      -- A reset's seconds to serve, and the last lap for them.
      resetOwed = cr.resetOwed > 0 and cr.resetOwed or nil, resetBy = cr.resetBy,
    } or nil
    data.myBlack = session.black
  end
  -- The caution speed in this driver's units, for the badges and the setting,
  -- and SLOW DOWN while over it (on this 3 Hz push, so its speed is live).
  do
    local sw = session.slow
    data.mySpeedText  = sw.text
    data.myUnits      = sw.imperial == false and 'kmh' or (sw.imperial and 'mph' or nil)
    data.myRacingBack = sw.racingBack() or nil
    data.myCatchUp    = sw.catchingUp() or nil
    -- The cars to let by, for the band that stays up until they are.
    local letBy = session.letBy()
    data.myLetBy      = letBy and letBy:upper() or nil
    data.myPaceFree   = (sw.paceLeaderOnly() and not session.inPack) or nil
    data.mySlow = sw.over and { speed = sw.speedText(sw.mps), limit = sw.short } or nil
    data.myPitSpeedText = sw.pitText
    -- The speed limiter holding our car: what holds it ('pit', 'pace',
    -- 'caution'), the number, and whether the car has one (false: none, so
    -- the driver holds it; nil: not answered yet).
    local lim = session.limiter
    data.myLimiter = lim.vehId and {
      kind = lim.kind, ok = lim.supported,
      limit = lim.kind == 'pit' and sw.pitShort or sw.cautionShort,
    } or nil
    -- Which pit lane the loaded layout has: 'gates', 'stalls' or nil.
    data.pitLaneMode = pit.laneMode()
  end
  guihooks.trigger('RaceManagerUpdate', data)
  if M.lightsSync then M.lightsSync() end
  -- The broadcast feed reads it, never writes it (and is guarded inside).
  if M.feedState then M.feedState(data) end
  -- An upload from this PC hears how far the server got (admins' sends only).
  if M.uploadAck then M.uploadAck(data.prmUpdate) end
  M.contactsState(data.prmContacts)   -- the Contact Lab's verdicts
end

-- The server assigned a starting slot: stand on it and hold for the countdown.
local function onGridAssign(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local slot = tonumber(data.slot)
  applyGridSlot(slot and math.floor(slot) or nil, tonumber(data.order), tonumber(data.count),
    data.grid)
end

-- A car is coming back on a derby life: ghosted for a few seconds on THIS
-- client, our own car included. Going solid still passes the weld gate, so the
-- seconds are a floor.
function ghost.onDerbyRespawn(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local pid = data.pid
  if pid == nil then return end
  local seconds = tonumber(data.seconds) or 0
  if seconds <= 0 then return end
  local veh, vehId
  if tostring(pid) == tostring(localServerId()) then
    veh = ownVehicle()
    vehId = veh and vehicleId(veh) or nil
  else
    veh, vehId = ghost.vehicleForPid(pid)
  end
  if not vehId then return end
  ghost.respawn[vehId] = seconds
  ghost.reasonRig(vehId, 'derbyRespawn', true, veh)
  log('I', 'raceManager', ('Derby respawn ghost: vehicle %s for %.1fs')
    :format(tostring(vehId), seconds))
end

-- Tick those countdowns, on the LOCAL clock (race.time is frozen in a derby);
-- kept apart from the server-clock ghost machinery.
function ghost.respawnUpdate(dt)
  if next(ghost.respawn) == nil then return end
  for vehId, left in pairs(ghost.respawn) do
    left = left - dt
    if left <= 0 then
      ghost.respawn[vehId] = nil
      ghost.reasonRig(vehId, 'derbyRespawn', false)
    else
      ghost.respawn[vehId] = left
    end
  end
end

-- A ghost started or ended: the one-shot companion to the roster, for latency
-- (a third of a second is long enough to be hit). Our own is ignored: we
-- applied it at once and only we may end it.
local function onGhost(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local pid = data.pid
  if pid == nil then return end
  if tostring(pid) == tostring(localServerId()) then return end
  local startedAt = tonumber(data.startedAt)
  local duration  = tonumber(data.duration)
  local endsAt    = nil
  if data.active ~= false and startedAt and duration then
    endsAt = startedAt + duration
  end
  ghost.applyRemote(pid, endsAt)
end

-- The server pulls a car back onto its slot: it owns the hold.
local function onHoldCorrect(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then data = {} end
  if not holdWanted then return end
  -- Prefer the server's slot coordinates (ours may be stale).
  if tonumber(data.x) and tonumber(data.y) and tonumber(data.z) then
    -- The SLOT, not the anchor: the car settles onto it again. The server sends
    -- the slot's ground; the car drops from over it, as when placed.
    local x, y = tonumber(data.x), tonumber(data.y)
    hold.slot = vec3(x, y, hold.carZ({ x = x, y = y, z = tonumber(data.z),
      hx = tonumber(data.hx), hy = tonumber(data.hy) }, ownVehicle()))
    hold.anchor = nil
    if tonumber(data.hx) and tonumber(data.hy) then
      hold.rot = headingRot(tonumber(data.hx), tonumber(data.hy))
    end
  end
  hold.correctLeft = 0        -- a server correction is never rate-limited away
  hold.restore('server correction: ' .. tostring(data.reason or 'moved off the grid'))
  pushNotice('grid', 'Held on the grid, wait for the lights')
end

-- The server credited a lap (the caution's free pass, laps back, or race
-- control's lap, given or taken). A CORRECTION, not a
-- notice: localLap stamps progress reports (the server drops mismatches),
-- numbers the joker and times the flags. It sends the lap, not a delta, so a
-- lost message is corrected by the next.
local function onLapCredit(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local lap = math.floor(tonumber(data.lap) or 0)
  if lap <= 0 or lap == session.localLap then return end
  session.localLap = lap
  -- From here on it is only said.
  lap = session.join.boardLap()
  -- Credited once we are at the tail (the server's caution.checkTail): we are in
  -- the place we restart in, on the lead lap.
  local pos = session.myPos and ('P' .. session.myPos) or 'at the tail'
  if data.reason == 'luckydog' then
    pushNotice('flag', 'IN POSITION - FREE PASS LAP BACK',
      { sub = 'You restart ' .. pos .. ' on the lead lap. Hold it until the green', color = 'green' })
  elseif data.reason == 'lapsback'
      or (data.reason == 'racecontrol' and session.caution and (tonumber(data.laps) or 1) > 0) then
    -- Race control's lap given under a caution is taken at the tail too.
    local laps = math.floor(tonumber(data.laps) or 1)
    pushNotice('flag', laps == 1 and 'IN POSITION - LAP BACK'
        or ('IN POSITION - ' .. laps .. ' LAPS BACK'),
      { sub = 'You restart ' .. pos .. ' on the lead lap. Hold it until the green', color = 'green' })
  elseif data.reason == 'racecontrol' then
    -- Race control's lap under green: given back, or taken away.
    local laps = math.floor(tonumber(data.laps) or 1)
    if laps < 0 then
      pushNotice('flag', laps == -1 and 'LAP TAKEN BY RACE CONTROL'
          or (-laps .. ' LAPS TAKEN BY RACE CONTROL'),
        { sub = 'You are on lap ' .. lap, color = 'yellow' })
    else
      pushNotice('flag', laps == 1 and 'LAP GIVEN BACK BY RACE CONTROL'
          or (laps .. ' LAPS GIVEN BACK BY RACE CONTROL'),
        { sub = 'You are on lap ' .. lap, color = 'green' })
    end
  else
    pushNotice('session', 'Lap credited: you are on lap ' .. lap)
  end
  log('I', 'raceManager', 'Server credited a lap: now on lap ' .. lap
    .. ' (' .. tostring(data.reason or 'no reason given') .. ')')
end

-- A server notice, through pushNotice like every local one.
local function onNotice(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local msg = data.msg and tostring(data.msg) or ''
  if msg == '' then return end
  -- The color only from a known set: it becomes a CSS class name.
  local color = data.color and tostring(data.color) or nil
  if color and not color:match('^%a+$') then color = nil end
  pushNotice(tostring(data.kind or 'session'), msg,
    { sub = data.sub and tostring(data.sub) or nil, color = color })
end

-- --- Module 1: forced spectator mode (server -> client) --------------------
-- 1st, 2nd, 3rd: the teens (11th to 13th) take "th".
local function ordinal(n)
  n = math.floor(tonumber(n) or 0)
  if n <= 0 then return tostring(n) end
  local suffix = 'th'
  local last, teen = n % 10, n % 100
  if teen < 11 or teen > 13 then
    if last == 1 then suffix = 'st'
    elseif last == 2 then suffix = 'nd'
    elseif last == 3 then suffix = 'rd' end
  end
  return tostring(n) .. suffix
end

-- Exposed for tests/ghost_test.lua.
M.ordinalForTest = ordinal

local function onForceSpectate(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then data = {} end
  local source = data.source and tostring(data.source) or 'race'
  enterSpectator(data.reason and tostring(data.reason) or nil, source)
  -- RULED OUT by race control: no checkered flag, now or at the session's end.
  if data.out == 'dsq' and source ~= 'derby' then
    flags.checkered = true
    session.black = nil
    pushNotice('flag', 'DISQUALIFIED', { sub = data.reason and tostring(data.reason) or nil,
      color = 'black' })
    if M.lightsMoment then M.lightsMoment('dsq') end
    return
  end
  -- THE CHECKERED FLAG for this driver, once, as they leave the session (a
  -- backmarker too). Not for a derby. The placing rides as the second line.
  if source ~= 'derby' and not flags.checkered then
    flags.checkered = true
    local place = tonumber(data.place)
    -- With a penalty on our time a car still out can finish inside it, so the
    -- place is only provisional until they are home.
    local placed = (place and place > 0) and ('You placed ' .. ordinal(place)
      .. (data.provisional and ' (provisional: penalty applied)' or '')) or nil
    if flags.checkeredSeen then
      -- The flag was waved on the approach: say only the placing.
      if placed then
        pushNotice('finish', placed)
      end
    else
      -- No approach flash (time expired, DNF, admin): this is the only one.
      pushNotice('flag', 'CHECKERED FLAG', { sub = placed, color = 'checkered' })
    end
  end
end

local function onReleaseSpectate(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then data = {} end
  local source = data.source and tostring(data.source) or nil
  local order, count = tonumber(data.order), tonumber(data.count)
  -- `order`/`count` stagger the field.
  if session.spectatorLock then
    releaseSpectator(source, order, count)
    return
  end
  -- Still running at session end: nothing to put back, but the field may land
  -- around us, so we take the placement ghost too.
  if queueFieldPlacement then
    queueFieldPlacement({ order = order, count = count })
  end
end

-- --- Module 4: the server refused this client's vehicle/setup --------------
-- `remove`: the car goes, here (the server cannot delete it). Without it (an
-- admin racing) the driver is told and listed but keeps the car, since an
-- unapproved car must be drivable to be captured.
local function onVehicleRejected(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  local msg = (ok and type(data) == 'table' and data.message)
    and tostring(data.message) or 'Vehicle/Setup not allowed in this session.'
  local detail = (ok and type(data) == 'table' and data.detail) and tostring(data.detail) or ''
  local remove = ok and type(data) == 'table' and data.remove == true
  guihooks.trigger('RaceManagerVehicleError', { message = msg, detail = detail })
  -- The detail rides as `sub` for the HUD copy.
  pushNotice('vehicle', msg, { sub = detail ~= '' and detail or nil })
  local gone = false
  if remove then gone = deleteOwnVehicleNow() end
  log('W', 'raceManager', 'Vehicle rejected by the server: ' .. msg .. ' (' .. detail .. ')'
    .. (remove and (gone and ' [car deleted]' or ' [CAR NOT DELETED]') or ' [advisory only]'))

  -- Which rejection? Declaring exactly what was captured: the list lacks this
  -- car (re-capture). Moved since capture: the identity is drifting, and
  -- re-capturing will not hold.
  if garage.lastCaptured then
    if garage.lastDeclared == garage.lastCaptured then
      log('W', 'raceManager', 'The car is declaring exactly what was captured ('
        .. tostring(garage.lastCaptured) .. '), so its identity is STABLE: this '
        .. 'is a Garage List that does not contain this car')
    else
      log('E', 'raceManager', 'THE SIGNATURE MOVED since it was captured. '
        .. 'captured: ' .. tostring(garage.lastCaptured)
        .. ' | declaring: ' .. tostring(garage.lastDeclared)
        .. ' -- re-capturing will not hold while it keeps moving')
    end
  else
    log('W', 'raceManager', 'Nothing was captured from this client, so there is '
      .. 'nothing to compare: whitelist this car (with enforcing OFF) and the '
      .. 'next rejection will say whether its identity holds still')
  end
end

-- The server's ruling on an alias change, always surfaced.
local function onAliasResult(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local msg = tostring(data.message or '')
  if msg == '' then return end
  pushNotice(data.success == true and 'alias' or 'vehicle', msg)
  log('I', 'raceManager', 'Alias result: ' .. msg)
end

local function onGarageResult(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  editorMsg(tostring(data.message or ''))
  guihooks.trigger('RaceManagerGarageResult', data)
end

local function onServerCountdown(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  -- GO (0) or an abort (-1) releases the hold: the same broadcast for everyone.
  local count = tonumber(data.count)
  if count and count <= 0 then
    releaseGridHold('race')
    hold.jump = nil
  elseif count and data.free == true then
    -- A free start lets go at the first number instead.
    hold.freeStart()
  end
  guihooks.trigger('RaceManagerCountdown', data)
  if M.lightsCountdown then M.lightsCountdown(count) end
  if M.feedCountdown then M.feedCountdown(count) end
end

-- The map's layouts, with checkpoint arrays for the panel's preview.
local function onLayoutList(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then
    log('E', 'raceManager', 'RM_Layouts: undecodable payload: ' .. tostring(rawData):sub(1, 120))
    return
  end
  -- An empty list can arrive as {}: hand the UI a real array.
  if type(data.layouts) ~= 'table' or #data.layouts == 0 then data.layouts = {} end
  log('I', 'raceManager', 'RM_Layouts: ' .. #data.layouts .. ' layout(s) for map ' .. tostring(data.map))
  guihooks.trigger('RaceManagerLayouts', data)
  -- Race control's track picker (feed.lua).
  if M.feedLayouts then M.feedLayouts(data) end
end

-- Cup standings and rules: a pure relay, the server decides everything.
local function onCupUpdate(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then
    log('E', 'raceManager', 'RM_CupUpdate: undecodable payload')
    return
  end
  if not fromCurrentServer(data) then return end
  -- Empty arrays can arrive as {}: hand the UI real arrays.
  for _, key in ipairs({ 'standings', 'presets', 'bonuses', 'roster', 'connected',
                         'racePoints', 'derbyPoints', 'qualiPoints' }) do
    if type(data[key]) ~= 'table' or #data[key] == 0 then data[key] = {} end
  end
  guihooks.trigger('RaceManagerCup', data)
end

-- The server pushed a layout: purge, then apply.
local function onApplyLayout(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' or type(data.checkpoints) ~= 'table' then
    log('E', 'raceManager', 'RM_ApplyLayout: undecodable payload: ' .. tostring(rawData):sub(1, 120))
    return
  end
  -- THE SAME TRACK AGAIN IS A NO-OP. Re-applying resets lap tracking, and a UI
  -- reload (radial menu, HUD Apps) re-requests state: mid-race that sent the
  -- driver back to checkpoint 1 and lost the lap.
  if rawData == track.appliedRaw and #track.route > 0 and edit.fingerprint() == edit.stamp then
    log('I', 'raceManager', 'Layout "' .. tostring(data.name) .. '" re-sent unchanged: kept as is')
    return
  end
  -- NOR IS THE SAME TRACK WITH A NEW MAP (trackmap.lua): only the map is
  -- taken, or recording a map mid-race would reset everyone's lap.
  if #track.route > 0 and edit.fingerprint() == edit.stamp and M.trackMapSame(data) then
    M.trackMapOutline({ name = data.name, points = data.outline, paths = data.paths })
    track.appliedRaw = rawData
    log('I', 'raceManager', 'Layout "' .. tostring(data.name) .. '" re-sent with a new map: map taken')
    return
  end
  local function unbundle(src, what)
    local out = {}
    for i, cp in ipairs(src) do
      local x, y, z = tonumber(cp.x), tonumber(cp.y), tonumber(cp.z)
      if not (x and y and z) then
        log('E', 'raceManager', 'RM_ApplyLayout: ' .. what .. ' checkpoint ' .. i
          .. ' has invalid coordinates, layout rejected')
        return nil
      end
      out[i] = { x = x, y = y, z = z, hx = tonumber(cp.hx) or 0, hy = tonumber(cp.hy) or 1 }
      -- A gate without its own size takes the layout's stored default.
      if what ~= 'start position' then
        out[i].width = clampWidth(tonumber(cp.width) or data.width or track.checkpointWidth)
        local h = tonumber(cp.height) or data.height
        local d = tonumber(cp.depth)  or data.depth
        if d == nil and h ~= nil then
          -- Legacy full-span height, centered: split in half, once, on load.
          out[i].height = clampHeight(h * 0.5)
          out[i].depth  = clampDepth(h * 0.5)
        else
          out[i].height = clampHeight(h or track.checkpointHeight)
          out[i].depth  = clampDepth(d or track.checkpointDepth)
        end
      end
    end
    return out
  end
  local cps = unbundle(data.checkpoints, 'route')
  if not cps or #cps == 0 then
    log('E', 'raceManager', 'RM_ApplyLayout: empty or invalid checkpoint list, layout rejected')
    return
  end
  local jokerCps = {}
  if type(data.joker) == 'table' and #data.joker > 0 then
    jokerCps = unbundle(data.joker, 'joker') or {}
  end
  local starts = {}
  if type(data.startPositions) == 'table' and #data.startPositions > 0 then
    starts = unbundle(data.startPositions, 'start position') or {}
  end
  local pits = {}
  if type(data.pits) == 'table' and #data.pits > 0 then
    pits = unbundle(data.pits, 'pit stall') or {}
    -- A stall with no length inherited a checkpoint's width: default box.
    local migrated = 0
    for i, s in ipairs(pits) do
      s.length = tonumber(data.pits[i].length)
      if not s.length then s.width = nil; migrated = migrated + 1 end
      s.width, s.length = pit.dims(s)
    end
    if migrated > 0 then
      log('I', 'raceManager', migrated .. ' pit stall(s) from an older layout set to the default box size')
    end
  end
  local pitIn, pitOut = {}, {}
  if type(data.pitEntry) == 'table' and #data.pitEntry > 0 then
    pitIn = unbundle(data.pitEntry, 'pit entry') or {}
  end
  if type(data.pitExit) == 'table' and #data.pitExit > 0 then
    pitOut = unbundle(data.pitExit, 'pit exit') or {}
  end
  -- Markers, with their symbols validated.
  local marks = {}
  if type(data.markers) == 'table' and #data.markers > 0 then
    marks = unbundle(data.markers, 'marker') or {}
    for i = 1, #marks do
      marks[i].kind = marker.validKind(data.markers[i] and data.markers[i].kind) or 'right'
    end
  end
  -- Branch gates, resolved ONCE into slot -> gates. A gate whose checkpoint is
  -- not in this layout is DROPPED, never clamped onto another corner.
  local alts, bySlot = {}, {}
  if type(data.branches) == 'table' then
    for _, g in ipairs(data.branches) do
      local slot = tonumber(g.slot)
      local x, y, z = tonumber(g.x), tonumber(g.y), tonumber(g.z)
      if slot and x and y and z and slot >= 1 and slot <= #cps then
        slot = math.floor(slot)
        local gate = {
          slot = slot, x = x, y = y, z = z,
          hx = tonumber(g.hx) or 0, hy = tonumber(g.hy) or 1,
          width  = clampWidth(tonumber(g.width) or data.width or track.checkpointWidth),
          height = clampHeight(tonumber(g.height) or data.height or track.checkpointHeight),
          depth  = clampDepth(tonumber(g.depth) or data.depth
            or ((tonumber(g.height) or data.height or 0) * 0.5)),
        }
        if g.oneWay == true then gate.oneWay = true end
        alts[#alts + 1] = gate
        local at = bySlot[slot]
        if not at then at = {}; bySlot[slot] = at end
        at[#at + 1] = gate
      end
    end
  end

  -- REFUSED while the local editor holds unsaved work (edit.holdsBuffer),
  -- checked after validation. Nothing is queued: the admin saves, or presses
  -- Load to take the server's copy.
  if edit.holdsBuffer() then
    edit.refused = tostring(data.name or '')
    editorMsg('"' .. edit.refused .. '" was loaded on the server. Your unsaved '
      .. 'editor work has been kept: Save it, or press Load to take the server\'s.')
    log('W', 'raceManager', 'RM_ApplyLayout("' .. edit.refused
      .. '") refused: the local editor buffer has unsaved changes')
    return
  end

  -- clearTrackState ends an auto practice; the next frame starts it on this track.
  clearTrackState('applying layout "' .. tostring(data.name) .. '"')
  track.route      = cps
  track.jokerRoute = jokerCps
  track.pitRoute   = pits
  track.pitEntry   = pitIn
  track.pitExit    = pitOut
  marker.list = marks
  props.list  = props.unbundle(data.props)
  track.startPositions = starts
  branch.list   = alts
  branch.bySlot = bySlot
  branch.gridOffLine = data.gridOffLine == true
  -- Clamped where it is read (branch.firstGate); absent is CP 1.
  track.firstCheckpoint = math.floor(tonumber(data.firstCheckpoint) or 1)
  track.pitFirstCheckpoint = math.floor(tonumber(data.pitFirstCheckpoint) or 1)
  -- After the route, which they are checked against. Absent is none.
  track.sectors = timing.unbundleSectors(data.sectors)
  track.checkpointWidth  = clampWidth(data.width or track.checkpointWidth)
  -- The layout's default is migrated the same way, or new gates stand twice
  -- as tall as the loaded ones.
  if data.depth == nil and data.height ~= nil then
    track.checkpointHeight = clampHeight(data.height * 0.5)
    track.checkpointDepth  = clampDepth(data.height * 0.5)
  else
    track.checkpointHeight = clampHeight(data.height or track.checkpointHeight)
    track.checkpointDepth  = clampDepth(data.depth or track.checkpointDepth)
  end
  track.pointToPoint     = data.pointToPoint == true
  track.dragStrip        = track.pointToPoint and data.drag == true
  -- A practice load this client asked for: kept over a server load, which is
  -- offered instead (practice.serverTrack). The server's track then is no offer.
  track.own        = track.ownPending ~= nil
                     and track.ownPending:lower() == tostring(data.name):lower()
  track.ownPending = nil
  if track.own then track.declined = session.publicTrack end
  resetLapTracking()
  track.appliedRaw = rawData
  track.name = data.name
  M.trackMapLayout(data)
  -- The baseline for drift, stamped AFTER the whole apply.
  edit.stamp   = edit.fingerprint()
  edit.refused = nil
  editorMsg('Loaded layout "' .. tostring(data.name) .. '" ('
    .. (track.dragStrip and 'drag strip, ' or track.pointToPoint and 'point to point, ' or '')
    .. #track.route .. ' gates'
    .. (#track.jokerRoute > 0 and (' + ' .. #track.jokerRoute .. ' joker') or '')
    .. (#track.startPositions > 0 and (', ' .. #track.startPositions .. ' grid slots') or '')
    .. (#props.list > 0 and (', ' .. #props.list .. ' props') or '') .. ')')
  log('I', 'raceManager', 'Applied server layout "' .. tostring(data.name)
    .. '" with ' .. #track.route .. ' checkpoints, ' .. #track.jokerRoute .. ' joker gates and '
    .. #track.startPositions .. ' start positions')
end

-- LAYOUTS FROM OUTSIDE THE SERVER: shared files (share.lua) and BeamNG's own
-- races (stock.lua) on this level, opened like a private load, through the
-- same apply. Required per call, for the locals ceiling.
function M.libraryList()
  local stock, share = require('raceManager/stock'), require('raceManager/share')
  local races, level = stock.list()
  level = level or share.io.level()
  local files, elsewhere = share.list(level)
  log('I', 'raceManager', 'Library for ' .. tostring(level) .. ': ' .. #files .. ' shared layout(s), '
    .. #races .. ' stock race(s), ' .. elsewhere .. ' shared layout(s) for other maps')
  for _, r in ipairs(races) do files[#files + 1] = r end
  guihooks.trigger('RaceManagerLibrary', { map = level or '', tracks = files, elsewhere = elsewhere })
end

function M.libraryOpen(id)
  if edit.running() then
    editorMsg('Not while a session is running')
    return
  end
  if edit.holdsBuffer() then
    editorMsg('Your editor holds unsaved work: save it, or press Load, before opening another track')
    return
  end
  local isFile = tostring(id or ''):sub(1, 5) == 'file/'
  local layout, notes = require(isFile and 'raceManager/share' or 'raceManager/stock').open(id)
  if not layout then
    log('W', 'raceManager', 'Library: could not open ' .. tostring(id) .. ': ' .. tostring(notes))
    editorMsg('Could not open that track: ' .. tostring(notes))
    return
  end
  local raw = jsonEncode(layout)
  onApplyLayout(raw)
  if track.appliedRaw ~= raw then
    log('W', 'raceManager', 'Library: ' .. tostring(id) .. ' was refused by the apply')
    editorMsg('Could not open that track: see the game log')
    return
  end
  log('I', 'raceManager', 'Library: opened "' .. layout.name .. '" from ' .. tostring(id)
    .. ' in the editor only' .. (#notes > 0 and (' (' .. table.concat(notes, '; ') .. ')') or ''))
  -- Not the server's copy: held as unsaved work until a save or a Load. -1 is
  -- never a fingerprint.
  edit.stamp = -1
  editorMsg('Opened "' .. layout.name .. '" in your editor only: ' .. #track.route .. ' gates'
    .. (#notes > 0 and ('; ' .. table.concat(notes, '; ')) or '')
    .. (isFile and '. Check it, then Save As New.'
      or '. Check it, build the grid from slot 1, then Save As New.'))
end

-- Write what is in the editor to a shared file, and show the folder.
-- Ask the server for full copies of these saved layouts (a JSON array of
-- names). They come back one at a time on RM_LayoutExport.
function M.layoutExport(namesJson)
  if not inMultiplayer() then
    editorMsg('Exporting needs a BeamMP server')
    return
  end
  local ok, names = pcall(jsonDecode, namesJson)
  local wanted = {}
  for _, n in ipairs(ok and type(names) == 'table' and names or {}) do
    if type(n) == 'string' and n ~= '' then wanted[#wanted + 1] = n end
  end
  if #wanted == 0 then
    editorMsg('Tick the layouts to export first')
    return
  end
  TriggerServerEvent('RM_ExportLayouts', jsonEncode({ names = wanted }))
  editorMsg('Asking the server for ' .. #wanted .. ' layout(s) to export...')
end

-- One layout of an export. The last one merges them all into the map's file.
function M.onLayoutExport(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local share = require('raceManager/share')
  local file, res = share.receive(data, RM_BUILD)
  if not file then
    -- Nothing and no reason: more to come.
    if res then
      log('W', 'raceManager', 'Export failed: ' .. tostring(res))
      editorMsg('Export failed: ' .. tostring(res))
    end
    return
  end
  local said = res.added .. ' added'
    .. (#res.renamed > 0 and ('; name taken, so ' .. table.concat(res.renamed, ', ')) or '')
    .. (res.same > 0 and ('; ' .. res.same .. ' already in it') or '')
  log('I', 'raceManager', 'Exported to ' .. share.DIR .. '/' .. file .. ': ' .. said)
  share.openFolder()
  editorMsg('Exported to ' .. file .. ': ' .. said .. '. The folder is open.')
end

-- Send listed shared layouts to the server: an id, or 'all' for every one
-- listed. The server adds them and never replaces one.
function M.libraryImport(which)
  if not inMultiplayer() then
    editorMsg('Importing needs a BeamMP server')
    return
  end
  local share = require('raceManager/share')
  local level = share.io.level()
  -- Every file in the folder now, not the list from when the menu last opened.
  if which == 'all' then share.list(level) end
  local n, why = share.importStart(which, level)
  if not n then
    editorMsg('Import: ' .. tostring(why))
    return
  end
  log('I', 'raceManager', 'Importing ' .. n .. ' shared layout(s) to the server')
  editorMsg('Importing ' .. n .. ' layout(s). Nothing on the server is replaced: the chat says what was added.')
end

-- Paces an import; nothing to do until share.lua has been used.
function M.libraryUpdate(dt)
  local share = package.loaded['raceManager/share']
  if share then share.update(dt) end
end

-- Says where and copies it: on some PCs no window appears, and a silent
-- button reads as a dead one.
function M.layoutFolder()
  local share = require('raceManager/share')
  local where = share.openFolder()
  local copied = share.io.copy(where)
  log('I', 'raceManager', 'Shared layouts folder: ' .. where)
  editorMsg('Layout files go in ' .. where
    .. (copied and '. Path copied: paste it into File Explorer.' or ''))
end

-- The server refused an overwrite that would have emptied part of a layout. The
-- UI asks the admin and re-sends confirmed if that is what they meant.
local function onSaveHeld(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local lost = type(data.lost) == 'table' and data.lost or {}
  local label = {
    joker = 'joker gates', pits = 'pit stalls',
    pitEntry = 'pit entry gates', pitExit = 'pit exit gates',
    startPositions = 'start positions', branches = 'branch gates',
    markers = 'direction markers', props = 'props', sectors = 'sectors',
  }
  local parts = {}
  for key, n in pairs(lost) do
    parts[#parts + 1] = tostring(n) .. ' ' .. (label[key] or key)
  end
  table.sort(parts)
  guihooks.trigger('RaceManagerSaveHeld', {
    name = tostring(data.name or ''),
    lost = lost,
    summary = table.concat(parts, ', '),
  })
  log('W', 'raceManager', 'Save held back: overwriting "' .. tostring(data.name)
    .. '" would drop ' .. table.concat(parts, ', '))
end

-- The server ordered a full purge (startup, before a layout load, a clear).
local function onClearTrack(rawData)
  local reason = 'server'
  local ok, data = pcall(jsonDecode, rawData)
  if ok and type(data) == 'table' and data.reason then reason = tostring(data.reason) end
  -- Refused while the editor holds unsaved work too: a load purges before it
  -- applies, and guarding only the apply would leave an EMPTY editor.
  if edit.holdsBuffer() then
    log('W', 'raceManager', 'RM_ClearTrack (' .. reason
      .. ') refused: the local editor buffer has unsaved changes')
    return
  end
  clearTrackState('server: ' .. reason)
  -- The buffer is the server's again: drop the stamp, or a clean editor reads
  -- as dirty and refuses the layout it was waiting for.
  edit.stamp = nil
end

-- The login result, for the UI.
local function onLoginResult(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  -- Kept here too: the UI's copy dies with the app.
  session.isAdmin = data.success == true
  -- The tier granted, cleared with the flag on a failure.
  session.role = session.isAdmin and (data.role or 'admin') or nil
  -- `lapsed`: a command was refused because the login expired. Said out loud,
  -- or it looks like the mod stopped working.
  -- `wait`: too many wrong passwords, and the seconds until the server looks at
  -- another.
  guihooks.trigger('RaceManagerAuth', {
    success = session.isAdmin, role = session.role, lapsed = data.lapsed == true,
    wait = tonumber(data.wait),
  })
  if data.lapsed == true then
    pushNotice('server', 'Admin session expired: log in again to run the session')
  end
  log('I', 'raceManager', 'Login result: ' .. tostring(session.isAdmin)
    .. (data.lapsed == true and ' (session lapsed)' or ''))
end

-- A command refused on the TIER, not the login: not RM_LoginResult, which
-- carries the admin flag and would log a moderator out. On M for the ceiling.
function M.onDenied(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  local why = (ok and type(data) == 'table' and data.reason) and tostring(data.reason)
    or 'The server refused that command'
  editorMsg(why)
  pushNotice('server', why)
  log('W', 'raceManager', 'Command refused: ' .. why)
end

-- An admin rotated one of the two master passwords (never the value); which one
-- is named.
local function onPasswordChanged(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  data = (ok and type(data) == 'table') and data or {}
  local by = data.changedBy and tostring(data.changedBy) or 'an admin'
  local what = 'Admin password'
  if data.role == 'moderator' then
    what = data.cleared == true and 'Moderator login turned off' or 'Moderator password'
  end
  local said = data.cleared == true and (what .. ' by ' .. by)
    or (what .. ' changed by ' .. by)
  editorMsg(said)
  -- Its own channel, so the admin bar confirms it with the editor closed.
  guihooks.trigger('RaceManagerPasswordChanged', {
    by = by, role = data.role, cleared = data.cleared == true,
  })
  log('I', 'raceManager', said)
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
    ghostQuali = enabled
    if invisible ~= nil then ghost.rules.qualiInvisible = invisible end
    pushRouteState()
  end
end

-- BeamNG's drafting (core_interAero), on or off for every driver.
function M.setDrafting(enabled)
  enabled = enabled == true
  if inMultiplayer() then
    TriggerServerEvent('RM_SetDrafting', jsonEncode({ enabled = enabled }))
  else
    M.draftSync(enabled)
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

-- Server -> client wiring through a GLOBAL dispatch table that each (re)load
-- overwrites: older BeamMP builds cannot remove a handler, so binding closures
-- directly left a stale instance's handlers alive (one cause of the UI
-- flickering between two states). Bound once per game session. A fixed SOURCE
-- makes re-registration idempotent on builds that key handlers by it.
local HANDLER_SOURCE = 'raceManager'
local DISPATCH = {
  RM_Practice        = onPractice,
  RM_Update          = onServerUpdate,
  RM_Countdown       = onServerCountdown,
  RM_Layouts         = onLayoutList,
  RM_ApplyLayout     = onApplyLayout,
  RM_SaveHeld        = onSaveHeld,
  -- Full copies of saved layouts, for an export to a file.
  RM_LayoutExport    = M.onLayoutExport,
  RM_ClearTrack      = onClearTrack,
  RM_LoginResult     = onLoginResult,
  RM_PasswordChanged = onPasswordChanged,
  -- A command refused on the moderator tier (not a lapsed login).
  RM_Denied          = M.onDenied,
  -- Module 1: forced spectator mode (used by racing and, separately, by derby)
  RM_ForceSpectate   = onForceSpectate,
  RM_ReleaseSpectate = onReleaseSpectate,
  -- Module 4: garage list enforcement feedback
  RM_VehicleRejected = onVehicleRejected,
  RM_GarageResult    = onGarageResult,
  -- One garage entry with its car in it, answering a press of Take.
  RM_GarageCar       = onGarageCar,
  -- The Garage List itself, when it changes.
  RM_Garage          = M.onGarage,
  RM_AliasResult     = onAliasResult,
  -- Starting grid: the server hands out slots, this client places the car.
  RM_GridAssign      = onGridAssign,
  -- Reset ghosting: someone's car went intangible (or came back).
  RM_Ghost           = onGhost,
  -- A derby car coming back on a life: everyone ghosts it while it lands.
  RM_DerbyGhost      = ghost.onDerbyRespawn,
  -- Grid hold: the server pulling a car back onto its slot.
  RM_HoldCorrect     = onHoldCorrect,
  -- Something the FIELD needs to read, pushed by the server.
  RM_Notice          = onNotice,
  -- A lap handed to this driver without a crossing (the caution's free pass).
  RM_LapCredit       = onLapCredit,
  -- Cup / series points
  RM_CupUpdate       = onCupUpdate,
  -- A copy of a results file, for an admin who cannot reach the server's.
  RM_ResultsFile     = M.onResultsFile,
  -- Demo Derby module
  RM_DerbyUpdate     = derby.onDerbyUpdate,
  RM_DerbyLayouts    = derby.onDerbyLayoutList,
  RM_DerbyGridAssign = derby.onDerbyGridAssign,
  RM_DerbyLifeLost   = derby.onDerbyLifeLost,
  RM_DerbyCountdown  = derby.onDerbyCountdown,
  -- Drag racing module
  RM_DragUpdate      = drag.onDragUpdate,
  RM_DragLane        = drag.onDragLane,
  RM_DragTree        = drag.onDragTree,
  RM_DragTreeWatch   = drag.onDragTreeWatch,
  RM_DragAborted     = drag.onDragAborted,
  -- Map switching module: the map list and the switch in progress.
  RM_Maps            = M.onMaps,
  -- Lap records module: one map's boards, asked for or changed.
  RM_Records         = M.onRecords,
  RM_Laps            = M.onLaps,
  -- Overlay looks saved on the server, for the style editor (feed.lua).
  RM_Looks           = M.feedLooks,
  -- Contacts between cars: 'on' (the log), 'lab' or 'off' (contacts.lua).
  RM_ContactLog      = M.contactsOnLog,
  -- Race control's contacts list (server/RaceManager/incidents.lua): admins only.
  RM_Incidents       = M.onIncidents,
  -- After the race: rulings, reports, provisional or final. Admins only.
  RM_Review          = M.onReview,
}

local function bindServerHandlers()
  if not (inMultiplayer() and AddEventHandler) then return false end
  rawset(_G, 'raceManagerDispatch', DISPATCH)
  if rawget(_G, 'raceManagerHandlersBound') then return true end
  rawset(_G, 'raceManagerHandlersBound', true)
  for name in pairs(DISPATCH) do
    AddEventHandler(name, function (rawData)
      local d = rawget(_G, 'raceManagerDispatch')
      local fn = d and d[name]
      if fn then fn(rawData) end
    end, HANDLER_SOURCE)
  end
  return true
end

-- A RESET THE INPUT FILTER SWALLOWED. INERT ON THE CURRENT BUILD, KEPT: BeamNG
-- drops a filtered action in C++ before any Lua hook, so this never sees one.
-- It is the shape the answer would take if a build ever routes blocked actions
-- here. The panel's OUT marker covers it today. Guarded on block.resetInputs
-- first: an analog axis fires this constantly.
function M.onFilteredInputChanged(devName, action, value)
  if not block.resetInputs then return end
  -- Presses only: a release arrives as 0.
  if not value or value <= 0 then return end
  if type(action) ~= 'string' then return end
  local wanted = false
  for i = 1, #block.RESET_ACTIONS do
    if block.RESET_ACTIONS[i] == action then wanted = true; break end
  end
  if not wanted then return end
  if block.noticeLeft > 0 then return end
  block.noticeLeft = block.NOTICE_EVERY
  if block.dragLive() then
    pushNotice('reset', 'RESET BLOCKED: no resets in the drag ladder', { color = 'amber' })
    return
  end
  -- Recorded on the server too, like any refused reset.
  if inMultiplayer() then TriggerServerEvent('RM_ResetDenied', '') end
  if derbyResetsEnforced() then
    pushNotice('resetsout', "Uh oh! You're out of resets",
      { sub = 'All ' .. derbyResets.max .. ' derby resets used', color = 'amber' })
  elseif session.maxResets == 0 then
    pushNotice('resetsout', 'No resets in this session',
      { sub = 'You are on your own out there', color = 'amber' })
  else
    pushNotice('resetsout', "Uh oh! You're out of resets",
      { sub = 'All ' .. session.maxResets .. ' used', color = 'amber' })
  end
  log('W', 'raceManager', 'Reset key pressed with no allowance left (input filtered)')
end

function M.onExtensionLoaded()
  bindServerHandlers()
  -- The broadcast feed, if it was left on.
  M.feedBoot()
  log('I', 'raceManager', 'PhoenixRM client bridge loaded (build ' .. RM_BUILD
    .. ', multiplayer=' .. tostring(inMultiplayer()) .. ')')
end

-- Everything this client enforces, switched off, on unload and at session end:
-- each is a rule the SERVER owns, and with no server left nothing lifts it.
local function resetToIdle(reason)
  session.phase = 'waiting'
  -- The admin login (and tier) ends with the session.
  session.isAdmin = false
  session.role = nil
  edit.open = false
  clearTrackState(reason)
  -- No server, no tire wear: the grip goes back.
  pit.wear.off()
  releaseSpectator(nil)
  -- No ticks are coming: settle whatever the placement queue still owes.
  flushFieldPlacement()
  releaseGridHold()
  practice.stop('idle')
  -- Or the next update ghosts our car again, with no server left to lift it.
  isBystander = false
  clearGhostReasons()
  setResetInputsBlocked(false)   -- never leave the reset keys dead after unload
  spectate.setPropulsionBlocked(false)  -- nor the throttle
  -- And the driving and grabber filters: nothing loaded could give them back.
  spectate.setInputsBlocked(false)
  spectate.setGrabberBlocked(false)
  holdWanted = nil               -- nothing is meant to be held any more
  -- Nor slowed: the speed limiter comes off our car, and the pit lane is
  -- forgotten (the next server says whether it has a pit lane speed).
  session.limiter.off()
  pit.laneForget()
  session.pitSpeed.limiter = false
  session.cautionSpeed.limiter = false
  session.maxResets       = -1
  session.resetsUsed      = 0
  session.resetMode       = 'inplace'
  lastGate        = nil
  block.selfTeleport.left = 0
  block.noticeLeft = 0
  block.press      = nil
  session.jokerEnabled    = false
  -- Both halves of the pace lap: the next server's races are not one lap long.
  session.paceLap         = false
  session.pacing          = false
  session.caution         = false
  session.cautionLaps     = 0
  session.cautionPending  = false
  session.restartPending  = false
  session.beingLapped     = false
  session.lappingAhead    = false
  session.ucPassed        = nil
  session.lapsOwed, session.tailBehind, session.myPos = nil, nil, nil
  session.pitRejoin       = false
  -- Checkpoint skips: the next server says whether it has the rule.
  session.cpSkip.enabled  = false
  session.lapCut          = false
  session.cpRow.warn, session.cpRow.pen, session.cpRow.lift, session.cpRow.window = 0, 0, 0, nil
  session.cpRow.cut, session.cpRow.resetOwed, session.cpRow.resetBy = 0, 0, nil
  session.resetTail       = false
  session.resetRule.enabled, session.resetRule.mode = false, 'off'
  session.stalls.mine, session.stalls.owned, session.stalls.label, session.stalls.sig = nil, {}, {}, ''
  session.lift.active     = false
  session.lift.sent, session.lift.sentAge = 0, 0
  session.black           = nil
  pit.blackSentAt         = nil
  session.heatCount       = 0
  session.heatCurrent     = 0
  session.heatLaps        = 0
  session.extraLaps       = 0
  session.flagsHeld       = false
  session.myHeat          = nil
  track.pitRoute        = {}
  pit.active      = false
  pit.left        = 0
  pit.settleLeft  = 0
  pit.serving     = 0
  pit.cooldown    = 0
  pit.promptLeft  = 0
  -- The cars are already swept clean; this drops our record of the pit ghost.
  pit.ghostVeh    = nil
  pit.ghostSent   = false
  edit.target    = 'main'
  lastReportedSig = nil
  session.gridSlot        = nil
  session.gridFromPits    = false
  finalLap        = false
  ghostQuali      = false
  -- No server, no contacts to report: a lab's cars are let go too.
  M.contactsOnLog('off')
  -- The derby module's state too.
  derby.derbyState.phase    = 'idle'
  derby.derbyState.boundary = {}
  derby.derbyState.boundaryMode = 'polygon'
  derby.derbyState.shape    = nil
  derby.derbyState.editorOpen = false
  -- Drops the cache's reference to the old arena so it can be collected.
  derby.derbyState.draw     = nil
  derby.derbyState.starts   = {}
  derby.derbyState.slot     = nil
  derby.derbyState.out      = false
  derbyResets.max  = -1
  derbyResets.used = 0
  derby.derbyClearWarnings()
  -- Push again: clearTrackState pushed before the values below were reset.
  pushRouteState()
end

function M.onExtensionUnloaded()
  -- The feed's port goes with the extension; the setting stays.
  M.feedStop('unload')
  -- An upload in progress stops here; the server gives it up on its own.
  if M.uploadCancel then M.uploadCancel(true) end
  if package.loaded['raceManager/share'] then package.loaded['raceManager/share'].importCancel() end
  -- Resident across sessions (manual unload), so purge explicitly.
  resetToIdle('extension unloaded')
  -- No frame is coming to take the props out.
  props.destroy()
  M.draftRestore()
end

-- The level's objects die with it; drop the ids so none is deleted by mistake
-- once the next level reuses them.
function M.onClientEndMission()
  props.forget()
end

-- ---------------------------------------------------------------------------
-- BeamMP session lifecycle
-- ---------------------------------------------------------------------------
-- Leaving a BeamMP server: every rule the server applied here (dead reset
-- keys, a grid freeze, a spectator lock) is lifted by a broadcast that is never
-- coming, so the session hooks purge. v4.22.0 renamed them with an onBeamMP*
-- prefix; both names are registered and only one fires.
local function onSessionLeave()
  log('I', 'raceManager', 'BeamMP session ended: clearing local race state')
  nametag.clearAll()
  M.splashReset()
  -- Readers see "not connected" rather than a frozen race.
  M.feedOffline()
  if M.uploadCancel then M.uploadCancel(true) end
  if package.loaded['raceManager/share'] then package.loaded['raceManager/share'].importCancel() end
  resetToIdle('BeamMP session ended')
  M.draftRestore()
end

M.onBeamMPServerLeave = onSessionLeave   -- BeamMP v4.22.0+
M.onServerLeave       = onSessionLeave   -- BeamMP v4.21.1 and earlier

-- Joining: the extension may have loaded before BeamMP's network was ready and
-- bound nothing, so bind again (guarded) and ask for state a beat later, once
-- the launcher socket is up.
local function onSessionJoin()
  bindServerHandlers()
  joinRequestLeft = 1.0
  log('I', 'raceManager', 'BeamMP session joined: handlers bound, requesting state')
end

M.onBeamMPPostJoin = onSessionJoin       -- BeamMP v4.22.0+
M.runPostJoin      = onSessionJoin       -- BeamMP v4.21.1 and earlier
end

return M
