-- Headless test for TIRE WEAR: the vehicle extension
-- (lua/vehicle/extensions/raceManager/tireWear.lua), its client side
-- (lua/ge/extensions/raceManager/tires.lua), and pit stops that change a set
-- of tires.
--
-- A tire wears with the slip energy it puts into the road and loses grip as
-- it does: its tread nodes' friction is scaled, the way the game scales it for
-- a flat. The server's switch is on or off for everyone and applies whenever
-- it is on, in and out of sessions. Only the driver's OWN car carries the
-- extension: a remote BeamMP car is never sent anything.
--
-- With wear on, a pit stop changes the chosen tires where the car stands,
-- each tire charged; a flat still needs the reset, and is changed and charged
-- too. Fresh tires at a session start, and on a reset outside a session.
--
-- The vehicle VM is simulated: the real extension runs in it, queued
-- commands run a frame later, and what it queues for the game engine after.
--
-- Run from the repo root: lua5.3 tests/tire_wear_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end
local function near(a, b, eps) return type(a) == 'number' and math.abs(a - b) < (eps or 1e-3) end

-- vec3, for both sides.
local V = {}
V.__index = V
local function vec3(x, y, z)
  if type(x) == 'table' then return setmetatable({ x = x.x or 0, y = x.y or 0, z = x.z or 0 }, V) end
  return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, V)
