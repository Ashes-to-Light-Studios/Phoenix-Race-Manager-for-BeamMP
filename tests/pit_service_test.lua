-- Headless test for PIT SERVICES in lua/ge/extensions/raceManager/pitstop.lua.
--
-- A driver picks what a stop does: Fuel, Tires, Repair, any of them or none.
-- Repair is BeamNG's reset, and so are Tires with tire wear off (here): it
-- fixes the whole car, flats included, and puts the tanks back to the car's
-- STARTING fuel. So the client reads the car ahead of every stop: the stop
-- pays for what the reset fixes (the repair on a damaged car, a tire for each
-- flat; tires are charged per tire, tire_wear_test has the sets), and the fuel the car
-- came in with goes back after the reset (or full, with Fuel). Fuel alone is
-- done in place: no reset, no straightening (setPositionRotation is a reset
-- too). A fuel stop's time grows with the share of a tank put in. The driver
-- picks the percent it fills to, and race control's fuel limit caps the liters.
--
-- The vehicle VM is simulated: queued commands run a frame later against a
-- fake energyStorage, and what they queue for the game engine runs after.
--
-- Run from the repo root: lua5.3 tests/pit_service_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end
local function near(a, b) return type(a) == 'number' and math.abs(a - b) < 1e-3 end

-- ---------------------------------------------------------------------------
-- BeamNG / BeamMP stubs, and the vehicle VM
-- ---------------------------------------------------------------------------
local sent, notices, routeState = {}, {}, nil
local frozen, repairs, moved = nil, 0, 0
local VEH_ID = 7
local vmQueue, geQueue = {}, {}

-- A fuel tank and a battery, 1000 J each so a share reads as itself. A reset
-- puts each back to its starting fuel, as BeamNG's does.
local tanks = {}
local function storage(name, kind, start)
  return {
    name = name, type = kind, energyCapacity = 1000, storedEnergy = start * 1000, start = start,
    setRemainingRatio = function (self, r) self.storedEnergy = self.energyCapacity * math.min(math.max(r, 0), 1) end,
  }
end
tanks.mainTank = storage('mainTank', 'fuelTank', 0.9)
tanks.air = storage('air', 'pressureTank', 1)
local function level(name) return tanks[name].storedEnergy / tanks[name].energyCapacity end
local function setLevel(name, r) tanks[name].storedEnergy = r * tanks[name].energyCapacity end

-- BeamNG's damage figure (a flat adds 1000 to it) and four wheels with tires.
local beamstate = { damage = 0 }
local WHEEL = { [0] = 'FL', [1] = 'FR', [2] = 'RL', [3] = 'RR' }
local wheels = { wheels = {} }
local function damage(j, deflated, punctured)
  beamstate.damage = j
  for i = 0, 3 do wheels.wheels[i] = { name = WHEEL[i], treadNodes = { i * 10 } } end
  for i = 1, deflated or 0 do wheels.wheels[i - 1].isTireDeflated = true end
  if punctured then wheels.wheels[3].isPunctured = true end
end

