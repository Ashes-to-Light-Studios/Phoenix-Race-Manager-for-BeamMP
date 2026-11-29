-- Headless test for THE TRACK MAP in lua/ge/extensions/raceManager/trackmap.lua.
--
-- What is pinned here: the shape is the gates until a map is recorded; Record
-- Map takes one clean lap from the start gate round to it and sends it thinned;
-- a reset, a jump or a missed gate never gets a broken lap saved; a re-sent
-- layout that differs only by its map keeps lap tracking; and the cars are
-- scanned and pushed only while the app renews its lease or the feed asks.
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
  function v:getVelocity() return { x = 0, y = 0, z = 0 } end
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
local function serverState(t) t.rmProtocol = 2; handlers['RM_Update'](t) end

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

-- ---------------------------------------------------------------------------
-- Record Map
-- ---------------------------------------------------------------------------
RM.trackMapRecord()
check(trackmap.trackMapRecState().state == 'armed', 'Record Map arms the recorder')
me.x, me.y = 0, 150
frames(2)
lap()
local got = saves()
check(#got == 1, 'one clean lap sends one map (got ' .. #got .. ')')
local outline = got[1] and got[1].outline
check(got[1] and got[1].name == 'Square', 'for the loaded layout')
check(outline and #outline >= 8 and #outline <= 14, 'the square thins to its corners (got '
  .. tostring(outline and #outline / 2) .. ' points)')
check(trackmap.trackMapRecState().state == 'off', 'and the recorder is off again')
s = RM.trackMapShape()
check(s and s.recorded == true and s.points == outline, 'the map is the shape at once')
check(RM.trackMapHeld('square') == outline, 'a save under its name sends it')
check(RM.trackMapHeld('Square II') == nil, 'a Save As under another name does not')

-- A reset throws the lap away and waits for the start gate again.
sent = {}
RM.trackMapRecord()
me.x, me.y = 0, 150
frames(2)
driveTo(0, 50)
check(trackmap.trackMapRecState().state == 'driving', 'through the S/F: recording')
RM.trackMapReset(7)
check(trackmap.trackMapRecState().state == 'armed', 'a reset of our car re-arms the recorder')
driveTo(0, 0); driveTo(200, 0); driveTo(200, 200); driveTo(0, 200); driveTo(0, 90)
check(#saves() == 0, 'the lap after a reset is not saved: it began after the line')
check(trackmap.trackMapRecState().state == 'driving', 'the next pass of the line starts it')
lap()
check(#saves() == 1, 'and the next whole lap is saved')

-- A jump (a teleport) throws it away too.
sent = {}
RM.trackMapRecord()
me.x, me.y = 0, 150
frames(2)
driveTo(0, 50)
me.x, me.y = 200, 150
frames(1)
check(trackmap.trackMapRecState().state == 'armed', 'a jump of more than a few dozen meters re-arms')
check(#saves() == 0, 'and saves nothing')

-- A missed gate: the S/F again with gates to go starts over.
RM.trackMapRecord()   -- cancel
check(trackmap.trackMapRecState().state == 'off', 'pressed again, Record Map cancels')
RM.trackMapRecord()
me.x, me.y = 0, 150
frames(2)
driveTo(0, 50)
driveTo(0, 0); driveTo(150, 0); driveTo(150, 200); driveTo(0, 200); driveTo(0, 90)
check(#saves() == 0, 'a lap that cut gate 2 is not saved')
check(lastMsg():find('missed', 1, true) ~= nil, 'and the driver is told a gate was missed')
check(trackmap.trackMapRecState().state == 'driving' and trackmap.trackMapRecState().gate == 1,
  'recording starts over from the line')
lap()
check(#saves() == 1, 'the clean lap after it is saved')

-- Not an admin: refused.
serverState({ phase = 'waiting', drivers = {}, youAreAdmin = false })
RM.trackMapRecord()
check(trackmap.trackMapRecState().state == 'off', 'a driver cannot record a map')
serverState({ phase = 'waiting', drivers = {}, youAreAdmin = true })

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
  check(s and s.recorded == true and #s.points == 8, 'but its map is taken')
  -- A map broadcast on RM_Update for the loaded track, and one for another.
  serverState({ phase = 'waiting', drivers = {}, trackOutline = { name = 'Other', points = { 1, 1, 2, 2, 3, 3 } } })
  check(#RM.trackMapShape().points == 8, 'a map for another layout is ignored')
  serverState({ phase = 'waiting', drivers = {}, trackOutline = { name = 'Kept', points = { 1, 1, 2, 2, 3, 3 } } })
  check(#RM.trackMapShape().points == 6, 'a map for this one replaces it')
  -- A different track is applied in full.
  hooks = {}
  local moved = square('Kept')
  moved.checkpoints[1] = gate(110, 0, 1, 0)
  handlers['RM_ApplyLayout'](moved)
  check(lastMsg():find('Loaded layout', 1, true) ~= nil, 'a gate moved: the layout is applied again')
  check(RM.trackMapShape().recorded == false, 'and a layout without a map has none')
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
