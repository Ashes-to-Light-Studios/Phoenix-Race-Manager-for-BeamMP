-- Headless test for AUTO PRACTICE in lua/ge/extensions/raceManager.lua.
--
-- Between sessions the server says auto practice may run (autoPracticeNow on
-- every RM_Update, server practice.lua) and the client times itself on whatever
-- circuit it holds, named by the server or not. Unlike Start Practice:
--   * the car is NOT moved: it can be anywhere, so the line is armed and the
--     clock starts when it is crossed the right way, with no lap clock before;
--   * it is solid, has no lap target and tells the server nothing;
--   * it never replaces a run the driver started; ending that run hands the
--     track back to it;
--   * it stops quietly with a session, a cleared track, the editor or the
--     server's word; End Practice ends the run and the line starts the next;
--   * a track picked in the list is asked for as the track only (`auto`);
--   * on a track of their own, a server load is offered: Load it or Keep mine;
--   * Reset laps empties the list and the count, and the lap under way runs on.
--
-- Run from the repo root: lua5.3 tests/auto_practice_client_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local sent     = {}
local hooks    = {}
local handlers = {}

local veh = { id = 7, x = 0, y = 0, z = 0, hx = 0, hy = 1 }
function veh:getID() return self.id end
function veh:getPosition() return { x = self.x, y = self.y, z = self.z } end
function veh:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
function veh:getDirectionVector() return { x = self.hx, y = self.hy, z = 0 } end
function veh:getVelocity() return { x = 0, y = 0, z = 0 } end
function veh:getJBeamFilename() return 'etk800' end
function veh:setPositionRotation(x, y, z) self.x, self.y, self.z = x, y, z end
function veh:queueLuaCommand() end
function veh:setMeshAlpha() end

be               = { getPlayerVehicle = function () return veh end }
getPlayerVehicle = function (_) return veh end
getAllVehicles   = function () return { veh } end
beamng_version   = '0.39.0.0'

