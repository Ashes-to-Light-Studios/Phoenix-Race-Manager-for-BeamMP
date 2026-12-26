-- Headless test for THE PIT LANE AND THE SPEED LIMITER in
-- lua/ge/extensions/raceManager/pitlane.lua.
--
-- Each client switches BeamNG's own speed limiter on in its own car (the
-- vehicle controller's temporary top speed limit, BeamNG v0.40):
--   * in the pit lane, from crossing a pit entry gate to crossing a pit exit
--     gate, at the pit lane speed; with no entry and exit on the layout,
--     within the stall radius instead;
--   * on the pace lap and under a caution once the car's place has locked, at
--     the caution speed, where the admin has that limiter on;
--   * both at once, at the lower.
-- A reset reloads the car's VM and takes the limiter off with it, so it is put
-- back: after a driver's reset, and after a pit stop's repair, a stop serving
-- a penalty included. Off again the moment nothing holds the car, and on
-- leaving the server.
--
-- The vehicle VM is simulated: the strings the mod queues into it are run
-- against a fake vehicle controller, so what is tested is the code the car
-- runs.
--
-- Run from the repo root: lua5.3 tests/speed_limiter_client_test.lua
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local notices, handlers, sent = {}, {}, {}
local lastUpdate, hudLine = nil, nil
local VEH_ID = 7
local RM
local repairs = 0

-- THE CAR'S VEHICLE CONTROLLER: BeamNG v0.40's temporary top speed limit.
-- `has` false is a car whose main controller has none (a mod, an older game).
local vc = { limit = nil, active = false, has = true, ons = 0, offs = 0 }
-- What a reset does to it: BeamNG's vehicleController.reset() clears it.
local function vmReset() vc.active = false end
local function vmEnv()
  local mc = {}
  if vc.has then
    mc.setTopSpeedLimitTemporary = function (v) vc.limit = v end
    mc.setTopSpeedLimitTemporaryActive = function (a)
      vc.active = a
      if a then vc.ons = vc.ons + 1 else vc.offs = vc.offs + 1 end
    end
  end
  return {
    pcall = pcall, tostring = tostring,
    controller = { mainController = mc },
    obj = {
      getID = function () return VEH_ID end,
      -- Back into game-engine Lua, where the extension is `raceManager`.
      queueGameEngineLua = function (_, code)
        assert(load(code, 'ge', 't', { raceManager = RM }))()
      end,
    },
  }
end

local veh = { id = VEH_ID, x = 0, y = 0, z = 0, speed = 0 }
function veh:getID() return self.id end
function veh:getPosition() return { x = self.x, y = self.y, z = self.z } end
function veh:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
function veh:getDirectionVector() return { x = 0, y = 1, z = 0 } end
function veh:getVelocity() return { x = 0, y = self.speed, z = 0 } end
function veh:getJBeamFilename() return 'etk800' end
function veh:setPositionRotation(x, y, z) self.x, self.y, self.z = x, y, z end
function veh:setMeshAlpha() end
function veh:getSpawnWorldOOBB() return nil end
function veh:queueLuaCommand(cmd)
  if cmd == 'recovery.recoverInPlace()' then
    repairs = repairs + 1
    vmReset()
    return
  end
  if cmd:find('TopSpeedLimitTemporary', 1, true) then
    assert(load(cmd, 'vm', 't', vmEnv()))()
  end
end

