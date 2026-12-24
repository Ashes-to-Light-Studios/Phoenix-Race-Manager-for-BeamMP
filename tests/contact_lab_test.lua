-- Headless test for CONTACTS in the game (raceManager/contacts.lua) and THE
-- CONTACT LAB (raceManager/contactlab.lua), through the real extension and the
-- real server plugin.
--
-- The cars are boxes in a small 2D world: grip, a drivetrain that chases the
-- AI's target speed, and hits that trade momentum and do damage. It is not
-- BeamNG's physics, so a pass here says the code is right about the numbers it
-- is given, not that the game gives them. Traces saved by the lab in the game
-- are the other half: any in tests/traces/contacts/ are played back at the end
-- through the same code.
--
-- Run from the repo root: lua5.3 tests/contact_lab_test.lua

local checks, fails = 0, 0
local realPrint = print
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; realPrint('FAIL: ' .. msg) end
end
print = function () end
math.atan2 = math.atan2 or function (y, x) return math.atan(y, x) end

-- ---------------------------------------------------------------------------
-- JSON, as far as these messages go
-- ---------------------------------------------------------------------------
local function encode(v)
  if type(v) == 'table' then
    local out = {}
    if #v > 0 then
      for i, x in ipairs(v) do out[i] = encode(x) end
      return '[' .. table.concat(out, ',') .. ']'
    end
    for k, x in pairs(v) do out[#out + 1] = string.format('"%s":%s', k, encode(x)) end
    return '{' .. table.concat(out, ',') .. '}'
  end
  return type(v) == 'string' and string.format('%q', v) or tostring(v)
end
local function decode(s)
  if type(s) ~= 'string' then return s end
  local body = s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}')
  return load('return ' .. body)()
end

-- ---------------------------------------------------------------------------
-- The world
-- ---------------------------------------------------------------------------
local RM, handlers, files = nil, {}, {}
local cars, byId, order = {}, {}, {}
local now = 0
local wall = nil         -- a wall this far north of the origin
local collisions = true  -- does this game list them?
local reported = {}      -- every RM_Contact that left the client
local gameQueue = {}     -- what the vehicle VMs asked the game to run

vec3 = function (x, y, z) return { x = x, y = y, z = z } end
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
map = { objects = {} }

