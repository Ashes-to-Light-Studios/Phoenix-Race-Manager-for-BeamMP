-- Phoenix Race Manager: THE LINE AI DRIVERS FOLLOW, worked out from a recorded lap or,
-- without one, from the gates. No game in here: tests/racer_test.lua runs all of it.
--
--   build(points, closed)   points: { x, y, z, left, right }, meters of room each side
--
-- The answer is flat: x, y, z, room left, room right for each point, every STEP
-- meters, as raceManager/racer.lua (vehicle side) wants it.

local D = {}
local min, max, sqrt, floor = math.min, math.max, math.sqrt, math.floor
local STEP = 3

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
    out[#out + 1] = q
  end
  return out, len
end

-- Move every point sideways, within its room, until the whole bends as little as it
-- can. Coarse points first: a fine line alone would take thousands of rounds.
local function straighten(p, closed, margin)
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
            local lo, hi = -max(p[i].left - margin, 0), max(p[i].right - margin, 0)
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
    out[i] = { x = px(i), y = py(i), z = p[i].z, left = p[i].left + o[i], right = p[i].right - o[i] }
  end
  return out
end

-- `sparse`: gates, joined by a curve. Otherwise points close together, from a drive.
function D.build(points, closed, sparse)
  if #points < 2 then return nil end
  local p = sparse and spline(points, closed) or points
  p = resample(p, closed, STEP)
  p = straighten(p, closed, 2)
  p = resample(p, closed, STEP)
  local flat = {}
  for _, q in ipairs(p) do
    for _, k in ipairs({ 'x', 'y', 'z', 'left', 'right' }) do
      flat[#flat + 1] = floor(q[k] * 100 + 0.5) / 100
    end
  end
  return flat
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