end
V.__add = function (a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
V.__sub = function (a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
V.__mul = function (a, s) return vec3(a.x * s, a.y * s, a.z * s) end
function V:dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
function V:length() return math.sqrt(self:dot(self)) end
function V:normalized()
  local l = self:length()
  return l > 0 and self * (1 / l) or vec3()
end
_G.vec3 = vec3

-- ---------------------------------------------------------------------------
-- The vehicle VM
-- ---------------------------------------------------------------------------
-- A car whose front is -y and whose left is +x, as its ref nodes say, with
-- wheels named A to D so only the geometry can sort them: A front left, B
-- front right, C rear left, D rear right. Each tire has three tread nodes,
-- friction 1.2 and sliding 1.0.
local FRICTION, SLIDING = 1.2, 1.0
local function newCar(names, noRef)
  local nodes = {
    [0] = { pos = { x = 0, y = 0, z = 0.5 } },
    [1] = { pos = { x = 0, y = 1, z = 0.5 } },
    [2] = { pos = { x = 1, y = 0, z = 0.5 } },
  }
  local spec = { { 0.8, -1.4 }, { -0.8, -1.4 }, { 0.8, 1.4 }, { -0.8, 1.4 } }
  local list = {}
  for i, s in ipairs(spec) do
    local n1, n2 = 10 * i, 10 * i + 1
    nodes[n1] = { pos = { x = s[1] - 0.1, y = s[2], z = 0.3 } }
    nodes[n2] = { pos = { x = s[1] + 0.1, y = s[2], z = 0.3 } }
    local tread = {}
    for k = 1, 3 do
      local cid = 100 * i + k
      nodes[cid] = { pos = { x = s[1], y = s[2], z = 0 }, frictionCoef = FRICTION, slidingFrictionCoef = SLIDING }
      tread[#tread + 1] = cid
    end
    list[i - 1] = { name = names[i], cid = i - 1, node1 = n1, node2 = n2, treadNodes = tread, slipEnergy = 0 }
  end
  local data = { nodes = nodes }
  if not noRef then data.refNodes = { [0] = { ref = 0, back = 1, left = 2, up = 0 } } end
  return data, list
end

local function newVM(id, names, noRef)
  local vm = { id = id, friction = {}, ge = {}, ext = nil }
  local data, list = newCar(names or { 'A', 'B', 'C', 'D' }, noRef)
  vm.data, vm.wheels = data, { wheels = list }
  vm.env = setmetatable({
    v = { data = data },
    wheels = vm.wheels,
    objectId = id,
    vec3 = vec3,
    obj = {
      getID = function () return id end,
      setNodeFrictionSlidingCoefs = function (_, n, f, s) vm.friction[n] = { f, s } end,
      queueGameEngineLua = function (_, code) vm.ge[#vm.ge + 1] = code end,
    },
  }, { __index = _G })
  vm.env.extensions = {
    load = function (name)
      assert(name == 'raceManager_tireWear', 'loads ' .. tostring(name))
      if vm.env[name] then return end
      local m = assert(loadfile('lua/vehicle/extensions/raceManager/tireWear.lua', 't', vm.env))()
      vm.env[name], vm.ext = m, m
      vm.loads = (vm.loads or 0) + 1
      m.onExtensionLoaded()
    end,
    unload = function (name)
      local m = vm.env[name]
      if not m then return end
      m.onExtensionUnloaded()
      vm.env[name], vm.ext = nil, nil
    end,
  }
  return vm
end

-- The grip written on wheel i's tread (0 based), nil if never written.
local function grip(vm, i)
  local f = vm.friction[100 * (i + 1) + 1]
  return f and type(f[1]) == 'number' and f[1] / FRICTION or nil
end
local function gfx(vm, seconds)
  for _ = 1, math.floor(seconds / 0.1 + 0.5) do
    if vm.ext then vm.ext.updateGFX(0.1) end
  end
end
-- The last report the car queued: { on, [name] = { w, f, l, r, d } }.
local function lastReport(vm)
  local got
  local env = setmetatable({ raceManager = {
    onTireWear = function (id, on, list)
      got = { id = id, on = on, n = #list }
      for _, w in ipairs(list) do got[w.n] = w end
    end,
    onTireHello = function () end,
  } }, { __index = _G })
  for _, code in ipairs(vm.ge) do assert(load(code, 'ge', 't', env))() end
  vm.ge = {}
  return got
end

-- ===========================================================================
-- 1. The vehicle extension on its own
-- ===========================================================================
do
  local vm = newVM(7)
  vm.env.extensions.load('raceManager_tireWear')
  check(vm.ext ~= nil, 'the extension loads into the car')
  check(vm.ge[1] and vm.ge[1]:find('raceManager.onTireHello(7)', 1, true) ~= nil,
    'and says hello to the game engine, so the rules come back')
  vm.ge = {}
  gfx(vm, 0.5)
  check(next(vm.friction) == nil and #vm.ge == 0, 'with the rules off it writes and reports nothing')

  vm.ext.setRules({ wear = true, rate = 100, grip = 0.85 })
  gfx(vm, 0.1)
  check(near(grip(vm, 0), 1) and near(grip(vm, 3), 1), 'on: every tread written at full grip')
  local r = lastReport(vm)
  check(r and r.on == true and r.n == 4 and r.id == 7, 'and reported: four tires')
  check(r and r.A.f and r.A.l and not r.A.r, 'A is front left, from the ref nodes')
  check(r and r.B.f and r.B.r and not r.B.l, 'B front right')
  check(r and not r.C.f and r.C.l, 'C rear left')
  check(r and not r.D.f and r.D.r, 'D rear right')

  -- 13.3 MJ a second of slip: half worn in half a second at 100%.
  vm.wheels.wheels[0].slipEnergy = 13.3e6
  gfx(vm, 0.5)
  check(near(grip(vm, 0), 1 - 0.15 * 0.5), 'a worked tire loses grip as it wears (' .. tostring(grip(vm, 0)) .. ')')
  check(near(vm.friction[102][2], SLIDING * 0.925), 'sliding friction with it')
  check(near(grip(vm, 1), 1), 'an idle tire keeps its grip')
  vm.wheels.wheels[0].slipEnergy = 0
  vm.ge = {}
  gfx(vm, 0.6)
  r = lastReport(vm)
  check(r and near(r.A.w, 0.5, 1e-3) and near(r.B.w, 0), 'the wear is reported per tire')

  -- Twice the rate: worn out in half a second, and no further.
  vm.ext.setRules({ wear = true, rate = 200, grip = 0.85 })
  vm.wheels.wheels[1].slipEnergy = 13.3e6
  gfx(vm, 0.8)
  vm.wheels.wheels[1].slipEnergy = 0
  check(near(grip(vm, 1), 0.85), 'at 200% a tire wears twice as fast, down to the worn grip')
  gfx(vm, 0.6)
  r = lastReport(vm)
  check(r and near(r.B.w, 1), 'and stops at worn out')

  -- A flat: the game cut its grip, which is left alone.
  vm.wheels.wheels[2].isTireDeflated = true
  vm.friction[301] = { 'game' }
  vm.wheels.wheels[2].slipEnergy = 13.3e6
  gfx(vm, 0.5)
  vm.wheels.wheels[2].slipEnergy = 0
  check(vm.friction[301][1] == 'game', 'a flat tire is not written over')
  r = lastReport(vm)
  check(r and r.C.d == true and near(r.C.w, 0), 'it is reported flat, and does not wear')

  -- A reset puts the original friction back: grip is written again.
  vm.friction = {}
  vm.wheels.wheels[2].isTireDeflated = false
  vm.ext.onReset()
  gfx(vm, 0.1)
  check(near(grip(vm, 0), 0.925) and near(grip(vm, 1), 0.85) and near(grip(vm, 2), 1),
    'after a reset the worn grip is written again')

  vm.ext.fit({ 'A' })
  gfx(vm, 0.1)
  check(near(grip(vm, 0), 1) and near(grip(vm, 1), 0.85), 'a fitted tire is fresh, the others keep their wear')
  vm.ext.restore({ A = { 0.4 }, B = { 2 } })
  gfx(vm, 0.1)
  check(near(grip(vm, 0), 1 - 0.15 * 0.4) and near(grip(vm, 1), 0.85), 'wear is restored by name, at most worn out')
  vm.ext.fit(nil)
  gfx(vm, 0.1)
  check(near(grip(vm, 0), 1) and near(grip(vm, 1), 1), 'fit with no list: all four fresh')

  vm.ext.restore({ A = { 1 } })
  gfx(vm, 0.1)
  vm.ext.setRules({})
  vm.ge = {}
  gfx(vm, 1.0)
  check(near(grip(vm, 0), 1) and #vm.ge == 0, 'off: full grip back, nothing reported')
  vm.ext.setRules({ wear = true, rate = 100, grip = 0.85 })
  gfx(vm, 0.1)
  check(near(grip(vm, 0), 1), 'and on again from fresh tires')

  vm.ext.restore({ D = { 1 } })
  gfx(vm, 0.1)
  check(near(grip(vm, 3), 0.85), 'worn')
  vm.env.extensions.unload('raceManager_tireWear')
  check(near(grip(vm, 3), 1), 'unloading the extension gives the grip back')

  -- A car with no ref nodes sorts its wheels by name.
  local named = newVM(9, { 'FL', 'FR', 'RL', 'RR' }, true)
  named.env.extensions.load('raceManager_tireWear')
  named.ge = {}
  named.ext.setRules({ wear = true, rate = 100, grip = 0.85 })
  gfx(named, 0.1)
  r = lastReport(named)
  check(r and r.FL.f and r.FL.l and r.RR.r and not r.RR.f, 'no ref nodes: front and side from the names')
end

-- ===========================================================================
-- 1a. Flat when worn out
-- ===========================================================================
do
  local vm = newVM(8)
  local deflated, sets = {}, true
  vm.env.beamstate = { deflateTire = function (cid)
    deflated[#deflated + 1] = cid
    if sets then vm.wheels.wheels[cid].isTireDeflated = true end
  end }
  vm.env.extensions.load('raceManager_tireWear')
  vm.ext.setRules({ wear = true, rate = 100, grip = 0.85 })
  vm.ext.restore({ A = { 1 } })
  gfx(vm, 0.5)
  check(#deflated == 0 and near(grip(vm, 0), 0.85), 'flat off: a worn-out tire runs on at the worn grip')

  vm.ext.setRules({ wear = true, rate = 100, grip = 0.85, flat = true })
  vm.ge = {}
  gfx(vm, 0.5)
  check(#deflated == 1 and deflated[1] == 0, 'flat on: the worn-out tire is deflated by the game, once')
  local r = lastReport(vm)
  check(r and r.A.d == true and near(r.A.w, 1), 'and reported flat and worn out')
  check(near(grip(vm, 1), 1), 'the others keep their grip')

  -- A reset that keeps the wear (a session) puts it back up: flat again.
  vm.wheels.wheels[0].isTireDeflated = false
  vm.ext.onReset()
  gfx(vm, 0.1)
  check(#deflated == 2, 'a reset that keeps the wear: flat again at once')

  -- A pit stop: new tire, then the reset that fixes the flat.
  vm.ext.fit({ 'A' })
  vm.wheels.wheels[0].isTireDeflated = false
  vm.ext.onReset()
  gfx(vm, 0.5)
  check(#deflated == 2 and near(grip(vm, 0), 1), 'a new tire stays up, at full grip')

  -- A slow puncture finishes on its own.
  vm.wheels.wheels[1].isPunctured = true
  vm.ext.restore({ B = { 1 } })
  gfx(vm, 0.5)
  check(#deflated == 2, 'a punctured tire is left to the game')

  -- A deflate that did not mark the tire is not repeated every frame.
  sets = false
  vm.ext.restore({ C = { 1 } })
  gfx(vm, 1.0)
  check(#deflated == 3 and deflated[3] == 2, 'one deflate per tire until a reset or a new tire')
end

-- ===========================================================================
-- 1b. Warm-up in the vehicle extension
-- ===========================================================================
do
  local vm = newVM(11)
  vm.env.extensions.load('raceManager_tireWear')
  vm.ge = {}
  vm.ext.setRules({ warm = true, warmRate = 100, cold = 0.9 })
  gfx(vm, 0.1)
  check(near(grip(vm, 0), 0.9) and near(grip(vm, 3), 0.9), 'warm-up on: cold tires have the cold grip')
  local r = lastReport(vm)
  check(r and r.on == true and near(r.A.h, 0) and near(r.A.w, 0), 'reported cold, unworn')

  -- 300 kJ of slip takes a tire to working heat at 100%.
  vm.wheels.wheels[0].slipEnergy = 3e5
  gfx(vm, 1.0)
  vm.wheels.wheels[0].slipEnergy = 0
  check(near(grip(vm, 0), 1, 0.005), 'slip warms a tire to full grip (' .. tostring(grip(vm, 0)) .. ')')
  check(near(grip(vm, 1), 0.9), 'a tire not worked stays cold')
  check(vm.friction[102] and near(vm.friction[102][2], SLIDING, 0.005), 'sliding friction with it')
  gfx(vm, 0.5)
  r = lastReport(vm)
  check(r and near(r.A.h, 1, 0.01) and near(r.A.w, 0), 'the heat is reported, and warm-up alone wears nothing')

  -- Rolling under load warms slowly: 4 kN at 30 m/s.
  local b = vm.wheels.wheels[1]
  b.angularVelocity, b.radius, b.downForce = 100, 0.3, 4000
  gfx(vm, 10.0)
  r = lastReport(vm)
  check(r and r.B.h > 0.03 and r.B.h < 0.1, 'rolling under load warms a tire slowly (' .. tostring(r and r.B.h) .. ')')
  b.angularVelocity, b.downForce = 0, 0

  -- Standing, a tire cools: about a quarter of its heat in 100 s.
  vm.ge = {}
  gfx(vm, 100.0)
  r = lastReport(vm)
  check(r and r.A.h > 0.7 and r.A.h < 0.85, 'a standing tire cools (' .. tostring(r and r.A.h) .. ')')
  check(grip(vm, 0) < 0.99 and grip(vm, 0) > 0.96, 'and loses some grip with it')

  -- Hot is capped, and grip stops at full.
  vm.wheels.wheels[2].slipEnergy = 3e6
  gfx(vm, 2.0)
  vm.wheels.wheels[2].slipEnergy = 0
  gfx(vm, 0.5)
  r = lastReport(vm)
  check(r and near(r.C.h, 1.5, 0.01) and near(grip(vm, 2), 1), 'heat stops at 1.5, grip at full')

  -- Twice the rate warms twice as fast.
  vm.ext.setRules({ warm = true, warmRate = 200, cold = 0.9 })
  vm.ext.fit({ 'D' })
  vm.wheels.wheels[3].slipEnergy = 3e5
  gfx(vm, 0.5)
  vm.wheels.wheels[3].slipEnergy = 0
  check(near(grip(vm, 3), 1, 0.005), 'at 200% half the slip warms a tire')

  vm.ext.fit({ 'A' })
  gfx(vm, 0.1)
  check(near(grip(vm, 0), 0.9) and near(grip(vm, 2), 1), 'a fitted tire is cold, the others keep their heat')
  vm.ext.restore({ A = { 0, 1 } })
  gfx(vm, 0.1)
  check(near(grip(vm, 0), 1, 0.005), 'heat is restored by name')

  -- Wear and warm-up together multiply.
  vm.ext.setRules({ wear = true, rate = 100, grip = 0.8, warm = true, warmRate = 100, cold = 0.9 })
  vm.ext.restore({ B = { 0.5, 0 } })
  gfx(vm, 0.1)
  check(near(grip(vm, 1), 0.9 * 0.9), 'a half-worn cold tire: both cuts (' .. tostring(grip(vm, 1)) .. ')')

  -- Warm-up off forgets the heat; with wear off too, full grip back.
  vm.ext.setRules({ wear = true, rate = 100, grip = 0.8, warm = false })
  gfx(vm, 0.1)
  check(near(grip(vm, 1), 0.9) and near(grip(vm, 0), 1), 'warm-up off: wear only')
  vm.ext.setRules({ warm = true, warmRate = 100, cold = 0.9 })
  gfx(vm, 0.1)
  check(near(grip(vm, 2), 0.9), 'and on again from cold')
  vm.ext.setRules({})
  vm.ge = {}
  gfx(vm, 1.0)
  check(near(grip(vm, 0), 1) and near(grip(vm, 2), 1) and #vm.ge == 0, 'both off: full grip, nothing reported')
end

-- ===========================================================================
-- 2. The client: own car only, the server's switch, sessions, pit stops
-- ===========================================================================
local sent, notices, routeState, tiresHud = {}, {}, nil, nil
local frozen, repairs, moved = nil, 0, 0
local VEH_ID, REMOTE_ID = 7, 8
local vmQueue, geQueue, remoteCmds = {}, {}, {}
local vm = newVM(VEH_ID)
local allVm = {}

-- A fuel tank, for the pit's read.
local tank = { name = 'mainTank', type = 'fuelTank', energyCapacity = 1000, storedEnergy = 900,
  setRemainingRatio = function (self, r) self.storedEnergy = 1000 * r end }
local beamstate = { damage = 0 }
vm.env.energyStorage = { getStorages = function () return { mainTank = tank } end }
vm.env.beamstate = beamstate

local function vmReset()
  tank.storedEnergy = 900
  beamstate.damage = 0
  for i = 0, 3 do vm.wheels.wheels[i].isTireDeflated = false end
  vm.friction = {}
  if vm.ext then vm.ext.onReset() end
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
function veh:queueLuaCommand(cmd) vmQueue[#vmQueue + 1] = cmd; allVm[#allVm + 1] = cmd end
function veh:setMeshAlpha() end
function veh:getSpawnWorldOOBB() return nil end

-- A rival's car: it is in this game too, and must never be sent anything.
local remote = { id = REMOTE_ID, x = 500, y = 500, z = 0 }
function remote:getID() return self.id end
function remote:getPosition() return { x = self.x, y = self.y, z = self.z } end
function remote:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
function remote:getDirectionVector() return { x = 0, y = 1, z = 0 } end
function remote:getVelocity() return { x = 0, y = 0, z = 0 } end
function remote:getJBeamFilename() return 'etk800' end
function remote:queueLuaCommand(cmd) remoteCmds[#remoteCmds + 1] = cmd end
function remote:setMeshAlpha() end
function remote:getSpawnWorldOOBB() return nil end

getPlayerVehicle = function () return veh end
be = { getPlayerVehicle = function () return veh end, enterVehicle = function () end }
getAllVehicles = function () return { veh, remote } end
getObjectByID = function (id)
  if id == VEH_ID then return veh end
  if id == REMOTE_ID then return remote end
end
MPVehicleGE = {
  isOwn = function (id) return id == VEH_ID end,
  getVehicles = function ()
    return { { ownerID = 1, gameVehicleID = VEH_ID }, { ownerID = 2, gameVehicleID = REMOTE_ID } }
  end,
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
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
log = function () end
guihooks = { trigger = function (e, p)
  if e == 'RaceManagerRoute' then routeState = p end
  if e == 'RaceManagerNotice' then notices[#notices + 1] = p end
  if e == 'RaceManagerTires' then tiresHud = p end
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

-- One frame: the car runs what was queued last frame and its own update, the
-- game engine what the car queued, then the extension.
local function frame(step)
  local q = vmQueue
  vmQueue = {}
  for _, cmd in ipairs(q) do
    if cmd == 'recovery.recoverInPlace()' then
      repairs = repairs + 1
      vmReset()
    elseif cmd:find('energyStorage', 1, true) or cmd:find('raceManager_tireWear', 1, true) then
      assert(load(cmd, 'vm', 't', vm.env))()
    end
  end
  if vm.ext then vm.ext.updateGFX(step) end
  for _, code in ipairs(vm.ge) do geQueue[#geQueue + 1] = code end
  vm.ge = {}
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
local function hudWear(name)
  for _, w in ipairs(tiresHud and tiresHud.wheels or {}) do
    if w.name == name then return w.wear end
  end
end
local function slip(a, b, c, d)
  local s = { a, b, c, d }
  for i = 0, 3 do vm.wheels.wheels[i].slipEnergy = s[i + 1] or 0 end
end

-- 1.33 MJ a second of slip: a tenth of a tire a second at 100%.
local SLIP = 1.33e6
-- A tire 1.5 s.
local RULE = { required = 0, missed = 'dsq', seconds = 30, active = 0, wrongStall = 0,
  repair = 5, tires = 1.5, tireSet = 5, fuel = 2, fuelTank = 10 }
local function update(phase, wear)
  handlers['RM_Update']({ rmProtocol = 2, raceTime = 0, phase = phase, maxResets = -1,
    totalLaps = 3, drivers = {}, pitStopRule = RULE, tireWear = wear })
end
local WEAR_ON = { on = true, rate = 100, grip = 85 }
local WEAR_OFF = { on = false, rate = 100, grip = 85 }

-- A two-gate circuit with one pit stall at (50, 0).
RM.setEditorTarget('main')
veh.x, veh.y = 0, 200; RM.editorAdd()
veh.x, veh.y = 0, 400; RM.editorAdd()
RM.setEditorTarget('pit')
veh.x, veh.y = 50, 0; RM.editorAdd()
RM.setEditorTarget('main')
veh.x, veh.y = 0, 0

local function intoStall()
  veh.x, veh.y = 0, 0
  frames(9.0)
  clearLog()
  moved = 0
  veh.x, veh.y = 50, 0
  frame(0.1)
end
local function held()
  local t = 0.1
  while frozen == true and t < 60 do frame(0.1); t = t + 0.1 end
  frame(0.1)
  return t
end
local function sentToCar(text)
  for _, c in ipairs(allVm) do if c:find(text, 1, true) then return true end end
  return false
end

-- Off as shipped: nothing goes to the car.
update('waiting', WEAR_OFF)
frames(3.0)
check(vm.ext == nil and not sentToCar('raceManager_tireWear'), 'wear off: the car is never sent the extension')

-- On, outside any session: our car carries it, the HUD shows four tires.
update('waiting', WEAR_ON)
frames(1.5)
check(vm.ext ~= nil and vm.loads == 1, 'wear on: our own car loads the extension, once')
check(tiresHud and tiresHud.on == true and #tiresHud.wheels == 4, 'the HUD shows our four tires')
check(tiresHud and tiresHud.wheels[1].name == 'A' and tiresHud.wheels[2].name == 'B'
  and tiresHud.wheels[3].name == 'C', 'front left first, then front right, then the rears')
frames(5.0)
check(vm.loads == 1, 'and is not loaded again while it reports')

-- Wear in free roam: the fronts are worked.
slip(SLIP, SLIP)
frames(3.0)
slip()
frames(0.6)
check(near(hudWear('A'), 0.3, 0.02) and near(hudWear('C'), 0), 'the fronts wear in free roam (' .. tostring(hudWear('A')) .. ')')
check(near(grip(vm, 0), 1 - 0.15 * 0.3, 0.01), 'and lose grip')
check(tiresHud and near(tiresHud.wheels[1].grip, 1 - 0.15 * hudWear('A'), 1e-3) and near(tiresHud.wheels[3].grip, 1),
  'the HUD is sent each tire\'s grip')
check(tiresHud and tiresHud.pit == 'all', 'and the next stop changes all four: the full service is the default')
tiresHud = nil
RM.tiresResend()
check(tiresHud and tiresHud.on == true and #tiresHud.wheels == 4, 'the Tires app asks, and is sent the tires at once')

-- A reset outside a session is a fresh car, tires included.
vmReset()
frames(1.5)
check(near(grip(vm, 0), 1) and near(hudWear('A'), 0), 'a reset outside a session fits fresh tires')

-- A session starting fits fresh tires.
slip(SLIP)
frames(2.0)
slip()
frames(0.6)
check(hudWear('A') and hudWear('A') > 0.1, 'worn again before the session')
update('racing', WEAR_ON)
frames(1.0)
check(near(grip(vm, 0), 1) and near(hudWear('A'), 0), 'the session start fits fresh tires')

-- In a session wear carries through a reset.
slip(SLIP, SLIP, SLIP, SLIP)
frames(5.0)
slip()
frames(0.6)
local wornA = hudWear('A')
check(near(wornA, 0.5, 0.02), 'worn in the race (' .. tostring(wornA) .. ')')
vmReset()
frames(1.0)
check(near(grip(vm, 0), 1 - 0.15 * wornA, 0.01) and near(hudWear('A'), wornA, 0.01),
  'a reset in a session keeps the wear, and writes it again')

-- A vehicle reload drops the extension: it is loaded again and its wear restored.
vm.env.raceManager_tireWear, vm.ext = nil, nil
vm.friction = {}
frames(5.0)
check(vm.ext ~= nil and vm.loads == 2, 'after a reload the extension is loaded again')
check(near(grip(vm, 0), 1 - 0.15 * wornA, 0.01), 'with the wear the car had (' .. tostring(grip(vm, 0)) .. ')')

-- ---------------------------------------------------------------------------
-- Pit stops with wear on
-- ---------------------------------------------------------------------------
RM.setPitService('fuel', false)
RM.setPitService('repair', false)
RM.setPitTireSet('front')
check(routeState.pitPlan.tireSet == 'front' and routeState.pitPlan.tires == true,
  'picking a set puts tires in the plan')
check(noticeHas('PIT PLAN: TIRES (FRONTS)') ~= nil, 'and the driver is told it')
check(tiresHud and tiresHud.pit == 'front', 'the HUD is told the next stop changes the fronts')
local before = repairs
intoStall()
check(frozen == true and repairs == before and moved == 0, 'fronts changed where the car stands: no reset')
check(noticeHas('PIT STOP: TIRES 3s (FRONTS)') ~= nil, 'two tires at 1.5 s')
local p = lastSent('RM_PitStop')
check(p and p.tires == 2 and p.repair == nil, 'the server is told two tires')
frame(0.1)
check(near(grip(vm, 0), 1) and near(grip(vm, 1), 1), 'the fronts are fresh')
check(near(grip(vm, 2), 1 - 0.15 * wornA, 0.01), 'the rears keep their wear')
local t = held()
check(t > 2.9 and t < 3.4, 'held for two tires (' .. t .. ' s)')
frames(0.6)
check(near(hudWear('A'), 0) and hudWear('C') > 0.4, 'and the HUD shows it')

-- A flat needs the reset: the rears and the flat are changed and charged.
RM.setPitTireSet('rear')
vm.wheels.wheels[0].isTireDeflated = true
beamstate.damage = 1000
slip(0, SLIP)
frames(1.0)
slip()
before = repairs
intoStall()
check(moved == 1, 'a flat: the stop is the reset')
check(noticeHas('PIT STOP: TIRES 4.5s (REARS + 1 FLAT)') ~= nil, 'the rears and the flat, 1.5 s each')
check(noticeHas('REPAIR') == nil, 'a flat is not damage')
frame(0.1)
check(repairs == before + 1, 'the reset fixes the flat')
t = held()
check(t > 4.4 and t < 4.9, 'held for three tires (' .. t .. ' s)')
frames(0.6)
check(near(hudWear('A'), 0) and near(hudWear('C'), 0) and near(hudWear('D'), 0), 'the flat and the rears are fresh')
check(hudWear('B') and hudWear('B') > 0.05, 'the other front keeps its wear')
check(p and lastSent('RM_PitStop').tires == 3, 'the server is told three tires')

-- The set goes round: rear, left, right, each corner, all, front.
local order = {}
for _ = 1, 7 do
  RM.setPitTireSet()
  order[#order + 1] = routeState.pitPlan.tireSet
end
check(table.concat(order, ' ') == 'left right fl fr rl rr all', 'single tires allowed: pairs, corners, all ('
  .. table.concat(order, ' ') .. ')')
RM.setPitTireSet()
check(routeState.pitPlan.tireSet == 'front', 'and the fronts again')
RM.setPitTireSet('all')
intoStall()
check(moved == 0 and noticeHas('PIT STOP: TIRES 5s (ALL 4)') ~= nil, 'all four in place: the set time')
held()

-- One tire, a tire's time.
RM.setPitTireSet('rl')
check(noticeHas('PIT PLAN: TIRES (REAR LEFT)') ~= nil, 'a single tire picked')
intoStall()
check(moved == 0 and noticeHas('PIT STOP: TIRES 1.5s (REAR LEFT)') ~= nil, 'one tire, 1.5 s')
held()

-- Pairs only: the corners drop out of the round, and a corner picked is all four.
RULE.tireChange = 'pair'
update('racing', WEAR_ON)
frame(0.1)
order = {}
for _ = 1, 5 do
  RM.setPitTireSet()
  order[#order + 1] = routeState.pitPlan.tireSet
end
check(table.concat(order, ' ') == 'all front rear left right', 'pairs: no corners in the round ('
  .. table.concat(order, ' ') .. ')')
RM.setPitTireSet('fl')
check(routeState.pitPlan.tireSet == 'all', 'a corner asked for under pairs goes to the next allowed')

-- Whole sets only: always all four, at the set time.
RULE.tireChange = 'set'
update('racing', WEAR_ON)
frame(0.1)
RM.setPitTireSet('front')
check(routeState.pitPlan.tireSet == 'all', 'whole sets: a pair is not offered')
intoStall()
check(noticeHas('PIT STOP: TIRES 5s (ALL 4)') ~= nil, 'whole sets: all four at the set time')
held()
RULE.tireChange = 'single'
update('racing', WEAR_ON)
frame(0.1)

-- Services race control has off are refused and not done.
RULE.allowFuel = false
update('racing', WEAR_ON)
frame(0.1)
clearLog()
RM.setPitService('fuel', true)
check(noticeHas('PIT: FUEL NOT ALLOWED') ~= nil, 'fuel off: the driver is told')
check(routeState.pitPlan.fuel ~= true, 'and the plan does not show it')
RULE.allowFuel = true
update('racing', WEAR_ON)
frame(0.1)

-- Repairs off: nothing resets, a flat in the set stays and is not charged.
RULE.allowRepair = false
update('racing', WEAR_ON)
frame(0.1)
clearLog()
RM.setPitService('repair', true)
check(noticeHas('PIT: REPAIR NOT ALLOWED') ~= nil, 'repairs off: the driver is told')
RM.setPitTireSet('front')
vm.wheels.wheels[1].isTireDeflated = true
beamstate.damage = 1000
frames(1.0)
before = repairs
intoStall()
check(moved == 0, 'repairs off: no reset, even with a flat and damage')
check(noticeHas('PIT STOP: TIRES 1.5s (FRONTS, 1 FLAT LEFT: NO REPAIRS)') ~= nil, 'the good front changed, the flat left')
held()
check(repairs == before, 'and the car is not repaired')
vmReset()
frames(1.0)
RULE.allowRepair = true
update('racing', WEAR_ON)
frame(0.1)
RM.setPitTireSet('all')

-- Off from the server: unloaded, grip back, the HUD off.
slip(SLIP)
frames(2.0)
slip()
frames(0.6)
update('racing', WEAR_OFF)
frames(0.5)
check(vm.ext == nil, 'wear off: the extension is unloaded')
check(near(grip(vm, 0), 1), 'and the grip given back')
check(tiresHud and tiresHud.on == false, 'the HUD goes off')

-- Wear off, a tire stop is the reset, every tire charged.
before = repairs
intoStall()
check(moved == 1 and noticeHas('PIT STOP: TIRES 5s (ALL 4)') ~= nil, 'wear off: the reset, a whole set')
held()

-- Wear off and repairs off: no tires to offer.
RULE.allowRepair = false
update('racing', WEAR_OFF)
frame(0.1)
clearLog()
RM.setPitService('tires', true)
check(noticeHas('PIT: TIRES NOT ALLOWED') ~= nil, 'wear and repairs off: tires refused')
RULE.allowRepair = true
update('racing', WEAR_OFF)
frame(0.1)
RM.setPitService('tires', true)
check(tiresHud and tiresHud.on == false, 'wear off: the HUD is off')
RM.setPitService('tires', false)

-- Warm-up alone puts the extension in the car, and fresh tires are cold.
update('waiting', { on = false, rate = 100, grip = 85, warmup = true, warmRate = 100, coldGrip = 90 })
frames(1.5)
check(vm.ext ~= nil, 'warm-up alone loads the extension')
check(tiresHud and tiresHud.on == true and tiresHud.warm == true and tiresHud.wear == false,
  'the HUD shows heat, not wear')
frames(0.5)
check(near(grip(vm, 0), 0.9), 'the tires start cold')
slip(3e5)
frames(1.0)
slip()
frames(0.6)
local hA
for _, w in ipairs(tiresHud.wheels) do if w.name == 'A' then hA = w.heat end end
check(hA and hA > 0.9, 'a worked tire warms, and the HUD shows it (' .. tostring(hA) .. ')')
vmReset()
frames(1.5)
check(near(grip(vm, 0), 0.9), 'a reset outside a session: cold tires again')
update('waiting', WEAR_OFF)
frames(0.5)
check(vm.ext == nil, 'both off: unloaded')

-- The driver's own switch: off for their car between events, where race
-- control allows it. Any event puts the server's rules back on.
local WEAR_FREE = { on = true, rate = 100, grip = 85, optOut = true }
RM.setTiresOff(true)
update('waiting', WEAR_ON)
frames(1.5)
check(vm.ext ~= nil, 'not allowed: the switch does nothing')
check(tiresHud and tiresHud.canOff == false, 'and the panel offers no switch')
update('waiting', WEAR_FREE)
frames(1.0)
check(vm.ext == nil, 'allowed: off for this driver between events')
check(tiresHud and tiresHud.canOff == true and tiresHud.off == true and tiresHud.on == false,
  'the panel offers the switch, set')
update('racing', WEAR_FREE)
frames(1.5)
check(vm.ext ~= nil and hudWear('A') ~= nil and near(hudWear('A'), 0), 'a session puts it back on, with fresh tires')
check(tiresHud and tiresHud.canOff == false, 'and takes the switch away')
update('finished', WEAR_FREE)
frames(1.0)
check(vm.ext == nil, 'the session over: off again for this driver')
RM.setTiresOff(false)
frames(1.5)
check(vm.ext ~= nil and tiresHud and tiresHud.canOff == true and tiresHud.off == false,
  'switched back on: the car carries it again')
update('waiting', WEAR_OFF)
frames(0.5)
check(vm.ext == nil, 'both off again')

-- Leaving the server takes wear off with it.
update('waiting', WEAR_ON)
frames(1.5)
check(vm.ext ~= nil, 'on again')
RM.onServerLeave()
frames(0.5)
check(vm.ext == nil, 'leaving the server unloads it')

-- Flat when worn out: the server's switch reaches the car.
update('waiting', { on = true, rate = 100, grip = 85, flat = true })
frames(1.5)
local flatRule = false
beamstate.deflateTire = function (cid)
  flatRule = true
  vm.wheels.wheels[cid].isTireDeflated = true
end
vm.ext.restore({ B = { 1 } })
frames(0.5)
check(flatRule and tiresHud and (function ()
  for _, w in ipairs(tiresHud.wheels) do if w.name == 'B' then return w.flat end end
end)() == true, 'flat on: a worn-out tire goes flat, and the HUD says so')
beamstate.deflateTire = nil
update('waiting', WEAR_OFF)
frames(0.5)

local toRival = false
for _, c in ipairs(remoteCmds) do toRival = toRival or c:find('tireWear', 1, true) ~= nil end
check(not toRival, 'a rival\'s car was never sent anything about tire wear')

-- ===========================================================================
-- 3. Packaging and keys
-- ===========================================================================
do
  local fh = io.open('tools/deploy.py', 'r')
  local text = fh and fh:read('*a') or ''
  if fh then fh:close() end
  check(text:find("'lua/vehicle/extensions/raceManager'", 1, true) ~= nil,
    'the vehicle extension is in the client zip')
  fh = io.open('.github/workflows/package.yml', 'r')
  text = fh and fh:read('*a') or ''
  if fh then fh:close() end
  check(text:find('lua/vehicle/extensions/raceManager/tireWear.lua', 1, true) ~= nil
    and text:find('lua/ge/extensions/raceManager/tires.lua', 1, true) ~= nil,
    'and the release checks both files by name')
end

print(string.format('tire_wear_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
