-- PhoenixRM: TIRE WEAR, WARM-UP AND BRAKE COOLING, vehicle side.
--
-- Loaded by the GE side into the player's own cars only, never into a remote
-- BeamMP car, so nothing here crosses between clients.
--
-- Grip is the friction of a tire's tread nodes, scaled down the way the game
-- itself scales it for a flat. Two things scale it, each on when the server
-- says so:
-- * WEAR, from the slip energy a tire puts into the road, kept for the inner,
--   center and outer tread and the tire's the mean of the three. Down to `grip` of
--   the original once worn out, and with `flat` on, worn out is a flat: the
--   game's own deflate, which only a reset undoes. The wear stays at 1, so a
--   reset that keeps wear (a session) flattens it again: only new tires fix it.
-- * HEAT, four temperatures a tire: see tireThermals.lua, which has the math
--   and every constant. A cold tire has `cold` of its grip, a tire at the
--   bottom of its working window all of it, and with `overheat` on a tire too
--   far over the window `hot`. Fresh tires are at the air's temperature. The
--   window goes by the tire's tread.
-- Loose ground takes part of the sliding, so of both.
-- A reset puts the original friction back, so grip is written again after
-- one. A flat tire is left alone: the game already cut it.
--
-- BRAKE COOLING is the driver's own, front and rear, and runs with the tires on
-- or off: the game's airflow figure for each brake, scaled.

local M = {}

local thermals = require('extensions/raceManager/tireThermals')
local num = thermals.num

local STEP       = 0.005     -- grip change worth a friction write
local EVERY      = 0.5       -- seconds between reports to GE
local SETTLE     = 0.5       -- seconds after a reset before a worn-out tire goes flat
local AXLE       = 0.25      -- meters apart along the car that still are one axle
local TORN       = 1.5       -- tire radii from the hub, on average, that a torn-off tread is past
local LOG_EVERY  = 0.1       -- seconds between rows of the log
local LOG_FLUSH  = 2         -- seconds between writes to its file
local AIR        = 20        -- C, with no temperature from the game

-- rate and warmRate are multipliers (1 = 100%), grip, cold and hot fractions.
local rules = { wear = false, rate = 1, grip = 0.85, flat = false, warm = false, warmRate = 1, cold = 0.9,
  brakeHeat = false, heatWear = false, overheat = false, hot = 0.85, cooling = false, front = 1, rear = 1 }
local on = false       -- wear or warm-up
local vent = {}        -- wheel name -> its own brakeVentingCoef, once scaled
local wear = {}        -- wheel name -> 0 fresh .. 1 worn, the mean of its zones
local zones = {}       -- wheel name -> { inner, center, outer } worn, each may pass 1
local temp = {}        -- wheel name -> { inner, center, outer, core } in C
local now = {}         -- wheel name -> this frame's readings: see read()
local air = AIR        -- C
local put = {}         -- wheel name -> grip last written
local burst = {}       -- wheel name -> deflated for wear, until a reset or new tire
local dirty = false
local reportIn = 0
local settle = 0       -- seconds left of SETTLE
local details = false  -- the driver wants the figures behind the grip
local log              -- { file, rows, at, rowIn, flushIn } while logging
-- wheel name -> { f = front, l = left, r = right, axle = number, out = 1 with
-- node2 on the outside, -1 with node1, 0 unknown }
local where
local loadL, loadR = {}, {}   -- axle -> N on its left and right tires

local function clamp(x, lo, hi) return math.min(hi, math.max(lo, x)) end

local function heat(name)
  local t, at = temp[name], now[name]
  return t and at and thermals.heat(thermals.effective(t, at.w), air, at.lo) or 0
end

-- 0 in the window to 1 at its hot grip, always 0 with overheating off.
local function over(name)
  local t, at = temp[name], now[name]
  return rules.overheat and t and at and at.hi and thermals.over(thermals.effective(t, at.w), at.hi) or 0
end

