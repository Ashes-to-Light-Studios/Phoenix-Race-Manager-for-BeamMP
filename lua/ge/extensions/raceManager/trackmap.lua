-- Phoenix Race Manager: THE TRACK MAP, client side: the loaded track's shape and
-- every car on it, for the Mini-Map app and the broadcast feed.
--
-- THE SHAPE is the layout's recorded lap, else its gates joined in order, plus the
-- extras: pit lane, joker, branches. A route driven whole with Record Map on is
-- kept, each alone, and driving it again replaces it:
--   the lap     the start gate, every main gate, the start gate again (a stage:
--               checkpoint 1 to the finish)
--   an extra    the main gate before it to the main gate after it, so it starts
--               and ends on the lap
-- A reset, a jump or another car throws away whatever is half driven.
--
-- THE PACE of the lap is kept beside it: how fast it was driven, at even steps from
-- its first point to its last, however few points the thinned line has. AI drivers
-- drive to it (raceManager/racingline.lua). A lap without one is as good a map.
--
-- AN EXTRA IS DRAWN ONLY WHERE IT LEAVES THE LAP: whole, it is a second line beside
-- the lap. Its head and tail are cut while within ON_LAP of the lap, never past its
-- own gates. Cut as the shape is built, not as it is recorded: older maps need it.
--
-- THE CARS come from this game's own world, scanned only while the app (a lease it
-- renews) or a feed reader wants them. A car within SNAP of a line is drawn on it.

local D = {}
local host

local CARS_EVERY   = 0.2    -- seconds between scans while wanted
local LEASE_FOR    = 5      -- seconds the app is served after its last ping
local OWNERS_EVERY = 2      -- seconds between refreshes of the vehicle-to-player map
local STEP         = 2      -- meters between kept samples of a recorded route
local JUMP         = 60     -- meters in one frame: a teleport, not driving
local TOL          = 1      -- meters a thinned route may stray from the drive
local SNAP         = 20     -- meters: a car this near a line is drawn on it
local RUN_MAX      = 12000  -- numbers in one run (12 km): one never closed is dropped
local ON_LAP       = 8      -- meters: an extra this near the lap is still on the lap
local JOIN         = 50     -- meters: an extra's end this near the lap is joined to it
local REACH        = 10     -- meters each side of a recorded corner it is rounded over
local PIECE_TURN   = math.rad(4)    -- most a drawn piece of a rounded corner turns
local MIN_TURN     = math.rad(1)    -- corners turning less are left as they are
local BLEND        = 30     -- meters each end of a lap is eased over to meet the other
local CLOSE_GAP    = 40     -- meters: lap ends farther apart are not joined
D.MAX_POINTS       = 600    -- the server's cap (race.OUTLINE_MAX numbers / 2)
D.MAX_PATHS        = 40     -- extra routes a layout keeps (race.PATHS_MAX)
D.MAX_PACE         = 600    -- speeds a lap keeps (race.PACE_MAX)
local PACE_STEP    = 4      -- meters between them, more on a lap too long for that
D.MAX_DRAWN        = 3000   -- points in one drawn line, rounded

local shape = {
  rev = 0,
  name = nil,        -- the applied layout's name
  applied = nil,     -- its decoded payload, for D.trackMapSame
  outline = nil,     -- the recorded lap, flat { x1, y1, x2, y2, ... }
  pace = nil,        -- how fast it was driven, m/s at even steps along it
  paths = nil,       -- recorded extras: { kind, slot, alt, points }
  routeKey = nil,    -- the gates the sketches were built from
  built = nil,       -- the shape as sent, rebuilt on a new rev
  segs = nil,        -- every drawn segment, flat, for the snap
}
local rec = {
  on = false,
  px = nil, py = nil, pz = nil,   -- the last frame's position
  lx = 0, ly = 0,                 -- the last kept sample
  t = 0, v = 0,                   -- seconds since it, and the speed then (m/s)
  veh = nil,
  lap = nil,         -- { next, pts, v, t } once through the start gate
  since = nil,       -- samples since the last main gate: where an extra starts
  extra = nil,       -- { kind, slot, alt, next, done, pts }
  saved = {},        -- labels kept this session, in order
}
local cars = { wait = 0, lease = 0, sentRev = -1, list = nil, seq = 0 }
local owners = { at = -math.huge, map = {} }
local teamColor = {}
local clock = 0

function D.init(h)
  host = h
end

local function call(fn)
  local ok, a = pcall(fn)
  if ok then return a end
end

local function round1(v)
  return math.floor(v * 10 + 0.5) / 10
end

local function bump()
  shape.rev = shape.rev + 1
  shape.built = nil
  shape.segs = nil
end

local function msg(text)
  if host and host.editorMsg then host.editorMsg(text) end
end

local function pushRec()
  if host and host.pushRec then host.pushRec() end
end

-- ---------------------------------------------------------------------------
-- Thinning (Douglas-Peucker), iterative: a long lap would recurse deep.
-- ---------------------------------------------------------------------------
local function segDist2(px, py, x1, y1, x2, y2)
  local dx, dy = x2 - x1, y2 - y1
  local len2 = dx * dx + dy * dy
  local t = len2 > 0 and ((px - x1) * dx + (py - y1) * dy) / len2 or 0
  if t < 0 then t = 0 elseif t > 1 then t = 1 end
  local qx, qy = x1 + dx * t, y1 + dy * t
  local ex, ey = qx - px, qy - py
  return ex * ex + ey * ey, qx, qy
end

