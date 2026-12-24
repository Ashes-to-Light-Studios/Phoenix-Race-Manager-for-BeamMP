-- PhoenixRM: CONTACTS, game side (the server half is
-- server/RaceManager/contacts.lua; the solo test mode is contactlab.lua).
--
-- While the server has it on, this game watches ITS OWN car and sends one
-- RM_Contact for each car it touches: who, how long ago, how fast each car was
-- closing, where each was hit and the damage our car took from it. The server
-- pairs the two games' reports and does all the judging.
--
-- What the engine gives (read in the 0.41 game Lua): every car's VM sends the
-- ids its physics collided with THIS FRAME to map.objects[id].objectCollisions,
-- with its damage figure. A touch can last one frame, so it is read every frame.
-- If a game lists no collisions, overlapping outlines and a damage jump stand
-- in, and the contact is marked inferred.
--
-- For a few seconds after a touch it also watches what becomes of our car: a
-- spin, off the track, stopped, reset. That sends nothing of its own: it rides
-- the next RM_Progress (M.aftermath).

local M = {}

-- Everything tunable, in one place. Seconds, meters, meters a second, joules.
M.TUNE = {
  STEP = 1 / 70,      -- between samples of the cars
  RING = 80,          -- samples kept for each car: about a second
  NEAR = 60,          -- a car further than this from ours is not sampled
  PRE = 0.06,         -- speeds are read this long BEFORE the touch: the hit has
                      -- already changed them by the frame it is seen
  SETTLE = 0.5,       -- damage is read this long after the touch
  STILL = 0.2,        -- and once it has not climbed for this long
  SETTLE_MAX = 1.5,   -- but never later than this
  REJOIN = 1.0,       -- apart this long before the same car is a new contact
  FRESH = 0.15,       -- after a reset the list and speeds are still the old place's
  INFER_WAIT = 0.25,  -- how long the engine gets to name a touch we can see
  INFER_DAMAGE = 100, -- the damage jump that makes an overlap a contact
  LIST = 0.5,         -- between looks at which cars there are
  FLATS = 1,          -- between reads of our car's flat tires
  FLATS_HIT = 0.15,   -- the same while a hit is settling
  FLAT_DAMAGE = 1000, -- what the game adds to the damage figure for each flat
  STAND = 0.7,        -- slower than this a car is standing (the derby's own figure)
  DOOR = 0.55,        -- the driver's door reaches this far either side of the seat
  NOSE = 0.4,         -- corners of the other car this near its closest one touch too
  AFTER = 15,         -- our car is watched this long after a touch: the most
                      -- incidentSeconds can be (rules.lua)
  SPIN_SPEED = 4,     -- slower than this it is not spinning
  SPIN_FACE = 0.17,   -- cosine of 80 degrees between its nose and its travel
  SPIN_TURN = 0.5,    -- cosine of 60: turned this far since the touch. A car
                      -- shoved sideways has not spun
  SPIN_HOLD = 0.15,   -- and for this long
  STOP_HOLD = 1.0,    -- standing this long is stopped
  GROUND = 0.25,      -- between reads of what our wheels are on, while watched
}
local T = M.TUNE

local host = {}
local mode = nil        -- nil | 'log' (our car, others' cars) | 'lab' (all ours)
local clock, tick = 0, 0
local sampleAt, listAt = 0, 0
local told = false      -- "unsupported" sent this run
local cars = {}         -- game id -> { id, sid, mine, veh, ring, hl, hw, flats }
local open = {}         -- "<ours>><theirs>" -> the contact under way
local over = {}         -- the same key -> an overlap the engine has not named
local stale = {}        -- the same key -> a touch from before a reset, still listed
local news = nil        -- what became of our car, not sent yet: { car, spin = when, ... }

function M.init(h) host = h end

local function round(v, n)
  local m = 10 ^ (n or 0)
  return math.floor(v * m + 0.5) / m
end

-- ---------------------------------------------------------------------------
-- Sending
-- ---------------------------------------------------------------------------
local function send(payload)
  if mode == 'lab' and host.labSend then return host.labSend(payload) end
  if host.inMultiplayer() then TriggerServerEvent('RM_Contact', jsonEncode(payload)) end
end

local function unsupported(why)
  if told then return end
  told = true
  if host.inMultiplayer() then
    TriggerServerEvent('RM_Contact', jsonEncode({ unsupported = why }))
  end
end

-- ---------------------------------------------------------------------------
-- The cars, and a second of where each has been
-- ---------------------------------------------------------------------------
-- Which cars count. Log: our own race car against other players'. Lab: every
-- car we own, against each other. Trailers, props and unicycles never do, and
-- neither does anything BeamMP has no id for (traffic).
local function relist()
  listAt = clock + T.LIST
  local own = mode == 'log' and host.ownVehicle() or nil
  local ownId = own and host.vehicleId(own)
  local found = {}
  host.forEachVehicle(nil, function (veh, id)
    local rec = host.mpRecord(id)
    local sid = rec and rec.serverVehicleString
    if type(sid) ~= 'string' or not sid:match('^%d+%-%d+$') then return end
    local mine = host.isOwn(id) == true
    if mode == 'lab' and not mine then return end
    if mode == 'log' and mine and id ~= ownId then return end
    local ok, model = pcall(function () return tostring(veh:getJBeamFilename()) end)
    if (ok and model == 'unicycle') or host.isTowed(veh) then return end
    local car = cars[id]
    if not car or car.sid ~= sid then car = { id = id, sid = sid, ring = {}, flats = 0, flatsAt = 0, freshAt = 0 } end
    car.veh, car.mine, car.model = veh, mine, ok and model or ''
    found[id] = car
  end)
  cars = found
end

-- One car as it is now, into `s`. Inside a pcall: a deleted car throws.
local function readCar(car, s)
  local x, y, hl, hw = host.outline(car.veh, car.id)
  local v, d = car.veh:getVelocity(), car.veh:getDirectionVector()
  local n = math.sqrt(d.x * d.x + d.y * d.y)
  if not x or n < 1e-6 then error('no pose') end
  local o = map and map.objects and map.objects[car.id]
  car.hl, car.hw = hl, hw
  s.x, s.y, s.vx, s.vy, s.hx, s.hy = x, y, v.x, v.y, d.x / n, d.y / n
  s.dmg = o and tonumber(o.damage) or 0
  -- When it last moved, kept with the sample: by the frame a hit is seen, the
  -- hit has moved the car.
  if v.x * v.x + v.y * v.y >= T.STAND * T.STAND then car.movedAt = clock end
  s.moved = car.movedAt or clock
  car.movedAt = s.moved
end

function M.read(car, s)
  return (pcall(readCar, car, s))
end

local function near(car, own)
  if car.mine then return true end
  local a, b = map.objects[car.id], map.objects[own.id]
  if not (a and b and a.pos and b.pos) then return true end
  local dx, dy = a.pos.x - b.pos.x, a.pos.y - b.pos.y
  return dx * dx + dy * dy < T.NEAR * T.NEAR
end

local function sampleAll()
  tick = tick + 1
  local own
  for _, car in pairs(cars) do if car.mine then own = car; break end end
  if not own then return end
  for _, car in pairs(cars) do
    if near(car, own) then
      local slot = tick % T.RING
      local s = car.ring[slot] or {}
      s.k, s.t = nil, clock
      if M.read(car, s) then s.k = tick end
      car.ring[slot] = s
    end
  end
end

local function sample(car, k)
  local s = k > 0 and car.ring[k % T.RING]
  return s and s.k == k and s or nil
end

-- ---------------------------------------------------------------------------
-- The hit, from the samples
-- ---------------------------------------------------------------------------
-- How far apart two outlines are, and the unit vector from a to b along the
-- axis that says so. Negative when they overlap.
local function apart(a, ca, b, cb)
  local dx, dy = b.x - a.x, b.y - a.y
  local best, nx, ny = -math.huge, 0, 0
  for i = 1, 4 do
    local ux, uy
    if i == 1 then ux, uy = a.hx, a.hy
    elseif i == 2 then ux, uy = a.hy, -a.hx
    elseif i == 3 then ux, uy = b.hx, b.hy
    else ux, uy = b.hy, -b.hx end
    local d = dx * ux + dy * uy
    local ra = math.abs(a.hx * ux + a.hy * uy) * ca.hl + math.abs(a.hy * ux - a.hx * uy) * ca.hw
    local rb = math.abs(b.hx * ux + b.hy * uy) * cb.hl + math.abs(b.hy * ux - b.hx * uy) * cb.hw
    local gap = math.abs(d) - ra - rb
    if gap > best then
      best = gap
      if d < 0 then nx, ny = -ux, -uy else nx, ny = ux, uy end
    end
  end
  return best, nx, ny
end
M.apart = apart

-- The line between the cars as they met: the axis that still separated their
-- outlines last. Once they overlap, the axes say how they are crushed instead.
local function meeting(car, other, from)
  local nx, ny
  for k = from, math.max(from - T.RING + 1, 1), -1 do
    local a, b = sample(car, k), sample(other, k)
    if not (a and b) then break end
    local gap, x, y = apart(a, car, b, other)
    nx, ny = x, y
    if gap > 0 then break end
  end
  return nx, ny
end

-- Both cars PRE before the touch, or as far back as we have them together.
local function preTouch(car, other, from, at)
  local a, b
  for k = from, math.max(from - T.RING + 1, 1), -1 do
    local x, y = sample(car, k), sample(other, k)
    if not (x and y) then break end
    a, b = x, y
    if at - x.t >= T.PRE then break end
  end
  return a, b
end

-- The side of a car the direction (nx, ny) points out of.
local function zoneOf(s, nx, ny)
  local f = s.hx * nx + s.hy * ny
  local r = s.hy * nx - s.hx * ny
  if math.abs(f) >= math.abs(r) then return f >= 0 and 'front' or 'rear' end
  return r >= 0 and 'right' or 'left'
end

-- Where a car's driver sits: meters ahead of its middle, and on which side.
-- From the game's own driver camera, so a right-hand-drive car says right. nil
-- for a car that has none.
local function readSeat(car, a)
  local node, _, rightDoor = core_camera.getDriverData(car.veh)
  if not node then return nil end
  local p, n = car.veh:getPosition(), car.veh:getNodePosition(node)
  local dx, dy = p.x + n.x - a.x, p.y + n.y - a.y
  local side = dx * a.hy - dy * a.hx
  -- A seat in the middle: the side its driver climbs in on.
  local door = rightDoor and 'right' or 'left'
  if math.abs(side) > 0.1 then door = side > 0 and 'right' or 'left' end
  return dx * a.hx + dy * a.hy, door
end
function M.seat(car, s)
  local ok, along, door = pcall(readSeat, car, s)
  if ok and along then return along, door end
end

-- Is it our driver's door? The seat against the corners of the other car that
-- are nearest our side. Only a nose or a tail: two cars side by side rub all
-- along the door, and that is not a hit on it.
local function driverDoor(car, other, k, zone, ozone)
  if (zone ~= 'left' and zone ~= 'right') or (ozone ~= 'front' and ozone ~= 'rear') then return false end
  local a, b = sample(car, k), sample(other, k)
  if not (a and b) then return false end
  local seat, door = M.seat(car, a)
  if zone ~= door then return false end
  local near, lo, hi = math.huge, math.huge, -math.huge
  local out = zone == 'right' and 1 or -1
  local pts = {}
  for i = 1, 4 do
    local f, r = i < 3 and other.hl or -other.hl, i % 2 == 0 and other.hw or -other.hw
    local x, y = b.x + b.hx * f + b.hy * r - a.x, b.y + b.hy * f - b.hx * r - a.y
    pts[i] = { along = x * a.hx + y * a.hy, off = (x * a.hy - y * a.hx) * out }
    near = math.min(near, pts[i].off)
  end
  for _, q in ipairs(pts) do
    if q.off <= near + T.NOSE then lo, hi = math.min(lo, q.along), math.max(hi, q.along) end
  end
  return lo <= seat + T.DOOR and hi >= seat - T.DOOR
end

-- ---------------------------------------------------------------------------
-- What became of our car after a touch
-- ---------------------------------------------------------------------------
-- Each thing once. What the car was doing already at the touch is not put down
-- to the touch. Off the track is read from the ground: all its wheels on looser
-- ground than it was on (asphalt to dirt, dirt to grass), so a track with the
-- same dirt beside it as on it never says so.
local function happened(car, what, at)
  if mode == 'lab' then
    -- The lab's own teleports are resets too.
    if host.onAfter and what ~= 'reset' then host.onAfter(car, what, round(clock - at, 2)) end
    return
  end
  if not news or news.car ~= car.sid then news = { car = car.sid } end
  news[what] = at
end

local function spinning(s)
  local v = math.sqrt(s.vx * s.vx + s.vy * s.vy)
  return v >= T.SPIN_SPEED and (s.vx * s.hx + s.vy * s.hy) / v < T.SPIN_FACE
end

local function watch(car, a)
  local w = car.after or {}
  car.after = w
  w.till = clock + T.AFTER
  local spun = spinning(a)
  if not w.hx or (w.spin and not spun) then w.hx, w.hy, w.spin, w.spinAt = a.hx, a.hy, spun, nil end
  w.stop = a.t > a.moved
  if not w.off or (car.ground or 0) <= (w.ground or 0) then w.ground, w.off, w.offAt = car.ground, false, nil end
end

local function follow(car)
  local w, s = car.after, sample(car, tick)
  if not (w and s) then return end
  if clock > w.till + T.STOP_HOLD then car.after = nil; return end
  if not w.spin then
    if spinning(s) and s.hx * w.hx + s.hy * w.hy < T.SPIN_TURN then
      w.spinAt = w.spinAt or clock
      if clock - w.spinAt >= T.SPIN_HOLD then w.spin = true; happened(car, 'spin', w.spinAt) end
    else
      w.spinAt = nil
    end
  end
  if not w.stop and clock - s.moved >= T.STOP_HOLD then w.stop = true; happened(car, 'stop', s.moved) end
end

-- Two reads running: one is a car crossing a curb.
local function onGround(car, ground)
  car.ground = ground
  local w = car.after
  if not w or w.off or not w.ground then return end
  if ground <= w.ground then w.offAt = nil
  elseif not w.offAt then w.offAt = clock
  else w.off = true; happened(car, 'off', w.offAt) end
end

-- For the next RM_Progress: { car, and seconds since each thing }, or nil.
function M.aftermath()
  if not news then return nil end
  local out = { car = news.car }
  for what, at in pairs(news) do
    if what ~= 'car' then out[what] = round(clock - at, 2) end
  end
  news = nil
  return out
end

local function ghosted(car, other)
  return host.isGhost(car.id) or host.isGhost(other.id)
end

local function begin(car, other, from, at, inferred)
  local a, b = preTouch(car, other, from, at)
  local nx, ny = meeting(car, other, from)
  local c = { car = car, other = other, at = at, last = at, climb = at, peak = 0, inferred = inferred }
  if a and nx then
    c.own = a.vx * nx + a.vy * ny
    c.oth = -(b.vx * nx + b.vy * ny)
    c.zone, c.ozone = zoneOf(a, nx, ny), zoneOf(b, -nx, -ny)
    c.base = a.dmg
    c.still = math.max(a.t - a.moved, 0)
    c.door = driverDoor(car, other, from, c.zone, c.ozone)
    watch(car, a)
  else
    -- Touching from the first frame we saw either: no speeds to give.
    c.own, c.oth, c.zone, c.ozone = 0, 0, 'front', 'front'
    c.base = tonumber((map.objects[car.id] or {}).damage) or 0
  end
  c.seen, c.flats = c.base, car.flats or 0
  -- Where on the track: read now, sent once the damage has settled.
  local p = mode == 'log' and host.place and host.place()
  if p then c.lap, c.cp, c.dist = p.lap, p.cp, p.dist and round(p.dist) end
  car.flatsAt = clock + T.FLATS_HIT
  if host.onTouch then host.onTouch(car, other) end
  return c
end

local function finish(c)
  if c.sent then return end
  c.sent = true
  local flats = math.max((c.car.flats or 0) - c.flats, 0)
  send({
    car = c.car.sid, other = c.other.sid, ago = round(clock - c.at, 3),
    own = round(c.own, 2), oth = round(c.oth, 2), zone = c.zone, ozone = c.ozone,
    dmg = math.max(round(c.peak - flats * T.FLAT_DAMAGE), 0), inf = c.inferred or nil,
    still = (c.still or 0) > 0 and round(c.still, 2) or nil, door = c.door or nil,
    lap = c.lap, cp = c.cp, dist = c.dist,
  })
end

-- ---------------------------------------------------------------------------
-- Touches: the engine's, and the ones it did not name
-- ---------------------------------------------------------------------------
-- Just reset, either of them: the touch that is listed is where they WERE, and
-- the speed is the jump's. It counts again once they have been seen apart.
local function fresh(car, other)
  return clock < math.max(car.freshAt, other.freshAt)
end

local function touch(car, other)
  local key = car.id .. '>' .. other.id
  over[key] = nil
  local c = open[key]
  if c then c.last = clock; return end
  if fresh(car, other) then stale[key] = { car = car, id = other.id } end
  if stale[key] or ghosted(car, other) then return end
  open[key] = begin(car, other, tick, clock)
end

local function readTouches(car)
  local o = map.objects[car.id]
  if not o then return end
  local cols = o.objectCollisions
  if cols == nil then return unsupported('this game build lists no collisions on its map data') end
  if type(cols) ~= 'table' then return end
  for key, s in pairs(stale) do
    if s.car == car and not cols[s.id] then stale[key] = nil end
  end
  for otherId in pairs(cols) do
    local other = cars[otherId]
    if other and other ~= car then touch(car, other) end
  end
end

-- Outlines are boxes, a little bigger than the bodies, so an overlap alone is
-- nothing: it takes our damage jumping while they do.
local function infer(car, other)
  local a, b = sample(car, tick), sample(other, tick)
  if not (a and b) then return end
  local dx, dy = b.x - a.x, b.y - a.y
  local reach = car.hl + car.hw + other.hl + other.hw
  local far = dx * dx + dy * dy > reach * reach
  if far and next(over) == nil then return end
  local key = car.id .. '>' .. other.id
  local gap = far and 1 or apart(a, car, b, other)
  local c, st = open[key], over[key]
  if gap > 0 then
    -- Kept while a jump waits its turn: a hit bounces the cars apart at once.
    if st and not st.hit then over[key] = nil end
  elseif c then
    if c.inferred then c.last = clock end
    return
  elseif not st then
    if ghosted(car, other) or fresh(car, other) then return end
    local was = sample(car, tick - 1)
    st = { dmg = was and was.dmg or a.dmg }
    over[key] = st
  end
  if not st then return end
  if not st.hit then
    if a.dmg - st.dmg >= T.INFER_DAMAGE then st.hit, st.from = clock, tick end
  elseif clock - st.hit >= T.INFER_WAIT then
    over[key] = nil
    -- From the hit's own sample: by now they may have bounced apart.
    if not c then open[key] = begin(car, other, st.from, st.hit, true) end
  end
end

-- ---------------------------------------------------------------------------
-- Damage: read once it settles, less what a flat adds, whatever a reset does
-- ---------------------------------------------------------------------------
-- In the vehicle VM: level-one long string, `rm` names (scope_test).
-- With the flats, what the wheels are on: 1 a road, 2 loose, 3 grass, the
-- hardest any wheel has; 0 with most of them in the air. The numbers are the
-- game's (lua/common/particles.json): 4 is the tire's own rubber, 14 to 22 are
-- dirt, sand, mud, gravel, grass (20), ice and snow, 17 a sandy road.
M.FLATS_READ = [=[
pcall(function ()
  local rmFlats, rmAll, rmOn, rmGround = 0, 0, 0, 3
  for _, rmW in pairs(wheels.wheels or {}) do
    if rmW.isTireDeflated then rmFlats = rmFlats + 1 end
    rmAll = rmAll + 1
    local rmId = rmW.contactMaterialID1
    if rmId == 4 then rmId = rmW.contactMaterialID2 end
    if rmId and rmId >= 0 then
      rmOn = rmOn + 1
      local rmKind = rmId == 20 and 3 or (rmId >= 14 and rmId <= 22 and rmId ~= 17) and 2 or 1
      if rmKind < rmGround then rmGround = rmKind end
    end
  end
  if rmOn * 2 <= rmAll then rmGround = 0 end
  obj:queueGameEngineLua(string.format('raceManager.onContactFlats(%d,%d,%d)', obj:getID(), rmFlats, rmGround))
end)
]=]

local function askFlats(car, wait)
  car.flatsAt = clock + wait
  pcall(function () car.veh:queueLuaCommand(M.FLATS_READ) end)
end

function M.onFlats(id, flats, ground)
  local car = cars[id]
  if not car then return end
  car.flats = tonumber(flats) or 0
  ground = tonumber(ground) or 0
  if ground > 0 then onGround(car, ground) end
end

local function settle(c)
  local o = map and map.objects and map.objects[c.car.id]
  local dmg = o and tonumber(o.damage)
  if dmg then
    -- A figure that fell is a reset we were not told of: what it had reached
    -- is what the hit did.
    if dmg < c.seen - 1 then return finish(c) end
    c.seen = dmg
    if dmg - c.base > c.peak then
      if dmg - c.base > c.peak * 1.02 + 20 then c.climb = clock end
      c.peak = dmg - c.base
    end
  end
  local age = clock - c.at
  if age >= T.SETTLE_MAX or (age >= T.SETTLE and clock - c.climb >= T.STILL) then finish(c) end
end

-- A reset zeroes the damage and moves the car: what a hit had done by then is
-- sent at once, and nothing measured before it counts for the next.
function M.onReset(id)
  if not mode then return end
  local car = cars[id]
  if not car then return end
  for key, c in pairs(open) do
    if c.car == car then finish(c) end
    if c.car == car or (c.other == car and c.sent) then open[key] = nil end
  end
  for key in pairs(over) do
    if key:match('^' .. id .. '>') or key:match('>' .. id .. '$') then over[key] = nil end
  end
  if car.after then car.after = nil; happened(car, 'reset', clock) end
  car.ring, car.flats, car.freshAt, car.movedAt = {}, 0, clock + T.FRESH, nil
end

function M.forget(id)
  if not mode then return end
  M.onReset(id)
  for key, s in pairs(stale) do
    if s.car.id == id or s.id == id then stale[key] = nil end
  end
  cars[id] = nil
end

-- ---------------------------------------------------------------------------
-- On, off, and every frame
-- ---------------------------------------------------------------------------
-- RM_ContactLog from the server: 'on', 'lab' or 'off'. The same word twice (a
-- UI reload asks again) keeps the run going.
function M.onLog(raw)
  local want = raw == 'on' and 'log' or raw == 'lab' and 'lab' or nil
  if want == mode then
    if mode and host.onMode then host.onMode(mode) end
    return
  end
  mode, cars, open, over, stale, told, news = want, {}, {}, {}, {}, false, nil
  sampleAt, listAt = 0, 0
  if host.onMode then host.onMode(mode) end
end

function M.mode() return mode end
function M.cars() return cars end

function M.update(dt)
  if not mode then return end
  clock = clock + dt
  if clock >= listAt then relist() end
  if not (map and type(map.objects) == 'table') then return unsupported('no map data in this game') end
  local due = clock >= sampleAt
  if due then
    sampleAt = math.max(sampleAt + T.STEP, clock)
    sampleAll()
  end
  for _, car in pairs(cars) do
    if car.mine then
      readTouches(car)
      if due then
        for _, other in pairs(cars) do
          if other ~= car then infer(car, other) end
        end
        follow(car)
      end
      if clock >= car.flatsAt then askFlats(car, car.after and T.GROUND or T.FLATS) end
    end
  end
  for key, c in pairs(open) do
    if not c.sent then
      settle(c)
      if c.car.flatsAt > clock + T.FLATS_HIT then c.car.flatsAt = clock + T.FLATS_HIT end
    elseif clock - c.last > T.REJOIN then
      open[key] = nil
    end
  end
  if host.onFrame then host.onFrame(dt, cars) end
end

return M