-- What wear and heat each leave of the grip. Their product is the tire's, and
-- gripOf in the GE side's tires.lua works out the same from the report.
local function factors(name)
  local byWear, byHeat = 1, 1
  if rules.wear then byWear = 1 - (1 - rules.grip) * (wear[name] or 0) end
  if rules.warm then
    byHeat = rules.cold + (1 - rules.cold) * math.min(heat(name), 1) - (1 - rules.hot) * over(name)
  end
  return byWear, byHeat
end

local function grip(name)
  local byWear, byHeat = factors(name)
  return byWear * byHeat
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

-- Nothing left on the hub: the wheel broke off, or its tire tore off. The game
-- marks only the first. A torn tire is a flat whose tread has left the hub.
local function gone(wd)
  if wd.isBroken then return true end
  if not wd.isTireDeflated then return false end
  local a, b = obj:getNodePosition(wd.node1), obj:getNodePosition(wd.node2)
  local x, y, z = (a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2
  local sum, n = 0, 0
  for _, cid in pairs(wd.treadNodes) do
    local p = obj:getNodePosition(cid)
    sum, n = sum + math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2 + (p.z - z) ^ 2), n + 1
  end
  return sum / n > TORN * num(wd.radius, math.huge)
end

local function pos(cid)
  local n = v.data.nodes[cid]
  return n and n.pos and vec3(n.pos)
end

-- Front, left, axle and which end of the hub is outside, from the spawn
-- positions against the ref nodes, so a car named oddly still sorts. Wheels
-- within 5 cm of the middle are neither side, and have no inside.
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
        list[#list + 1] = { name = wd.name, along = c:dot(fwd), across = c:dot(side),
          leftward = (b - a):dot(side) > 0 }
      else
        local n = wd.name:upper()
        where[wd.name] = { f = n:sub(1, 1) == 'F', l = n:sub(2, 2) == 'L', r = n:sub(2, 2) == 'R',
          axle = n:sub(1, 1), out = 0 }
      end
    end
  end
  if #list == 0 then return end
  local along, across = 0, 0
  for _, w in ipairs(list) do along, across = along + w.along, across + w.across end
  along, across = along / #list, across / #list
  table.sort(list, function (a, b) return a.along > b.along end)
  local axle, last = 0, nil
  for _, w in ipairs(list) do
    if not last or last - w.along > AXLE then axle = axle + 1 end
    last = w.along
    local d = w.across - across
    local l, right = d > 0.05, d < -0.05
    where[w.name] = { f = w.along > along, l = l, r = right, axle = axle,
      out = (l or right) and (w.leftward == l and 1 or -1) or 0 }
  end
end

local function isFront(wd)
  local at = where[wd.name]
  if at then return at.f end
  return wd.name:upper():sub(1, 1) == 'F'   -- no tire on the hub: not in `where`
end

-- The brakes' airflow, scaled from the car's own each time. Only wheels.init
-- sets the game's figure, so it holds through a reset. What a brake sheds
-- standing still, and by radiation, stays stock.
local function cool()
  if not where then locate() end
  for _, wd in pairs(wheels.wheels) do
    local own = wd.name and (vent[wd.name] or (wd.enableBrakeThermals and num(wd.brakeVentingCoef, -1)) or -1) or -1
    if own >= 0 then
      vent[wd.name] = own
      wd.brakeVentingCoef = own * (isFront(wd) and rules.front or rules.rear)
    end
  end
end

-- The discs' mean C at each end, nil where the car has no brake temperatures.
local function brakes()
  local f, fn, r, rn = 0, 0, 0, 0
  for _, wd in pairs(wheels.wheels) do
    local t = wd.name and not wd.isBroken and wd.enableBrakeThermals and num(wd.brakeCoreTemperature, -300) or -300
    if t > -300 then
      if isFront(wd) then f, fn = f + t, fn + 1 else r, rn = r + t, rn + 1 end
    end
  end
  return fn > 0 and f / fn or nil, rn > 0 and r / rn or nil
end