-- Answers the thinned line, and which points of the given one are left in it.
function D.simplify(flat, tol)
  local n = math.floor(#flat / 2)
  if n <= 2 then
    local out, kept = {}, {}
    for i = 1, n * 2 do out[i] = flat[i] end
    for i = 1, n do kept[i] = i end
    return out, kept
  end
  local keep = { [1] = true, [n] = true }
  local stack = { 1, n }
  local tol2 = tol * tol
  while #stack > 0 do
    local b = table.remove(stack)
    local a = table.remove(stack)
    local x1, y1 = flat[a * 2 - 1], flat[a * 2]
    local x2, y2 = flat[b * 2 - 1], flat[b * 2]
    local far, at = -1, nil
    for i = a + 1, b - 1 do
      local d = segDist2(flat[i * 2 - 1], flat[i * 2], x1, y1, x2, y2)
      if d > far then far, at = d, i end
    end
    if at and far > tol2 then
      keep[at] = true
      stack[#stack + 1] = a; stack[#stack + 1] = at
      stack[#stack + 1] = at; stack[#stack + 1] = b
    end
  end
  local out, kept = {}, {}
  for i = 1, n do
    if keep[i] then
      out[#out + 1] = flat[i * 2 - 1]
      out[#out + 1] = flat[i * 2]
      kept[#kept + 1] = i
    end
  end
  return out, kept
end

-- Thinned until the server takes it, a tenth of a meter.
function D.thin(flat)
  local tol, out, kept = TOL, D.simplify(flat, TOL)
  while #out > D.MAX_POINTS * 2 do
    tol = tol * 1.5
    out, kept = D.simplify(flat, tol)
  end
  for i = 1, #out do out[i] = round1(out[i]) end
  return out, kept
end

-- ---------------------------------------------------------------------------
-- The pace
-- ---------------------------------------------------------------------------
local function lengths(flat)
  local at = { 0 }
  for i = 2, math.floor(#flat / 2) do
    local dx, dy = flat[i * 2 - 1] - flat[i * 2 - 3], flat[i * 2] - flat[i * 2 - 2]
    at[i] = at[i - 1] + math.sqrt(dx * dx + dy * dy)
  end
  return at
end

-- The speeds `v` driven at the points of `flat`, along `out`, the same line thinned to
-- the points `kept`. Piece by piece: a chord is shorter than the bend it stands for, and
-- a lap of them would put the last corner's braking meters late.
function D.paceAlong(flat, v, out, kept, closed)
  local at, to = lengths(flat), lengths(out)
  local total, m = to[#to], #kept
  if not v or #v ~= #at or m < 2 or m ~= #to or total <= 0 then return nil end
  local n = math.max(8, math.min(math.floor(total / PACE_STEP + 0.5) + 1, D.MAX_PACE))
  local pace, q, k = {}, 1, 1
  for i = 1, n do
    local s = total * (i - 1) / (n - 1)
    while q < m - 1 and to[q + 1] < s do q = q + 1 end
    local a, b = kept[q], kept[q + 1]
    local f = to[q + 1] > to[q] and math.min((s - to[q]) / (to[q + 1] - to[q]), 1) or 0
    local d = at[a] + (at[b] - at[a]) * f
    k = math.max(k, a)
    while k < #at - 1 and at[k + 1] < d do k = k + 1 end
    local g = at[k + 1] > at[k] and math.max(0, math.min((d - at[k]) / (at[k + 1] - at[k]), 1)) or 0
    pace[i] = round1(v[k] + (v[k + 1] - v[k]) * g)
  end
  -- A LAP FROM A STANDING START comes round to its first corner far faster than it set
  -- off. Up to where the start had got to that speed, or braked, it is driven as it ended.
  if closed then
    local most, last = 0, pace[n]
    for i = 1, n - 1 do
      if pace[i] >= last or pace[i] < most * 0.97 then break end
      most, pace[i] = math.max(most, pace[i]), last
    end
  end
  return pace
end

-- A LAP ENDS WHERE IT STARTED. Both ends are just past the S/F gate but at two
-- places across the road, so the piece joining them ran sideways. Each end is
-- eased to their midpoint over BLEND meters. Ends far apart, against the lap's
-- length, are no lap's ends: left alone.
function D.closeLap(flat)
  local n = math.floor(#flat / 2)
  if n < 3 then return flat end
  local at = { 0 }
  for i = 2, n do
    local dx, dy = flat[i * 2 - 1] - flat[i * 2 - 3], flat[i * 2] - flat[i * 2 - 2]
    at[i] = at[i - 1] + math.sqrt(dx * dx + dy * dy)
  end
  local total = at[n]
  local ax, ay, bx, by = flat[1], flat[2], flat[n * 2 - 1], flat[n * 2]
  local gap = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
  if gap > CLOSE_GAP or gap > total / 8 then return flat end
  local out = {}
  for i = 1, #flat do out[i] = flat[i] end
  local span = math.min(BLEND, total / 4)
  if gap > 1e-6 and span > 0 then
    local mx, my = (ax + bx) / 2, (ay + by) / 2
    for i = 1, n do
      local s1, s2 = at[i], total - at[i]
      local wa = s1 < span and 0.5 * (1 + math.cos(math.pi * s1 / span)) or 0
      local wb = s2 < span and 0.5 * (1 + math.cos(math.pi * s2 / span)) or 0
      out[i * 2 - 1] = flat[i * 2 - 1] + (mx - ax) * wa + (mx - bx) * wb
      out[i * 2] = flat[i * 2] + (my - ay) * wa + (my - by) * wb
    end
  end
  out[n * 2 - 1], out[n * 2] = out[1], out[2]
  return out
end

-- A RECORDED LINE IS DRAWN ROUND. Thinned, a bend is a few long chords meeting
-- at angles a small map shows. Each corner is cut by a curve from REACH meters
-- before it to REACH after (half the chord when shorter): straights stay
-- straight and a bend of short chords is one curve. Not through the recorded
-- point: a curve that must pass through it while the chords stay straight
-- wiggles. A right angle is cut REACH * 0.35 inside it, a bend's corner far less.
local function smoothWith(flat, closed, pieceTurn)
  local xs, ys = {}, {}
  for i = 1, math.floor(#flat / 2) do
    local x, y, m = flat[i * 2 - 1], flat[i * 2], #xs
    if m == 0 or math.abs(x - xs[m]) + math.abs(y - ys[m]) > 0.05 then xs[m + 1], ys[m + 1] = x, y end
  end
  local n = #xs
  if closed and n > 1 and math.abs(xs[n] - xs[1]) + math.abs(ys[n] - ys[1]) <= 0.05 then
    xs[n], ys[n], n = nil, nil, n - 1
  end
  if n < 3 then return flat end
  local spans = closed and n or n - 1
  local dx, dy, len = {}, {}, {}
  for i = 1, spans do
    local j = i % n + 1
    local ex, ey = xs[j] - xs[i], ys[j] - ys[i]
    local l = math.sqrt(ex * ex + ey * ey)
    dx[i], dy[i], len[i] = ex / l, ey / l, l
  end
  local out = {}
  local function put(x, y)
    x, y = round1(x), round1(y)
    if out[#out - 1] == x and out[#out] == y then return end
    out[#out + 1] = x
    out[#out + 1] = y
  end
  -- Point i between chord p (in) and chord q (out): a quadratic, its control
  -- the point itself.
  local function corner(i, p, q)
    local turn = math.acos(math.max(-1, math.min(1, dx[p] * dx[q] + dy[p] * dy[q])))
    if turn <= MIN_TURN then put(xs[i], ys[i]); return end
    local r = math.min(REACH, len[p] / 2, len[q] / 2)
    local ax, ay = xs[i] - dx[p] * r, ys[i] - dy[p] * r
    local bx, by = xs[i] + dx[q] * r, ys[i] + dy[q] * r
    put(ax, ay)
    local pieces = math.min(8, math.ceil(turn / pieceTurn))
    for k = 1, pieces do
      local t = k / pieces
      local s = 1 - t
      put(s * s * ax + 2 * s * t * xs[i] + t * t * bx, s * s * ay + 2 * s * t * ys[i] + t * t * by)
    end
  end
  if closed then
    for i = 1, n do corner(i, i > 1 and i - 1 or n, i) end
    -- The drawing closes it: a last point on the first is one too many.
    if out[#out - 1] == out[1] and out[#out] == out[2] then out[#out], out[#out - 1] = nil, nil end
  else
    put(xs[1], ys[1])
    for i = 2, n - 1 do corner(i, i - 1, i) end
    put(xs[n], ys[n])
  end
  return out
end

function D.smooth(flat, closed)
  local turn = PIECE_TURN
  local out = smoothWith(flat, closed, turn)
  while #out > D.MAX_DRAWN * 2 and turn < math.pi do
    turn = turn * 2
    out = smoothWith(flat, closed, turn)
  end
  return out
end

-- ---------------------------------------------------------------------------
-- The shape
-- ---------------------------------------------------------------------------
local KINDS = { pit = true, joker = true, branch = true }

local function cleanOutline(v)
  if type(v) ~= 'table' or #v < 4 or #v % 2 ~= 0 then return nil end
  local out = {}
  for i = 1, #v do
    local x = tonumber(v[i])
    if not x or x ~= x or math.abs(x) > 1e5 then return nil end
    out[i] = x
  end
  return out
end

local function cleanPace(v)
  if type(v) ~= 'table' or #v < 8 or #v > D.MAX_PACE then return nil end
  local out = {}
  for i = 1, #v do
    local x = tonumber(v[i])
    if not x or not (x >= 0 and x <= 200) then return nil end
    out[i] = x
  end
  return out
end

local function pathKey(p)
  return p.kind .. ':' .. tostring(p.slot or '') .. ':' .. tostring(p.alt or '')
end

local function cleanPaths(v)
  if type(v) ~= 'table' then return nil end
  local out, seen = {}, {}
  for _, p in ipairs(v) do
    if type(p) == 'table' and KINDS[p.kind] and #out < D.MAX_PATHS then
      local pts = cleanOutline(p.points)
      local e = pts and { kind = p.kind, points = pts } or nil
      if e and p.kind == 'branch' then
        e.slot, e.alt = tonumber(p.slot), tonumber(p.alt)
        if not (e.slot and e.alt) then e = nil end
      end
      if e and not seen[pathKey(e)] then
        seen[pathKey(e)] = true
        out[#out + 1] = e
      end
    end
  end
  return #out > 0 and out or nil
end

local function label(kind, slot, alt)
  if kind == 'main' then return 'the lap' end
  if kind == 'pit' then return 'the pit lane' end
  if kind == 'joker' then return 'the joker' end
  return 'the branch' .. ((alt or 1) > 1 and (' ' .. alt) or '') .. ' at checkpoint ' .. tostring(slot)
end

-- The gates, as the sketches are built from them. An edit in the editor moves
-- the sketches with it.
local function routeKey(route)
  local n = #route
  if n == 0 then return '' end
  local a, b = route[1], route[n]
  return n .. ':' .. round1(a.x) .. ',' .. round1(a.y) .. ':' .. round1(b.x) .. ',' .. round1(b.y)
    .. ':' .. #host.pitEntry() .. ':' .. #host.pitExit() .. ':' .. #host.joker()
    .. ':' .. #host.branches() .. ':' .. tostring(host.jokerOn())
end

local function addPoint(t, wp)
  t[#t + 1] = round1(wp.x)
  t[#t + 1] = round1(wp.y)
end

-- An extra not recorded yet, sketched from its gates. The pit lane is its
-- entry and exit alone: stalls are placed in any order (and double as a grid),
-- so a line through them zigzagged off round the track.
local function sketches(route, have)
  local out = {}
  local n, closed = #route, not host.pointToPoint()
  local pin, pout = host.pitEntry(), host.pitExit()
  if not have['pit::'] and #pin > 0 and #pout > 0 then
    local pts = {}
    addPoint(pts, pin[1])
    addPoint(pts, pout[1])
    out[#out + 1] = { kind = 'pit', points = pts }
  end
  local joker = host.joker()
  if not have['joker::'] and #joker >= 2 then
    local pts = {}
    for _, g in ipairs(joker) do addPoint(pts, g) end
    out[#out + 1] = { kind = 'joker', points = pts }
  end
  for slot = 1, n do
    local alts = host.branchesAt(slot)
    for alt, g in ipairs(alts or {}) do
      if not have['branch:' .. slot .. ':' .. alt] then
        local pts = {}
        local before = route[slot - 1] or (closed and route[n] or nil)
        local after = route[slot + 1] or (closed and route[1] or nil)
        if before then addPoint(pts, before) end
        addPoint(pts, g)
        if after then addPoint(pts, after) end
        if #pts >= 4 then out[#out + 1] = { kind = 'branch', slot = slot, alt = alt, points = pts } end
      end
    end
  end
  return out
end

-- ---------------------------------------------------------------------------
-- Joining the extras to the lap
-- ---------------------------------------------------------------------------
-- The lap as a polyline with each vertex's distance along it.
local function lapLine(pts, closed)
  local L = { x = {}, y = {}, at = { 0 }, total = 0, closed = closed }
  local n = math.floor(#pts / 2)
  for i = 1, n do L.x[i], L.y[i] = pts[i * 2 - 1], pts[i * 2] end
  if closed and n > 2 then L.x[n + 1], L.y[n + 1] = L.x[1], L.y[1] end
  for i = 2, #L.x do
    local dx, dy = L.x[i] - L.x[i - 1], L.y[i] - L.y[i - 1]
    L.at[i] = L.at[i - 1] + math.sqrt(dx * dx + dy * dy)
  end
  L.total = L.at[#L.x]
  return L
end

-- The lap's nearest point to (x, y): squared distance, the point, and how far
-- along the lap it is.
local function nearest(L, x, y)
  local best, bx, by, bs = math.huge, x, y, 0
  for i = 1, #L.x - 1 do
    local d, qx, qy = segDist2(x, y, L.x[i], L.y[i], L.x[i + 1], L.y[i + 1])
    if d < best then
      local ex, ey = qx - L.x[i], qy - L.y[i]
      best, bx, by, bs = d, qx, qy, L.at[i] + math.sqrt(ex * ex + ey * ey)
    end
  end
  return best, bx, by, bs
end

-- The point `s` meters along the lap, round again on a circuit.
local function along(L, s)
  if L.total <= 0 then return L.x[1], L.y[1] end
  if L.closed then s = s % L.total elseif s < 0 then s = 0 elseif s > L.total then s = L.total end
  for i = 2, #L.x do
    if L.at[i] >= s then
      local len = L.at[i] - L.at[i - 1]
      local t = len > 0 and (s - L.at[i - 1]) / len or 0
      return L.x[i - 1] + (L.x[i] - L.x[i - 1]) * t, L.y[i - 1] + (L.y[i] - L.y[i - 1]) * t
    end
  end
  return L.x[#L.x], L.y[#L.y]
end

-- Where an extra must be drawn, whatever the lap: its first and last own
-- gates (pit entry and exit, the joker's first and last, the branch gate).
local function ownGates(p)
  if p.kind == 'pit' then return host.pitEntry(), host.pitExit() end
  if p.kind == 'joker' then
    local j = host.joker()
    return { j[1] }, { j[#j] }
  end
  local g = (host.branchesAt(p.slot) or {})[p.alt]
  return { g }, { g }
end

-- The index of the point of pts (from `from` on) nearest to any of gates.
local function nearestTo(pts, gates, from)
  local best, at = math.huge, nil
  for _, g in ipairs(gates) do
    local gx, gy = tonumber(g.x), tonumber(g.y)
    if gx and gy then
      for i = from, math.floor(#pts / 2) do
        local dx, dy = pts[i * 2 - 1] - gx, pts[i * 2] - gy
        local d = dx * dx + dy * dy
        if d < best then best, at = d, i end
      end
    end
  end
  return at
end

-- An extra as drawn: from where it leaves the lap to where it rejoins it, each
-- end on the lap. One that never leaves it (its gates gone) is drawn whole.
function D.joinToLap(p, lapPts, closed)
  local pts = p.points
  local n = math.floor(#pts / 2)
  if n < 2 or #lapPts < 4 then return pts end
  local L = lapLine(lapPts, closed)
  local on2 = ON_LAP * ON_LAP
  local cache = {}
  local function near(i)
    local c = cache[i]
    if not c then
      local d, qx, qy, at = nearest(L, pts[i * 2 - 1], pts[i * 2])
      c = { d = d, x = qx, y = qy, at = at }
      cache[i] = c
    end
    return c
  end
  local first, last
  for i = 1, n do
    if near(i).d > on2 then first = i; break end
  end
  for i = n, 1, -1 do
    if near(i).d > on2 then last = i; break end
  end
  local gin, gout = ownGates(p)
  local a = nearestTo(pts, gin, 1)
  local b = a and nearestTo(pts, gout, a) or nil
  if a then first = first and math.min(first, a) or a end
  if b then last = last and math.max(last, b) or b end
  if not (first and last) or first > last then return pts end
  local out = {}
  local function put(x, y)
    out[#out + 1] = round1(x)
    out[#out + 1] = round1(y)
  end
  -- The point before `first` is on the lap: start at its foot. An end already
  -- off the lap merges in at an angle, as far along it as it is off it.
  local join2 = JOIN * JOIN
  if first > 1 then
    put(near(first - 1).x, near(first - 1).y)
  elseif near(1).d <= join2 then
    put(along(L, near(1).at - math.sqrt(near(1).d)))
  end
  for i = first, last do put(pts[i * 2 - 1], pts[i * 2]) end
  if last < n then
    put(near(last + 1).x, near(last + 1).y)
  elseif near(n).d <= join2 then
    put(along(L, near(n).at + math.sqrt(near(n).d)))
  end
  if #out < 4 then return pts end
  return out
end

local function addSegs(segs, pts, closed)
  local n = math.floor(#pts / 2)
  for i = 1, n - 1 do
    segs[#segs + 1] = pts[i * 2 - 1]; segs[#segs + 1] = pts[i * 2]
    segs[#segs + 1] = pts[i * 2 + 1]; segs[#segs + 1] = pts[i * 2 + 2]
  end
  if closed and n > 2 then
    segs[#segs + 1] = pts[n * 2 - 1]; segs[#segs + 1] = pts[n * 2]
    segs[#segs + 1] = pts[1]; segs[#segs + 1] = pts[2]
  end
end

-- { rev, layout, recorded, closed, points, line, paths } or nil with no track.
function D.trackMapShape()
  local route = host.route()
  local key = routeKey(route)
  if key ~= shape.routeKey then
    shape.routeKey = key
    bump()
  end
  if shape.built then return shape.built end
  if #route == 0 then return nil end
  local closed = not host.pointToPoint()
  local pts, recorded = shape.outline, true
  if pts then
    -- Here as well as when recorded: maps kept before were not closed.
    if closed then pts = D.closeLap(pts) end
    pts = D.smooth(pts, closed)
  else
    recorded = false
    pts = {}
    for _, wp in ipairs(route) do addPoint(pts, wp) end
  end
  -- A joker switched off is nobody's route: not drawn.
  local skip = not host.jokerOn() and 'joker' or nil
  local paths, have = {}, {}
  for _, p in ipairs(shape.paths or {}) do
    have[pathKey(p)] = true
    if p.kind ~= skip then
      paths[#paths + 1] = { kind = p.kind, slot = p.slot, alt = p.alt, recorded = true, points = p.points }
    end
  end
  for _, p in ipairs(sketches(route, have)) do
    if p.kind ~= skip then
      p.recorded = false
      paths[#paths + 1] = p
    end
  end
  for _, p in ipairs(paths) do
    p.points = D.joinToLap(p, pts, closed)
    if p.recorded then p.points = D.smooth(p.points, false) end
  end
  local segs = {}
  addSegs(segs, pts, closed)
  local lapSegs = #segs
  for _, p in ipairs(paths) do addSegs(segs, p.points, false) end
  shape.segs = segs
  -- THE LINE IS THE GATE: where the drawn lap crosses it, at the gate's own
  -- angle. Squared to the lap it took the angle of the piece joining the lap's
  -- ends, which ran across the road. A lap that never crosses it within reach
  -- of its width gets it where the lap passes nearest.
  local s = route[#route]
  local lx, ly = s.x, s.y
  local hx, hy = tonumber(s.hx) or 0, tonumber(s.hy) or 1
  local reach = (tonumber(s.width) or 20) / 2 + 5
  local side = math.huge
  for i = 1, lapSegs - 3, 4 do
    local x1, y1, x2, y2 = segs[i], segs[i + 1], segs[i + 2], segs[i + 3]
    local d1 = (x1 - s.x) * hx + (y1 - s.y) * hy
    local d2 = (x2 - s.x) * hx + (y2 - s.y) * hy
    if (d1 <= 0) ~= (d2 <= 0) then
      local t = d1 / (d1 - d2)
      local ix, iy = x1 + (x2 - x1) * t, y1 + (y2 - y1) * t
      local off = math.abs((ix - s.x) * hy - (iy - s.y) * hx)
      if off <= reach and off < side then side, lx, ly = off, ix, iy end
    end
  end
  if side == math.huge then
    local best = SNAP * SNAP
    for i = 1, lapSegs - 3, 4 do
      local d, qx, qy = segDist2(s.x, s.y, segs[i], segs[i + 1], segs[i + 2], segs[i + 3])
      if d <= best then best, lx, ly = d, qx, qy end
    end
  end
  shape.built = {
    rev = shape.rev,
    layout = shape.name,
    recorded = recorded,
    closed = closed,
    points = pts,
    line = {
      x = round1(lx), y = round1(ly),
      hx = math.floor(hx * 1000 + 0.5) / 1000, hy = math.floor(hy * 1000 + 0.5) / 1000,
      width = tonumber(s.width) or 20,
    },
    paths = paths,
  }
  return shape.built
end

-- Where a car at (x, y) is drawn: on the nearest line within SNAP, else there.
function D.snap(x, y)
  local segs = shape.segs
  if not segs then return x, y end
  local best, bx, by = SNAP * SNAP, nil, nil
  for i = 1, #segs - 3, 4 do
    local d, qx, qy = segDist2(x, y, segs[i], segs[i + 1], segs[i + 2], segs[i + 3])
    if d <= best then best, bx, by = d, qx, qy end
  end
  if bx then return bx, by end
  return x, y
end

-- Deep equality of two decoded layouts, the map left out.
local MAP_KEYS = { outline = true, paths = true, pace = true }
local function same(a, b, top)
  if type(a) ~= type(b) then return false end
  if type(a) ~= 'table' then return a == b end
  for k, v in pairs(a) do
    if not (top and MAP_KEYS[k]) and not same(v, b[k]) then return false end
  end
  for k in pairs(b) do
    if not (top and MAP_KEYS[k]) and a[k] == nil then return false end
  end
  return true
end

-- The layout re-sent with only its map changed (recorded while the field had
-- it): not a new track, so lap tracking must survive it. The same map too is no
-- answer here: everything else re-applies as it always has.
function D.trackMapSame(data)
  if shape.applied == nil or type(data) ~= 'table' then return false end
  if same(cleanOutline(data.outline), shape.outline) and same(cleanPaths(data.paths), shape.paths)
    and same(data.outline and cleanPace(data.pace), shape.pace) then
    return false
  end
  return same(data, shape.applied, true)
end

local function stopRecording(why)
  if not rec.on then return end
  rec.on, rec.lap, rec.since, rec.extra, rec.px = false, nil, nil, nil, nil
  if why then msg(why) end
  pushRec()
end

-- A layout applied (onApplyLayout).
function D.trackMapLayout(data)
  if type(data) ~= 'table' then return end
  local name = type(data.name) == 'string' and data.name or nil
  if name ~= shape.name then stopRecording('Map recording stopped: another layout was loaded') end
  shape.applied = data
  shape.name = name
  shape.outline = cleanOutline(data.outline)
  shape.pace = shape.outline and cleanPace(data.pace)
  shape.paths = cleanPaths(data.paths)
  bump()
end

-- The map of the loaded layout: { name, points, pace, paths }, the whole of it.
function D.trackMapOutline(t)
  if type(t) ~= 'table' or t.name ~= shape.name then return end
  shape.outline = cleanOutline(t.points)
  shape.pace = shape.outline and cleanPace(t.pace)
  shape.paths = cleanPaths(t.paths)
  if shape.applied then
    shape.applied.outline, shape.applied.pace, shape.applied.paths = shape.outline, shape.pace, shape.paths
  end
  bump()
end

-- The recorded map of the loaded track, for a save under ITS name (a shared
-- file's map reaches the server this way). A Save As under another name is
-- another track: nil.
local function heldFor(name)
  return type(name) == 'string' and type(shape.name) == 'string' and name:lower() == shape.name:lower()
end
function D.trackMapHeld(name)
  return heldFor(name) and shape.outline or nil
end
function D.trackMapHeldPace(name)
  return heldFor(name) and shape.pace or nil
end
function D.trackMapHeldPaths(name)
  return heldFor(name) and shape.paths or nil
end

-- The track was cleared.
function D.trackMapClear()
  stopRecording('Map recording stopped: the track was cleared')
  shape.applied, shape.name, shape.outline, shape.pace, shape.paths = nil, nil, nil, nil, nil
  bump()
end

-- RM_Update: the team colors and a map recorded for the loaded track.
function D.trackMapState(data)
  if type(data) ~= 'table' then return end
  if type(data.teams) == 'table' then
    teamColor = {}
    for _, t in pairs(data.teams) do
      if type(t) == 'table' and tonumber(t.id) and type(t.color) == 'string' then
        teamColor[tonumber(t.id)] = t.color
      end
    end
  end
  if type(data.trackOutline) == 'table' then D.trackMapOutline(data.trackOutline) end
end

-- ---------------------------------------------------------------------------
-- Recording
-- ---------------------------------------------------------------------------
local function lapGates()
  local n = #host.route()
  local p2p = host.pointToPoint()
  -- A circuit starts at the S/F line (the last gate); a stage at gate 1.
  return n, p2p and 1 or n, p2p and 2 or 1
end

function D.trackMapRecState()
  local n = lapGates()
  local e = rec.extra
  return {
    state = rec.on and 'on' or 'off',
    gate = rec.lap and rec.lap.next or nil,
    gates = n,
    extra = e and label(e.kind, e.slot, e.alt) or nil,
    saved = rec.saved,
  }
end

-- Record Map, and pressed again, Stop.
function D.trackMapRecord()
  if rec.on then
    stopRecording('Map recording stopped')
    return
  end
  if not host.isAdmin() then
    msg('Recording a map takes an admin login')
    return
  end
  local n = lapGates()
  if n < 2 or not shape.name then
    msg('Load a saved layout with at least two gates first')
    return
  end
  if host.unsaved() then
    msg('Save the layout first: the map is kept with the saved layout')
    return
  end
  rec.on, rec.lap, rec.since, rec.extra, rec.px, rec.saved = true, nil, nil, nil, nil, {}
  msg('Recording the map: drive the lap, the pit lane, the joker or a branch. '
    .. 'Each is kept when you finish it; drive one again to redo it. AI drivers take the '
    .. 'lap at the speed you do. Press Stop when done')
  pushRec()
end

-- Kept: thinned, held here at once, and sent.
local function keepRoute(kind, slot, alt, pts, v, seconds)
  local closed = kind == 'main' and not host.pointToPoint()
  if closed then pts = D.closeLap(pts) end
  local out, kept = D.thin(pts)
  local pace = kind == 'main' and D.paceAlong(pts, v, out, kept, closed) or nil
  local what = label(kind, slot, alt)
  -- The server's floor: a lap takes three points, an extra two.
  if #out < (kind == 'main' and 6 or 4) then
    msg('Map: ' .. what .. ' was too short to keep')
    return
  end
  if kind == 'main' then
    shape.outline, shape.pace = out, pace
  else
    local e = { kind = kind, slot = slot, alt = alt, points = out }
    local list, put = {}, false
    for _, p in ipairs(shape.paths or {}) do
      if pathKey(p) == pathKey(e) then list[#list + 1] = e; put = true else list[#list + 1] = p end
    end
    if not put then list[#list + 1] = e end
    shape.paths = list
  end
  if shape.applied then
    shape.applied.outline, shape.applied.pace, shape.applied.paths = shape.outline, shape.pace, shape.paths
  end
  bump()
  local seen = false
  for _, s in ipairs(rec.saved) do if s == what then seen = true end end
  if not seen then rec.saved[#rec.saved + 1] = what end
  local size = (seconds and string.format('%.1f s, ', seconds) or '') .. (#out / 2) .. ' points'
  if host.inMultiplayer() then
    TriggerServerEvent('RM_SaveOutline', jsonEncode({
      name = shape.name, kind = kind ~= 'main' and kind or nil, slot = slot, alt = alt, outline = out, pace = pace,
    }))
    msg('Map: ' .. what .. ' kept (' .. size .. ') and sent to the server')
  else
    msg('Map: ' .. what .. ' kept (' .. size .. '). Offline, so it is not saved')
  end
end

-- What was half driven goes; the session stays on.
local function drop(why)
  local had = rec.lap ~= nil or rec.extra ~= nil
  rec.lap, rec.since, rec.extra = nil, nil, nil
  if had then msg('Map: the run in progress was thrown away (' .. why .. '): drive it again') end
  pushRec()
end

local function push(t, x, y)
  t[#t + 1] = x
  t[#t + 1] = y
end

local function copy(t)
  local o = {}
  for i = 1, #t do o[i] = t[i] end
  return o
end

local function anyCrossed(list, p0, p1)
  for _, g in ipairs(list) do
    if host.crossesGate(g, p0, p1) then return true end
  end
  return false
end

local function newLap(firstNext, pos)
  rec.lap = { next = firstNext, pts = { pos.x, pos.y }, v = { rec.v }, t = 0 }
end

local function recordUpdate(dt)
  local veh, pos = host.sample()
  if not veh or not pos then return end
  local id = call(function () return veh:getID() end)
  local px, py, pz = rec.px, rec.py, rec.pz
  rec.px, rec.py, rec.pz = pos.x, pos.y, pos.z
  if not px then
    rec.veh, rec.lx, rec.ly, rec.t, rec.v = id, pos.x, pos.y, 0, 0
    return
  end
  if id ~= rec.veh then
    rec.veh = id
    drop('another car')
    return
  end
  local dx, dy = pos.x - px, pos.y - py
  if dx * dx + dy * dy > JUMP * JUMP then
    drop('the car jumped')
    return
  end

  -- Samples, into every run under way.
  rec.t = rec.t + dt
  if rec.lap then rec.lap.t = rec.lap.t + dt end
  local ex, ey = pos.x - rec.lx, pos.y - rec.ly
  if ex * ex + ey * ey >= STEP * STEP then
    -- The car's own speed: slow motion, or a PC that cannot keep up, stretches the clock.
    local u = call(function () return veh:getVelocity() end)
    if u then rec.v = math.min(math.sqrt(u.x * u.x + u.y * u.y), 200)
    elseif rec.t > 0 then rec.v = math.min(math.sqrt(ex * ex + ey * ey) / rec.t, 200) end
    rec.lx, rec.ly, rec.t = pos.x, pos.y, 0
    if rec.lap then
      push(rec.lap.pts, pos.x, pos.y)
      rec.lap.v[#rec.lap.v + 1] = rec.v
    end
    if rec.since then push(rec.since, pos.x, pos.y) end
    if rec.extra then push(rec.extra.pts, pos.x, pos.y) end
  end
  if rec.extra and #rec.extra.pts > RUN_MAX then rec.extra = nil end
  if rec.lap and #rec.lap.pts > RUN_MAX then rec.lap = nil end

  local p0 = { x = px, y = py, z = pz }
  local route = host.route()
  local n, startAt, firstNext = lapGates()

  -- Entering an extra: it starts back at the last main gate. A lap under way is
  -- no lap of the main gates any more (a pit lane can bypass the line, and the
  -- next pass would join two laps): it starts again at the start gate.
  local function begin(kind, slot, alt, nextJoker)
    local pts = rec.since and copy(rec.since) or {}
    push(pts, pos.x, pos.y)
    rec.extra = { kind = kind, slot = slot, alt = alt, next = nextJoker, done = false, pts = pts }
    rec.lap = nil
    pushRec()
  end
  local e = rec.extra
  if anyCrossed(host.pitEntry(), p0, pos) then
    begin('pit')
  elseif e and e.kind == 'pit' and anyCrossed(host.pitExit(), p0, pos) then
    e.done = true
  end
  local joker = host.joker()
  if #joker > 0 then
    if host.crossesGate(joker[1], p0, pos) then
      begin('joker', nil, nil, 2)
    elseif e and e.kind == 'joker' and joker[e.next] and host.crossesGate(joker[e.next], p0, pos) then
      e.next = e.next + 1
    end
    if rec.extra and rec.extra.kind == 'joker' and rec.extra.next > #joker then rec.extra.done = true end
  end
  for slot = 1, n do
    for alt, g in ipairs(host.branchesAt(slot) or {}) do
      if host.crossesGate(g, p0, pos) then
        begin('branch', slot, alt)
        rec.extra.done = true
      end
    end
  end

  -- A main gate: closes a finished extra, moves the lap on, anchors the next.
  local hit = nil
  for i = 1, n do
    if host.crossesGate(route[i], p0, pos) then hit = i; break end
  end
  if not hit then return end
  e = rec.extra
  if e and e.done then
    push(e.pts, pos.x, pos.y)
    rec.extra = nil
    keepRoute(e.kind, e.slot, e.alt, e.pts)
    pushRec()
  end
  local lap = rec.lap
  if lap and hit == lap.next then
    if lap.next >= n then
      push(lap.pts, pos.x, pos.y)
      lap.v[#lap.v + 1] = rec.v
      rec.lap = nil
      keepRoute('main', nil, nil, lap.pts, lap.v, lap.t)
    else
      lap.next = lap.next + 1
    end
    pushRec()
  end
  -- Over the line again before the first gate: from here, not with the way back in it.
  if hit == startAt and (not rec.lap or rec.lap.next == firstNext) then
    newLap(firstNext, pos)
    pushRec()
  elseif hit == startAt then
    -- At the start gate again with gates to go: start over from here.
    newLap(firstNext, pos)
    msg('Map: a gate of the lap was missed: recording the lap again from the start gate')
    pushRec()
  end
  rec.since = {}
  push(rec.since, pos.x, pos.y)
end

-- Our car was reset (onVehicleResetted).
function D.trackMapReset(vehId)
  if rec.on and vehId == rec.veh then drop('reset') end
end

-- ---------------------------------------------------------------------------
-- The cars
-- ---------------------------------------------------------------------------
local function ownerOf(id)
  if clock - owners.at >= OWNERS_EVERY or (owners.map[id] == nil and clock - owners.at >= 1) then
    owners.at = clock
    owners.map = {}
    if MPVehicleGE and type(MPVehicleGE.getVehicles) == 'function' then
      local list = call(MPVehicleGE.getVehicles)
      if type(list) == 'table' then
        for _, v in pairs(list) do
          if type(v) == 'table' and v.gameVehicleID ~= nil and v.ownerID ~= nil then
            owners.map[v.gameVehicleID] = tonumber(v.ownerID)
          end
        end
      end
    end
  end
  return owners.map[id]
end

local function rowsByPid()
  local out = {}
  local rows = host.rows()
  if type(rows) ~= 'table' then return out end
  for _, r in ipairs(rows) do
    if type(r) == 'table' and tonumber(r.id) then out[tonumber(r.id)] = r end
  end
  return out
end

-- Every car on the map: { id = player id or nil, x, y } (on a line when near
-- one) and, for the app, its vehicle (v), place (p), number (n), team color (c)
-- and whether it is ours (me).
function D.scan()
  local list = {}
  local mine = host.ownVehicle()
  local myId = mine and call(function () return mine:getID() end)
  local racing = host.inSession()
  local byPid = rowsByPid()
  host.forEachVehicle(nil, function (veh, id)
    if call(function () return veh:isHidden() end) then return end
    -- PhoenixMP switches far cars off on a slow PC, and knows where they are.
    local far = phoenixMP and phoenixMP.place and call(function () return phoenixMP.place(id) end)
    if not far and call(function () return veh:getActive() end) == false then return end
    if call(function () return tostring(veh:getJBeamFilename()) end) == 'unicycle' then return end
    if host.isTowed(veh) then return end
    local p = far or call(function () return veh:getPosition() end)
    if not p then return end
    local pid = ownerOf(id)
    local x, y = D.snap(p.x, p.y)
    local car = { id = pid, v = id, x = round1(x), y = round1(y) }
    if id == myId then car.me = true end
    local r = pid and byPid[pid]
    if r then
      if racing then car.p = tonumber(r.position) end
      car.n = tonumber(r.number)
      -- The driver's own color (Teams tab), else their team's.
      local own = type(r.color) == 'string' and r.color:match('^#%x%x%x%x%x%x$') or nil
      car.c = own or teamColor[tonumber(r.team)]
    end
    list[#list + 1] = car
  end)
  return list
end

-- The app's ping. `fresh`: a new copy of the app, which needs the shape.
function D.trackMapOpen(fresh)
  if fresh == true or cars.lease <= 0 then cars.sentRev = -1 end
  cars.lease = LEASE_FOR
  cars.wait = math.min(cars.wait, 0)
end

-- The app closed.
function D.trackMapClose()
  cars.lease = 0
end

function D.trackMapCars()
  return cars.list, cars.seq
end

function D.trackMapUpdate(dt)
  dt = tonumber(dt) or 0
  clock = clock + dt
  if rec.on then recordUpdate(dt) end
  if cars.lease > 0 then cars.lease = cars.lease - dt end
  local app = cars.lease > 0
  local feed = host.feedWants()
  if not (app or feed) then
    cars.list = nil
    return
  end
  cars.wait = cars.wait - dt
  if cars.wait > 1e-6 then return end
  cars.wait = math.max(cars.wait + CARS_EVERY, 0)
  local s = D.trackMapShape()
  local list = s and D.scan() or {}
  cars.list, cars.seq = list, cars.seq + 1
  if feed then host.feedTrack(s); host.feedCars(list, cars.seq) end
  if app then
    local payload = { cars = list }
    local rev = s and s.rev or -2
    if rev ~= cars.sentRev then
      cars.sentRev = rev
      payload.shape = s or { points = {} }
    elseif not s then
      return
    end
    guihooks.trigger('RaceManagerTrackMap', payload)
  end
end

return D
