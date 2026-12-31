-- Headless test of the AI driver: raceManager/racingline.lua (the line) and the
-- arithmetic of lua/vehicle/extensions/raceManager/racer.lua, driving cars that are
-- six lines of physics. What must hold:
--
--   * the line stays inside its room and bends less than the middle of the road
--   * a driver laps an oval and a twisty circuit without leaving the road, at a speed
--     worth racing, and does not know the car's grip or steering beforehand
--   * a better driver is quicker
--   * a speed limit is kept, and a driver told to hold stands still
--   * a slower car is passed without touching it, and a standing one as well
--   * eight cars from a grid finish their laps
--   * given the speed a lap was driven at, they drive it so: quicker than by their own
--     reckoning, slow where it was slow for no reason the line shows, and slower where
--     they came to grief
--
-- Run from the repo root: lua tests/racer_test.lua

local R = dofile('lua/vehicle/extensions/raceManager/racer.lua')
local Line = dofile('lua/ge/extensions/raceManager/racingline.lua')
local checks, fails = 0, 0
local TRACE = os.getenv("TRACE")
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local function oval(half, r, width)
  local g = {}
  local function add(x, y, hx, hy) g[#g + 1] = { x = x, y = y, z = 0, hx = hx, hy = hy, width = width } end
  add(-half, -r, 1, 0) add(half, -r, 1, 0) add(half + r, 0, 0, 1) add(half, r, -1, 0) add(-half, r, -1, 0) add(-half - r, 0, 0, -1)
  return g
end
local function twisty()
  local p = {}
  for a = 0, 359, 2 do
    local t = math.rad(a)
    local r = 130 + 38 * math.sin(3 * t) + 14 * math.cos(5 * t)
    p[#p + 1] = { x = r * math.cos(t), y = r * math.sin(t), z = 0, left = 5.5, right = 5.5 }
  end
  return p
end

-- A car: steering turns it with a lag, grip bounds what the tires do together.
local function newCar(x, y, hx, hy, grip, lock)
  return { x = x, y = y, h = math.atan(hy, hx), v = 0, slide = 0, yaw = 0, wheel = 0, grip = grip or 1.0, lock = lock or 0.2, steer = 0 }
end
local function view(c)
  local fx, fy = math.cos(c.h), math.sin(c.h)
  -- `slide` is the speed to the left the tires could not hold.
  return { x = c.x, y = c.y, fx = fx, fy = fy, vx = fx * c.v - fy * c.slide, vy = fy * c.v + fx * c.slide, yaw = c.yaw, wheel = c.wheel }
end
local function move(c, u, gas, brake, reverse, dt)
  c.steer = c.steer + (u - c.steer) * math.min(dt / 0.08, 1)
  local a = c.grip * 9.81
  local want = -c.steer * c.lock * c.v * c.v           -- side acceleration, left
  local push = gas * math.min(9, 180 / math.max(c.v, 1)) - brake * 11
  -- The tires have so much to give, shared between turning and speeding up or slowing.
  local share = math.min(a / math.max(math.sqrt(want * want + push * push), 1e-6), 1)
  local side, left = want * share, math.abs(push) * share
  local ax = push * share - 0.0004 * c.v * c.v
  if reverse then ax = -3 end
  c.v = c.v + ax * dt
  if not reverse and c.v < 0 then c.v = 0 end
  local held = math.abs(c.v) > 0.5 and side / c.v or 0
  c.yaw = c.yaw + ((math.abs(want) > a and held * 0.95 or held) - c.yaw) * math.min(dt / 0.1, 1)
  c.wheel = c.v * (push > left and 1.3 or 1)
  c.h = c.h + c.yaw * dt
  local s = view(c)
  c.x, c.y = c.x + s.vx * dt, c.y + s.vy * dt
end

local function bending(L)
  local sum = 0
  for i = 1, L.n do sum = sum + L.k[i] ^ 2 * L.len[i] end
  return sum
end

-- Every driver on one line for a while. What each did.
local function race(L0, cars, seconds, each)
  local dt = 1 / 60
  local out = {}
  for i, e in ipairs(cars) do
    e.line = R.newLine(L0, true)
    R.setLine(e.d, e.line)
    if e.d.go == false then e.d.go = not e.hold end
    out[i] = { laps = 0, wide = -9, touch = math.huge, best = math.huge, top = 0, dist = 0 }
  end
  for step = 1, seconds * 60 do
    for i, e in ipairs(cars) do
      if step % 4 == 1 then
        local list = {}
        for j, o in ipairs(cars) do
          if j ~= i then
            local q, t, off = R.locate(e.line, o.car.x, o.car.y, nil)
            list[#list + 1] = { s = e.line.s[q] + t, off = off, v = o.car.v, length = 4.5, width = 1.9 }
          end
        end
        R.traffic(e.d, list, e.d.s or 0, e.car.v)
      end
      local before = e.d.s
      local u, gas, brake, back = R.drive(e.d, view(e.car), dt)
      move(e.car, u, gas, brake, back, dt)
      local r = out[i]
      if before and before - e.d.s > e.line.total * 0.5 then
        if r.from then r.best, r.last = math.min(r.best, step * dt - r.from), step * dt - r.from end
        r.laps, r.from = r.laps + 1, step * dt
      end
      local q = e.d.i
      if step > 60 then
        local w = math.max(e.d.at - e.line.right[q], -e.d.at - e.line.left[q])
        if w > r.wide then
          r.wide = w
          r.where = string.format("s %.0f v %.1f top %.1f off %.1f of %.1f/%.1f want %.1f k %.3f grip %.2f slid %.2f at %.0f s", e.d.s, e.car.v, e.line.v[q], e.d.at, e.line.left[q], e.line.right[q], e.d.off, e.line.k[q], e.d.grip, e.d.slid, step * dt)
        end
      end
      r.top = math.max(r.top, e.car.v)
      for j, o in ipairs(cars) do
        if j ~= i then
          -- Boxes, along and across the car.
          local s = view(e.car)
          local dx, dy = o.car.x - e.car.x, o.car.y - e.car.y
          local along, across = math.abs(dx * s.fx + dy * s.fy), math.abs(dx * s.fy - dy * s.fx)
          local clear = math.max(along - 4.5, across - 1.9)
          if TRACE and #cars == 8 and clear < -0.15 and i < j and not (r.met and r.met[j] and step - r.met[j] < 60) then
            local function who(q) return string.format("%d s %.0f v %.1f at %.2f off %.2f want %.2f cap %s side %s", q, cars[q].d.s, cars[q].car.v, cars[q].d.at, cars[q].d.off, cars[q].d.want, tostring(cars[q].d.cap and math.floor(cars[q].d.cap * 10) / 10), tostring(cars[q].d.side)) end
            print(string.format("MET %.1f s | %s | %s", step * dt, who(i), who(j)))
          end
          if clear < -0.15 and i < j then
            r.met = r.met or {}
            if step - (r.met[j] or -999) > 60 then r.grazes = (r.grazes or 0) + 1 end
            r.met[j] = step
          end
          r.touch = math.min(r.touch, clear)
        end
      end
    end
    if TRACE == '1' and #cars == 1 and step % 30 == 0 then
      local d, c = cars[1].d, cars[1].car
      print(string.format("%5.1f s %6.1f off %5.2f v %5.1f top %5.1f u %5.2f true %5.2f grip %.2f gain %.3f slid %.2f err %.2f most %.2f used %.2f lat %.2f", step * dt, d.s, d.at, c.v, d.line.v[d.i], d.u, c.steer, d.grip, d.gain, d.slid, d.at - d.off, d.most or 0, math.abs(c.yaw * c.v) / 9.81 / d.grip, math.abs(c.yaw * c.v) / 9.81))
    end
    if TRACE == "2" and #cars == 2 and step % 20 == 0 then
      local d, c, o = cars[1].d, cars[1].car, cars[2]
      print(string.format("%5.1f s %6.1f v %5.1f off %5.2f want %5.2f cap %s | s %6.1f v %5.1f off %5.2f", step * dt, d.s, c.v, d.at, d.want, tostring(d.cap and math.floor(d.cap * 10) / 10), o.d.s, o.car.v, o.d.at))
    end
    if each then each(step * dt, cars, out) end
  end
  return out
end

-- ===========================================================================
-- 1. The line
-- ===========================================================================
local ov = Line.build(Line.fromGates(oval(60, 40, 14)), true, true)
local tw = Line.build(twisty(), true)
check(ov and tw and #ov % 5 == 0, 'both tracks give a line')
for name, flat in pairs({ oval = ov, twisty = tw }) do
  local L = R.newLine(flat, true)
  local worst = math.huge
  for i = 1, L.n do worst = math.min(worst, L.left[i], L.right[i]) end
  check(worst > 1, name .. ': the line keeps off the edges')
end
local middle = {}
for _, p in ipairs(twisty()) do for _, k in ipairs({ 'x', 'y', 'z', 'left', 'right' }) do middle[#middle + 1] = p[k] end end
check(bending(R.newLine(tw, true)) < 0.75 * bending(R.newLine(middle, true)), 'it bends a good deal less than the middle of the road')

-- A RECORDED LAP is driven where it was, however wide the road is said to be, and a wall
-- beside it ends the room. Flat ground here, a bank on the right that climbs 4 m in 10.
do
  local out, gates = {}, {}
  for _, p in ipairs(twisty()) do out[#out + 1] = p.x out[#out + 1] = p.y end
  for q = 1, 4 do
    local a, b = twisty()[q * 45], twisty()[q * 45 % 180 + 1]
    gates[q] = { x = a.x, y = a.y, z = 0, hx = b.x - a.x, hy = b.y - a.y, width = 30 }
  end
  -- A wall along x = 100, 2 m or more from the lap where that passes it.
  local function ray(x, _, _, dx, _, _, most)
    if dx * (100 - x) <= 0 then return nil end
    local d = (100 - x) / dx
    return d < most and d or nil
  end
  local flat = Line.course({ gates = gates, outline = out, closed = true, road = 20, clear = Line.clearance(ray, function () return 0 end) })
  local L, D = R.newLine(flat, true), {}
  for _, p in ipairs(twisty()) do for _, k in ipairs({ 'x', 'y', 'z', 'left', 'right' }) do D[#D + 1] = p[k] end end
  local lap, moved, through, walled = R.newLine(D, true), 0, 0, 0
  for i = 1, L.n do
    local _, _, _, d = R.locate(lap, L.x[i], L.y[i])
    moved = math.max(moved, d)
    -- To the wall, along the line's own left and right.
    for side = -1, 1, 2 do
      local nx, room = side * L.ty[i], side > 0 and L.right[i] or L.left[i]
      local d2 = math.abs(nx) > 0.05 and (100 - L.x[i]) / nx or -1
      if d2 > 0 and d2 < 9 then walled = walled + 1 if room > d2 + 1 then through = through + 1 end end
    end
  end
  check(moved < 1.5, string.format('a recorded lap stays where it was driven (%.1f m)', moved))
  check(walled > 5 and through == 0, string.format('no room goes through a wall (%d of %d points)', through, walled))
  local bank = Line.clearance(function (x, _, z, dx, _, dz, most)
    -- Ground that climbs from x = 0 at two in five.
    if dx <= 0 then return nil end
    local d = (0.4 * math.max(x, 0) - z) / (dz - 0.4 * dx)
    return x + dx * d > 0 and d > 0 and d < most and d or nil
  end, function (x) return 0.4 * math.max(x, 0) end)
  check(bank(-2, 0, 0, 1, 0, 10) == 10, 'a banked road is not taken for a wall: ' .. bank(-2, 0, 0, 1, 0, 10))
  -- Sideways on dirt is how one drives there, on a road it is a slide.
  local function slides(loose)
    local d = R.newDriver({ skill = 1 })
    R.setLine(d, R.newLine(flat, true))
    d.go = true
    local c = { x = L.x[1], y = L.y[1], fx = L.tx[1], fy = L.ty[1], wheel = 16, loose = loose }
    -- 0.4 radians: the nose that far left of the way it goes.
    local h = math.atan(L.ty[1], L.tx[1])
    c.fx, c.fy, c.vx, c.vy, c.yaw = math.cos(h + 0.4), math.sin(h + 0.4), 15 * L.tx[1], 15 * L.ty[1], 0.35
    for _ = 1, 20 do R.drive(d, c, 1 / 60) end
    return d.slid
  end
  check(slides(0) > 0.2 and slides(1) == 0, string.format('0.4 rad sideways: a slide on a road (%.2f), not on dirt (%.2f)', slides(0), slides(1)))
end

-- ===========================================================================
-- 2. Lapping, with a grip and a steering the driver was not told
-- ===========================================================================
local function solo(flat, skill, grip, lock, seconds)
  local L = R.newLine(flat, true)
  return race(flat, { { d = R.newDriver({ skill = skill }), car = newCar(L.x[1], L.y[1], L.tx[1], L.ty[1], grip, lock) } }, seconds)[1]
end
for _, t in ipairs({ { 'oval', ov, 90 }, { 'twisty', tw, 150 } }) do
  for _, car in ipairs({ { 0.7, 0.14 }, { 1.0, 0.2 }, { 1.4, 0.3 } }) do
    local r = solo(t[2], 0.8, car[1], car[2], t[3])
    local L = R.newLine(t[2], true)
    R.profile(L, car[1])
    local ideal = 0
    for i = 1, L.n do ideal = ideal + L.len[i] / math.min(L.v[i], 50) end
    check(r.laps >= 2 and r.wide < 0.5, string.format('%s, grip %.1f: stays on the road (%d laps, %.1f m over the edge, %s)', t[1], car[1], r.laps, r.wide, r.where or ""))
    check(r.best < ideal * 1.3, string.format('%s, grip %.1f: a lap worth racing (%.1f s, the tires allow %.1f)', t[1], car[1], r.best, ideal))
  end
end
if TRACE == '3' then TRACE = '1' end
local good, poor = solo(tw, 1, 1, 0.2, 120), solo(tw, 0.2, 1, 0.2, 120)
if TRACE == '1' then TRACE = nil end
check(good.best < poor.best * 0.97, string.format('skill shows on the clock (%.1f against %.1f s)', good.best, poor.best))

-- ===========================================================================
-- 3. Doing as told
-- ===========================================================================
do
  local L = R.newLine(ov, true)
  local e = { d = R.newDriver({}), car = newCar(L.x[1], L.y[1], L.tx[1], L.ty[1]) }
  e.d.limit = 80 / 3.6
  local r = race(ov, { e }, 40)[1]
  check(r.top < 82 / 3.6 and r.top > 74 / 3.6, string.format('a speed limit is kept (%.0f km/h)', r.top * 3.6))
  local h = { d = R.newDriver({}), hold = true, car = newCar(L.x[1], L.y[1], L.tx[1], L.ty[1]) }
  race(ov, { h }, 5)
  check(math.abs(h.car.v) < 0.01, 'told to hold, it stands')
end

-- ===========================================================================
-- 4. Other cars
-- ===========================================================================
local function placed(L, at, side, o)
  local i, t = R.ahead(L, 1, 0, at)
  o.car = newCar(L.x[i] + L.tx[i] * t + L.ty[i] * side, L.y[i] + L.ty[i] * t - L.tx[i] * side, L.tx[i], L.ty[i], o.grip, 0.2)
  return o
end
do
  local L = R.newLine(ov, true)
  local slow = placed(L, 40, 0, { d = R.newDriver({ skill = 0.5 }) })
  slow.d.limit = 14
  local quick = placed(L, 0, 0, { d = R.newDriver({ skill = 0.9, nerve = 0.7 }) })
  local r = race(ov, { quick, slow }, 60)
  check(r[1].laps >= r[2].laps + 1, string.format('a slow car is passed (%d laps against %d)', r[1].laps, r[2].laps))
  check(r[1].touch > 0, string.format('without touching it (%.2f m)', r[1].touch))
  local parked = placed(L, 60, 0, { d = R.newDriver({}), hold = true })
  local q2 = placed(L, 0, 0, { d = R.newDriver({ skill = 0.9 }) })
  r = race(ov, { q2, parked }, 55)
  if TRACE then print('parked: ' .. r[1].where) end
  check(r[1].laps >= 2 and r[1].touch > 0, string.format('and a standing one (%d laps, %.2f m)', r[1].laps, r[1].touch))
end
do
  local L = R.newLine(tw, true)
  local cars = {}
  for n = 1, 8 do
    cars[n] = placed(L, 90 - 8 * n, n % 2 == 0 and 2 or -2, { grip = 0.95 + 0.01 * n, d = R.newDriver({ skill = 0.5 + 0.06 * n, nerve = 0.3 + 0.08 * n, seed = n }) })
  end
  local r = race(tw, cars, 150)
  local worst, laps, hits = -99, 99, 0
  for n = 1, 8 do
    worst, laps = math.max(worst, r[n].wide), math.min(laps, r[n].laps)
    hits = hits + (r[n].grazes or 0)
  end
  check(laps >= 3, 'eight cars: everybody laps (' .. laps .. ')')
  check(worst < 1, string.format('eight cars: nobody far off the road (%.1f m)', worst))
  -- These cars pass through each other: a brush that would push them apart in the
  -- game counts in full. One for every eight laps driven is racing.
  local driven = 0
  for n = 1, 8 do driven = driven + r[n].laps end
  check(hits * 8 <= driven, string.format('eight cars: hardly a touch (%d in %d laps)', hits, driven))
end

-- ===========================================================================
-- 5. Knocked by another car
-- ===========================================================================
do
  local d = R.newDriver({ skill = 0.8 })
  local L = R.newLine(ov, true)
  local e = placed(L, 0, 0, { d = d, grip = 0.9 })
  race(ov, { e }, 45)
  local before = d.grip
  local worst = -9
  for step = 1, 60 * 20 do
    local u, gas, brake, back = R.drive(d, view(e.car), 1 / 60)
    move(e.car, u, gas, brake, back, 1 / 60)
    -- Spun by a push from behind, three times.
    if step % 360 < 12 then e.car.yaw, e.car.v = 2.5, math.max(e.car.v - 0.4, 3) end
    worst = math.max(worst, d.grip)
  end
  check(worst < before * 1.1, string.format('a knock is not taken for grip (%.2f before, %.2f at most after)', before, worst))
  check(d.grip > before * 0.85, string.format('nor for a lack of it (%.2f)', d.grip))
end

-- ===========================================================================
-- 6. At the speed somebody drove it
-- ===========================================================================
do
  -- The person: the middle of the twisty road, near the limit of a car with grip 1, and
  -- over a jump at 12 m/s.
  local pts, flat = twisty(), {}
  for _, p in ipairs(pts) do for _, k in ipairs({ 'x', 'y', 'z', 'left', 'right' }) do flat[#flat + 1] = p[k] end end
  local L = R.newLine(flat, true)
  R.profile(L, 0.93)
  local out, pace, half = {}, {}, nil
  for i = 1, L.n do
    out[#out + 1], out[#out + 2] = L.x[i], L.y[i]
    if L.s[i] > L.total * 0.5 and L.s[i] < L.total * 0.5 + 40 then L.v[i] = 12 half = half or i end
  end
  out[#out + 1], out[#out + 2] = out[1], out[2]
  -- Braking and pulling away as a car does.
  for _ = 1, 2 do
    for i = L.n, 1, -1 do local j = R.wrap(L, i + 1) L.v[i] = math.min(L.v[i], math.sqrt(L.v[j] ^ 2 + 2 * 6 * L.len[i])) end
    for i = 1, L.n do local j = R.wrap(L, i - 1) L.v[i] = math.min(L.v[i], math.sqrt(L.v[j] ^ 2 + 2 * 5 * L.len[j])) end
  end
  local steps = 200
  for i = 0, steps do
    local q = R.ahead(L, 1, 0, math.min(L.total * i / steps, L.total - 0.01))
    pace[i + 1] = math.min(L.v[q], 45)
  end
  local gates = {}
  for q = 1, 4 do
    local i = math.floor(L.n * q / 4)
    gates[q] = { x = L.x[i], y = L.y[i], z = 0, hx = L.tx[i], hy = L.ty[i], width = 11 }
  end
  gates[4] = { x = L.x[1], y = L.y[1], z = 0, hx = L.tx[1], hy = L.ty[1], width = 11 }
  local line, ref = Line.course({ gates = gates, outline = out, pace = pace, closed = true, road = 11 })
  check(ref and #ref == #line / 5, 'the pace comes with the line, point for point')
  local free, none = Line.course({ gates = gates, outline = out, closed = true, road = 11 })
  check(free and none == nil, 'without one there is none')
  local PL = R.newLine(line, true, ref)
  local far = 0
  for i = 1, PL.n do local _, _, _, d = R.locate(L, PL.x[i], PL.y[i]) far = math.max(far, d) end
  check(far < 1.5, string.format('the line is the lap as driven (%.1f m off it)', far))
  local person = 0
  for i = 1, PL.n do person = person + PL.len[i] / math.max(PL.ref[i], 1) end

  local function drive(skill, grip, seconds, before)
    local keep = R.newLine
    R.newLine = function (l, c) return keep(l, c, ref) end
    local e = { d = R.newDriver({ skill = skill }), car = newCar(PL.x[1], PL.y[1], PL.tx[1], PL.ty[1], grip or 1, 0.2) }
    if before then before(e, keep(line, true, ref)) end
    local slow = 0
    local r = race(line, { e }, seconds or 160, function (t)
      local s = e.d.s / PL.total
      if t > 55 and s > 0.51 and s < 0.52 then slow = math.max(slow, e.car.v) end
    end)[1]
    R.newLine = keep
    return r, slow, e
  end
  local ace, over = drive(1)
  check(ace.wide < 0.6, 'on the road: ' .. tostring(ace.where))
  check(ace.last < person * 1.06, string.format('the best of them does the lap as the person did (%.1f of %.1f s)', ace.last, person))
  check(over < 13.5, string.format('and is as slow over the jump, which the line does not show (%.1f m/s)', over))
  local fair, poor = drive(0.6), drive(0)
  check(ace.last < fair.last and fair.last < poor.last, string.format('skill is how much of it (%.1f, %.1f, %.1f s)', ace.last, fair.last, poor.last))
  check(fair.last < person * 1.15, string.format('and at 60%% that is still a race (%.1f of %.1f s)', fair.last, person))
  check(poor.last < person * 1.4 and poor.last > person * 1.12, string.format('at none it is not (%.1f s)', poor.last))
  local worse = drive(0.8, 0.75, 150)
  check(worse.wide < 2.5 and worse.laps >= 2, string.format('a car with less grip than the person\'s finds out (%.1f m over the edge, %d laps)', worse.wide, worse.laps))
  -- Put back at a place: slower there, and nowhere else.
  local d = R.newDriver({ skill = 1 })
  local M1 = R.newLine(line, true, ref)
  R.setLine(d, M1)
  local was = {}
  for i = 1, M1.n do was[i] = M1.v[i] end
  d.i = 100
  R.slower(d, 0.08)
  check(math.abs(M1.v[98] / was[98] - 0.92) < 0.01 and M1.v[140] == was[140], 'where it went wrong it is driven slower, elsewhere as before')
  R.slower(d, 0.08)
  check(M1.v[98] / was[98] < 0.86 and #d.spots == 1, 'and slower still the second time')
  local M2 = R.newLine(line, true, ref)
  R.setLine(d, M2)
  check(M2.v[98] / was[98] < 0.86, 'on the next line it is sent too')
  -- A way through the pits: its own reckoning there, the pace everywhere else.
  local stall = { x = PL.x[60] + PL.ty[60] * 12, y = PL.y[60] - PL.tx[60] * 12, hx = PL.tx[60], hy = PL.ty[60] }
  local by, part, rest = Line.detour(line, { stop = stall, closed = true, pace = ref })
  local own, theirs = 0, 0
  for i = 1, #by / 5 do
    if i >= part.from and i <= part.to then own = own + (rest[i] ~= 0 and 1 or 0) else theirs = theirs + (rest[i] == 0 and 1 or 0) end
  end
  check(rest and #rest == #by / 5 and own == 0 and theirs == 0, 'by way of a stall: ' .. own .. ' and ' .. theirs .. ' points with the wrong idea')
end

print(string.format('racer_test: %d checks, %d failures', checks, fails))
os.exit(fails == 0 and 0 or 1)
