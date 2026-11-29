-- Phoenix Race Manager: THE TRACK MAP, client side.
--
-- The loaded track's shape and where every car is on it, for the Track Map app
-- (RaceManagerTrackMap) and the broadcast feed (feed.lua: /track.json,
-- /cars.json, the stream's `track` and `cars` events).
--
-- THE SHAPE is the layout's recorded outline when it has one, else its gates
-- joined in order. An admin records the outline by driving one lap with Record
-- Map armed: the car's path from the start gate round through every gate in
-- order, tested with the same gate crossing timing uses (host.crossedAt). A
-- reset, a jump or another car throws the lap away and waits for the start gate
-- again. The path is thinned to TOL and sent on RM_SaveOutline; the server keeps
-- it with the layout and hands it out with RM_ApplyLayout.
--
-- THE CARS come from this game's own world, where BeamMP spawns everybody, so
-- nothing new crosses the network. Scanned CARS_EVERY, and only while somebody
-- wants them: the app on screen (it renews a lease) or a feed reader.

local D = {}
local host

local CARS_EVERY   = 0.2    -- seconds between scans while wanted
local LEASE_FOR    = 5      -- seconds the app is served after its last ping
local OWNERS_EVERY = 2      -- seconds between refreshes of the vehicle-to-player map
local STEP         = 2      -- meters between kept samples of the recorded lap
local JUMP         = 60     -- meters in one frame: a teleport, not driving
local TOL          = 1      -- meters a thinned outline may stray from the lap
D.MAX_POINTS       = 600    -- the server's cap (race.OUTLINE_MAX numbers / 2)

local shape = {
  rev = 0,
  name = nil,        -- the applied layout's name
  applied = nil,     -- its decoded payload, for D.trackMapSame
  outline = nil,     -- recorded points, flat { x1, y1, x2, y2, ... }
  routeKey = nil,    -- the gates the fallback was built from
  built = nil,       -- the shape as sent, rebuilt on a new rev
}
-- off | armed (waiting for the start gate) | driving (recording)
local rec = { state = 'off', next = 0, pts = nil, lx = 0, ly = 0, px = nil, py = nil, pz = nil, veh = nil }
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
end

local function msg(text)
  if host and host.editorMsg then host.editorMsg(text) end
end

-- ---------------------------------------------------------------------------
-- Thinning (Douglas-Peucker), iterative: a long lap would recurse deep.
-- ---------------------------------------------------------------------------
local function segDist2(px, py, x1, y1, x2, y2)
  local dx, dy = x2 - x1, y2 - y1
  local len2 = dx * dx + dy * dy
  local t = len2 > 0 and ((px - x1) * dx + (py - y1) * dy) / len2 or 0
  if t < 0 then t = 0 elseif t > 1 then t = 1 end
  local ex, ey = x1 + dx * t - px, y1 + dy * t - py
  return ex * ex + ey * ey
end

function D.simplify(flat, tol)
  local n = math.floor(#flat / 2)
  if n <= 2 then
    local out = {}
    for i = 1, n * 2 do out[i] = flat[i] end
    return out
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
  local out = {}
  for i = 1, n do
    if keep[i] then
      out[#out + 1] = flat[i * 2 - 1]
      out[#out + 1] = flat[i * 2]
    end
  end
  return out
end

-- Thinned until the server takes it, a tenth of a meter.
function D.thin(flat)
  local tol, out = TOL, D.simplify(flat, TOL)
  while #out > D.MAX_POINTS * 2 do
    tol = tol * 1.5
    out = D.simplify(flat, tol)
  end
  for i = 1, #out do out[i] = round1(out[i]) end
  return out
end

-- ---------------------------------------------------------------------------
-- The shape
-- ---------------------------------------------------------------------------
local function cleanOutline(v)
  if type(v) ~= 'table' or #v < 6 or #v % 2 ~= 0 then return nil end
  local out = {}
  for i = 1, #v do
    local x = tonumber(v[i])
    if not x or x ~= x or math.abs(x) > 1e5 then return nil end
    out[i] = x
  end
  return out
end

-- The gates, as the fallback is built from them. An edit in the editor moves
-- the fallback with it.
local function routeKey(route)
  local n = #route
  if n == 0 then return '' end
  local a, b = route[1], route[n]
  return n .. ':' .. round1(a.x) .. ',' .. round1(a.y) .. ':' .. round1(b.x) .. ',' .. round1(b.y)
end

-- { rev, layout, recorded, closed, points, line } or nil with no track.
function D.trackMapShape()
  local route = host.route()
  local key = routeKey(route)
  if key ~= shape.routeKey then
    shape.routeKey = key
    bump()
  end
  if shape.built then return shape.built end
  if #route == 0 then return nil end
  local pts, recorded = shape.outline, true
  if not pts then
    recorded = false
    pts = {}
    for _, wp in ipairs(route) do
      pts[#pts + 1] = round1(wp.x)
      pts[#pts + 1] = round1(wp.y)
    end
  end
  local s = route[#route]
  shape.built = {
    rev = shape.rev,
    layout = shape.name,
    recorded = recorded,
    closed = not host.pointToPoint(),
    points = pts,
    line = { x = round1(s.x), y = round1(s.y), hx = tonumber(s.hx) or 0, hy = tonumber(s.hy) or 1,
             width = tonumber(s.width) or 20 },
  }
  return shape.built
end

-- Deep equality of two decoded layouts, the outline left out.
local function same(a, b, top)
  if type(a) ~= type(b) then return false end
  if type(a) ~= 'table' then return a == b end
  for k, v in pairs(a) do
    if not (top and k == 'outline') and not same(v, b[k]) then return false end
  end
  for k in pairs(b) do
    if not (top and k == 'outline') and a[k] == nil then return false end
  end
  return true
end

-- The layout re-sent with only its outline changed (a map recorded while the
-- field had it): not a new track, so lap tracking must survive it. The same
-- outline too is no answer here: everything else re-applies as it always has.
function D.trackMapSame(data)
  if shape.applied == nil or type(data) ~= 'table' then return false end
  if same(cleanOutline(data.outline), shape.outline) then return false end
  return same(data, shape.applied, true)
end

local function stopRecording(why)
  if rec.state == 'off' then return end
  rec.state, rec.pts, rec.px = 'off', nil, nil
  if why then msg(why) end
  if host.pushRec then host.pushRec() end
end

-- A layout applied (onApplyLayout).
function D.trackMapLayout(data)
  if type(data) ~= 'table' then return end
  local name = type(data.name) == 'string' and data.name or nil
  if name ~= shape.name then stopRecording('Map recording stopped: another layout was loaded') end
  shape.applied = data
  shape.name = name
  shape.outline = cleanOutline(data.outline)
  bump()
end

-- An outline for the loaded layout: { name, points }.
function D.trackMapOutline(t)
  if type(t) ~= 'table' or t.name ~= shape.name then return end
  shape.outline = cleanOutline(t.points)
  if shape.applied then shape.applied.outline = shape.outline end
  bump()
end

-- The recorded outline of the loaded track, for a save under ITS name (a
-- shared file's map reaches the server this way). A Save As under another name
-- is another track: nil.
function D.trackMapHeld(name)
  if type(name) ~= 'string' or type(shape.name) ~= 'string' then return nil end
  if name:lower() ~= shape.name:lower() then return nil end
  return shape.outline
end

-- The track was cleared.
function D.trackMapClear()
  stopRecording('Map recording stopped: the track was cleared')
  shape.applied, shape.name, shape.outline = nil, nil, nil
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
-- Recording a lap
-- ---------------------------------------------------------------------------
local function gates()
  local n = #host.route()
  local p2p = host.pointToPoint()
  -- A circuit starts at the S/F line (the last gate); a stage at gate 1.
  return n, p2p and 1 or n, p2p and 2 or 1
end

function D.trackMapRecState()
  local n = gates()
  return { state = rec.state, gate = rec.state == 'driving' and rec.next or nil, gates = n }
end

local function arm(why)
  rec.state, rec.pts, rec.px, rec.veh = 'armed', nil, nil, nil
  if why then msg(why) end
  if host.pushRec then host.pushRec() end
end

-- Record Map, and pressed again, Cancel.
function D.trackMapRecord()
  if rec.state ~= 'off' then
    stopRecording('Map recording cancelled')
    return
  end
  if not host.isAdmin() then
    msg('Recording a map takes an admin login')
    return
  end
  local n = gates()
  if n < 2 or not shape.name then
    msg('Load a saved layout with at least two gates first')
    return
  end
  if host.unsaved() then
    msg('Save the layout first: the map is kept with the saved layout')
    return
  end
  arm(host.pointToPoint()
    and 'Record Map: drive through checkpoint 1, then every gate to the finish'
    or 'Record Map: drive through the start line, then one lap through every gate')
end

local function finish()
  local pts = rec.pts
  rec.state, rec.pts, rec.px = 'off', nil, nil
  local out = D.thin(pts)
  if #out < 6 then
    msg('Map not recorded: the lap was too short')
    if host.pushRec then host.pushRec() end
    return
  end
  shape.outline = out
  if shape.applied then shape.applied.outline = out end
  bump()
  if host.inMultiplayer() then
    TriggerServerEvent('RM_SaveOutline', jsonEncode({ name = shape.name, outline = out }))
    msg('Map recorded (' .. (#out / 2) .. ' points) and sent to the server')
  else
    msg('Map recorded (' .. (#out / 2) .. ' points). Offline, so it is not saved')
  end
  if host.pushRec then host.pushRec() end
end

local function keep(x, y)
  local p = rec.pts
  p[#p + 1] = x
  p[#p + 1] = y
  rec.lx, rec.ly = x, y
end

local function recordUpdate()
  local veh, pos = host.sample()
  if not veh or not pos then return end
  local id = call(function () return veh:getID() end)
  local px, py, pz = rec.px, rec.py, rec.pz
  rec.px, rec.py, rec.pz = pos.x, pos.y, pos.z
  if not px then return end
  local dx, dy = pos.x - px, pos.y - py
  if dx * dx + dy * dy > JUMP * JUMP then
    if rec.state == 'driving' then arm('Map lap thrown away (the car jumped): drive through the start gate again') end
    return
  end
  local n, startAt, firstNext = gates()
  local p0 = { x = px, y = py, z = pz }
  if rec.state == 'armed' then
    if host.crossedAt(startAt, p0, pos) then
      rec.state, rec.next, rec.veh, rec.pts = 'driving', firstNext, id, {}
      keep(pos.x, pos.y)
      msg('Recording the map: ' .. (n - firstNext + 1) .. ' gates to go')
      if host.pushRec then host.pushRec() end
    end
    return
  end
  if id ~= rec.veh then
    arm('Map lap thrown away (another car): drive through the start gate again')
    return
  end
  local ex, ey = pos.x - rec.lx, pos.y - rec.ly
  if ex * ex + ey * ey >= STEP * STEP then keep(pos.x, pos.y) end
  if host.crossedAt(rec.next, p0, pos) then
    if rec.next >= n then
      keep(pos.x, pos.y)
      finish()
      return
    end
    rec.next = rec.next + 1
    if host.pushRec then host.pushRec() end
  elseif host.crossedAt(startAt, p0, pos) then
    -- At the start gate again with gates to go (one missed, or the lap began
    -- the wrong way through it): start over from here.
    local missed = rec.next ~= firstNext
    rec.next, rec.pts = firstNext, {}
    keep(pos.x, pos.y)
    if missed then msg('A gate was missed: recording the map again from the start gate') end
    if host.pushRec then host.pushRec() end
  end
end

-- Our car was reset (onVehicleResetted).
function D.trackMapReset(vehId)
  if rec.state == 'driving' and vehId == rec.veh then
    arm('Map lap thrown away (reset): drive through the start gate again')
  end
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

-- Every car on the map: { id = player id or nil, x, y } and, for the app, its
-- vehicle (v), place (p), number (n), team color (c) and whether it is ours (me).
function D.scan()
  local list = {}
  local mine = host.ownVehicle()
  local myId = mine and call(function () return mine:getID() end)
  local racing = host.inSession()
  local byPid = rowsByPid()
  host.forEachVehicle(nil, function (veh, id)
    if call(function () return veh:isHidden() end) then return end
    if call(function () return veh:getActive() end) == false then return end
    if call(function () return tostring(veh:getJBeamFilename()) end) == 'unicycle' then return end
    if host.isTowed(veh) then return end
    local p = call(function () return veh:getPosition() end)
    if not p then return end
    local pid = ownerOf(id)
    local car = { id = pid, v = id, x = round1(p.x), y = round1(p.y) }
    if id == myId then car.me = true end
    local r = pid and byPid[pid]
    if r then
      if racing then car.p = tonumber(r.position) end
      car.n = tonumber(r.number)
      car.c = teamColor[tonumber(r.team)]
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
  if rec.state ~= 'off' then recordUpdate() end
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
