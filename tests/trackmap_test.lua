-- Headless test for THE TRACK MAP in lua/ge/extensions/raceManager/trackmap.lua.
--
-- What is pinned here: the shape is the gates until a map is recorded; Record
-- Map keeps each route (the lap, a branch, the pit lane, the joker) the moment
-- it is finished, a route driven again replaces it, and one can be driven
-- alone; a reset, a jump or a missed gate never gets a broken lap saved; cars
-- near a line are drawn on it; a re-sent layout that differs only by its map
-- keeps lap tracking; and the cars are scanned and pushed only while the app
-- renews its lease or the feed asks.
--
-- Run from the repo root: lua5.3 tests/trackmap_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

-- ---------------------------------------------------------------------------
-- BeamNG / BeamMP stubs
-- ---------------------------------------------------------------------------
local hooks, handlers, sent = {}, {}, {}
local vehicles, byId = {}, {}

local function car(id, x, y, opts)
  opts = opts or {}
  local v = { id = id, x = x, y = y, z = 1, model = opts.model or 'etk800' }
  function v:getID() return self.id end
  function v:getPosition() return { x = self.x, y = self.y, z = self.z } end
  function v:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
  function v:getDirectionVector() return { x = 0, y = 1, z = 0 } end
  function v:getDirectionVectorUp() return { x = 0, y = 0, z = 1 } end
  function v:getVelocity() return { x = self.speed or 0, y = 0, z = 0 } end
  function v:getJBeamFilename() return self.model end
  function v:getInitialLength() return 4.5 end
  function v:getInitialWidth() return 1.9 end
  function v:getInitialHeight() return 1.4 end
  function v:isHidden() return false end
  function v:getActive() return true end
  function v:setPositionRotation(px, py, pz) self.x, self.y, self.z = px, py, pz end
  function v:queueLuaCommand() end
  function v:setMeshAlpha() end
  vehicles[#vehicles + 1] = v
  byId[id] = v
  return v
end

local me = car(7, 0, 150)

be               = { getPlayerVehicle = function () return me end }
getPlayerVehicle = function () return me end
getAllVehicles   = function () return vehicles end
getObjectByID    = function (id) return byId[id] end
beamng_version   = '0.39.0.0'

vec3 = function (x, y, z) return { x = x, y = y, z = z } end
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
log  = function () end
guihooks = { trigger = function (e, p) hooks[#hooks + 1] = { event = e, payload = p } end }

local mpVehicles = {}
MPVehicleGE = { getVehicles = function () return mpVehicles end }
MPGameNetwork      = {}
MPConfig           = { getPlayerServerID = function () return 1 end }
TriggerServerEvent = function (e, p) sent[#sent + 1] = { event = e, payload = p } end
AddEventHandler    = function (e, fn) handlers[e] = fn end
jsonEncode = function (t) return t end
jsonDecode = function (v) return v end
math.atan2 = math.atan2 or function (y, x) return math.atan(y, x) end

core_input_actionFilter = { setGroup = function () end, addAction = function () end }
core_vehicle_partmgmt   = { getConfig = function ()
  return { parts = {}, vars = {}, configName = 'Stock' }
end }

package.path = 'lua/ge/extensions/?.lua;' .. package.path
local RM = dofile('lua/ge/extensions/raceManager.lua')
RM.onExtensionLoaded()
local trackmap = require('raceManager/trackmap')

-- ---------------------------------------------------------------------------
-- Harness helpers
-- ---------------------------------------------------------------------------
local function frames(n, dt) for _ = 1, n do RM.onUpdate(dt or 0.05) end end
local function events(name)
  local out = {}
  for _, h in ipairs(hooks) do
    if h.event == name then out[#out + 1] = h.payload end
  end
  return out
end
local function lastMsg()
  local m = events('RaceManagerEditorMsg')
  return m[#m] and m[#m].msg or ''
end
local function saves()
  local out = {}
  for _, s in ipairs(sent) do
    if s.event == 'RM_SaveOutline' then out[#out + 1] = s.payload end
  end
  return out
end
-- The joker is on unless a test says otherwise: switched off, it is not drawn.
local function serverState(t)
  t.rmProtocol = 2
  if t.jokerEnabled == nil then t.jokerEnabled = true end
  handlers['RM_Update'](t)
end

-- A drawn line, rounded: every point of `want` within `tol` of it, in order,
-- and its ends within `ends` of want's ends.
local function rounded(pts, want, tol, ends)
  if not pts or #pts < 4 then return false end
  local function near(i, x, y, t) return math.abs(pts[i] - x) <= t and math.abs(pts[i + 1] - y) <= t end
  if not near(1, want[1], want[2], ends) or not near(#pts - 1, want[#want - 1], want[#want], ends) then
    return false
  end
  local i = 1
  for k = 1, #want - 1, 2 do
    while i < #pts and not near(i, want[k], want[k + 1], tol) do i = i + 2 end
    if i >= #pts then return false end
  end
  return true
end

-- A 200 m square driven clockwise from the top left: a gate in the middle of
-- each side, the S/F last, on the left side heading down.
local function gate(x, y, hx, hy) return { x = x, y = y, z = 0, hx = hx, hy = hy } end
local function square(name, extra)
  local l = {
    name = name or 'Square', width = 20, height = 8, depth = 2,
    checkpoints = {
      gate(100, 0, 1, 0), gate(200, 100, 0, 1), gate(100, 200, -1, 0), gate(0, 100, 0, -1),
    },
  }
  for k, v in pairs(extra or {}) do l[k] = v end
  return l
end
local CORNERS = { { 0, 0 }, { 200, 0 }, { 200, 200 }, { 0, 200 }, { 0, 0 } }

-- Drive straight to (x, y) in steps of `step` meters, a frame each.
local function driveTo(x, y, step)
  step = step or 2
  local dx, dy = x - me.x, y - me.y
  local n = math.max(1, math.ceil(math.sqrt(dx * dx + dy * dy) / step))
  local sx, sy = me.x, me.y
  for i = 1, n do
    me.x, me.y = sx + dx * i / n, sy + dy * i / n
    frames(1)
  end
end
-- One lap from (0, 150): down through the S/F, round, and through it again.
local function lap()
  for _, c in ipairs(CORNERS) do driveTo(c[1], c[2]) end
  driveTo(0, 200)
  driveTo(0, 90)
end

serverState({ phase = 'waiting', drivers = {}, youAreAdmin = true })

-- ---------------------------------------------------------------------------
-- Thinning
-- ---------------------------------------------------------------------------
do
  local line = {}
  for i = 0, 100 do line[#line + 1] = i; line[#line + 1] = 0 end
  local out = trackmap.simplify(line, 1)
  check(#out == 4 and out[1] == 0 and out[3] == 100, 'a straight line thins to its two ends')
  local wiggle = { 0, 0, 50, 0.5, 100, 0, 150, 30, 200, 0 }
  out = trackmap.simplify(wiggle, 1)
  check(#out == 8, 'half a meter off the line goes, thirty meters stays (got ' .. (#out / 2) .. ' points)')
  local long = {}
  for i = 0, 3999 do
    long[#long + 1] = i
    long[#long + 1] = (i % 2 == 0) and 0 or 5
  end
  out = trackmap.thin(long)
  check(#out <= trackmap.MAX_POINTS * 2, 'a lap too detailed is thinned until the server takes it (got '
    .. (#out / 2) .. ' points)')
end

-- ---------------------------------------------------------------------------
-- The shape: the gates, then the recorded map
-- ---------------------------------------------------------------------------
handlers['RM_ApplyLayout'](square())
local s = RM.trackMapShape()
check(s ~= nil and s.recorded == false and #s.points == 8, 'no map: the shape is the four gates')
check(s and s.closed == true and s.layout == 'Square', 'a circuit is closed, and named')
check(s and s.line and s.line.x == 0 and s.line.y == 100, 'the line is the S/F gate')
check(s and #s.paths == 0, 'and no extra routes')

local function state() return trackmap.trackMapRecState() end

-- ---------------------------------------------------------------------------
-- Record Map: the lap
-- ---------------------------------------------------------------------------
RM.trackMapRecord()
check(state().state == 'on', 'Record Map turns recording on')
me.x, me.y = 0, 150
frames(2)
lap()
local got = saves()
check(#got == 1, 'one clean lap sends one map (got ' .. #got .. ')')
local outline = got[1] and got[1].outline
check(got[1] and got[1].name == 'Square' and got[1].kind == nil, 'the lap, for the loaded layout')
check(outline and #outline >= 8 and #outline <= 14, 'the square thins to its corners (got '
  .. tostring(outline and #outline / 2) .. ' points)')
check(state().state == 'on' and state().saved[1] == 'the lap', 'recording stays on, and says what it kept')
s = RM.trackMapShape()
check(s and s.recorded == true and #s.points > #outline, 'the map is the shape at once, its corners rounded')
do
  local far = 0
  for i = 1, #outline - 1, 2 do
    local best = math.huge
    for k = 1, #s.points - 1, 2 do
      best = math.min(best, math.sqrt((s.points[k] - outline[i]) ^ 2 + (s.points[k + 1] - outline[i + 1]) ^ 2))
    end
    far = math.max(far, best)
  end
  check(far <= 4, 'within a few meters of every recorded point (farthest ' .. far .. ' m)')
end
check(RM.trackMapHeld('square') == outline, 'a save under its name sends it')

-- THE PACE: 30 m/s on the way right and left, 12 through the two sides between.
do
  local before = #saves()
  local function side(x, y, speed) me.speed = speed driveTo(x, y) end
  side(0, 200, 5) side(0, 100, 5)            -- a crawl to the line, and over it
  side(0, 0, 9) side(200, 0, 30) side(200, 200, 12) side(0, 200, 30) side(0, 90, 20)
  local got = saves()
  local p = got[#got]
  check(#got == before + 1 or #got == before + 2, 'the lap is sent')
  local pace, n = p.pace, p.pace and #p.pace or 0
  check(n > 100 and n <= trackmap.MAX_PACE, 'with its speed every few meters (got ' .. n .. ')')
  local function at(m) return pace[math.floor(m / 800 * (n - 1) + 1.5)] end
  check(pace and at(200) == 30 and at(400) == 12 and at(600) == 30 and at(780) == 20,
    'each where it was driven: ' .. table.concat({ at(200), at(400), at(600), at(780) }, ' '))
  check(pace and pace[1] == 20 and at(50) == 20, 'a standing start is driven as the lap ended: ' .. tostring(pace[1]))
  check(RM.trackMapHeldPace('square') == pace and RM.trackMapHeldPace('Square II') == nil, 'and a save sends it with the lap')
  check(lastMsg():find(' s, ', 1, true) ~= nil, 'the admin is told the lap time: ' .. lastMsg())
  -- The same track with only a new pace is no new track.
  local again = square()
  again.outline, again.pace = p.outline, { 9, 9, 9, 9, 9, 9, 9, 9 }
  check(RM.trackMapSame(again) == true, 'another pace is another map, not another track')
  handlers['RM_Update']({ phase = 'waiting', drivers = {}, rmProtocol = 2, youAreAdmin = true, jokerEnabled = true,
    trackOutline = { name = 'Square', points = p.outline, pace = { 1, 2, 3, 4, 5, 6, 7, 999 } } })
  check(RM.trackMapHeld('square') and RM.trackMapHeldPace('square') == nil, 'one that makes no sense is left out, the lap is not')
  me.speed = nil
  driveTo(0, 90)
end
check(RM.trackMapHeld('Square II') == nil, 'a Save As under another name does not')
sent = {}
lap()
check(#saves() >= 1, 'another lap redoes it: the newest replaces the old')

-- A reset throws the lap away; the next pass of the line starts it again.
sent = {}
driveTo(0, 50)
check(state().gate == 1, 'a lap under way, heading for gate 1')
RM.trackMapReset(7)
check(state().state == 'on' and state().gate == nil, 'a reset of our car throws the lap away, recording stays on')
driveTo(0, 0); driveTo(200, 0); driveTo(200, 200); driveTo(0, 200); driveTo(0, 90)
check(#saves() == 0, 'the lap after a reset is not saved: it began after the line')
check(state().gate == 1, 'the next pass of the line starts it')
lap()
check(#saves() == 1, 'and the next whole lap is saved')

-- A jump (a teleport) throws it away too.
sent = {}
driveTo(0, 50)
me.x, me.y = 200, 150
frames(1)
check(state().gate == nil and #saves() == 0, 'a jump of more than a few dozen meters throws the lap away')

-- A missed gate: the S/F again with gates to go starts over.
me.x, me.y = 0, 150
frames(2)
driveTo(0, 50)
driveTo(0, 0); driveTo(150, 0); driveTo(150, 200); driveTo(0, 200); driveTo(0, 90)
check(#saves() == 0, 'a lap that cut gate 2 is not saved')
check(lastMsg():find('missed', 1, true) ~= nil, 'and the driver is told a gate was missed')
check(state().gate == 1, 'the lap starts over from the line')

RM.trackMapRecord()
check(state().state == 'off', 'pressed again, Record Map stops')

-- Not an admin: refused.
serverState({ phase = 'waiting', drivers = {}, youAreAdmin = false })
RM.trackMapRecord()
check(state().state == 'off', 'a driver cannot record a map')
serverState({ phase = 'waiting', drivers = {}, youAreAdmin = true })

-- ---------------------------------------------------------------------------
-- The extras: a branch, the pit lane, the joker
-- ---------------------------------------------------------------------------
-- The branch is another way through gate 2, out wide at x = 260. The pit lane
-- runs down the left at x = -40, outside the S/F gate. The joker runs across
-- the top at y = 260, outside gate 3.
local extrasLayout = square('Extras', {
  branches = { { slot = 2, x = 260, y = 100, z = 0, hx = 0, hy = 1 } },
  pitEntry = { gate(-40, 170, 0, -1) },
  pitExit = { gate(-40, 40, 0, -1) },
  pits = { { x = -40, y = 120, z = 0, hx = 0, hy = -1, length = 8 }, { x = -40, y = 90, z = 0, hx = 0, hy = -1, length = 8 } },
  joker = { gate(140, 260, -1, 0), gate(60, 260, -1, 0) },
})
handlers['RM_ApplyLayout'](extrasLayout)
s = RM.trackMapShape()
local kinds = {}
for _, p in ipairs(s and s.paths or {}) do kinds[p.kind] = p end
check(kinds.pit and kinds.pit.recorded == false and #kinds.pit.points == 4,
  'no pit lane recorded: sketched from its entry to its exit, not through the stalls')
check(kinds.joker and kinds.joker.recorded == false and #kinds.joker.points == 4, 'the joker through its gates')
check(kinds.branch and kinds.branch.slot == 2 and kinds.branch.alt == 1 and #kinds.branch.points == 6,
  'a branch from the gate before it to the gate after')

local function savedOf(kind)
  local out = {}
  for _, p in ipairs(saves()) do if p.kind == kind then out[#out + 1] = p end end
  return out
end

sent = {}
RM.trackMapRecord()
me.x, me.y = 0, 150
frames(2)
driveTo(0, 90)        -- the line: a lap starts
-- The branch: gate 1, out round the branch gate, gate 3.
driveTo(0, 0); driveTo(200, 0); driveTo(260, 40); driveTo(260, 160); driveTo(200, 200)
check(state().extra == 'the branch at checkpoint 2', 'through the branch gate: recording the branch')
check(state().gate == nil, 'and the lap under way is dropped: it is no lap of the checkpoints')
driveTo(0, 200)
local b = savedOf('branch')[1]
check(b and b.slot == 2 and b.alt == 1, 'at gate 3 the branch is kept, for checkpoint 2, branch gate 1')
check(b and b.outline[1] == 100 and b.outline[2] == 0, 'it starts at gate 1, the gate before it')
check(b and b.outline[#b.outline - 1] == 100 and b.outline[#b.outline] == 200, 'and ends at gate 3')

-- The pit lane: in at the entry, out at the exit, kept at the next gate.
driveTo(0, 200); driveTo(-40, 180); driveTo(-40, 30)
check(state().extra == 'the pit lane', 'in at the pit entry: recording the pit lane')
driveTo(0, 0)
check(#savedOf('pit') == 0, 'out at the exit, not kept yet')
driveTo(200, 0)
local pl = savedOf('pit')[1]
check(pl and pl.outline[#pl.outline - 1] == 100 and pl.outline[#pl.outline] == 0, 'kept at gate 1, the next gate')
check(pl and pl.outline[1] == 100 and pl.outline[2] == 200, 'from gate 3, the gate before the entry')

-- The joker: both joker gates in order, kept at the next main gate.
driveTo(200, 200); driveTo(150, 260); driveTo(50, 260); driveTo(0, 200)
check(state().extra == 'the joker' and #savedOf('joker') == 0, 'through the joker: not kept until the next gate')
driveTo(0, 90)
local jk = savedOf('joker')[1]
check(jk and jk.outline[1] == 200 and jk.outline[2] == 100, 'kept at the S/F, from gate 2')

s = RM.trackMapShape()
kinds = {}
for _, p in ipairs(s.paths) do kinds[p.kind] = p end
check(kinds.pit.recorded and kinds.joker.recorded and kinds.branch.recorded, 'the shape has all three, recorded')
check(#s.paths == 3, 'and no sketch beside them')
local labels = table.concat(state().saved, ', ')
check(labels == 'the branch at checkpoint 2, the pit lane, the joker', 'the session lists what it kept (got '
  .. labels .. ')')
check(#savedOf(nil) == 0 and s.recorded == false, 'no lap was driven clean, so no lap was kept')

-- Redo the pit lane: the newest replaces it.
driveTo(0, 0); driveTo(200, 0); driveTo(200, 200); driveTo(0, 200)
driveTo(-40, 180); driveTo(-38, 30); driveTo(0, 0); driveTo(200, 0)
check(#savedOf('pit') == 2, 'driven again, the pit lane is sent again')
local pits = 0
for _, p in ipairs(RM.trackMapShape().paths) do if p.kind == 'pit' then pits = pits + 1 end end
check(pits == 1, 'and replaces the first: one pit lane')
check(RM.trackMapHeldPaths('extras') ~= nil and #RM.trackMapHeldPaths('extras') == 3,
  'a save under its name sends the extras too')
RM.trackMapRecord()

-- One route alone: Record Map, the joker, Stop.
sent = {}
RM.trackMapRecord()
me.x, me.y = 200, 50
frames(2)
driveTo(200, 200); driveTo(150, 260); driveTo(50, 260); driveTo(0, 200); driveTo(0, 90)
RM.trackMapRecord()
check(#saves() == 1 and saves()[1].kind == 'joker', 'one route alone: only that route is sent')

-- ---------------------------------------------------------------------------
-- Cars sit on the lines
-- ---------------------------------------------------------------------------
do
  -- No lap recorded here: the lap is the gates joined, a diamond. (53.5, 53.5)
  -- is 5 m off its side from the S/F (0, 100) to gate 1 (100, 0).
  RM.trackMapShape()
  local x, y = trackmap.snap(53.5, 53.5)
  check(math.abs(x - 50) < 0.1 and math.abs(y - 50) < 0.1, 'a car 5 m off a line is drawn on it (got '
    .. x .. ', ' .. y .. ')')
  x, y = trackmap.snap(-37, 100)
  check(math.abs(x + 40) < 2, 'one in the pit lane is drawn on the pit lane, not the lap (got x ' .. x .. ')')
  x, y = trackmap.snap(100, 100)
  check(x == 100 and y == 100, 'one in the middle of nowhere is drawn where it is')
end

-- ---------------------------------------------------------------------------
-- The same track again, with a new map: lap tracking is kept
-- ---------------------------------------------------------------------------
do
  local first = square('Kept')
  handlers['RM_ApplyLayout'](first)
  hooks = {}
  local again = square('Kept', { outline = { 0, 0, 200, 0, 200, 200, 0, 200 } })
  handlers['RM_ApplyLayout'](again)
  local loaded = false
  for _, m in ipairs(events('RaceManagerEditorMsg')) do
    if m.msg:find('Loaded layout', 1, true) then loaded = true end
  end
  check(not loaded, 'a layout re-sent with only a new map is not applied again')
  s = RM.trackMapShape()
  check(s and s.recorded == true and #s.points > 8, 'but its map is taken')
  -- A map broadcast on RM_Update for the loaded track, and one for another.
  serverState({ phase = 'waiting', drivers = {}, trackOutline = { name = 'Other', points = { 1, 1, 2, 2, 3, 3 } } })
  check(RM.trackMapShape().points == s.points, 'a map for another layout is ignored')
  serverState({ phase = 'waiting', drivers = {}, trackOutline = { name = 'Kept', points = { 1, 1, 2, 2, 3, 3 } } })
  local inside = true
  for _, v in ipairs(RM.trackMapShape().points) do
    if v < 0.9 or v > 3.1 then inside = false end
  end
  check(RM.trackMapShape().points ~= s.points and inside, 'a map for this one replaces it')
  -- A different track is applied in full.
  hooks = {}
  local moved = square('Kept')
  moved.checkpoints[1] = gate(110, 0, 1, 0)
  handlers['RM_ApplyLayout'](moved)
  check(lastMsg():find('Loaded layout', 1, true) ~= nil, 'a gate moved: the layout is applied again')
  check(RM.trackMapShape().recorded == false, 'and a layout without a map has none')
end

-- ---------------------------------------------------------------------------
-- The extras as drawn: only where they leave the lap, each end on it
-- ---------------------------------------------------------------------------
do
  -- The lap recorded round the square. The pit lane was recorded from gate 3
  -- on a line 4 m inside the lap, out to x = -40 and back to gate 1 the same
  -- way: drawn whole, those runs were second lines beside the lap.
  local raw = { 100, 196, 10, 196, -40, 170, -40, 40, 10, 4, 100, 4 }
  handlers['RM_ApplyLayout'](square('Joined', {
    outline = { 0, 0, 200, 0, 200, 200, 0, 200 },
    pitEntry = { gate(-40, 170, 0, -1) },
    pitExit = { gate(-40, 40, 0, -1) },
    paths = { { kind = 'pit', points = raw } },
    joker = { gate(140, 240, -1, 0), gate(60, 240, -1, 0) },
  }))
  local function pathOf(kind)
    for _, p in ipairs(RM.trackMapShape().paths) do if p.kind == kind then return p end end
  end
  local function same(a, b, tol)
    if #a ~= #b then return false end
    for i = 1, #a do if math.abs(a[i] - b[i]) > (tol or 0.05) then return false end end
    return true
  end
  -- The test lap is a square: its right-angle corners are rounded ~3.5 m in
  -- and are shorter round than the two sides, so an end on or past one moves.
  local pit = pathOf('pit')
  check(pit and rounded(pit.points, { 10, 200, -40, 170, -40, 40, 10, 0 }, 4, 0.5),
    'a recorded pit lane is drawn from where it leaves the lap to where it rejoins it, ends on the lap (got '
    .. table.concat(pit and pit.points or {}, ',') .. ')')
  check(#RM.trackMapHeldPaths('Joined')[1].points == #raw, 'the route itself is kept whole')
  local x, y = trackmap.snap(60, 197)
  check(math.abs(x - 60) < 0.01 and math.abs(y - 200) < 0.01,
    'a car on the lap beside the old lead-in is drawn on the lap')
  -- A sketch merges in: as far along the lap as its gate is off it.
  local jk = pathOf('joker')
  check(jk and jk.recorded == false and same(jk.points, { 180, 200, 140, 240, 60, 240, 20, 200 }),
    'a sketched joker starts and ends on the lap (got ' .. table.concat(jk and jk.points or {}, ',') .. ')')
  handlers['RM_ApplyLayout'](square('Joined', {
    outline = { 0, 0, 200, 0, 200, 200, 0, 200 },
    pitEntry = { gate(-40, 170, 0, -1) },
    pitExit = { gate(-40, 40, 0, -1) },
  }))
  pit = pathOf('pit')
  check(pit and same(pit.points, { 10, 200, -40, 170, -40, 40, 0, 0 }, 5),
    'so does a sketched pit lane (got ' .. table.concat(pit and pit.points or {}, ',') .. ')')
  -- A pit lane on the apron, never 8 m off the lap, is still drawn between its gates.
  handlers['RM_ApplyLayout'](square('Joined', {
    outline = { 0, 0, 200, 0, 200, 200, 0, 200 },
    pitEntry = { gate(-6, 170, 0, -1) },
    pitExit = { gate(-6, 40, 0, -1) },
    paths = { { kind = 'pit', points = { 100, 197, 3, 197, -6, 170, -6, 40, 3, 3, 100, 3 } } },
  }))
  pit = pathOf('pit')
  check(pit and rounded(pit.points, { 3, 200, -6, 170, -6, 40, 3, 0 }, 4, 3),
    'a pit lane beside the lap is kept from its entry to its exit (got '
    .. table.concat(pit and pit.points or {}, ',') .. ')')
end

-- ---------------------------------------------------------------------------
-- The S/F tick: the gate itself, where the drawn lap crosses it
-- ---------------------------------------------------------------------------
do
  local l = square('Offset', { outline = { 0, 0, 200, 0, 200, 200, 0, 200 } })
  l.checkpoints[4] = gate(6, 100, 0.3, -0.954)
  handlers['RM_ApplyLayout'](l)
  local ln = RM.trackMapShape().line
  -- The gate's plane meets the lap (x = 0) at y = 100 - 6 * 0.3 / 0.954.
  check(ln.x == 0 and ln.y == 98.1, 'the S/F tick is where the drawn lap crosses the gate, not 6 m off it (got '
    .. ln.x .. ', ' .. ln.y .. ')')
  check(ln.hx == 0.3 and ln.hy == -0.954, 'at the gate\'s own angle (got ' .. ln.hx .. ', ' .. ln.hy .. ')')
  -- A lap whose ends were recorded 4 m apart across the road, the way a lap
  -- starts and ends just past the line: the old join ran sideways, and the
  -- tick took its angle.
  l = square('Jog', { outline = { 0, 99, 0, 0, 200, 0, 200, 200, 0, 200, 4, 99.2 } })
  handlers['RM_ApplyLayout'](l)
  local js = RM.trackMapShape()
  ln = js.line
  check(ln.hx == 0 and ln.hy == -1, 'a lap whose ends miss each other: the tick is still the gate (got '
    .. ln.hx .. ', ' .. ln.hy .. ')')
  local mx, my = trackmap.snap(2, 99.1)
  check(math.sqrt((mx - 2) ^ 2 + (my - 99.1) ^ 2) < 0.3,
    'and the ends meet halfway (the line passes ' .. mx .. ', ' .. my .. ')')
  local worst = 0
  for i = 1, #js.points - 1, 2 do
    if js.points[i + 1] > 60 and js.points[i + 1] < 140 then worst = math.max(worst, math.abs(js.points[i] - 2)) end
  end
  check(worst <= 2.05, 'eased in, no step across the road (worst ' .. worst .. ' m off the middle)')
  local kept = trackmap.closeLap({ 0, 99, 0, 0, 200, 0, 200, 200, 0, 200, 4, 99.2 })
  check(kept[1] == kept[#kept - 1] and kept[2] == kept[#kept], 'a closed lap ends on its first point')
  local far = { 0, 0, 200, 0, 200, 200, 0, 200 }
  check(trackmap.closeLap(far) == far, 'ends a side of the square apart are no lap\'s ends: left alone')
  l = square('Sketched')
  l.checkpoints[4] = gate(6, 100, 0.3, -0.954)
  handlers['RM_ApplyLayout'](l)
  ln = RM.trackMapShape().line
  check(ln.x == 6 and ln.hx == 0.3, 'no lap recorded: the tick is the gate, as placed')
  handlers['RM_ApplyLayout'](square('Offset', { outline = { 0, 0, 200, 0, 200, 200, 0, 200 } }))
end

-- ---------------------------------------------------------------------------
-- Rounding: corners only, straights stay straight
-- ---------------------------------------------------------------------------
do
  local sq = trackmap.smooth({ 0, 0, 200, 0, 200, 200, 0, 200 }, true)
  local bow = 0
  for i = 1, #sq - 1, 2 do
    local x, y = sq[i], sq[i + 1]
    if x > 20 and x < 180 then bow = math.max(bow, math.abs(y), math.abs(y - 200)) end
  end
  check(bow == 0, 'a long straight between two corners stays straight (bowed ' .. bow .. ' m)')
  local out, corner = -math.huge, math.huge
  for i = 1, #sq - 1, 2 do
    out = math.max(out, -sq[i], sq[i] - 200, -sq[i + 1], sq[i + 1] - 200)
    corner = math.min(corner, math.sqrt(sq[i] ^ 2 + sq[i + 1] ^ 2))
  end
  check(out <= 0, 'a right angle is cut inside the corner, never outside (out ' .. out .. ' m)')
  check(corner <= 4, 'and passes within a few meters of it (' .. corner .. ' m)')
  -- A bend thinned to 20 m chords, 23 degrees apart: drawn in pieces of a few degrees.
  local arc = {}
  for k = 0, 8 do
    local a = k * 0.4
    arc[#arc + 1] = 50 * math.cos(a)
    arc[#arc + 1] = 50 * math.sin(a)
  end
  local sm = trackmap.smooth(arc, false)
  local turn = 0
  for i = 3, #sm - 3, 2 do
    local ax, ay = sm[i] - sm[i - 2], sm[i + 1] - sm[i - 1]
    local bx, by = sm[i + 2] - sm[i], sm[i + 3] - sm[i + 1]
    local la, lb = math.sqrt(ax * ax + ay * ay), math.sqrt(bx * bx + by * by)
    if la > 0.2 and lb > 0.2 then
      local c = (ax * bx + ay * by) / (la * lb)
      turn = math.max(turn, math.deg(math.acos(math.max(-1, math.min(1, c)))))
    end
  end
  check(turn < 8, 'a thinned bend is drawn round: no angle over 8 degrees (worst ' .. string.format('%.1f', turn) .. ')')
  check(#trackmap.smooth({ 0, 0, 100, 0 }, false) == 4, 'a single straight is left alone')
end

-- ---------------------------------------------------------------------------
-- A joker switched off is not drawn
-- ---------------------------------------------------------------------------
do
  handlers['RM_ApplyLayout'](square('Joker', {
    joker = { gate(140, 260, -1, 0), gate(60, 260, -1, 0) },
    paths = { { kind = 'joker', points = { 200, 200, 150, 260, 50, 260, 0, 200 } } },
  }))
  local function jokers()
    local k = 0
    for _, p in ipairs(RM.trackMapShape().paths) do if p.kind == 'joker' then k = k + 1 end end
    return k
  end
  check(jokers() == 1, 'the joker on: drawn')
  local rev = RM.trackMapShape().rev
  serverState({ phase = 'waiting', drivers = {}, youAreAdmin = true, jokerEnabled = false })
  check(jokers() == 0 and RM.trackMapShape().rev ~= rev, 'switched off: gone from the map, sent again')
  handlers['RM_ApplyLayout'](square('Joker', { joker = { gate(140, 260, -1, 0), gate(60, 260, -1, 0) } }))
  check(jokers() == 0, 'not sketched from its gates either')
  serverState({ phase = 'waiting', drivers = {}, youAreAdmin = true })
  check(jokers() == 1, 'switched on again: back')
  handlers['RM_ApplyLayout'](square('Offset', { outline = { 0, 0, 200, 0, 200, 200, 0, 200 } }))
end

-- ---------------------------------------------------------------------------
-- The cars: only while somebody wants them
-- ---------------------------------------------------------------------------
local other = car(8, 50, 0)
mpVehicles = { { gameVehicleID = 8, ownerID = 2 }, { gameVehicleID = 7, ownerID = 1 } }
serverState({ phase = 'racing', drivers = {
  { id = 1, name = 'Me', position = 2, number = '7', team = 1 },
  { id = 2, name = 'Rival', position = 1, number = '12', team = 2 },
}, teams = { { id = 1, short = 'PHX', color = '#ff7a1a' }, { id = 2, short = 'BLU', color = '#3b82f6' } } })

hooks = {}
frames(200, 0.05)
check(#events('RaceManagerTrackMap') == 0, 'nobody watching: nothing is pushed in ten seconds')

RM.trackMapOpen(true)
frames(40, 0.05)   -- two seconds
local pushes = events('RaceManagerTrackMap')
check(#pushes >= 9 and #pushes <= 11, 'five pushes a second while the app is open (got ' .. #pushes .. ' in two seconds)')
check(pushes[1] and pushes[1].shape ~= nil, 'the first carries the shape')
check(pushes[2] and pushes[2].shape == nil, 'the rest do not')
local cars = pushes[#pushes] and pushes[#pushes].cars or {}
local mine, theirs
for _, c in ipairs(cars) do
  if c.v == 7 then mine = c elseif c.v == 8 then theirs = c end
end
check(mine and mine.me == true and mine.id == 1 and mine.p == 2, 'our car: ours, player 1, P2')
check(theirs and theirs.id == 2 and theirs.p == 1 and theirs.c == '#3b82f6' and theirs.n == 12,
  'theirs: player 2, P1, its team color and number')
check(theirs and theirs.x == 50 and theirs.y == 0, 'at its world position')

-- A slow PC switches far cars off. On PhoenixMP they still have a place.
local function spot(id)
  frames(10, 0.05)
  local list = events('RaceManagerTrackMap')
  for _, c in ipairs(list[#list].cars) do if c.v == id then return c end end
end
other.getActive = function () return false end
check(spot(8) == nil, 'a car that is switched off has no place')
phoenixMP = { place = function (id) return id == 8 and vec3(75, 25, 1) or nil end }
local far = spot(8)
check(far and far.x == 75 and far.y == 25, 'unless PhoenixMP knows it')
phoenixMP, other.getActive = nil, function () return true end
-- A driver's own color (Teams tab) wins over their team's.
serverState({ phase = 'racing', drivers = {
  { id = 1, name = 'Me', position = 2, number = '7', team = 1 },
  { id = 2, name = 'Rival', position = 1, number = '12', team = 2, color = '#22c55e' },
} })
hooks = {}
frames(5, 0.05)
pushes = events('RaceManagerTrackMap')
theirs = nil
for _, c in ipairs(pushes[#pushes] and pushes[#pushes].cars or {}) do
  if c.v == 8 then theirs = c end
end
check(theirs and theirs.c == '#22c55e', 'a driver\'s own color wins over the team\'s')

-- The lease runs out without pings.
hooks = {}
frames(140, 0.05)   -- seven seconds
local n = #events('RaceManagerTrackMap')
check(n >= 9 and n <= 16, 'pushes stop a few seconds after the last ping (got ' .. n .. ')')
hooks = {}
frames(40, 0.05)
check(#events('RaceManagerTrackMap') == 0, 'and stay stopped')

-- A new copy of the app is sent the shape again.
RM.trackMapOpen(false)
frames(5, 0.05)
pushes = events('RaceManagerTrackMap')
check(pushes[1] and pushes[1].shape ~= nil, 'a lease renewed after it ran out sends the shape again')
hooks = {}
RM.trackMapOpen(true)
frames(5, 0.05)
pushes = events('RaceManagerTrackMap')
check(pushes[1] and pushes[1].shape ~= nil, 'a fresh app is sent the shape at once')

-- No track: one empty shape, then silence.
handlers['RM_ClearTrack']({ reason = 'test' })
hooks = {}
RM.trackMapOpen(false)
frames(20, 0.05)
pushes = events('RaceManagerTrackMap')
check(#pushes == 1 and pushes[1].shape and #pushes[1].shape.points == 0, 'no track: one empty shape, then nothing')

print(string.format('trackmap_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