getPlayerVehicle = function () return veh end
be = { getPlayerVehicle = function () return veh end, enterVehicle = function () end }
getAllVehicles = function () return { veh } end
getObjectByID = function (id) return id == VEH_ID and veh or nil end
MPVehicleGE = {
  isOwn = function (id) return id == VEH_ID end,
  getVehicles = function () return { { ownerID = 1, gameVehicleID = VEH_ID } } end,
}
core_vehicleBridge = { executeAction = function () end }
core_input_actionFilter = { setGroup = function () end, addAction = function () end }
core_vehicle_partmgmt = { getConfig = function () return { parts = {}, vars = {}, configName = 'Stock' } end }
core_vehicles = { removeCurrent = function () end }
beamng_version = '0.40.5.0'
local V = {}
V.__index = V
V.__add = function (a, b) return setmetatable({ x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }, V) end
V.__mul = function (a, s) return setmetatable({ x = a.x * s, y = a.y * s, z = a.z * s }, V) end
vec3 = function (x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, V) end
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
log = function () end
local units = 'imperial'
settings = { getValue = function (key) if key == 'uiUnitLength' then return units end end }
guihooks = { trigger = function (e, p)
  if e == 'RaceManagerNotice' then notices[#notices + 1] = p end
  if e == 'RaceManagerUpdate' then lastUpdate = p end
  if e == 'Message' then hudLine = p.msg end
end }
ColorF = function () return {} end
ColorI = function () return {} end
String = function (s) return s end
debugDrawer = {
  drawCylinder = function () end, drawTextAdvanced = function () end,
  drawSphere = function () end, drawLine = function () end,
  drawQuadSolid = function () end,
}
MPGameNetwork      = {}
MPConfig           = { getPlayerServerID = function () return 1 end }
TriggerServerEvent = function (e, p) sent[#sent + 1] = { event = e, payload = p } end
AddEventHandler    = function (e, fn) handlers[e] = fn end
jsonEncode = function (t) return t end
jsonDecode = function (v) return v end
math.atan2 = math.atan2 or function (y, x) return math.atan(y, x) end

package.path = 'lua/ge/extensions/?.lua;' .. package.path
RM = dofile('lua/ge/extensions/raceManager.lua')
RM.onExtensionLoaded()

-- Timed around a fuel and repair stop. The full service (tires too) is the
-- shipped default; pit_service_test.lua pins it.
RM.setPitService('tires', false)

local MPH = 0.44704
local UNDER = 0.45   -- TUNE.LIMIT_UNDER: the limiter is set this far under
local PIT = { v = 40, unit = 'mph', limiter = true, radius = 15 }
local CAUTION = { v = 50, unit = 'mph', warn = true, limiter = true }
local function update(t, row)
  t.rmProtocol = 2
  t.raceTime = 0
  t.phase = t.phase or 'racing'
  t.sessionKind = t.sessionKind or 'race'
  t.flag = t.flag or 'green'
  t.maxResets = t.maxResets or -1
  t.totalLaps = t.totalLaps or 20
  if t.pitSpeed == nil then t.pitSpeed = PIT end
  if t.cautionSpeed == nil then t.cautionSpeed = CAUTION end
  local me = { id = 1, name = 'Me', status = 'racing' }
  for k, v in pairs(row or {}) do me[k] = v end
  t.drivers = t.drivers or { me }
  handlers['RM_Update'](t)
end
local function frames(secs, step)
  step = step or 0.05
  for _ = 1, math.floor(secs / step + 0.5) do RM.onUpdate(step) end
end
-- Drive in a straight line, a frame per metre-ish step, so gates are crossed
-- the way a car crosses them.
local function drive(x, y, steps)
  steps = steps or 10
  local x0, y0 = veh.x, veh.y
  for i = 1, steps do
    veh.x = x0 + (x - x0) * i / steps
    veh.y = y0 + (y - y0) * i / steps
    RM.onUpdate(0.05)
  end
end
local function noticed(msg)
  for _, n in ipairs(notices) do
    if n.msg == msg then return n end
  end
end
local function near(a, b) return a and math.abs(a - b) < 0.01 end
local function countSent(e)
  local n = 0
  for _, x in ipairs(sent) do if x.event == e then n = n + 1 end end
  return n
end

-- A circuit up x = 0 and a pit lane beside it up x = -50, 50 m away: in at
-- y = 0, out at y = 400, two stalls between.
local GATED = {
  name = 'gated lane', width = 20, height = 10,
  checkpoints = { {x=0,y=100,z=0,hx=0,hy=1}, {x=0,y=200,z=0,hx=0,hy=1}, {x=0,y=300,z=0,hx=0,hy=1} },
  pits     = { {x=-50,y=150,z=0,hx=0,hy=1}, {x=-50,y=170,z=0,hx=0,hy=1} },
  pitEntry = { {x=-50,y=0,z=0,hx=0,hy=1} },
  pitExit  = { {x=-50,y=400,z=0,hx=0,hy=1} },
}
handlers['RM_ApplyLayout'](GATED)
veh.x, veh.y, veh.speed = 0, 20, 10
update({})
frames(0.5)

-- ---------------------------------------------------------------------------
-- 1. ON THE TRACK: nothing holds the car
-- ---------------------------------------------------------------------------
drive(0, 60)
check(vc.active == false and vc.ons == 0, 'on the track, no limiter')
update({})
check(lastUpdate.myLimiter == nil, 'and the panel shows none')
check(lastUpdate.pitLaneMode == 'gates', 'the panel is told the layout has a gated pit lane')
check(lastUpdate.myPitSpeedText == '40 MPH (64 KM/H)', 'and the pit lane speed in our units')

-- Past the end of the entry gate on the track, level with it: not in.
veh.x, veh.y = 0, -20
frames(0.1)
drive(0, 20)
check(vc.active == false, 'driving past the pit entry on the track is not entering the pit lane')

-- ---------------------------------------------------------------------------
-- 2. THROUGH THE PIT ENTRY: the limiter goes on at the pit lane speed
-- ---------------------------------------------------------------------------
veh.x, veh.y = -50, -30
frames(0.1)
drive(-50, 20)
check(vc.active == true, 'through the pit entry, the limiter is on')
check(near(vc.limit, 40 * MPH - UNDER),
  'at the pit lane speed, a touch under (got ' .. tostring(vc.limit) .. ')')
check(noticed('PIT LANE') and noticed('PIT LANE').sub == 'limiter on, 40 MPH (64 KM/H). This stop: FUEL + REPAIR',
  'the driver is told, with the speed and what the stop will do, while there is time to change it')
update({})
local L = lastUpdate.myLimiter
check(L and L.kind == 'pit' and L.limit == '40 MPH' and L.ok == true,
  'the panel shows the pit limiter, its speed, and that the car has one')

-- Arriving too fast: the limiter only cuts the throttle, so the warning says it.
veh.speed = 55 * MPH
frames(1)
update({})
local s = lastUpdate.mySlow
check(s and s.speed == '55 MPH' and s.limit == '40 MPH',
  'over the pit lane speed, SLOW DOWN with the pit limit (got '
    .. tostring(s and s.speed) .. ' / ' .. tostring(s and s.limit) .. ')')
hudLine = nil
frames(3)
check(hudLine == 'SLOW DOWN: the pit lane speed is 40 MPH (64 KM/H).',
  'and the HUD says which speed (got ' .. tostring(hudLine) .. ')')
veh.speed = 10
frames(1)
update({})
check(lastUpdate.mySlow == nil, 'back under it, the warning goes')

-- Kept on: put back every quarter second, whatever took it off.
vc.active = false
frames(0.3)
check(vc.active == true, 'taken off from outside, it is back within a quarter second')

-- ---------------------------------------------------------------------------
-- 3. A DRIVER'S RESET IN THE PIT LANE
-- ---------------------------------------------------------------------------
vmReset()
RM.onVehicleResetted(VEH_ID)
RM.onUpdate(0.05)
check(vc.active == true, 'a reset in the pit lane: the limiter is back on the next frame')
check(near(vc.limit, 40 * MPH - UNDER), 'at the pit lane speed')

-- ---------------------------------------------------------------------------
-- 4. A PIT STOP SERVING A BLACK FLAG: the repair resets the car, twice over
-- ---------------------------------------------------------------------------
update({}, { blackFlag = 10, blackBy = 9 })
drive(-50, 140)
veh.speed = 0
drive(-50, 150, 2)
frames(0.1)
check(repairs == 1, 'the car stopped in the stall: a pit stop, repaired')
-- The repair reloads the VM, which clears the limiter, and the engine calls
-- the reset hook: on again on the very next frame.
vmReset()
RM.onVehicleResetted(VEH_ID)
RM.onUpdate(0.05)
check(vc.active == true, 'after the pit stop\'s repair, the limiter is back on')
-- A second reload while the car settles in the stall.
frames(2)
vmReset()
frames(0.3)
check(vc.active == true, 'a reload later in the stop is put right within a quarter second')
frames(6)
check(vc.active == true, 'still on while the stop serves the black flag')
frames(8)
check(countSent('RM_PenaltyServed') == 1, '(the stop ran to the end and served the flag)')
check(vc.active == true and near(vc.limit, 40 * MPH - UNDER),
  'released from the stall: still in the pit lane, still limited')
update({})

-- ---------------------------------------------------------------------------
-- 5. THROUGH THE PIT EXIT: off
-- ---------------------------------------------------------------------------
veh.speed = 15
drive(-50, 380)
check(vc.active == true, 'all the way down the lane')
local offs = vc.offs
drive(-50, 420)
check(vc.active == false and vc.offs == offs + 1, 'through the pit exit, the limiter is off')
check(noticed('PIT EXIT') ~= nil, 'and the driver is told')
update({})
check(lastUpdate.myLimiter == nil, 'and the panel shows none')
frames(1)
check(vc.active == false, 'and it stays off')

-- Squeezing past the end of the exit gate still leaves the lane.
veh.x, veh.y = -50, -30
frames(0.1)
drive(-50, 20)
check(vc.active == true, '(in again)')
veh.x, veh.y = -35, 390
frames(0.1)
drive(-35, 410)
check(vc.active == false, 'past the end of the exit gate, out all the same')

-- Backing out of the entry is out.
veh.x, veh.y = -50, -30
frames(0.1)
drive(-50, 20)
check(vc.active == true, '(in again)')
drive(-50, -20)
check(vc.active == false, 'reversing back out through the entry: out')

-- The exit missed altogether: nowhere near the pits is not in them.
drive(-50, 20)
check(vc.active == true, '(in again)')
veh.x, veh.y = 900, 150
frames(0.2)
check(vc.active == false, 'a car far from every pit gate and stall is out')
veh.x, veh.y = 0, 20
frames(0.2)

-- Cut back onto the track after the entry: out once level with the exit, and
-- the server hears it, whose cautions put the car back in the order.
local function toldPit()
  for i = #sent, 1, -1 do
    if sent[i].event == 'RM_Progress' then return sent[i].payload.pit end
  end
end
veh.x, veh.y = -50, -30
frames(0.1)
drive(-50, 20)
drive(0, 60)
drive(0, 390, 30)
check(vc.active == true and toldPit() == true, 'on the track before the exit, still counted in')
drive(0, 410)
check(vc.active == false, 'past the exit out on the track: out')
frames(0.4)
check(toldPit() == false, 'and the server is told')

-- THE ENTRY MISSED: by the end of the gate, then across to a stall. The stop
-- puts the car in the pit lane, to the exit like any other.
veh.x, veh.y, veh.speed = 0, -20, 15
frames(0.1)
drive(0, 60)
drive(-50, 145)
drive(-50, 190)
frames(0.4)
check(vc.active == false and toldPit() == false, 'past the entry gate and through a stall without stopping: not in')
frames(9)
veh.x, veh.y = 0, 60
frames(0.1)
drive(-50, 168)
local before = repairs
notices = {}
veh.speed = 0
drive(-50, 170, 2)
frames(0.1)
check(repairs == before + 1, '(a stop, the entry gate never crossed)')
check(vc.active == true and near(vc.limit, 40 * MPH - UNDER), 'stopped in the stall: in the pit lane, limiter on')
check(toldPit() == true, 'and the server is told')
check(noticed('PIT LANE') == nil, 'with no notice over the stop\'s own')
vmReset()
RM.onVehicleResetted(VEH_ID)
frames(20)
veh.speed = 15
drive(-50, 380)
check(vc.active == true, 'released: limited to the exit')
drive(-50, 420)
check(vc.active == false and noticed('PIT EXIT') ~= nil, 'and through the exit, off, and told')
frames(0.4)
check(toldPit() == false, 'the server too')

-- Two exits: past the first, well to the side of it, is on the way to the
-- second. A car that leaves by neither is out a lap of gates later.
local TWO = {}
for k, v in pairs(GATED) do TWO[k] = v end
TWO.pitExit = { {x=-50,y=400,z=0,hx=0,hy=1}, {x=-20,y=600,z=0,hx=0,hy=1} }
handlers['RM_ApplyLayout'](TWO)
veh.x, veh.y = -50, -30
frames(0.2)
drive(-50, 20)
check(vc.active == true, '(in, on a layout with two exits)')
drive(-20, 380, 20)
drive(-20, 580, 20)
check(vc.active == true, 'past the first exit on the way to the second: still in')
drive(-20, 620)
check(vc.active == false, 'through the second: out')
veh.x, veh.y = -50, -30
frames(0.1)
drive(-50, 20)
drive(0, 60)
local function circuit()
  drive(0, 320, 30)
  drive(60, 320); drive(60, 60, 30); drive(0, 60)
end
circuit()
check(vc.active == true, 'a lap on the track with neither exit crossed: still counted in')
circuit()
check(vc.active == false, 'but not for a second one')

-- OUT FOR MORE THAN A LAP, THEN IN: the gates counted since the last exit are
-- not this visit's.
circuit()
circuit()
check(vc.active == false, '(two more laps on the track)')
veh.x, veh.y = -50, -30
frames(0.1)
notices = {}
drive(-50, 20)
check(vc.active == true and noticed('PIT LANE') ~= nil, 'in through the entry after laps on the track: limiter on, and told')
frames(0.4)
check(toldPit() == true, 'and the server is told')
-- The exit missed, a lap on the track, then in again: a fresh visit too.
drive(0, 60)
circuit()
veh.x, veh.y = -50, -30
frames(0.1)
drive(-50, 20)
drive(0, 60)
drive(0, 320, 30)
check(vc.active == true, 'in again without having gone out: the count starts over at the entry')
circuit()
circuit()
handlers['RM_ApplyLayout'](GATED)
veh.x, veh.y = 0, 20
frames(0.2)

-- ---------------------------------------------------------------------------
-- 6. THE CAUTION: the caution speed, once our place has locked
-- ---------------------------------------------------------------------------
local LOCKED = { cautionDown = 0 }
update({ flag = 'yellow', cautionPending = true })
frames(0.5)
check(vc.active == false, 'racing back to the line is racing: no limiter')
-- The leader's crossing makes it official; ours has not happened yet.
update({ flag = 'yellow', caution = true })
frames(0.5)
check(vc.active == false, 'official on the leader\'s crossing, ours still to come: no limiter yet')
-- Our own crossing locks our place: the server's broadcast carries the lock.
update({ flag = 'yellow', caution = true }, LOCKED)
frames(0.1)
check(vc.active == true and near(vc.limit, 50 * MPH - UNDER),
  'our place locked at our own crossing: held at the caution speed (got ' .. tostring(vc.limit) .. ')')
update({ flag = 'yellow', caution = true }, LOCKED)
L = lastUpdate.myLimiter
check(L and L.kind == 'caution' and L.limit == '50 MPH', 'the panel shows the caution limiter')

-- Into the pit lane under the caution: the lower speed.
veh.x, veh.y = -50, -30
frames(0.1)
drive(-50, 20)
check(near(vc.limit, 40 * MPH - UNDER), 'in the pit lane under a caution, the lower speed holds')
drive(-50, 420)
check(vc.active == true and near(vc.limit, 50 * MPH - UNDER), 'out of the pit lane, the caution speed again')

-- The green ends it.
update({ flag = 'green' })
frames(0.1)
check(vc.active == false, 'the green: off')

-- FREEZE AT THE CALL: official and every car on track locked in the one
-- broadcast, so the limiter goes on at the call, with no race back.
update({ flag = 'yellow', caution = true }, LOCKED)
RM.onUpdate(0.05)
check(vc.active == true and near(vc.limit, 50 * MPH - UNDER),
  'frozen at the call: held at the caution speed on the first frame')
update({ flag = 'green' })
frames(0.1)
check(vc.active == false, '(green)')
-- A car off the track at the call is not locked by it; it locks, and is
-- held, at its own crossing.
update({ flag = 'yellow', caution = true })
frames(0.5)
check(vc.active == false, 'frozen at the call while off the track: not held yet')
update({ flag = 'yellow', caution = true }, LOCKED)
frames(0.1)
check(vc.active == true, 'held once its own crossing locks it')
update({ flag = 'green' })
frames(0.1)

-- The pace lap holds the field from the release.
update({ pacing = true, flag = 'yellow' })
frames(0.1)
check(vc.active == true and near(vc.limit, 50 * MPH - UNDER), 'the pace lap: held at the caution speed')
update({ pacing = true, flag = 'yellow' })
check(lastUpdate.myLimiter and lastUpdate.myLimiter.kind == 'pace', 'and the panel says it is the pace lap')
update({ flag = 'green' })
frames(0.1)
check(vc.active == false, 'green: off')

-- A red outranks the caution: the field is stopped, nothing is held.
update({ flag = 'red', caution = true }, LOCKED)
frames(0.1)
check(vc.active == false, 'a red flag: no caution limiter')

-- The caution limiter off: warned, not limited.
update({ flag = 'yellow', caution = true,
  cautionSpeed = { v = 50, unit = 'mph', warn = true, limiter = false } }, LOCKED)
frames(0.1)
check(vc.active == false, 'with the caution limiter off, the caution limits nothing')
veh.speed = 60 * MPH
frames(1)
update({ flag = 'yellow', caution = true,
  cautionSpeed = { v = 50, unit = 'mph', warn = true, limiter = false } }, LOCKED)
check(lastUpdate.mySlow and lastUpdate.mySlow.limit == '50 MPH', 'but SLOW DOWN still warns')
-- Nor with the warning off: the caution then has no speed.
update({ flag = 'yellow', caution = true,
  cautionSpeed = { v = 50, unit = 'mph', warn = false, limiter = true } }, LOCKED)
frames(0.1)
check(vc.active == false, 'with the warning off, the caution has no speed to hold')
veh.speed = 10
update({ flag = 'green' })
frames(0.1)

-- ---------------------------------------------------------------------------
-- 7. THE PIT LANE SPEED OFF: no pit lane speed at all
-- ---------------------------------------------------------------------------
local PIT_OFF = { v = 40, unit = 'mph', limiter = false, radius = 15 }
update({ pitSpeed = PIT_OFF })
notices = {}
veh.x, veh.y = -50, -30
frames(0.1)
drive(-50, 20)
check(vc.active == false, 'with the pit lane speed off, the pit lane holds nothing')
check(noticed('PIT LANE') == nil, 'and says nothing of a limiter')
local function lastReport()
  for i = #sent, 1, -1 do
    if sent[i].event == 'RM_Progress' then return sent[i].payload end
  end
end
check(lastReport().pit == true, 'but the server is told we are in the pit lane')
-- What became of our car after a contact rides the same report (contacts.lua).
check(lastReport().aft == nil, 'with nothing of a contact to say')
do
  local real, once = RM.contactsAftermath, { car = '0-0', spin = 0.4 }
  RM.contactsAftermath = function () local was = once; once = nil; return was end
  local from = #sent
  frames(1)
  local n = 0
  for i = from + 1, #sent do
    if sent[i].event == 'RM_Progress' and sent[i].payload.aft then n = n + (sent[i].payload.aft.spin == 0.4 and 1 or 0) end
  end
  check(n == 1, 'and a spin after one goes with the next')
  RM.contactsAftermath = real
end
-- Switched on while the car is in the lane: held from there.
update({})
frames(0.1)
check(vc.active == true, 'switched on mid-lane, a car already in the lane is held')
drive(-50, 420)
check(lastReport().pit == false, 'and through the exit, that we are out')
veh.x, veh.y = 0, 20
frames(0.1)

-- ---------------------------------------------------------------------------
-- 8. METRIC DRIVERS, KM/H SET
-- ---------------------------------------------------------------------------
units = 'metric'
update({ pitSpeed = { v = 60, unit = 'kmh', limiter = true, radius = 15 } })
veh.x, veh.y = -50, -30
frames(0.1)
drive(-50, 20)
check(near(vc.limit, 60 / 3.6 - UNDER), 'set in KM/H, held in KM/H (got ' .. tostring(vc.limit) .. ')')
update({ pitSpeed = { v = 60, unit = 'kmh', limiter = true, radius = 15 } })
check(lastUpdate.myLimiter and lastUpdate.myLimiter.limit == '60 KM/H', 'and shown in our units')
drive(-50, 420)
units = 'imperial'
update({})
veh.x, veh.y = 0, 20
frames(0.1)

-- ---------------------------------------------------------------------------
-- 9. A CAR WITH NO LIMITER: told, and warned instead
-- ---------------------------------------------------------------------------
vc.has = false
notices = {}
veh.x, veh.y = -50, -30
frames(0.1)
drive(-50, 20)
check(noticed('NO SPEED LIMITER ON THIS CAR') ~= nil, 'a car with no limiter: the driver is told')
check(noticed('NO SPEED LIMITER ON THIS CAR').sub == 'hold 40 MPH yourself', 'what to hold')
update({})
check(lastUpdate.myLimiter and lastUpdate.myLimiter.ok == false, 'and the panel says it has none')
notices = {}
frames(2)
check(noticed('NO SPEED LIMITER ON THIS CAR') == nil, 'told once, not every quarter second')
veh.speed = 55 * MPH
frames(1)
update({})
check(lastUpdate.mySlow ~= nil, 'over the pit lane speed it is still warned')
veh.speed = 10
drive(-50, 420)
vc.has = true
veh.x, veh.y = 0, 20
frames(0.1)

-- ---------------------------------------------------------------------------
-- 10. NO PIT ENTRY AND EXIT: the stall radius instead
-- ---------------------------------------------------------------------------
handlers['RM_ApplyLayout']({
  name = 'stalls only', width = 20, height = 10,
  checkpoints = GATED.checkpoints,
  pits = GATED.pits,
})
update({})
check(lastUpdate.pitLaneMode == 'stalls', 'the panel is told the pit lane is the stall radius')
veh.x, veh.y = 0, 150
frames(0.2)
check(vc.active == false, '50 m from the stalls, on the track: not in the pit lane')
veh.x, veh.y = -50, 120
frames(0.1)
drive(-50, 138)
check(vc.active == true, 'within 15 m of a stall: in the pit lane, limited')
drive(-50, 184)
check(vc.active == true, 'all along the stalls')
drive(-50, 188)
check(vc.active == true, 'a few metres past the radius it holds, so the edge does not flicker')
drive(-50, 200)
check(vc.active == false, 'clear of the stalls: off')
-- A wider radius reaches the track: the admin's call.
update({ pitSpeed = { v = 40, unit = 'mph', limiter = true, radius = 60 } })
veh.x, veh.y = 0, 150
frames(0.2)
check(vc.active == true, 'a 60 m radius reaches the track 50 m away')
update({})
frames(0.2)
check(vc.active == false, 'back to 15 m, it does not')

-- No stalls and no gates: no pit lane.
handlers['RM_ApplyLayout']({ name = 'bare', width = 20, height = 10, checkpoints = GATED.checkpoints })
update({})
check(lastUpdate.pitLaneMode == nil, 'a layout with no pit lane says so')

-- ---------------------------------------------------------------------------
-- 11. A FIELD GRIDDED IN THE STALLS starts in the pit lane
-- ---------------------------------------------------------------------------
handlers['RM_ApplyLayout'](GATED)
veh.x, veh.y, veh.speed = 0, -100, 0
update({ phase = 'waiting' })
frames(0.2)
update({ phase = 'grid' })
handlers['RM_GridAssign']({ slot = 1, order = 1, count = 1, grid = 'pits' })
frames(1.0)
check(veh.x == -50 and veh.y == 150, '(gridded on stall 1)')
update({})
frames(0.2)
check(vc.active == true, 'at the green, a car gridded in a stall is in the pit lane: limited')
veh.speed = 10
drive(-50, 420, 30)
check(vc.active == false, 'and free once through the pit exit')

-- ---------------------------------------------------------------------------
-- 12. THE SESSION ENDS, OR WE LEAVE: off
-- ---------------------------------------------------------------------------
veh.x, veh.y = -50, -30
frames(0.1)
drive(-50, 20)
check(vc.active == true, '(in the pit lane)')
update({ phase = 'waiting' })
frames(0.1)
check(vc.active == false, 'the session over: off')
update({})
frames(0.1)
drive(-50, 25)
check(vc.active == false, 'the next session does not remember the last one\'s pit lane')
veh.x, veh.y = -50, -30
frames(0.1)
drive(-50, 20)
check(vc.active == true, '(in the pit lane)')
RM.onBeamMPServerLeave()
check(vc.active == false, 'leaving the server takes the limiter off at once')
frames(0.5)
check(vc.active == false, 'and nothing puts it back')

print(string.format('speed_limiter_client_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
