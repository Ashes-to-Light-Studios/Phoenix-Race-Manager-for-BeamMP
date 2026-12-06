-- Race Manager: TIRE WEAR AND WARM-UP, vehicle side.
--
-- Loaded by the GE side into the player's own cars only, never into a remote
-- BeamMP car, so nothing here crosses between clients.
--
-- Grip is the friction of a tire's tread nodes, scaled down the way the game
-- itself scales it for a flat. Two things scale it, each on when the server
-- says so:
-- * WEAR, from the slip energy a tire puts into the road. Down to `grip` of
--   the original once worn out, and with `flat` on, worn out is a flat: the
--   game's own deflate, which only a reset undoes. The wear stays at 1, so a
--   reset that keeps wear (a session) flattens it again: only new tires fix it.
-- * HEAT, from that slip energy and from rolling under load, lost to the air
--   faster the quicker the wheel turns. A cold tire has `cold` of its grip,
--   a tire at working heat (1) all of it. Fresh tires are cold.
-- A reset puts the original friction back, so grip is written again after
-- one. A flat tire is left alone: the game already cut it.

local M = {}

local WORN_J     = 13.3e6    -- slip energy that wears a tire out at 100% rate
local WARM_J     = 3e5       -- heat that takes a cold tire to working heat at 100% rate
local ROLL       = 0.01      -- share of load x speed a rolling tire turns into heat
local COOL_STILL = 1 / 400   -- heat lost a second, standing
local COOL_AIR   = 1 / 3600  -- and more a second per m/s of wheel speed
local HOT_MAX    = 1.5       -- heat stops here
local STEP       = 0.005     -- grip change worth a friction write
local EVERY      = 0.5       -- seconds between reports to GE

-- rate and warmRate are multipliers (1 = 100%), grip and cold fractions.
local rules = { wear = false, rate = 1, grip = 0.85, flat = false, warm = false, warmRate = 1, cold = 0.9 }
local on = false       -- wear or warm-up
local wear = {}        -- wheel name -> 0 fresh .. 1 worn
local heat = {}        -- wheel name -> 0 cold .. 1 working .. HOT_MAX
local put = {}         -- wheel name -> grip last written
local burst = {}       -- wheel name -> deflated for wear, until a reset or new tire
local dirty = false
local reportIn = 0
local where            -- wheel name -> { f = front, l = left, r = right }

local function clamp(x, lo, hi) return math.min(hi, math.max(lo, x)) end

local function grip(name)
  local g = 1
  if rules.wear then g = 1 - (1 - rules.grip) * (wear[name] or 0) end
  if rules.warm then g = g * (rules.cold + (1 - rules.cold) * math.min(heat[name] or 0, 1)) end
  return g
end

local function write(wd, g)
  local nodes = v.data.nodes
  for _, n in pairs(wd.treadNodes or {}) do
    local node = nodes[n]
    local f = node and node.frictionCoef
    if f then
      obj:setNodeFrictionSlidingCoefs(n, f * g, (node.slidingFrictionCoef or f) * g)
    end
  end
  put[wd.name] = g
end

-- A tire with no tread nodes (a hub, a rotator) has nothing to wear.
local function tire(wd)
  return wd and wd.name and wd.treadNodes and next(wd.treadNodes) ~= nil
end

local function pos(cid)
  local n = v.data.nodes[cid]
  return n and n.pos and vec3(n.pos)
end

