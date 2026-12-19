-- PhoenixRM: TIRE HEAT AND WEAR, vehicle side. The math only, no game calls: tireWear.lua
-- reads the car and keeps each tire's state. docs/TIRE_MODEL.md has the why.
--
-- A tire is four temperatures in C, { inner, center, outer, core }: three zones
-- across the tread, inner the side facing the car's centerline, and the
-- carcass under them. Sliding heats the zones that carry the load, rolling
-- heats the core from inside, the air and the road cool them.
--
-- Every figure is a whole tire's, not per kilogram or square meter. Heat is in
-- W, heat capacity in J/K, heat flow in W per K of difference.

local T = {}

T.K = {
  -- Heat in.
  ROAD_SLIDE   = 1.4,    -- how much more of the slip heat the road takes the faster the rubber slides
  SLIP_LOAD    = 500,    -- N, least load that share is worked out with
  SLIP_SURFACE = 0.8,    -- share of the tire's slip heat that stays in the tread, the rest goes to the core
  ROLL         = 0.02,   -- share of load x speed that flexing turns into core heat
  BRAKE        = 3,      -- W/K from the brake to the core
  BRAKE_INNER  = 0.1,    -- share of that into the inner zone, which faces the brake
  -- Heat out.
  AIR_STILL    = 2,      -- W/K a zone loses to the air, standing
  AIR_SPEED    = 1.7,    -- and more per (m/s)^AIR_POWER
  AIR_POWER    = 0.8,    -- forced convection grows a little slower than speed
  AIR_CORE     = 0.45,   -- the core's share of a zone's loss: it is inside
  TRACK        = 10,     -- W/K into the road, the three zones together
  TRACK_FULL   = 1000,   -- N of load for full contact; none in the air
  TRACK_OVER   = 10,     -- C the road is above the air
  -- Between zones.
  LATERAL      = 12,     -- W/K between neighboring zones
  CORE         = 45,     -- W/K between a zone and the core
  -- Mass.
  ZONE_HEAT    = 150,    -- J/K of a zone: seconds
  CORE_HEAT    = 3300,   -- J/K of the core: most of a minute
  -- Which zone works.
  CAMBER       = 0.05,   -- weight moved to the inner zone per degree of negative camber
  TRANSFER     = 0.2,    -- weight moved to the outer zone with all the axle's load on this side
  MIN_WEIGHT   = 0.05,
  -- What counts as hot.
  WINDOW_LOW   = 85,     -- C, a slick's full grip from here
  WINDOW_HIGH  = 105,    -- C, and overheating from here
  WINDOW_TREAD = 25,     -- C lower for a tire that is all tread blocks, in step with the game's treadCoef
  OVERHEAT     = 40,     -- C over the window where a tire is down to its hot grip
  EFFECTIVE    = 0.75,   -- the tread's share of the effective temperature, the core has the rest
  -- Wear.
  WORN_J       = 13.3e6, -- J of sliding that wears a tire out at 100% rate, however it is spread
  SOFT         = 1,      -- how much faster a tire wears per 1 of the game's softnessCoef
  SOFT_EVEN    = 0.8,    -- the softness that wears at exactly the rate, a sport tire's
  HOT_WEAR     = 0.00125, -- a zone over its window wears 1 + this x (C over)^2 as fast
  HOT_WEAR_MAX = 3,      -- and no faster than this
  COLD_WEAR    = 0.15,   -- and that much faster stone cold: cold rubber tears
  -- The sums.
  STEP         = 0.02,   -- s, longest step
  STEPS        = 50,     -- most steps a frame
  UNDER        = 5,      -- C below the air a zone may be
  MAX          = 250,    -- C
  -- The tire's share of the sliding work where the ground gives way, by the
  -- game's material number (lua/common/particles.json). Anything else is hard: 1.
  GROUND       = {
    [14] = { 'dusty dirt', 0.6 }, [15] = { 'dirt', 0.6 }, [16] = { 'sand', 0.5 }, [17] = { 'sandy road', 0.8 },
    [18] = { 'mud', 0.3 }, [19] = { 'gravel', 0.5 }, [20] = { 'grass', 0.5 }, [21] = { 'ice', 0.3 },
    [22] = { 'snow', 0.3 },
  },
}
local K = T.K

