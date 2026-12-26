-- Headless test for FREE PRACTICE in lua/ge/extensions/raceManager.lua.
--
-- A driver pulls up an approved track between sessions and drives it, timed,
-- with nothing at stake. The server decides whether they may; this file is
-- about what the client does once told yes.
--
-- THE PROPERTY THAT MATTERS IS A NEGATIVE ONE, and it is the reason this file
-- exists: a practice lap REPORTS NOTHING. No RM_Lap, so no leaderboard row, no
-- best lap, no cup round, nothing for a real session to notice. A practice lap
-- that leaked onto the timing screen would be worse than no practice at all --
-- it would put a time nobody was racing for into a championship.
--
-- The second property is that practice is NOT a session. sessionRunning() stays
-- false throughout, so the grid, the hold, the reset allowance, the flags and
-- the spectator lock all go on ignoring a practising driver. Those rules exist
-- to make a race fair, and there is no race.
--
-- Run from the repo root: lua5.3 tests/practice_test.lua

local check, finish = dofile('tests/lib/check.lua')('practice_test')

local car = dofile('tests/lib/client.lua')
local handlers, veh, RM, serverState = car.handlers, car.veh, car.RM, car.serverState
local frame, moveTo, loadCircuit, startRace = car.frame, car.moveTo, car.loadCircuit, car.startRace


-- The route the client currently holds, read back off the last panel push.
local function routeWaypointsNow()
  for i = #car.hooks, 1, -1 do
    if car.hooks[i].event == 'RaceManagerRoute' then return car.hooks[i].payload.waypoints or {} end
  end
  return {}
end
-- ---------------------------------------------------------------------------
-- Harness
-- ---------------------------------------------------------------------------
-- Gate 1 at y=100, gate 2 at y=200 which is the line. The return leg goes round
-- the outside: teleporting back across gate 1 counts as clearing it backwards
-- and advances the route, which numbers the next lap's gates one out.
local function burn(seconds)
  frame(math.floor(seconds / 0.05 + 0.5))
end
local function lap()
  moveTo(50)
  burn(2.5)
  moveTo(95); moveTo(105)
  burn(2.5)
  moveTo(195); moveTo(205)
  moveTo(205, 300); moveTo(10, 300); moveTo(10, 0)
end
local function sentCount(event)
  local n = 0
  for _, s in ipairs(car.sent) do if s.event == event then n = n + 1 end end
  return n
end
local function lastHook(name)
  for i = #car.hooks, 1, -1 do
    if car.hooks[i].event == name then return car.hooks[i].payload end
  end
end

-- An idle server with a track loaded: exactly the state practice is for.
handlers['RM_ReleaseSpectate']({ source = 'race' })
loadCircuit()
-- A start grid, so the placement on practice start has somewhere to go.
handlers['RM_ApplyLayout']({
  name = 'oval', width = 40, height = 10, depth = 2,
  checkpoints = {
    { x = 0, y = 100, z = 0, hx = 0, hy = 1 },
    { x = 0, y = 200, z = 0, hx = 0, hy = 1 },
  },
  startPositions = { { x = 0, y = 10, z = 0, hx = 0, hy = 1 } },
})
serverState({ phase = 'waiting', totalLaps = 3, maxResets = -1, drivers = {} })
moveTo(10)

-- ---------------------------------------------------------------------------
-- Without practice, an idle server times nothing
-- ---------------------------------------------------------------------------
-- The gates are still DRAWN -- a driver looking at a track wants to see where it
-- goes -- but nothing is armed and no lap is taken. This is the behavior
-- practice exists to change, so it is worth pinning before changing it.
car.sent, car.hooks = {}, {}
lap()
check(sentCount('RM_Lap') == 0, 'an idle server reports no laps')
check(lastHook('RaceManagerLapDone') == nil,
  'and takes none either: no time is shown for a lap nobody was timing')
local idleClock = lastHook('RaceManagerLapTime')
check(idleClock == nil or idleClock.running ~= true,
  'and runs no lap clock: there is nothing being timed to show')

