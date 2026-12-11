-- Headless test for NO REFUEL ON RESET in lua/ge/extensions/raceManager.lua
-- (session.refuel, the server's resetRefuel).
--
-- BeamNG's reset puts the tanks back to the car's starting fuel. With the
-- rule off, a reset in a session must not refuel: the client reads the car's
-- tanks while a session runs and puts the last read back after a reset of
-- ours. A refill nobody reported (a read that landed after the reset) is put
-- back the same way; regen braking's trickle is not. With the rule on, or
-- outside a session, the reset is BeamNG's own.
--
-- The vehicle VM is simulated as in tests/pit_service_test.lua.
--
-- Run from the repo root: lua5.3 tests/reset_refuel_test.lua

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
local function session(phase, refuel)
  handlers['RM_Update']({ rmProtocol = 2, raceTime = 0, phase = phase, maxResets = -1,
    totalLaps = 3, drivers = {}, resetRefuel = refuel })
end
local function fuelSets()
  local n = 0
  for _, cmd in ipairs(vmQueue) do
    if cmd:find('setRemainingRatio(rmR)', 1, true) then n = n + 1 end
  end
  return n
end
-- A reset of our car, as the game does one: the tanks back to the start, and
-- the hook a frame later.
local function reset()
  vmReset()
  frames(2.0)
end

-- A two-gate circuit, no pit stalls.
RM.setEditorTarget('main')
veh.x, veh.y = 0, 200; RM.editorAdd()
veh.x, veh.y = 0, 400; RM.editorAdd()
veh.x, veh.y = 0, 0

-- ===========================================================================
-- 1. THE RULE ON (as shipped, and an older server): BeamNG's reset refuels
-- ===========================================================================
session('racing', nil)
frames(1.0)
setLevel('mainTank', 0.4)
frames(1.0)
reset()
check(near(level('mainTank'), 0.9), 'with refuel on a reset puts the starting fuel back in (got '
  .. level('mainTank') .. ')')

-- ===========================================================================
-- 2. THE RULE OFF: the fuel the car had goes back in
-- ===========================================================================
session('racing', false)
setLevel('mainTank', 0.4)
frames(1.0)
reset()
check(near(level('mainTank'), 0.4), 'with refuel off a reset keeps the fuel the car had (got '
  .. level('mainTank') .. ')')
check(near(level('air'), 1), 'and an air tank is left alone')
-- The car burns fuel, and the next reset keeps what is left.
setLevel('mainTank', 0.3)
frames(1.0)
reset()
check(near(level('mainTank'), 0.3), 'every reset keeps the fuel there was (got ' .. level('mainTank') .. ')')
-- Put back as the hook arrives, not on the next read: two frames.
vmReset()
frame(0.05); frame(0.05)
check(near(level('mainTank'), 0.3), 'the fuel goes back as the reset is reported (got '
  .. level('mainTank') .. ')')
frames(2.0)
-- Reset twice in quick succession: still no refill.
vmReset()
frames(0.3)
vmReset()
frames(2.0)
check(near(level('mainTank'), 0.3), 'two resets close together keep it too (got ' .. level('mainTank') .. ')')

-- ===========================================================================
-- 3. A REFILL NOBODY REPORTED, AND REGEN
-- ===========================================================================
-- The tanks refilled without the hook (the read landed after the reset).
setLevel('mainTank', 0.9)
frames(2.0)
check(near(level('mainTank'), 0.3), 'a refill outside the pits is put back (got ' .. level('mainTank') .. ')')
-- Regen braking puts a little back: kept.
setLevel('mainTank', 0.31)
frames(1.0)
check(near(level('mainTank'), 0.31), 'a trickle back (regen) is left alone (got ' .. level('mainTank') .. ')')
frames(1.0)
check(fuelSets() == 0, 'and nothing is sent once the car is settled')

-- ===========================================================================
-- 4. OUTSIDE A SESSION: BeamNG's own reset again
-- ===========================================================================
session('finished', false)
frames(1.0)
setLevel('mainTank', 0.2)
frames(1.0)
reset()
check(near(level('mainTank'), 0.9), 'between sessions a reset refuels (got ' .. level('mainTank') .. ')')

print(string.format('reset_refuel_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