local vmEnv = setmetatable({
  energyStorage = { getStorages = function () return tanks end },
  beamstate = beamstate,
  wheels = wheels,
  obj = {
    getID = function () return VEH_ID end,
    queueGameEngineLua = function (_, code) geQueue[#geQueue + 1] = code end,
  },
}, { __index = _G })

local function vmReset()
  for _, s in pairs(tanks) do s.storedEnergy = s.start * s.energyCapacity end
  damage(0)
  geQueue[#geQueue + 1] = 'raceManager.onVehicleResetted(' .. VEH_ID .. ')'
end

local veh = { id = VEH_ID, x = 0, y = 0, z = 0, speed = 0 }
function veh:getID() return self.id end
function veh:getPosition() return { x = self.x, y = self.y, z = self.z } end
function veh:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
function veh:getDirectionVector() return { x = 0, y = 1, z = 0 } end
function veh:getVelocity() return { x = 0, y = self.speed, z = 0 } end
function veh:getJBeamFilename() return 'etk800' end
function veh:setPositionRotation(x, y, z) moved = moved + 1; self.x, self.y, self.z = x, y, z end
function veh:queueLuaCommand(cmd) vmQueue[#vmQueue + 1] = cmd end
function veh:setMeshAlpha() end
function veh:getSpawnWorldOOBB() return nil end

getPlayerVehicle = function () return veh end
be = { getPlayerVehicle = function () return veh end, enterVehicle = function () end }
getAllVehicles = function () return { veh } end
getObjectByID = function (id) return id == VEH_ID and veh or nil end
MPVehicleGE = {
  isOwn = function (id) return id == VEH_ID end,
  getVehicles = function () return { { ownerID = 1, gameVehicleID = VEH_ID } } end,
}
core_vehicleBridge = {
  executeAction = function (_, action, value)
    if action == 'setFreeze' then frozen = value end
  end,
}
core_input_actionFilter = { setGroup = function () end, addAction = function () end }
core_vehicle_partmgmt = { getConfig = function () return { parts = {}, vars = {} } end }
core_vehicles = { removeCurrent = function () end }
beamng_version = '0.40.5.0'

local V = {}
V.__index = V
V.__add = function (a, b) return setmetatable({ x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }, V) end
V.__mul = function (a, s) return setmetatable({ x = a.x * s, y = a.y * s, z = a.z * s }, V) end
vec3 = function (x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, V) end
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
log = function () end
guihooks = { trigger = function (e, p)
  if e == 'RaceManagerRoute' then routeState = p end
  if e == 'RaceManagerNotice' then notices[#notices + 1] = p end
end }
ColorF = function () return {} end
ColorI = function () return {} end
String = function (s) return s end
debugDrawer = {
  drawCylinder = function () end, drawTextAdvanced = function () end,
  drawSphere = function () end, drawLine = function () end,
  drawQuadSolid = function () end,
}
MPGameNetwork = {}
MPConfig = { getPlayerServerID = function () return 1 end }
local handlers = {}
TriggerServerEvent = function (e, p) sent[#sent + 1] = { event = e, payload = p } end
AddEventHandler = function (e, fn) handlers[e] = fn end
jsonEncode = function (t) return t end
jsonDecode = function (v) return v end
math.atan2 = math.atan2 or function (y, x) return math.atan(y, x) end

package.path = 'lua/ge/extensions/?.lua;' .. package.path
local RM = dofile('lua/ge/extensions/raceManager.lua')
RM.onExtensionLoaded()
local geEnv = setmetatable({ raceManager = RM }, { __index = _G })

-- One frame: the vehicle runs what was queued last frame, then the game
-- engine what the vehicle queued, then the extension.
local function frame(step)
  local q = vmQueue
  vmQueue = {}
  for _, cmd in ipairs(q) do
    if cmd == 'recovery.recoverInPlace()' then
      repairs = repairs + 1
      vmReset()
    elseif cmd:find('energyStorage', 1, true) then
      assert(load(cmd, 'vm', 't', vmEnv))()
    end
  end
  local g = geQueue
  geQueue = {}
  for _, code in ipairs(g) do assert(load(code, 'ge', 't', geEnv))() end
  RM.onUpdate(step)
end
local function frames(seconds, step)
  step = step or 0.1
  for _ = 1, math.floor(seconds / step + 0.5) do frame(step) end
end
local function lastSent(e)
  for i = #sent, 1, -1 do if sent[i].event == e then return sent[i].payload end end
end
local function noticeHas(text)
  for _, n in ipairs(notices) do
    if type(n.msg) == 'string' and n.msg:find(text, 1, true) then return n end
  end
end
local function clearLog() sent, notices = {}, {} end
-- A tire 1 s, a whole set 4 s.
local RULE = { required = 0, missed = 'dsq', seconds = 30, active = 0, wrongStall = 0,
  repair = 5, tires = 1, tireSet = 4, fuel = 2, fuelTank = 10 }
local function racing()
  handlers['RM_Update']({ rmProtocol = 2, raceTime = 0, phase = 'racing', maxResets = -1,
    totalLaps = 3, drivers = {}, pitStopRule = RULE })
end

-- A two-gate circuit with one pit stall at (50, 0).
RM.setEditorTarget('main')
veh.x, veh.y = 0, 200; RM.editorAdd()
veh.x, veh.y = 0, 400; RM.editorAdd()
RM.setEditorTarget('pit')
veh.x, veh.y = 50, 0; RM.editorAdd()
RM.setEditorTarget('main')
veh.x, veh.y = 0, 0

-- Out of the stall, long enough to re-arm it, then in. Returns when the stop
-- has begun.
local function intoStall()
  veh.x, veh.y = 0, 0
  frames(9.0)
  clearLog()
  moved = 0
  veh.x, veh.y = 50, 0
  frame(0.1)
end
-- Seconds the car stays frozen, measured, and a frame for what the release
-- queued in the vehicle.
local function held()
  local t = 0.1
  while frozen == true and t < 60 do frame(0.1); t = t + 0.1 end
  frame(0.1)
  return t
end

racing()
frames(1.0)
check(routeState.pitPlan and routeState.pitPlan.fuel == true and routeState.pitPlan.repair == true
  and routeState.pitPlan.tires == true and routeState.pitPlan.tireSet == 'all'
  and routeState.pitPlan.fuelTo == 100,
  'a driver pits for the full service unless they say otherwise')

RM.setPitService('tires', false)

-- ===========================================================================
-- 1. Fuel only: in place, longer for an emptier tank
-- ===========================================================================
RM.setPitService('repair', false)
check(noticeHas('PIT PLAN: FUEL') ~= nil, 'the driver is told the plan')
check(routeState.pitPlan.repair == false and routeState.pitPlan.fuel == true, 'and the panel shows it')
setLevel('mainTank', 0.4)
intoStall()
check(frozen == true, 'a fuel stop holds the car')
check(repairs == 0 and moved == 0, 'without a repair or a reset: the car keeps its damage')
check(noticeHas('PIT STOP: FUEL 8.0s') ~= nil, 'fuel for 60% of a tank: 2 s + 10 s x 0.6')
local p = lastSent('RM_PitStop')
check(p and p.fuel == true and p.repair == nil, 'the server is told what the stop does')
frame(0.1)
check(near(level('mainTank'), 1), 'the tank is filled')
check(near(level('air'), 1) and tanks.air.storedEnergy == 1000, 'an air tank is not fuel')
local t = held()
check(t > 7.9 and t < 8.4, 'held for the fuel time (' .. t .. ' s)')

-- A nearly full tank: a shorter stop.
setLevel('mainTank', 0.9)
intoStall()
check(noticeHas('PIT STOP: FUEL 3.0s') ~= nil, 'a tank 90% full: 2 s + 10 s x 0.1')
t = held()
check(t > 2.9 and t < 3.4, 'held 3 s (' .. t .. ' s)')

-- Full already: no fuel time, the shortest stop.
setLevel('mainTank', 1)
intoStall()
check(noticeHas('PIT STOP: TANK FULL') ~= nil, 'a full tank is told as such')
t = held()
check(t < 1.3, 'held only the shortest stop (' .. t .. ' s)')

-- ===========================================================================
-- 2. Repair only: the reset, and the fuel the car came in with
-- ===========================================================================
RM.setPitService('repair', true)
RM.setPitService('fuel', false)
check(noticeHas('PIT PLAN: REPAIR') ~= nil, 'repair only')
setLevel('mainTank', 0.3)
intoStall()
check(moved == 1, 'the car is straightened on the stall')
check(noticeHas('PIT STOP: REPAIR 5s') ~= nil and noticeHas('TIRES') == nil,
  'told the repair time, and no tires on a car with none flat')
p = lastSent('RM_PitStop')
check(p and p.repair == true and p.fuel == nil, 'the server is told it is a repair')
frame(0.1)   -- the reset lands: the tank is back to its starting fuel...
check(repairs == 1 and near(level('mainTank'), 0.9), 'repaired, which refills to the starting fuel')
frame(0.1)   -- ...and the reset hook puts the fuel back
check(near(level('mainTank'), 0.3), 'the fuel the car came in with is put back (' .. level('mainTank') .. ')')
t = held()
check(t > 4.9 and t < 5.4, 'held for the repair (' .. t .. ' s)')
check(near(level('mainTank'), 0.3), 'and kept to the end')

-- The tanks reset after the hook and the settle: the release puts the fuel
-- back.
setLevel('mainTank', 0.3)
intoStall()
frames(3.0)
setLevel('mainTank', 0.9)
held()
frame(0.1)
check(near(level('mainTank'), 0.3), 'and the release puts the fuel back (' .. level('mainTank') .. ')')

-- ===========================================================================
-- 3. Both: the repair and the fuel add up, and the tank leaves full
-- ===========================================================================
RM.setPitService('fuel', true)
setLevel('mainTank', 0.5)
intoStall()
check(noticeHas('PIT STOP: REPAIR 5s + FUEL 7.0s') ~= nil, 'repair 5 s + fuel 2 s + 10 s x 0.5')
frames(0.3)
check(near(level('mainTank'), 1), 'the tank is full after the reset')
t = held() + 0.3
check(t > 11.9 and t < 12.4, 'held for both (' .. t .. ' s)')

-- ===========================================================================
-- 4. Neither: the shortest stop, still a stop
-- ===========================================================================
RM.setPitService('fuel', false)
RM.setPitService('repair', false)
check(noticeHas('PIT PLAN: NO SERVICE') ~= nil, 'nothing chosen')
setLevel('mainTank', 0.2)
intoStall()
check(noticeHas('PIT STOP: NO SERVICE') ~= nil, 'told as such')
check(lastSent('RM_PitStop') ~= nil, 'and still reported as a stop')
t = held()
check(t < 1.3 and repairs == 3 and near(level('mainTank'), 0.2), 'held the shortest stop, nothing done')

-- ===========================================================================
-- 5. No fresh read of the tanks: asked for at the stop
-- ===========================================================================
-- The car does not answer reads until it stops.
RM.setPitService('fuel', true)
setLevel('mainTank', 0.5)
veh.x, veh.y = 0, 0
frames(9.0)
local mute = vmEnv.obj.queueGameEngineLua
vmEnv.obj.queueGameEngineLua = function () end
frames(3.0)
clearLog()
veh.x, veh.y = 50, 0
frame(0.1)
vmEnv.obj.queueGameEngineLua = mute
check(noticeHas('PIT STOP: FUEL') ~= nil and noticeHas('PIT STOP: FUEL 7.0s') == nil, 'fuel, not timed yet')
frames(0.2)
check(noticeHas('PIT STOP: FUEL 7.0s') ~= nil, 'timed once the car answers')
check(near(level('mainTank'), 1), 'and filled')
t = held() + 0.2
check(t > 6.9 and t < 7.5, 'held for it (' .. t .. ' s)')

-- A plan changed mid-stop waits for the next one.
setLevel('mainTank', 0.5)
intoStall()
RM.setPitService('repair', true)
local told = notices[#notices]
check(told and told.msg == 'PIT PLAN: FUEL + REPAIR' and told.sub == 'from your next stop',
  'a change mid-stop is for the next stop')
t = held()
check(repairs == 3 and t < 7.5, 'and this one runs as it began')
RM.setPitService('repair', true)

-- ===========================================================================
-- 6. Tires, and paying for what the reset fixes
-- ===========================================================================
RM.setPitService('repair', false)
RM.setPitService('fuel', false)
RM.setPitService('tires', true)
check(noticeHas('PIT PLAN: TIRES') ~= nil, 'tires only')
local before = repairs
setLevel('mainTank', 0.4)
-- One flat, nothing else: the flat's 1000 is not damage.
damage(1000, 1)
intoStall()
check(moved == 1, 'a tire stop is a reset: the car is straightened')
check(noticeHas('PIT STOP: TIRES 4s (ALL 4)') ~= nil and noticeHas('REPAIR') == nil,
  'a flat on an undamaged car is a tire stop only: every tire, 1 s each')
frame(0.1)
check(repairs == before + 1, 'the reset fixes the flat')
t = held()
check(t > 3.9 and t < 4.4, 'held for the tires (' .. t .. ' s)')
check(near(level('mainTank'), 0.4), 'and the car leaves with the fuel it came in with')

-- Damaged as well: the reset repairs it, and the stop pays for it.
damage(5000, 1)
intoStall()
check(noticeHas('PIT STOP: REPAIR 5s (DAMAGED) + TIRES 4s') ~= nil, 'a damaged car pays the repair too')
p = lastSent('RM_PitStop')
check(p and p.repair == true and p.tires == 4, 'and the server is told both, with the tires counted')
t = held()
check(t > 8.9 and t < 9.4, 'held for both (' .. t .. ' s)')

-- Under the game's own threshold is not damage.
damage(900)
intoStall()
check(noticeHas('PIT STOP: TIRES 4s') ~= nil and noticeHas('DAMAGED') == nil, 'a scrape is not damage')
held()

-- A repair with a slow puncture pays the tires.
RM.setPitService('tires', false)
RM.setPitService('repair', true)
damage(3000, 0, true)
intoStall()
check(noticeHas('PIT STOP: REPAIR 5s + TIRES 1s (1 FLAT)') ~= nil, 'a repair with a flat pays that tire')
t = held()
check(t > 5.9 and t < 6.4, 'held for both (' .. t .. ' s)')

-- No reset, no charge: the damage and the flat stay.
RM.setPitService('repair', false)
RM.setPitService('fuel', true)
setLevel('mainTank', 1)
damage(5000, 1)
before = repairs
intoStall()
check(noticeHas('PIT STOP: TANK FULL') ~= nil and repairs == before and moved == 0,
  'a fuel stop leaves the damage alone and charges nothing for it')
held()
RM.setPitService('repair', true)
damage(0)

-- ===========================================================================
-- 6b. The shipped plan, the full service: the repair, a whole set, the fuel
-- ===========================================================================
RM.setPitService('tires', true)
setLevel('mainTank', 0.5)
intoStall()
check(noticeHas('PIT STOP: REPAIR 5s + TIRES 4s (ALL') ~= nil and noticeHas('+ FUEL') ~= nil,
  'the default stop: repair, all four, fuel')
held()
frames(1.0)

-- ===========================================================================
-- 6c. Race control's lock: every stop the full service, whatever is picked
-- ===========================================================================
RM.setPitService('tires', false)
RM.setPitService('repair', false)
RULE.lockPlan = true
racing()
frame(0.1)
check(routeState.pitPlan.fuel == true and routeState.pitPlan.tires == true and routeState.pitPlan.repair == true,
  'locked: the panel shows the full service, not the driver\'s pick')
clearLog()
RM.setPitService('fuel', false)
check(noticeHas('PIT: STRATEGY LOCKED') ~= nil, 'a change is refused, and the driver told why')
RM.setPitTireSet('front')
check(routeState.pitPlan.tireSet == 'all', 'and so is a tire set')
setLevel('mainTank', 0.5)
intoStall()
check(noticeHas('PIT STOP: REPAIR 5s + TIRES 4s (ALL') ~= nil and noticeHas('+ FUEL') ~= nil,
  'locked: the stop is the full service')
check(moved == 1, 'with the repair\'s reset')
held()
frames(1.0)
RULE.allowRepair = false
racing()
frame(0.1)
check(routeState.pitPlan.repair == false and routeState.pitPlan.fuel == true, 'locked: every ALLOWED service')
RULE.allowRepair = true
RULE.lockPlan = false
racing()
frame(0.1)
check(routeState.pitPlan.tires == false and routeState.pitPlan.repair == false,
  'unlocked: the driver\'s own plan is back')
RM.setPitService('repair', true)

-- ===========================================================================
-- 6d. The fuel limit: a stop fills to that many liters, every fuel tank together
-- ===========================================================================
-- Liters are the game's own unit for a fuel tank (its capacity); 60 L here.
RM.setPitService('tires', false)
RM.setPitService('repair', false)
RM.setPitService('fuel', true)
tanks.mainTank.capacity = 60
RULE.fuelLimit = 30
racing()
frame(0.1)
setLevel('mainTank', 0.25)   -- 15 L
intoStall()
check(noticeHas('PIT STOP: FUEL 4.5s (TO 30L)') ~= nil, '15 L put in, a quarter of the tank: 2 s + 10 s x 0.25')
frame(0.1)
check(near(level('mainTank'), 0.5), 'the tank holds 30 L, not 60')
t = held()
check(t > 4.4 and t < 4.9, 'held for the fuel put in (' .. t .. ' s)')

-- Over the limit already: nothing goes in, and nothing is taken out.
setLevel('mainTank', 0.75)   -- 45 L
intoStall()
check(noticeHas('PIT STOP: FUEL LIMIT 30L') ~= nil, 'a car over the limit is told so')
frame(0.1)
check(near(level('mainTank'), 0.75), 'and keeps what it came in with')
t = held()
check(t < 1.3, 'held only the shortest stop (' .. t .. ' s)')

-- Two tanks and a battery: the tanks together to the limit, each by the same
-- share of its room; the battery is not fuel and charges to full.
tanks.auxTank = storage('auxTank', 'fuelTank', 0)
tanks.auxTank.energyCapacity, tanks.auxTank.capacity = 500, 30
tanks.battery = storage('battery', 'electricBattery', 0.5)
RULE.fuelLimit = 45
racing()
frame(0.1)
setLevel('mainTank', 0.25)   -- 15 L + 0 L of 90 L: 30 L of the 75 L room goes in
intoStall()
check(noticeHas('PIT STOP: FUEL 6.0s (TO 45L)') ~= nil, '1000 J of 2500 put in: 2 s + 10 s x 0.4')
frame(0.1)
check(near(level('mainTank'), 0.55) and near(level('auxTank'), 0.4), 'each tank 40% of its room: 33 L + 12 L')
check(near(level('battery'), 1), 'the battery charged to full')
held()
tanks.auxTank, tanks.battery = nil, nil

-- A limit over what the car holds: every tank full, as without one.
RULE.fuelLimit = 200
racing()
frame(0.1)
setLevel('mainTank', 0.5)
intoStall()
check(noticeHas('PIT STOP: FUEL 7.0s') ~= nil and noticeHas('(TO ') == nil, 'filled, and no limit told')
frame(0.1)
check(near(level('mainTank'), 1), 'to full')
held()

-- With a repair: the reset's starting fuel (54 L) does not stay, the limit does.
RULE.fuelLimit = 30
racing()
frame(0.1)
RM.setPitService('repair', true)
setLevel('mainTank', 0.25)
intoStall()
check(noticeHas('PIT STOP: REPAIR 5s + FUEL 4.5s (TO 30L)') ~= nil, 'the repair and the fuel to the limit')
frames(0.3)
check(near(level('mainTank'), 0.5), 'the tank at 30 L after the reset')
held()
frames(1.0)
check(near(level('mainTank'), 0.5), 'and still at 30 L once released')

-- No fresh read: the read at the stop leaves the tank alone, and its answer
-- fills to the limit.
RM.setPitService('repair', false)
setLevel('mainTank', 0.25)
veh.x, veh.y = 0, 0
frames(9.0)
local mute2 = vmEnv.obj.queueGameEngineLua
vmEnv.obj.queueGameEngineLua = function () end
frames(3.0)
clearLog()
veh.x, veh.y = 50, 0
frame(0.1)
vmEnv.obj.queueGameEngineLua = mute2
frame(0.1)
check(near(level('mainTank'), 0.25), 'the read itself does not fill the tank under a limit')
check(noticeHas('PIT STOP: FUEL 4.5s (TO 30L)') ~= nil, 'timed once the car answers')
frame(0.1)
check(near(level('mainTank'), 0.5), 'and filled to the limit')
held()
RULE.fuelLimit = 0
racing()
frame(0.1)

-- ===========================================================================
-- 6e. Fuel to: how full the driver has a stop leave the car
-- ===========================================================================
-- The key: round the steps, and fuel in the plan.
RM.setPitService('fuel', false)
clearLog()
local steps = {}
for _ = 1, 4 do
  RM.setPitFuelTo()
  steps[#steps + 1] = tostring(routeState.pitPlan.fuelTo)
end
check(table.concat(steps, ' ') == '75 50 25 100', 'a key steps round 75, 50, 25 and 100 (' .. table.concat(steps, ' ') .. ')')
check(routeState.pitPlan.fuel == true, 'and turns fuel on')
check(noticeHas('PIT PLAN: FUEL (TO 50%)') ~= nil, 'the driver is told the percent')
check(notices[#notices].msg == 'PIT PLAN: FUEL', 'and nothing extra for a full tank')
RM.setPitFuelTo(50)
check(routeState.pitPlan.fuelTo == 50, 'a step can be asked for by name')

setLevel('mainTank', 0.25)   -- 60 L tank, 15 L in it
intoStall()
check(noticeHas('PIT STOP: FUEL 4.5s (TO 50%)') ~= nil, 'a quarter of the tank put in: 2 s + 10 s x 0.25')
frame(0.1)
check(near(level('mainTank'), 0.5), 'filled to half')
-- Changed while held: this stop keeps its own.
RM.setPitFuelTo(100)
RM.setPitFuelTo(50)
t = held()
check(t > 4.4 and t < 4.9, 'held for the fuel put in (' .. t .. ' s)')
check(near(level('mainTank'), 0.5), 'and left at half')

-- More than that on board: kept, and nothing charged.
setLevel('mainTank', 0.7)
intoStall()
check(noticeHas('PIT STOP: NO FUEL NEEDED (TO 50%)') ~= nil, 'a car over the percent is told so')
frame(0.1)
check(near(level('mainTank'), 0.7), 'and keeps what it came in with')
t = held()
check(t < 1.3, 'held only the shortest stop (' .. t .. ' s)')

-- With a repair: not the reset's starting fuel (90%), over or under.
RM.setPitService('repair', true)
setLevel('mainTank', 0.25)
intoStall()
check(noticeHas('PIT STOP: REPAIR 5s + FUEL 4.5s (TO 50%)') ~= nil, 'the repair and the fuel to the percent')
held()
frames(1.0)
check(near(level('mainTank'), 0.5), 'at half after the reset (' .. level('mainTank') .. ')')
setLevel('mainTank', 0.7)
intoStall()
held()
frames(1.0)
check(near(level('mainTank'), 0.7), 'a car over it leaves with its own fuel (' .. level('mainTank') .. ')')
RM.setPitService('repair', false)

-- Race control's limit and the driver's percent: the lower one.
RULE.fuelLimit = 24
racing()
frame(0.1)
setLevel('mainTank', 0.2)
intoStall()
check(noticeHas('PIT STOP: FUEL 4.0s (TO 24L)') ~= nil, 'the limit under the percent stops the fill')
frame(0.1)
check(near(level('mainTank'), 0.4), 'at 24 L')
held()
RULE.fuelLimit = 45
racing()
frame(0.1)
setLevel('mainTank', 0.2)
intoStall()
check(noticeHas('PIT STOP: FUEL 5.0s (TO 50%)') ~= nil, 'the percent under the limit does')
frame(0.1)
check(near(level('mainTank'), 0.5), 'at half, 30 L')
held()
RULE.fuelLimit = 0

-- Two tanks count together, and a battery charges to the same percent.
tanks.auxTank = storage('auxTank', 'fuelTank', 0)
tanks.auxTank.energyCapacity, tanks.auxTank.capacity = 500, 30
tanks.battery = storage('battery', 'electricBattery', 0.3)
racing()
frame(0.1)
setLevel('mainTank', 0.25)   -- 15 L of 90: 30 L of the 75 L room to reach 45
intoStall()
check(noticeHas('PIT STOP: FUEL 4.8s (TO 50%)') ~= nil, '700 J of 2500 put in: 2 s + 10 s x 0.28')
frame(0.1)
check(near(level('mainTank'), 0.55) and near(level('auxTank'), 0.4), 'the tanks together at half: 33 L + 12 L')
check(near(level('battery'), 0.5), 'the battery at half')
held()
setLevel('battery', 0.8)
intoStall()
held()
check(near(level('battery'), 0.8), 'a battery over it keeps its charge')
tanks.auxTank, tanks.battery = nil, nil

-- No fresh read: the read does not fill the tank, its answer does, to half.
-- Under a repair that read is the starting fuel: to half still.
for _, repair in ipairs({ false, true }) do
  RM.setPitService('repair', repair)
  setLevel('mainTank', 0.25)
  veh.x, veh.y = 0, 0
  frames(9.0)
  local mute3 = vmEnv.obj.queueGameEngineLua
  vmEnv.obj.queueGameEngineLua = function () end
  frames(3.0)
  clearLog()
  veh.x, veh.y = 50, 0
  frame(0.1)
  vmEnv.obj.queueGameEngineLua = mute3
  frame(0.1)
  check(not near(level('mainTank'), 1), 'the read itself does not fill the tank')
  frame(0.1)
  held()
  frames(1.0)
  check(near(level('mainTank'), 0.5), 'half, read late, repair ' .. tostring(repair) .. ' (' .. level('mainTank') .. ')')
end
RM.setPitService('repair', false)

-- Race control: locked is a full tank, and with fuel off the percent stays.
RULE.lockPlan = true
racing()
frame(0.1)
check(routeState.pitPlan.fuelTo == 100, 'locked: a full tank, whatever was picked')
clearLog()
RM.setPitFuelTo()
check(noticeHas('PIT: STRATEGY LOCKED') ~= nil, 'and the key says why it does nothing')
RULE.lockPlan = false
RULE.allowFuel = false
racing()
frame(0.1)
clearLog()
RM.setPitFuelTo()
check(noticeHas('PIT: FUEL NOT ALLOWED') ~= nil and routeState.pitPlan.fuel ~= true, 'fuel off: refused')
RULE.allowFuel = true
racing()
frame(0.1)
check(routeState.pitPlan.fuelTo == 50, 'and the driver\'s percent is as they left it')
RM.setPitFuelTo(100)
tanks.mainTank.capacity = nil

-- ===========================================================================
-- 7. The keys
-- ===========================================================================
do
  local fh = io.open('lua/ge/extensions/core/input/actions/raceManager.json', 'r')
  local text = fh and fh:read('*a') or ''
  if fh then fh:close() end
  check(text:find("raceManager.setPitService('fuel')", 1, true) ~= nil, 'a key flips fuel')
  check(text:find("raceManager.setPitService('repair')", 1, true) ~= nil, 'one flips repair')
  check(text:find("raceManager.setPitService('tires')", 1, true) ~= nil, 'and one flips tires')
  check(text:find("raceManager.setPitTireSet()", 1, true) ~= nil, 'and one picks the tire set')
  check(text:find("raceManager.setPitFuelTo()", 1, true) ~= nil, 'and one picks how much fuel')
end

print(string.format('pit_service_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