-- ---------------------------------------------------------------------------
-- Practising: timed here, reported nowhere
-- ---------------------------------------------------------------------------
-- THE HANDLER MUST DECODE ITS PAYLOAD, like every other one in DISPATCH.
--
-- Worth a check of its own because the first version took a table and the wire
-- carries a STRING, so it failed its own type check and returned: practice
-- never switched on, the gates rendered exactly as they always do outside a
-- session, and nothing was ever armed. It looked like the checkpoints were
-- broken.
--
-- This test could not see it. It called the handler with a table -- which a
-- decode-first handler also accepts, because the harness's jsonDecode is the
-- identity function -- so it passed against the bug and against the fix alike.
-- Spying on the decode is what tells the two apart.
local decodedPayload = false
do
  local realDecode = jsonDecode
  jsonDecode = function (v) decodedPayload = true; return realDecode(v) end
  handlers['RM_Practice']({ on = true, layout = 'oval' })
  jsonDecode = realDecode
end
check(decodedPayload,
  'the practice handler decodes what it is given, so a real JSON payload off '
    .. 'the wire turns practice on rather than being dropped')

-- ...and it stands the car on a start position, so lap one is a lap rather than
-- the drive out to the circuit plus a lap, timed as one.
--
-- Checked by where the CAR ends up, not by a slot number in a payload: the
-- placement goes through the same staggered queue the grid uses, so it takes a
-- few frames and the assertion has to wait for it. A slot number says what was
-- asked for; the position says what happened.
-- Parked off to the SIDE, not straight up the road. The teleport back to the
-- grid is seen as one segment, and a segment down the middle of the circuit
-- crosses both gates on the way -- which advances the route and leaves the lap
-- below starting from the wrong gate. x=300 is well outside the 40 m gates.
veh.x, veh.y, veh.z = 300, 400, 0
frame(60)
check(math.abs(veh.y - 10) < 2,
  'starting practice stands the car on start position 1 (y=10, got '
    .. tostring(veh.y) .. ')')

car.sent, car.hooks = {}, {}
lap()

local done = lastHook('RaceManagerLapDone')
check(done ~= nil and type(done.lapTime) == 'number',
  'a practice lap is timed and shown to the driver')
check(done ~= nil and done.lap == 1, 'and counted from one')

-- THE ASSERTION THIS FILE IS FOR.
check(sentCount('RM_Lap') == 0,
  'and reported to NOBODY: no RM_Lap, so no leaderboard row and no cup round')
check(sentCount('RM_Progress') == 0,
  'and no position telemetry either -- a practising car is not in the running order')

-- Sectors work the same way: timed locally, sent nowhere.
local sectors = 0
for _, h in ipairs(car.hooks) do
  if h.event == 'RaceManagerSector' then sectors = sectors + 1 end
end
check(sectors == 2, 'both sectors are timed while practising (got ' .. sectors .. ')')

-- THE LIVE LAP CLOCK RUNS IN PRACTICE, and this is what was missing.
--
-- The sectors above were always being pushed. What was not was the clock -- and
-- the app draws the sector readout inside the lap-time block, which only appears
-- when a clock is running or a lap time is being held. So a practising driver
-- saw a sector exactly once per lap: at the line, where a completed lap time had
-- just put the block on screen, showing the last sector of the lap and no other.
local clock = lastHook('RaceManagerLapTime')
check(clock ~= nil and clock.running == true,
  'the live lap clock runs while practising')
check(clock ~= nil and type(clock.elapsed) == 'number' and clock.elapsed >= 0,
  'and carries the seconds on the current lap')
check(clock ~= nil and clock.outLap ~= true,
  'practice has no out lap: it starts when the driver says so')

-- A second lap carries a delta, the same as a session lap would.
car.sent, car.hooks = {}, {}
lap()
done = lastHook('RaceManagerLapDone')
check(done ~= nil and done.lap == 2, 'the lap counter advances')
check(done ~= nil and done.delta ~= nil,
  'and the second practice lap has a delta to the first')
check(sentCount('RM_Lap') == 0, 'still reporting nothing')

-- The clock counts practice laps, not session laps. session.localLap does not
-- move in practice, so reading it here would leave the readout on LAP 1 for the
-- whole afternoon.
frame(20)   -- a tick after the crossing, so the clock has reported the new lap
clock = lastHook('RaceManagerLapTime')
check(clock ~= nil and clock.lap == 3,
  'the lap clock is on the third lap after two are complete (got '
    .. tostring(clock and clock.lap) .. ')')