-- The load on each side of each axle, for the transfer.
local function loads()
  for a in pairs(loadL) do loadL[a], loadR[a] = 0, 0 end
  for _, wd in pairs(wheels.wheels) do
    local at = wd.name and where[wd.name]
    if at and not wd.isBroken then
      local n = math.max(num(wd.downForce), 0)
      loadL[at.axle] = (loadL[at.axle] or 0) + (at.l and n or 0)
      loadR[at.axle] = (loadR[at.axle] or 0) + (at.r and n or 0)
    end
  end
end

-- What the model needs of a tire this frame. Derived, the game has neither:
-- * camber, degrees: the hub's axis, from the inner end to the outer, against
--   the car's up. The outer end higher is the top leaning in, negative.
-- * transfer, -1 to 1: how much more of the axle's load is on this side.
local function read(wd, upX, upY, upZ)
  local name = wd.name
  local at = where[name]
  local r = now[name]
  if not r then
    r = { w = {} }
    now[name] = r
  end
  r.load = math.max(num(wd.downForce), 0)
  r.speed = math.abs(num(wd.angularVelocity) * num(wd.radius))
  r.slip = math.max(num(wd.slipEnergy), 0)
  r.share, r.ground = thermals.ground(wd.contactMaterialID1, wd.contactMaterialID2)
  r.tread = num(wd.treadCoef)
  r.lo, r.hi = thermals.window(r.tread)
  r.soft = thermals.softWear(wd.softnessCoef)
  -- The disc's bulk, not its surface: what reaches the rim is the slow one.
  -- nil on a car without brake thermals.
  r.brake = wd.brakeCoreTemperature or wd.brakeSurfaceTemperature
  r.camber, r.transfer = 0, 0
  if at and at.out ~= 0 then
    local a, b = obj:getNodePosition(wd.node1), obj:getNodePosition(wd.node2)
    local x, y, z = b.x - a.x, b.y - a.y, b.z - a.z
    local len = math.sqrt(x * x + y * y + z * z)
    if len > 0 then
      local rise = num((x * upX + y * upY + z * upZ) / len) * at.out
      r.camber = -math.deg(math.asin(clamp(rise, -1, 1)))
    end
    local l, right = loadL[at.axle] or 0, loadR[at.axle] or 0
    if l + right > 1 then r.transfer = (l - right) / (l + right) * (at.l and 1 or -1) end
  end
  thermals.weights(r.w, r.camber, r.transfer)
  return r
end

-- Mean W of every flow since this reader last asked, into `out`, with its own
-- copy of the sums in `seen`.
local function means(flow, seen, out, seconds)
  for i = 1, #flow do
    out[i] = seconds > 0 and (flow[i] - (seen[i] or 0)) / seconds or 0
    seen[i] = flow[i]
  end
  return out
end

-- The figures behind a tire's grip, for a driver who asked.
local function detail(r, name)
  local byWear, byHeat = factors(name)
  local w = {}
  means(r.flow, r.told, w, r.tellFor)
  r.tellFor = 0
  for i = 1, #w do w[i] = ('%.0f'):format(w[i]) end
  return (',x={c=%.2f,q=%.0f,s=%.3f,v=%.1f,b=%s,gw=%.4f,gt=%.4f,m=%q,k=%.2f,z={%.3f,%.3f,%.3f},p={%s}}')
    :format(r.camber, r.load, r.transfer, r.speed, r.brake and ('%.0f'):format(num(r.brake)) or 'nil', byWear, byHeat,
      r.ground, r.share, r.w[1], r.w[2], r.w[3], table.concat(w, ','))
end