-- Front and left from the spawn positions against the ref nodes, so a car
-- named oddly still sorts. Wheels within 5 cm of the middle are neither side.
local function locate()
  where = {}
  local list = {}
  local r = v.data.refNodes and v.data.refNodes[0]
  local ref, back, left = r and pos(r.ref), r and pos(r.back), r and pos(r.left)
  local fwd = ref and back and (ref - back):normalized()
  local side = ref and left and (left - ref):normalized()
  for _, wd in pairs(wheels.wheels) do
    if tire(wd) then
      local a, b = pos(wd.node1), pos(wd.node2)
      if fwd and side and a and b then
        local c = (a + b) * 0.5
        list[#list + 1] = { name = wd.name, along = c:dot(fwd), across = c:dot(side) }
      else
        local n = wd.name:upper()
        where[wd.name] = { f = n:sub(1, 1) == 'F', l = n:sub(2, 2) == 'L', r = n:sub(2, 2) == 'R' }
      end
    end
  end
  if #list == 0 then return end
  local along, across = 0, 0
  for _, w in ipairs(list) do along, across = along + w.along, across + w.across end
  along, across = along / #list, across / #list
  for _, w in ipairs(list) do
    local d = w.across - across
    where[w.name] = { f = w.along > along, l = d > 0.05, r = d < -0.05 }
  end
end

local function report()
  if not where then locate() end
  local parts = {}
  for _, wd in pairs(wheels.wheels) do
    if tire(wd) then
      local at = where[wd.name] or {}
      parts[#parts + 1] = ('{n=%q,w=%.4f,h=%.4f,f=%s,l=%s,r=%s,d=%s}'):format(wd.name, wear[wd.name] or 0,
        heat[wd.name] or 0, tostring(at.f == true), tostring(at.l == true), tostring(at.r == true),
        tostring(wd.isTireDeflated == true or wd.isPunctured == true))
    end
  end
  obj:queueGameEngineLua(('if raceManager then raceManager.onTireWear(%d,%s,{%s}) end')
    :format(objectId, tostring(on), table.concat(parts, ',')))
end

local function updateGFX(dt)
  if not on then
    if dirty then
      for _, wd in pairs(wheels.wheels) do
        if tire(wd) and not wd.isTireDeflated and put[wd.name] ~= 1 then write(wd, 1) end
      end
      dirty = false
    end
    return
  end
  local wearK = dt * rules.rate / WORN_J
  local warmK = dt * rules.warmRate / WARM_J
  for _, wd in pairs(wheels.wheels) do
    if tire(wd) and not wd.isBroken and not wd.isTireDeflated then
      local name = wd.name
      local e = math.max(wd.slipEnergy or 0, 0)
      if rules.wear and e > 0 then wear[name] = math.min(1, (wear[name] or 0) + e * wearK) end
      if rules.warm then
        local speed = math.abs((wd.angularVelocity or 0) * (wd.radius or 0))
        local p = e + ROLL * math.max(wd.downForce or 0, 0) * speed
        local h = heat[name] or 0
        heat[name] = clamp(h + p * warmK - h * (COOL_STILL + COOL_AIR * speed) * dt, 0, HOT_MAX)
      end
      -- Once per tire: a deflate that did not set isTireDeflated would break
      -- more beams every frame. A slow puncture is already on its way there.
      if rules.wear and rules.flat and (wear[name] or 0) >= 1 and not burst[name]
          and not wd.isPunctured and beamstate and beamstate.deflateTire then
        burst[name] = true
        beamstate.deflateTire(wd.cid)
        reportIn = 0
      elseif not burst[name] then
        local g = grip(name)
        if dirty or not put[name] or math.abs(g - put[name]) >= STEP then write(wd, g) end
      end
    end
  end
  dirty = false
  reportIn = reportIn - dt
  if reportIn <= 1e-6 then
    reportIn = EVERY
    report()
  end
end

-- t: { wear, rate, grip, flat, warm, warmRate, cold }, rates in percent (100
-- normal), grip and cold in fractions. Turning one off forgets what it held:
-- wear off is fresh tires, warm-up off is no heat.
function M.setRules(t)
  t = type(t) == 'table' and t or {}
  local wasOn = on
  rules.wear = t.wear == true
  rules.rate = math.max(0, tonumber(t.rate) or 100) / 100
  rules.grip = clamp(tonumber(t.grip) or 0.85, 0, 1)
  rules.flat = t.flat == true
  rules.warm = t.warm == true
  rules.warmRate = math.max(0, tonumber(t.warmRate) or 100) / 100
  rules.cold = clamp(tonumber(t.cold) or 0.9, 0, 1)
  if not rules.wear then wear = {} end
  if not rules.warm then heat = {} end
  on = rules.wear or rules.warm
  if on ~= wasOn then reportIn = 0 end
  dirty = true
end

-- What the car had before a vehicle reload, by wheel name: { w, h }.
function M.restore(state)
  for name, s in pairs(state or {}) do
    if type(s) == 'table' then
      local w, h = tonumber(s[1]), tonumber(s[2])
      if w then wear[name] = clamp(w, 0, 1) end
      if h then heat[name] = clamp(h, 0, HOT_MAX) end
    end
  end
  dirty, reportIn = true, 0
end

-- Fresh, cold tires on the named wheels, all of them with no list.
function M.fit(names)
  if names then
    for _, name in ipairs(names) do wear[name], heat[name], burst[name] = 0, 0, nil end
  else
    wear, heat, burst = {}, {}, {}
  end
  dirty, reportIn = true, 0
end

function M.report()
  report()
end

local function onReset()
  put, burst, dirty, reportIn = {}, {}, true, 0
end

local function onExtensionLoaded()
  obj:queueGameEngineLua(('if raceManager then raceManager.onTireHello(%d) end'):format(objectId))
end

local function onExtensionUnloaded()
  if not wheels or not wheels.wheels then return end
  for _, wd in pairs(wheels.wheels) do
    if tire(wd) and not wd.isTireDeflated and put[wd.name] and put[wd.name] ~= 1 then write(wd, 1) end
  end
end

M.updateGFX = updateGFX
M.onReset = onReset
M.onExtensionLoaded = onExtensionLoaded
M.onExtensionUnloaded = onExtensionUnloaded

return M
