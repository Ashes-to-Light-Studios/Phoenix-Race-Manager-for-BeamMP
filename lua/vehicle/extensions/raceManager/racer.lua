-- Phoenix Race Manager: AN AI DRIVER, vehicle side. Follows a line it is sent
-- (raceManager/racingline.lua), as fast as the car's own grip allows and no faster
-- than it is told, and races whoever it meets on the way.
--
-- WITH A PACE, the speed somebody drove that line at, it drives to that instead: it knows
-- of the jumps, the holes and the dirt what no arithmetic on a line can. Skill is how
-- much of it they manage. Where they come to grief all the same they are slower next time.
--
-- WHY NOT THE GAME'S AI: it drives on the map's roads, which a race track seldom has,
-- and given a path of its own it either moves the car to the path's start (no use on
-- a grid) or runs into a road network that is not there.
--
-- Everything above "THE GAME'S SIDE" is plain arithmetic on a state it is handed, so
-- tests/racer_test.lua drives it with no game. Offsets are meters to the RIGHT of the
-- line, curvature and yaw are positive to the LEFT.

local M = {}
local min, max, abs, sqrt, floor = math.min, math.max, math.abs, math.sqrt, math.floor
local G = 9.81

-- LOOSE GROUND holds a car better the more it slides and the further its wheels are turned:
-- 0.66 g with the wheels near straight, 0.95 g well sideways, for a race truck on dirt.
-- What on a road says the tires have had enough is how one drives there. All of these are
-- on top of what a road gets:
local SPIN = 0.26            -- wheelspin before easing off
local LEAN = 0.8             -- bend asked of the tires, of what they are known to hold
local PUSH = 1.5             -- bend asked beyond what comes before it counts as a slide
local DRIFT = 0.5            -- and radians sideways

local function clamp(v, lo, hi) return v < lo and lo or v > hi and hi or v end