local function report()
  if not where then locate() end
  local parts = {}
  for _, wd in pairs(wheels.wheels) do
    if tire(wd) then
      local name = wd.name
      local at, t, r = where[name] or {}, temp[name], now[name]
      local z = zones[name]
      parts[#parts + 1] = ('{n=%q,w=%.4f,h=%.4f,v=%.4f,f=%s,l=%s,r=%s,d=%s,g=%s%s%s%s}'):format(name, wear[name] or 0,
        heat(name), over(name), tostring(at.f == true), tostring(at.l == true), tostring(at.r == true),
        tostring(wd.isTireDeflated == true or wd.isPunctured == true), tostring(gone(wd)),
        z and (',u={%.4f,%.4f,%.4f}'):format(z[1], z[2], z[3]) or '',
        t and r and (',t={%.1f,%.1f,%.1f,%.1f,%.1f},o={%.1f,%.1f}'):format(t[1], t[2], t[3], t[4],
          thermals.effective(t, r.w), r.lo, r.hi) or '',
        details and r and r.flow and detail(r, name) or '')
    end
  end
  local discs = ''
  if rules.cooling then
    local f, r = brakes()
    discs = (',{f=%s,r=%s}'):format(f and ('%.0f'):format(f) or 'nil', r and ('%.0f'):format(r) or 'nil')
  end
  obj:queueGameEngineLua(('if raceManager then raceManager.onTireWear(%d,%s,{%s},{lo=%g,hi=%g,air=%.1f}%s) end')
    :format(objectId, tostring(on or rules.cooling), table.concat(parts, ','), thermals.K.WINDOW_LOW,
      thermals.K.WINDOW_HIGH, air, discs))
end

local function tell(dt)
  reportIn = reportIn - dt
  if reportIn <= 1e-6 then
    reportIn = EVERY
    report()
  end
end

-- THE LOG: a row a tire every LOG_EVERY, for a spreadsheet. W are means over
-- the row, so a short lockup between two rows is still in it. slip_W is the
-- game's, kept_W the tire's part of it: the road has the rest. No rows for a
-- flat or a lost tire, which the model leaves alone.
local LOG_HEAD = 'time_s,tire,inner_C,center_C,outer_C,core_C,effective_C,air_C,brake_C,load_N,speed_ms,slip_W,'
  .. 'camber_deg,transfer,share_inner,share_center,share_outer,heat,wear,grip,kept_W,flex_W,brake_W,air_W,track_W,core_W,'
  .. 'ground,ground_share,tread,wear_inner,wear_center,wear_outer,wear_rate,grip_wear,grip_heat,cooling_pct\n'

local FRESH = { 0, 0, 0 }

local function logWrite()
  if log and #log.rows > 0 then
    log.file:write(table.concat(log.rows))
    log.file:flush()
    log.rows = {}
  end
end

local function logClose()
  if not log then return end
  pcall(logWrite)
  pcall(function () log.file:close() end)
  log = nil
end

