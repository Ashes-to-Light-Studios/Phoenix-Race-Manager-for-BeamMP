-- Phoenix Race Manager: THE LINE AI DRIVERS FOLLOW, worked out from a recorded lap or,
-- without one, from the gates. No game in here: tests/racer_test.lua runs all of it.
--
--   build(points, closed)   points: { x, y, z, left, right }, meters of room each side
--   course(t)               the same from a track: its recorded lap, else its gates
--   detour(flat, t)         that line with a pit lane or a joker section in it
--
-- The answer is flat: x, y, z, room left, room right for each point, every STEP
-- meters, as raceManager/racer.lua (vehicle side) wants it.
--
-- A RECORDED LAP is driven as it was, evened out by no more than HAND: what is beside it
-- nobody has seen, and the way the person went round a hole or over a jump is part of it.
-- Its PACE, when it was recorded with one, is the speed (m/s) for each of those points, 0
-- where nobody drove.

local D = {}
local min, max, sqrt, floor, abs = math.min, math.max, math.sqrt, math.floor, math.abs
local STEP = 3
local HAND = 1.2       -- meters

local function clamp(v, lo, hi) return v < lo and lo or v > hi and hi or v end

-- Points at even steps along a curve through all of them (Catmull-Rom, centripetal
-- enough at these distances), so gates far apart still give a drivable road.
local function spline(p, closed)
  local n, out = #p, {}
  local function at(i)
    if closed then return p[(i - 1) % n + 1] end
    return p[clamp(i, 1, n)]
  end
  for i = 1, closed and n or n - 1 do
    local a, b, c, d = at(i - 1), at(i), at(i + 1), at(i + 2)
    local len = sqrt((c.x - b.x) ^ 2 + (c.y - b.y) ^ 2)
    local cuts = max(floor(len / STEP), 1)
    -- Tangents by the gate's own heading where it has one: a gate is driven straight.
    local function slope(q, r, s, key)
      return (s[key] - q[key]) * 0.5
    end
    local function tangent(q, r, s)
      local h = r.hx and sqrt(r.hx ^ 2 + r.hy ^ 2) or 0
      if h > 0.1 then return r.hx / h * len, r.hy / h * len end
      return slope(q, r, s, 'x'), slope(q, r, s, 'y')
    end
    local m1x, m1y = tangent(a, b, c)
    local m2x, m2y = tangent(b, c, d)
    for q = 0, cuts - 1 do
      local t = q / cuts
      local t2, t3 = t * t, t * t * t
      local h1, h2, h3, h4 = 2 * t3 - 3 * t2 + 1, t3 - 2 * t2 + t, -2 * t3 + 3 * t2, t3 - t2
      out[#out + 1] = {
        x = h1 * b.x + h2 * m1x + h3 * c.x + h4 * m2x,
        y = h1 * b.y + h2 * m1y + h3 * c.y + h4 * m2y,
        z = b.z + (c.z - b.z) * t,
        left = b.left + (c.left - b.left) * t, right = b.right + (c.right - b.right) * t,
      }
    end
  end
  if not closed then out[#out + 1] = p[n] end
  return out
end

-- Even steps of about `step` meters.
local function resample(p, closed, step)
  local n = #p
  local len, s = 0, { 0 }
  for i = 2, n + (closed and 1 or 0) do
    local a, b = p[i - 1], p[(i - 1) % n + 1]
    len = len + sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
    s[i] = len
  end
  -- A multiple of 16, or the coarse rounds below would not close evenly.
  local count = max(floor(len / step / 16 + 0.5) * 16, 16)
  local out, j = {}, 1
  for i = 0, count - (closed and 1 or 0) do
    local want = len * i / count
    while s[j + 1] and s[j + 1] < want and s[j + 2] do j = j + 1 end
    local a, b = p[j], p[j % n + 1]
    local f = s[j + 1] > s[j] and (want - s[j]) / (s[j + 1] - s[j]) or 0
    local q = {}
    for _, k in ipairs({ 'x', 'y', 'z', 'left', 'right' }) do q[k] = a[k] + (b[k] - a[k]) * f end
    if a.v and b.v then q.v = a.v + (b.v - a.v) * f else q.v = f < 0.5 and a.v or f >= 0.5 and b.v or nil end
    out[#out + 1] = q
  end
  return out, len
end

-- Move every point sideways, within its room, until the whole bends as little as it
-- can. Coarse points first: a fine line alone would take thousands of rounds. `most`:
-- never further than that from where it was.
local function straighten(p, closed, margin, most)
  most = most or math.huge
  local n = #p
  local o = {}
  for i = 1, n do o[i] = 0 end
  local nx, ny = {}, {}
  for i = 1, n do
    local a, b = p[closed and (i - 2) % n + 1 or max(i - 1, 1)], p[closed and i % n + 1 or min(i + 1, n)]
    local dx, dy = b.x - a.x, b.y - a.y
    local d = max(sqrt(dx * dx + dy * dy), 1e-6)
    nx[i], ny[i] = dy / d, -dx / d            -- to the right
  end
  local function px(i) return p[i].x + nx[i] * o[i] end
  local function py(i) return p[i].y + ny[i] * o[i] end
  local gap = 16
  while gap >= 1 do
    local idx = {}
    for i = 1, n, gap do idx[#idx + 1] = i end
    local m = #idx
    if m >= 6 then
      for _ = 1, gap > 2 and 80 or 250 do
        for q = 1, m do
          if closed or (q > 1 and q < m) then
            local i = idx[q]
            local a, b = idx[closed and (q - 2) % m + 1 or q - 1], idx[closed and q % m + 1 or q + 1]
            -- Between its neighbours, seen along its own sideways direction, and
            -- they in turn between theirs: least bending, not merely shortest.
            local a2 = idx[closed and (q - 3) % m + 1 or max(q - 2, 1)]
            local b2 = idx[closed and (q + 1) % m + 1 or min(q + 2, m)]
            local tx = (4 * (px(a) + px(b)) - px(a2) - px(b2)) / 6
            local ty = (4 * (py(a) + py(b)) - py(a2) - py(b2)) / 6
            local go = (tx - p[i].x) * nx[i] + (ty - p[i].y) * ny[i]
            local lo, hi = -min(max(p[i].left - margin, 0), most), min(max(p[i].right - margin, 0), most)
            o[i] = clamp(o[i] + (go - o[i]) * 0.9, lo, hi)
          end
        end
      end
      -- The points in between follow.
      if gap > 1 then
        for q = 1, m do
          local i, j = idx[q], idx[q + 1] or (closed and idx[1] + n or nil)
          if j then
            local to = o[(j - 1) % n + 1]
            for k = i + 1, j - 1 do o[(k - 1) % n + 1] = o[i] + (to - o[i]) * (k - i) / (j - i) end
          end
        end
      end
    end
    gap = gap / 2
  end
  local out = {}
  for i = 1, n do
    out[i] = { x = px(i), y = py(i), z = p[i].z, left = p[i].left + o[i], right = p[i].right - o[i], v = p[i].v }
  end
  return out
end

local function flatten(p)
  local flat = {}
  for _, q in ipairs(p) do
    for _, k in ipairs({ 'x', 'y', 'z', 'left', 'right' }) do
      flat[#flat + 1] = floor(q[k] * 100 + 0.5) / 100
    end
  end
  return flat
end

local function paceOf(p)
  local pace, any = {}, false
  for i, q in ipairs(p) do
    pace[i] = q.v and floor(q.v * 10 + 0.5) / 10 or 0
    any = any or pace[i] > 0
  end
  return any and pace or nil
end

-- `sparse`: gates, joined by a curve. Otherwise points close together, from a drive.
-- `most`: meters a point may be moved.
function D.build(points, closed, sparse, most)
  if #points < 2 then return nil end
  local p = sparse and spline(points, closed) or points
  p = resample(p, closed, STEP)
  p = straighten(p, closed, 2, most)
  p = resample(p, closed, STEP)
  return flatten(p), paceOf(p)
end

-- ---------------------------------------------------------------------------
-- A track
-- ---------------------------------------------------------------------------
local function each(flat, pace)
  local p = {}
  for i = 1, floor(#flat / 5) do
    local o = (i - 1) * 5
    p[i] = { x = flat[o + 1], y = flat[o + 2], z = flat[o + 3], left = flat[o + 4], right = flat[o + 5] }
    if pace and (pace[i] or 0) > 0 then p[i].v = pace[i] end
  end
  return p
end

local function nearest(p, x, y, from, to)
  local best, at = math.huge, 1
  for i = from or 1, to or #p do
    local dx, dy = p[i].x - x, p[i].y - y
    local d = dx * dx + dy * dy
    if d < best then best, at = d, i end
  end
  return at, sqrt(best)
end

-- The point of a flat line nearest to a place, and how far that is. `from`: where it
-- was last time, for a car that is on its way along it.
function D.near(flat, x, y, from)
  local n = floor(#flat / 5)
  local best, at = math.huge, 1
  local function look(i)
    local o = (i - 1) * 5
    local dx, dy = flat[o + 1] - x, flat[o + 2] - y
    local d = dx * dx + dy * dy
    if d < best then best, at = d, i end
  end
  if from then
    for q = from - 8, from + 40 do look((q - 1) % n + 1) end
    if best < 900 then return at, sqrt(best) end
  end
  for i = 1, n do look(i) end
  return at, sqrt(best)
end

-- METERS TO A WALL from a point on the road, sideways, `most` at the furthest. At bumper
-- height, and along the ground: a banked corner is no wall, so a hit is looked at again
-- in short steps that climb with it. ray(x, y, z, dx, dy, dz, most) -> meters or nil.
local BUMPER = 0.7
function D.clearance(ray, ground)
  return function (x, y, z, dx, dy, most)
    local function reach(from, base, len)
      local to = ground(x + dx * (from + len), y + dy * (from + len), base + 1.5) or base
      local up = to - base
      local far = sqrt(len * len + up * up)
      local hit = ray(x + dx * from, y + dy * from, base + BUMPER, dx * len / far, dy * len / far, up / far, far)
      return hit and hit * len / far, to
    end
    if not reach(0, z, most) then return most end
    local at, base = 0, z
    while at < most do
      local len = min(2, most - at)
      local hit, to = reach(at, base, len)
      if hit then return at + hit end
      at, base = at + len, to
    end
    return most
  end
end

-- No more room than there is up to a wall. One that starts between two points counts for both.
function D.walls(p, closed, clear)
  local n, left, right = #p, {}, {}
  local function get(i) return p[closed and (i - 1) % n + 1 or clamp(i, 1, n)] end
  for i, q in ipairs(p) do
    local a, b = get(i - 1), get(i + 1)
    local dx, dy = b.x - a.x, b.y - a.y
    local d = max(sqrt(dx * dx + dy * dy), 1e-6)
    left[i] = clear(q.x, q.y, q.z, -dy / d, dx / d, q.left)
    right[i] = clear(q.x, q.y, q.z, dy / d, -dx / d, q.right)
  end
  for i, q in ipairs(p) do
    for j = i - 1, i + 1 do
      local o = closed and (j - 1) % n + 1 or clamp(j, 1, n)
      q.left, q.right = max(min(q.left, left[o]), 0.5), max(min(q.right, right[o]), 0.5)
    end
  end
end

-- t: gates (the line last; x, y, z, hx, hy, width), outline (a recorded lap, flat x, y),
-- pace (how fast it was driven, at even steps from its first point to its last), closed, road (meters wide, at most), start (a grid slot, for a sprint),
-- ground(x, y, z) -> z, clear(x, y, z, dx, dy, most) -> meters to a wall that way.
function D.course(t)
  local gates, half = t.gates, (t.road or 11) * 0.5
  local function room(g) return min((tonumber(g.width) or t.road or 11) * 0.5, half) end
  local p, sparse = {}, true
  if t.outline and #t.outline >= 8 then
    sparse = false
    for i = 1, floor(#t.outline / 2) do
      p[i] = { x = t.outline[i * 2 - 1], y = t.outline[i * 2], z = 0, left = half, right = half }
    end
    local a, b = p[1], p[#p]
    if t.closed and #p > 3 and (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 < 25 then p[#p] = nil end
    if t.pace and #t.pace >= 2 then
      p = resample(p, t.closed, STEP)
      local steps = #t.pace - 1
      for i, q in ipairs(p) do
        local s = (i - 1) / (t.closed and #p or #p - 1) * steps
        local k = min(floor(s), steps - 1)
        q.v = t.pace[k + 1] + (t.pace[k + 2] - t.pace[k + 1]) * (s - k)
        -- They stood there: nobody after them has to.
        q.v = max(q.v, 4)
      end
    end
  else
    for i, g in ipairs(gates) do
      p[i] = { x = g.x, y = g.y, z = g.z or 0, hx = g.hx, hy = g.hy, left = room(g), right = room(g) }
    end
  end
  if not t.closed then
    -- Room to stop after the finish, and the way from the grid to the first gate.
    local g, s = gates[#gates], t.start
    local h = max(sqrt((g.hx or 0) ^ 2 + (g.hy or 0) ^ 2), 1e-6)
    p[#p + 1] = { x = g.x + (g.hx or 0) / h * 90, y = g.y + (g.hy or 0) / h * 90, z = g.z or 0, left = 2, right = 2 }
    if s then table.insert(p, 1, { x = s.x, y = s.y, z = s.z or 0, hx = s.hx, hy = s.hy, left = half, right = half }) end
  end
  if #p < 2 then return nil end
  if sparse then p = spline(p, t.closed) end
  p = resample(p, t.closed, STEP)
  -- HEIGHT AND ROOM, from the gates: a recorded lap has neither.
  if not sparse then
    local at = {}
    for _, g in ipairs(gates) do
      local i, far = nearest(p, g.x, g.y)
      if far < 60 then
        at[#at + 1] = { i = i, z = g.z or 0 }
        local h = max(sqrt((g.hx or 0) ^ 2 + (g.hy or 0) ^ 2), 1e-6)
        local off = ((p[i].x - g.x) * (g.hy or 0) - (p[i].y - g.y) * (g.hx or 0)) / h
        local wide = (tonumber(g.width) or t.road or 11) * 0.5
        for q = i - 2, i + 2 do
          local r = p[t.closed and (q - 1) % #p + 1 or clamp(q, 1, #p)]
          r.left, r.right = clamp(wide + off, 0.5, r.left), clamp(wide - off, 0.5, r.right)
        end
      end
    end
    table.sort(at, function (a, b) return a.i < b.i end)
    if #at > 0 then
      local n = #p
      for q = 1, #at do
        local a, b = at[q], at[q + 1] or { i = at[1].i + n, z = t.closed and at[1].z or at[q].z }
        for i = a.i, b.i - 1 do
          p[(i - 1) % n + 1].z = a.z + (b.z - a.z) * (i - a.i) / max(b.i - a.i, 1)
        end
      end
    end
  end
  if t.ground then
    for _, q in ipairs(p) do q.z = t.ground(q.x, q.y, q.z) or q.z end
  end
  if t.clear then D.walls(p, t.closed, t.clear) end
  return D.build(p, t.closed, false, not sparse and HAND or nil)
end

-- A line with a way off it and back in: t.path (flat x, y: driven once) or t.gates
-- (in order), and t.stop, a stall to call at on the way { x, y, hx, hy }.
-- Answers the new line and its own part of it: from which point to the last, and
-- the stretch of the old one it leaves out. `t.pace`: the old line's. The new one's comes
-- last: none on its own part, and the way out and in is part of that.
local LEAD = 20
function D.detour(flat, t)
  local main = each(flat, t.pace)
  local n = #main
  local own = {}
  if t.path and #t.path >= 4 then
    for i = 1, floor(#t.path / 2) do own[i] = { x = t.path[i * 2 - 1], y = t.path[i * 2], z = 0, left = 2.6, right = 2.6 } end
    own = resample(own, false, STEP)
    -- Only where it is somewhere else: the rest of the drive was the lap.
    local a, b
    for i, q in ipairs(own) do
      local _, far = nearest(main, q.x, q.y)
      if far > 4 then a, b = a or i, i end
    end
    if not a then return nil end
    local cut = {}
    for i = a, b do cut[#cut + 1] = own[i] end
    own = cut
  else
    for i, g in ipairs(t.gates or {}) do own[i] = { x = g.x, y = g.y, z = g.z or 0, hx = g.hx, hy = g.hy, left = 2.6, right = 2.6 } end
    if #own >= 2 then own = resample(spline(own, false), false, STEP) end
  end
  local s = t.stop
  if #own < 2 then
    if not s then return nil end
    -- A stall and no lane to it: off the lap beside it, and back on after.
    own = {}
    local at = nearest(main, s.x, s.y)
    for q = at - 14, at + 14 do
      local r = main[(q - 1) % n + 1]
      own[#own + 1] = { x = r.x, y = r.y, z = r.z, left = 2.6, right = 2.6 }
    end
  end
  if s then
    -- Into the stall and out of it again, straight while in it.
    local h = max(sqrt((s.hx or 0) ^ 2 + (s.hy or 0) ^ 2), 1e-6)
    local fx, fy = (s.hx or 0) / h, (s.hy or 0) / h
    local at = nearest(own, s.x, s.y)
    local off = (s.x - own[at].x) * fy - (s.y - own[at].y) * fx
    local reach = clamp(8 + 2.5 * abs(off), 10, 24)
    local first = own[1]
    if (s.x - first.x) * fx + (s.y - first.y) * fy < reach then
      -- The lane starts (or ends) at the stall: give it a run in.
      table.insert(own, 1, { x = s.x - fx * reach * 1.5 - fy * off, y = s.y - fy * reach * 1.5 + fx * off, z = first.z, left = 2.6, right = 2.6 })
    end
    local last = own[#own]
    if (last.x - s.x) * fx + (last.y - s.y) * fy < reach then
      own[#own + 1] = { x = s.x + fx * reach * 1.5 - fy * off, y = s.y + fy * reach * 1.5 + fx * off, z = last.z, left = 2.6, right = 2.6 }
    end
    own = resample(own, false, 2)
    for _, q in ipairs(own) do
      local along = (q.x - s.x) * fx + (q.y - s.y) * fy
      local side = (q.x - s.x) * fy - (q.y - s.y) * fx
      if abs(along) < reach and abs(side) < 25 then
        local f = clamp((reach - abs(along)) / (reach - 3), 0, 1)
        f = f * f * (3 - 2 * f)
        q.x, q.y = q.x - fy * side * f, q.y + fx * side * f
        q.left, q.right = 2 + 0.6 * (1 - f), 2 + 0.6 * (1 - f)
      end
    end
  end
  local i, j = nearest(main, own[1].x, own[1].y), nearest(main, own[#own].x, own[#own].y)
  local function get(q)
    if t.closed then return main[(q - 1) % n + 1] end
    return main[clamp(q, 1, n)]
  end
  local seg = {}
  for q = i - LEAD, i - 3 do seg[#seg + 1] = get(q) end
  for _, q in ipairs(own) do
    q.z = q.z ~= 0 and q.z or get(i).z
    seg[#seg + 1] = q
  end
  for q = j + 3, j + LEAD do seg[#seg + 1] = get(q) end
  seg = resample(seg, false, 2.5)
  seg = straighten(seg, false, 2)
  if t.ground then
    for _, q in ipairs(seg) do q.z = t.ground(q.x, q.y, q.z) or q.z end
  end
  local out = {}
  if t.closed then
    local len = (i - LEAD - (j + LEAD)) % n
    for q = j + LEAD + 1, j + LEAD + len - 1 do out[#out + 1] = get(q) end
  else
    for q = 1, i - LEAD - 1 do out[#out + 1] = main[q] end
  end
  local from = #out + 1
  for _, q in ipairs(seg) do q.v = nil out[#out + 1] = q end
  local to = #out
  if not t.closed then
    for q = j + LEAD + 1, n do out[#out + 1] = main[q] end
  end
  return flatten(out), { from = from, to = to, leaves = i - LEAD, joins = j + LEAD, n = n }, paceOf(out)
end

-- The gates as points. A gate's width is how far apart its poles are; a road is seldom
-- wider than it, so its edges are the room. The LAST gate is the line.
function D.fromGates(gates, width)
  local p = {}
  for i, g in ipairs(gates) do
    local half = (tonumber(g.width) or width or 20) * 0.5
    p[i] = { x = g.x, y = g.y, z = g.z or 0, hx = g.hx, hy = g.hy, left = half, right = half }
  end
  return p
end

return D
