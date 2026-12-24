-- Headless test for PUT IN MID-SESSION, client side (session.join).
--
-- Race control puts a driver back in (or in for the first time) mid-session.
-- The server marks their row joinOut and keeps their lap. The client arms the
-- start/finish line only, so the gates on the way to it count for nothing; the
-- crossing tells the server (RM_Lap) and starts that lap without counting one.
-- Until then their car is a ghost, as a bystander's is.
--
-- Run from the repo root: lua5.3 tests/put_in_client_test.lua
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local vec3mt = {}
vec3mt.__index = vec3mt
vec3mt.__add = function (a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
vec3mt.__mul = function (a, s) return vec3(a.x * s, a.y * s, a.z * s) end
vec3 = function (x, y, z) return setmetatable({ x = x, y = y, z = z }, vec3mt) end
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
ColorF = function (r, g, b, a) return { r, g, b, a } end
ColorI = function (r, g, b, a) return { r, g, b, a } end
String = function (s) return s end
debugDrawer = {
  drawCylinder = function () end, drawTextAdvanced = function () end,
  drawQuadSolid = function () end, drawTriSolid = function () end,
}
color = function () return 0 end

local OWN_PID, RIVAL_PID = 1, 2
local function makeVehicle(id, x, y)
  local v = { id = id, x = x, y = y, z = 0, ghosted = nil }
  function v:getID() return self.id end
  function v:getPosition() return { x = self.x, y = self.y, z = self.z } end
  function v:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
  function v:getDirectionVector() return { x = 0, y = 1, z = 0 } end
  function v:getVelocity() return { x = 0, y = 40, z = 0 } end
  function v:getJBeamFilename() return 'etk800' end
  function v:setPositionRotation() end
  function v:queueLuaCommand(cmd)
    if cmd == 'obj:setGhostEnabled(true)'  then self.ghosted = true  end
    if cmd == 'obj:setGhostEnabled(false)' then self.ghosted = false end
  end
  function v:setMeshAlpha() end
  return v
end
local veh   = makeVehicle(7, 0, 1250)
local rival = makeVehicle(8, 5000, 0)
local world = { [7] = veh, [8] = rival }

getPlayerVehicle = function (_) return veh end
be = { getPlayerVehicle = function () return veh end, enterVehicle = function () end }
getAllVehicles = function () return { veh, rival } end
getObjectByID = function (id) return world[id] end
MPVehicleGE = {
  isOwn = function (id) return id == 7 end,
  getVehicles = function ()
    return { { ownerID = OWN_PID, gameVehicleID = 7 }, { ownerID = RIVAL_PID, gameVehicleID = 8 } }
  end,
}
core_input_actionFilter = { setGroup = function () end, addAction = function () end }
core_vehicle_partmgmt = { getConfig = function () return { parts = {}, vars = {} } end }
log = function () end

local routeState, lapsDone, notices, sent = nil, {}, {}, {}
guihooks = { trigger = function (event, payload)
  if event == 'RaceManagerRoute' then routeState = payload end
  if event == 'RaceManagerLapDone' then lapsDone[#lapsDone + 1] = payload end
  if event == 'RaceManagerNotice' then notices[#notices + 1] = payload end
end }

MPGameNetwork      = {}
MPConfig           = { getPlayerServerID = function () return OWN_PID end }
TriggerServerEvent = function (e, p) sent[#sent + 1] = { event = e, payload = p } end
local handlers = {}
AddEventHandler = function (e, fn) handlers[e] = fn end
jsonEncode = function (t) return t end
jsonDecode = function (v) return v end
math.atan2 = math.atan2 or function (y, x) return math.atan(y, x) end

package.path = 'lua/ge/extensions/?.lua;' .. package.path
local RM = dofile('lua/ge/extensions/raceManager.lua')
RM.onExtensionLoaded()

local function frames(n) for _ = 1, n do RM.onUpdate(0.016) end end
local function serverState(t)
  t.rmProtocol = 2
  t.totalLaps = t.totalLaps or 10
  t.maxResets = t.maxResets or -1
  handlers['RM_Update'](t)
  frames(1)
end
local function drive(toY)
  while veh.y < toY do
    veh.y = math.min(veh.y + 5, toY)
    RM.onUpdate(0.016)
  end
end
local function sentLaps()
  local n = 0
  for _, s in ipairs(sent) do if s.event == 'RM_Lap' then n = n + 1 end end
  return n
end
local function said(text)
  for _, n in ipairs(notices) do
    if tostring(n.msg):find(text, 1, true) then return n end
  end
end

-- A straight "circuit" (gates score both ways): CP 1..5 at y = 1100..1500,
-- the line at 1600.
local cps = {}
for i = 1, 5 do cps[i] = { x = 0, y = 1000 + i * 100, z = 0, hx = 0, hy = 1 } end
cps[6] = { x = 0, y = 1600, z = 0, hx = 0, hy = 1 }
handlers['RM_ApplyLayout']({
  name = 'loop', width = 20, height = 8, depth = 2, checkpoints = cps,
  startPositions = { { x = 0, y = 1050, z = 0, hx = 0, hy = 1 } },
})
check(#(routeState.waypoints or {}) == 6, 'the fixture loaded')

local function row(t)
  local r = { id = OWN_PID, name = 'Me', status = 'racing', currentLap = 3, resets = 2 }
  for k, v in pairs(t or {}) do r[k] = v end
  return { r, { id = RIVAL_PID, name = 'Rival', status = 'racing', currentLap = 5 } }
end

-- ---------------------------------------------------------------------------
-- 1. OUT OF THE RACE: nothing armed, our car solid
-- ---------------------------------------------------------------------------
serverState({ phase = 'racing', drivers = row({ status = 'dnf' }) })
frames(10)
check(veh.ghosted ~= true, 'retired and parked, our car is solid')

-- ---------------------------------------------------------------------------
-- 2. PUT IN: the row says joinOut on lap 3
-- ---------------------------------------------------------------------------
notices, sent, lapsDone = {}, {}, {}
serverState({ phase = 'racing', drivers = row({ joinOut = true }) })
local inNotice = said('YOU ARE IN')
check(inNotice ~= nil, 'the driver is told they are in')
check(inNotice and tostring(inNotice.sub):find('lap 3', 1, true) ~= nil,
  'and which lap starts at the line')
check(routeState.nextWp == 6, 'the start/finish line is the gate armed')
frames(150)
check(veh.ghosted == true, 'driving to the line, our car is a ghost')
check(rival.ghosted ~= true, 'and only ours')

-- Gates on the way to the line count for nothing.
drive(1550)
check(sentLaps() == 0 and #lapsDone == 0, 'CP 3 to 5 on the way to the line end nothing')
check(routeState.nextWp == 6, 'the line is still the gate armed')

-- A second broadcast before the server has the crossing changes nothing.
notices = {}
serverState({ phase = 'racing', drivers = row({ joinOut = true }) })
check(said('YOU ARE IN') == nil, 'a repeat of the same row does not say it again')

-- ---------------------------------------------------------------------------
-- 3. THE LINE
-- ---------------------------------------------------------------------------
drive(1650)
check(sentLaps() == 1, 'crossing the line tells the server (RM_Lap)')
check(#lapsDone == 1 and lapsDone[1].outLap == true and lapsDone[1].lap == 3,
  'the crossing starts lap 3: nothing completed, no time shown')
check(said('RACING: LAP 3') ~= nil, 'and the driver is told they are racing')
check(routeState.nextWp == 1, 'lap 3 starts at CP 1 like any lap')

-- The server has not cleared joinOut yet: no second arm.
notices = {}
serverState({ phase = 'racing', drivers = row({ joinOut = true }) })
check(said('YOU ARE IN') == nil and routeState.nextWp == 1,
  'a stale joinOut row after the crossing does not re-arm the line')

serverState({ phase = 'racing', drivers = row() })
for _ = 1, 20 do frames(60) end
check(veh.ghosted == false, 'racing again and clear of the field, our car is solid')

-- ---------------------------------------------------------------------------
-- 4. THE NEXT LAP IS AN ORDINARY ONE
-- ---------------------------------------------------------------------------
veh.y = 1050
RM.onUpdate(0.016)
frames(200)
lapsDone, sent = {}, {}
drive(1650)
check(sentLaps() == 1, 'a full lap later the line sends RM_Lap again')
check(#lapsDone == 1 and lapsDone[1].outLap ~= true and lapsDone[1].lap == 3,
  'and that one completes lap 3, timed')

-- ---------------------------------------------------------------------------
-- 5. NOT WHILE THE SESSION IS OVER
-- ---------------------------------------------------------------------------
serverState({ phase = 'waiting', drivers = {} })
notices = {}
serverState({ phase = 'finished', drivers = row({ joinOut = true }) })
check(said('YOU ARE IN') == nil, 'a finished session puts nobody in')
serverState({ phase = 'waiting', drivers = {} })

-- ---------------------------------------------------------------------------
-- 6. BEHIND A PACE LAP: the server counts crossings, and the field's first
--    ended the pace lap. Its row after ours has the lap that started, one on
--    from our own count, and we take it. Drivers are told the lap the board has.
-- ---------------------------------------------------------------------------
local function paced(r, t)
  t = t or {}
  t.phase, t.sessionKind, t.totalLaps, t.drivers = 'racing', 'race', 3, row(r)
  t.paceLap, t.qualiOutLap = true, true
  serverState(t)
end
-- Not in the session `push` shows, parked a little short of the line.
local function parked(push, t)
  serverState({ phase = 'waiting', drivers = {} })
  veh.y = 1550
  push({ status = 'waiting', bystander = true, currentLap = 0 }, t)
  frames(200)
  notices, sent, lapsDone = {}, {}, {}
end
-- To the line, no sooner than a crossing counts.
local function takeLine()
  frames(200)
  drive(1650)
end
-- Round again from the start, with the last report sent on the way.
local function reported()
  veh.y = 1050
  RM.onUpdate(0.016)
  sent = {}
  frames(200)
  for i = #sent, 1, -1 do
    if sent[i].event == 'RM_Progress' then return sent[i].payload end
  end
  return {}
end

parked(paced)
paced({ joinOut = true, currentLap = 1 })
inNotice = said('YOU ARE IN')
check(inNotice and tostring(inNotice.sub):find('lap 1 starts', 1, true) ~= nil, 'a newcomer is told lap 1')
takeLine()
check(said('RACING: LAP 1') ~= nil, 'and at the line that it has started')
paced({ currentLap = 2 })
local p = reported()
check(p.lap == 2, 'our reports carry the server\'s lap, or it drops them (got ' .. tostring(p.lap) .. ')')
check(p.dist and p.dist < 200, 'and the distance to the next gate, not to the line as on an out lap (got '
  .. tostring(p.dist) .. ')')
lapsDone = {}
takeLine()
check(#lapsDone == 1 and lapsDone[1].outLap ~= true and lapsDone[1].lapTime ~= nil,
  'our first racing lap is a lap, with a time')
check(lapsDone[1] and lapsDone[1].lap == 1, 'shown as lap 1 (got '
  .. tostring(lapsDone[1] and lapsDone[1].lap) .. ')')

parked(paced)
paced({ joinOut = true, currentLap = 4 })
inNotice = said('YOU ARE IN')
check(inNotice and tostring(inNotice.sub):find('lap 3 starts', 1, true) ~= nil,
  'back in on the fourth crossing, that is lap 3')
takeLine()
check(said('RACING: LAP 3') ~= nil, 'at the line too')
paced({ currentLap = 4 })
check(reported().lap == 4, 'and our count is still the server\'s')
notices = {}
handlers['RM_LapCredit']({ lap = 5, laps = 1, reason = 'racecontrol' })
local given = said('LAP GIVEN BACK')
check(given and given.sub == 'You are on lap 4', 'a lap from race control: told the board\'s lap (got '
  .. tostring(given and given.sub) .. ')')
check(reported().lap == 5, 'and counting on from the server\'s')
paced({ currentLap = 5 }, { lastLapNum = 6 })
check(said('FINAL LAP: finish lap 5') ~= nil, 'and a timed race\'s last lap')

parked(paced, { pacing = true })
paced({ joinOut = true, currentLap = 1 }, { pacing = true })
takeLine()
check(said('YOU ARE ON THE PACE LAP') ~= nil and said('RACING') == nil,
  'at the line under the pace lap, that is what we are on')
paced({ currentLap = 1 }, { pacing = true })
p = reported()
check(p.lap == 1 and p.dist and p.dist > 400, 'and we report as the rest of the field does, to the line')

-- ---------------------------------------------------------------------------
-- 7. QUALIFYING: the drive to the line was our out lap
-- ---------------------------------------------------------------------------
local function qualifying(r)
  r.status = r.status or 'qualifying'
  serverState({ phase = 'qualifying', sessionKind = 'quali', qualiOutLap = true, qualiLapLimit = 2,
    drivers = row(r) })
end
parked(qualifying)
qualifying({ joinOut = true, currentLap = 1 })
takeLine()
check(said('YOU ARE ON A TIMED LAP') ~= nil, 'at the line we are on a timed lap')
qualifying({ currentLap = 2 })
check(reported().lap == 2, 'the server\'s second crossing')
lapsDone, notices = {}, {}
takeLine()
check(#lapsDone == 1 and lapsDone[1].outLap ~= true and lapsDone[1].lapTime ~= nil, 'and it is timed')
check(said('OUT LAP COMPLETE') == nil, 'not called an out lap')
parked(qualifying)
qualifying({ joinOut = true, currentLap = 3 })
inNotice = said('YOU ARE IN')
check(inNotice and tostring(inNotice.sub):find('lap 2 starts', 1, true) ~= nil,
  'back in after one timed lap, the next is the second')

-- ---------------------------------------------------------------------------
-- 8. THE FLAGS: the drive to the line ends no lap, so it is not the approach to
--    the last one, nor to the finish; and a retirement's flag is not this run's.
-- ---------------------------------------------------------------------------
local function threeLaps(r)
  serverState({ phase = 'racing', sessionKind = 'race', totalLaps = 3, drivers = row(r) })
end
parked(threeLaps)
threeLaps({ currentLap = 2 })
handlers['RM_ForceSpectate']({ source = 'race', reason = 'You retired from the session' })
threeLaps({ status = 'dnf', currentLap = 2 })
notices = {}
threeLaps({ joinOut = true, currentLap = 2 })
takeLine()
check(said('RACING: LAP 2') ~= nil and said('WHITE FLAG') == nil, 'back in on lap 2 of 3, no white flag at the line')
threeLaps({ currentLap = 2 })
notices = {}
reported()
drive(1650)
check(said('WHITE FLAG') ~= nil, 'it comes a lap later, for the last lap')
threeLaps({ currentLap = 3 })
notices = {}
reported()
drive(1650)
check(said('CHECKERED FLAG') ~= nil, 'then the checkered flag')
handlers['RM_ForceSpectate']({ source = 'race', reason = 'You finished the race', place = 2 })
check(said('You placed 2nd') ~= nil, 'and our place, though we were out once')
parked(threeLaps)
threeLaps({ joinOut = true, currentLap = 3 })
takeLine()
check(said('RACING: LAP 3') ~= nil and said('CHECKERED FLAG') == nil,
  'back in on the last lap, the line that starts it is not the finish')
serverState({ phase = 'waiting', drivers = {} })

print(string.format('put_in_client_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