-- One vehicle VM: the commands the mod queues are really run in here.
local function vm(car)
  local ai = { mode = 'disabled' }
  function ai.setMode(m) ai.mode = m; if m == 'disabled' then car.pedal = {}; car.gears = car.wasGears or car.gears end end
  function ai.setSlotTrafficTarget(x, y, _, speed)
    if ai.mode ~= 'slotTraffic' then car.wasGears = car.gears; car.gears = 'arcade' end
    ai.mode, ai.x, ai.y, ai.speed, ai.at = 'slotTraffic', x, y, speed, now
  end
  car.ai, car.pedal, car.gears = ai, {}, 'realistic'
  local env = { pcall = pcall, pairs = pairs, string = string, tostring = tostring, tonumber = tonumber, ai = ai }
  env.input = { event = function (name, v) car.pedal[name] = v end }
  env.controller = { mainController = { setGearboxMode = function (m) car.gears = m end } }
  env.electrics = { values = setmetatable({}, { __index = function () return car.gears end }) }
  env.wheels = { wheels = car.wheels }
  env.obj = { getID = function () return car.id end,
    queueGameEngineLua = function (_, code) gameQueue[#gameQueue + 1] = code end }
  return env
end

local function spawn(id, sid, x, y, hx, hy, o)
  o = o or {}
  local v = { id = id, sid = sid, x = x, y = y, hx = hx or 0, hy = hy or 1, vx = 0, vy = 0,
    hl = o.hl or 2.3, hw = o.hw or 0.95, model = o.model or 'etk800', damage = 0, touching = {}, off = 0.6,
    seat = 0.1, seatRight = -0.4 }
  v.wheels = { [0] = {}, [1] = {}, [2] = {}, [3] = {} }
  v.env = vm(v)
  function v:getID() return self.id end
  -- The engine's position is the ref node, not the middle of the car.
  function v:getPosition() return vec3(self.x + self.hx * self.off, self.y + self.hy * self.off, 0.4) end
  -- A node, from the ref node: the driver's camera, `seat` ahead of the middle.
  function v:getNodePosition()
    local f, r = self.seat - self.off, self.seatRight
    return vec3(self.hx * f + self.hy * r, self.hy * f - self.hx * r, 0.6)
  end
  function v:getRotation() return quat(0, 0, 0, 1) end
  function v:getSpawnWorldOOBBCenterXYZ() return self.x, self.y, 0.7 end
  function v:getDirectionVector() return vec3(self.hx, self.hy, 0) end
  function v:getDirectionVectorUp() return vec3(0, 0, 1) end
  function v:getVelocity()
    if self.echo then return vec3(self.echo.vx, self.echo.vy, 0) end
    return vec3(self.vx, self.vy, 0)
  end
  function v:getJBeamFilename() return self.model end
  function v:getInitialLength() return self.hl * 2 end
  function v:getInitialWidth() return self.hw * 2 end
  function v:getInitialHeight() return 1.4 end
  function v:getRefNodeId() return 0 end
  function v:isHidden() return false end
  function v:getActive() return true end
  function v:setMeshAlpha() end
  function v:queueLuaCommand(code)
    local f, err = load(code, 'vm', 't', self.env)
    if not f then check(false, 'a vehicle command does not compile: ' .. tostring(err) .. '\n' .. code) return end
    f()
  end
  function v:applyClusterVelocityScaleAdd(_, scale, dx, dy)
    self.vx, self.vy = self.vx * scale + dx, self.vy * scale + dy
  end
  function v:reset()
    self.vx, self.vy, self.damage = 0, 0, 0
    for _, w in pairs(self.wheels) do w.isTireDeflated = nil end
    if RM then RM.onVehicleResetted(self.id) end
  end
  function v:setPositionRotation(px, py, _, _, _, qz, qw)
    local yaw = 2 * math.atan2(qz, qw) - math.pi
    self.hx, self.hy = math.sin(yaw), math.cos(yaw)
    local wasX, wasY = self.x, self.y
    self.x, self.y = px - self.hx * self.off, py - self.hy * self.off
    -- As in the game: for a frame or two after a teleport the collision list is
    -- still the old one, and the speed is the jump's.
    self.echo = { left = 2, list = self.touching, vx = (self.x - wasX) * 110, vy = (self.y - wasY) * 110 }
    self:reset()
  end
  function v:flat(n) self.wheels[n].isTireDeflated = true; self.damage = self.damage + 1000 end
  cars[#cars + 1], byId[id] = v, v
  return v
end
local function clearWorld()
  for i = #cars, 1, -1 do local c = cars[i]; cars[i], byId[c.id] = nil, nil; RM.onVehicleDestroyed(c.id) end
  map.objects = {}
end

local contactsLua
local function step(v, h)
  local rx, ry = v.hy, -v.hx
  local f, r = v.vx * v.hx + v.vy * v.hy, v.vx * rx + v.vy * ry
  local ai = v.ai
  if ai.mode == 'slotTraffic' then
    local want = now - ai.at <= 0.5 and ai.speed or 0
    f = f < want and math.min(f + 6 * h, want) or math.max(f - 8 * h, want)
    -- Steers by the sideways angle alone, as the game's does.
    local dx, dy = ai.x - v.x, ai.y - v.y
    local d = math.sqrt(dx * dx + dy * dy)
    local steer = d > 0.1 and math.asin(math.max(-1, math.min(1, (dx * rx + dy * ry) / d))) or 0
    local turn = math.max(-0.55, math.min(0.55, steer)) * f / 2.7 * h
    v.hx, v.hy = v.hx * math.cos(turn) + rx * math.sin(turn), v.hy * math.cos(turn) + ry * math.sin(turn)
  elseif (v.pedal.brake or 0) > 0 and v.gears == 'arcade' then
    f = math.max(f - 4 * h, -4)
  else
    local grab = (v.pedal.parkingbrake or 0) > 0 and 8 or 1
    f = f > 0 and math.max(f - grab * h, 0) or math.min(f + grab * h, 0)
  end
  r = r > 0 and math.max(r - 9 * h, 0) or math.min(r + 9 * h, 0)
  rx, ry = v.hy, -v.hx
  v.vx, v.vy = v.hx * f + rx * r, v.hy * f + ry * r
  v.x, v.y = v.x + v.vx * h, v.y + v.vy * h
end

local function collide(a, b)
  -- The bodies are a little smaller than the boxes the engine gives.
  local gap, nx, ny = contactsLua.apart(a, { hl = a.hl - 0.04, hw = a.hw - 0.04 }, b, { hl = b.hl - 0.04, hw = b.hw - 0.04 })
  -- Not 0: cars at rest are pushed to exactly touching, and which side of it
  -- that rounds to differs between platforms.
  if gap > 1e-6 then return end
  a.touching[b.id], b.touching[a.id] = 1, 1
  local closing = (a.vx - b.vx) * nx + (a.vy - b.vy) * ny
  if closing > 0 then
    local j = closing * 0.55
    a.vx, a.vy, b.vx, b.vy = a.vx - nx * j, a.vy - ny * j, b.vx + nx * j, b.vy + ny * j
    local hurt = closing > 0.5 and 120 * closing * closing or 0
    a.damage, b.damage = a.damage + hurt, b.damage + hurt
  end
  a.x, a.y, b.x, b.y = a.x + nx * gap / 2, a.y + ny * gap / 2, b.x - nx * gap / 2, b.y - ny * gap / 2
end

-- ---------------------------------------------------------------------------
-- The server, and the wire between
-- ---------------------------------------------------------------------------
local timers, playerCars = {}, { [0] = {}, [1] = {} }
local names = { [0] = 'Guest_A', [1] = 'Guest_B' }
MP = {
  CreateTimer = function () return { GetCurrent = function () return now end } end,
  GetPlayerName = function (pid) return names[pid] end,
  GetPlayers = function () return { [0] = names[0], [1] = names[1] } end,
  GetPlayerVehicles = function (pid) return playerCars[pid] end,
  SendChatMessage = function () end, RegisterEvent = function () end,
  CreateEventTimer = function (n, ms) timers[n] = { every = ms / 1000, at = now } end,
  CancelEventTimer = function (n) timers[n] = nil end,
  -- The client here is player 0.
  TriggerClientEvent = function (target, event, payload)
    if (target == 0 or target == -1) and handlers[event] then handlers[event](payload) end
  end,
  Settings = { Map = 0 }, Get = function () return '/levels/gridmap_v2/info.json' end,
}
Util = { JsonEncode = function (t) return t end, JsonDecode = decode }
dofile('server/RaceManager/main.lua')
local server = require('contacts')
onInit()

local extra = {}         -- frames of the panel's pushes
be = { getPlayerVehicle = function () return cars[1] end }
getPlayerVehicle = function () return cars[1] end
getAllVehicles = function () return cars end
getObjectByID = function (id) return byId[id] end
castRayStatic = function (p, d, max)
  if d.z < -0.5 then return p.z >= 0 and math.min(p.z, max) or max end
  if wall and d.y > 0.5 and p.y < wall then return math.min((wall - p.y) / d.y, max) end
  return max
end
beamng_version = '0.41.0.0'
-- node, right-hand drive, which door the driver climbs in by.
core_camera = { getDriverData = function (v)
  if not v.seat then return nil end
  return 7, v.seatRight > 0, v.seatRight > 0
end, setByName = function () end }
log = function () end
FS = { directoryCreate = function () end }
writeFile = function (path, text) files[#files + 1] = { path = path, text = text }; return true end
guihooks = { trigger = function (e, p) if e == 'RaceManagerContactLab' then extra = p end end }
MPVehicleGE = {
  isOwn = function (id) return byId[id] ~= nil and byId[id].sid:sub(1, 2) == '0-' end,
  getVehicles = function () return {} end,
  getVehicleByGameID = function (id) return byId[id] and { serverVehicleString = byId[id].sid } or nil end,
}
MPGameNetwork, MPConfig = {}, { getPlayerServerID = function () return 0 end }
TriggerServerEvent = function (event, payload)
  if event == 'RM_Contact' then reported[#reported + 1] = decode(payload) end
  local fn = ({ RM_Contact = 'RM_onContact', RM_ContactLog = 'RM_onContactLog', RM_ContactLab = 'RM_onContactLab' })[event]
  if fn then _G[fn](0, payload) end
end
AddEventHandler = function (e, fn) handlers[e] = fn end
jsonEncode, jsonDecode = encode, decode
core_input_actionFilter = { setGroup = function () end, addAction = function () end }
core_vehicle_partmgmt = { getConfig = function () return { parts = {}, vars = {}, configName = 'Stock' } end }

package.path = 'lua/ge/extensions/?.lua;' .. package.path
RM = dofile('lua/ge/extensions/raceManager.lua')
raceManager = RM
RM.onExtensionLoaded()
contactsLua = require('raceManager/contacts')
local lab = require('raceManager/contactlab')
RM_onPlayerJoin(0); RM_onPlayerJoin(1)
RM_onLogin(0, '{"password":"phoenix"}')

local FPS = 60
local function frame()
  local dt = 1 / FPS
  now = now + dt
  for _, v in ipairs(cars) do v.touching = {} end
  for _ = 1, 4 do
    for _, v in ipairs(cars) do step(v, dt / 4) end
    for i = 1, #cars do for j = i + 1, #cars do collide(cars[i], cars[j]) end end
  end
  map.objects = {}
  for _, v in ipairs(cars) do
    local e = v.echo
    if e then e.left = e.left - 1; if e.left < 0 then v.echo, e = nil, nil end end
    map.objects[v.id] = { id = v.id, damage = math.floor(v.damage), pos = v:getPosition(), vel = v:getVelocity(),
      objectCollisions = collisions and (e and e.list or v.touching) or (collisions == false and {} or nil) }
  end
  local queued = gameQueue
  gameQueue = {}
  for _, code in ipairs(queued) do assert(load(code))() end
  RM.onUpdate(dt)
  for name, t in pairs(timers) do
    if name == 'RM_ContactTick' and now - t.at >= t.every then t.at = now; RM_ContactTick() end
  end
end
local function seconds(n) for _ = 1, math.floor(n * FPS + 0.5) do frame() end end
local function countOf(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

local function world(n)
  clearWorld()
  playerCars[0], playerCars[1] = {}, {}
  spawn(11, '0-0', 0, 0, 0, 1)
  spawn(12, '0-1', 30, 0, 0, 1, { hl = 2.0, hw = 0.85, model = 'covet' })
  if n > 2 then spawn(13, '0-2', 40, 5, 1, 0, { hl = 2.7, hw = 1.0, model = 'pickup' }) end
  for _, v in ipairs(cars) do playerCars[0][tonumber(v.sid:sub(3))] = '{"jbm":"' .. v.model .. '"}' end
end

-- ---------------------------------------------------------------------------
-- Off: nothing is read, nothing is sent
-- ---------------------------------------------------------------------------
world(2)
seconds(1)
contactsLua.update(0.1)
check(countOf(contactsLua.cars()) == 0 and #reported == 0, 'off, no car is looked at')
RM.contactLab('ram')
seconds(0.5)
check(cars[2].ai.mode == 'disabled', 'and no button drives a car')

-- ---------------------------------------------------------------------------
-- The lab, and its scenarios
-- ---------------------------------------------------------------------------
RM.contactLab('open')
seconds(1)
check(server.on == 'lab' and extra.on and #extra.cars == 2, 'the lab opens, and lists the cars')
check(extra.cars[1].sid == '0-0' and extra.cars[2].name == 'covet', 'the one being driven is car 1')

-- What the client can drive is what the server can judge.
for _, s in ipairs(server.SCENARIOS) do check(lab.SCENARIOS[s.id] ~= nil, 'the game can run "' .. s.id .. '"') end
check(countOf(lab.SCENARIOS) == #server.SCENARIOS, 'and none the server does not know')

local function runScenario(id, fps)
  FPS = fps or 60
  local before = #files
  RM.contactLab('run', id)
  check(extra.run and extra.run.scenario == id, id .. ' starts: ' .. tostring(extra.msg))
  for _ = 1, 25 * FPS do
    frame()
    if not extra.run then break end
  end
  FPS = 60
  check(#files == before + 1, id .. ' saves its trace')
  return server.lab.last, files[#files]
end

RM.contactLab('run', 'pileup')
check(extra.run == nil and extra.msg:find('needs 3 cars', 1, true), 'a pile-up asks for a third car: ' .. extra.msg)

world(3)
seconds(1)
for _, s in ipairs(server.SCENARIOS) do
  local v, trace = runScenario(s.id)
  check(v and v.scenario == s.id and v.pass, s.name .. ' passes: ' .. tostring(v and v.text))
  check(trace.text:find('expect=pass', 1, true) and trace.path:find(s.id .. '_pass', 1, true), 'and its trace says so')
end
-- The driver's door is on the other side of a right-hand-drive car.
cars[2].seatRight = 0.4
do
  local v, trace = runScenario('door')
  check(v.pass, 'the driver\'s door of a right-hand-drive car: ' .. v.text)
  check(trace.text:find('\ncar=2 0%-1 covet %S+ %S+ 0%.100 right\n'), 'and the trace keeps which side that is')
  local got = server.snapshot(0).lab.recent[1]
  -- Either car may be listed first: whichever report came in first.
  check(got.door == '0-1' and (got.a == '0-1' and got.za or got.zb) == 'right', 'and the contact says whose door')
end
cars[2].seat = nil
RM.contactLab('run', 'door')
check(extra.run == nil and extra.msg:find('driver sits', 1, true), 'a car with no driver says so: ' .. extra.msg)
do
  local v = runScenario('tbone')
  check(v.pass, 'and takes a hit in the side like any other: ' .. v.text)
end
cars[2].seat, cars[2].seatRight = 0.1, -0.4
-- The measurements themselves, not only the verdicts.
local function last(i) return RM and server.snapshot(0).lab.recent[i or 1] end
runScenario('rearend')
local c = last()
check(math.abs(c.kph - 9 * 3.6) < 4, 'the rear-end closed at about 9 m/s, from BEFORE the hit (' .. c.kph .. ' km/h)')
check(c.da > 5000 and c.db > 5000 and c.ok and not c.inf, 'with both cars\' damage, confirmed, seen by the engine')
runScenario('rub')
c = last()
check(c.kph < 12 and c.sev == 'light', 'a rub is a light one (' .. c.kph .. ' km/h)')
check(cars[1].ai.mode == 'disabled' and (cars[1].pedal.parkingbrake or 0) == 0 and cars[1].gears == 'realistic',
  'the driver has their car back, in the gears they use')

-- A rub ends with the cars still touching, and the next run moves them apart:
-- the old touch, listed a moment longer, is not a hit (seen in the game).
RM.contactLab('clear')
seconds(1)
check(next(cars[1].touching) ~= nil, 'the rub left them side by side')
do
  local v = runScenario('parked')
  check(v.pass and #server.snapshot(0).lab.recent == 1 and server.stats.rejected == 0, 'one contact, none refused: '
    .. #server.snapshot(0).lab.recent .. ' and ' .. server.stats.rejected)
end

-- A reset on the spot, still leaning on the other car: the same touch. Once
-- they have parted, the next one counts.
runScenario('rub')
do
  RM.contactLab('clear')
  seconds(1)
  cars[2]:reset()
  seconds(3)
  check(next(cars[1].touching) ~= nil and #server.snapshot(0).lab.recent == 0, 'a reset while touching is not a hit: '
    .. #server.snapshot(0).lab.recent)
  cars[2].x = cars[2].x + 2
  seconds(1.5)
  cars[2].vx = -8
  seconds(3)
  local got = server.snapshot(0).lab.recent
  check(#got == 1 and got[1].ok, 'and a hit after they parted is (' .. #got .. ')')
end

-- The same contact as race control's list would have it, with what became of the
-- cars: the lab stops them after every run.
do
  runScenario('rearend')
  seconds(4)
  c = last()
  check(c.cause:find('^closing %d+ km/h faster, front into rear$') and c.inc, 'the lab says the likely cause: ' .. tostring(c.cause))
  local stops = 0
  for _, f in ipairs(c.after) do if f.what == 'stop' then stops = stops + 1 end end
  check(stops >= 1, 'and that a car stopped')
  for _, f in ipairs(c.after) do check(f.what ~= 'reset', 'but not that the lab put it back') end
end

-- A slow PC and a fast one see the same thing.
for _, fps in ipairs({ 25, 40, 144 }) do
  for _, id in ipairs({ 'headon', 'rearend', 'tbone', 'rub' }) do
    local v = runScenario(id, fps)
    check(v.pass, id .. ' passes at ' .. fps .. ' fps: ' .. v.text)
  end
end

-- Cars that miss: everyone brakes, and the run says so.
RM.contactLab('run', 'rearend')
for _ = 1, 600 do frame(); if extra.run and extra.run.step == 'go' then break end end
cars[2].x = cars[2].x + 200
local from = cars[1].y
for _ = 1, 25 * 60 do frame(); if not extra.run then break end end
check(server.lab.last.text:find('never touched', 1, true), 'a miss fails: ' .. server.lab.last.text)
check(cars[1].y - from < 50 and math.abs(cars[1].vy) < 0.5, 'and car 1 stopped within its clear road ('
  .. math.floor(cars[1].y - from) .. ' m)')

-- The stage: flat and open, and where the first run was until told otherwise.
wall = cars[1].y + 25
RM.contactLab('spot')
RM.contactLab('run', 'headon')
check(extra.run == nil and extra.msg:find('in the way', 1, true), 'a wall ahead is not a place to run it: ' .. extra.msg)
wall = nil
RM.contactLab('spot')
seconds(0.5)

-- ---------------------------------------------------------------------------
-- Simulated lag on car 2's reports
-- ---------------------------------------------------------------------------
RM.contactLabLag(150, 60, 0)
local v = runScenario('rearend')
check(v.pass and v.text:find('150/60/0', 1, true), 'a laggy car 2 is still confirmed: ' .. v.text)
RM.contactLabLag(1600, 0, 0)
v = runScenario('rearend')
check(not v.pass and v.text:find('not confirmed', 1, true), 'more than a second late, it is not: ' .. v.text)
RM.contactLab('clear')
RM.contactLabLag(0, 0, 100)
v = runScenario('rearend')
check(not v.pass and v.text:find('not confirmed', 1, true), 'nor with every report lost: ' .. v.text)
check(countOf(server.lab.score) == 0 and #server.snapshot(0).lab.recent == 1, 'and it is listed, worth nothing')
RM.contactLabLag(99999, -5, 'x')
check(lab.lag.delay == 3000 and lab.lag.jitter == 0 and lab.lag.drop == 0, 'the lag is held to its limits')
RM.contactLabLag(0, 0, 0)

-- ---------------------------------------------------------------------------
-- The buttons
-- ---------------------------------------------------------------------------
RM.contactLab('clear')
seconds(4)
world(2)
seconds(1)
RM.contactLab('hold')
check((cars[2].pedal.parkingbrake or 0) == 1 and (cars[1].pedal.parkingbrake or 0) == 0, 'Hold still: the other car, not ours')
RM.contactLab('each')
check(extra.msg:find('needs 2 other cars', 1, true), 'Ram each other needs two others: ' .. extra.msg)
RM.contactLab('speed', 30)
RM.contactLab('ram')
seconds(30)
local score = server.lab.score
check(score['0-1'] and score['0-1'].hits >= 2, 'Ram me: it hits, backs off and comes again ('
  .. tostring(score['0-1'] and score['0-1'].hits) .. ' hits)')
check(not score['0-0'] or score['0-0'].points < score['0-1'].points, 'and the hits are its')
-- The AI steers by the sideways angle, which is nothing for a car dead behind.
RM.contactLab('stop')
seconds(5)
world(2)
cars[2].x, cars[2].y = 0, 30
RM.contactLab('clear')
seconds(1)
RM.contactLab('ram')
seconds(20)
check(server.lab.score['0-1'], 'a car facing away turns round and finds us')
RM.contactLab('stop')
seconds(1)
check(cars[2].ai.mode == 'disabled' and cars[2].gears == 'realistic' and cars[2].pedal.brake == 0
  and cars[2].pedal.parkingbrake == 1 and cars[1].pedal.parkingbrake ~= 1, 'Stop: the AI is out of it, and it stands')
world(3)
RM.contactLab('clear')
seconds(4)
RM.contactLab('each')
seconds(30)
score = server.lab.score
local hits = 0
for _, v2 in pairs(score) do hits = hits + v2.hits end
check(hits >= 2 and not score['0-0'], 'Ram each other: they do (' .. hits .. ' hits), and we are left out')
-- Not at one instant: between hits both are backing off, with the AI out.
local drives = 0
for _ = 1, 20 do
  seconds(0.25)
  if cars[2].ai.mode ~= 'disabled' and cars[3].ai.mode ~= 'disabled' then drives = drives + 1 end
end
check(drives > 0, 'both still at it')
RM.contactLab('stop')

-- A run given up: nothing judged, every car let go.
seconds(1)
local judged = server.lab.last
RM.contactLab('run', 'headon')
seconds(2)
RM.contactLab('stop')
seconds(5)
check(extra.run == nil and server.lab.run == nil and server.lab.last == judged, 'Stop gives up a scenario, with no verdict')
check(cars[1].ai.mode == 'disabled' and cars[2].ai.mode == 'disabled', 'and lets the cars go')

-- A panel that loads again is told the lab is still open.
extra = {}
RM_onRequestState(0)
check(extra.on == true and #extra.cars == 3, 'a panel loading again gets the lab\'s state')
RM.contactLab('close')
check(server.on == nil and contactsLua.mode() == nil and extra.on == false, 'closing it ends it on both sides')
seconds(1)
check(#files > 0 and files[1].path:match('^settings/raceManager/contactLab/'), 'traces go in the lab\'s own folder')

-- ---------------------------------------------------------------------------
-- What one game measures: resets, flats, ghosts, rubs, and no collision list
-- ---------------------------------------------------------------------------
-- The log now, with car 2 another player's: only our side reports.
local function other()
  world(2)
  cars[2].sid = '1-0'
  playerCars[0][1], playerCars[1][0] = nil, '{"jbm":"covet"}'
  cars[2].x, cars[2].y = 0, 20
  reported = {}
end
local function ram(speed, forSeconds)
  cars[1].vx, cars[1].vy = 0, speed
  seconds(forSeconds or 3)
end
other()
RM.contactLogSet(true)
seconds(1)
ram(14, 5)
check(#reported == 1 and reported[1].car == '0-0' and reported[1].other == '1-0', 'one hit is one report, by car')
c = reported[1]
check(c.zone == 'front' and c.ozone == 'rear' and c.own > 8 and math.abs(c.oth) < 0.5, 'front into rear, all ours')
check(c.ago >= 0.5 and c.ago < 1.6 and c.dmg > 0 and not c.inf, 'sent once the damage settled')
check(math.abs(c.dmg - cars[1].damage) < 2, 'with what this hit did')

-- A second hit reports its own damage, not the car's total.
cars[1].x, cars[1].y, cars[2].y, cars[2].vy = 0, 0, 20, 0
seconds(2)
local had = cars[1].damage
ram(10, 5)
check(#reported == 2 and math.abs(reported[2].dmg - (cars[1].damage - had)) < 2, 'the next hit is its own damage')

-- Flat tires add 1000 each to the figure, and are not the hit's.
other(); seconds(1)
cars[1]:flat(0)
seconds(2)
cars[1].vy = 14
for _ = 1, 600 do frame(); if next(cars[1].touching) then break end end
had = cars[1].damage
cars[1]:flat(1); cars[1]:flat(2)
seconds(3)
check(#reported == 1 and reported[1].dmg > 0 and math.abs(reported[1].dmg - (cars[1].damage - 3000)) < 2,
  'three flats are left out, before the hit or from it (' .. tostring(reported[1] and reported[1].dmg) .. ')')

-- A reset zeroes the damage: what the hit had done by then is sent.
other(); seconds(1)
cars[1].vy = 14
for _ = 1, 600 do frame(); if next(cars[1].touching) then break end end
seconds(0.2)
had = cars[1].damage
cars[1].x, cars[1].y = -40, 0
cars[1]:reset()
check(#reported == 1 and math.abs(reported[1].dmg - math.floor(had)) < 2, 'a reset sends the damage it was about to lose')
check(reported[1].ago < 0.4, 'and at once')
seconds(3)
check(#reported == 1, 'and only once')

-- A rub that goes on for ten seconds is one contact.
other()
cars[2].x, cars[2].y = 1.75, 0.5
cars[1].vy, cars[2].vy = 0, 0
reported = {}
for _ = 1, 600 do cars[1].vx, cars[2].vx = 0.3, -0.1; frame() end
check(#reported == 1 and reported[1].zone == 'right' and reported[1].ozone == 'left', 'a ten second rub is one report ('
  .. #reported .. ')')
-- It takes a second apart to be another.
for _ = 1, 30 do cars[1].x = -1; frame() end
cars[1].x, cars[2].x = 0, 1.76
for _ = 1, 60 do cars[1].vx = 0.3; frame() end
check(#reported == 1, 'half a second apart is still that one')
for _ = 1, 90 do cars[1].x = -1; frame() end
cars[1].x, cars[2].x = 0, 1.76
for _ = 1, 90 do cars[1].vx = 0.3; frame() end
check(#reported == 2, 'a second and a half apart is another')

-- What becomes of our car after a touch, for the next position report. `drive`
-- has it do something for a while after the hit.
local function road(ground) for _, w in pairs(cars[1].wheels) do w.contactMaterialID1, w.contactMaterialID2 = 4, ground end end
local function touched(speed, before)
  other(); road(10)
  if before then before() end
  seconds(1.5)
  contactsLua.aftermath()
  if before then before() end
  cars[1].vx, cars[1].vy = 0, speed
  for _ = 1, 600 do frame(); if next(cars[1].touching) then return true end end
  check(false, 'they never touched')
end
-- Turned `rate` radians a second, sliding on the way it was going.
local function slide(rate, forSeconds, v)
  for i = 1, math.floor(forSeconds * FPS) do
    local a = rate * i / FPS
    cars[1].hx, cars[1].hy, cars[1].vx, cars[1].vy = math.sin(a), math.cos(a), 0, v or 9
    cars[1].x = -20
    frame()
  end
  cars[1].hx, cars[1].hy = 0, 1
end
touched(16); slide(0, 2)
check(#reported == 1 and contactsLua.aftermath() == nil, 'a hit and driving on: nothing to say')
touched(16); slide(4, 1)
local aft = contactsLua.aftermath()
check(aft and aft.car == '0-0' and aft.spin and aft.spin > 0 and aft.spin < 1 and not aft.stop and not aft.off, 'a spin after a hit is told, with when')
check(contactsLua.aftermath() == nil, 'once')
touched(16); slide(0.9, 1)
check(contactsLua.aftermath() == nil, 'a slide of 50 degrees is no spin')
touched(16); slide(4, 1, 2)
aft = contactsLua.aftermath()
check(not (aft and aft.spin), 'nor is turning round at walking pace')
other(); road(10); seconds(1); contactsLua.aftermath(); slide(4, 1)
check(contactsLua.aftermath() == nil, 'and a spin with no hit is nobody\'s business')

touched(16); cars[1].vy = 0; cars[1].x = -20; cars[1].pedal.parkingbrake = 1
seconds(3)
aft = contactsLua.aftermath()
check(aft and aft.stop and aft.stop > 1.5 and aft.stop < 3.1 and not aft.spin, 'a car that stops says when it stood still')
cars[1].pedal = {}
touched(16); cars[1].x = -20
for i = 1, 60 * 2 do cars[1].vy = i % 60 < 30 and 0 or 5; frame() end
check(contactsLua.aftermath() == nil, 'half a second standing is not stopped')
-- Run into while parked: it was standing already.
other(); road(10); seconds(1.5); contactsLua.aftermath()
cars[2].hx, cars[2].hy, cars[2].vy = 0, -1, -12
seconds(6)
aft = contactsLua.aftermath()
check(#reported == 1 and reported[1].still and not (aft and aft.stop), 'a parked car that is hit did not stop for it')

touched(16); road(20); slide(0, 1)
aft = contactsLua.aftermath()
check(aft and aft.off and aft.off < 1, 'all four wheels on the grass is off the track')
touched(16); road(20); cars[1].wheels[2].contactMaterialID2 = 10; slide(0, 1)
check(contactsLua.aftermath() == nil, 'one wheel still on the road is not')
touched(16); road(29); slide(0, 1)
check(contactsLua.aftermath() == nil, 'nor is a rumble strip')
touched(16, function () road(15) end); slide(0, 1)
check(contactsLua.aftermath() == nil, 'on a dirt track the dirt is the track')
touched(16, function () road(15) end); road(20); slide(0, 1)
aft = contactsLua.aftermath()
check(aft and aft.off, 'and the grass beside it is not')
touched(16); road(-1); slide(0, 1)
check(contactsLua.aftermath() == nil, 'a car in the air is on nothing')

touched(16); seconds(1); cars[1].x, cars[1].y = -40, 0; cars[1]:reset()
aft = contactsLua.aftermath()
check(aft and aft.reset and aft.reset < 0.1, 'a reset after a hit is told')
cars[1]:reset()
check(contactsLua.aftermath() == nil, 'one with no hit before it is not')
touched(16); cars[1].x = -20; slide(0, 16); slide(4, 1)
check(contactsLua.aftermath() == nil, 'and after fifteen seconds it stops watching')
-- A spin already under way at the touch is not the touch's doing.
other(); road(10); seconds(1); contactsLua.aftermath()
cars[1].x = -8
for i = 1, 60 do
  local a = 1.7 + i / 60 * 2.5
  cars[1].hx, cars[1].hy, cars[1].vx, cars[1].vy = math.sin(a), math.cos(a), 1.2, 9
  if i == 25 then cars[1].x, cars[1].y = -2.2, 18 elseif i > 45 then cars[1].x = -20 end
  frame()
end
cars[1].hx, cars[1].hy = 0, 1
seconds(1)
aft = contactsLua.aftermath()
check(#reported == 1 and not (aft and aft.spin), 'a car spinning into another did not spin because of it')

-- Seen late, two cars nose to nose by a corner overlap more along their length
-- than across it: how they MET says front, how they are crushed says side.
other(); cars[2].hx, cars[2].hy = 0, -1
seconds(1)
for i = 1, 33 do
  now = now + 1 / 60
  cars[1].x, cars[1].y, cars[1].vy = 0, -8 + i * 0.2, 12
  cars[2].x, cars[2].y, cars[2].vy = 1.5, 8 - i * 0.2, -12
  local deep = cars[2].y - cars[1].y < 3.7
  map.objects = { [11] = { damage = deep and 9000 or 0, pos = cars[1]:getPosition(), objectCollisions = deep and { [12] = 1 } or {} },
    [12] = { damage = 0, pos = cars[2]:getPosition(), objectCollisions = {} } }
  contactsLua.update(1 / 60)
end
for _ = 1, 90 do contactsLua.update(1 / 60) end
check(#reported == 1 and reported[1].zone == 'front' and reported[1].ozone == 'front' and reported[1].own > 11
  and reported[1].oth > 11, 'a hit seen once the cars are crushed together still reads as they met')

-- Our own door, and how long we had stood: what only our game can tell.
-- Car 2 drives across into our left or right side, `along` ahead of our middle.
local function across(from, along, seatRight, speed)
  other()
  cars[1].seatRight = seatRight or -0.4
  cars[2].x, cars[2].y, cars[2].hx, cars[2].hy = from * 14, along, -from, 0
  seconds(3)
  cars[2].vx = -from * (speed or 12)
  seconds(4)
  return reported[1] or {}
end
c = across(-1, 0.1)
check(#reported == 1 and c.zone == 'left' and c.ozone == 'front' and c.door == true, 'a nose in the driver\'s door is one')
check(c.still and c.still > 3, 'and we had been standing for ' .. tostring(c.still) .. ' s')
check(across(1, 0.1).zone == 'right' and reported[1].door == nil, 'the passenger\'s is not')
check(across(1, 0.1, 0.4).door == true and across(-1, 0.1, 0.4).door == nil, 'and the other way round with right-hand drive')
c = across(-1, -1.9)
check(c.zone == 'left' and c.door == nil, 'the rear wheel is not the door')
c = across(-1, 1.8)
check(c.zone == 'left' and c.door == nil, 'nor is the front wing')
other()
cars[2].x, cars[2].y = -1.75, 0
reported = {}
for _ = 1, 240 do cars[1].vx, cars[2].vx = -0.2, 0.3; frame() end
check(#reported == 1 and reported[1].zone == 'left' and reported[1].door == nil, 'two cars rubbing side by side is not a hit on the door')
other(); seconds(2); ram(14, 5)
check(reported[1].still == nil, 'a car on the move had not been standing')
-- A car the game gives no driver for.
other()
cars[1].seat = nil
cars[2].x, cars[2].y, cars[2].hy = 0, 14, -1
seconds(2)
cars[2].vy = -12
seconds(4)
check(#reported == 1 and reported[1].door == nil and reported[1].still > 1, 'a car whose seat is not known still reports its hits')

-- A prop, a trailer and traffic are not cars; a parked car we also own is not
-- somebody else's.
other(); cars[2].sid = 'x'; seconds(1); ram(14)
check(#reported == 0, 'a car BeamMP has no id for (traffic) is not reported')
other(); cars[2].model = 'unicycle'; seconds(1); ram(14)
check(#reported == 0, 'nor is somebody on foot')
other(); cars[2].sid = '0-1'; seconds(1); ram(14)
check(#reported == 0, 'nor another car of our own, in the log')

-- A game that lists no collisions: the overlap and the damage say it.
collisions = nil
other()
RM.contactLogSet(false); RM.contactLogSet(true)
seconds(1); ram(14, 5)
local said, inferred = false, nil
for _, r in ipairs(reported) do if r.unsupported then said = true else inferred = r end end
check(said, 'a game that lists no collisions says so')
check(inferred and inferred.inf == true and inferred.zone == 'front' and inferred.ozone == 'rear' and inferred.own > 8,
  'and the hit is still found, marked inferred')
check(#reported == 2, 'once each')
collisions = false      -- it lists them, and missed this one
other()
RM.contactLogSet(false); RM.contactLogSet(true)
seconds(1); ram(14, 5)
check(#reported == 1 and reported[1].inf == true, 'one the engine missed is found too, and marked')
-- Side by side with the boxes touching and no damage is not a contact.
other()
cars[2].x, cars[2].y = 1.79, 0
seconds(3)
check(#reported == 0, 'boxes that overlap with no damage are not a contact')
collisions = true
RM.contactLogSet(false)

-- Ghosted cars: the game knows which.
other()
RM.contactLogSet(true)
seconds(1)
contactsLua.init(setmetatable({ isGhost = function (id) return id == 12 end }, { __index = {
  inMultiplayer = function () return true end, ownVehicle = function () return cars[1] end,
  vehicleId = function (v2) return v2.id end, isOwn = MPVehicleGE.isOwn, mpRecord = MPVehicleGE.getVehicleByGameID,
  isTowed = function () return false end, outline = RM.carOutline,
  forEachVehicle = function (_, fn) for _, v2 in ipairs(cars) do fn(v2, v2.id) end end } }))
ram(14, 4)
check(#reported == 0, 'a ghosted car is never touched')
RM.contactLogSet(false)

-- ---------------------------------------------------------------------------
-- Two games, two views of one hit: each reports its own car, on its own clock
-- ---------------------------------------------------------------------------
-- Where we were at the touch goes with the report, and not where we are once
-- the damage has settled.
do
  other()
  local g, here = assert(loadfile('lua/ge/extensions/raceManager/contacts.lua'))(), { lap = 4, cp = 2, dist = 81.26 }
  g.init({ inMultiplayer = function () return true end, ownVehicle = function () return cars[1] end,
    vehicleId = function (v2) return v2.id end, isOwn = function (id) return id == cars[1].id end,
    mpRecord = MPVehicleGE.getVehicleByGameID, isTowed = function () return false end,
    isGhost = function () return false end, outline = RM.carOutline, place = function () return here end,
    forEachVehicle = function (_, fn) for _, v2 in ipairs(cars) do fn(v2, v2.id) end end })
  g.onLog('on')
  reported = {}
  for i = 1, 60 * 5 do
    if i == 60 then cars[1].vy = 14 end
    if next(cars[1].touching) then here = { lap = 5, cp = 0, dist = 900 } end
    frame(); g.update(1 / 60)
  end
  check(#reported == 1 and reported[1].lap == 4 and reported[1].cp == 2 and reported[1].dist == 81,
    'the report says where the touch was')
end

-- One world, seen by two copies of contacts.lua; game B's messages take `late`
-- seconds longer to arrive.
local function twoGames(late, dropB)
  world(2)
  cars[2].sid = '1-0'
  playerCars[0][1], playerCars[1][0] = nil, '{"jbm":"covet"}'
  cars[2].x, cars[2].y = 0, 18
  local wire = {}
  local games = {}
  for pid = 0, 1 do
    local g = assert(loadfile('lua/ge/extensions/raceManager/contacts.lua'))()
    local own = cars[pid + 1]
    -- The send goes through TriggerServerEvent, so it is swapped per game.
    g.init({ inMultiplayer = function () return true end, ownVehicle = function () return own end,
      vehicleId = function (v2) return v2.id end, isOwn = function (id) return id == own.id end,
      mpRecord = MPVehicleGE.getVehicleByGameID, isTowed = function () return false end,
      isGhost = function () return false end, outline = RM.carOutline,
      forEachVehicle = function (_, fn) for _, v2 in ipairs(cars) do fn(v2, v2.id) end end })
    games[pid] = g
  end
  RM.contactLogSet(true)
  contactsLua.onLog('off')           -- these two stand in for it
  games[0].onLog('on'); games[1].onLog('on')
  local realSend = TriggerServerEvent
  for i = 1, 60 * 9 do
    if i == 60 then cars[1].vy = 14 end
    frame()
    for pid = 0, 1 do
      TriggerServerEvent = function (_, payload)
        if pid == 1 and dropB then return end
        wire[#wire + 1] = { at = now + 0.05 + (pid == 1 and late or 0), pid = pid, payload = payload }
      end
      games[pid].update(1 / 60)
      TriggerServerEvent = realSend
    end
    for k = #wire, 1, -1 do
      if now >= wire[k].at then local m = table.remove(wire, k); RM_onContact(m.pid, m.payload) end
    end
  end
  local s = server.stats
  RM_onContactLog(0, 'off')
  os.remove(server.file)
  return s
end
local s = twoGames(0.25)
check(s.confirmed == 1 and s.unconfirmed == 0, 'two games, 250 ms apart: one confirmed contact')
s = twoGames(0, true)
check(s.confirmed == 0 and s.unconfirmed == 1, 'one game\'s report lost: one unconfirmed')

-- ---------------------------------------------------------------------------
-- Traces: every run above, and any brought back from the game, played through
-- the detector and the server again
-- ---------------------------------------------------------------------------
local function replay(text)
  local t = { cars = {}, frames = {}, lags = {} }
  for l in text:gmatch('[^\r\n]+') do
    -- The seat at the end came later: a trace without one has no driver's door.
    local n, sid, _, hl, hw, seat = l:match('^car=(%d+) (%S+) (%S+) (%S+) (%S+)(.*)$')
    if n then
      local along, side = seat:match('^ (%S+) (%S+)$')
      t.cars[tonumber(n)] = { id = 100 + n, sid = sid, hl = tonumber(hl), hw = tonumber(hw),
        seat = tonumber(along), seatRight = side == 'right' and 0.4 or -0.4 }
    elseif l:match('^lags=') then for w in l:sub(6):gmatch('[^,]+') do t.lags[#t.lags + 1] = w end
    elseif l:match('^%l+=') and not l:match('^frames=') then t[l:match('^(%l+)=')] = l:match('=(.*)$')
    elseif l:match('^%d') then t.frames[#t.frames + 1] = l end
  end
  if #t.cars < 2 or #t.frames == 0 then return nil, 'not a trace' end
  clearWorld()
  playerCars[0] = {}
  for _, c2 in ipairs(t.cars) do playerCars[0][tonumber(c2.sid:match('%-(%d+)$'))] = '{"jbm":"x"}' end
  -- The admin who recorded it may not have been player 0.
  for _, c2 in ipairs(t.cars) do c2.sid = '0-' .. c2.sid:match('%-(%d+)$') end
  RM_onContactLog(0, 'lab')
  contactsLua.onLog('off')
  local held = {}
  local g = assert(loadfile('lua/ge/extensions/raceManager/contacts.lua'))()
  local vehicles = {}
  for i, c2 in ipairs(t.cars) do
    local id = c2.id
    vehicles[i] = { getID = function () return id end, seat = c2.seat, seatRight = c2.seatRight,
      getPosition = function () return vec3(c2.x, c2.y, 0) end,
      getNodePosition = function ()
        return vec3(c2.hx * c2.seat + c2.hy * c2.seatRight, c2.hy * c2.seat - c2.hx * c2.seatRight, 0.6)
      end,
      getVelocity = function () return vec3(c2.vx, c2.vy, 0) end,
      getDirectionVector = function () return vec3(c2.hx, c2.hy, 0) end, getJBeamFilename = function () return 'x' end,
      queueLuaCommand = function () g.onFlats(id, c2.flats) end }
  end
  g.init({ inMultiplayer = function () return true end, ownVehicle = function () return vehicles[1] end,
    vehicleId = function (v2) return v2:getID() end, isOwn = function () return true end,
    mpRecord = function (id) return { serverVehicleString = t.cars[id - 100].sid } end,
    isTowed = function () return false end, isGhost = function () return false end,
    outline = function (_, id) local c2 = t.cars[id - 100]; return c2.x, c2.y, c2.hl, c2.hw end,
    forEachVehicle = function (_, fn) for _, v2 in ipairs(vehicles) do fn(v2, v2:getID()) end end,
    labSend = function (p)
      local wait = p.car == t.cars[2].sid and table.remove(t.lags, 1) or '0'
      if wait ~= 'drop' then held[#held + 1] = { at = now + tonumber(wait) / 1000, raw = encode(p) } end
    end })
  g.onLog('lab')
  local list = {}
  for i, c2 in ipairs(t.cars) do list[i] = c2.sid end
  RM_onContactLab(0, encode({ what = 'run', scenario = t.scenario, run = 1, cars = list, lag = '0/0/0' }))
  local function deliver()
    for i = #held, 1, -1 do if now >= held[i].at then RM_onContact(0, table.remove(held, i).raw) end end
  end
  for _, l in ipairs(t.frames) do
    local dt
    map.objects = {}
    local i = 0
    for part in l:gmatch('[^|]+') do
      if i == 0 then dt = tonumber(part)
      else
        local c2, f = t.cars[i], {}
        for w in part:gmatch('%S+') do f[#f + 1] = w end
        c2.x, c2.y, c2.vx, c2.vy, c2.hx, c2.hy = tonumber(f[1]), tonumber(f[2]), tonumber(f[3]), tonumber(f[4]), tonumber(f[5]), tonumber(f[6])
        c2.flats = tonumber(f[8])
        local hits = {}
        for d in (f[9] or ''):gmatch('%d') do hits[100 + tonumber(d)] = 1 end
        map.objects[c2.id] = { damage = tonumber(f[7]), pos = vec3(c2.x, c2.y, 0), objectCollisions = hits }
      end
      i = i + 1
    end
    now = now + dt
    g.update(dt)
    deliver()
    if timers.RM_ContactTick and now - timers.RM_ContactTick.at >= 0.5 then timers.RM_ContactTick.at = now; RM_ContactTick() end
  end
  for _ = 1, 40 do now = now + 0.1; g.update(0.1); deliver() end
  RM_onContactLab(0, '{"what":"done","run":1}')
  for _ = 1, 10 do now = now + 0.5; RM_ContactTick() end
  local verdict = server.lab.last
  RM_onContactLog(0, 'off')
  return t, verdict
end

for i, f in ipairs(files) do
  local t, got = replay(f.text)
  check(t and got and (got.pass and 'pass' or 'fail') == t.expect, 'trace ' .. i .. ' (' .. f.path
    .. ') plays back to its verdict: ' .. tostring(got and got.text))
end
check(#files > 20, 'every run above was played back (' .. #files .. ')')

-- Traces from the game. `expect=` in each is what it must play back to: a run
-- that failed in the game is set to pass here once the detector is right.
local windows = package.config:sub(1, 1) == '\\'
local dir = io.popen(windows and 'dir /b "tests\\traces\\contacts\\*.txt" 2>nul' or 'ls tests/traces/contacts/*.txt 2>/dev/null')
local fromGame = 0
for name in (dir and dir:read('a') or ''):gmatch('[^\r\n]+') do
  name = name:match('([^/\\]+)$')
  local f = io.open('tests/traces/contacts/' .. name, 'rb')
  local text = f and f:read('a') or ''
  if f then f:close() end
  local t, got = replay(text)
  fromGame = fromGame + 1
  check(t and got and (got.pass and 'pass' or 'fail') == t.expect, 'the game\'s ' .. name .. ' should '
    .. tostring(t and t.expect) .. ': ' .. tostring(got and got.text))
end
if dir then dir:close() end

print = realPrint
print(string.format('contact_lab_test: %d checks, %d failed (%d traces from the game)', checks, fails, fromGame))
if fails > 0 then os.exit(1) end