vec3 = function (x, y, z) return { x = x, y = y, z = z } end
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
log  = function () end
guihooks = { trigger = function (e, p) hooks[#hooks + 1] = { event = e, payload = p } end }

MPGameNetwork      = {}
MPConfig           = { getPlayerServerID = function () return 1 end }
TriggerServerEvent = function (e, p) sent[#sent + 1] = { event = e, payload = p } end
AddEventHandler    = function (e, fn) handlers[e] = fn end
jsonEncode = function (t) return t end
jsonDecode = function (v) return v end
math.atan2 = math.atan2 or function (y, x) return math.atan(y, x) end

core_input_actionFilter = { setGroup = function () end, addAction = function () end }
core_vehicle_partmgmt   = { getConfig = function ()
  return { parts = {}, vars = {}, configName = 'Stock' }
end }

package.path = 'lua/ge/extensions/?.lua;' .. package.path
local RM = dofile('lua/ge/extensions/raceManager.lua')
RM.onExtensionLoaded()

local function serverState(t) t.rmProtocol = 2; handlers['RM_Update'](t) end
local function frame(n)
  for _ = 1, (n or 1) do RM.onUpdate(0.05) end
end
local function moveTo(y, x)
  veh.x, veh.y, veh.z = x or 0, y, 0
  frame()
end
local function burn(seconds) frame(math.floor(seconds / 0.05 + 0.5)) end
local function sentCount(event)
  local n = 0
  for _, s in ipairs(sent) do if s.event == event then n = n + 1 end end
  return n
end
local function lastHook(name)
  for i = #hooks, 1, -1 do
    if hooks[i].event == name then return hooks[i].payload end
  end
end

-- Gate 1 at y=100; gate 2 at y=200 is the line. Back round the outside.
local function oval(name)
  return {
    name = name or 'oval', width = 40, height = 10, depth = 2,
    checkpoints = {
      { x = 0, y = 100, z = 0, hx = 0, hy = 1 },
      { x = 0, y = 200, z = 0, hx = 0, hy = 1 },
    },
    startPositions = { { x = 0, y = 10, z = 0, hx = 0, hy = 1 } },
  }
end
local function toGate1() moveTo(50); burn(2.5); moveTo(95); moveTo(105) end
local function overLine() burn(2.5); moveTo(195); moveTo(205) end
local function roundBack() moveTo(205, 300); moveTo(10, 300); moveTo(10, 0) end
local function lap() toGate1(); overLine(); roundBack() end
local function waiting(now)
  serverState({ phase = 'waiting', totalLaps = 3, maxResets = -1, drivers = {},
                layoutName = '', autoPracticeNow = now })
end
local function auto(on) waiting(on == true); frame() end
local function route() return lastHook('RaceManagerRoute') or {} end
local function noticed(text)
  for _, h in ipairs(hooks) do
    if h.event == 'RaceManagerNotice' and tostring(h.payload and h.payload.msg):find(text, 1, true) then
      return true
    end
  end
  return false
end

handlers['RM_ReleaseSpectate']({ source = 'race' })
handlers['RM_ApplyLayout'](oval())

-- ---------------------------------------------------------------------------
-- 0. Nothing until the server allows it (an older server sends no word)
-- ---------------------------------------------------------------------------
serverState({ phase = 'waiting', totalLaps = 3, maxResets = -1, drivers = {} })
frame(5)
check(route().practice ~= true, 'no auto practice without the server\'s word')

-- ---------------------------------------------------------------------------
-- 1. Allowed: the car stays where it is, no clock yet. The server has no track
--    of its own (layoutName empty): the one on screen is timed.
-- ---------------------------------------------------------------------------
veh.x, veh.y, veh.z = 300, 400, 0
frame()
hooks, sent = {}, {}
auto(true)
frame(60)
check(veh.x == 300 and veh.y == 400, 'auto practice does not move the car (Start Practice does)')
check(route().practice == true and route().practiceAuto == true,
  'the track on screen is timed with no track loaded on the server')
check(route().practiceLayout == 'oval', 'and the panel names it')
check(route().practiceOutLap == true, 'timing starts at the line')
local clock = lastHook('RaceManagerLapTime')
check(clock == nil or clock.running ~= true,
  'no lap clock on the drive to the line: a parked driver would carry one for nothing')

-- ---------------------------------------------------------------------------
-- 2. The line starts the clock; gate 1 before it does nothing
-- ---------------------------------------------------------------------------
moveTo(10)
hooks = {}
toGate1()
check(lastHook('RaceManagerLapDone') == nil, 'crossing gate 1 before the line starts nothing')
overLine()
local done = lastHook('RaceManagerLapDone')
check(done ~= nil and done.outLap == true and done.lapTime == nil,
  'the first line crossing says timing has started, with no time')
check(route().practiceOutLap ~= true, 'and the panel is told the out lap is over')
roundBack()
frame(20)
clock = lastHook('RaceManagerLapTime')
check(clock ~= nil and clock.running == true and clock.outLap ~= true, 'the lap clock runs now')

hooks = {}
lap()
done = lastHook('RaceManagerLapDone')
check(done ~= nil and type(done.lapTime) == 'number' and done.lap == 1, 'a full lap is timed, as lap 1')
check(sentCount('RM_Lap') == 0 and sentCount('RM_Progress') == 0, 'and reported to nobody')
lap()
check(lastHook('RaceManagerLapDone').lap == 2, 'and the next is lap 2')

-- ---------------------------------------------------------------------------
-- 3. No lap target, no ghost, nothing told back
-- ---------------------------------------------------------------------------
RM.setPracticeLaps(1)
check(route().practiceLeft == nil, 'a lap target is not shown on auto practice')
lap()
check(route().practice == true, 'and does not end it')
RM.setPracticeLaps(0)
RM.setPracticeGhost(false)
RM.setPracticeGhost(true)
check(sentCount('RM_PracticeGhost') == 0, 'the ghost switch is kept for Start Practice, not sent')
handlers['RM_Practice']({ on = false, auto = true })
frame()
check(route().practiceAuto == true, 'a targeted auto message (now off on the server) changes nothing')

-- ---------------------------------------------------------------------------
-- 4. A backwards crossing of the line does not start the clock
-- ---------------------------------------------------------------------------
auto(false)
check(route().practice ~= true, 'the server\'s word stops it')
check(sentCount('RM_PracticeEnd') == 0, 'and the server is told nothing: it keeps no record of an auto run')
auto(true)
check(route().practiceOutLap == true, 'started again, timing waits for the line')
hooks = {}
-- Round the outside to beyond the line, then back across it.
moveTo(10, 300); moveTo(260, 300); moveTo(260, 0); moveTo(205); moveTo(195)
check(lastHook('RaceManagerLapDone') == nil, 'the line driven backwards starts nothing')
check(route().practiceOutLap ~= false, 'still waiting for the line')
moveTo(150); moveTo(195); moveTo(205)
done = lastHook('RaceManagerLapDone')
check(done ~= nil and done.outLap == true, 'driven the right way, it does')
roundBack()

-- ---------------------------------------------------------------------------
-- 5. Never over the driver's own run; ending that run hands the track back
-- ---------------------------------------------------------------------------
handlers['RM_ClearTrack']({ reason = 'practice' })
handlers['RM_ApplyLayout'](oval('national'))
handlers['RM_Practice']({ on = true, layout = 'national' })
frame(60)
check(route().practice == true and route().practiceAuto ~= true, 'Start Practice runs as before')
check(route().practiceAuto ~= true, 'auto practice does not replace a run the driver started')
auto(false)
check(route().practice == true, 'and the server stopping auto practice leaves that run alone')
auto(true)
sent = {}
RM.endPractice()
check(sentCount('RM_PracticeEnd') == 1, 'End Practice on that run is told to the server, as before')
frame()
check(route().practiceAuto == true and route().practiceOutLap == true and route().practiceLayout == 'national',
  'and auto practice times the practice track from the line')

serverState({ phase = 'grid', totalLaps = 3, maxResets = -1, drivers = {}, autoPracticeNow = true })
frame()
check(route().practice ~= true, 'nor outside the waiting phase, whatever the server says')
auto(true)

-- ---------------------------------------------------------------------------
-- 6. Circuits only: by the type the track came with, or the one pushed
-- ---------------------------------------------------------------------------
do
  local sprint = oval('sprint')
  sprint.pointToPoint = true
  handlers['RM_ClearTrack']({ reason = 'sprint' })
  handlers['RM_ApplyLayout'](sprint)
  auto(true)
  check(route().practice ~= true, 'a sprint stage has no line to lap')
  handlers['RM_ClearTrack']({ reason = 'circuit' })
  handlers['RM_ApplyLayout'](oval())
  auto(true)
  check(route().practiceAuto == true, 'a circuit after it is timed')
  serverState({ phase = 'waiting', totalLaps = 3, maxResets = -1, drivers = {},
                autoPracticeNow = true, pointToPoint = true })
  frame()
  check(route().practice ~= true, 'the public track turned into a sprint stops it')
  serverState({ phase = 'waiting', totalLaps = 3, maxResets = -1, drivers = {},
                autoPracticeNow = true, pointToPoint = false })
  frame()
  check(route().practiceAuto == true, 'and back to a circuit starts it')
end

-- ---------------------------------------------------------------------------
-- 7. The layout editor pauses it
-- ---------------------------------------------------------------------------
RM.setEditorOpen(true)
frame()
check(route().practice ~= true, 'the track editor open stops it: gates may move')
RM.setEditorOpen(false)
frame()
check(route().practiceAuto == true, 'closed, it runs again')

-- ---------------------------------------------------------------------------
-- 8. Stopping: a session, a cleared track, End Practice
-- ---------------------------------------------------------------------------
hooks, sent = {}, {}
serverState({ phase = 'grid', totalLaps = 3, maxResets = -1, drivers = {}, autoPracticeNow = false })
frame()
check(route().practice ~= true, 'a grid forming stops it')
check(not noticed('Practice ended'), 'quietly: it ends with every session, and the grid has its own notices')
check(sentCount('RM_PracticeEnd') == 0, 'still telling the server nothing')
auto(true)
check(route().practiceAuto == true, 'back to waiting, it runs again')

handlers['RM_ClearTrack']({ reason = 'cleared' })
frame()
check(route().practice ~= true, 'a cleared track stops it')
handlers['RM_ApplyLayout'](oval())
frame()
check(route().practiceAuto == true, 'and a track applied starts it')

hooks = {}
RM.endPractice()
check(route().practice ~= true, 'End Practice ends the run')
check(noticed('when you cross the line'), 'and the driver is told the line starts the next')
check(sentCount('RM_PracticeEnd') == 0, 'and the server is told nothing')
frame()
check(route().practiceAuto == true and route().practiceOutLap == true,
  'the next frame arms the line again: back through the gates is timed')
moveTo(10); toGate1(); overLine(); roundBack()
lap()
check(lastHook('RaceManagerLapDone').lap == 1, 'and the laps count from 1')
handlers['RM_ClearTrack']({ reason = 'another' })
handlers['RM_ApplyLayout'](oval('club'))
frame()
check(route().practiceAuto == true and route().practiceLayout == 'club', 'another track is timed too')

-- ---------------------------------------------------------------------------
-- 9. The same track sent again (an overwrite) starts over from the line
-- ---------------------------------------------------------------------------
moveTo(10); toGate1(); overLine(); roundBack()
check(route().practiceOutLap ~= true, 'timing')
local changed = oval('club')
changed.width = 30
handlers['RM_ApplyLayout'](changed)
frame()
check(route().practiceAuto == true and route().practiceOutLap == true,
  'a changed copy of the same track keeps auto practice, from the line again')

-- ---------------------------------------------------------------------------
-- 10. Reset laps: the list and the count start again, the lap runs on
-- ---------------------------------------------------------------------------
moveTo(10); toGate1(); overLine(); roundBack()
lap(); lap()
check(lastHook('RaceManagerLapDone').lap == 2, 'two laps run')
local runBefore = route().practiceRun
toGate1()                      -- halfway round lap 3
RM.resetPracticeLaps()
check(route().practiceRun ~= runBefore, 'Reset laps tells the panel to empty its list')
check(route().practiceDone == 0 and route().practiceAuto == true and route().practiceOutLap ~= true,
  'the count is 0 and timing carries on, with no new out lap')
hooks = {}
overLine()
done = lastHook('RaceManagerLapDone')
check(done ~= nil and done.lap == 1 and type(done.lapTime) == 'number' and done.lapTime > 4,
  'the lap under way kept its clock and is lap 1')
check(done ~= nil and done.delta == nil, 'with no delta: the last lap was cleared')
roundBack()

-- ---------------------------------------------------------------------------
-- 11. Picked in the list: the track only, never over the driver's own run
-- ---------------------------------------------------------------------------
sent = {}
RM.practiceLayout('national', true)
local ask = sent[#sent]
check(ask and ask.event == 'RM_LoadLayout' and ask.payload.forPractice == true and ask.payload.auto == true
  and ask.payload.ghost == nil, 'a picked track asks for the track only, solid')
sent = {}
RM.practiceLayout('national')
ask = sent[#sent]
check(ask and ask.payload.auto == nil and ask.payload.ghost == true, 'Start Practice asks for a run, as before')
handlers['RM_Practice']({ on = true, layout = 'club' })
frame()
sent = {}
RM.practiceLayout('national', true)
check(sentCount('RM_LoadLayout') == 0, 'picking a track during a Start Practice run asks for nothing')
RM.endPractice()
frame()

-- ---------------------------------------------------------------------------
-- 12. On a track of their own, a server load is offered: Load it or Keep mine
-- ---------------------------------------------------------------------------
local function server(name, extra)
  local t = { phase = 'waiting', totalLaps = 3, maxResets = -1, drivers = {},
              layoutName = name, autoPracticeNow = true }
  for k, v in pairs(extra or {}) do t[k] = v end
  serverState(t)
  frame()
end
-- The server is on GP; the driver picks National, which the server sends.
handlers['RM_ClearTrack']({ reason = 'public' })
handlers['RM_ApplyLayout'](oval('GP'))
server('GP')
check(route().serverTrackOffer == nil, 'on the server\'s track there is nothing to offer')
RM.practiceLayout('National', true)
handlers['RM_ClearTrack']({ reason = 'pick' })
handlers['RM_ApplyLayout'](oval('National'))
server('GP')
check(route().serverTrackOffer == nil and route().practiceLayout == 'National',
  'the server\'s track at the time of the pick is not offered back')
-- The server loads Club and keeps the pick (server race.toPublic).
server('Club')
check(route().serverTrackOffer == 'Club', 'a track the server loads after the pick is offered')
check(route().practiceAuto == true and route().practiceLayout == 'National', 'and the pick is still timed')
hooks = {}
RM.serverTrackChoice(false)
check(route().serverTrackOffer == nil, 'Keep mine takes the offer away')
server('Club')
check(route().serverTrackOffer == nil, 'and it is not asked again for the same track')
-- A sprint on the server says nothing about the driver's own circuit.
server('Sprint', { pointToPoint = true })
check(route().practiceAuto == true, 'the server\'s track type does not touch the driver\'s own')
check(route().serverTrackOffer == 'Sprint', 'another load is offered again')
sent = {}
RM.serverTrackChoice(true)
local want = sent[#sent]
check(want and want.event == 'RM_LoadLayout' and want.payload.name == 'Sprint' and want.payload.auto == true,
  'Load it asks for the server\'s track')
check(route().serverTrackOffer == nil, 'and the offer goes')
-- The server sends its own track: no longer the driver's own.
handlers['RM_ClearTrack']({ reason = 'server track' })
local sprint = oval('Sprint')
sprint.pointToPoint = true
handlers['RM_ApplyLayout'](sprint)
server('Ring')
check(route().serverTrackOffer == nil, 'on the server\'s track, its next load just arrives')

-- A run the driver started on their own track: Load it ends the run first.
RM.practiceLayout('Oval2')
handlers['RM_ClearTrack']({ reason = 'pick' })
handlers['RM_ApplyLayout'](oval('Oval2'))
handlers['RM_Practice']({ on = true, layout = 'Oval2' })
server('Ring')
server('Ring2')
check(route().serverTrackOffer == 'Ring2' and route().practiceAuto ~= true,
  'a Start Practice run is offered the server\'s load too')
sent = {}
RM.serverTrackChoice(true)
check(sentCount('RM_PracticeEnd') == 1 and sentCount('RM_LoadLayout') == 1,
  'Load it ends the run, then asks for the track')

print(string.format('%d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
