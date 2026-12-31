-- Headless test of AI DRIVERS, end to end: the server (bots.lua and the race itself),
-- the client half that runs them (raceManager/bots.lua) and the driver in each car
-- (racer.lua), racing cars that are a few lines of physics. What must hold:
--
--   * asked for, they join, get a car, and are ready the moment the grid is called
--   * a whole race is run and every one of them classified, with nobody at the wheel
--   * required pit stops are made in a stall, held for, and counted
--   * the joker is taken once; under a caution they slow down and pass nobody
--   * a car stuck fast is put back, and retired once its resets are gone
--   * a person's PC leaving takes its drivers with it; they are no voters
--   * sent home and back they are the same drivers to the cup, not new ones
--   * on a server without MP.AddBot nothing here does anything
--
-- Run from the repo root: lua tests/bots_test.lua

local json = dofile('tests/lib/json.lua')
local S = dofile('tests/lib/server.lua')({ [0] = 'Admin' })
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end
local TRACE = os.getenv('TRACE')
local realPrint = print
print = function (s, ...) if TRACE or tostring(s):find('^FAIL') or tostring(s):find('^bots_test') then realPrint(s, ...) end end
local function encode(v)
  if type(v) == 'table' then
    local out = {}
    if #v > 0 or next(v) == nil then
      for i, x in ipairs(v) do out[i] = encode(x) end
      return '[' .. table.concat(out, ',') .. ']'
    end
    for k, x in pairs(v) do out[#out + 1] = string.format('%q:%s', tostring(k), encode(x)) end
    return '{' .. table.concat(out, ',') .. '}'
  elseif type(v) == 'string' then return string.format('%q', v)
  end
  return tostring(v)
end

-- ---------------------------------------------------------------------------
-- The server, as PhoenixMP hosts it
-- ---------------------------------------------------------------------------
local runBy, joining, cars = {}, {}, {}     -- [pid] = who runs it; asked for; [pid] = car
local nextPid = 10
MP.AddBot = function (name, by) joining[#joining + 1] = { name = name, by = by } end
MP.GetBotDriver = function (pid) return runBy[pid] end
MP.GetPlayerVehicles = function (pid)
  if pid == 0 then return { ['0-0'] = '{"jbm":"covet"}' } end
  return cars[pid] and { [pid .. '-0'] = '{"jbm":"covet"}' } or {}
end
local function leave(pid)
  RM_onPlayerDisconnect(pid)
  S.connected[pid], runBy[pid] = nil, nil
  if cars[pid] then cars[pid].gone = true cars[pid] = nil end
end
MP.DropPlayer = function (pid) leave(pid) end
local countdown = false
MP.CreateEventTimer = function (name) if name == 'RM_CountdownTick' then countdown = true end end
MP.CancelEventTimer = function (name) if name == 'RM_CountdownTick' then countdown = false end end

-- ---------------------------------------------------------------------------
-- The track: an oval with a pit lane inside the bottom straight, a joker outside the top
-- ---------------------------------------------------------------------------
local HALF, R = 150, 60
local track = { route = {}, startPositions = {}, pitRoute = {}, pitEntry = {}, pitExit = {}, jokerRoute = {}, pointToPoint = false, name = 'oval' }
local function gate(x, y, hx, hy, w) return { x = x, y = y, z = 0, hx = hx, hy = hy, width = w or 14 } end
track.route = { gate(HALF + R, 0, 0, 1), gate(0, R, -1, 0, 44), gate(-HALF - R, 0, 0, -1), gate(60, -R, 1, 0, 44) }
for i = 1, 12 do track.startPositions[i] = gate(52 - 8 * i, -R + (i % 2 == 0 and 2.5 or -2.5), 1, 0) end
for i = 1, 4 do track.pitRoute[i] = { x = -40 + i * 15, y = -R + 17, z = 0, hx = 1, hy = 0, width = 4, length = 8 } end
track.pitEntry = { gate(-110, -R + 12, 1, 0, 8) }
track.pitExit = { gate(100, -R + 12, 1, 0, 8) }
track.jokerRoute = { gate(40, R + 12, -1, 0, 8), gate(-40, R + 12, -1, 0, 8) }
local outline, pace = {}, nil
do
  local function add(x, y) outline[#outline + 1] = x outline[#outline + 1] = y end
  for x = 60, HALF, 15 do add(x, -R) end
  for a = -80, 90, 10 do add(HALF + R * math.cos(math.rad(a)), R * math.sin(math.rad(a))) end
  for x = HALF - 15, -HALF, -15 do add(x, R) end
  for a = 100, 270, 10 do add(-HALF + R * math.cos(math.rad(a)), R * math.sin(math.rad(a))) end
  for x = -HALF + 15, 55, 15 do add(x, -R) end
end

local function crosses(g, a, b, forwardOnly)
  local d0 = (a.x - g.x) * g.hx + (a.y - g.y) * g.hy
  local d1 = (b.x - g.x) * g.hx + (b.y - g.y) * g.hy
  if not ((d0 < 0 and d1 >= 0) or (not forwardOnly and d0 > 0 and d1 <= 0)) then return false end
  local t = d0 / (d0 - d1)
  local x, y = a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t
  return math.abs((x - g.x) * g.hy - (y - g.y) * g.hx) <= (g.width or 14) * 0.5
end

-- ---------------------------------------------------------------------------
-- Cars, each with a real racer.lua in it
-- ---------------------------------------------------------------------------
local world, nextVid = {}, 100
local function newCar(x, y, hx, hy)
  nextVid = nextVid + 1
  local c = { id = nextVid, x = x, y = y, h = math.atan(hy, hx), v = 0, yaw = 0, steer = 0, wheel = 0, up = 1, input = {}, resets = 0, orders = 0 }
  world[c.id] = c
  local env = setmetatable({
    input = { event = function (name, v) c.input[name] = v end },
    controller = { mainController = { setGearboxMode = function () end } },
    electrics = { values = setmetatable({}, { __index = function (_, k) return k == 'wheelspeed' and c.wheel or nil end }) },
    extensions = { load = function () end },
    objectId = c.id,
    mapmgr = { getObjects = function ()
      local t = {}
      for id, o in pairs(world) do t[id] = { active = false, vel = { x = math.cos(o.h) * o.v, y = math.sin(o.h) * o.v, z = 0 } } end
      return t
    end },
    obj = {
      queueGameEngineLua = function (_, code) assert(load(code))() end,
      getInitialLength = function () return 4.5 end, getInitialWidth = function () return 1.9 end,
      getCenterPosition = function () return { x = c.x, y = c.y, z = 0 } end,
      getDirectionVectorXYZ = function () return math.cos(c.h), math.sin(c.h), 0 end,
      getVelocityXYZ = function () return math.cos(c.h) * c.v, math.sin(c.h) * c.v, 0 end,
      getRollPitchYawAngularVelocity = function () return 0, 0, -c.yaw end,
      getObjectCenterPosition = function (_, id) local o = world[id] return { x = o.x, y = o.y, z = 0 } end,
      getObjectInitialLength = function () return 4.5 end, getObjectInitialWidth = function () return 1.9 end,
    },
  }, { __index = _G })
  local driver = assert(loadfile('lua/vehicle/extensions/raceManager/racer.lua', 't', env))()
  env.raceManager_racer = driver
  c.driver = driver
  function c:getID() return self.id end
  function c:getPosition() return { x = self.x, y = self.y, z = 0 } end
  function c:getVelocity() return { x = math.cos(self.h) * self.v, y = math.sin(self.h) * self.v, z = 0 } end
  function c:getDirectionVector() return { x = math.cos(self.h), y = math.sin(self.h), z = 0 } end
  function c:getDirectionVectorUp() return { x = 0, y = 0, z = self.up } end
  function c:queueLuaCommand(code) self.orders = self.orders + 1 assert(load(code, 'order', 't', env))() end
  function c:setPositionRotation(px, py, _, rot) self.x, self.y, self.h, self.v, self.yaw, self.up = px, py, rot, 0, 0, 1 self.resets = self.resets + 1 end
  return c
end

local function move(c, dt)
  c.driver.updateGFX(dt)
  local i = c.input
  local gas, brake, hold = i.throttle or 0, i.brake or 0, i.parkingbrake or 0
  c.steer = c.steer + ((i.steering or 0) - c.steer) * math.min(dt / 0.08, 1)
  local a = 0.95 * 9.81
  local want = -c.steer * 0.17 * c.v * math.abs(c.v)
  local side = math.max(-a, math.min(want, a))
  local left = math.sqrt(math.max(1 - (side / a) ^ 2, 0.05))
  local push = 0
  if hold > 0.5 then c.v = math.abs(c.v) < 0.3 and 0 or c.v - 8 * dt * (c.v > 0 and 1 or -1)
  elseif c.jammed then c.v = 0
  elseif brake > 0 and c.v < 0.2 then push = -3 * brake
  else push = gas * math.min(6, 90 / math.max(math.abs(c.v), 5)) - brake * a * left * (c.v > 0 and 1 or 0) - 0.02 * c.v end
  c.v = c.v + push * dt
  if math.abs(c.v) > 0.5 then c.yaw = c.yaw + (side / c.v - c.yaw) * math.min(dt / 0.1, 1) else c.yaw = 0 end
  c.wheel = c.v
  c.h = c.h + c.yaw * dt
  c.x, c.y = c.x + math.cos(c.h) * c.v * dt, c.y + math.sin(c.h) * c.v * dt
end

-- ---------------------------------------------------------------------------
-- The client that runs them
-- ---------------------------------------------------------------------------
package.path = 'lua/ge/extensions/?.lua;' .. package.path
local Bots = require('raceManager/bots')
local state, heard = {}, nil
local slips = {}
local reports = {}      -- [event] = count
raceManager = Bots
local HANDLER = { RM_BotMemory = 'RM_onBotMemory', RM_Lap = 'RM_onLap', RM_Progress = 'RM_onProgress', RM_PitStop = 'RM_onPitStop', RM_JokerLap = 'RM_onJokerLap',
  RM_VehicleReset = 'RM_onVehicleReset', RM_GhostStart = 'RM_onGhostStart', RM_GhostEnd = 'RM_onGhostEnd',
  RM_Retire = 'RM_onRetire', RM_BotFailed = 'RM_onBotFailed', RM_PenaltyServed = 'RM_onPenaltyServed' }
local me = newCar(0, 200, 1, 0)
me.v = 0
local spawnRefused = nil
PhoenixMPBots = {
  on = function (fn) heard = fn end,
  describe = function () return { model = 'covet' } end,
  send = function (pid, name, data)
    reports[name] = (reports[name] or 0) + 1
    if name == 'RM_DragResult' then slips[pid] = json(data) end
    if not runBy[pid] then return end
    assert(_G[HANDLER[name]], 'a report nobody hears: ' .. name)(pid, data)
  end,
  spawn = function (pid, spec, x, y, _, hx, hy)
    if spawnRefused then return nil, spawnRefused end
    assert(spec.model == 'covet', 'the car asked for')
    local c = newCar(x, y, hx, hy)
    cars[pid] = c
    if RM_onVehicleSpawn then RM_onVehicleSpawn(pid, 0, 'x:{"jbm":"covet"}') end
    return c.id
  end,
}
local derby, drag = require('raceManager/derby'), require('raceManager/drag')
HANDLER.RM_DragStaged, HANDLER.RM_DragResult = 'RM_onDragStaged', 'RM_onDragResult'
HANDLER.RM_DerbyDemolished, HANDLER.RM_DerbyDisqualified = 'RM_onDerbyDemolished', 'RM_onDerbyDisqualified'
local ghosts = {}
Bots.init({
  derby = derby, drag = drag, vehicleFor = function (pid) return cars[pid] or me end,
  track = function () return track end, gateDims = function (g) return g.width or 14, 10, 2 end,
  metersTo = function (g, p) return math.abs((p.x - g.x) * g.hx + (p.y - g.y) * g.hy) end,
  nearestAt = function (i) return track.route[i] end,
  crossedAt = function (i, a, b) return track.route[i] and crosses(track.route[i], a, b) and track.route[i] or nil end,
  crossedForwardAt = function (i, a, b) return track.route[i] and crosses(track.route[i], a, b, true) and track.route[i] or nil end,
  crosses = function (g, a, b) return crosses(g, a, b) end,
  inStall = function (g, p) return math.abs(p.x - g.x) <= g.length * 0.5 and math.abs(p.y - g.y) <= g.width * 0.5 end,
  headingRot = function (hx, hy) return { x = math.atan(hy, hx) } end, carZ = function () return 0 end, ground = function (_, _, z) return z end,
  limitMps = function () return (state.cautionSpeed and state.cautionSpeed.v or 50) * 0.44704 end,
  pitMps = function () return (state.pitSpeed and state.pitSpeed.v or 35) * 0.44704 end,
  lapTarget = function () return state.totalLaps end,
  outline = function () return outline end, pace = function () return pace end, paths = function () return nil end,
  ghost = function (vid, _, on) ghosts[vid] = on or nil end, ownVehicle = function () return me end,
  getVehicle = function (vid) return world[vid] end,
  vehicles = function () local t = {} for _, c in pairs(world) do t[#t + 1] = c end return t end,
  encode = encode, decode = function (t) return type(t) == 'string' and json(t) or t end,
  log = function (level, _, text) if level == 'E' then fails = fails + 1 realPrint('FAIL: ' .. text) elseif TRACE then realPrint(text) end end,
})

-- What the server sends goes where it would.
local sent = 0
local function deliver()
  while sent < #S.sent do
    sent = sent + 1
    local e = S.sent[sent]
    if e.event == 'RM_Update' and (e.target == -1 or e.target == 0) then
      state = e.payload
      Bots.botsState(state)
    elseif e.event == 'RM_DerbyUpdate' then
      local a, t = derby.derbyState, e.payload
      a.phase, a.starts, a.alive = t.derbyPhase, t.startPositions, {}
      a.demoLimit, a.oobLimit, a.boundary = t.demoLimit, t.oobLimit, t.boundary
      for _, r in ipairs(t.players) do a.alive[r.id] = r.status == 'alive' or nil end
    elseif e.event == 'RM_DragUpdate' then
      drag.dragState.phase = e.payload.dragPhase
    elseif runBy[e.target] == 0 and heard then
      heard(e.target, e.event, e.payload)
    end
  end
end

local time, beat, second, sync = 0, 0, 0, 0
local watch = {}        -- what happened on the way
local function step(dt)
  time = time + dt
  for _, j in ipairs(joining) do
    nextPid = nextPid + 1
    S.connected[nextPid], runBy[nextPid] = j.name, j.by
    RM_onPlayerJoin(nextPid)
  end
  joining = {}
  beat, second, sync = beat + dt, second + dt, sync + dt
  if beat >= 0.1 then beat = beat - 0.1 RM_Tick() end
  if second >= 1 then second = second - 1 if countdown then RM_CountdownTick() end end
  if sync >= 1.5 then sync = sync - 1.5 RM_BotsTick() end
  deliver()
  Bots.botsUpdate(dt)
  for id, c in pairs(world) do
    if c.gone then world[id] = nil elseif c ~= me then move(c, dt) end
  end
  for _, w in ipairs(watch) do w() end
end
local function run(seconds, till)
  for _ = 1, math.floor(seconds * 50) do
    step(0.02)
    if till and till() then return true end
  end
  return till == nil
end
local function row(pid)
  for _, d in ipairs(state.drivers or {}) do if d.id == pid then return d end end
end
local function crew()
  local t = {}
  for pid in pairs(runBy) do t[#t + 1] = pid end
  table.sort(t)
  return t
end

-- ---------------------------------------------------------------------------
-- 1. Asked for
-- ---------------------------------------------------------------------------
-- What an earlier version left: an entry for each time AI Alder came.
S.boot()                                    -- makes the folder
S.write('roster.json', '{"version":1,"nextId":3,"entries":[{"id":1,"name":"AI Alder","provisional":true},{"id":2,"name":"AI Alder","provisional":true}]}')
S.boot()
RM_onLogin(0, '{"password":"phoenix"}')
RM_onPlayerJoin(0)
RM_onCupStart(0, '{"name":"Test"}')
local plain = {}
for k, list in pairs({ checkpoints = track.route, startPositions = track.startPositions, pits = track.pitRoute, joker = track.jokerRoute }) do plain[k] = list end
plain.name, plain.width = 'oval', 14
plain.pitEntry, plain.pitExit = track.pitEntry, track.pitExit
RM_onSaveLayout(0, encode(plain))
RM_onLoadLayout(0, '{"name":"oval"}')
RM_onStartPositionCount(0, encode({ count = 12, positions = track.startPositions, jokerGates = 2 }))
RM_onBotsSet(5, '{"count":4}')
run(2)
check(#crew() == 0, 'only an admin may ask for them')
RM_onBotsSet(0, '{"count":4}')
run(2)
check(#crew() == 0 and S.last('RM_Bots', 0).problem ~= nil, 'with no car to give them, it says so')
RM_onBotsSet(0, '{"count":4,"low":60,"high":90,"cars":"mine","spec":{"model":"covet"},"label":"Covet"}')
run(8)
local four = crew()
check(#four == 4, 'four asked for, ' .. #four .. ' came')
for _, pid in ipairs(four) do
  check(cars[pid] ~= nil, S.connected[pid] .. ' has a car')
  check(row(pid) and row(pid).bot == true, 'the board knows it is an AI driver')
end
check(row(0).bot == nil, 'and that the admin is not')
check(state.bots and state.bots.n == 4, 'every client is told how many')
-- WHAT THE LAP ON RECORD CAN DO FOR THEM: nothing, a line, or a line and its speeds.
check(state.bots.lap == 'none', 'and that no lap is recorded: ' .. tostring(state.bots.lap))
do
  local lap, speeds = {}, {}
  for i = 1, #outline do lap[i] = outline[i] end
  for i = 1, 60 do speeds[i] = 20 end
  RM_onSaveOutline(0, encode({ name = 'oval', outline = lap }))
  run(0.5)
  check(state.bots.lap == 'line', 'one kept without its speed: ' .. tostring(state.bots.lap))
  RM_onSaveOutline(0, encode({ name = 'oval', outline = lap, pace = speeds }))
  run(0.5)
  check(state.bots.lap == 'pace', 'and one with it: ' .. tostring(state.bots.lap))
end

-- ---------------------------------------------------------------------------
-- 2. A race: a pit stop each, a joker each, a caution on the way
-- ---------------------------------------------------------------------------
check(not state.bots.learning, 'learning starts private')
RM_onBotsSet(0, '{"learning":true,"style":"mixed"}')
RM_onSetSpectating(0, '{"spectating":true}')
for _, line in ipairs({ 'prm set laps 8', 'prm set pit-stops 1', 'prm set joker on', 'prm set resets 2' }) do RM_onConsoleInput(line) end
run(0.5)
check(state.totalLaps == 8 and state.pitStopRule.active == 1 and state.jokerEnabled, 'the rules took: '
  .. tostring(state.totalLaps) .. ' laps, ' .. tostring(state.pitStopRule and state.pitStopRule.active) .. ' stops, joker ' .. tostring(state.jokerEnabled))
RM_onGenerateGrid(0)
run(6)
for _, b in ipairs(Bots.botsList()) do check(b.personality ~= 'classic', 'mixed field has a personality') end
for _, pid in ipairs(four) do
  local r = row(pid)
  check(r and r.status == 'gridded', 'ready without being asked: ' .. tostring(r and r.status))
  local s = r and r.gridPos and track.startPositions[r.gridPos]
  check(s and math.abs(cars[pid].x - s.x) < 1 and math.abs(cars[pid].y - s.y) < 1 and cars[pid].v == 0, 'on its slot, standing')
  check(not ghosts[cars[pid].id], 'and solid again')
end

local stops, contact, passes, over = {}, 0, 0, 0
local wasTouching = {}
watch[1] = function ()
  local list = {}
  for pid, c in pairs(cars) do list[#list + 1] = { pid, c } end
  for i = 1, #list do
    for j = i + 1, #list do
      local a, b = list[i][2], list[j][2]
      local dx, dy = b.x - a.x, b.y - a.y
      local along, across = math.abs(dx * math.cos(a.h) + dy * math.sin(a.h)), math.abs(dx * math.sin(a.h) - dy * math.cos(a.h))
      local on = along < 4.3 and across < 1.75 and not ghosts[a.id] and not ghosts[b.id] and state.phase == 'racing'
      local key = a.id .. '-' .. b.id
      if on and not wasTouching[key] then
        contact = contact + 1
        print(string.format('CONTACT %s (%s, v %.1f at %.0f,%.0f) and %s (%s, v %.1f at %.0f,%.0f): along %.1f across %.1f', S.connected[list[i][1]],
          tostring(a.driver.driver().halt and 'pitting'), a.v, a.x, a.y, S.connected[list[j][1]], tostring(b.driver.driver().halt and 'pitting'), b.v, b.x, b.y, along, across))
      end
      wasTouching[key] = on
    end
  end
  for _, s in ipairs(track.pitRoute) do
    for pid, c in pairs(cars) do
      if c.v < 0.3 and math.abs(c.x - s.x) < 4 and math.abs(c.y - s.y) < 2 then stops[pid] = (stops[pid] or 0) + 0.02 end
    end
  end
end
RM_onStartCountdown(0)
run(10, function () return state.phase == 'racing' end)
check(state.phase == 'racing', 'the lights went out')
local still = true
for _, pid in ipairs(four) do still = still and cars[pid].v < 1 end
check(still, 'nobody moved before them')
run(75)
RM_onCaution(0)
run(1)
if state.cautionPending or state.caution then
  run(25, function () return state.caution == true end)
  run(14)
  local fastest, order1 = 0, {}
  for _, pid in ipairs(four) do order1[#order1 + 1] = row(pid).position end
  for _ = 1, 100 do
    step(0.02)
    for _, pid in ipairs(four) do if row(pid).inPack or not state.cautionSpeed.leader then fastest = math.max(fastest, cars[pid].v) end end
  end
  check(fastest < state.cautionSpeed.v * 0.44704 + 1.5, string.format('under the caution they keep to its speed: %.1f of %.1f m/s', fastest, state.cautionSpeed.v * 0.44704))
  RM_onRestart(0)
  run(90, function () return not state.caution and not state.restartPending end)
  check(not state.caution, 'and the race goes on after it')
else
  check(false, 'the caution was not called')
end
run(420, function () return state.phase ~= 'racing' end)
local result = {}
for _, pid in ipairs(four) do
  local r = row(pid) or {}
  result[#result + 1] = string.format('%s: %s lap %s, %s stop(s) counted, stood %.1f s, joker %s, resets %s', S.connected[pid], tostring(r.status),
    tostring(r.currentLap), tostring(r.pitCounted), stops[pid] or 0, tostring(r.jokerTaken), tostring(r.resets))
  check(r.finishTime ~= nil, 'finished: ' .. result[#result])
  check((r.pitCounted or 0) == 1 and (stops[pid] or 0) > 5, 'made its stop: ' .. result[#result])
  check(r.jokerTaken == 1, 'took the joker once: ' .. result[#result])
  check((r.resets or 0) == 0, 'without being put back: ' .. result[#result])
end
if TRACE then realPrint(table.concat(result, '\n')) end
check(state.phase == 'finished' or state.phase == 'waiting', 'and the race closed by itself: ' .. tostring(state.phase))
check(contact <= 2, contact .. ' contacts in the whole race')

-- ---------------------------------------------------------------------------
-- 3. Stuck
-- ---------------------------------------------------------------------------
for _, line in ipairs({ 'prm set laps 6', 'prm set pit-stops 0', 'prm set joker off', 'prm set resets 1' }) do RM_onConsoleInput(line) end
RM_onBotsSet(0, '{"count":0}')
run(4)
check(#crew() == 0, 'sent home')
RM_onBotsSet(0, '{"count":4}')
run(8)
local before = four[1]
four = crew()
check(#four == 4 and four[1] ~= before, 'and back, as new players')
RM_onGenerateGrid(0)
run(5)
local saved = S.data('bot-learning-v1.json') or {}
check(#saved == 4, 'each driver has one server profile: ' .. #saved)
local restored = 0
for _, b in ipairs(Bots.botsList()) do if b.restored then restored = restored + 1 end end
check(restored == 4, 'new cars restore the right experience on the grid: ' .. restored)
RM_onStartCountdown(0)
run(10, function () return state.phase == 'racing' end)
run(12)
local bad = four[1]
cars[bad].jammed = true
run(25, function () return (row(bad).resets or 0) == 1 end)
check((row(bad).resets or 0) == 1, 'stuck: put back, and it cost a reset')
run(40, function () return row(bad).status == 'dnf' end)
check(row(bad).status == 'dnf', 'stuck again with none left: retired, ' .. tostring(row(bad).status))
cars[bad].jammed = nil
RM_onEndRace(0)
run(10)
local seen, twice = {}, 0
for _, e in pairs((S.data('cup.json') or {}).entries or {}) do
  if e.name:find('^AI ') then seen[e.name] = (seen[e.name] or 0) + 1 end
end
for _, n in pairs(seen) do if n > 1 then twice = twice + 1 end end
check(next(seen) ~= nil and twice == 0, 'the cup has each AI driver once: ' .. twice .. ' twice')
local alders, linked = 0, 0
for _, e in pairs((S.data('roster.json') or {}).entries or {}) do
  if e.name == 'AI Alder' then alders = alders + 1 linked = linked + (e.account == 'ai:ai alder' and 1 or 0) end
end
check(alders == 1 and linked == 1, 'and the roster one AI Alder of the three there were: ' .. alders)

-- ---------------------------------------------------------------------------
-- 4. Fewer, a PC that leaves, votes, records
-- ---------------------------------------------------------------------------
check(state.phase == 'waiting' or state.phase == 'finished', 'idle again: ' .. tostring(state.phase))
RM_onBotsSet(0, '{"count":2}')
run(4)
check(#crew() == 2, 'two wanted, two left: ' .. #crew())
RM_onBotsSet(0, '{"count":4,"fill":true}')
run(6)
check(#crew() == 3, 'a field of four with one person in it is three: ' .. #crew())
local records = S.data('records/gridmap_v2.json') or {}
for _, b in pairs(records) do
  for _, l in pairs(type(b) == 'table' and b.laps or {}) do check(not tostring(l.driver):find('^AI '), 'no AI driver holds a record: ' .. tostring(l.driver)) end
end
local kept = S.data('bots.json')
check(kept and kept.count == 4 and kept.fill == true and kept.spec.model == 'covet', 'what was asked for is kept over a restart')
-- A car that cannot be made there.
spawnRefused = 'no such car'
RM_onBotsSet(0, '{"count":5,"fill":false}')
run(14)
check(S.last('RM_Bots', 0).problem ~= nil and #crew() == 3, 'a car that cannot be made is said, and not asked for again: ' .. #crew())
spawnRefused = nil

-- ---------------------------------------------------------------------------
-- 5. The admin watches two cars from this PC, with the ready check on.
-- ---------------------------------------------------------------------------
RM_onBotsSet(0, '{"count":2,"fill":false}')
run(5)
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetReadyCheck(0, '{"on":true}')
local a, b = cars[crew()[1]], cars[crew()[2]]
RM_onDerbyAddStart(0, encode(gate(-20, 0, 1, 0)))
RM_onDerbyAddStart(0, encode(gate(20, 0, -1, 0)))
RM_onDerbySetConfig(0, '{"mode":"dm","lives":2,"demoLimit":3}')
RM_onDerbyFormUp(0)
run(3)
check(a.x == -20 and b.x == 20, 'both derby drivers take their slots and wait')
RM_onDerbyStart(0)
for i = 1, 3 do RM_DerbyCountdownTick() end
run(2)
check(a.x > -19 and b.x < 19, 'they head for one another after GO')
local resets = a.resets
a.jammed = true
run(25, function () return a.resets > resets end)
check(a.resets > resets and a.x == -20, 'stopped driver spends a life and returns')
run(25, function () return (reports.RM_DerbyDemolished or 0) >= 2 end)
check(reports.RM_DerbyDemolished == 2, 'stopped again, eliminated')
a.jammed = nil
RM_onDerbyEnd(0)
run(2)
for _, corner in ipairs({ {-35,-35}, {35,-35}, {35,35}, {-35,35} }) do
  RM_onDerbyAddMarker(0, encode(gate(corner[1], corner[2], 1, 0)))
end
RM_onDerbyFormUp(0)
run(3)
RM_onDerbyStart(0)
for i = 1, 3 do RM_DerbyCountdownTick() end
a.x, a.jammed = -80, true
run(7)
check(reports.RM_DerbyDisqualified == 1, 'leaving the arena is reported once')
check(a.input.parkingbrake == 0 and a.input.throttle == 0, 'eliminated wreck rolls freely')
a.jammed = nil
RM_onDerbyEnd(0)
run(2)
for _, mode in ipairs({ 'hold', 'rollup' }) do
  RM_onDragClear(0)
  RM_onDragSetConfig(0, encode({ lanes = 2, stageMode = mode, tree = 'pro' }))
  RM_onDragBuild(0)
  RM_onDragStage(0)
  run(9)
  check(drag.dragState.phase == 'staging', mode .. ' pass staged')
  if mode == 'rollup' then check((reports.RM_DragStaged or 0) >= 4, 'both drivers cross both beams') end
  reports.RM_DragResult, slips = 0, {}
  RM_onDragRun(0)
  run(0.25)
  check(a.input.throttle == 0 and b.input.throttle == 0, 'no early launch')
  run(15)
  for _, pid in ipairs(crew()) do
    local slip = slips[pid] or {}
    check(slip.rt and slip.rt > 0 and slip.et and slip.et > 0 and slip.speed > 0 and not slip.foul,
      mode .. ' measured reaction, elapsed time and speed for ' .. pid)
  end
  check(reports.RM_DragResult == 2 and drag.dragState.phase == 'result', mode .. ' both cars cross and settle the pass')
end

-- ---------------------------------------------------------------------------
-- 6. A server that is not PhoenixMP
-- ---------------------------------------------------------------------------
PhoenixMPBots = nil
Bots.botsUpdate(0.02)
check(#Bots.botsList() == 0, 'off that server the client runs none')
MP.AddBot, MP.GetBotDriver = nil, nil
S.sent = {}
S.connected = { [0] = 'Admin' }
S.boot()
RM_onLogin(0, '{"password":"phoenix"}')
RM_onPlayerJoin(0)
RM_onBotsSet(0, '{"count":4}')
check(S.last('RM_Update', 0) == nil or S.last('RM_Update', 0).bots == nil, 'BeamMP: not a word about AI drivers')

print(string.format('bots_test: %d checks, %d failures', checks, fails))
os.exit(fails == 0 and 0 or 1)