-- ---------------------------------------------------------------------------
-- Practice is not a session
-- ---------------------------------------------------------------------------
-- Everything that polices a RACE reads the phase, and the phase never moved.
-- If practice had been implemented by pretending to be a session, this is what
-- would have gone wrong: a hold, a grid slot, a reset allowance and a flag
-- system all switching on for somebody driving alone.
local route = lastHook('RaceManagerRoute')
check(route ~= nil and route.practice == true, 'the panel is told practice is on')
local state = lastHook('RaceManagerState')
check(state == nil or state.phase ~= 'racing',
  'but the session phase never moves: practice is not a race')

-- ---------------------------------------------------------------------------
-- Ending it stops the timing and leaves the track alone
-- ---------------------------------------------------------------------------
car.hooks = {}
RM.endPractice()
-- A frame so the clock notices, and deliberately NO hook reset afterwards: the
-- checks below read the route push endPractice itself made, and with timing off
-- nothing else refreshes it.
frame(2)
local stopped = lastHook('RaceManagerLapTime')
check(stopped ~= nil and stopped.running == false,
  'ending practice takes the lap clock down rather than freezing it on screen')
-- Read off the push endPractice itself makes. Reading it after the lap below
-- would find nothing: with timing off, no gate crossing pushes route state, so
-- the check would pass or fail on whether anything happened to refresh the
-- panel rather than on whether the track is still there.
check(#routeWaypointsNow() > 0,
  'the track stays loaded: a driver who stopped timing has not stopped '
    .. 'looking at where the circuit goes')
local offRoute = lastHook('RaceManagerRoute')
check(offRoute ~= nil and offRoute.practice ~= true, 'and the panel is told it is off')

car.sent, car.hooks = {}, {}
lap()
check(lastHook('RaceManagerLapDone') == nil, 'ending practice stops the timing')
check(sentCount('RM_Lap') == 0, 'and still reports nothing')

-- ---------------------------------------------------------------------------
-- A lap target ends the run
-- ---------------------------------------------------------------------------
-- It used to be shown and nothing else: "0 left" and the laps kept coming.
local function practiseFromGrid()
  handlers['RM_Practice']({ on = true, layout = 'oval' })
  veh.x, veh.y, veh.z = 300, 400, 0
  frame(60)
end
RM.setPracticeLaps(2)
practiseFromGrid()
car.sent, car.hooks = {}, {}
lap()
local mid = lastHook('RaceManagerRoute')
check(mid ~= nil and mid.practice == true and mid.practiceLeft == 1,
  'one lap of two run: still practising, one left')
lap()
local fin = lastHook('RaceManagerRoute')
check(fin ~= nil and fin.practice ~= true, 'the lap that reaches the target ends practice')
check(fin ~= nil and fin.practiceComplete == true and fin.practiceDone == 2,
  'and the panel is told the run is complete, with the laps it ran')
check(lastHook('RaceManagerLapDone') ~= nil and lastHook('RaceManagerLapDone').lap == 2,
  'the last lap is still timed and shown')
check(lastHook('RaceManagerNotice') ~= nil
  and lastHook('RaceManagerNotice').msg == 'PRACTICE COMPLETE: 2 laps',
  'and the driver is told')
check(sentCount('RM_PracticeEnd') == 1 and sentCount('RM_Lap') == 0,
  'the server hears practice ended, and still no lap')
car.sent, car.hooks = {}, {}
lap()
check(lastHook('RaceManagerLapDone') == nil, 'nothing is timed after the target')
RM.endPractice()
local closed = lastHook('RaceManagerRoute')
check(closed ~= nil and closed.practiceComplete ~= true, 'Close puts the finished run away')
RM.setPracticeLaps(0)

-- ---------------------------------------------------------------------------
-- A session starting ends practice, and its laps reach the server
-- ---------------------------------------------------------------------------
-- THE BUG THIS PINS: practice never ended on its own, and every lap of the race
-- took the practice branch and returned before RM_Lap. A driver who forgot End
-- Practice drove a whole race the server never heard about.
practiseFromGrid()
car.sent, car.hooks = {}, {}
lap()
check(sentCount('RM_Lap') == 0, 'practising: no lap reported')
serverState({ phase = 'grid', totalLaps = 3, maxResets = -1, drivers = {} })
local gridRoute = lastHook('RaceManagerRoute')
check(gridRoute ~= nil and gridRoute.practice ~= true, 'the grid forming ends practice')
startRace(3)
car.sent, car.hooks = {}, {}
lap()
check(sentCount('RM_Lap') == 1,
  'and the first race lap is reported (got ' .. sentCount('RM_Lap') .. ')')