-- A number the game may not have, or have as NaN or infinity.
local function num(x, default)
  if type(x) ~= 'number' or x ~= x or x == math.huge or x == -math.huge then return default or 0 end
  return x
end
T.num = num

-- A fresh tire, at the air's temperature.
function T.fresh(air)
  return { air, air, air, air }
end

-- Each zone's share of the slip heat, the road and the wear, written into w.
-- camber: degrees, negative with the top leaning in. transfer: -1 to 1, how
-- much more of the axle's load is on this side. pressure: for later, 0 is as
-- designed; over moves weight to the center, under to the shoulders.
function T.weights(w, camber, transfer, pressure)
  local lean = -K.CAMBER * num(camber)
  local roll = K.TRANSFER * num(transfer)
  local crown = num(pressure)
  local a = math.max(1 / 3 + lean - roll - crown / 2, K.MIN_WEIGHT)
  local b = math.max(1 / 3 + crown, K.MIN_WEIGHT)
  local c = math.max(1 / 3 - lean + roll - crown / 2, K.MIN_WEIGHT)
  local sum = a + b + c
  w[1], w[2], w[3] = a / sum, b / sum, c / sum
  return w
end

-- The slip heat the tire keeps of `slip` W. slip / load is the friction times
-- the sliding speed, and the faster the rubber slides the more fresh, cold road
-- it passes: without this a car that slides its fronts cooks them while its
-- rears never warm.
function T.kept(slip, load)
  return slip / (1 + K.ROAD_SLIDE * math.sqrt(slip / math.max(load, K.SLIP_LOAD)))
end

-- The tire's share of the sliding work on what it touches, and that ground's
-- name. The game gives two materials in either order, and 4 is the rubber.
local RUBBER = 4
function T.ground(id1, id2)
  local id = id1 == RUBBER and id2 or id1
  local g = K.GROUND[id]
  if g then return g[2], g[1] end
  return 1, (id == nil or id == -1) and 'none' or 'hard'
end

-- The window of a tire with this much tread: 0 a slick, 1 all blocks. Softer,
-- deeper rubber works cooler.
function T.window(tread)
  local lower = K.WINDOW_TREAD * math.min(math.max(num(tread), 0), 1)
  return K.WINDOW_LOW - lower, K.WINDOW_HIGH - lower
end

-- What the grip and the HUD go by.
function T.effective(t, w)
  return K.EFFECTIVE * (w[1] * t[1] + w[2] * t[2] + w[3] * t[3]) + (1 - K.EFFECTIVE) * t[4]
end

-- How fast a tire this soft wears: 0 hard to 1 soft, 1 with no figure.
function T.softWear(softness)
  return 1 + K.SOFT * (math.min(math.max(num(softness, K.SOFT_EVEN), 0), 1) - K.SOFT_EVEN)
end

-- How fast a zone at `c` C wears against one inside its window.
function T.heatWear(c, low, high, air)
  if c > high then return math.min(1 + K.HOT_WEAR * (c - high) ^ 2, K.HOT_WEAR_MAX) end
  if c < low then return 1 + K.COLD_WEAR * math.min((low - c) / math.max(low - air, 1), 1) end
  return 1
end

-- Wear `amount` (1 a whole tire) into the zones z, by their weights w, and the
-- tire's wear back: their plain mean, at most 1. A zone takes three times its
-- share, so the mean is the amount however it is spread. A zone can pass 1: the
-- cords show there while the rest still holds. t: the zones' C where heat
-- changes wear, nil for not.
function T.wear(z, w, amount, t, low, high, air)
  for i = 1, 3 do
    z[i] = z[i] + 3 * amount * w[i] * (t and T.heatWear(t[i], low, high, air) or 1)
  end
  return math.min((z[1] + z[2] + z[3]) / 3, 1)
end

-- The old single heat: 0 at the air's temperature, 1 at `low`, the bottom of
-- the tire's window.
function T.heat(effective, air, low)
  return math.max(effective - air, 0) / math.max((low or K.WINDOW_LOW) - air, 1)
end