local function logRow(dt)
  log.at, log.rowIn, log.flushIn = log.at + dt, log.rowIn - dt, log.flushIn - dt
  if log.rowIn > 1e-6 then return end
  local seconds = LOG_EVERY - log.rowIn
  log.rowIn = LOG_EVERY
  for _, wd in pairs(wheels.wheels) do
    local name = wd.name
    local r = tire(wd) and not wd.isBroken and not wd.isTireDeflated and now[name]
    if r and r.flow then
      local t, z = temp[name], zones[name] or FRESH
      local byWear, byHeat = factors(name)
      local m = means(r.flow, r.logged, r.mean, seconds)
      log.rows[#log.rows + 1] = ('%.2f,%s,%s,%.1f,%s,%.0f,%.1f,%.0f,%.2f,%.3f,%.3f,%.3f,%.3f,%.3f,%.5f,%.4f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%s,%.2f,%.2f,%.5f,%.5f,%.5f,%.2f,%.4f,%.4f,%.0f\n')
        :format(log.at, name, t and ('%.1f,%.1f,%.1f,%.1f,%.1f'):format(t[1], t[2], t[3], t[4],
            thermals.effective(t, r.w)) or ',,,,', air, r.brake and ('%.0f'):format(num(r.brake)) or '', r.load, r.speed,
          r.work / seconds, r.camber, r.transfer, r.w[1], r.w[2], r.w[3], heat(name), wear[name] or 0, byWear * byHeat,
          m[1] + m[2] + m[3] + m[4], m[8], m[9] + m[12], m[13] + m[14] + m[15] + m[16], m[17] + m[18] + m[19], m[24],
          r.ground, r.share, r.tread, z[1], z[2], z[3], r.rate or 0,
          byWear, byHeat, 100 * (isFront(wd) and rules.front or rules.rear))
      r.work = 0
    end
  end
  if log.flushIn <= 0 then
    log.flushIn = LOG_FLUSH
    logWrite()
  end
end

local function updateGFX(dt)
  if not on then
    if dirty then
      for _, wd in pairs(wheels.wheels) do
        if tire(wd) and not wd.isTireDeflated and (put[wd.name] or 1) ~= 1 then write(wd, 1) end
      end
      dirty = false
    end
    if rules.cooling then tell(dt) end
    return
  end
  settle = math.max(settle - dt, 0)
  local wearK = dt * rules.rate / thermals.K.WORN_J
  if not where then locate() end
  loads()
  local upX, upY, upZ = obj:getDirectionVectorUpXYZ()
  air = num(obj:getEnvTemperature(), -1) - 273.15
  if air < -60 or air > 70 then air = AIR end
  for _, wd in pairs(wheels.wheels) do
    if tire(wd) and not wd.isBroken and not wd.isTireDeflated then
      local name = wd.name
      local r = read(wd, upX, upY, upZ)
      if not (details or log) then
        r.flow = nil
      elseif not r.flow then
        r.flow, r.told, r.logged, r.mean, r.tellFor, r.work = thermals.newFlow(), {}, {}, {}, 0, 0
      end
      local t
      if rules.warm then
        t = temp[name]
        if not t then
          t = thermals.fresh(air)
          temp[name] = t
        end
      end
      if rules.wear and r.slip > 0 and (wear[name] or 0) < 1 then
        local z = zones[name]
        if not z then
          z = { 0, 0, 0 }
          zones[name] = z
        end
        local before, amount = z[1] + z[2] + z[3], r.slip * r.share * r.soft * wearK
        wear[name] = thermals.wear(z, r.w, amount, rules.heatWear and t or nil, r.lo, r.hi, air)
        -- Against a sport tire in its window on hard ground, for the log.
        if amount > 0 then r.rate = (z[1] + z[2] + z[3] - before) / (3 * r.slip * wearK) end
      end
      if t then
        thermals.step(t, r.w, dt, rules.warmRate * r.share, r.slip, r.load, r.speed, rules.brakeHeat and r.brake or nil,
          air, r.flow)
      end
      if r.flow then r.tellFor, r.work = r.tellFor + dt, r.work + r.slip * dt end
      -- Once per tire: a deflate that did not set isTireDeflated would break
      -- more beams every frame. A slow puncture is already on its way there.
      -- Not while settling: GE's fit lands a frame or two after the reset, and
      -- a tire deflated before it stays flat, fresh or not.
      if rules.wear and rules.flat and settle <= 0 and (wear[name] or 0) >= 1 and not burst[name]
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
  if log and not pcall(logRow, dt) then
    logClose()
    obj:queueGameEngineLua(('if raceManager then raceManager.onTireLog(%d,false) end'):format(objectId))
  end
  tell(dt)
end

-- t: { wear, rate, grip, flat, warm, warmRate, cold, brakeHeat, heatWear,
-- overheat, hot, cooling, front, rear }, rates in percent (100 normal), grip,
-- cold and hot in fractions, front and rear brake cooling against stock.
-- Turning one off forgets what it held: wear off is fresh tires, warm-up off is
-- no heat, and nothing that needs heat.
function M.setRules(t)
  t = type(t) == 'table' and t or {}
  local wasOn = on or rules.cooling
  rules.wear = t.wear == true
  rules.rate = math.max(0, tonumber(t.rate) or 100) / 100
  rules.grip = clamp(tonumber(t.grip) or 0.85, 0, 1)
  rules.flat = t.flat == true
  rules.warm = t.warm == true
  rules.warmRate = math.max(0, tonumber(t.warmRate) or 100) / 100
  rules.cold = clamp(tonumber(t.cold) or 0.9, 0, 1)
  rules.brakeHeat = rules.warm and t.brakeHeat == true
  rules.heatWear = rules.warm and rules.wear and t.heatWear == true
  rules.overheat = rules.warm and t.overheat == true
  rules.hot = clamp(tonumber(t.hot) or 0.85, 0, 1)
  if not rules.wear then wear, zones = {}, {} end
  if not rules.warm then temp = {} end
  on = rules.wear or rules.warm
  rules.cooling = t.cooling == true
  rules.front = rules.cooling and clamp(num(t.front, 1), 0.5, 1.5) or 1
  rules.rear = rules.cooling and clamp(num(t.rear, 1), 0.5, 1.5) or 1
  if rules.cooling or next(vent) then cool() end
  if (on or rules.cooling) ~= wasOn then reportIn = 0 end
  dirty = true
end

-- What the car had before a vehicle reload, by wheel name: the wear, then
-- inner, center, outer and core in C, left out for fresh. z: the wear by zone,
-- left out for even.
function M.restore(state)
  for name, s in pairs(state or {}) do
    if type(s) == 'table' then
      local w = tonumber(s[1])
      if w then
        w = clamp(w, 0, 1)
        local z = type(s.z) == 'table' and s.z or {}
        wear[name] = w
        zones[name] = { math.max(tonumber(z[1]) or w, 0), math.max(tonumber(z[2]) or w, 0), math.max(tonumber(z[3]) or w, 0) }
      end
      local t = {}
      for z = 1, 4 do t[z] = tonumber(s[z + 1]) end
      if rules.warm and #t == 4 then temp[name] = t end
    end
  end
  dirty, reportIn = true, 0
end

-- Fresh, cold tires on the named wheels, all of them with no list.
function M.fit(names)
  if names then
    for _, name in ipairs(names) do wear[name], zones[name], temp[name], burst[name] = 0, nil, nil, nil end
  else
    wear, zones, temp, burst = {}, {}, {}, {}
  end
  dirty, reportIn = true, 0
end

function M.report()
  report()
end

-- The driver's own two: the figures behind the grip in every report, and a log
-- to `path` in the user folder, nil to stop. GE is told how that went.
function M.setDetails(want)
  details = want == true
  for _, r in pairs(now) do
    if r.flow then
      means(r.flow, r.told, r.mean, 0)
      r.tellFor = 0
    end
  end
  reportIn = 0
end

function M.setLog(path)
  logClose()
  if path then
    local file = io.open(path, 'w')
    if file and pcall(function () file:write(LOG_HEAD) end) then
      log = { file = file, rows = {}, at = 0, rowIn = LOG_EVERY, flushIn = LOG_FLUSH }
      for _, r in pairs(now) do
        if r.flow then
          means(r.flow, r.logged, r.mean, 0)
          r.work = 0
        end
      end
    end
    obj:queueGameEngineLua(('if raceManager then raceManager.onTireLog(%d,%s,%q) end')
      :format(objectId, tostring(log ~= nil), path))
  end
end

local function onReset()
  put, burst, dirty, reportIn, settle = {}, {}, true, 0, SETTLE
end

local function onExtensionLoaded()
  obj:queueGameEngineLua(('if raceManager then raceManager.onTireHello(%d) end'):format(objectId))
end

local function onExtensionUnloaded()
  logClose()
  if not wheels or not wheels.wheels then return end
  rules.front, rules.rear = 1, 1
  if next(vent) then cool() end
  for _, wd in pairs(wheels.wheels) do
    if tire(wd) and not wd.isTireDeflated and put[wd.name] and put[wd.name] ~= 1 then write(wd, 1) end
  end
end

M.updateGFX = updateGFX
M.onReset = onReset
M.onExtensionLoaded = onExtensionLoaded
M.onExtensionUnloaded = onExtensionUnloaded

return M