-- ---------------------------------------------------------------------------
-- A drag strip practises as solo drag passes, not laps
-- ---------------------------------------------------------------------------
-- Lane 1 on y=0 heading +y, the finish 400 m up. The server's own track is a
-- circuit, so its broadcast must not turn the practice strip back into one.
serverState({ phase = 'waiting', totalLaps = 3, maxResets = -1, drivers = {} })
handlers['RM_ReleaseSpectate']({ source = 'race' })
local function practiseStrip()
  handlers['RM_ApplyLayout']({
    name = 'strip', width = 40, height = 10, depth = 2,
    pointToPoint = true, drag = true,
    checkpoints = { { x = 0, y = 400, z = 0, hx = 0, hy = 1 } },
    startPositions = { { x = 0, y = 0, z = 0, hx = 0, hy = 1 } },
  })
  handlers['RM_Practice']({ on = true, layout = 'strip' })
  serverState({ phase = 'waiting', totalLaps = 3, maxResets = -1, drivers = {},
                pointToPoint = false, dragStrip = false })
  veh.x, veh.y, veh.z = 300, 400, 0
  frame(60)
end
-- Roll into the beams, wait out settle and tree, launch, cross the finish.
local function dragPass()
  moveTo(-0.2)
  burn(1.5)
  burn(4.5)
  moveTo(1); moveTo(200); moveTo(399); moveTo(401)
end

car.sent, car.hooks = {}, {}
practiseStrip()
local stripRoute = lastHook('RaceManagerRoute')
check(stripRoute ~= nil and stripRoute.practiceDrag == true,
  'a drag strip practises as drag passes')
check(stripRoute ~= nil and stripRoute.pointToPoint == true and stripRoute.dragStrip == true,
  'and stays a drag strip after the server broadcasts its own circuit')
check(math.abs(veh.y + 5) < 1,
  'the car rolls up from five metres behind lane 1 (y=-5, got ' .. tostring(veh.y) .. ')')

car.sent, car.hooks = {}, {}
dragPass()
local run = lastHook('RaceManagerDragRun')
check(run ~= nil and run.practice == true and run.pass == 1,
  'the pass is timed as practice pass 1')
check(run ~= nil and type(run.et) == 'number' and type(run.rt) == 'number',
  'with an ET and a reaction time')
check(run ~= nil and run.foul ~= true, 'launched after the green: no red light')
check(sentCount('RM_DragResult') == 0 and sentCount('RM_DragStaged') == 0,
  'and the server hears nothing of it')
check(sentCount('RM_Lap') == 0 and lastHook('RaceManagerLapDone') == nil,
  'the finish line is not a lap')
local passRoute = lastHook('RaceManagerRoute')
check(passRoute ~= nil and passRoute.practiceDone == 1, 'the pass is counted')
local dragClock = lastHook('RaceManagerLapTime')
check(dragClock == nil or dragClock.running ~= true, 'and no lap clock runs')

-- Next pass: back to the line.
RM.setPracticeLaps(2)
RM.practiceNextPass()
frame(60)
check(math.abs(veh.y + 5) < 1, 'Next pass puts the car back behind the line')
car.sent, car.hooks = {}, {}
dragPass()
local fin2 = lastHook('RaceManagerRoute')
check(fin2 ~= nil and fin2.practiceComplete == true and fin2.practiceDrag == true,
  'the pass target ends the run, still as passes')
check(lastHook('RaceManagerNotice') ~= nil
  and lastHook('RaceManagerNotice').msg == 'PRACTICE COMPLETE: 2 passes',
  'and the driver is told in passes')
RM.endPractice()
RM.setPracticeLaps(0)

-- A ladder pass staging ends drag practice, as a derby forming does.
practiseStrip()
car.hooks = {}
handlers['RM_DragUpdate']({ rmProtocol = 2, dragPhase = 'staging' })
local yielded = lastHook('RaceManagerRoute')
check(yielded ~= nil and yielded.practice ~= true, 'a drag pass staging ends practice')
check(lastHook('RaceManagerNotice') ~= nil
  and lastHook('RaceManagerNotice').msg == 'Practice ended: a drag pass is starting',
  'and says why')
handlers['RM_DragUpdate']({ rmProtocol = 2, dragPhase = 'idle' })

finish()