-- How far past `high`, the top of its window, a tire is: 0 in it, 1 from
-- OVERHEAT over.
function T.over(effective, high)
  return math.min(math.max(effective - high, 0) / K.OVERHEAT, 1)
end

-- Where the heat went, in J, summed as long as the table lives: four figures
-- (the zones and the core) for each of slip, flex, brake, air, track and
-- conduction, in that order. A reader keeps its last copy and takes the
-- difference. Passed as `flow`.
T.FLOWS = { 'slip', 'flex', 'brake', 'air', 'track', 'conduction' }
function T.newFlow()
  local f = {}
  for i = 1, 4 * #T.FLOWS do f[i] = 0 end
  return f
end

-- One tire on by dt seconds. t: its four temperatures, changed in place. w: its
-- zone weights. slip: W. load: N. speed: m/s at the tread. brake: the brake's
-- C, nil for none. air: C. rate scales the slip heat the tire keeps: race
-- control's, times the ground's share.
function T.step(t, w, dt, rate, slip, load, speed, brake, air, flow)
  if not (dt > 0) then return end
  load = math.max(num(load), 0)
  slip = T.kept(math.max(num(slip), 0), load) * rate
  speed = math.abs(num(speed))
  local low = air - K.UNDER
  for z = 1, 4 do
    if t[z] ~= t[z] then t[z] = air end
  end

  local n = math.min(math.ceil(dt / K.STEP), K.STEPS)
  local h = dt / n
  local tread = slip * K.SLIP_SURFACE
  local flex = K.ROLL * load * speed
  local coreIn = slip - tread + flex
  local airZone = K.AIR_STILL + K.AIR_SPEED * speed ^ K.AIR_POWER
  local airCore = airZone * K.AIR_CORE
  local road = K.TRACK * math.min(load / K.TRACK_FULL, 1)
  local track = air + K.TRACK_OVER
  local hot = num(brake, -math.huge)
  local perZone, perCore = h / K.ZONE_HEAT, h / K.CORE_HEAT

  for _ = 1, n do
    local a, b, c, k = t[1], t[2], t[3], t[4]
    local disc = K.BRAKE * math.max(hot - k, 0)
    local ab, bc = K.LATERAL * (a - b), K.LATERAL * (b - c)
    local ak, bk, ck = K.CORE * (a - k), K.CORE * (b - k), K.CORE * (c - k)
    local discInner = disc * K.BRAKE_INNER
    local qa = tread * w[1] + discInner - airZone * (a - air) - road * w[1] * (a - track) - ab - ak
    local qb = tread * w[2] - airZone * (b - air) - road * w[2] * (b - track) + ab - bc - bk
    local qc = tread * w[3] - airZone * (c - air) - road * w[3] * (c - track) + bc - ck
    local qk = coreIn + disc - discInner - airCore * (k - air) + ak + bk + ck
    if flow then
      local f = flow
      f[1], f[2], f[3] = f[1] + h * tread * w[1], f[2] + h * tread * w[2], f[3] + h * tread * w[3]
      f[4], f[8] = f[4] + h * (slip - tread), f[8] + h * flex
      f[9], f[12] = f[9] + h * discInner, f[12] + h * (disc - discInner)
      f[13], f[14] = f[13] - h * airZone * (a - air), f[14] - h * airZone * (b - air)
      f[15], f[16] = f[15] - h * airZone * (c - air), f[16] - h * airCore * (k - air)
      f[17], f[18] = f[17] - h * road * w[1] * (a - track), f[18] - h * road * w[2] * (b - track)
      f[19] = f[19] - h * road * w[3] * (c - track)
      f[21], f[22] = f[21] - h * (ab + ak), f[22] + h * (ab - bc - bk)
      f[23], f[24] = f[23] + h * (bc - ck), f[24] + h * (ak + bk + ck)
    end
    t[1] = math.min(math.max(a + qa * perZone, low), K.MAX)
    t[2] = math.min(math.max(b + qb * perZone, low), K.MAX)
    t[3] = math.min(math.max(c + qc * perZone, low), K.MAX)
    t[4] = math.min(math.max(k + qk * perCore, low), K.MAX)
  end
end

return T
