-- Headless test for AUTO PRACTICE in lua/ge/extensions/raceManager.lua.
--
-- The server tells every client to time itself on its loaded track between
-- sessions (server practice.lua). Unlike Start Practice:
--   * the car is NOT moved: it can be anywhere, so the line is armed and the
--     clock starts when it is crossed the right way, with no lap clock before;
--   * it is solid, has no lap target and tells the server nothing;
--   * it never replaces a run the driver started, and only runs on the track
--     the server named;
--   * it stops quietly with a session, a cleared track or the server's word.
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
local function auto(on, layout)
  handlers['RM_Practice']({ on = on, auto = true, layout = layout })
end
local function route() return lastHook('RaceManagerRoute') or {} end

handlers['RM_ReleaseSpectate']({ source = 'race' })
handlers['RM_ApplyLayout'](oval())
serverState({ phase = 'waiting', totalLaps = 3, maxResets = -1, drivers = {} })

-- ---------------------------------------------------------------------------
-- 1. Started by the server: the car stays where it is, no clock yet
-- ---------------------------------------------------------------------------
veh.x, veh.y, veh.z = 300, 400, 0
frame()
hooks, sent = {}, {}
auto(true, 'oval')
frame(60)
check(veh.x == 300 and veh.y == 400, 'auto practice does not move the car (Start Practice does)')
check(route().practice == true and route().practiceAuto == true, 'the panel is told auto practice is on')
check(route().practiceOutLap == true, 'and that timing starts at the line')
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

-- ---------------------------------------------------------------------------
-- 4. A backwards crossing of the line does not start the clock
-- ---------------------------------------------------------------------------
auto(false)
check(route().practice ~= true, 'the server\'s word stops it')
check(sentCount('RM_PracticeEnd') == 0, 'and the server is told nothing: it keeps no record of an auto run')
auto(true, 'oval')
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
-- 5. Never over the driver's own run, nor on another track
-- ---------------------------------------------------------------------------
auto(false)
handlers['RM_Practice']({ on = true, layout = 'oval' })
frame(60)
check(route().practice == true and route().practiceAuto ~= true, 'Start Practice runs as before')
auto(true, 'oval')
check(route().practiceAuto ~= true, 'auto practice does not replace a run the driver started')
auto(false)
check(route().practice == true, 'and the server stopping auto practice leaves that run alone')
RM.endPractice()

hooks = {}
auto(true, 'GP Circuit')
check(route().practice ~= true, 'a track other than the one this client holds starts nothing')

serverState({ phase = 'grid', totalLaps = 3, maxResets = -1, drivers = {} })
auto(true, 'oval')
check(route().practice ~= true, 'nor outside the waiting phase')
serverState({ phase = 'waiting', totalLaps = 3, maxResets = -1, drivers = {} })

-- ---------------------------------------------------------------------------
-- 6. Stopping: a session, a cleared track, End Practice
-- ---------------------------------------------------------------------------
auto(true, 'oval')
check(route().practiceAuto == true, 'running again')
hooks, sent = {}, {}
serverState({ phase = 'grid', totalLaps = 3, maxResets = -1, drivers = {} })
check(route().practice ~= true, 'a grid forming stops it')
local quiet = true
for _, h in ipairs(hooks) do
  if h.event == 'RaceManagerNotice' and tostring(h.payload and h.payload.msg):find('Practice ended', 1, true) then
    quiet = false
  end
end
check(quiet, 'quietly: it ends with every session, and the grid has its own notices')
check(sentCount('RM_PracticeEnd') == 0, 'still telling the server nothing')
serverState({ phase = 'waiting', totalLaps = 3, maxResets = -1, drivers = {} })

auto(true, 'oval')
handlers['RM_ClearTrack']({ reason = 'cleared' })
check(route().practice ~= true, 'a cleared track stops it')
handlers['RM_ApplyLayout'](oval())

auto(true, 'oval')
hooks = {}
RM.endPractice()
check(route().practice ~= true, 'End Practice stops it')
local note = lastHook('RaceManagerNotice')
check(note ~= nil and tostring(note.msg):find('after the next session', 1, true) ~= nil,
  'and the driver is told when timing comes back')
check(sentCount('RM_PracticeEnd') == 0, 'and the server is told nothing')

-- ---------------------------------------------------------------------------
-- 7. The same track sent again (an overwrite) starts over from the line
-- ---------------------------------------------------------------------------
auto(true, 'oval')
moveTo(10); toGate1(); overLine(); roundBack()
check(route().practiceOutLap ~= true, 'timing')
local changed = oval()
changed.width = 30
handlers['RM_ApplyLayout'](changed)
check(route().practiceAuto == true and route().practiceOutLap == true,
  'a changed copy of the same track keeps auto practice, from the line again')
handlers['RM_ApplyLayout'](oval('national'))
check(route().practice ~= true, 'another track stops it: the server names the next one')

print(string.format('%d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