-- ---------------------------------------------------------------------------
-- The line
-- ---------------------------------------------------------------------------
-- `flat`: x, y, z, room to the left, room to the right, for each point. `pace`: the
-- speed it was driven at for each, 0 where nobody did.
function M.newLine(flat, closed, pace)
  local n = floor(#flat / 5)
  local L = { n = n, closed = closed, x = {}, y = {}, z = {}, left = {}, right = {},
    s = {}, len = {}, tx = {}, ty = {}, k = {}, slope = {}, v = {}, ease = {},
    ref = pace and #pace == n and pace or nil }
  for i = 1, n do
    local o = (i - 1) * 5
    L.x[i], L.y[i], L.z[i], L.left[i], L.right[i] = flat[o + 1], flat[o + 2], flat[o + 3], flat[o + 4], flat[o + 5]
  end
  local s = 0
  for i = 1, n do
    local j = i < n and i + 1 or (closed and 1 or n)
    local dx, dy = L.x[j] - L.x[i], L.y[j] - L.y[i]
    local d = sqrt(dx * dx + dy * dy)
    L.s[i], L.len[i] = s, d
    if d < 1e-6 then
      L.tx[i], L.ty[i], L.slope[i] = L.tx[i - 1] or 1, L.ty[i - 1] or 0, 0
    else
      L.tx[i], L.ty[i], L.slope[i] = dx / d, dy / d, (L.z[j] - L.z[i]) / d
    end
    s = s + d
  end
  L.total = s
  for i = 1, n do
    local p = i > 1 and i - 1 or (closed and n or 1)
    local cross = L.tx[p] * L.ty[i] - L.ty[p] * L.tx[i]
    L.k[i] = p ~= i and cross / max((L.len[p] + L.len[i]) * 0.5, 0.5) or 0
  end
  -- Centimeters of rounding are corners at this spacing. Evened out twice.
  for _ = 1, 2 do
    local k = {}
    for i = 1, n do k[i] = (L.k[M.wrap(L, i - 1)] + 2 * L.k[i] + L.k[M.wrap(L, i + 1)]) * 0.25 end
    L.k = k
  end
  for i = 1, n do L.ease[i] = 1 end
  -- What the tires held, in all but the wildest tenth of the corners.
  if L.ref then
    local held = {}
    for i = 1, n do
      local g = L.ref[i] ^ 2 * abs(L.k[i]) / G
      if g > 0.25 then held[#held + 1] = g end
    end
    table.sort(held)
    L.need = held[max(floor(#held * 0.9), 1)]
  end
  return L
end

function M.wrap(L, i)
  if L.closed then return (i - 1) % L.n + 1 end
  return clamp(i, 1, L.n)
end

-- The speed the line can be driven at with this much grip, into L.v. Braking is
-- worked backwards from every corner, sharing the grip with what the corner uses.
-- `share`: of a recorded pace, where there is one.
function M.profile(L, grip, top, share)
  local v, a = L.v, grip * G
  local ref = share and L.ref
  for i = 1, L.n do
    local r = ref and ref[i] or 0
    v[i] = (r > 0 and r * share or min(sqrt(a / max(abs(L.k[i]), 1e-5)), top or 120)) * L.ease[i]
  end
  if not L.closed then v[L.n] = min(v[L.n], top or 120) end
  for _ = 1, L.closed and 2 or 1 do
    for i = L.closed and L.n or L.n - 1, 1, -1 do
      local j = M.wrap(L, i + 1)
      local side = min(v[j] * v[j] * abs(L.k[i]) / a, 1)
      local brake = 0.72 * a * sqrt(max(1 - side * side, 0.05)) + G * L.slope[i]
      -- Somebody braked harder here, so it can be done.
      if ref and ref[i] > 0 and ref[j] > 0 and L.len[i] > 0 then
        brake = max(brake, min((ref[i] ^ 2 - ref[j] ^ 2) / (2 * L.len[i]) * 1.05, 1.35 * a))
      end
      v[i] = min(v[i], sqrt(v[j] * v[j] + 2 * L.len[i] * max(brake, 1)))
    end
  end
end

-- Where a point is on the line: the segment, how far along it, meters to the right.
-- `from` is where it was last time; without it the whole line is searched.
function M.locate(L, x, y, from, candidates)
  local best, bi, bt, bo = math.huge, 1, 0, 0
  local a, b = 1, candidates and #candidates or L.n
  if from then a, b = from - 6, from + 14 end
  for q = a, b do
    local i = candidates and candidates[q] or M.wrap(L, q)
    local dx, dy = x - L.x[i], y - L.y[i]
    local t = clamp(dx * L.tx[i] + dy * L.ty[i], 0, L.len[i])
    local ex, ey = dx - t * L.tx[i], dy - t * L.ty[i]
    local d = ex * ex + ey * ey
    if d < best then best, bi, bt, bo = d, i, t, dx * L.ty[i] - dy * L.tx[i] end
  end
  return bi, bt, bo, sqrt(best)
end

-- The point `d` meters further on: segment and meters along it.
local function ahead(L, i, t, d)
  t = t + d
  while t > L.len[i] do
    local j = M.wrap(L, i + 1)
    if j == i or (j == 1 and not L.closed) then return i, L.len[i] end
    t, i = t - L.len[i], j
  end
  return i, t
end

local function mix(L, list, i, t)
  local j = M.wrap(L, i + 1)
  local f = L.len[i] > 0 and t / L.len[i] or 0
  return list[i] + (list[j] - list[i]) * f
end

-- Meters along the line from one place to another, the short way round.
function M.gap(L, s1, s2)
  local d = s2 - s1
  if not L.closed then return d end
  d = d % L.total
  return d > L.total * 0.5 and d - L.total or d
end

-- ---------------------------------------------------------------------------
-- The driver
-- ---------------------------------------------------------------------------
-- skill 0..1: how much of the car's grip gets used, and how steadily.
-- nerve 0..1: how close behind, how small a gap to go for.
function M.newDriver(o)
  o = o or {}
  local d = {
    style = o.style or 0,
    craft = o.style and o.style > 0 and { zones = {}, rivals = {}, count = 0 } or nil,
    skill = clamp(o.skill or 0.7, 0, 1), nerve = clamp(o.nerve or 0.5, 0, 1),
    seed = o.seed or 1, length = o.length or 4.5, width = o.width or 1.9,
    grip = o.grip or 0.72,       -- what the car turned out to have, learned as it goes
    gain = o.gain or 0.17,      -- curvature for full steering at this speed, learned as well
    gains = {}, sure = 0,      -- by speed, 8 m/s each: cars steer less the faster they go
    spots = {},                 -- places driven slower: { x, y, f }
    off = 0, want = 0,          -- meters right of the line: now, and going to
    go = false, limit = nil,    -- m/s
    clock = 0, still = 0, slid = 0, hard = 0, trim = 0, tc = 1, abs = 1, u = 0, held = 0,
    line = nil, i = nil,
  }
  return d
end

function M.setLine(d, L)
  d.line, d.i, d.pass = L, nil, nil
  if d.craft then d.craft.attempt = nil end
  -- The pace says what the ground holds, before the first corner.
  if L.need and not d.knows then d.grip, d.knows = clamp(L.need, 0.5, 1.9), true end
  M.plan(d)
  d.fresh = true
end

-- The grip a driver of this skill dares to use.
function M.pace(d) return d.grip * (0.66 + 0.27 * d.skill) end

-- And how much of a recorded pace. A car that turned out to hold less than the one it was
-- driven with (d.grip, learned) cannot have all of it.
function M.share(d)
  local L = d.line
  local all = 0.8 + 0.2 * d.skill
  return L.need and all * clamp(sqrt(1.1 * d.grip / clamp(L.need, 0.5, 1.9)), 0.7, 1) or all
end

-- The speeds of the line, as this driver would have them now.
local BEFORE, AFTER = 60, 12       -- meters around a place to be careful at
function M.plan(d)
  local L = d.line
  for i = 1, L.n do L.ease[i] = 1 end
  for _, p in ipairs(d.spots) do
    local q, _, _, far = M.locate(L, p.x, p.y)
    p.s = far < 15 and L.s[q] or nil
    if far < 15 then
      for side = -1, 1, 2 do
        local i, s, reach = q, 0, side < 0 and BEFORE or AFTER
        while s <= reach do
          L.ease[i] = min(L.ease[i], p.f)
          local j = M.wrap(L, i + side)
          if j == i then break end
          s = s + L.len[side < 0 and j or i]
          i = j
        end
      end
    end
  end
  M.profile(L, M.pace(d), nil, M.share(d))
  d.paced = d.grip
end

-- It went wrong here: slower from now on, more so each time.
function M.slower(d, by)
  if not d.line or not d.i then return end
  local x, y = d.line.x[d.i], d.line.y[d.i]
  local near
  for _, p in ipairs(d.spots) do
    if (p.x - x) ^ 2 + (p.y - y) ^ 2 < 30 * 30 then near = p end
  end
  d.pass = nil
  if near then near.f, near.clean = max(near.f * (1 - by), 0.55), 0
  elseif #d.spots < 40 then d.spots[#d.spots + 1] = { x = x, y = y, f = 1 - by } end
  M.plan(d)
end

-- A clean pass must enter before the trouble spot and leave beyond it.
-- Count a traversal once, irrespective of frame rate. Never exceed the
-- speed the driver would have chosen without that penalty.
function M.observe(d, clean)
  local p = d.pass
  if not clean then d.pass = nil return end
  if not p then
    for _, spot in ipairs(d.spots) do
      if spot.s then
        local ahead = M.gap(d.line, d.s, spot.s)
        if ahead >= 10 and ahead <= 20 then d.pass, d.remaining = spot, ahead break end
      end
    end
    return
  end
  local left = M.gap(d.line, d.s, p.s)
  if left > d.remaining + 0.1 or d.remaining - left > 9 then d.pass = nil return end
  d.remaining = left
  if left > -10 then return end
  d.pass = nil
  p.clean = (p.clean or 0) + 1
  if p.clean < 2 then return end
  p.clean, p.f = 0, min(1, p.f + 0.02)
  if p.f >= 1 then
    for i, spot in ipairs(d.spots) do if spot == p then table.remove(d.spots, i) break end end
  end
  M.plan(d)
end

-- Score at most once per encounter. Keep opponents local to this race:
-- the same vehicle id can belong to somebody else on the next grid.
local function assess(d, list, s, v)
  local c = d.craft
  if not d.go or d.calm or d.detour or d.limit or d.halt or d.aside or d.back then
    c.attempt = nil
    return
  end
  local a = c.attempt
  if a then
    local other
    for _, o in ipairs(list) do if o.id == a.id then other = o break end end
    if not other then c.attempt = nil return end
    local ds = M.gap(d.line, s, other.s)
    local length = (d.length + other.length) * 0.5
    local clearance = math.abs((d.at or d.off) - other.off) - (d.width + other.width) * 0.5
    if abs(ds) <= length then a.overlap = true end
    local squeezed = abs(ds) <= length and clearance < 0.3
    local passed = a.overlap and ds < -length - 2
    local delayed = d.clock - a.start > 5 or ds > a.distance + 10
    if d.bumped or squeezed or passed or delayed then
      local risk = d.bumped or squeezed
      local result = risk and -2 or passed and 1 or -1
      local step = d.style == 6 and 0.25 or 0.5
      local z = a.zone
      z[a.side] = clamp((z[a.side] or 0) + result * step, -2, 2)
      z.risk = clamp((z.risk or 0) + (risk and step or -step * 0.25), 0, 1)
      if c.rivals[a.id] == nil and c.count < 32 then
        c.rivals[a.id], c.count = 0, c.count + 1
      end
      if c.rivals[a.id] then
        c.rivals[a.id] = clamp(c.rivals[a.id] + (risk and step or -step * 0.25), 0, 1)
      end
      c.attempt, c.wait = nil, d.clock + (passed and 1 or 3)
    end
  end
  if v < 4 or d.bumped then return end
  local zone = floor(s / max(60, d.line.total / 128))
  c.zones[zone] = c.zones[zone] or {}
  return c.zones[zone]
end

-- Aggressive, patient, defensive, technical, opportunistic and rookie.
-- Bias the opening needed to start a pass. Never relax a clearance or a cap.
local function opening(d, z, o, v, list, s)
  local style = d.style
  local extra = (z.risk or 0) + (d.craft.rivals[o.id] or 0)
  local bias = 0
  if style == 1 then bias = -0.35
  elseif style == 2 then bias = 0.85
  elseif style == 3 then
    for _, r in ipairs(list) do
      local gap = M.gap(d.line, s, r.s)
      if gap < 0 and gap > -15 and r.v > v then bias = 1.2 break end
    end
  elseif style == 4 then
    local nextPoint = ahead(d.line, d.i or 1, d.t or 0, max(15, v))
    bias = d.line.v[nextPoint] < v or abs(d.line.k[nextPoint]) > 0.012
    bias = bias and 1 or -0.1
  elseif style == 5 then
    bias = (abs(o.off) > 0.9 or v - o.v > 3) and -0.45 or 0.45
  elseif style == 6 then
    bias = 0.45 + 0.4 * math.sin(d.seed + floor(d.clock / 3))
  end
  return max(0.25, 1.5 - d.nerve + bias + extra - 0.2 * max(z[-1] or 0, z[1] or 0))
end

-- Who is around, and what to do about it. `list`: { s, off, v, length, width } on
-- the line. Sets d.want (where to be) and d.cap (how fast at most).
function M.traffic(d, list, s, v)
  local L = d.line
  local i, t = d.i or 1, d.t or 0
  local z = d.craft and assess(d, list, s, v)
  -- Room on both sides for as far as a pass would take.
  local left, right = math.huge, math.huge
  for m = 0, 4 do
    local j = ahead(L, i, t, m * (6 + v * 0.35))
    left, right = min(left, L.left[j]), min(right, L.right[j])
  end
  left, right = max(left - d.width * 0.5 - 0.3, 0), max(right - d.width * 0.5 - 0.3, 0)
  local base = clamp(d.aside or 0, -left, right)
  -- The nearest car in the way of where we would like to be.
  local near
  for _, o in ipairs(list) do
    local apart = (o.width + d.width) * 0.5
    local gap = M.gap(L, s, o.s) - (o.length + d.length) * 0.5
    local look = 12 + max(v - o.v, 0) * 3.2 + v * 0.4
    if gap > -0.5 and gap < look and (not near or gap < near.gap) and abs(o.off - base) < apart + 0.5 then
      near = { gap = gap, o = o, apart = apart }
    end
  end
  local want, cap = base, nil
  if near then
    local o, gap = near.o, near.gap
    -- What we could do without them against what they do.
    local faster = d.calm and -9 or max(v, L.v[i] or v) - o.v
    local room = near.apart + 0.9 - 0.5 * d.nerve
    local toLeft, toRight = o.off - room, o.off + room
    local side
    local threshold = z and not d.side and opening(d, z, o, v, list, s) or 1.5 - d.nerve
    if faster > threshold or o.v < 3 then
      if toLeft >= -left then side = -1 end
      if toRight <= right and (not side or abs(toRight - d.off) < abs(toLeft - d.off)) then side = 1 end
      if z and not d.side and toLeft >= -left and toRight <= right then
        local preference = (z[1] or 0) - (z[-1] or 0)
        if abs(preference) >= 0.5 and abs(d.off - o.off) < 0.7 then
          side = preference > 0 and 1 or -1
        end
      end
      -- Made up its mind: only a side that closed changes it.
      if side and d.side == -1 and toLeft >= -left - 0.4 then side = -1
      elseif side and d.side == 1 and toRight <= right + 0.4 then side = 1 end
    end
    if z and side and o.id and not d.craft.attempt and d.clock >= (d.craft.wait or 0) and gap > 0 then
      d.craft.attempt = { id = o.id, zone = z, side = side, start = d.clock,
        distance = gap + (d.length + o.length) * 0.5 }
    end
    d.side = side
    if side then want = side < 0 and toLeft or toRight end
  else
    d.side = nil
  end
  local lo, hi, beside = -left, right, nil
  for _, o in ipairs(list) do
    local ds = M.gap(L, s, o.s)
    local apart, long = (o.width + d.width) * 0.5, (o.length + d.length) * 0.5
    local gap = ds - long
    local at = d.at or d.off
    if abs(ds) < long + 2 + max(v - o.v, 0) * 0.4 then
      -- Somebody alongside: that side is taken. By where both ARE, not where we aim.
      if o.off > at then hi = min(hi, o.off - apart - 1.1) else lo = max(lo, o.off + apart + 1.1) end
      beside = abs(o.off - at) < apart + 2.5 or beside
      -- Getting close, and they are in front: theirs.
      if ds > 0 and abs(o.off - at) < apart + 0.6 then
        local most = max(o.v - 2, 1)
        cap = cap and min(cap, most) or most
      end
    end
    if gap > -1 and gap < 12 + v * 1.8 and abs(o.off - (d.at or d.off)) < apart + 0.25 then
      -- Until there is clear air in front, no faster than closing the gap allows.
      local keep = 2 + v * (0.28 - 0.16 * d.nerve)
      if z then
        -- Remember an unexpectedly hard close under braking in this section.
        if v - o.v > 3 and gap < keep and d.clock >= (z.nextBrake or 0) then
          z.margin = min((z.margin or 0) + (d.style == 6 and 0.2 or 0.4), 1.6)
          z.nextBrake = d.clock + 4
        end
        keep = keep + (z.margin or 0) + (d.craft.rivals[o.id] or 0)
      end
      local most = min(max(o.v + (gap - keep) * 0.9, gap > 3 and 2 or 0),
        sqrt(max(o.v * o.v + 2 * 0.35 * M.pace(d) * G * max(gap - 1.5, 0), 0)))
      cap = cap and min(cap, most) or most
    end
  end
  -- Between two of them: the middle.
  if lo > hi then lo = (lo + hi) * 0.5 hi = lo end
  d.want, d.cap, d.beside = clamp(clamp(want, lo, hi), -left, right), cap, beside
end

-- One frame. `c`: x, y, fx, fy (where it points, unit), vx, vy, yaw (rad/s, left),
-- wheel (m/s the driven wheels turn at). Steering -1..1 (right), throttle, brake.
function M.drive(d, c, dt)
  local L = d.line
  d.clock = d.clock + dt
  local v = c.vx * c.fx + c.vy * c.fy
  local speed = sqrt(c.vx * c.vx + c.vy * c.vy)
  if not L then return 0, 0, 1 end
  local i, t, off, far = M.locate(L, c.x, c.y, d.i)
  if far > 12 then i, t, off, far = M.locate(L, c.x, c.y) end
  d.i, d.t, d.at, d.s = i, t, off, L.s[i] + t
  -- A new line, or the start: from where the car is, not where the line would have it.
  if d.fresh then
    d.off, d.fresh = clamp(off, -6, 6), nil
    if speed < 1 then d.u, d.held, d.trim = 0, 0, 0 end
  end
  -- A PLACE TO STOP AT, held until told otherwise. Passed by a little is there too.
  local left
  if d.halt then
    left = M.gap(L, d.s, d.halt)
    if left < -4 then left = nil end
  end
  if not d.go or (left and (left < 0.25 or (left < 1 and abs(v) < 0.4))) then
    d.still, d.tc, d.pass = 0, 1, nil
    return 0, 0, 1
  end

  -- LINE. An unskilled hand wanders a little, slowly.
  local hand = (1 - d.skill) * 0.35 * math.sin(d.clock * 0.9 + d.seed * 1.7)
  local pull = clamp((d.want - d.off) * 1.5, -1, 1) * (1.2 + 0.09 * speed)
  pull = clamp(pull, -4, 4)
  d.off = d.off + pull * dt
  local err = off - (d.off + hand)
  local pi, pt = ahead(L, i, t, max(v, 0) * 0.16)
  local tx, ty = L.tx[pi], L.ty[pi]
  -- Where the car will point by then, too: the corner ahead is no error.
  local turned = v > 2 and c.yaw * 0.16 or 0
  local turn = tx * c.fy - ty * c.fx + turned  -- how far left of the line it points
  local facing = tx * c.fx + ty * c.fy
  if facing < 0 then turn = turn < 0 and -1 or 1 end
  local reach = 3 + 0.3 * max(v, 0)
  local aim = clamp(err / (2 * reach), -0.45, 0.45)   -- right of it: point left
  -- What is left over in a long corner goes into `trim`, slowly.
  if v > 4 and abs(err) < 1.5 and abs(pull) < 0.3 then d.trim = clamp(d.trim + err / (reach * reach) * dt * 1.2, -0.012, 0.012) else d.trim = d.trim * (1 - dt) end
  -- Beside the line the corner is wider or tighter than the line's.
  local bent = mix(L, L.k, pi, pt)
  bent = bent / max(1 + bent * d.off, 0.5)
  local k = bent + 2 * (aim - turn - pull / max(v, 6)) / reach + d.trim
  -- More than the tires can turn only makes them slide.
  local most = (1.1 + LEAN * (c.loose or 0)) * d.grip * G / max(speed * speed, 9)
  -- Sliding wide and too fast: give the tires back to the brakes.
  if d.slid > 0.1 and d.i and v > L.v[i] + 1.5 then most = most * 0.75 end
  -- Into a corner too fast: some of the grip has to slow the car before it can turn.
  local fast = abs(bent) > 0.004 and clamp((v / max(d.goal or L.v[i], 3) - 1.04) / 0.1, 0, 1) or 0
  most = most * (1 - 0.35 * fast)
  k = clamp(k, -most, most)

  -- STEERING, by what this car's steering has turned out to do.
  local bend = v > 2 and c.yaw / v or 0
  local side = abs(c.yaw * v) / (d.grip * G)
  -- The car answers late: compare with the steering of a moment ago, held still.
  local was = d.held
  d.held = was + (d.u - was) * min(dt / 0.2, 1)
  if v > 5 and abs(d.held) > 0.015 and abs(d.u - d.held) < 0.25 * abs(d.held) and side < 0.65 and bend * d.held < 0 then
    local b = floor(v / 8)
    local g = d.gains[b] or d.gain
    d.gains[b] = clamp(g + (abs(bend / d.held) - g) * dt * 2, 0.02, 0.5)
    d.sure = d.sure + dt
  end
  do
    local b = max(v, 0) / 8 - 0.5
    local lo = max(floor(b), 0)
    local g1, g2 = d.gains[lo], d.gains[lo + 1]
    local g = g1 and g2 and g1 + (g2 - g1) * clamp(b - lo, 0, 1) or g1 or g2
    if g then d.gain = d.gain + (g - d.gain) * min(dt * 5, 1) end
  end
  local u = -k / d.gain
  if v > 3 then u = u - 0.45 * clamp(k - bend, -0.05, 0.05) / d.gain end
  u = clamp(u, -1, 1)
  d.u = d.u + clamp(u - d.u, -6 * dt, 6 * dt)

  -- SPEED
  local si, st = ahead(L, i, t, max(v, 0) * 0.12)
  local top = mix(L, L.v, si, st)
  -- Off the line the corner is another one, and dirtier.
  if abs(off) > 2 and not L.ref then top = top * 0.95 end
  do
    local bow = mix(L, L.k, si, st)
    if bow * off < 0 then top = top * sqrt(max(1 + bow * off, 0.5)) end
    -- Pushed wide with the tires at their end: only less speed brings it back.
    local out = bow > 0.003 and err or bow < -0.003 and -err or 0
    local free = L.ref and 1.5 or 0.8
    if out > free then top = top * (1 - min((out - free) * 0.05, 0.3)) end
  end
  -- Side by side through a corner takes something in hand to hold a lane.
  if d.beside then top = top * (0.9 + 0.04 * d.nerve) end
  local line = top
  d.goal = line
  if d.limit then top = min(top, d.limit) end
  if d.cap then top = min(top, d.cap) end
  if left then top = min(top, sqrt(5 * max(left - 0.2, 0)) + 0.3) end
  if d.scare then
    top, d.scare = top * (L.ref and 0.97 or 0.93), d.scare > dt and d.scare - dt or nil
  end
  if facing < 0.3 then top = min(top, 7) end
  local fi, ft = ahead(L, si, st, 4)
  local ramp = (mix(L, L.v, fi, ft) ^ 2 - top * top) / 8
  -- Behind a pace that rises is too late: it takes the throttle that goes with it.
  local a = (top - v) * 2.2 + (top >= line and clamp(ramp, -12, L.ref and 6 or 0) * 0.8 or 0)
  -- The last meters into a stall, on top of what closing on it asks for.
  if left and top < v + 1 and left < 60 then a = a - 2.5 end
  local used = min(abs(c.yaw * v) / (d.grip * G), 1)
  local left = sqrt(1 - used * used * 0.97)
  local gas, brake = 0, 0
  if a > 0 then gas = min(a / 3.5, 1) * min(left + 0.12, 1)
  else brake = min(-a / (0.8 * d.grip * G), clamp(left + 0.15, 0.4 + 0.3 * fast, 1)) end
  -- WHEELSPIN AND LOCKING: ease off at once, come back over half a second. Loose ground
  -- (c.loose, 0..1) pushes a car hardest with its wheels well ahead of it.
  local slip = (c.wheel - v) / max(v, 4)
  local loose = c.loose or 0
  if gas > 0 and slip > 0.14 + SPIN * loose then d.tc = max(d.tc - dt * 6, 0.12) else d.tc = min(d.tc + dt * 1.6, 1) end
  if brake > 0 and slip < -0.2 and v > 3 then d.abs = max(d.abs - dt * 12, 0.15) else d.abs = min(d.abs + dt * 5, 1) end
  gas, brake = gas * d.tc, brake * d.abs

  -- GRIP, learned. Steering that asks for more bend than comes, or a car sideways,
  -- is the tires giving up: what they hold then is what there is. A corner driven
  -- hard with none of that says there may be more.
  local angle = speed > 6 and abs(c.vx * c.fy - c.vy * c.fx) / speed or 0
  local asked = d.sure > 0.7 and abs(d.held) * d.gain or 0
  -- Pushed to the outside of the corner, whatever the steering says.
  local wide = (bend > 0 and err or -err) > 1.1 and abs(pull) < 0.5
  local over = v > 7 and used > 0.5 and (asked > abs(bend) * (1.3 + PUSH * loose) + 0.002 or angle > 0.16 + DRIFT * loose or wide)
  if d.slid == 0 then d.before = d.grip end
  d.slid = over and d.slid + dt or max(d.slid - dt * 2, 0)
  -- What the tires have held lately is what they can: never think less of them.
  -- A knock turns a car harder than any tire: nothing is learned from one.
  local jolt = d.vx and max(abs(c.vx - d.vx), abs(c.vy - d.vy)) > 25 * dt + 0.3
  d.vx, d.vy = c.vx, c.vy
  if c.bump or jolt then d.bumped = 1.5 end
  if d.bumped then
    d.bumped = d.bumped > dt and d.bumped - dt or nil
    d.lat, d.slid, d.sure = 0, 0, min(d.sure, 0.5)
    over, used = false, 0
  end
  d.lat = (d.lat or 0) + (min(abs(c.yaw * v) / G, d.grip * 1.1) - (d.lat or 0)) * min(dt / 0.25, 1)
  d.pulled = max((d.pulled or 0) - dt * 0.012, d.lat)
  local free = not (d.detour or d.calm or d.limit or d.halt or d.aside or d.cap or d.beside or d.bumped or d.back)
  if #d.spots > 0 then
    M.observe(d, free and v > 7 and not over and d.slid == 0 and abs(err) < 1.1 and v >= 0.85 * L.v[i])
  end
  if free and over and d.slid > 0.6 and d.clock > (d.eased or 0) then
    d.eased = d.clock + 4
    M.slower(d, 0.03)
  end
  if over and d.slid > 0.25 then
    if d.slid > 0.8 then d.before = d.before * (1 - 0.3 * dt) end
    d.scare = 1.5
    -- One slide never costs more than a tenth: it may have been the grass.
    d.grip = clamp(d.grip + (d.pulled - d.grip) * dt * 4, max(d.before * 0.9, d.pulled * 0.98), max(d.grip, d.pulled))
    -- Found the end of it: no higher for now, and only slowly after.
    d.hard, d.most = 0, d.grip * 1.02
  elseif used > 0.7 and v > 7 and d.slid == 0 and d.sure > 0.7 then
    d.hard = d.hard + dt
    if d.hard > 1 then
      d.hard = 0
      if d.most then d.most = d.most * 1.004 end
      d.grip = min(d.grip * 1.04, d.most or 1.9, 1.9)
    end
  end
  if abs(d.grip - d.paced) > 0.015 then M.plan(d) end

  -- Going nowhere with the throttle open. The world side decides what happens next.
  if speed < 1 and top > 3 then d.still = d.still + dt else d.still = max(d.still - dt * 3, 0) end
  if d.back then
    d.back = d.back - dt
    if d.back <= 0 then d.back = nil end
    return -d.u, 0, 0, true
  elseif d.still > 2.5 and (d.tries or 0) < 3 then
    d.back, d.still, d.tries = 1.8, 0, (d.tries or 0) + 1
  elseif speed > 8 then
    d.tries = 0
  end
  return d.u, gas, brake
end

M.clamp, M.ahead, M.mix = clamp, ahead, mix

-- ---------------------------------------------------------------------------
-- THE GAME'S SIDE
-- ---------------------------------------------------------------------------
local me                     -- the driver in this car, nil while a person or nobody drives
local tick, state = 0, {}
local INPUTS = { 'steering', 'throttle', 'brake', 'parkingbrake' }

local function press(name, v) input.event(name, v, 'FILTER_AI', nil, nil, nil, 'ai') end

-- `flat` as newLine takes it. `o`: closed, skill, nerve, seed, and what `tell` takes.
local function follow(flat, o)
  o = o or {}
  local L = M.newLine(flat, o.closed ~= false, o.pace)
  if L.n < 8 then return end
  o.length, o.width = obj:getInitialLength(), obj:getInitialWidth()
  M.directActive = nil
  me = M.newDriver(o)
  M.setLine(me, L)
  local main = controller.mainController
  -- Arcade shifts by itself, and takes the brake pedal at a standstill for reverse.
  if main and main.setGearboxMode then main.setGearboxMode('arcade') end
  M.tell(o)
end

-- Another line for the same driver, who keeps what they learned about the car.
local function reline(flat, closed, pace, detour)
  if not me then return end
  local L = M.newLine(flat, closed ~= false, pace)
  if L.n < 8 then return end
  me.halt, me.side, me.detour = nil, nil, detour
  M.setLine(me, L)
  -- A reset may have put the gearbox back.
  local main = controller.mainController
  if main and main.setGearboxMode then main.setGearboxMode('arcade') end
end

-- go, limit (m/s), aside (meters right of the line), skill, nerve, calm (pass nobody),
-- halt ({ x, y } on the line to stop at). Left out: as it was. `limit`, `aside` and
-- `halt` go back to none with false.
function M.tell(o)
  if not me then return end
  if o.go ~= nil then
    if o.go and not me.go then me.fresh = true end
    me.go = o.go
  end
  if o.calm ~= nil then me.calm = o.calm end
  if o.halt ~= nil then
    me.halt = nil
    if o.halt and me.line then
      local i, t = M.locate(me.line, o.halt[1], o.halt[2])
      me.halt = me.line.s[i] + t
    end
  end
  if o.limit ~= nil then me.limit = o.limit or nil end
  if o.aside ~= nil then me.aside = o.aside or nil end
  if o.skill then me.skill = clamp(o.skill, 0, 1) me.paced = 0 end
  if o.nerve then me.nerve = clamp(o.nerve, 0, 1) end
end

local function stop()
  if not me and not M.directActive then return end
  me, M.directActive = nil, nil
  for _, name in ipairs(INPUTS) do press(name, 0) end
end

-- A normal slot reset repairs and fills. Keep tank levels here so one
-- driver's placement cannot restore another driver's fuel.
local levels
function M.dragFuel(action)
  if action == 'save' then levels = {} end
  for key, tank in pairs(energyStorage.getStorages() or {}) do
    if (tank.type == 'fuelTank' or tank.type == 'electricBattery') and (tank.energyCapacity or 0) > 0 then
      local name = tank.name or key
      if action == 'save' then
        levels[name] = (tank.storedEnergy or 0) / tank.energyCapacity
      elseif tank.setRemainingRatio then
        local ratio = action == 'fill' and 1 or (levels and levels[name])
        if ratio then tank:setRemainingRatio(ratio) end
      end
    end
  end
  if action ~= 'save' then levels = nil end
end

function M.onReset() M.directActive = nil end

-- A strip or arena has no racing line. Drop the circuit controller before
-- accepting direct inputs, otherwise updateGFX would overwrite them.
function M.direct(steer, gas, brake, hold)
  if me then stop() end
  local main = controller.mainController
  if main and main.setGearboxMode and not M.directActive then main.setGearboxMode('arcade') end
  M.directActive = true
  press('steering', steer)
  press('throttle', gas)
  press('brake', brake)
  press('parkingbrake', hold)
end

-- How much of the car stands on loose ground, by the game's name for what is under each
-- wheel. In the air: as it was.
local HARD = { ASPHALT = true, METAL = true, PLASTIC = true, RUBBER = true, WOOD = true, ROCK = true, RUMBLE_STRIP = true, COBBLESTONE = true }
local function looseness(was)
  local kinds = particles.getMaterialsParticlesTable()
  local on, soft = 0, 0
  for _, w in pairs(wheels.wheels) do
    local kind = kinds[w.contactMaterialID1]
    -- Between a tire and a road the tire may come first.
    if kind and kind.name == 'RUBBER' then kind = kinds[w.contactMaterialID2] end
    if kind then
      on = on + 1
      if not HARD[kind.name] then soft = soft + 1 end
    end
  end
  return on > 0 and soft / on or was
end

-- Index the segments within 25 m of each cell. Keep line order so crossings
-- and ties give the same answer as a full scan. Each new route has its own index.
local CELL, RANGE = 32, 25
local function indexTraffic(L)
  local grid = {}
  for i = 1, L.n do
    local j = M.wrap(L, i + 1)
    local x, y, u, v = L.x[i], L.y[i], L.x[j], L.y[j]
    -- An unusually long segment is cheaper to handle by the original search.
    if abs(x - u) > CELL or abs(y - v) > CELL then return false end
    for a = floor((min(x, u) - RANGE) / CELL), floor((max(x, u) + RANGE) / CELL) do
      local row = grid[a] or {}
      grid[a] = row
      for b = floor((min(y, v) - RANGE) / CELL), floor((max(y, v) + RANGE) / CELL) do
        local cell = row[b] or {}
        row[b] = cell
        cell[#cell + 1] = i
      end
    end
  end
  return grid
end

function M.locateTraffic(L, x, y)
  if L.grid == nil then L.grid = indexTraffic(L) end
  if not L.grid then return M.locate(L, x, y) end
  local row = L.grid[floor(x / CELL)]
  local cell = row and row[floor(y / CELL)]
  if not cell then return nil, nil, nil, math.huge end
  return M.locate(L, x, y, nil, cell)
end

local function others(L)
  -- `active` in here means a player sits in it. Cars that are switched off are not in it.
  local list, mine = {}, objectId
  local at = obj:getCenterPosition()
  for id, o in pairs(mapmgr.getObjects()) do
    if id ~= mine then
      local p = obj:getObjectCenterPosition(id)
      if p and abs(p.x - at.x) < 150 and abs(p.y - at.y) < 150 and abs(p.z - at.z) < 6 then
        local i, t, off, far = M.locateTraffic(L, p.x, p.y)
        if far < RANGE then
          list[#list + 1] = { id = id, s = L.s[i] + t, off = off, v = o.vel.x * L.tx[i] + o.vel.y * L.ty[i],
            length = obj:getObjectInitialLength(id), width = obj:getObjectInitialWidth(id) }
        end
      end
    end
  end
  return list
end

local function updateGFX(dt)
  if not me or dt <= 0 then return end
  local at = obj:getCenterPosition()
  local c = state
  c.x, c.y = at.x, at.y
  local fx, fy = obj:getDirectionVectorXYZ()
  local flat = sqrt(fx * fx + fy * fy)
  if flat < 0.2 then flat = 1 end
  c.fx, c.fy = fx / flat, fy / flat
  c.vx, c.vy = obj:getVelocityXYZ()
  local _, _, yaw = obj:getRollPitchYawAngularVelocity()
  c.yaw = -yaw
  c.wheel = electrics.values.wheelspeed or 0
  c.bump = next(mapmgr.objectCollisionIds or {}) ~= nil
  tick = tick + 1
  if tick % 12 == 1 then
    local ok, loose = pcall(looseness, c.loose or 0)
    c.loose = ok and loose or 0
  end
  if tick % 4 == 0 and me.s then
    M.traffic(me, others(me.line), me.s, c.vx * c.fx + c.vy * c.fy)
  end
  local u, gas, brake, back = M.drive(me, c, min(dt, 0.05))
  local v = c.vx * c.fx + c.vy * c.fy
  local hold = 0
  if back then
    gas, brake = 0, 0.5
  elseif brake > 0 and v < 1 then
    brake, hold = 0, 1
  end
  press('steering', u)
  press('throttle', gas)
  press('brake', brake)
  press('parkingbrake', hold)
end

-- The world side puts the car back on the track: whatever happened, happened about here.
function M.careful()
  if me and not (me.bumped or me.detour or me.calm or me.beside or me.cap) then M.slower(me, 0.08) end
end

function M.remember(a)
  if not me or not me.line then return end
  me.spots, me.pass = {}, nil
  if a then
    -- A previous session is a starting estimate. Today's tires may differ.
    me.grip = clamp(a[1], me.grip * 0.85, me.grip * 1.15)
    me.gain = clamp(a[2], 0.02, 0.5)
    for i = 3, #a, 4 do
      me.spots[#me.spots + 1] = { x = a[i], y = a[i+1], f = a[i+2], clean = a[i+3] }
    end
  end
  M.plan(me)
end

function M.report(token)
  if not me or not obj.queueGameEngineLua or me.bumped then return end
  local values = { me.grip, me.gain }
  for _, p in ipairs(me.spots) do
    values[#values + 1], values[#values + 2] = p.x, p.y
    values[#values + 1], values[#values + 2] = p.f, p.clean or 0
  end
  for i, x in ipairs(values) do
    if type(x) ~= 'number' or x ~= x or abs(x) > 100000 then return end
    values[i] = string.format('%.8g', x)
  end
  obj:queueGameEngineLua(string.format('if raceManager then raceManager.botLearned(%d,%d,{%s}) end',
    objectId, token, table.concat(values, ',')))
end
-- Somebody drove the lap again: what was learned about the last one is no use.
function M.forget() if me then me.spots, me.knows, me.pass = {}, nil, nil end end

M.follow, M.reline, M.stop, M.updateGFX = follow, reline, stop, updateGFX
M.onExtensionUnloaded = stop
M.driver = function() return me end
return M
