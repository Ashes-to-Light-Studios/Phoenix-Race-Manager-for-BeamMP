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
package.path = 'lua/vehicle/?.lua;' .. package.path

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
    list[i - 1] = { name = names[i], cid = i - 1, node1 = n1, node2 = n2, treadNodes = tread, slipEnergy = 0,
      downForce = 4000 }
  end
  local data = { nodes = nodes }
  if not noRef then data.refNodes = { [0] = { ref = 0, back = 1, left = 2, up = 0 } } end
  return data, list
end

local function newVM(id, names, noRef)
  -- air: C. lean: wheel -> degrees of camber.
  local vm = { id = id, friction = {}, ge = {}, ext = nil, air = 20, lean = {} }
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
      getEnvTemperature = function () return vm.air + 273.15 end,
      getDirectionVectorUpXYZ = function () return 0, 0, 1 end,
      getNodePosition = function (_, n)
        local at = vm.data.nodes[n].pos
        if n > 100 then return vec3(at.x, at.y, at.z + (vm.torn or 0)) end
        local wheel = math.floor(n / 10) - 1
        -- Negative camber lifts the outer end of the hub.
        local rise = 0.1 * math.tan(math.rad(-(vm.lean[wheel] or 0)))
        local outer = (n % 10 == 1) == (vm.data.nodes[10 * (wheel + 1)].pos.x > 0)
        return vec3(at.x, at.y, at.z + (outer and rise or -rise))
      end,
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
-- The last report the car queued: { on, window, [name] = { w, h, f, l, r, d, g, t, o, x } }.
local function lastReport(vm)
  local got
  local env = setmetatable({ raceManager = {
    onTireWear = function (id, on, list, window)
      got = { id = id, on = on, n = #list, window = window }
      for _, w in ipairs(list) do got[w.n] = w end
    end,
    onTireHello = function () end,
    onTireLog = function (_, ok, path) vm.logged = { ok = ok, path = path } end,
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

  -- The tire torn off its hub, then the whole wheel broken off.
  check(r and r.C.g == false and r.A.g == false, 'a flat still on its hub is not gone')
  vm.wheels.wheels[2].radius, vm.torn = 0.3, -2
  gfx(vm, 0.6)
  r = lastReport(vm)
  check(r and r.C.g == true and r.A.g == false, 'its tread off the hub, it is gone')
  vm.torn, vm.wheels.wheels[2].radius = nil, nil
  vm.wheels.wheels[3].isBroken = true
  gfx(vm, 0.6)
  r = lastReport(vm)
  check(r and r.D.g == true and r.D.d == false and r.C.g == false, 'a wheel broken off is gone, flat or not')
  vm.wheels.wheels[3].isBroken = false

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

  -- A reset that keeps the wear (a session) puts it back up: flat again, but
  -- not before a fit sent with the reset could land.
  vm.wheels.wheels[0].isTireDeflated = false
  vm.ext.onReset()
  gfx(vm, 0.2)
  check(#deflated == 1, 'a reset: held up for a moment, for new tires on their way')
  gfx(vm, 0.5)
  check(#deflated == 2, 'a reset that keeps the wear: flat again')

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

  check(r and r.A.t and near(r.A.t[1], 20, 0.3) and near(r.A.t[4], 20, 0.3), 'fresh tires are at the air\'s temperature')
  check(r and r.window and r.window.lo == 85 and r.window.hi == 105 and near(r.window.air, 20),
    'the report says the window they are judged by')

  -- Slip: the tread first, all of it, then the core.
  vm.wheels.wheels[0].slipEnergy = 1.2e6
  gfx(vm, 1.0)
  vm.wheels.wheels[0].slipEnergy = 0
  r = (function () vm.ext.report() return lastReport(vm) end)()
  check(r and near(r.A.t[1], r.A.t[3], 0.5) and r.A.t[2] > r.A.t[4] + 40, 'slip heats the tread ahead of the core')
  check(r and r.A.h > 0.75 and near(grip(vm, 0), 0.9 + 0.1 * math.min(r.A.h, 1), 0.006),
    'and gives grip by the heat reported (' .. tostring(grip(vm, 0)) .. ')')
  check(near(grip(vm, 1), 0.9), 'a tire not worked stays cold')
  check(vm.friction[102] and near(vm.friction[102][2] / SLIDING, grip(vm, 0)), 'sliding friction with it')
  check(r and near(r.A.w, 0), 'warm-up alone wears nothing')

  -- Rolling under load warms slowly, from the core: 4 kN at 30 m/s.
  local b = vm.wheels.wheels[1]
  b.angularVelocity, b.radius, b.downForce = 100, 0.3, 4000
  gfx(vm, 10.0)
  r = lastReport(vm)
  check(r and r.B.h > 0.01 and r.B.h < 0.1 and r.B.t[4] > r.B.t[2],
    'rolling under load warms a tire slowly, from the core (' .. tostring(r and r.B.h) .. ')')
  b.angularVelocity = 0

  -- Standing, a tire cools.
  local was = r.A.h
  gfx(vm, 100.0)
  r = lastReport(vm)
  check(r and r.A.h < was * 0.8 and r.A.h > was * 0.4, 'a standing tire cools (' .. tostring(r and r.A.h) .. ')')

  -- Heat stops, and grip at full.
  vm.wheels.wheels[2].slipEnergy = 3e6
  gfx(vm, 2.0)
  vm.wheels.wheels[2].slipEnergy = 0
  r = lastReport(vm)
  check(r and r.C.t[1] <= 250 and r.C.h > 1 and near(grip(vm, 2), 1), 'heat stops at 250 C, grip at full')

  -- Twice the rate is twice the slip heat.
  vm.ext.setRules({ warm = true, warmRate = 200, cold = 0.9 })
  vm.ext.fit({ 'D' })
  vm.wheels.wheels[3].slipEnergy = 1e5
  gfx(vm, 0.5)
  vm.wheels.wheels[3].slipEnergy = 0
  vm.ext.report()
  local double = lastReport(vm).D.t[2] - 20
  vm.ext.setRules({ warm = true, warmRate = 100, cold = 0.9 })
  vm.ext.fit({ 'D' })
  vm.wheels.wheels[3].slipEnergy = 1e5
  gfx(vm, 0.5)
  vm.wheels.wheels[3].slipEnergy = 0
  vm.ext.report()
  local single = lastReport(vm).D.t[2] - 20
  check(single > 5 and near(double / single, 2, 0.05), 'at 200% slip heats twice as much (' .. double / single .. ')')

  vm.ext.fit({ 'A' })
  gfx(vm, 0.1)
  check(near(grip(vm, 0), 0.9) and near(grip(vm, 2), 1), 'a fitted tire is cold, the others keep their heat')
  vm.ext.restore({ A = { 0, 90, 92, 94, 96 } })
  gfx(vm, 0.1)
  vm.ext.report()
  r = lastReport(vm)
  check(near(grip(vm, 0), 1, 0.005) and near(r.A.t[1], 90, 1) and near(r.A.t[3], 94, 1) and near(r.A.t[4], 96, 1),
    'temperatures are restored by name and zone')
  vm.air = -12
  vm.ext.fit(nil)
  gfx(vm, 0.1)
  vm.ext.report()
  r = lastReport(vm)
  check(near(r.B.t[1], -12, 0.5) and near(r.B.h, 0) and near(r.window.air, -12), 'a cold day: fresh tires at that')
  vm.air = 20
  vm.ext.fit(nil)

  -- Wear and warm-up together multiply.
  vm.ext.setRules({ wear = true, rate = 100, grip = 0.8, warm = true, warmRate = 100, cold = 0.9 })
  vm.ext.restore({ B = { 0.5 } })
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
-- 1c. Which zone works, the brakes, the details and the log
-- ===========================================================================
do
  local vm = newVM(12)
  vm.env.extensions.load('raceManager_tireWear')
  local W = vm.wheels.wheels
  local RULES = { wear = true, rate = 100, grip = 0.85, warm = true, warmRate = 100, cold = 0.9 }
  local function now() vm.ext.report() return lastReport(vm) end
  local function drive(seconds, slip)
    for i = 0, 3 do
      W[i].slipEnergy, W[i].angularVelocity, W[i].radius = slip, 100, 0.3
      W[i].downForce = W[i].downForce or 4000
    end
    gfx(vm, seconds)
  end

  vm.ext.setRules(RULES)
  for i = 0, 3 do vm.lean[i] = -3 end
  drive(20, 6000)
  local r = now()
  for _, n in ipairs({ 'A', 'B', 'C', 'D' }) do
    check(r[n].t[1] > r[n].t[2] and r[n].t[2] > r[n].t[3],
      'negative camber: the inner zone hottest on ' .. n .. ', whichever side it is')
  end

  -- A right-hander: the left tires carry the car.
  vm.ext.fit(nil)
  for i = 0, 3 do vm.lean[i] = 0 end
  W[0].downForce, W[2].downForce, W[1].downForce, W[3].downForce = 6000, 6000, 2000, 2000
  drive(20, 6000)
  r = now()
  check(r.A.t[3] > r.A.t[1] and r.C.t[3] > r.C.t[1], 'a corner works the outer zone of the outside tires')
  check(r.B.t[1] > r.B.t[3], 'and the inner of the inside ones')

  -- Brakes: only with the rule, only on a car that has the temperatures.
  for i = 0, 3 do W[i].downForce = 4000 end
  W[0].brakeCoreTemperature, W[0].brakeSurfaceTemperature = 450, 600
  vm.ext.fit(nil)
  drive(60, 0)
  r = now()
  check(near(r.A.t[4], r.B.t[4], 0.1), 'brake heat off: a hot brake changes nothing')
  RULES.brakeHeat = true
  vm.ext.setRules(RULES)
  vm.ext.fit(nil)
  drive(60, 0)
  r = now()
  check(r.A.t[4] > r.B.t[4] + 5, 'brake heat on: it warms the core (' .. r.A.t[4] - r.B.t[4] .. ')')
  check(r.A.t[1] > r.A.t[3], 'and the inner zone a little')
  W[0].brakeCoreTemperature, W[0].brakeSurfaceTemperature = 0 / 0, nil
  W[1].slipEnergy, W[1].downForce = 0 / 0, 0 / 0
  gfx(vm, 1.0)
  r = now()
  check(r.A.t[4] == r.A.t[4] and r.B.t[1] == r.B.t[1] and grip(vm, 1) == grip(vm, 1), 'nonsense from the game: still a number')
  W[0].brakeCoreTemperature, W[1].downForce = 450, 4000

  -- The details, only for a driver who asked.
  local KEPT = require('extensions/raceManager/tireThermals').kept(5000, 4000)
  check(r.A.x == nil, 'no details unasked')
  vm.ext.setDetails(true)
  for i = 0, 3 do vm.lean[i] = -2 end
  drive(0.1, 5000)
  vm.ge = {}
  drive(0.5, 5000)
  r = lastReport(vm)
  local x = r and r.A.x
  check(x and near(x.c, -2, 0.02) and near(x.q, 4000) and near(x.v, 30) and x.b == 450 and near(x.s, 0),
    'details: camber, load, speed, brake, transfer')
  check(r and r.B.x and near(r.B.x.c, -2, 0.02) and r.B.x.b == nil, 'the other side too, and no brake where there is none')
  check(x and near(x.gw * x.gt, grip(vm, 0), 0.006), 'and the two factors of the grip')
  check(x and #x.p == 24 and near(x.p[1] + x.p[2] + x.p[3] + x.p[4], KEPT, 3), 'the mean W of every flow: the slip heat the tire keeps')
  check(x and near(x.p[8], 2400, 1) and x.p[12] > 500 and x.p[13] < 0, 'flex, the brake, and the air taking heat')
  vm.ext.setDetails(false)
  check(now().A.x == nil, 'off again')

  -- The log.
  local files, broken = {}, false
  vm.env.io = { open = function (path)
    if path:find('nowhere', 1, true) then return nil end
    local f = { path = path, text = '', open = true }
    files[#files + 1] = f
    function f:write(t) if broken then error('disk full') end self.text = self.text .. t end
    function f:flush() end
    function f:close() self.open = false end
    return f
  end }
  vm.ext.setLog('logs/one.csv')
  lastReport(vm)
  check(vm.logged and vm.logged.ok == true and vm.logged.path == 'logs/one.csv', 'the log: the game engine is told it opened')
  drive(3.0, 5000)
  vm.ext.setLog(nil)
  check(files[1] and files[1].open == false, 'stopped: the file is closed')
  local rows = {}
  for line in files[1].text:gmatch('[^\n]+') do
    local cells = {}
    for c in (line .. ','):gmatch('([^,]*),') do cells[#cells + 1] = c end
    rows[#rows + 1] = cells
  end
  check(#rows == 1 + 4 * 30, 'a row a tire, ten times a second (' .. #rows .. ')')
  local same, head = true, {}
  for i, n in ipairs(rows[1]) do head[n] = i end
  for _, c in ipairs(rows) do same = same and #c == #rows[1] end
  check(same, 'every row as wide as the heading')
  local last = {}
  for _, c in ipairs(rows) do if c[head.tire] == 'A' then last = c end end
  check(near(tonumber(last[head.slip_W]), 5000, 1) and near(tonumber(last[head.kept_W]), KEPT, 3) and near(tonumber(last[head.load_N]), 4000)
    and near(tonumber(last[head.camber_deg]), -2, 0.02) and near(tonumber(last[head.brake_C]), 450)
    and near(tonumber(last[head.time_s]), 3.0, 0.02), 'with what the tire was doing')
  r = now()
  check(near(tonumber(last[head.core_C]), r.A.t[4], 0.2) and near(tonumber(last[head.wear]), r.A.w, 1e-3)
    and near(tonumber(last[head.grip]), grip(vm, 0), 0.006), 'and its temperatures, wear and grip')
  check(near(last[head.grip_wear] * last[head.grip_heat], tonumber(last[head.grip]), 1e-3)
    and tonumber(last[head.cooling_pct]) == 100, 'what wear and heat each leave of it, and stock cooling')
  gfx(vm, 0)
  vm.ext.setLog('logs/two.csv')
  gfx(vm, 0)
  for _ = 1, 50 do vm.ext.updateGFX(0) end
  drive(0.5, 5000)
  vm.ext.setLog(nil)
  local _, lines = files[2].text:gsub('\n', '')
  check(lines == 1 + 4 * 5, 'paused: no rows (' .. lines .. ')')
  vm.ext.setLog('nowhere/x.csv')
  lastReport(vm)
  check(vm.logged.ok == false, 'a file that cannot be opened is reported')
  vm.ext.setLog('logs/three.csv')
  lastReport(vm)
  broken = true
  drive(3.0, 5000)
  lastReport(vm)
  check(vm.logged.ok == false and near(grip(vm, 3), grip(vm, 3)), 'and one that stops taking rows, with the car driving on')
  broken = false
  vm.ext.setLog('logs/four.csv')
  drive(0.5, 5000)
  vm.env.extensions.unload('raceManager_tireWear')
  check(files[#files].open == false and files[#files].text:find('\nA?[%d.]+,') ~= nil, 'unloading writes the rest and closes it')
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
check(tiresHud and tiresHud.on == true and #tiresHud.wheels == 4, 'the Tire Wear app asks, and is sent the tires at once')

-- A reset outside a session is a fresh car, tires included.
vmReset()
frames(1.5)
check(near(grip(vm, 0), 1) and near(hudWear('A'), 0), 'a reset outside a session fits fresh tires')

-- A worn-out flat too: the car must not flatten it again before the new tires
-- arrive.
do
  beamstate.deflateTire = function (cid) vm.wheels.wheels[cid].isTireDeflated = true end
  update('waiting', { on = true, rate = 100, grip = 85, flat = true })
  frames(0.5)
  vm.ext.restore({ B = { 1 } })
  frames(1.0)
  check(tiresHud.wheels[2].name == 'B' and tiresHud.wheels[2].flat == true, 'worn out and flat outside a session')
  vmReset()
  frames(3.0)
  check(tiresHud.wheels[2].flat == false and near(hudWear('B'), 0) and near(grip(vm, 1), 1),
    'a reset there is a fresh tire that stays up')
  beamstate.deflateTire = nil
  update('waiting', WEAR_ON)
  frames(0.5)
end

-- AUTO PRACTICE IS NO PRACTICE: it is on whenever a circuit is loaded, so a
-- reset there is still outside a session.
do
  local function auto(now)
    handlers['RM_Update']({ rmProtocol = 2, raceTime = 0, phase = 'waiting', maxResets = -1,
      totalLaps = 3, drivers = {}, pitStopRule = RULE, tireWear = WEAR_ON, autoPracticeNow = now })
  end
  RM.setEditorOpen(false)
  auto(true)
  frames(0.5)
  check(routeState.practice == true and routeState.practiceAuto == true, 'auto practice is timing this circuit')
  slip(SLIP)
  frames(3.0)
  slip()
  frames(0.6)
  check(hudWear('A') > 0.2, 'worn under auto practice')
  vmReset()
  frames(1.5)
  check(near(grip(vm, 0), 1) and near(hudWear('A'), 0), 'a reset under auto practice fits fresh tires')
  -- And a reload.
  slip(SLIP)
  frames(3.0)
  slip()
  frames(0.6)
  vm.env.raceManager_tireWear, vm.ext = nil, nil
  vm.friction = {}
  frames(5.0)
  check(vm.ext ~= nil and near(hudWear('A'), 0), 'and so does a vehicle reload')
  auto(false)
  frames(0.5)
  check(routeState.practice ~= true, 'auto practice off again')
end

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
local loads = vm.loads
vm.env.raceManager_tireWear, vm.ext = nil, nil
vm.friction = {}
frames(5.0)
check(vm.ext ~= nil and vm.loads == loads + 1, 'after a reload the extension is loaded again')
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

-- RESETS IN A SESSION FIT FRESH TIRES, with race control's tireResetFresh: the
-- driver's own, allowed resets and a reload. Not a reset the mod did.
do
  local FRESH = { on = true, rate = 100, grip = 85, resetFresh = true }
  local function rule(resets)
    handlers['RM_Update']({ rmProtocol = 2, raceTime = 0, phase = 'racing', maxResets = resets,
      totalLaps = 3, drivers = {}, pitStopRule = RULE, tireWear = FRESH })
  end
  local function work()
    vm.ext.fit(nil)
    slip(SLIP, SLIP, SLIP, SLIP)
    frames(4.0)
    slip()
    frames(0.6)
    return hudWear('A')
  end
  veh.x, veh.y = 0, 0
  rule(-1)
  frames(9.0)
  check(work() > 0.3, 'worn in the race')
  check(tiresHud.features and tiresHud.features.resetFresh == true, 'the HUD is told resets fit fresh tires')
  vmReset()
  frames(1.5)
  check(near(grip(vm, 0), 1) and near(hudWear('A'), 0) and near(hudWear('D'), 0),
    'resetFresh on: a reset in a session fits fresh tires')

  local kept = work()
  rule(0)
  frames(0.2)
  vmReset()
  frames(1.5)
  check(near(hudWear('A'), kept, 0.01), 'a reset refused past the allowance fits none')
  rule(-1)
  frames(0.2)

  RM.setPitService('tires', false)
  RM.setPitService('fuel', false)
  RM.setPitService('repair', true)
  local was = repairs
  intoStall()
  held()
  check(repairs == was + 1 and near(hudWear('A'), kept, 0.01), 'a Repair stop is a reset of ours: the tires stay')
  RM.setPitService('tires', true)
  RM.setPitService('repair', false)

  veh.x, veh.y = 0, 0
  frames(1.0)
  vm.env.raceManager_tireWear, vm.ext = nil, nil
  vm.friction = {}
  RM.onVehicleSpawned(VEH_ID)
  frames(5.0)
  check(vm.ext ~= nil and near(hudWear('A'), 0) and near(grip(vm, 0), 1), 'a vehicle reload fits fresh tires')
  update('racing', WEAR_ON)
  frames(0.5)
  check(tiresHud.features.resetFresh == false, 'off again')
end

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
slip(1.5e6)
frames(1.0)
slip()
frames(0.6)
local function hudTire(name)
  for _, w in ipairs(tiresHud.wheels) do if w.name == name then return w end end
end
local hA = hudTire('A')
check(hA and hA.heat > 0.7 and hA.temp and #hA.temp == 5 and hA.temp[2] > 80 and hA.temp[4] < hA.temp[2],
  'a worked tire warms, and the HUD shows its zones (' .. tostring(hA and hA.heat) .. ')')
check(hA and hA.window and hA.window.lo == 85 and near(hA.window.air, tiresHud.window.air) and hA.gone == false,
  'each against its own window')
check(tiresHud.window and tiresHud.window.lo == 85 and tiresHud.window.hi == 105, 'against the window')
check(hA and near(hA.grip, grip(vm, 0), 0.006), 'the HUD\'s grip is the car\'s')
vm.wheels.wheels[0].isBroken = true
frames(0.6)
check(hudTire('A').gone == true and hudTire('B').gone == false, 'a lost tire reaches the HUD as gone')
vm.wheels.wheels[0].isBroken = false
frames(0.6)
vmReset()
frames(1.5)
check(near(grip(vm, 0), 0.9), 'a reset outside a session: cold tires again')

-- In a session the temperatures come through a reset and a reload, by zone.
update('racing', { on = false, warmup = true, warmRate = 100, coldGrip = 90 })
frames(1.5)
slip(1.5e6)
frames(1.0)
slip()
frames(0.6)
local hot = hudTire('A').temp
vmReset()
frames(1.0)
check(near(hudTire('A').temp[4], hot[4], 5) and hudTire('A').temp[2] > 45, 'a reset in a session keeps the temperatures')
hot = hudTire('A').temp
vm.env.raceManager_tireWear, vm.ext = nil, nil
vm.friction = {}
frames(5.0)
check(vm.ext ~= nil and near(hudTire('A').temp[4], hot[4], 4) and hudTire('A').temp[2] > 45,
  'and so does a reload (' .. hudTire('A').temp[2] .. ', was ' .. hot[2] .. ')')

-- The wear by zone too.
update('racing', { on = true, rate = 100, grip = 85, warmup = true, warmRate = 100, coldGrip = 90 })
frames(1.5)
vm.lean[0] = -4
slip(1.33e6)
frames(1.0)
slip()
frames(0.6)
local worn = hudTire('A').zones
check(worn and worn[1] > worn[3] + 0.01, 'the HUD shows the inner zone worn most')
vmReset()
frames(1.0)
check(near(hudTire('A').zones[1], worn[1], 1e-3), 'a reset in a session keeps the wear by zone')
vm.env.raceManager_tireWear, vm.ext = nil, nil
frames(5.0)
check(vm.ext ~= nil and near(hudTire('A').zones[1], worn[1], 1e-3) and near(hudTire('A').zones[3], worn[3], 1e-3),
  'and so does a reload')
vm.lean[0] = nil

-- Overheated, the HUD's grip is still the car's.
update('racing', { on = true, rate = 100, grip = 85, warmup = true, warmRate = 100, coldGrip = 90, overheat = true, hotGrip = 70 })
frames(1.0)
vm.ext.restore({ A = { 0.5, 128, 128, 128, 128 }, B = { 0.5, 190, 190, 190, 190 } })
frames(0.6)
hA = hudTire('A')
check(hA.grip < 0.87 and near(hA.grip, grip(vm, 0), 0.008) and near(hudTire('B').grip, grip(vm, 1), 0.008)
  and hudTire('B').grip < 0.67, 'overheated, the HUD\'s grip is the car\'s (' .. hA.grip .. ', ' .. tostring(grip(vm, 0)) .. ')')
update('racing', { on = false, warmup = true, warmRate = 100, coldGrip = 90 })
frames(1.5)

-- The driver's details and log: their own car, and theirs to see.
check(hudTire('A').detail == nil and tiresHud.details == false and tiresHud.logging == false, 'neither is on unasked')
RM.setTireDetails(true)
frames(1.0)
check(tiresHud.details == true and hudTire('A').detail and hudTire('A').detail.gt, 'details reach the HUD')
local opened, real = {}, nil
vm.env.io = { open = function (path)
  opened[#opened + 1] = path
  return real or { write = function () end, flush = function () end, close = function () opened.closed = path end }
end }
RM.setTireLog(true)
frames(1.0)
check(#opened == 1 and opened[1]:find('^settings/raceManager/tirelogs/tires_[%d_-]+%.csv$') ~= nil,
  'the log opens a file of its own in the user folder (' .. tostring(opened[1]) .. ')')
check(tiresHud.logging == true and tiresHud.logFile == opened[1], 'and the panel is told which')
RM.setTireDetails(false)
frames(1.0)
check(#opened == 1 and tiresHud.details == false and hudTire('A').detail == nil, 'details off: the log goes on in the same file')
RM.setTireDetails(true)
vm.env.raceManager_tireWear, vm.ext = nil, nil
frames(5.0)
check(#opened == 2 and hudTire('A').detail ~= nil, 'a reload: the details again, and another file')
RM.setTireLog(false)
frames(1.0)
check(opened.closed == opened[2] and tiresHud.logging == false and tiresHud.logFile == nil, 'log off: closed')
real = { write = function () error('full') end, close = function () end }
notices = {}
RM.setTireLog(true)
frames(1.0)
check(tiresHud.logging == false and noticeHas('Tire log stopped') ~= nil, 'a file that cannot be written: the driver is told')
vm.env.io = nil
RM.setTireDetails(false)
check(#remoteCmds == 0, 'and nobody else\'s car is ever asked')
update('waiting', { on = false, warmup = true, warmRate = 100, coldGrip = 90 })
frames(0.5)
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
-- The newer features: each reaches the car and the HUD only with what it needs,
-- and the driver's switch takes every one of them off.
do
  local ALL = { on = true, rate = 100, grip = 85, warmup = true, warmRate = 100, coldGrip = 90, optOut = true,
    brakeHeat = true, heatWear = true, overheat = true, hotGrip = 70, brakeCooling = true, resetFresh = true }
  allVm = {}
  update('waiting', ALL)
  frames(1.5)
  check(sentToCar('brakeHeat=true,heatWear=true,overheat=true,hot=0.700'), 'the car is sent all of them')
  local f = tiresHud.features
  check(f.brakeHeat and f.heatWear and f.overheat and f.cooling and f.resetFresh, 'and the HUD')
  ALL.warmup = false
  update('waiting', ALL)
  frames(0.5)
  f = tiresHud.features
  check(not f.brakeHeat and not f.heatWear and not f.overheat and f.cooling, 'without warm-up nothing that needs heat')
  ALL.warmup = true
  update('waiting', ALL)
  RM.setTiresOff(true)
  frames(0.5)
  f = tiresHud.features
  check(vm.ext == nil and not (f.brakeHeat or f.heatWear or f.overheat or f.cooling or f.resetFresh),
    'the driver\'s switch takes every one of them off')
  update('racing', ALL)
  frames(1.0)
  check(vm.ext ~= nil and tiresHud.features.cooling == true, 'and a session puts them back')
  update('waiting', { on = false, rate = 100, grip = 85, brakeCooling = true, optOut = true })
  frames(0.5)
  check(tiresHud.canOff == true and tiresHud.features.cooling == false, 'brake cooling alone has the switch too')
  RM.setTiresOff(false)
  frames(0.5)
  check(tiresHud.features.cooling == true, 'on again')
end

-- The panel's message: only what it names.
do
  clearLog()
  RM.setTireWear({ brakeHeat = true, hotGrip = 70, overheat = false })
  local p = lastSent('RM_SetTireWear')
  check(p and p.brakeHeat == true and p.hotGrip == 70 and p.overheat == false and p.on == nil and p.rate == nil,
    'an admin\'s change sends what it names, and no more')
end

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
    and text:find('lua/vehicle/extensions/raceManager/tireThermals.lua', 1, true) ~= nil
    and text:find('lua/ge/extensions/raceManager/tires.lua', 1, true) ~= nil,
    'and the release checks all three files by name')
end

-- ===========================================================================
-- Surfaces, tire types and lost tires
-- ===========================================================================
do
  local car = newVM(31)
  car.env.extensions.load('raceManager_tireWear')
  car.ext.setRules({ wear = true, rate = 100, grip = 0.85, warm = true, warmRate = 100, cold = 0.9 })
  -- The same slide on asphalt, sand, dirt and a tire in the air; 4 is rubber.
  local on = { { 10, 4 }, { 4, 16 }, { 15, 4 }, { -1, -1 } }
  for i, m in ipairs(on) do
    local wd = car.wheels.wheels[i - 1]
    wd.contactMaterialID1, wd.contactMaterialID2, wd.slipEnergy = m[1], m[2], 1.33e6
  end
  car.wheels.wheels[1].treadCoef, car.wheels.wheels[2].treadCoef = 0.5, 1
  car.ext.setDetails(true)
  car.ge = {}
  gfx(car, 1.1)
  local r = lastReport(car)
  local A, B, C, D = r.A, r.B, r.C, r.D
  check(near(A.w, 0.11, 0.011) and near(D.w, A.w, 1e-6), 'hard ground wears at the full rate')
  check(near(B.w, A.w * 0.5, 1e-3) and near(C.w, A.w * 0.6, 1e-3), 'sand takes half the wear, dirt four tenths')
  check(B.t[2] < A.t[2] - 5 and B.t[2] > 30 and C.t[2] > B.t[2], 'and of the heat, but a slide there still warms a tire')
  check(A.x.m == 'hard' and B.x.m == 'sand' and B.x.k == 0.5 and C.x.m == 'dirt' and D.x.m == 'none',
    'the details name the ground')
  check(A.o[1] == 85 and A.o[2] == 105 and B.o[1] == 72.5 and C.o[1] == 60 and C.o[2] == 80,
    'the window goes by the tread')

  -- The same 60 C: a slick is not there yet, a knobby tire is.
  car.ext.setRules({ warm = true, warmRate = 100, cold = 0.9 })
  for i = 0, 3 do car.wheels.wheels[i].slipEnergy = 0 end
  car.ext.restore({ A = { 0, 62, 62, 62, 62 }, C = { 0, 62, 62, 62, 62 } })
  gfx(car, 0.1)
  check(near(grip(car, 2), 1, 1e-3) and grip(car, 0) < 0.97, 'a knobby tire has its grip where a slick is still cold')
end

-- ===========================================================================
-- Wear by zone, by heat and by rubber
-- ===========================================================================
do
  local car = newVM(32)
  car.env.extensions.load('raceManager_tireWear')
  local function slide(watts, seconds)
    for i = 0, 3 do car.wheels.wheels[i].slipEnergy = watts end
    gfx(car, seconds)
    for i = 0, 3 do car.wheels.wheels[i].slipEnergy = 0 end
    car.ge = {}
    gfx(car, 0.6)
    return lastReport(car)
  end
  car.ext.setRules({ wear = true, rate = 100, grip = 0.85 })
  car.lean[0], car.lean[2] = -4, 4
  local r = slide(1.33e6, 1)
  check(near(r.A.w, 0.1, 1e-3) and near(r.B.w, 0.1, 1e-3) and near(r.C.w, 0.1, 1e-3), 'camber does not change how fast a tire wears')
  check(r.A.u[1] > r.A.u[2] and r.A.u[2] > r.A.u[3] and near(r.B.u[1], r.B.u[3], 1e-3) and r.C.u[3] > r.C.u[1],
    'but where: the inner zone with the top in, the outer with it out')
  check(near((r.A.u[1] + r.A.u[2] + r.A.u[3]) / 3, r.A.w, 1e-3), 'the tire\'s wear is the mean of its zones')
  car.ext.fit({ 'A' })
  car.ge = {}
  gfx(car, 0.6)
  r = lastReport(car)
  check(r.A.u == nil and r.A.w == 0 and r.C.u[3] > 0, 'a new tire is new across')
  car.ext.restore({ A = { 0.3, z = { 0.5, 0.3, 0.1 } }, B = { 0.4 } })
  car.ge = {}
  gfx(car, 0.6)
  r = lastReport(car)
  check(near(r.A.u[1], 0.5) and near(r.A.u[3], 0.1) and near(r.A.w, 0.3) and near(r.B.u[2], 0.4),
    'the zones come back after a reload, evenly where only the tire is known')

  -- Softer rubber.
  car.lean = {}
  car.ext.fit(nil)
  car.wheels.wheels[0].softnessCoef, car.wheels.wheels[1].softnessCoef = 1, 0.4
  r = slide(1.33e6, 1)
  check(near(r.A.w, 0.12, 1e-3) and near(r.B.w, 0.06, 1e-3) and near(r.C.w, 0.1, 1e-3), 'a slick wears faster, a hard tire slower')
  car.wheels.wheels[0].softnessCoef, car.wheels.wheels[1].softnessCoef = nil, nil

  -- Heat: A overheated, B in the window, C cold, the same short slide.
  local temps = { A = { 0, 140, 140, 140, 140 }, B = { 0, 95, 95, 95, 95 }, C = { 0, 20, 20, 20, 20 } }
  for _, on in ipairs({ false, true }) do
    car.ext.setRules({ wear = true, rate = 100, grip = 0.85, warm = true, warmRate = 0, cold = 0.9, heatWear = on })
    car.ext.fit(nil)
    car.ext.restore(temps)
    r = slide(1.33e6, 0.3)
    if on then
      check(r.A.w > 1.8 * r.B.w and r.C.w > r.B.w and r.C.w < 1.2 * r.B.w,
        'heat wear on: an overheated tire wears much faster, a cold one a little')
      check(near(r.B.w, 0.03, 1e-3), 'and one in its window at the plain rate')
    else
      check(near(r.A.w, r.B.w, 1e-4) and near(r.C.w, r.B.w, 1e-4), 'heat wear off: all three the same')
    end
  end
  -- Grip by heat, overheating off and on.
  temps = { A = { 0, 125, 125, 125, 125 }, B = { 0, 95, 95, 95, 95 }, C = { 0, 20, 20, 20, 20 }, D = { 0, 220, 220, 220, 220 } }
  for _, on in ipairs({ false, true }) do
    car.ext.setRules({ warm = true, warmRate = 100, cold = 0.9, overheat = on, hot = 0.8 })
    car.ext.restore(temps)
    gfx(car, 0.1)
    check(near(grip(car, 1), 1) and near(grip(car, 2), 0.9, 0.003), 'full grip in the window, the cold grip cold')
    if on then
      check(near(grip(car, 0), 0.9, 0.004), 'overheating on: half way to the hot grip 20 C over (' .. grip(car, 0) .. ')')
      check(near(grip(car, 3), 0.8, 1e-3), 'and no lower than the hot grip')
    else
      check(near(grip(car, 0), 1) and near(grip(car, 3), 1), 'overheating off: a hot tire keeps its grip')
    end
  end
  car.friction = {}
  car.ext.onReset()
  gfx(car, 0.1)
  check(grip(car, 3) and grip(car, 3) < 0.83, 'after a reset that keeps heat the hot grip is written again')
  gfx(car, 60)
  check(grip(car, 0) > 0.97, 'and it comes back as the tire cools')
  car.ext.setRules({ wear = true, rate = 100, grip = 0.8, warm = true, warmRate = 100, cold = 0.9, overheat = true, hot = 0.8 })
  car.ext.restore({ D = { 1, 220, 220, 220, 220 } })
  gfx(car, 0.1)
  check(near(grip(car, 3), 0.64, 2e-3), 'wear and heat multiply')
  car.ext.fit({ 'D' })
  gfx(car, 0.1)
  check(near(grip(car, 3), 0.9, 2e-3), 'a new tire is cold, not hot')

  -- It needs warm-up.
  car.ext.setRules({ wear = true, rate = 100, grip = 0.85, heatWear = true })
  car.ext.fit(nil)
  r = slide(1.33e6, 0.3)
  check(near(r.A.w, 0.03, 1e-3), 'without warm-up there is no heat to wear by')
end

-- ===========================================================================
-- Brake cooling
-- ===========================================================================
-- The car: the game's airflow figure, front and rear, and nothing else.
do
  local car = newVM(33)
  local ws = car.wheels.wheels
  for i = 0, 3 do
    ws[i].enableBrakeThermals, ws[i].brakeVentingCoef, ws[i].brakeCoreTemperature = true, i < 2 and 1.2 or 0.8, 100 + 100 * i
  end
  local function vents(f, r)
    return near(ws[0].brakeVentingCoef, f) and near(ws[1].brakeVentingCoef, f)
      and near(ws[2].brakeVentingCoef, r) and near(ws[3].brakeVentingCoef, r)
  end
  local function brakeReport()
    car.ge = {}
    gfx(car, 0.6)
    for i = #car.ge, 1, -1 do
      local on, discs = car.ge[i]:match('onTireWear%(33,(%a+),.*}(,?{?[^{}]*}?)%) end$')
      if on then return on, car.ge[i] end
    end
  end
  car.env.extensions.load('raceManager_tireWear')
  car.ext.setRules({})
  check(vents(1.2, 0.8), 'off leaves the brakes alone')
  gfx(car, 2)
  check(brakeReport() == nil, 'and reports nothing')
  car.ext.setRules({ cooling = true, front = 1.5, rear = 0.5 })
  check(vents(1.8, 0.4), 'on scales each end from the car\'s own')
  car.ext.setRules({ cooling = true, front = 0.5, rear = 1 })
  check(vents(0.6, 0.8), 'again from its own, not from the last')
  local on, code = brakeReport()
  check(on == 'true' and code:find('{f=150,r=350}', 1, true), 'the discs at each end are reported, tires off')
  check(next(car.friction) == nil, 'and the tires are not touched')
  car.ext.onReset()
  gfx(car, 1)
  check(vents(0.6, 0.8), 'a reset keeps it')
  car.ext.setRules({ cooling = true, front = 9, rear = -3 })
  check(vents(1.8, 0.4), 'never past 150 and 50%')
  car.ext.setRules({ cooling = true, front = 0 / 0 })
  check(vents(1.2, 0.8), 'nonsense is stock')
  car.ext.setRules({ cooling = false, front = 1.5, rear = 1.5 })
  check(vents(1.2, 0.8), 'off again is stock, whatever the sliders say')
  car.ext.setRules({ wear = true, rate = 100, grip = 0.85, cooling = true, front = 1.5, rear = 1.5 })
  check(vents(1.8, 1.2), 'and it works with wear on')
  ws[2].treadNodes = {}
  car.ext.setRules({ cooling = true, front = 0.5, rear = 1.5 })
  check(vents(0.6, 1.2), 'a wheel with no tire is still cooled')
  car.env.extensions.unload('raceManager_tireWear')
  check(vents(1.2, 0.8), 'unloading gives the car its own back')

  -- No brake temperatures on this car.
  car = newVM(34)
  car.env.extensions.load('raceManager_tireWear')
  car.ext.setRules({ cooling = true, front = 0.5, rear = 1.5 })
  car.ge = {}
  gfx(car, 0.6)
  check(car.wheels.wheels[0].brakeVentingCoef == nil and car.ge[#car.ge]:find('{f=nil,r=nil}', 1, true),
    'a car without brake temperatures is left alone, and says so')
end

-- Everything on at once, through whatever the game may send: uneven frames,
-- pauses, nonsense, resets, new tires and rules changing under it.
do
  local car = newVM(35)
  local ws = car.wheels.wheels
  for i = 0, 3 do ws[i].enableBrakeThermals, ws[i].brakeVentingCoef, ws[i].brakeCoreTemperature = true, 1, 300 end
  local deflated = 0
  car.env.beamstate = { deflateTire = function (cid) deflated = deflated + 1; ws[cid].isTireDeflated = true end }
  local seed = 7
  local function rnd(n) seed = (seed * 16807) % 2147483647; return seed % n end
  local nan, inf = 0 / 0, math.huge
  local FRAMES = { 1 / 200, 1 / 60, 1 / 20, 0, 0.5, 1 / 60 }
  local function some(list, normal) return rnd(12) == 0 and list[1 + rnd(#list)] or normal end
  local all = { wear = true, rate = 400, grip = 0.6, flat = true, warm = true, warmRate = 200, cold = 0.7, brakeHeat = true,
    heatWear = true, overheat = true, hot = 0.5, cooling = true, front = 0.5, rear = 1.5 }
  car.env.extensions.load('raceManager_tireWear')
  car.ext.setRules(all)
  car.ext.setDetails(true)
  local bad, reports = nil, 0
  for n = 1, 6000 do
    for i = 0, 3 do
      local wd = ws[i]
      wd.slipEnergy = some({ nan, inf, -inf, -5e5, 1e12 }, rnd(60000))
      wd.downForce = some({ nan, -3000, 1e9, 0 }, 2000 + rnd(6000))
      wd.angularVelocity, wd.radius = some({ nan, inf, -90 }, rnd(150)), some({ nan, 0 }, 0.33)
      wd.brakeCoreTemperature = some({ nan, inf, -1e6 }, 100 + rnd(500))
      wd.contactMaterialID1, wd.contactMaterialID2 = 4, some({ 14, 22, -1, 99, nan }, 10)
      wd.treadCoef, wd.softnessCoef = some({ nan, 5, -2 }, 0.5), some({ nan, 40 }, 0.8)
      car.lean[i] = rnd(9) - 6
    end
    car.air = some({ -300, 500 }, 15)
    if n % 700 == 0 then
      for i = 0, 3 do ws[i].isTireDeflated = false end
      car.ext.onReset()
    end
    if n % 900 == 0 then car.ext.fit(n % 1800 == 0 and { 'A' } or nil) end
    if n % 1100 == 0 then car.ext.setRules({ warm = n % 2200 == 0, cold = 0.8, cooling = true, front = nan }) end
    if n % 1100 == 50 then car.ext.setRules(all) end
    local ok, err = pcall(car.ext.updateGFX, FRAMES[1 + rnd(#FRAMES)])
    if not ok then bad = bad or tostring(err) end
    for node, f in pairs(car.friction) do
      if not (f[1] == f[1] and f[1] >= FRICTION * 0.29 and f[1] <= FRICTION * 1.001) then bad = bad or ('node ' .. node .. ' at ' .. f[1]) end
    end
    for _, code in ipairs(car.ge) do
      reports = reports + 1
      if code:lower():find('nan', 1, true) or code:lower():find('inf', 1, true) or not load(code) then bad = bad or code:sub(1, 400) end
    end
    car.ge = {}
  end
  check(not bad, 'everything on, 6000 uneven frames of nonsense: no error and no bad grip (' .. tostring(bad) .. ')')
  check(reports > 500 and deflated > 0, 'reporting and wearing out tires throughout (' .. reports .. ', ' .. deflated .. ')')
end

-- The driver's side: theirs to set between sessions, kept for each model.
do
  local files = {}
  jsonWriteFile = function (path, data) files[path] = data; return true end
  jsonReadFile = function (path) return files[path] end
  local ws = vm.wheels.wheels
  for i = 0, 3 do ws[i].enableBrakeThermals, ws[i].brakeVentingCoef, ws[i].brakeCoreTemperature = true, 1, 200 end
  local function coef(i) return ws[i].brakeVentingCoef end
  local OFF = { on = false, rate = 100, grip = 85, brakeCooling = false }
  local ON = { on = false, rate = 100, grip = 85, brakeCooling = true }
  update('waiting', OFF)
  frames(3.0)
  check(tiresHud.cooling == nil and vm.ext == nil, 'off as shipped: no sliders, and nothing in the car')
  RM.setBrakeCooling(50, 150)
  frames(1.0)
  check(next(files) == nil and coef(0) == 1, 'and setting it does nothing')

  update('waiting', ON)
  frames(3.0)
  local c = tiresHud.cooling
  check(vm.ext ~= nil and tiresHud.on == false, 'brake cooling on its own loads the extension, with no tires to show')
  check(c and c.front == 100 and c.rear == 100 and c.locked == false and c.frontC == 200 and c.none == false,
    'the sliders start at stock, with the discs\' heat')
  RM.setBrakeCooling(70, 130)
  frames(1.0)
  check(near(coef(0), 0.7) and near(coef(3), 1.3) and tiresHud.cooling.front == 70, 'a move reaches the car and the panel')
  local path = 'settings/raceManager/brakecooling.json'
  check(files[path] and files[path].cars.etk800.front == 70 and files[path].cars.etk800.rear == 130, 'and is saved for the model')
  RM.setBrakeCooling(20, 999)
  frames(0.6)
  check(near(coef(0), 0.5) and near(coef(3), 1.5), 'clamped to 50 and 150')
  RM.setBrakeCooling(70, 130)
  frames(0.6)

  -- Another model, then back.
  local model = veh.getJBeamFilename
  veh.getJBeamFilename = function () return 'pickup' end
  vm.env.raceManager_tireWear, vm.ext = nil, nil
  for i = 0, 3 do ws[i].brakeVentingCoef = 1 end
  frames(5.0)
  check(vm.ext and near(coef(0), 1) and tiresHud.cooling.front == 100, 'another model has its own, stock until set')
  veh.getJBeamFilename = model
  vm.env.raceManager_tireWear, vm.ext = nil, nil
  frames(5.0)
  check(vm.ext and near(coef(0), 0.7) and tiresHud.cooling.rear == 130, 'the first gets its own back, after a reload too')

  -- A session: kept and locked.
  update('racing', ON)
  frames(1.0)
  check(tiresHud.cooling.locked == true, 'locked while a session runs')
  RM.setBrakeCooling(150, 150)
  frames(1.0)
  check(near(coef(0), 0.7) and tiresHud.cooling.front == 70 and files[path].cars.etk800.front == 70, 'a move is refused then')
  vmReset()
  frames(1.0)
  check(near(coef(0), 0.7) and near(coef(3), 1.3), 'a reset keeps it')
  vm.env.raceManager_tireWear, vm.ext = nil, nil
  for i = 0, 3 do ws[i].brakeVentingCoef = 1 end
  frames(5.0)
  check(vm.ext and near(coef(0), 0.7) and near(coef(3), 1.3), 'and a vehicle reload')
  update('finished', ON)
  frames(1.0)
  check(tiresHud.cooling.locked == false, 'free again once it is over')

  -- With tires on as well, then off: the extension stays, the tires are new.
  update('waiting', { on = true, rate = 100, grip = 85, brakeCooling = true })
  frames(1.5)
  slip(1.33e6)
  frames(1.0)
  slip()
  frames(0.6)
  check(hudWear('A') > 0.05 and near(coef(0), 0.7), 'wear and brake cooling together')
  local loads = vm.loads
  update('waiting', ON)
  frames(1.0)
  check(vm.loads == loads and vm.ext and tiresHud.on == false and near(grip(vm, 0), 1) and near(coef(0), 0.7),
    'wear off leaves the brakes as set and gives the grip back')
  update('waiting', { on = true, rate = 100, grip = 85, brakeCooling = true })
  frames(1.0)
  check(hudWear('A') == 0, 'and wear on again is new tires')

  -- The driver's switch, the server's, and stock.
  update('waiting', { on = false, rate = 100, grip = 85, brakeCooling = true, optOut = true })
  frames(1.0)
  RM.setTiresOff(true)
  frames(1.0)
  check(near(coef(0), 1) and tiresHud.cooling == nil, 'switched off by the driver: stock, and no sliders')
  RM.setTiresOff(false)
  frames(3.0)
  check(near(coef(0), 0.7) and tiresHud.cooling ~= nil, 'and back')
  update('waiting', OFF)
  frames(1.0)
  check(near(coef(0), 1) and near(coef(3), 1) and vm.ext == nil and tiresHud.cooling == nil,
    'race control switching it off is stock, whatever is saved')
  update('waiting', ON)
  frames(3.0)
  check(near(coef(0), 0.7), 'and on again brings the driver\'s back')
  RM.setBrakeCooling(100, 100)
  frames(1.0)
  check(near(coef(0), 1) and files[path].cars.etk800 == nil, 'stock is not kept')
  local told = false
  for _, cmd in ipairs(remoteCmds) do told = told or cmd:find('raceManager_tireWear', 1, true) ~= nil end
  check(not told, 'a rival\'s car is never told')
  update('waiting', OFF)
  frames(1.0)
  jsonWriteFile, jsonReadFile = nil, nil
end

-- A damaged file is stock.
do
  local D = dofile('lua/ge/extensions/raceManager/tires.lua')
  local car = { getJBeamFilename = function () return 'etk800' end, queueLuaCommand = function (s, c) s.last = c end }
  local yes = function () return true end
  D.init({ ownVehicle = function () return car end, vehicleId = function () return 5 end, isOwn = yes,
    byId = function () return car end, keepWear = yes, free = yes, locked = function () return false end,
    now = function () return 0 end, notice = function () end, tireSet = function () return 'all' end })
  jsonReadFile = function () return { cars = { etk800 = { front = 'x', rear = 1e9 }, pickup = 3 } } end
  D.sync({ brakeCooling = true })
  D.onHello(5)
  check(car.last:find('cooling=true,front=1.00,rear=1.50', 1, true), 'a damaged file is clamped, and stock where it makes no sense')
  jsonReadFile = nil
end

print(string.format('tire_wear_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
